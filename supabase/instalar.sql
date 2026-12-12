-- =====================================================================
--  Centro de Mando · Base de datos v3.5 (Supabase)
--  Supabase → SQL Editor → New query → pega TODO este archivo → Run.
--  Se puede volver a ejecutar sin perder datos.
--  ATENCIÓN: la primera vez BORRA lo del sistema anterior (negocios,
--  reservas, catálogo, pedidos, chat, calificaciones). Las cuentas de
--  usuario y los ajustes de plan se conservan.
-- =====================================================================
set check_function_bodies = off;
create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------------
-- A0. Tablas y funciones base (para instalar desde cero en un Supabase nuevo).
--     Si ya existen (actualización), no se tocan.
-- ---------------------------------------------------------------------
create table if not exists public.perfiles (
  id                 uuid primary key references auth.users (id) on delete cascade,
  email              text not null,
  nombre             text not null default '' check (length(nombre) <= 80),
  telefono           text not null default '' check (length(telefono) <= 30),
  rol                text not null default 'usuario',
  premium_hasta      timestamptz,
  aviso_venc_para    timestamptz,
  aviso_vencido_para timestamptz,
  suspendido         boolean not null default false,
  visto_at           timestamptz,
  created_by         uuid,
  created_at         timestamptz not null default now()
);
alter table public.perfiles enable row level security;
create table if not exists public.invitaciones (
  email      text primary key,
  rol        text not null,
  nombre     text not null default '',
  telefono   text not null default '',
  created_by uuid,
  created_at timestamptz not null default now()
);
alter table public.invitaciones enable row level security;
create table if not exists public.notificaciones (
  id           uuid primary key default gen_random_uuid(),
  para         uuid not null references public.perfiles (id) on delete cascade,
  titulo       text not null,
  cuerpo       text not null default '',
  url          text not null default '',
  leida        boolean not null default false,
  push_enviado boolean not null default false,
  created_at   timestamptz not null default now()
);
create index if not exists notif_para_idx on public.notificaciones (para, created_at desc);
create index if not exists notif_push_idx on public.notificaciones (push_enviado, created_at) where not push_enviado;
alter table public.notificaciones enable row level security;
create table if not exists public.push_subs (
  endpoint   text primary key,
  perfil_id  uuid not null references public.perfiles (id) on delete cascade,
  p256dh     text not null,
  auth       text not null,
  created_at timestamptz not null default now()
);
alter table public.push_subs enable row level security;
create table if not exists public.auditoria (
  id         bigserial primary key,
  quien      uuid,
  accion     text not null,
  detalle    text not null default '',
  created_at timestamptz not null default now()
);
alter table public.auditoria enable row level security;
create or replace function public.avisar(p_para uuid, p_titulo text, p_cuerpo text, p_url text) returns void
language sql security definer set search_path = '' as $$
  insert into public.notificaciones (para, titulo, cuerpo, url)
  select p_para, left(p_titulo, 90), left(coalesce(p_cuerpo, ''), 240), coalesce(p_url, '')
  where p_para is not null
$$;
create or replace function public.push_guardar(p_endpoint text, p_p256dh text, p_auth text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Inicia sesión'; end if;
  if p_endpoint !~ '^https://' then raise exception 'Suscripción no válida'; end if;
  insert into public.push_subs (endpoint, perfil_id, p256dh, auth) values (p_endpoint, auth.uid(), p_p256dh, p_auth)
  on conflict (endpoint) do update set perfil_id = excluded.perfil_id, p256dh = excluded.p256dh, auth = excluded.auth;
end $$;
create or replace function public.push_quitar(p_endpoint text) returns void
language sql security definer set search_path = '' as $$
  delete from public.push_subs where endpoint = p_endpoint and perfil_id = auth.uid()
$$;
create or replace function public.push_pendientes() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare ids uuid[]; out jsonb;
begin
  select array_agg(id) into ids from (
    select id from public.notificaciones where not push_enviado and created_at > now() - interval '1 day'
    order by created_at limit 300 for update skip locked) x;
  if ids is null then return jsonb_build_object('claves', null, 'envios', '[]'::jsonb); end if;
  update public.notificaciones set push_enviado = true where id = any (ids);
  select coalesce(jsonb_agg(jsonb_build_object('endpoint', s.endpoint, 'p256dh', s.p256dh, 'auth', s.auth,
           'titulo', n.titulo, 'cuerpo', n.cuerpo, 'url', n.url, 'id', n.id)), '[]')
    into out from public.notificaciones n join public.push_subs s on s.perfil_id = n.para where n.id = any (ids);
  return jsonb_build_object('envios', out, 'claves', jsonb_build_object(
    'publica', (select valor #>> '{}' from public.config where clave = 'vapid_publica'),
    'privada', (select valor from public.secretos where clave = 'vapid_privada')));
end $$;
create or replace function public.push_borrar_endpoint(p_endpoint text) returns void
language sql security definer set search_path = '' as $$ delete from public.push_subs where endpoint = p_endpoint $$;
create or replace function public.registrar_visto() returns void
language sql security definer set search_path = '' as $$
  update public.perfiles set visto_at = now()
  where id = auth.uid() and (visto_at is null or visto_at < now() - interval '5 minutes')
$$;

-- ---------------------------------------------------------------------
-- A. Limpieza del sistema anterior
-- ---------------------------------------------------------------------
drop table if exists public.pedidos, public.productos, public.mensajes, public.calificaciones, public.comprobantes,
  public.reservas, public.links_pago, public.bloqueos, public.promos, public.servicios,
  public.negocios, public.rubros cascade;
-- v3.9: "pagos" solo se borra si es la del sistema anterior (sin la columna "usuario"); los pagos del Pro se conservan.
do $$
begin
  if to_regclass('public.pagos') is not null and not exists (select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'pagos' and column_name = 'usuario') then
    drop table public.pagos cascade;
  end if;
end $$;

-- Todas las funciones antiguas se borran, salvo las que se reutilizan tal cual.
do $$
declare r record;
begin
  for r in
    select p.oid::regprocedure as f from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prokind in ('f', 'p')
      and p.proname <> all (array['admin_email', 'cfg_int', 'is_admin', 'is_socio', 'is_staff', 'admin_check', 'avisar',
        'push_guardar', 'push_quitar', 'push_pendientes', 'push_borrar_endpoint', 'registrar_visto'])
      and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
  loop
    execute 'drop function if exists ' || r.f || ' cascade';
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- B. Ajustes generales, cuentas y planes
-- ---------------------------------------------------------------------
create or replace function public.admin_email() returns text
language sql immutable as $$ select 'juanjosuecastilloloyola@gmail.com'::text $$;
create or replace function public.db_version() returns text
language sql immutable as $$ select '4.92'::text $$;
create or replace function public.cfg_int(c text) returns int
language sql stable security definer set search_path = '' as $$
  select (valor #>> '{}')::int from public.config where clave = c
$$;

create table if not exists public.config (clave text primary key, valor jsonb not null);
create table if not exists public.textos (clave text primary key, valor text not null default '');
create table if not exists public.secretos (clave text primary key, valor text not null);
create table if not exists public.planes (
  codigo text primary key, nombre text not null, descripcion text not null default '',
  limites jsonb not null default '{}', beneficios jsonb not null default '[]',
  duracion_dias int not null default 30 check (duracion_dias between 1 and 3650));
alter table public.config enable row level security;
alter table public.textos enable row level security;
alter table public.secretos enable row level security;
alter table public.planes enable row level security;

-- Solo se borran ajustes del sistema anterior; los tuyos (precios, link, días, versión liberada) se conservan al actualizar.
delete from public.config where clave not in ('vapid_publica', 'soporte_whatsapp', 'dias_aviso_vencimiento', 'dias_comprobantes', 'dias_prueba',
  'limite_db_mb', 'auditoria_max', 'version_liberada', 'version_min');
insert into public.config (clave, valor) values
  ('dias_prueba', '7'), ('dias_aviso_vencimiento', '3'), ('dias_comprobantes', '30'), ('soporte_whatsapp', '""'),
  ('vapid_publica', '""'),
  ('limite_db_mb', '500'), ('auditoria_max', '2000'), ('version_liberada', '"3.0"')
on conflict (clave) do nothing;

delete from public.textos where clave not in ('app_nombre', 'app_lema', 'terminos', 'pago_instrucciones', 'pro_titulo', 'pro_texto');
insert into public.textos (clave, valor) values
  ('app_nombre', 'Centro de Mando'),
  ('app_lema', 'Saca todo de tu cabeza. Elige una cosa. Avanza.'),
  ('terminos', 'Tus datos son tuyos: ni el administrador ni los socios pueden leer tus notas, tareas ni tu diario. Puedes descargarlos y borrarlos cuando quieras.'),
  ('pago_instrucciones', 'Toca "Pagar", paga con el link, toma una captura del comprobante y súbela aquí. Te avisamos apenas se apruebe.'),
  ('pro_titulo', 'Centro de Mando Pro'),
  ('pro_texto', 'Sin límites, análisis completo, descanso inteligente y revisión semanal automática.')
on conflict (clave) do nothing;

alter table public.planes drop constraint if exists planes_codigo_check;
delete from public.planes where codigo not in ('free', 'pro');
alter table public.planes add constraint planes_codigo_check check (codigo in ('free', 'pro'));
insert into public.planes (codigo, nombre, descripcion, limites, beneficios, duracion_dias) values
  ('free', 'Gratis', 'Lo esencial para ordenar tu cabeza.',
   '{"espacios": 2, "items": 500, "recordatorios": 5, "insights": 3, "descanso": false}',
   '["2 espacios (trabajo y personal)", "Hasta 500 registros", "Tablero, metas, ideas, problemas y diario", "5 recordatorios activos", "3 consejos del análisis", "Descargar todos tus datos"]', 30),
  ('pro', 'Pro', 'Todo, sin límites.',
   '{"espacios": 20, "items": 0, "recordatorios": 0, "insights": 30, "descanso": true}',
   '["Registros y recordatorios ilimitados", "Hasta 20 espacios con horario propio", "Análisis completo que aprende de ti", "Avisos de descanso según tus horarios", "Revisión semanal automática"]', 30)
on conflict (codigo) do nothing;

-- Cuentas: usuario (la persona), socio (ayuda a administrar) y admin (súper administrador).
alter table public.perfiles drop column if exists negocio_id cascade;
alter table public.perfiles drop constraint if exists perfiles_rol_check;
update public.perfiles set rol = 'usuario' where rol not in ('admin', 'socio');
alter table public.perfiles add constraint perfiles_rol_check check (rol in ('admin', 'socio', 'usuario'));
alter table public.perfiles add column if not exists prefs jsonb not null default '{}';
alter table public.perfiles add column if not exists prueba_usada boolean not null default false;
alter table public.perfiles add column if not exists aviso_limpieza_at timestamptz;

alter table public.invitaciones drop column if exists negocio_id cascade;
alter table public.invitaciones drop column if exists negocio_nombre;
alter table public.invitaciones drop column if exists rubro_id;
delete from public.invitaciones where rol not in ('socio', 'usuario');
alter table public.invitaciones drop constraint if exists invitaciones_rol_check;
alter table public.invitaciones add constraint invitaciones_rol_check check (rol in ('socio', 'usuario'));

-- Registro de acciones del administrador y de los socios (con el motivo).
alter table public.auditoria add column if not exists rol text not null default '';
alter table public.auditoria add column if not exists quien_email text not null default '';
alter table public.auditoria add column if not exists motivo text not null default '';

-- ---------------------------------------------------------------------
-- C. Datos del usuario: espacios, registros, uso, pagos
-- ---------------------------------------------------------------------
-- Espacio = ámbito de tu vida (Trabajo, Personal, Estudio...) con su propio horario.
create table if not exists public.espacios (
  id         uuid primary key default gen_random_uuid(),
  owner      uuid not null references public.perfiles (id) on delete cascade,
  nombre     text not null check (length(nombre) between 1 and 40),
  icono      text not null default '' check (length(icono) <= 20),
  color      text not null default '#3d63ff' check (color ~ '^#[0-9a-fA-F]{6}$'),
  modo       text not null default 'personal' check (modo in ('trabajo', 'personal')),
  horario    jsonb not null default '{}',   -- {"dias": [1,2,3,4,5], "desde": "09:00", "hasta": "18:00"}
  orden      int not null default 0,
  archivado  boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists espacios_owner_idx on public.espacios (owner);

-- Todo lo que la persona anota vive en UNA tabla (liviana y flexible).
--  tarea · proyecto · meta · resultado (de una meta) · habito · check (un día cumplido de un hábito)
--  idea · problema · solucion (respuesta a un problema) · nota · diario · logro · leccion · recordatorio
create table if not exists public.items (
  id          uuid primary key default gen_random_uuid(),
  owner       uuid not null references public.perfiles (id) on delete cascade,
  espacio_id  uuid references public.espacios (id) on delete set null,
  padre       uuid references public.items (id) on delete cascade,
  tipo        text not null check (tipo in ('tarea', 'proyecto', 'meta', 'resultado', 'habito', 'check', 'idea', 'problema',
                                           'solucion', 'nota', 'diario', 'logro', 'leccion', 'recordatorio', 'falta', 'pedido', 'checklist', 'plantilla', 'est_conf', 'est_base', 'est_idea')),
  titulo      text not null default '' check (length(titulo) <= 200),
  cuerpo      text not null default '' check (length(cuerpo) <= 4000),
  estado      text not null default 'abierto' check (length(estado) <= 20),
  prioridad   smallint not null default 0 check (prioridad between 0 and 3),   -- 3 = Top del día
  fecha       date,
  aviso_at    timestamptz,
  repite      text not null default '' check (repite in ('', 'diario', 'semanal', 'mensual')),
  etiquetas   text[] not null default '{}',
  datos       jsonb not null default '{}' check (length(datos::text) <= 3000),
  hecho_at    timestamptz,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
-- v3.6: "falta" = lo que hay que comprar o traer (Listas). titulo = qué; datos = { lista, cant, para }.
-- v3.7: "pedido" = titulo (para quién), fecha (entrega), estado abierto → listo → hecho (entregado),
--        datos = { tel, hora, abono, total, nota, items: [{ que, color, cant, nota, foto }] }. Las fotos quedan solo en el teléfono.
do $$
declare c text;
begin
  for c in select conname from pg_constraint where conrelid = 'public.items'::regclass and contype = 'c' and pg_get_constraintdef(oid) like '%tipo%recordatorio%'
  loop execute 'alter table public.items drop constraint ' || quote_ident(c); end loop;
  alter table public.items add constraint items_tipo_check check (tipo in ('tarea', 'proyecto', 'meta', 'resultado', 'habito', 'check', 'idea', 'problema',
    'solucion', 'nota', 'diario', 'logro', 'leccion', 'recordatorio', 'falta', 'pedido', 'checklist', 'plantilla', 'est_conf', 'est_base', 'est_idea'));
  -- G94: 🎬 Estudio (solo admin en la app): est_conf { obj, publico, tono, tags, ritmo } · est_base titulo = texto { tema, cat } · est_idea titulo = gancho { idea del motor, m: métricas }.
  -- G93: "checklist" = procedimiento paso a paso (datos = { p: [pasos], ok: [índices hechos], rubro, base }); "plantilla" = tu plantilla editable { p, rubro, base }.
end $$;
create index if not exists items_owner_tipo_idx on public.items (owner, tipo, estado);
create index if not exists items_owner_fecha_idx on public.items (owner, fecha) where fecha is not null;
create index if not exists items_padre_idx on public.items (padre) where padre is not null;
create index if not exists items_aviso_idx on public.items (aviso_at) where tipo = 'recordatorio' and estado = 'abierto';
create index if not exists items_hecho_idx on public.items (owner, hecho_at) where hecho_at is not null;

-- Tiempo en la app por día (un solo registro por día: casi no ocupa espacio).
create table if not exists public.uso_dia (
  owner        uuid not null references public.perfiles (id) on delete cascade,
  dia          date not null,
  app_min      int not null default 0,
  trabajo_min  int not null default 0,     -- minutos en la app dentro de tu horario de trabajo
  descanso_min int not null default 0,     -- minutos en la app fuera de tu horario de trabajo
  foco_min     int not null default 0,
  aperturas    int not null default 0,
  aterrizajes  int not null default 0,
  avisos       jsonb not null default '{}',
  primary key (owner, dia)
);

create table if not exists public.pagos (
  id          uuid primary key default gen_random_uuid(),
  usuario     uuid not null references public.perfiles (id) on delete cascade,
  plan        text not null check (plan in ('mensual', 'anual')),
  monto       int not null default 0,
  estado      text not null default 'pendiente' check (estado in ('pendiente', 'aprobado', 'rechazado')),
  comprobante text,
  created_at  timestamptz not null default now(),
  resuelto_at timestamptz
);
create index if not exists pagos_estado_idx on public.pagos (estado, created_at);

alter table public.perfiles enable row level security;
alter table public.espacios enable row level security;
alter table public.items enable row level security;
alter table public.uso_dia enable row level security;
alter table public.pagos enable row level security;

-- ---------------------------------------------------------------------
-- D. Quién soy y reglas de plan
-- ---------------------------------------------------------------------
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.perfiles p join auth.users u on u.id = p.id
    where p.id = auth.uid() and p.rol = 'admin' and not p.suspendido
      and lower(u.email) = public.admin_email() and u.email_confirmed_at is not null)
$$;
create or replace function public.is_socio() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.perfiles p where p.id = auth.uid() and p.rol = 'socio' and not p.suspendido)
$$;
create or replace function public.is_staff() returns boolean
language sql stable as $$ select public.is_admin() or public.is_socio() $$;

-- Pro vigente (el admin y los socios siempre).
create or replace function public.es_pro(uid uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select p.rol in ('admin', 'socio') or p.premium_hasta > now() from public.perfiles p where p.id = uid), false)
$$;
create or replace function public.limite(uid uuid, clave text) returns int
language sql stable security definer set search_path = '' as $$
  select (limites ->> clave)::int from public.planes where codigo = case when public.es_pro(uid) then 'pro' else 'free' end
$$;

-- Cambios del administrador: el socio puede hacerlos, pero debe escribir el motivo (queda en el registro).
create or replace function public.admin_check() returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_staff() then raise exception 'Solo el administrador'; end if;
end $$;
create or replace function public.super_check() returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'Solo el súper administrador'; end if;
end $$;
create or replace function public.edit_check(p_motivo text) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  -- G87 C: el socio (demo/vendedor) NO cambia ni borra nada; solo agrega con motivo (agrega_check).
  if public.is_admin() then return; end if;
  if public.is_socio() then raise exception 'Los socios solo pueden agregar (avisos y cuentas), no cambiar ni borrar'; end if;
  raise exception 'Solo el administrador';
end $$;
create or replace function public.agrega_check(p_motivo text) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if public.is_admin() then return; end if;
  if not public.is_socio() then raise exception 'Solo el administrador'; end if;
  if length(trim(coalesce(p_motivo, ''))) < 4 then raise exception 'Escribe el motivo (mínimo 4 letras)'; end if;
end $$;

create or replace function public.auditar(p_accion text, p_detalle text, p_motivo text default '') returns void
language sql security definer set search_path = '' as $$
  insert into public.auditoria (quien, accion, detalle, motivo, rol, quien_email)
  select auth.uid(), left(p_accion, 60), left(coalesce(p_detalle, ''), 500), left(coalesce(p_motivo, ''), 300),
         coalesce(p.rol, ''), coalesce(p.email, '')
  from (select 1) x left join public.perfiles p on p.id = auth.uid()
$$;

create or replace function public.avisar_staff(p_titulo text, p_cuerpo text, p_url text) returns void
language sql security definer set search_path = '' as $$
  insert into public.notificaciones (para, titulo, cuerpo, url)
  select p.id, left(p_titulo, 90), left(coalesce(p_cuerpo, ''), 240), coalesce(p_url, '')
  from public.perfiles p where p.rol in ('admin', 'socio') and not p.suspendido
$$;

-- Registro de cuentas: abierto con correo. El socio entra por invitación del administrador.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  meta jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  inv public.invitaciones;
  em text := lower(new.email);
  rolx text := 'usuario';
  nom text;
begin
  if em = public.admin_email() then
    insert into public.perfiles (id, email, nombre, rol) values (new.id, em, 'Administrador', 'admin') on conflict (id) do nothing;
    return new;
  end if;
  select * into inv from public.invitaciones where email = em and created_at > now() - interval '1 day';
  if inv.email is not null then
    rolx := inv.rol; nom := inv.nombre;
    delete from public.invitaciones where email = em;
  else
    nom := trim(coalesce(meta ->> 'nombre', ''));
  end if;
  insert into public.perfiles (id, email, nombre, telefono, rol, premium_hasta, prueba_usada, created_by)
  values (new.id, em, left(coalesce(nom, ''), 80), left(coalesce(inv.telefono, meta ->> 'telefono', ''), 30), rolx,
          case when rolx = 'usuario' then now() + make_interval(days => coalesce(public.cfg_int('dias_prueba'), 7)) end,
          rolx = 'usuario', inv.created_by);
  if rolx = 'usuario' then
    insert into public.espacios (owner, nombre, icono, color, modo, horario, orden) values
      (new.id, 'Trabajo', 'maletin', '#3d63ff', 'trabajo', '{"dias":[1,2,3,4,5],"desde":"09:00","hasta":"18:00"}', 1),
      (new.id, 'Personal', 'casa', '#2fcf8e', 'personal', '{}', 2);
  end if;
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users for each row execute function public.handle_new_user();

insert into public.perfiles (id, email, nombre, rol)
select u.id, lower(u.email), 'Administrador', 'admin' from auth.users u where lower(u.email) = public.admin_email()
on conflict (id) do update set rol = 'admin';

-- Lo llama SOLO el servidor antes de crear una cuenta desde el panel.
create or replace function public.preparar_cuenta(p_caller uuid, p_email text, p_nombre text, p_telefono text, p_rol text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c public.perfiles; em text := lower(trim(coalesce(p_email, '')));
begin
  select * into c from public.perfiles where id = p_caller and not suspendido;
  if c.id is null or c.rol not in ('admin', 'socio') then return jsonb_build_object('ok', false, 'error', 'Sin permiso'); end if;
  if p_rol not in ('socio', 'usuario') then return jsonb_build_object('ok', false, 'error', 'Tipo de cuenta no válido'); end if;
  if p_rol = 'socio' and c.rol <> 'admin' then return jsonb_build_object('ok', false, 'error', 'Solo el súper administrador crea socios'); end if;
  if em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then return jsonb_build_object('ok', false, 'error', 'Correo no válido'); end if;
  if trim(coalesce(p_nombre, '')) = '' then return jsonb_build_object('ok', false, 'error', 'Escribe el nombre'); end if;
  if exists (select 1 from auth.users where lower(email) = em) then return jsonb_build_object('ok', false, 'error', 'Ese correo ya tiene cuenta'); end if;
  insert into public.invitaciones (email, rol, nombre, telefono, created_by)
  values (em, p_rol, trim(p_nombre), trim(coalesce(p_telefono, '')), c.id)
  on conflict (email) do update set rol = excluded.rol, nombre = excluded.nombre, telefono = excluded.telefono,
    created_by = excluded.created_by, created_at = now();
  insert into public.auditoria (quien, accion, detalle, rol, quien_email) values (c.id, 'crear_cuenta', p_rol || ' ' || em, c.rol, c.email);
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.cancelar_invitacion(p_email text) returns void
language sql security definer set search_path = '' as $$ delete from public.invitaciones where email = lower(trim(p_email)) $$;

-- Lo llama SOLO el servidor antes de borrar una cuenta. El socio debe dar el motivo.
create or replace function public.preparar_borrado(p_caller uuid, p_id uuid, p_motivo text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c public.perfiles; t public.perfiles;
begin
  select * into c from public.perfiles where id = p_caller and not suspendido;
  if c.id is null or c.rol not in ('admin', 'socio') then return jsonb_build_object('ok', false, 'error', 'Sin permiso'); end if;
  -- G87 C: el socio no elimina nada (solo agrega).
  if c.rol = 'socio' then return jsonb_build_object('ok', false, 'error', 'Los socios no pueden eliminar cuentas'); end if;
  select * into t from public.perfiles where id = p_id;
  if t.id is null then return jsonb_build_object('ok', false, 'error', 'Cuenta no encontrada'); end if;
  if t.rol = 'admin' then return jsonb_build_object('ok', false, 'error', 'No se puede borrar al administrador'); end if;
  if t.rol = 'socio' and c.rol <> 'admin' then return jsonb_build_object('ok', false, 'error', 'Solo el súper administrador borra socios'); end if;
  insert into public.auditoria (quien, accion, detalle, motivo, rol, quien_email) values (c.id, 'borrar_cuenta', t.email, left(coalesce(p_motivo, ''), 300), c.rol, c.email);
  return jsonb_build_object('ok', true, 'ids', jsonb_build_array(t.id));
end $$;

-- ---------------------------------------------------------------------
-- E. Reglas de los registros (límites del plan, fechas automáticas)
-- ---------------------------------------------------------------------
create or replace function public.items_antes() returns trigger
language plpgsql security definer set search_path = '' as $$
declare lim int; n int;
begin
  new.updated_at := now();
  if tg_op = 'UPDATE' then new.owner := old.owner; else new.owner := coalesce(auth.uid(), new.owner); end if;
  if new.espacio_id is not null and not exists (select 1 from public.espacios e where e.id = new.espacio_id and e.owner = new.owner) then
    new.espacio_id := null;
  end if;
  if new.padre is not null and not exists (select 1 from public.items i where i.id = new.padre and i.owner = new.owner) then
    raise exception 'Registro relacionado no válido';
  end if;
  if tg_op = 'INSERT' then
    lim := public.limite(new.owner, 'items');
    if coalesce(lim, 0) > 0 then
      select count(*) into n from public.items where owner = new.owner;
      if n >= lim then raise exception 'Llegaste al límite de % registros de tu plan. Descarga y depura datos antiguos o pasa a Pro.', lim; end if;
    end if;
  end if;
  if new.tipo = 'recordatorio' and new.estado = 'abierto' and (tg_op = 'INSERT' or old.estado <> 'abierto') then
    lim := public.limite(new.owner, 'recordatorios');
    if coalesce(lim, 0) > 0 then
      select count(*) into n from public.items where owner = new.owner and tipo = 'recordatorio' and estado = 'abierto';
      if n >= lim then raise exception 'Tu plan permite % recordatorios activos. Pasa a Pro para más.', lim; end if;
    end if;
  end if;
  if new.estado in ('hecho', 'resuelto', 'lograda', 'descartada') then
    if tg_op = 'INSERT' or old.estado is distinct from new.estado then new.hecho_at := now(); end if;
  else
    new.hecho_at := null;
  end if;
  return new;
end $$;
drop trigger if exists items_antes on public.items;
create trigger items_antes before insert or update on public.items for each row execute function public.items_antes();

create or replace function public.espacios_antes() returns trigger
language plpgsql security definer set search_path = '' as $$
declare lim int; n int;
begin
  if tg_op = 'UPDATE' then new.owner := old.owner; else new.owner := coalesce(auth.uid(), new.owner); end if;
  if tg_op = 'INSERT' then
    lim := public.limite(new.owner, 'espacios');
    if coalesce(lim, 0) > 0 then
      select count(*) into n from public.espacios where owner = new.owner and not archivado;
      if n >= lim then raise exception 'Tu plan permite % espacios. Archiva uno o pasa a Pro.', lim; end if;
    end if;
  end if;
  return new;
end $$;
drop trigger if exists espacios_antes on public.espacios;
create trigger espacios_antes before insert or update on public.espacios for each row execute function public.espacios_antes();

-- ---------------------------------------------------------------------
-- F. Políticas (cada persona solo ve lo suyo; ni admin ni socios leen sus registros)
-- ---------------------------------------------------------------------
drop policy if exists "ver perfiles" on public.perfiles;
create policy "ver perfiles" on public.perfiles for select to authenticated using (id = auth.uid() or public.is_staff());
drop policy if exists "mis espacios" on public.espacios;
create policy "mis espacios" on public.espacios for all to authenticated using (owner = auth.uid()) with check (owner = auth.uid());
drop policy if exists "mis items" on public.items;
create policy "mis items" on public.items for all to authenticated using (owner = auth.uid()) with check (owner = auth.uid());
drop policy if exists "mi uso" on public.uso_dia;
create policy "mi uso" on public.uso_dia for select to authenticated using (owner = auth.uid());
drop policy if exists "mis avisos" on public.notificaciones;
create policy "mis avisos" on public.notificaciones for select to authenticated using (para = auth.uid());
drop policy if exists "leer mis avisos" on public.notificaciones;
create policy "leer mis avisos" on public.notificaciones for update to authenticated using (para = auth.uid()) with check (para = auth.uid());
drop policy if exists "borrar mis avisos" on public.notificaciones;
create policy "borrar mis avisos" on public.notificaciones for delete to authenticated using (para = auth.uid());
drop policy if exists "ver textos" on public.textos;
create policy "ver textos" on public.textos for select to anon, authenticated using (true);
drop policy if exists "ver planes" on public.planes;
create policy "ver planes" on public.planes for select to anon, authenticated using (true);

revoke all on all tables in schema public from anon;
revoke insert, update, delete, truncate on all tables in schema public from authenticated;
grant select on public.perfiles, public.notificaciones, public.textos, public.planes, public.espacios, public.items, public.uso_dia to authenticated;
grant select on public.textos, public.planes to anon;
grant insert, update, delete on public.espacios, public.items to authenticated;
grant update (leida), delete on public.notificaciones to authenticated;

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'notificaciones') then
    alter publication supabase_realtime add table public.notificaciones;
  end if;
end $$;

-- ---------------------------------------------------------------------
-- G. Cuenta, uso y descanso
-- ---------------------------------------------------------------------
create or replace function public.config_publica() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'config', (select jsonb_object_agg(clave, valor) from public.config),
    'textos', (select jsonb_object_agg(clave, valor) from public.textos),
    'planes', (select jsonb_object_agg(codigo, jsonb_build_object('nombre', nombre, 'descripcion', descripcion,
                 'limites', limites, 'beneficios', beneficios, 'duracion_dias', duracion_dias)) from public.planes))
$$;

create or replace function public.mi_cuenta() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', p.id, 'email', p.email, 'nombre', p.nombre, 'telefono', p.telefono, 'rol', p.rol,
    'suspendido', p.suspendido, 'is_admin', public.is_admin(), 'is_socio', public.is_socio(),
    'premium', public.es_pro(p.id), 'premium_hasta', p.premium_hasta, 'prefs', p.prefs, 'db_version', public.db_version())
  from public.perfiles p where p.id = auth.uid()
$$;

create or replace function public.mi_perfil_guardar(p_nombre text, p_telefono text, p_prefs jsonb default null) returns void
language plpgsql security definer set search_path = '' as $$
declare f jsonb;
begin
  if auth.uid() is null then raise exception 'Inicia sesión'; end if;
  if p_prefs is not null then
    if jsonb_typeof(p_prefs) <> 'object' or length(p_prefs::text) > 1500 then raise exception 'Datos no válidos'; end if;
    select coalesce(jsonb_object_agg(k, v), '{}') into f from jsonb_each(p_prefs) as t(k, v)
    where k in ('tz', 'limite_descanso_min', 'limite_app_min', 'pausa_cada', 'resumen_manana', 'cierre_noche', 'avisos_horario', 'color', 'tema', 'avatar', 'guia', 'wip', 'cabeza', 'cabeza_h1', 'cabeza_h2', 'insistir', 'plan_semana', 'rubro');
  end if;
  update public.perfiles set nombre = left(trim(coalesce(p_nombre, nombre)), 80), telefono = left(trim(coalesce(p_telefono, telefono)), 30),
    prefs = case when f is null then prefs else prefs || f end
  where id = auth.uid();
end $$;

-- Latido de uso (la app lo envía cada minuto mientras está abierta y visible).
create or replace function public.uso_latido(p_min int default 1) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid(); pr jsonb; tz text; loc timestamp; v_dia date; dow int; hm time; trab boolean;
  u public.uso_dia; lim_d int; lim_a int; aviso text;
begin
  if uid is null then return null; end if;
  p_min := greatest(0, least(coalesce(p_min, 1), 5));
  select p.prefs into pr from public.perfiles p where p.id = uid;
  tz := coalesce(pr ->> 'tz', 'America/Santiago');
  loc := now() at time zone tz; v_dia := loc::date; dow := extract(isodow from loc)::int; hm := loc::time;
  trab := exists (select 1 from public.espacios e where e.owner = uid and not e.archivado and e.modo = 'trabajo'
    and e.horario ? 'dias' and (e.horario -> 'dias') @> to_jsonb(dow)
    and hm >= (e.horario ->> 'desde')::time and hm < (e.horario ->> 'hasta')::time);
  insert into public.uso_dia (owner, dia, app_min, trabajo_min, descanso_min)
  values (uid, v_dia, p_min, case when trab then p_min else 0 end, case when trab then 0 else p_min end)
  on conflict (owner, dia) do update set app_min = public.uso_dia.app_min + p_min,
    trabajo_min = public.uso_dia.trabajo_min + case when trab then p_min else 0 end,
    descanso_min = public.uso_dia.descanso_min + case when trab then 0 else p_min end
  returning * into u;
  if coalesce((select (limites ->> 'descanso')::boolean from public.planes
       where codigo = case when public.es_pro(uid) then 'pro' else 'free' end), false) then
    lim_d := coalesce((pr ->> 'limite_descanso_min')::int, 60);
    lim_a := coalesce((pr ->> 'limite_app_min')::int, 180);
    if not trab and u.descanso_min >= lim_d and not (u.avisos ? 'desc') then
      if public.marcar_aviso(uid, v_dia, 'desc') then
        aviso := 'Ya llevas ' || u.descanso_min || ' min en la app fuera de tu horario de trabajo. Es hora de descansar.';
        perform public.avisar(uid, 'Hora de descansar', aviso, '/app/#hoy');
      end if;
    elsif u.app_min >= lim_a and not (u.avisos ? 'app') then
      if public.marcar_aviso(uid, v_dia, 'app') then
        aviso := 'Llevas ' || u.app_min || ' min en la app hoy. Cierra el día y desconecta un rato.';
        perform public.avisar(uid, 'Mucho tiempo en pantalla', aviso, '/app/#hoy');
      end if;
    end if;
  end if;
  return jsonb_build_object('en_trabajo', trab, 'app_min', u.app_min, 'trabajo_min', u.trabajo_min,
                            'descanso_min', u.descanso_min, 'aviso', aviso);
end $$;

create or replace function public.marcar_aviso(p_uid uuid, p_dia date, p_clave text) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.uso_dia (owner, dia, avisos) values (p_uid, p_dia, jsonb_build_object(p_clave, true))
  on conflict (owner, dia) do update set avisos = public.uso_dia.avisos || jsonb_build_object(p_clave, true)
  where not (public.uso_dia.avisos ? p_clave);
  return found;
end $$;

create or replace function public.uso_evento(p_tipo text, p_min int default 0) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := auth.uid(); tz text; d date;
begin
  if uid is null then return; end if;
  select coalesce(p.prefs ->> 'tz', 'America/Santiago') into tz from public.perfiles p where p.id = uid;
  d := (now() at time zone tz)::date;
  insert into public.uso_dia (owner, dia, aperturas, aterrizajes, foco_min) values (uid, d,
    case when p_tipo = 'apertura' then 1 else 0 end, case when p_tipo = 'aterrizaje' then 1 else 0 end,
    case when p_tipo = 'foco' then greatest(0, least(coalesce(p_min, 0), 240)) else 0 end)
  on conflict (owner, dia) do update set aperturas = public.uso_dia.aperturas + excluded.aperturas,
    aterrizajes = public.uso_dia.aterrizajes + excluded.aterrizajes, foco_min = public.uso_dia.foco_min + excluded.foco_min;
end $$;

-- Cuánto espacio ocupas tú.
create or replace function public.mi_uso() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'items', (select count(*) from public.items where owner = auth.uid()),
    'bytes', (select coalesce(sum(pg_column_size(i.*)), 0) from public.items i where i.owner = auth.uid()),
    'por_tipo', (select coalesce(jsonb_object_agg(tipo, n), '{}') from (select tipo, count(*) n from public.items where owner = auth.uid() group by tipo) x),
    'limite_items', public.limite(auth.uid(), 'items'),
    'espacios', (select count(*) from public.espacios where owner = auth.uid() and not archivado),
    'limite_espacios', public.limite(auth.uid(), 'espacios'))
$$;

-- Depurar: borra lo antiguo que ya descargaste (días cumplidos de hábitos y tareas terminadas).
create or replace function public.mi_depurar(p_dias int) returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  if auth.uid() is null then raise exception 'Inicia sesión'; end if;
  p_dias := greatest(30, coalesce(p_dias, 90));
  delete from public.items where owner = auth.uid() and (
    (tipo = 'check' and created_at < now() - make_interval(days => p_dias)) or
    (tipo in ('tarea', 'recordatorio') and estado = 'hecho' and hecho_at < now() - make_interval(days => p_dias)));
  get diagnostics n = row_count;
  delete from public.uso_dia where owner = auth.uid() and dia < current_date - 400;
  return n;
end $$;

create or replace function public.mi_borrar_datos() returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Inicia sesión'; end if;
  delete from public.items where owner = auth.uid();
  delete from public.uso_dia where owner = auth.uid();
end $$;

-- ---------------------------------------------------------------------
-- H. Plan Pro: pago por link + comprobante
-- ---------------------------------------------------------------------
-- (v3.9) El pago del Pro ahora es el del núcleo: cfx_pago_estado / cfx_pago_pedir (más abajo). La tabla pagos queda como historial.

-- ---------------------------------------------------------------------
-- I. Panel de administración
-- ---------------------------------------------------------------------
create or replace function public.admin_resumen() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.admin_check();
  return jsonb_build_object(
    'usuarios', (select count(*) from public.perfiles where rol = 'usuario'),
    'activos7', (select count(*) from public.perfiles where rol = 'usuario' and visto_at > now() - interval '7 days'),
    'nuevos7', (select count(*) from public.perfiles where rol = 'usuario' and created_at > now() - interval '7 days'),
    'pro', (select count(*) from public.perfiles where rol = 'usuario' and premium_hasta > now() and (exists
              (select 1 from public.pagos g where g.usuario = perfiles.id and g.estado = 'aprobado') or exists (select 1 from public.cfx_pagos g where g.cuenta = perfiles.id and g.estado = 'aprobado'))),
    'prueba', (select count(*) from public.perfiles where rol = 'usuario' and premium_hasta > now() and not exists
              (select 1 from public.pagos g where g.usuario = perfiles.id and g.estado = 'aprobado') and not exists (select 1 from public.cfx_pagos g where g.cuenta = perfiles.id and g.estado = 'aprobado')),
    'pagos_pendientes', (select count(*) from public.cfx_pagos where estado = 'pendiente'),
    'ingresos_mes', (select coalesce(sum(monto), 0) from public.pagos where estado = 'aprobado' and resuelto_at >= greatest(date_trunc('month', now()), public.cfx_ingresos_desde()))
                  + (select coalesce(sum(monto), 0) from public.cfx_pagos where estado = 'aprobado' and resuelto >= greatest(date_trunc('month', now()), public.cfx_ingresos_desde())),
    'socios', (select count(*) from public.perfiles where rol = 'socio'));
end $$;

create or replace function public.admin_usuarios(p_buscar text default '') returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare b text := '%' || lower(trim(coalesce(p_buscar, ''))) || '%';
begin
  perform public.admin_check();
  return (select coalesce(jsonb_agg(x order by x.created_at desc), '[]') from (
    select p.id, p.email, p.nombre, p.rol, p.premium_hasta, p.suspendido, p.visto_at, p.created_at, p.telefono,
           (select count(*) from public.items i where i.owner = p.id) as registros
    from public.perfiles p where lower(p.email) like b or lower(p.nombre) like b
    order by p.created_at desc limit 100) x);
end $$;

create or replace function public.admin_premium(p_id uuid, p_dias int, p_motivo text default '') returns void
language plpgsql security definer set search_path = '' as $$
declare h timestamptz; nom text;
begin
  perform public.edit_check(p_motivo);
  update public.perfiles set premium_hasta = case when coalesce(p_dias, 0) <= 0 then now()
      else greatest(coalesce(premium_hasta, now()), now()) + make_interval(days => p_dias) end
  where id = p_id and rol = 'usuario' returning premium_hasta, email into h, nom;
  if not found then raise exception 'Usuario no encontrado'; end if;
  perform public.avisar(p_id, case when p_dias > 0 then 'Pro activado' else 'Tu Pro terminó' end,
    case when p_dias > 0 then 'Activo hasta el ' || to_char(h at time zone 'America/Santiago', 'DD/MM/YYYY') else 'Volviste a la versión gratis. Tus datos siguen intactos.' end, '/app/');
  perform public.auditar('premium', nom || ': ' || case when p_dias > 0 then '+' || p_dias || ' días' else 'quitado' end, p_motivo);
end $$;

create or replace function public.admin_suspender(p_id uuid, p_suspender boolean, p_motivo text default '') returns void
language plpgsql security definer set search_path = '' as $$
declare nom text;
begin
  perform public.edit_check(p_motivo);
  update public.perfiles set suspendido = p_suspender where id = p_id and rol <> 'admin' returning email into nom;
  if not found then raise exception 'Usuario no encontrado'; end if;
  perform public.auditar(case when p_suspender then 'suspender' else 'reactivar' end, nom, p_motivo);
end $$;

-- G153 · 🤝 Usuario ⇄ Socio (solo el súper admin). Nunca al admin ni a uno mismo. Al pasar a socio se quita el Pro
-- de prueba (sin pagos aprobados; el socio ya cuenta como Pro en es_pro). Sus datos no se tocan.
create or replace function public.admin_cambiar_rol(p_id uuid, p_rol text, p_motivo text default '') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t public.perfiles;
begin
  perform public.super_check();
  if p_rol is null or p_rol not in ('socio', 'usuario') then raise exception 'Tipo de cuenta no válido'; end if;
  if p_id is null or p_id = auth.uid() then raise exception 'No puedes cambiar tu propia cuenta'; end if;
  select * into t from public.perfiles where id = p_id for update;
  if t.id is null then raise exception 'Usuario no encontrado'; end if;
  if t.rol = 'admin' then raise exception 'No se puede cambiar al administrador'; end if;
  if t.rol = p_rol then return jsonb_build_object('ok', true, 'rol', p_rol, 'sin_cambio', true); end if;
  update public.perfiles set rol = p_rol,
    premium_hasta = case when p_rol = 'socio' and not exists (select 1 from public.pagos g where g.usuario = p_id and g.estado = 'aprobado')
                          and not exists (select 1 from public.cfx_pagos g where g.cuenta = p_id and g.estado = 'aprobado') then null else premium_hasta end,
    aviso_venc_para = null, aviso_vencido_para = null
  where id = p_id;
  perform public.auditar('cambiar_rol', t.rol || '→' || p_rol || ' ' || t.email, p_motivo);
  perform public.avisar(p_id, case when p_rol = 'socio' then '🤝 Ahora eres socio' else 'Tu cuenta ahora es de usuario' end,
    case when p_rol = 'socio' then 'Al entrar verás el panel de administración.' else 'Al entrar verás tu app. Tus datos siguen intactos.' end,
    case when p_rol = 'socio' then '/admin/' else '/app/' end);
  return jsonb_build_object('ok', true, 'rol', p_rol);
end $$;
revoke all on function public.admin_cambiar_rol(uuid, text, text) from public, anon;
grant execute on function public.admin_cambiar_rol(uuid, text, text) to authenticated;

create or replace function public.admin_plan_guardar(p_codigo text, p_nombre text, p_descripcion text, p_limites jsonb,
  p_beneficios jsonb, p_duracion int, p_motivo text default '') returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.edit_check(p_motivo);
  if jsonb_typeof(p_limites) <> 'object' or jsonb_typeof(p_beneficios) <> 'array' then raise exception 'Datos no válidos'; end if;
  update public.planes set nombre = left(trim(p_nombre), 40), descripcion = left(coalesce(p_descripcion, ''), 300),
    limites = p_limites, beneficios = p_beneficios, duracion_dias = greatest(1, least(coalesce(p_duracion, 30), 3650))
  where codigo = p_codigo;
  if not found then raise exception 'Plan no encontrado'; end if;
  perform public.auditar('plan', p_codigo || ' ' || p_limites::text, p_motivo);
end $$;

create or replace function public.admin_config_guardar(p_clave text, p_valor jsonb, p_motivo text default '') returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.edit_check(p_motivo);
  if p_clave not in ('dias_prueba', 'dias_aviso_vencimiento', 'dias_comprobantes', 'soporte_whatsapp',
                     'limite_db_mb', 'auditoria_max', 'version_liberada', 'version_min', 'apps_imagenes') then
    raise exception 'Ajuste no válido';
  end if;
  -- Liberar versiones (o exigir una mínima) solo lo hace el súper administrador, con formato 3.3 o 3.3.1.
  if p_clave in ('version_liberada', 'version_min') then
    perform public.super_check();
    if jsonb_typeof(p_valor) not in ('string', 'number') or (p_valor #>> '{}') !~ '^\d{1,3}(\.\d{1,3}){1,2}$' then raise exception 'Versión inválida (usa 3.3 o 3.3.1)'; end if;
    p_valor := to_jsonb(p_valor #>> '{}');
  end if;
  -- G85: imagen de cada app en la caja de apps del CM ({ id: imagen chica }).
  if p_clave = 'apps_imagenes' then
    if jsonb_typeof(p_valor) <> 'object' or (select count(*) from jsonb_object_keys(p_valor)) > 12
       or exists (select 1 from jsonb_each(p_valor) e where e.key !~ '^[a-z]{2,20}$' or jsonb_typeof(e.value) <> 'string'
                  or (e.value #>> '{}') !~ '^data:image/(png|jpeg|webp);base64,' or length(e.value #>> '{}') > 80000) then
      raise exception 'Imagen no válida (usa una foto chica JPG o PNG)';
    end if;
  end if;
  insert into public.config (clave, valor) values (p_clave, p_valor) on conflict (clave) do update set valor = excluded.valor;
  perform public.auditar('ajuste', p_clave || ' = ' || p_valor::text, p_motivo);
end $$;

-- G93 📣 Anuncios (G87 D): campañas maestras del CM (Campaña → Conjuntos → Anuncios). Al publicar, el CM las copia a cada app elegida
-- con cfx_anuncios_publicar (núcleo). Solo promos propias. Socio: puede AGREGAR una campaña con motivo; cambiar/borrar = admin.
create table if not exists public.cm_campanas (
  id uuid primary key default gen_random_uuid(), nombre text not null check (length(nombre) between 1 and 60),
  objetivo text not null default 'vender' check (objetivo in ('vender', 'seguidores', 'comentarios', 'compartidos', 'avisar')),
  apps text[] not null default '{}', desde date, hasta date, activa boolean not null default true,
  conjuntos jsonb not null default '[]' check (jsonb_typeof(conjuntos) = 'array' and length(conjuntos::text) <= 1500000),
  publicada timestamptz, creado timestamptz not null default now(), actualizado timestamptz not null default now());
alter table public.cm_campanas enable row level security;
revoke all on public.cm_campanas from anon, authenticated;
create or replace function public.cm_campanas() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform public.admin_check();
  return coalesce((select jsonb_agg(to_jsonb(c) order by c.creado desc) from public.cm_campanas c), '[]');
end $$;
create or replace function public.cm_campana_guardar(p jsonb, p_motivo text default '') returns uuid
language plpgsql security definer set search_path = '' as $$
declare i uuid := nullif(p ->> 'id', '')::uuid; c jsonb := coalesce(p -> 'conjuntos', '[]'); ap text[];
begin
  if i is not null and exists (select 1 from public.cm_campanas where id = i) then perform public.edit_check(p_motivo); else perform public.agrega_check(p_motivo); i := null; end if;
  if jsonb_typeof(c) <> 'array' or jsonb_array_length(c) > 10 or (select coalesce(sum(jsonb_array_length(coalesce(x -> 'anuncios', '[]'))), 0) from jsonb_array_elements(c) x) > 30 then
    raise exception 'Máximo 10 conjuntos y 30 anuncios por campaña';
  end if;
  select coalesce(array_agg(a), '{}') into ap from jsonb_array_elements_text(coalesce(p -> 'apps', '[]')) a where a in ('cm', 'aplicaciones', 'barberia', 'billetera', 'bicitaller', 'estaciona');
  if i is null then
    insert into public.cm_campanas (nombre, objetivo, apps, desde, hasta, activa, conjuntos)
    values (left(trim(coalesce(p ->> 'nombre', '')), 60), coalesce(nullif(p ->> 'objetivo', ''), 'vender'), ap, nullif(p ->> 'desde', '')::date, nullif(p ->> 'hasta', '')::date,
            coalesce((p ->> 'activa')::boolean, true), c) returning id into i;
  else
    update public.cm_campanas set nombre = left(trim(coalesce(p ->> 'nombre', '')), 60), objetivo = coalesce(nullif(p ->> 'objetivo', ''), 'vender'), apps = ap,
      desde = nullif(p ->> 'desde', '')::date, hasta = nullif(p ->> 'hasta', '')::date, activa = coalesce((p ->> 'activa')::boolean, true), conjuntos = c, actualizado = now() where id = i;
  end if;
  perform public.auditar('anuncios', 'Campaña ' || left(coalesce(p ->> 'nombre', ''), 60), p_motivo);
  return i;
end $$;
create or replace function public.cm_campana_publicada(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.agrega_check('publicar campaña');
  update public.cm_campanas set publicada = now() where id = p_id;
end $$;
create or replace function public.cm_campana_borrar(p_id uuid, p_motivo text default '') returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.edit_check(p_motivo);
  delete from public.cm_campanas where id = p_id;
  perform public.auditar('anuncios', 'Campaña borrada', p_motivo);
end $$;
revoke all on function public.cm_campanas(), public.cm_campana_guardar(jsonb, text), public.cm_campana_publicada(uuid), public.cm_campana_borrar(uuid, text) from public, anon;
grant execute on function public.cm_campanas(), public.cm_campana_guardar(jsonb, text), public.cm_campana_publicada(uuid), public.cm_campana_borrar(uuid, text) to authenticated;

create or replace function public.admin_texto_guardar(p_clave text, p_valor text, p_motivo text default '') returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.edit_check(p_motivo);
  update public.textos set valor = left(coalesce(p_valor, ''), 2000) where clave = p_clave;
  if not found then raise exception 'Texto no encontrado'; end if;
  perform public.auditar('texto', p_clave, p_motivo);
end $$;

create or replace function public.admin_aviso(p_destino text, p_titulo text, p_cuerpo text, p_motivo text default '') returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  perform public.agrega_check(p_motivo);
  if trim(coalesce(p_titulo, '')) = '' then raise exception 'Escribe el título'; end if;
  insert into public.notificaciones (para, titulo, cuerpo, url)
  select p.id, left(p_titulo, 90), left(coalesce(p_cuerpo, ''), 240), ''
  from public.perfiles p where not p.suspendido and p.rol = 'usuario'
    and (p_destino = 'todos' or (p_destino = 'pro' and p.premium_hasta > now()) or (p_destino = 'gratis' and (p.premium_hasta is null or p.premium_hasta <= now())));
  get diagnostics n = row_count;
  perform public.auditar('aviso', p_destino || ': ' || p_titulo, p_motivo);
  return n;
end $$;

create or replace function public.admin_push_claves(p_publica text, p_privada text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.super_check();
  if p_publica !~ '^[A-Za-z0-9_-]{80,100}$' or p_privada !~ '^[A-Za-z0-9_-]{40,50}$' then raise exception 'Claves no válidas'; end if;
  insert into public.secretos (clave, valor) values ('vapid_privada', p_privada) on conflict (clave) do update set valor = excluded.valor;
  insert into public.config (clave, valor) values ('vapid_publica', to_jsonb(p_publica)) on conflict (clave) do update set valor = excluded.valor;
  delete from public.push_subs where true;
  perform public.auditar('push', 'claves nuevas');
end $$;

-- Registro de cambios: se descarga (CSV) y luego el administrador lo vacía para no ocupar espacio.
create or replace function public.admin_auditoria(p_limite int default 5000) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.admin_check();
  return (select coalesce(jsonb_agg(x order by x.id desc), '[]') from (
    select id, created_at, quien_email, rol, accion, detalle, motivo from public.auditoria
    order by id desc limit greatest(1, least(coalesce(p_limite, 5000), 20000))) x);
end $$;

create or replace function public.auditoria_vaciar(p_hasta_id bigint) returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  perform public.super_check();
  delete from public.auditoria where id <= p_hasta_id;
  get diagnostics n = row_count;
  perform public.auditar('auditoria_vaciada', n || ' filas');
  return n;
end $$;

-- v3.9: Respaldo y limpieza (funciones comunes cfx_*: las usa Apps → Respaldo y limpieza, igual en las 6 apps).
create or replace function public.cfx_respaldo() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.admin_check();
  return jsonb_build_object(
    'Cuentas', (select coalesce(jsonb_agg(x order by x.creada), '[]') from (select p.email as correo, p.nombre, p.telefono, p.rol,
      p.premium_hasta as pro_hasta, p.suspendido, p.visto_at as visto, p.created_at as creada,
      (select count(*) from public.items i where i.owner = p.id) as registros from public.perfiles p) x),
    'Pagos', (select coalesce(jsonb_agg(x order by x.fecha), '[]') from (select g.created_at as fecha, p.email as correo, g.plan, g.monto, g.estado,
      g.resuelto_at as resuelto, (g.comprobante is not null) as con_comprobante from public.pagos g join public.perfiles p on p.id = g.usuario) x),
    'Registro', (select coalesce(jsonb_agg(x order by x.id), '[]') from (select id, created_at as fecha, quien_email as quien, rol, accion, detalle, motivo from public.auditoria) x),
    'Ajustes', (select coalesce(jsonb_agg(jsonb_build_object('clave', clave, 'valor', valor #>> '{}') order by clave), '[]') from public.config),
    'Textos', (select coalesce(jsonb_agg(jsonb_build_object('clave', clave, 'texto', valor) order by clave), '[]') from public.textos),
    'Planes', (select coalesce(jsonb_agg(jsonb_build_object('codigo', codigo, 'nombre', nombre, 'limites', limites, 'dias', duracion_dias)), '[]') from public.planes));
end $$;

create or replace function public.cfx_limpieza_app() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.admin_check();
  return jsonb_build_array(
    jsonb_build_object('clave', 'comprobantes', 'titulo', 'Comprobantes revisados', 'detalle', 'Fotos de pagos ya aprobados o rechazados.',
      'filas', (select count(*) from public.pagos where comprobante is not null and estado <> 'pendiente')),
    jsonb_build_object('clave', 'pagos', 'titulo', 'Pagos resueltos antiguos', 'detalle', 'Más de 1 año (descarga el respaldo antes).',
      'filas', (select count(*) from public.pagos where estado <> 'pendiente' and coalesce(resuelto_at, created_at) < now() - interval '365 days')),
    jsonb_build_object('clave', 'avisos', 'titulo', 'Avisos', 'detalle', 'Más de 30 días (se borran solos cada día).',
      'filas', (select count(*) from public.notificaciones where created_at < now() - interval '30 days')),
    jsonb_build_object('clave', 'registro', 'titulo', 'Registro de cambios', 'detalle', 'Más de 1 año.',
      'filas', (select count(*) from public.auditoria where created_at < now() - interval '365 days')));
end $$;

create or replace function public.cfx_limpiar_app(p_clave text) returns int
language plpgsql security definer set search_path = '' as $$
declare n int := 0;
begin
  perform public.super_check();
  if p_clave = 'comprobantes' then
    update public.pagos set comprobante = null where comprobante is not null and estado <> 'pendiente';
  elsif p_clave = 'pagos' then
    delete from public.pagos where estado <> 'pendiente' and coalesce(resuelto_at, created_at) < now() - interval '365 days';
  elsif p_clave = 'avisos' then
    delete from public.notificaciones where created_at < now() - interval '30 days';
  elsif p_clave = 'registro' then
    delete from public.auditoria where created_at < now() - interval '365 days';
  else raise exception 'Opción no válida';
  end if;
  get diagnostics n = row_count;
  perform public.auditar('limpieza', p_clave || ': ' || n || ' filas');
  return n;
end $$;

-- Espacio consumido en el servidor.
create or replace function public.admin_uso() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.admin_check();
  return jsonb_build_object(
    'db_bytes', pg_database_size(current_database()),
    'limite_bytes', coalesce(public.cfg_int('limite_db_mb'), 500)::bigint * 1048576,
    'usuarios', (select count(*) from auth.users),
    'auditoria_filas', (select count(*) from public.auditoria),
    'auditoria_max', coalesce(public.cfg_int('auditoria_max'), 2000),
    'tablas', (select coalesce(jsonb_agg(jsonb_build_object('tabla', c.relname, 'bytes', pg_total_relation_size(c.oid),
                 'filas', greatest(c.reltuples, 0)::bigint) order by pg_total_relation_size(c.oid) desc), '[]')
               from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind = 'r'));
end $$;

-- ---------------------------------------------------------------------
-- J. Piloto automático (cron cada 5 minutos)
--   · recordatorios · resumen de la mañana · inicio y fin del horario de trabajo
--   · cierre del día · vencimiento de Pro · limpieza diaria
-- ---------------------------------------------------------------------
create or replace function public.tareas_periodicas(p_ahora timestamptz default now()) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  r record; e record; loc timestamp; hoy_l date; hm time; dow int; n1 int; n2 int; top text; hay boolean;
  recs int := 0; avisos int := 0; dias_av int := coalesce(public.cfg_int('dias_aviso_vencimiento'), 3);
begin
  -- 1. Recordatorios que ya tocan.
  for r in select id, owner, titulo, cuerpo, repite, aviso_at from public.items
           where tipo = 'recordatorio' and estado = 'abierto' and aviso_at <= now() order by aviso_at limit 500 for update skip locked
  loop
    perform public.avisar(r.owner, 'Recordatorio: ' || r.titulo, r.cuerpo, '/app/#hoy?item=' || r.id);
    recs := recs + 1;
    if r.repite = '' then
      update public.items set estado = 'avisado' where id = r.id;
    elsif r.repite = 'mensual' then
      update public.items set aviso_at = r.aviso_at + interval '1 month' * greatest(1, ceil(extract(epoch from now() - r.aviso_at) / 2592000.0)::int) where id = r.id;
    else
      update public.items set aviso_at = r.aviso_at + (case when r.repite = 'semanal' then 7 else 1 end)
        * greatest(1, ceil(extract(epoch from now() - r.aviso_at) / (86400.0 * case when r.repite = 'semanal' then 7 else 1 end))::int) * interval '1 day' where id = r.id;
    end if;
  end loop;

  -- 2. Avisos según la hora local de cada persona (solo quienes usaron la app el último mes).
  for r in select p.id, p.prefs, coalesce(p.prefs ->> 'tz', 'America/Santiago') as tz from public.perfiles p
           where not p.suspendido and p.visto_at > now() - interval '30 days'
  loop
    loc := p_ahora at time zone r.tz; hoy_l := loc::date; hm := loc::time; dow := extract(isodow from loc)::int;

    if hm >= '08:00' and hm < '08:15' and coalesce(r.prefs ->> 'resumen_manana', 'true') <> 'false' then
      if public.marcar_aviso(r.id, hoy_l, 'manana') then
        select count(*) into n1 from public.items where owner = r.id and tipo = 'tarea' and estado <> 'hecho' and fecha <= hoy_l;
        select count(*) into n2 from public.items where owner = r.id and tipo = 'recordatorio' and estado = 'abierto' and aviso_at::date = hoy_l;
        select titulo into top from public.items where owner = r.id and tipo = 'tarea' and estado <> 'hecho' and fecha <= hoy_l
          order by prioridad desc, created_at limit 1;
        perform public.avisar(r.id, 'Buenos días',
          case when n1 + n2 = 0 then 'Sin pendientes para hoy. Elige tu Top 3 y empieza con calma.'
               else 'Hoy: ' || n1 || ' tareas y ' || n2 || ' recordatorios. Empieza por: ' || coalesce(top, 'lo más importante') end, '/app/#hoy');
        avisos := avisos + 1;
      end if;
    end if;

    -- v3.6/3.7: lo de mañana (tareas, recordatorios y pedidos por entregar) se avisa hoy a las 08:00.
    if hm >= '08:00' and hm < '08:15' then
      select count(*), string_agg(t, ', ') into n1, top from (
        select case when tipo = 'pedido' then 'entregar pedido de ' || titulo else titulo end as t from public.items
        where owner = r.id and estado not in ('hecho', 'resuelto')
          and ((tipo in ('tarea', 'pedido') and fecha = hoy_l + 1) or (tipo = 'recordatorio' and (aviso_at at time zone r.tz)::date = hoy_l + 1))
        order by coalesce(datos ->> 'hora', to_char(aviso_at at time zone r.tz, 'HH24:MI'), '99'), created_at limit 4) x;
      if n1 > 0 and public.marcar_aviso(r.id, hoy_l, 'manana_sig') then
        select count(*) into n2 from public.items where owner = r.id and estado not in ('hecho', 'resuelto')
          and ((tipo in ('tarea', 'pedido') and fecha = hoy_l + 1) or (tipo = 'recordatorio' and (aviso_at at time zone r.tz)::date = hoy_l + 1));
        perform public.avisar(r.id, 'Mañana tienes ' || n2 || case when n2 = 1 then ' cosa' else ' cosas' end, top || case when n2 > 4 then '…' else '' end, '/app/#hoy');
        avisos := avisos + 1;
      end if;
    end if;
    -- Lo de hoy con hora: 1 hora antes y, si no lo tachas, insiste a los 15 minutos y a la hora (con botones Listo / 1 hora más).
    for e in select id, tipo, titulo, coalesce(datos ->> 'hora', to_char(aviso_at at time zone r.tz, 'HH24:MI')) as h from public.items
             where owner = r.id and estado not in ('hecho', 'resuelto')
               and ((tipo in ('tarea', 'pedido') and fecha = hoy_l and datos ->> 'hora' ~ '^\d\d:\d\d$')
                 or (tipo = 'recordatorio' and (aviso_at at time zone r.tz)::date = hoy_l))
    loop
      if hm < e.h::time and hm >= greatest('00:00'::time, e.h::time - interval '1 hour') and e.h::time - hm <= interval '1 hour' then
        if public.marcar_aviso(r.id, hoy_l, 'h1' || e.id || e.h) then
          perform public.avisar(r.id, case when e.tipo = 'pedido' then 'En 1 hora: entregar pedido de ' else 'En 1 hora: ' end || e.titulo, 'A las ' || e.h || '.', '/app/#hoy?item=' || e.id); avisos := avisos + 1;
        end if;
      elsif coalesce(r.prefs ->> 'insistir', 'true') <> 'false' and hm >= e.h::time + interval '15 minutes' and hm < e.h::time + interval '1 hour' and e.h::time < '23:00' then
        if public.marcar_aviso(r.id, hoy_l, 'i1' || e.id || e.h) then
          perform public.avisar(r.id, '¿Lo hiciste? ' || e.titulo, 'Era a las ' || e.h || '. Tócalo como listo o dale 1 hora más.', '/app/#hoy?item=' || e.id); avisos := avisos + 1;
        end if;
      elsif coalesce(r.prefs ->> 'insistir', 'true') <> 'false' and hm >= e.h::time + interval '1 hour' and e.h::time < '22:45' then
        if public.marcar_aviso(r.id, hoy_l, 'i2' || e.id || e.h) then
          perform public.avisar(r.id, 'Sigue pendiente: ' || e.titulo, 'Era a las ' || e.h || '. Si ya está, márcalo como listo.', '/app/#hoy?item=' || e.id); avisos := avisos + 1;
        end if;
      end if;
    end loop;
    -- "Vacía tu cabeza": 2 veces al día te pregunta si hay algo que anotar (abre directo el botón +).
    if coalesce(r.prefs ->> 'cabeza', 'true') <> 'false' then
      for top in select unnest(array[coalesce(nullif(r.prefs ->> 'cabeza_h1', ''), '13:00'), coalesce(nullif(r.prefs ->> 'cabeza_h2', ''), '20:30')]) loop
        if top ~ '^\d\d:\d\d$' and hm >= top::time and hm < top::time + interval '15 minutes' and public.marcar_aviso(r.id, hoy_l, 'cab' || top) then
          perform public.avisar(r.id, '¿Algo que anotar?', 'Un pedido, una idea, algo que te pidieron… Anótalo ahora y te lo recuerdo yo.', '/app/#nuevo'); avisos := avisos + 1;
        end if;
      end loop;
    end if;
    -- Plan de la semana: domingo 20:00.
    if dow = 7 and hm >= '20:00' and hm < '20:15' and coalesce(r.prefs ->> 'plan_semana', 'true') <> 'false' and public.marcar_aviso(r.id, hoy_l, 'semana') then
      select count(*) filter (where tipo = 'pedido'), count(*) filter (where tipo <> 'pedido') into n1, n2 from public.items
        where owner = r.id and estado not in ('hecho', 'resuelto') and tipo in ('tarea', 'pedido') and fecha between hoy_l + 1 and hoy_l + 7;
      if n1 + n2 > 0 then
        perform public.avisar(r.id, 'Tu semana', n1 || ' pedidos por entregar y ' || n2 || ' tareas. Revisa Hoy → Próximos días y parte liviano el lunes.', '/app/#hoy'); avisos := avisos + 1;
      end if;
    end if;

    if coalesce(r.prefs ->> 'avisos_horario', 'true') <> 'false' then
      for e in select id, nombre, horario from public.espacios
               where owner = r.id and modo = 'trabajo' and not archivado and horario ? 'dias' and (horario -> 'dias') @> to_jsonb(dow)
                 and (horario ->> 'desde') ~ '^\d\d:\d\d$' and (horario ->> 'hasta') ~ '^\d\d:\d\d$'
      loop
        if hm >= (e.horario ->> 'desde')::time and hm < (e.horario ->> 'desde')::time + interval '15 minutes' then
          if public.marcar_aviso(r.id, hoy_l, 'ini' || e.id) then
            perform public.avisar(r.id, 'Empieza tu horario: ' || e.nombre, 'Revisa tu Top 3 y elige una sola cosa para partir.', '/app/#hoy'); avisos := avisos + 1;
          end if;
        elsif hm >= (e.horario ->> 'hasta')::time and hm < (e.horario ->> 'hasta')::time + interval '15 minutes' then
          if public.marcar_aviso(r.id, hoy_l, 'fin' || e.id) then
            perform public.avisar(r.id, 'Terminó tu horario: ' || e.nombre, 'Anota dónde quedaste, cierra y desconecta. Lo que falta, mañana.', '/app/#hoy'); avisos := avisos + 1;
          end if;
        end if;
      end loop;
    end if;

    if hm >= '21:00' and hm < '21:15' and coalesce(r.prefs ->> 'cierre_noche', 'true') <> 'false' then
      select exists (select 1 from public.items where owner = r.id and tipo = 'diario' and fecha = hoy_l) into hay;
      if not hay and public.marcar_aviso(r.id, hoy_l, 'noche') then
        perform public.avisar(r.id, 'Cierra el día', 'Dos minutos: anota un logro y cómo te sentiste. Mañana empiezas liviano.', '/app/#diario'); avisos := avisos + 1;
      end if;
    end if;
  end loop;

  -- 3. Vencimiento del Pro.
  for r in select id, premium_hasta from public.perfiles where rol = 'usuario' and premium_hasta > now()
           and premium_hasta < now() + make_interval(days => dias_av) and aviso_venc_para is distinct from premium_hasta
  loop
    perform public.avisar(r.id, 'Tu Pro está por vencer', 'Vence el ' || to_char(r.premium_hasta at time zone 'America/Santiago', 'DD/MM/YYYY') || '. Tus datos no se pierden.', '/app/#mas');
    update public.perfiles set aviso_venc_para = r.premium_hasta where id = r.id;
  end loop;
  for r in select id, premium_hasta from public.perfiles where rol = 'usuario' and premium_hasta < now()
           and premium_hasta > now() - interval '2 days' and aviso_vencido_para is distinct from premium_hasta
  loop
    perform public.avisar(r.id, 'Tu Pro terminó', 'Volviste a la versión gratis. Todo lo tuyo sigue ahí.', '/app/#mas');
    update public.perfiles set aviso_vencido_para = r.premium_hasta where id = r.id;
  end loop;

  -- 4. Limpieza diaria (06:00 UTC).
  if extract(hour from p_ahora at time zone 'utc') = 6 and extract(minute from p_ahora at time zone 'utc') < 5 then
    delete from public.notificaciones where created_at < now() - interval '30 days';
    -- v3.9: aviso antes del borrado automático (máximo uno por semana; cuenta lo que se borra en los próximos 9 días,
    -- así todo lo que se borra se avisó con al menos 2 días de anticipación).
    for r in select n.para, count(*) as n from public.notificaciones n join public.perfiles p on p.id = n.para
             where n.created_at < now() - interval '21 days' and (p.aviso_limpieza_at is null or p.aviso_limpieza_at < now() - interval '7 days')
             group by n.para having min(n.created_at) < now() - interval '28 days'
    loop
      perform public.avisar(r.para, 'Limpieza automática', case when r.n = 1 then '1 aviso antiguo se borra solo' else r.n || ' avisos antiguos se borran solos' end || ' en los próximos días (se guardan 30 días). No tienes que hacer nada.', '');
      update public.perfiles set aviso_limpieza_at = now() where id = r.para;
    end loop;
    update public.pagos set comprobante = null where comprobante is not null and created_at < now() - make_interval(days => coalesce(public.cfg_int('dias_comprobantes'), 30));
    delete from public.uso_dia where dia < current_date - 400;
    if (select count(*) from public.auditoria) > coalesce(public.cfg_int('auditoria_max'), 2000) then
      perform public.avisar_staff('Registro de cambios lleno', 'Descárgalo y vacíalo desde Administración → Servidor para liberar espacio.', '/admin/#servidor');
    end if;
  end if;
  return jsonb_build_object('recordatorios', recs, 'avisos', avisos);
end $$;

-- v3.7: botones de la notificación ("Listo" / "1 hora más"). La notificación es la llave: solo quien la recibió
-- conoce su id, y solo sirve para el registro de esa misma persona y durante 3 días.
create or replace function public.notif_accion(p_notif uuid, p_accion text) returns text
language plpgsql security definer set search_path = '' as $$
declare n record; it record; tz text; loc timestamp;
begin
  select * into n from public.notificaciones where id = p_notif and created_at > now() - interval '3 days';
  if n.id is null or n.url !~ 'item=[0-9a-f-]{36}' then return 'no'; end if;
  select * into it from public.items where id = substring(n.url from 'item=([0-9a-f-]{36})')::uuid and owner = n.para;
  if it.id is null then return 'no'; end if;
  update public.notificaciones set leida = true where id = n.id;
  if p_accion = 'hecho' then
    update public.items set estado = 'hecho' where id = it.id;
    return 'hecho';
  elsif p_accion = 'mas1h' then
    select coalesce(prefs ->> 'tz', 'America/Santiago') into tz from public.perfiles where id = n.para;
    loc := (now() + interval '1 hour') at time zone tz;
    if it.tipo = 'recordatorio' then
      update public.items set aviso_at = now() + interval '1 hour', estado = 'abierto' where id = it.id;
    else
      update public.items set fecha = loc::date, datos = datos || jsonb_build_object('hora', to_char(loc, 'HH24:MI')) where id = it.id;
    end if;
    return 'mas1h';
  end if;
  return 'no';
end $$;

-- ---------------------------------------------------------------------
-- J2. Actualización automática (v3.6): cada 10 minutos la base revisa GitHub (rama main).
--   · Si hay una base nueva (version.json → "bd"), descarga y ejecuta este mismo instalar.sql (no borra datos).
--   · La app la liberas tú desde el panel cuando la pruebes (no se libera sola).
--   Si algo falla, no cambia nada y lo vuelve a intentar en la siguiente vuelta.
-- ---------------------------------------------------------------------
create or replace function public.auto_actualizar() returns text
language plpgsql security definer set search_path = '' as $$
declare
  base constant text := 'https://raw.githubusercontent.com/CodeFixService/SaaS/main/';
  marca text := '?t=' || extract(epoch from now())::bigint; j jsonb; v_bd text; v_app text; codigo text; lib text;
  re constant text := '^[0-9]+(\.[0-9]+)*$';
begin
  execute 'select content from extensions.http_get($1)' into codigo using base || 'version.json' || marca;
  j := codigo::jsonb; v_bd := j ->> 'bd'; v_app := j ->> 'version';
  if v_bd ~ re and string_to_array(v_bd, '.')::int[] > string_to_array(public.db_version(), '.')::int[] then
    execute 'select content from extensions.http_get($1)' into codigo using base || 'supabase/instalar.sql' || marca;
    if codigo is null or position('function public.db_version()' in codigo) = 0 then return 'instalar.sql no disponible'; end if;
    execute codigo;
    perform public.auditar('version', 'Base actualizada sola a la v' || public.db_version());
    return 'base actualizada a ' || public.db_version();
  end if;
  -- La app NO se libera sola: la liberas tú desde el panel (Actualizar la app → Liberar) después de probarla.
  return 'al día';
exception when others then
  return 'sin cambios: ' || sqlerrm;
end $$;
do $$
begin
  create extension if not exists http with schema extensions;
  perform cron.unschedule(jobid) from cron.job where jobname in ('cm-auto', 'cf-pedidos', 'bt-tareas');  -- cf-pedidos: tarea vieja (pedidos_tareas ya no existe)
  perform cron.schedule('cm-auto', '*/10 * * * *', 'select public.auto_actualizar()');
  perform cron.schedule('bt-tareas', '*/5 * * * *', 'select public.tareas_periodicas()');  -- antes solo en cron.sql (A4: un solo instalador)
exception when others then
  raise notice 'Tareas automáticas no activadas (%). Activa pg_cron en Supabase → Database → Extensions y vuelve a correr este archivo.', sqlerrm;
end $$;
-- G99 a ⚡ Dónde avisa Mercado Pago (núcleo cfx_mp_notif): esta misma función "servidor".
create or replace function public.cfx_mp_aviso_url_app() returns text language sql immutable as $f$ select 'https://vqevujjraisrcoirswuq.supabase.co/functions/v1/servidor' $f$;
revoke all on function public.cfx_mp_aviso_url_app() from public, anon, authenticated;
-- Push de la campanita cada minuto (sin él no llegan las notificaciones).
do $$
begin
  create extension if not exists pg_net with schema extensions;
  perform cron.unschedule(jobid) from cron.job where jobname = 'bt-push';
  perform cron.schedule('bt-push', '* * * * *', $c$
  select net.http_post(
    url := 'https://vqevujjraisrcoirswuq.supabase.co/functions/v1/servidor',
    headers := '{"Content-Type": "application/json", "Authorization": "Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InZxZXZ1ampyYWlzcmNvaXJzd3VxIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTIzMzk3NzMsImV4cCI6MjEwNzkxNTc3M30.XHeUtKmMJ5sSMCeGCzYnsYS3xQwPYrDwuylw3p7ICFk"}'::jsonb,
    body := '{}'::jsonb)
$c$);
exception when others then
  raise notice 'Push automático no activado (%). Activa pg_net en Supabase → Database → Extensions.', sqlerrm;
end $$;



-- ---------------------------------------------------------------------
-- K. Permisos de las funciones
-- ---------------------------------------------------------------------
do $$
declare r record;
begin
  for r in select p.oid::regprocedure as f, p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.prokind = 'f' and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
  loop
    execute 'revoke execute on function ' || r.f || ' from public, anon, authenticated';
    if r.proname in ('preparar_cuenta', 'cancelar_invitacion', 'preparar_borrado', 'push_pendientes', 'push_borrar_endpoint', 'auto_actualizar',
                     'tareas_periodicas', 'marcar_aviso', 'avisar', 'avisar_staff', 'items_antes', 'espacios_antes', 'handle_new_user') then
      if exists (select 1 from pg_roles where rolname = 'service_role') then execute 'grant execute on function ' || r.f || ' to service_role'; end if;
    else
      execute 'grant execute on function ' || r.f || ' to authenticated';
      if exists (select 1 from pg_roles where rolname = 'service_role') then execute 'grant execute on function ' || r.f || ' to service_role'; end if;
    end if;
  end loop;
end $$;
grant execute on function public.config_publica() to anon;
grant execute on function public.notif_accion(uuid, text) to anon;

-- ---------------------------------------------------------------------
-- L. Ganchos de esta app para el núcleo (pagos): quién soy, cómo se da el Premium y cómo se avisa.
--    En el Centro de Mando la "cuenta principal" (negocio) es cada usuario.
-- ---------------------------------------------------------------------
create or replace function public.cfx_yo() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', p.id, 'email', p.email, 'nombre', p.nombre, 'premium_hasta', p.premium_hasta, 'creado', p.created_at,
    'rol', case when p.rol = 'usuario' then 'negocio' else 'admin' end) from public.perfiles p where p.id = auth.uid()
$$;
create or replace function public.cfx_dar_premium(p_cuenta uuid, p_rol text, p_dias int) returns timestamptz
language sql security definer set search_path = '' as $$
  update public.perfiles set premium_hasta = greatest(coalesce(premium_hasta, now()), now()) + make_interval(days => p_dias)
  where id = p_cuenta returning premium_hasta
$$;
create or replace function public.cfx_avisar(p_cuenta uuid, p_titulo text, p_cuerpo text) returns void
language sql security definer set search_path = '' as $$ select public.avisar(p_cuenta, p_titulo, p_cuerpo, '/app/#mas') $$;
create or replace function public.cfx_avisar_admin(p_titulo text, p_cuerpo text) returns void
language sql security definer set search_path = '' as $$ select public.avisar_staff(p_titulo, p_cuerpo, '/admin/#apps') $$;

-- G87 A · Lista de cuentas para Control → Negocios (antes decía "aún no tiene la lista de negocios").
-- Negocio = cuentas que usan el Centro de Mando como app (rol usuario). No tiene clientes. Solo la llama cfx_negocios (admin).
create or replace function public.cfx_cuentas_app(p_rol text, p_q text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when p_rol = 'cliente' then '[]'::jsonb else
    (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'email', p.email, 'nombre', p.nombre, 'rol', 'negocio',
        'premium_hasta', case when p.premium_hasta > now() then p.premium_hasta end, 'creado', p.created_at, 'suspendido', p.suspendido) order by p.created_at desc), '[]'::jsonb)
     from (select x.* from public.perfiles x where x.rol = 'usuario'
             and (coalesce(p_q, '') = '' or x.email ilike '%' || p_q || '%' or x.nombre ilike '%' || p_q || '%')
           order by x.created_at desc limit 300) p) end
$$;
create or replace function public.cfx_quitar_premium(p_cuenta uuid) returns void
language sql security definer set search_path = '' as $$
  update public.perfiles set premium_hasta = null where id = p_cuenta and rol = 'usuario'
$$;
revoke all on function public.cfx_cuentas_app(text, text), public.cfx_quitar_premium(uuid) from public, anon, authenticated;

-- Ganchos de administración para el núcleo (planes, textos, a quién avisar y verificación).
create or replace function public.cfx_planes_app() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('grupo', m.g, 'clave', k, 'free', f.limites -> k, 'premium', p.limites -> k) order by m.g, k), '[]')
  from (values ('negocio', 'free', 'pro')) m(g, fc, pc) join public.planes f on f.codigo = m.fc join public.planes p on p.codigo = m.pc,
  lateral (select jsonb_object_keys(f.limites || p.limites) as k) x
$$;
create or replace function public.cfx_plan_guardar_app(p_grupo text, p_clave text, p_free jsonb, p_premium jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare fc text; pc text;
begin
  select m.fc, m.pc into fc, pc from (values ('negocio', 'free', 'pro')) m(g, fc, pc) where m.g = p_grupo;
  if fc is null or p_clave !~ '^[a-z_]{2,40}$' then raise exception 'Plan no válido'; end if;
  update public.planes set limites = limites || jsonb_build_object(p_clave, p_free) where codigo = fc;
  update public.planes set limites = limites || jsonb_build_object(p_clave, p_premium) where codigo = pc;
end $$;
create or replace function public.cfx_textos_app() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('clave', clave, 'valor', valor) order by clave), '[]') from public.textos
$$;
create or replace function public.cfx_texto_guardar_app(p_clave text, p_valor text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.textos set valor = p_valor where clave = p_clave;
  if not found then raise exception 'Texto no encontrado'; end if;
end $$;
create or replace function public.cfx_destinatarios(p_destino text) returns setof uuid
language sql stable security definer set search_path = '' as $$
  -- 'todos' = todas las cuentas (usuarios y socios); el resto, solo usuarios.
  select id from public.perfiles where not suspendido and (rol = 'usuario' or (rol = 'socio' and p_destino = 'todos'))
    and (p_destino in ('todos', 'negocios') or (p_destino = 'premium' and premium_hasta > now()) or (p_destino = 'gratis' and (premium_hasta is null or premium_hasta <= now())))
$$;
create or replace function public.cfx_marcar_verificado(p_cuenta uuid, p_si boolean) returns void
language sql security definer set search_path = '' as $$ select null::void $$;

-- Guía para partir (núcleo · ayuda): el Centro de Mando no tiene negocios que configurar.
create or replace function public.cfx_guia_app() returns jsonb language sql stable security definer set search_path = '' as $$ select '[]'::jsonb $$;

-- La versión de la base es pública (la lee la pantalla de entrada para saber si hay que actualizar).
grant execute on function public.db_version() to anon, authenticated;

-- Puente de avisos (núcleo · ayuda): las otras 5 apps avisan aquí al tiro cuando llega un pago por revisar o un mensaje
-- de soporte. Cada app tiene su propia clave (la crea el Centro de Mando al vincularla); el aviso llega como notificación.
create table if not exists public.cm_puentes (
  app      text primary key check (app ~ '^[a-z]{2,20}$'),
  secreto  text not null,
  avisos   int not null default 0,
  ventana  timestamptz not null default now(),
  ultimo   timestamptz
);
alter table public.cm_puentes enable row level security;
revoke all on public.cm_puentes from anon, authenticated;

create or replace function public.cm_puente_secreto(p_app text) returns text
language plpgsql security definer set search_path = '' as $$
declare s text;
begin
  perform public.super_check();
  if coalesce(p_app, '') !~ '^[a-z]{2,20}$' then raise exception 'App no válida'; end if;
  select secreto into s from public.cm_puentes where app = p_app;
  if s is null then
    s := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
    insert into public.cm_puentes (app, secreto) values (p_app, s);
  end if;
  return s;
end $$;

create or replace function public.cfx_aviso_externo(p_app text, p_secreto text, p_titulo text, p_cuerpo text, p_tipo text default 'aviso') returns boolean
language plpgsql security definer set search_path = '' as $$
declare b public.cm_puentes;
begin
  select * into b from public.cm_puentes where app = p_app for update;
  if b.app is null or b.secreto <> coalesce(p_secreto, '') then return false; end if;
  if b.ventana < now() - interval '1 hour' then b.avisos := 0; b.ventana := now(); end if;
  if b.avisos >= 120 then return false; end if;  -- tope: 120 avisos por hora por app
  update public.cm_puentes set avisos = b.avisos + 1, ventana = b.ventana, ultimo = now() where app = p_app;
  perform public.avisar_staff(
    (case p_app when 'billetera' then 'Billetera' when 'aplicaciones' then 'Despega Pyme' when 'barberia' then 'Barbería' when 'bicitaller' then 'BiciTaller'
       when 'estaciona' then 'Estaciona' when 'contenido' then 'Cerebro' else p_app end) || ' · ' || left(coalesce(p_titulo, ''), 70),
    left(coalesce(p_cuerpo, ''), 240),
    case p_tipo when 'chat' then '/admin/#mensajes' when 'falla' then '/admin/#mensajes' when 'pago' then '/admin/#pagos'
      when 'negocio' then '/admin/#control' when 'error' then '/admin/#control' else '/admin/#apps' end);
  return true;
end $$;
revoke all on function public.cm_puente_secreto(text), public.cfx_aviso_externo(text, text, text, text, text) from public;
grant execute on function public.cm_puente_secreto(text) to authenticated;
grant execute on function public.cfx_aviso_externo(text, text, text, text, text) to anon, authenticated;

-- ---------------------------------------------------------------------
-- v4.8 · Cuentas vinculadas y cosas compartidas (pedidos, tareas, proyectos, notas, ideas, problemas y metas).
--   Nadie ve lo de otro hasta vincularse con un código (en los dos sentidos; se puede desvincular).
--   El dueño comparte cada cosa con una cuenta vinculada. El otro la ve en sus listas, cambia el estado y edita,
--   pero no la borra ni la deja de compartir; en un pedido no cambia el producto ni la cantidad: marca ✓, "No hay"
--   (queda tachado) o agrega un reemplazo aparte. Cada cambio de estado avisa al otro y queda en el historial.
-- ---------------------------------------------------------------------
alter table public.perfiles add column if not exists codigo_vinculo text unique check (codigo_vinculo is null or codigo_vinculo ~ '^[A-Z]{2,6}-[0-9]{4}$');
create table if not exists public.vinculos (
  a uuid not null references public.perfiles (id) on delete cascade,
  b uuid not null references public.perfiles (id) on delete cascade,
  creado timestamptz not null default now(),
  primary key (a, b), check (a < b));
create table if not exists public.compartidos (
  item uuid not null references public.items (id) on delete cascade,
  con  uuid not null references public.perfiles (id) on delete cascade,
  de   uuid not null references public.perfiles (id) on delete cascade,
  creado timestamptz not null default now(),
  primary key (item, con));
create index if not exists compartidos_con_idx on public.compartidos (con);
create table if not exists public.compartido_log (
  id bigserial primary key, item uuid not null references public.items (id) on delete cascade,
  quien uuid, accion text not null check (length(accion) <= 160), creado timestamptz not null default now());
create index if not exists compartido_log_item_idx on public.compartido_log (item, id desc);
alter table public.vinculos enable row level security;
alter table public.compartidos enable row level security;
alter table public.compartido_log enable row level security;
revoke all on public.vinculos, public.compartidos, public.compartido_log from anon, authenticated;
-- Lo compartido conmigo se puede leer (los cambios van por las funciones de abajo).
create or replace function public.compartido_conmigo(p_item uuid) returns boolean
language sql stable security definer set search_path = '' as $$ select exists (select 1 from public.compartidos c where c.item = p_item and c.con = auth.uid()) $$;
drop policy if exists "compartido conmigo" on public.items;
create policy "compartido conmigo" on public.items for select to authenticated using (public.compartido_conmigo(id));

create or replace function public.vinculado(p_otro uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.vinculos where a = least(auth.uid(), p_otro) and b = greatest(auth.uid(), p_otro))
$$;
-- Mi código para vincular (se crea la primera vez): letras del nombre + 4 números, ej. JUAN-4821.
create or replace function public.vinculo_codigo(p_nuevo boolean default false) returns text
language plpgsql security definer set search_path = '' as $$
declare c text; base text; i int := 0;
begin
  if auth.uid() is null then raise exception 'Inicia sesión'; end if;
  select codigo_vinculo into c from public.perfiles where id = auth.uid();
  if c is not null and not coalesce(p_nuevo, false) then return c; end if;
  select upper(left(regexp_replace(translate(coalesce(nullif(nombre, ''), split_part(email, '@', 1)), 'áéíóúñÁÉÍÓÚÑ', 'aeiounAEIOUN'), '[^A-Za-z]', '', 'g'), 6)) into base from public.perfiles where id = auth.uid();
  if length(coalesce(base, '')) < 2 then base := 'CM'; end if;
  loop
    c := base || '-' || lpad((floor(random() * 10000))::int::text, 4, '0'); i := i + 1;
    exit when not exists (select 1 from public.perfiles where codigo_vinculo = c) or i > 20;
  end loop;
  update public.perfiles set codigo_vinculo = c where id = auth.uid();
  return c;
end $$;
create or replace function public.vincular(p_codigo text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare o record; yo text;
begin
  if auth.uid() is null then raise exception 'Inicia sesión'; end if;
  select id, nombre, email into o from public.perfiles where codigo_vinculo = upper(trim(p_codigo)) and not suspendido;
  if o.id is null then raise exception 'Ese código no existe. Revisa que esté bien escrito.'; end if;
  if o.id = auth.uid() then raise exception 'Ese es tu propio código'; end if;
  insert into public.vinculos (a, b) values (least(auth.uid(), o.id), greatest(auth.uid(), o.id)) on conflict do nothing;
  select coalesce(nullif(nombre, ''), email) into yo from public.perfiles where id = auth.uid();
  perform public.avisar(o.id, '🔗 ' || yo || ' se vinculó contigo', 'Ahora pueden compartirse pedidos, tareas y notas.', '#mas');
  return jsonb_build_object('id', o.id, 'nombre', coalesce(nullif(o.nombre, ''), o.email));
end $$;
create or replace function public.mis_vinculos() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'nombre', coalesce(nullif(p.nombre, ''), split_part(p.email, '@', 1)), 'email', p.email, 'desde', v.creado) order by v.creado), '[]')
  from public.vinculos v join public.perfiles p on p.id = case when v.a = auth.uid() then v.b else v.a end
  where auth.uid() in (v.a, v.b)
$$;
create or replace function public.desvincular(p_otro uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.vinculos where a = least(auth.uid(), p_otro) and b = greatest(auth.uid(), p_otro);
  delete from public.compartidos where (de = auth.uid() and con = p_otro) or (de = p_otro and con = auth.uid());
end $$;
-- Con quién está compartida cada cosa mía, y quién me compartió lo que veo.
create or replace function public.compartidos_info() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'mios', coalesce((select jsonb_object_agg(item, cons) from (select c.item, jsonb_agg(c.con) cons from public.compartidos c where c.de = auth.uid() group by c.item) x), '{}'),
    'conmigo', coalesce((select jsonb_object_agg(c.item, coalesce(nullif(p.nombre, ''), split_part(p.email, '@', 1))) from public.compartidos c join public.perfiles p on p.id = c.de where c.con = auth.uid()), '{}'))
$$;
create or replace function public.compartir(p_item uuid, p_con uuid, p_si boolean default true) returns void
language plpgsql security definer set search_path = '' as $$
declare it record; yo text;
begin
  select id, owner, tipo, titulo into it from public.items where id = p_item;
  if it.owner is distinct from auth.uid() then raise exception 'Solo el dueño la puede compartir'; end if;
  if it.tipo not in ('pedido', 'tarea', 'proyecto', 'nota', 'idea', 'problema', 'meta') then raise exception 'Esto no se puede compartir'; end if;
  if not public.vinculado(p_con) then raise exception 'Primero vincúlense con su código (Más → Cuentas vinculadas)'; end if;
  if coalesce(p_si, true) then
    insert into public.compartidos (item, con, de) values (p_item, p_con, auth.uid()) on conflict do nothing;
    if found then
      select coalesce(nullif(nombre, ''), split_part(email, '@', 1)) into yo from public.perfiles where id = auth.uid();
      perform public.avisar(p_con, '📤 ' || yo || ' te compartió: ' || coalesce(nullif(it.titulo, ''), it.tipo), 'Ábrelo para verlo y cambiar su estado.', '#' || case when it.tipo = 'pedido' then 'pedidos' else 'tablero' end);
      insert into public.compartido_log (item, quien, accion) values (p_item, auth.uid(), 'compartió con ' || (select coalesce(nullif(nombre, ''), email) from public.perfiles where id = p_con));
    end if;
  else
    delete from public.compartidos where item = p_item and con = p_con;
  end if;
end $$;
-- Guardar un cambio en algo compartido conmigo: estado, título/detalle y datos. En pedidos se respeta cada línea
-- original (qué y cantidad): solo se marca ✓ / "No hay", se pone precio o nota, y se agregan líneas al final.
create or replace function public.compartido_guardar(p_item uuid, p_campos jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare it public.items; c jsonb := coalesce(p_campos, '{}'); ni jsonb; oi jsonb; i int;
begin
  select * into it from public.items where id = p_item;
  if it.id is null or not exists (select 1 from public.compartidos where item = p_item and con = auth.uid()) then raise exception 'No tienes acceso a esto'; end if;
  if c ? 'datos' and it.tipo = 'pedido' then
    oi := coalesce(it.datos -> 'items', '[]'); ni := coalesce(c -> 'datos' -> 'items', '[]');
    if jsonb_array_length(ni) < jsonb_array_length(oi) then raise exception 'No se pueden quitar productos del pedido'; end if;
    for i in 0 .. jsonb_array_length(oi) - 1 loop
      if coalesce(ni -> i ->> 'que', '') <> coalesce(oi -> i ->> 'que', '') or coalesce(ni -> i ->> 'cant', '') <> coalesce(oi -> i ->> 'cant', '') then
        raise exception 'El producto y la cantidad los pone quien hizo el pedido: marca "No hay" y agrega un reemplazo'; end if;
    end loop;
  end if;
  update public.items set
    estado = coalesce(left(c ->> 'estado', 20), estado),
    titulo = case when it.tipo = 'pedido' then titulo else coalesce(left(c ->> 'titulo', 200), titulo) end,
    cuerpo = coalesce(left(c ->> 'cuerpo', 4000), cuerpo),
    datos = case when c ? 'datos' then c -> 'datos' else datos end,
    hecho_at = case when c ? 'estado' then (case when c ->> 'estado' in ('hecho', 'resuelto', 'lograda', 'descartada') then now() end) else hecho_at end,
    updated_at = now()
  where id = p_item;
end $$;
-- Historial de lo compartido (lo ven el dueño y con quien se compartió).
create or replace function public.compartido_historial(p_item uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('quien', coalesce(nullif(p.nombre, ''), split_part(p.email, '@', 1)), 'accion', l.accion, 'creado', l.creado) order by l.id desc), '[]')
  from (select * from public.compartido_log where item = p_item order by id desc limit 50) l left join public.perfiles p on p.id = l.quien
  where exists (select 1 from public.items i where i.id = p_item and i.owner = auth.uid()) or exists (select 1 from public.compartidos c where c.item = p_item and c.con = auth.uid())
$$;
-- Al cambiar el estado de algo compartido: queda en el historial y le avisa a los demás (dueño y con quienes se compartió).
create or replace function public.compartido_aviso() returns trigger
language plpgsql security definer set search_path = '' as $$
declare yo text; nom text; dest uuid;
begin
  if new.estado is not distinct from old.estado or not exists (select 1 from public.compartidos where item = new.id) then return new; end if;
  nom := case new.estado when 'abierto' then 'Pendiente' when 'en_curso' then 'Haciendo' when 'revision' then 'En revisión' when 'hecho' then 'Listo'
    when 'listo' then 'Listo para entregar' when 'resuelto' then 'Resuelto' when 'lograda' then 'Lograda' else new.estado end;
  select coalesce(nullif(nombre, ''), split_part(email, '@', 1)) into yo from public.perfiles where id = auth.uid();
  insert into public.compartido_log (item, quien, accion) values (new.id, auth.uid(), 'pasó a ' || nom);
  for dest in select new.owner union select con from public.compartidos where item = new.id loop
    if dest is distinct from auth.uid() then
      perform public.avisar(dest, '🔄 ' || coalesce(yo, 'Alguien') || ' pasó "' || left(coalesce(nullif(new.titulo, ''), new.tipo), 50) || '" a ' || nom, '', '#' || case when new.tipo = 'pedido' then 'pedidos' else 'tablero' end);
    end if;
  end loop;
  return new;
end $$;
drop trigger if exists compartido_aviso on public.items;
create trigger compartido_aviso after update of estado on public.items for each row execute function public.compartido_aviso();
revoke all on function public.compartido_aviso() from public, anon, authenticated;
revoke all on function public.vinculo_codigo(boolean), public.vincular(text), public.mis_vinculos(), public.desvincular(uuid), public.compartidos_info(),
  public.compartir(uuid, uuid, boolean), public.compartido_guardar(uuid, jsonb), public.compartido_historial(uuid), public.vinculado(uuid), public.compartido_conmigo(uuid) from public, anon;
grant execute on function public.vinculo_codigo(boolean), public.vincular(text), public.mis_vinculos(), public.desvincular(uuid), public.compartidos_info(),
  public.compartir(uuid, uuid, boolean), public.compartido_guardar(uuid, jsonb), public.compartido_historial(uuid), public.vinculado(uuid), public.compartido_conmigo(uuid) to authenticated;

-- 🧪 Rama "pruebas" de cada repo: el CM la confirma (pruebas → main) o la deshace (pruebas vuelve a main) con un token de GitHub
-- guardado solo en la base (cfx_secretos 'github', nunca sale). Token fine-grained: repos de CodeFixService, permiso Contents: Read and write.
create or replace function public.gh_api(p_metodo text, p_ruta text, p_cuerpo jsonb default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare st int; c text; tk text := public.cfx_secreto((select valor from public.cfx_secretos where clave = 'github'));
begin
  if tk is null then return jsonb_build_object('status', 0, 'error', 'Falta el token de GitHub (CM → Apps → 🔑 GitHub).'); end if;
  perform extensions.http_set_curlopt('CURLOPT_TIMEOUT', '20');
  execute 'select status, content from extensions.http(row($1, $2, $3, $4, $5)::extensions.http_request)' into st, c
    using p_metodo, 'https://api.github.com' || p_ruta,
          array[row('Authorization', 'Bearer ' || tk)::extensions.http_header, row('Accept', 'application/vnd.github+json')::extensions.http_header,
                row('User-Agent', 'CodeFix-Centro-de-Mando')::extensions.http_header, row('X-GitHub-Api-Version', '2022-11-28')::extensions.http_header],
          'application/json', p_cuerpo::text;
  return jsonb_build_object('status', st, 'body', case when c ~ '^\s*[\{\[]' then c::jsonb end);
exception when others then
  return jsonb_build_object('status', 0, 'error', sqlerrm);
end $$;
revoke all on function public.gh_api(text, text, jsonb) from public, anon, authenticated;

create or replace function public.cm_github_guardar(p_token text) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform public.super_check();
  if coalesce(trim(p_token), '') = '' then delete from public.cfx_secretos where clave = 'github';
  else insert into public.cfx_secretos (clave, valor) values ('github', trim(p_token))
         on conflict (clave) do update set valor = excluded.valor, updated_at = now(); end if;
  perform public.auditar('github', case when coalesce(trim(p_token), '') = '' then 'Token de GitHub borrado' else 'Token de GitHub guardado' end);
  return jsonb_build_object('token', exists (select 1 from public.cfx_secretos where clave = 'github'));
end $$;
create or replace function public.cm_github() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return jsonb_build_object('token', exists (select 1 from public.cfx_secretos where clave = 'github'));
end $$;

-- p_accion 'confirmar': main avanza a pruebas (si main cambió entre medio, se mezcla). 'deshacer': pruebas vuelve a ser igual a main.
create or replace function public.cm_pruebas(p_repo text, p_accion text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r text; m jsonb; p jsonb; x jsonb; ms text; ps text;
begin
  perform public.super_check();
  if p_repo not in ('SaaS', 'Emprendedor', 'Aplicaciones', 'Barberia', 'Taller', 'Estacionamiento', 'Contenido') then raise exception 'Repo no válido'; end if;
  if p_accion not in ('confirmar', 'deshacer') then raise exception 'Acción no válida'; end if;
  r := '/repos/CodeFixService/' || p_repo;
  m := public.gh_api('GET', r || '/git/ref/heads/main'); p := public.gh_api('GET', r || '/git/ref/heads/pruebas');
  if (m ->> 'status')::int is distinct from 200 or (p ->> 'status')::int is distinct from 200 then
    raise exception 'GitHub no respondió (%): %', coalesce(m ->> 'status', '?'), coalesce(m ->> 'error', p ->> 'error', m #>> '{body,message}', p #>> '{body,message}', 'sin detalle');
  end if;
  ms := m #>> '{body,object,sha}'; ps := p #>> '{body,object,sha}';
  if ms = ps then return jsonb_build_object('ok', true, 'cambio', false); end if;
  if p_accion = 'deshacer' then
    x := public.gh_api('PATCH', r || '/git/refs/heads/pruebas', jsonb_build_object('sha', ms, 'force', true));
  else
    x := public.gh_api('PATCH', r || '/git/refs/heads/main', jsonb_build_object('sha', ps, 'force', false));
    if (x ->> 'status')::int = 422 then
      x := public.gh_api('POST', r || '/merges', jsonb_build_object('base', 'main', 'head', 'pruebas', 'commit_message', 'Confirmado desde el Centro de Mando (pruebas → main)'));
    end if;
  end if;
  if coalesce((x ->> 'status')::int, 0) not between 200 and 299 then
    raise exception 'GitHub rechazó (%): %', coalesce(x ->> 'status', '?'), coalesce(x ->> 'error', x #>> '{body,message}', 'sin detalle');
  end if;
  perform public.auditar('pruebas', p_repo || ': ' || case when p_accion = 'confirmar' then 'pruebas confirmada → main' else 'pruebas deshecha (vuelve a main)' end);
  return jsonb_build_object('ok', true, 'cambio', true);
end $$;
revoke all on function public.cm_github_guardar(text), public.cm_github(), public.cm_pruebas(text, text) from public, anon;
grant execute on function public.cm_github_guardar(text), public.cm_github(), public.cm_pruebas(text, text) to authenticated;

-- >>> CFX núcleo (no editar aquí: se copia de saas/nucleo/sql con sincronizar.py)
-- ---------------------------------------------------------------------
-- CodeFix · Pagos (igual en las 6 apps; lo reparte nucleo/sincronizar.py). Se administra desde el Centro de Mando → Pagos.
--   Precios iguales en las 6: negocio (inicio, mensual, anual) y cliente (mensual, anual). Link de pago SIN monto (la persona
--   escribe el monto; se le suma el cargo por pago online, visible como una línea aparte), tarjeta (otro link, con su propio cargo)
--   o transferencia (precio exacto, sin cargo), y foto del comprobante. Tú apruebas y se activa el Premium por días enteros.
--   Liberar: por N días nadie queda bloqueado y las cuentas creadas en ese tiempo no pagan el primer pago (quedan en gratis).
--   El comprobante se borra al aprobar o rechazar (ya no sirve). Negocios nuevos: bloqueados hasta su primer pago (si está activado).
--   Cada app define antes: cfx_yo(), cfx_dar_premium(uuid, text, int), cfx_avisar(uuid, text, text) y cfx_avisar_admin(text, text).
-- ---------------------------------------------------------------------
create table if not exists public.cfx_config (clave text primary key, valor jsonb not null);

-- G112 c1 · 🔒 Llaves en Supabase Vault (cifradas DENTRO de la base: ni un respaldo ni una consulta a la tabla las muestra).
-- La tabla guarda solo la marca 'vault:<nombre>'; la llave real vive en vault.secrets. Sin Vault (base vieja o local) queda como antes.
create or replace function public.cfx_vault_hay() returns boolean
language plpgsql stable security definer set search_path = '' as $$
begin
  return to_regclass('vault.decrypted_secrets') is not null and to_regclass('vault.secrets') is not null and exists (select 1 from pg_catalog.pg_proc p
    join pg_catalog.pg_namespace s on s.oid = p.pronamespace where s.nspname = 'vault' and p.proname = 'create_secret');
end $$;
-- Guarda p_valor en Vault con el nombre p_nombre y devuelve la marca (o el mismo valor si no hay Vault o algo falla: nunca se pierde la llave).
create or replace function public.cfx_secreto_poner(p_nombre text, p_valor text) returns text
language plpgsql security definer set search_path = '' as $$
declare i uuid;
begin
  if p_valor is null or p_valor = '' or p_valor like 'vault:%' or not public.cfx_vault_hay() then return p_valor; end if;
  begin
    execute 'select id from vault.secrets where name = $1' into i using p_nombre;
    if i is null then execute 'select vault.create_secret($1, $2, $3)' using p_valor, p_nombre, 'CodeFix (G112 c1)';
    else execute 'select vault.update_secret($1, $2)' using i, p_valor; end if;
    return 'vault:' || p_nombre;
  exception when others then
    raise notice 'Vault no disponible (%): la llave queda como antes.', sqlerrm;
    return p_valor;
  end;
end $$;
-- Abre una llave guardada (si es la marca 'vault:…' la busca en Vault; si no, es la llave tal cual).
create or replace function public.cfx_secreto(p_valor text) returns text
language plpgsql stable security definer set search_path = '' as $$
declare v text;
begin
  if p_valor is null or p_valor not like 'vault:%' then return p_valor; end if;
  if not public.cfx_vault_hay() then return null; end if;
  execute 'select decrypted_secret from vault.decrypted_secrets where name = $1' into v using substr(p_valor, 7);
  return v;
end $$;
-- Borra de Vault las llaves cuyo nombre parte con p_prefijo (al desconectar).
create or replace function public.cfx_secreto_quitar(p_prefijo text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if coalesce(p_prefijo, '') = '' or not public.cfx_vault_hay() then return; end if;
  execute 'delete from vault.secrets where name like $1' using replace(replace(p_prefijo, '%', ''), '_', '\_') || '%';
exception when others then null;
end $$;
-- Abre los campos de llave de una configuración (token / apikey / secret).
create or replace function public.cfx_llaves(p jsonb) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare k text; r jsonb := p;
begin
  if p is null then return null; end if;
  foreach k in array array['token', 'apikey', 'secret'] loop
    if r ? k then r := jsonb_set(r, array[k], coalesce(to_jsonb(public.cfx_secreto(r ->> k)), 'null'::jsonb)); end if;
  end loop;
  return r;
end $$;
revoke all on function public.cfx_vault_hay(), public.cfx_secreto_poner(text, text), public.cfx_secreto(text), public.cfx_secreto_quitar(text),
  public.cfx_llaves(jsonb) from public, anon, authenticated;
alter table public.cfx_config enable row level security;
insert into public.cfx_config (clave, valor) values ('pagos', jsonb_build_object(
  'negocio', jsonb_build_object('inicio', 4900, 'inicio_dias', 30, 'mensual', 4900, 'anual', 49900, 'exigir_inicio', true),
  'cliente', jsonb_build_object('mensual', 3000, 'anual', 29900),
  'link', '', 'comision_pct', 0, 'whatsapp', '', 'tarjeta', jsonb_build_object('link', '', 'comision_pct', 0),
  'transferencia', jsonb_build_object('banco', '', 'tipo', '', 'numero', '', 'rut', '', 'titular', '', 'correo', ''),
  'inicio_desde', now()))
on conflict (clave) do nothing;

create table if not exists public.cfx_pagos (
  id          uuid primary key default gen_random_uuid(),
  cuenta      uuid not null,
  email       text not null default '',
  nombre      text not null default '',
  rol         text not null check (rol in ('negocio', 'cliente', 'otro')),
  periodo     text not null check (periodo in ('inicio', 'mensual', 'anual', 'otro')),
  monto       int not null check (monto between 1 and 100000000),
  medio       text not null check (medio in ('link', 'transferencia')),
  nota        text not null default '' check (length(nota) <= 300),
  comprobante text check (comprobante is null or (comprobante ~ '^data:image/(jpeg|png|webp);base64,' and length(comprobante) <= 400000)),
  estado      text not null default 'pendiente' check (estado in ('pendiente', 'aprobado', 'rechazado')),
  dias        int,
  motivo      text not null default '',
  creado      timestamptz not null default now(),
  resuelto    timestamptz
);
alter table public.cfx_pagos add column if not exists cupon text;
alter table public.cfx_pagos add column if not exists meses int check (meses is null or meses between 1 and 24);
-- G19: pago de un módulo o pack (null = Premium).
alter table public.cfx_pagos add column if not exists producto text check (producto is null or producto ~ '^[a-z0-9_]{2,30}$');
-- G164 b: 'equipos_N' (📱 N equipos más) lleva números.
alter table public.cfx_pagos drop constraint if exists cfx_pagos_producto_check;
alter table public.cfx_pagos add constraint cfx_pagos_producto_check check (producto is null or producto ~ '^[a-z0-9_]{2,30}$');
alter table public.cfx_pagos drop constraint if exists cfx_pagos_medio_check;
alter table public.cfx_pagos add constraint cfx_pagos_medio_check check (medio in ('link', 'transferencia', 'tarjeta', 'mp', 'flow'));
-- G85 ⚡ Mercado Pago automático: cuándo se abrió y el n° de pago que lo confirmó (un pago de MP sirve una sola vez).
alter table public.cfx_pagos add column if not exists mp_desde timestamptz;
alter table public.cfx_pagos add column if not exists mp_pago text;
-- G87 K: hasta cuándo quedó activo · 🎁 regalo (en vez de activarse, crea una key de 1 uso) · key_regalo = la key (solo la ve quien pagó y el admin).
alter table public.cfx_pagos add column if not exists hasta timestamptz;
alter table public.cfx_pagos add column if not exists regalo boolean not null default false;
alter table public.cfx_pagos add column if not exists key_regalo text;
-- G190 b 🧾 N° de la boleta SII que emitiste en sii.cl por este pago (solo números; lo anota el admin en CM → Pagos y el cliente lo ve en su comprobante).
alter table public.cfx_pagos add column if not exists boleta text check (boleta is null or boleta ~ '^[0-9]{1,12}$');
create unique index if not exists cfx_pagos_mp_pago_idx on public.cfx_pagos (mp_pago) where mp_pago is not null;
alter table public.cfx_pagos drop constraint if exists cfx_pagos_periodo_check;
alter table public.cfx_pagos add constraint cfx_pagos_periodo_check check (periodo in ('inicio', 'mensual', 'meses', 'anual', 'otro'));
create index if not exists cfx_pagos_cuenta_idx on public.cfx_pagos (cuenta, creado desc);
create index if not exists cfx_pagos_estado_idx on public.cfx_pagos (estado, creado);
alter table public.cfx_pagos enable row level security;
create table if not exists public.cfx_exentos (cuenta uuid primary key, nota text not null default '', creado timestamptz not null default now());
alter table public.cfx_exentos enable row level security;
revoke all on public.cfx_config, public.cfx_pagos, public.cfx_exentos from anon, authenticated;

-- G85: ¿Está prendido el pago automático con Mercado Pago? (el token nunca sale de la base)
create or replace function public.cfx_mp_on() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select coalesce(valor ->> 'token', '') <> '' and coalesce((valor ->> 'activo')::boolean, false) from public.cfx_config where clave = 'mp'), false)
$$;
revoke all on function public.cfx_mp_on() from public, anon, authenticated;
-- G38 ⚡ Flow (Webpay + transferencia + MACH en una sola cuenta): ¿está prendido? (las llaves nunca salen de la base)
create or replace function public.cfx_flow_on() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select coalesce(valor ->> 'apikey', '') <> '' and coalesce(valor ->> 'secret', '') <> '' and coalesce((valor ->> 'activo')::boolean, false)
    from public.cfx_config where clave = 'flow'), false)
$$;
revoke all on function public.cfx_flow_on() from public, anon, authenticated;

-- ¿Cómo estoy? Precios, mi rol, si debo el primer pago y mi último pago.
create or replace function public.cfx_pago_estado() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare c jsonb := (select valor from public.cfx_config where clave = 'pagos'); y jsonb := public.cfx_yo(); pagado boolean; debe boolean; bloq boolean;
        lib jsonb := (select valor from public.cfx_config where clave = 'liberar'); ld timestamptz := (lib ->> 'desde')::timestamptz; lh timestamptz := (lib ->> 'hasta')::timestamptz;
begin
  if y is null or (y ->> 'id') is null then raise exception 'Inicia sesión'; end if;
  pagado := exists (select 1 from public.cfx_pagos where cuenta = (y ->> 'id')::uuid and estado = 'aprobado')
    or exists (select 1 from public.cfx_exentos where cuenta = (y ->> 'id')::uuid);
  -- debe_inicio: cuenta nueva (desde que activaste la regla) sin primer pago. bloqueado: además es un negocio.
  -- Solo si ya hay una forma de pago configurada (si no, nadie podría pagar).
  debe := coalesce((c #>> '{negocio,exigir_inicio}')::boolean, false) and not pagado
     and (coalesce(c ->> 'link', '') <> '' or coalesce(c #>> '{transferencia,numero}', '') <> '' or coalesce(c #>> '{tarjeta,link}', '') <> '' or public.cfx_mp_on() or public.cfx_flow_on())
     and (y ->> 'creado')::timestamptz > coalesce((c ->> 'inicio_desde')::timestamptz, now())
     -- Liberado: mientras dure nadie queda bloqueado; las cuentas creadas en ese tiempo quedan en gratis sin primer pago.
     and not (lh is not null and (now() < lh or (y ->> 'creado')::timestamptz between coalesce(ld, '-infinity') and lh));
  bloq := debe and y ->> 'rol' = 'negocio';
  return jsonb_build_object('config', c - 'inicio_desde', 'yo', y, 'pagado', pagado, 'bloqueado', bloq, 'debe_inicio', debe,
    'liberado_hasta', case when lh > now() then lh end, 'mp', public.cfx_mp_on(), 'flow', public.cfx_flow_on(),
    'prueba_pro', public.cfx_pro_prueba(y),  -- G95
    'subs', public.cfx_mp_subs_de((y ->> 'id')::uuid),  -- G108 🔁
    'ultimo', (select to_jsonb(x) from (select id, periodo, monto, medio, estado, dias, motivo, creado, resuelto, hasta, producto, regalo, boleta from public.cfx_pagos
               where cuenta = (y ->> 'id')::uuid order by creado desc limit 1) x),
    -- G190 b 🧾 mis comprobantes: los últimos pagos aprobados, con el N° de boleta SII si ya se emitió.
    'comprobantes', (select coalesce(jsonb_agg(to_jsonb(x) order by x.resuelto desc nulls last), '[]') from (select id, periodo, meses, monto, medio, producto, hasta, dias, regalo,
               mp_pago, resuelto, nombre, email, boleta from public.cfx_pagos where cuenta = (y ->> 'id')::uuid and estado = 'aprobado' order by resuelto desc nulls last limit 12) x),
    -- G87 K: 🔑 keys que compré (🎁 regalo o respaldo), con si ya se usaron.
    'keys', (select coalesce(jsonb_agg(jsonb_build_object('key', p.key_regalo, 'producto', p.producto, 'dias', p.dias, 'regalo', p.regalo, 'creado', p.resuelto,
               'usada', k.usada_at is not null) order by p.resuelto desc), '[]') from public.cfx_pagos p
               left join public.cfx_keys k on k.hash = encode(sha256(convert_to(p.key_regalo, 'UTF8')), 'hex')
               where p.cuenta = (y ->> 'id')::uuid and p.key_regalo is not null and p.resuelto > now() - interval '1 year'));
end $$;

drop function if exists public.cfx_pago_pedir(text, int, text, text, text);
drop function if exists public.cfx_pago_pedir(text, int, text, text, text, text);
drop function if exists public.cfx_pago_pedir(text, int, text, text, text, text, int);  -- G36: la de 7 dejaba 2 versiones ("Could not choose the best candidate")
drop function if exists public.cfx_pago_pedir(text, int, text, text, text, text, int, text);
create or replace function public.cfx_pago_pedir(p_periodo text, p_monto int, p_medio text, p_comprobante text, p_nota text default '', p_cupon text default null, p_meses int default null, p_producto text default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare y jsonb := public.cfx_yo(); i uuid; cup text := nullif(upper(trim(coalesce(p_cupon, ''))), '');
begin
  if y is null or (y ->> 'id') is null then raise exception 'Inicia sesión'; end if;
  if y ->> 'rol' not in ('negocio', 'cliente') and p_periodo <> 'otro' then raise exception 'Pide al dueño de la cuenta que haga el pago'; end if;
  if p_periodo not in ('inicio', 'mensual', 'meses', 'anual', 'otro') or p_medio not in ('link', 'transferencia', 'tarjeta') then raise exception 'Datos no válidos'; end if;
  if p_periodo = 'meses' and coalesce(p_meses, 0) not between 2 and 11 then raise exception 'Elige de 2 a 11 meses'; end if;
  -- Módulo o pack (G19): solo el dueño del negocio, 1 mes o 1 año, y que se venda en esta app.
  if p_producto is not null then
    if public.cfx_negocio_dueno(public.cfx_negocio_cuenta((y ->> 'id')::uuid)) is distinct from (y ->> 'id')::uuid then raise exception 'Pide al dueño del negocio que haga el pago'; end if;  -- G164 b: Billetera (el negocio no es la cuenta)
    if p_periodo not in ('mensual', 'anual') or not public.cfx_venta_item_ok(p_producto) then raise exception 'Módulo no válido'; end if;
    if public.cfx_modulo_pronto(p_producto) is not null then raise exception '🔜 Todavía no disponible: %', public.cfx_modulo_pronto(p_producto); end if;  -- G163
  end if;
  if coalesce(p_monto, 0) < 1 then raise exception 'Escribe el monto que pagaste'; end if;
  if coalesce(length(p_comprobante), 0) < 200 then raise exception 'Sube la foto del comprobante'; end if;
  if cup is not null and p_producto is not null then perform public.cfx_modulo_precio_neg(p_producto, public.cfx_negocio_cuenta((y ->> 'id')::uuid), cup);  -- G195: cupón de módulos
  elsif cup is not null then perform public.cfx_cupon_ver(cup); end if;
  if exists (select 1 from public.cfx_pagos where cuenta = (y ->> 'id')::uuid and estado = 'pendiente' and medio not in ('mp', 'flow')) then raise exception 'Ya tienes un pago en revisión. Te avisamos apenas se apruebe.'; end if;
  if (select count(*) from public.cfx_pagos where cuenta = (y ->> 'id')::uuid and creado > now() - interval '1 day' and medio not in ('mp', 'flow')) >= 5 then raise exception 'Demasiados intentos hoy. Escribe a soporte.'; end if;
  insert into public.cfx_pagos (cuenta, email, nombre, rol, periodo, monto, medio, nota, comprobante, cupon, meses, producto)
  values ((y ->> 'id')::uuid, coalesce(y ->> 'email', ''), left(coalesce(y ->> 'nombre', ''), 80), case when y ->> 'rol' in ('negocio', 'cliente') then y ->> 'rol' else 'otro' end,
          p_periodo, p_monto, p_medio, left(coalesce(p_nota, ''), 300), p_comprobante, cup, case when p_periodo = 'meses' then p_meses end, p_producto)
  returning id into i;
  -- Aviso al tiro: al Centro de Mando si la app está vinculada (si no, al administrador de esta app).
  perform public.cfx_al_cm('💳 Pago por revisar', coalesce(nullif(y ->> 'nombre', ''), y ->> 'email') || ' · $' || p_monto || coalesce(' · 🧩 ' || p_producto, '') || ' (' || case p_periodo when 'meses' then p_meses || ' meses' else p_periodo end || ', ' || p_medio || ')' || coalesce(' · cupón ' || cup, ''), 'pago');
  return i;
end $$;

-- Precios públicos (para la portada, sin iniciar sesión).
create or replace function public.cfx_precios() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('negocio', valor -> 'negocio', 'cliente', valor -> 'cliente', 'comision_pct', valor -> 'comision_pct',
    'liberado_hasta', (select case when (l.valor ->> 'hasta')::timestamptz > now() then l.valor -> 'hasta' end from public.cfx_config l where l.clave = 'liberar'))
  from public.cfx_config where clave = 'pagos'
$$;
revoke all on function public.cfx_precios() from public;
grant execute on function public.cfx_precios() to anon, authenticated;

-- G203 🏢 Datos de la empresa que cobra (razón social, RUT, giro, domicilio, correo): se escriben en CM → Pagos → 🏢 Datos de tu empresa
-- (se copian a las 7 apps) y salen en términos, privacidad y comprobantes (núcleo empresa.js: la base manda; empresa.js es el respaldo).
create or replace function public.cfx_empresa() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce((select valor from public.cfx_config where clave = 'empresa'), '{}'::jsonb)
$$;
create or replace function public.cfx_empresa_guardar(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v jsonb := '{}'::jsonb; k text;
begin
  perform public.super_check();
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Datos no válidos'; end if;
  foreach k in array array['razon', 'rut', 'giro', 'domicilio', 'correo'] loop
    v := v || jsonb_build_object(k, left(btrim(coalesce(p ->> k, '')), 120));
  end loop;
  if v ->> 'rut' <> '' and v ->> 'rut' !~ '^[0-9.]{1,12}-[0-9kK]$' then raise exception 'RUT no válido (ej. 77.123.456-7)'; end if;
  if v ->> 'correo' <> '' and v ->> 'correo' !~ '^[^@ ]+@[^@ ]+\.[^@ ]+$' then raise exception 'Correo no válido'; end if;
  insert into public.cfx_config (clave, valor) values ('empresa', v) on conflict (clave) do update set valor = excluded.valor;
  return v;
end $$;
revoke all on function public.cfx_empresa(), public.cfx_empresa_guardar(jsonb) from public;
grant execute on function public.cfx_empresa() to anon, authenticated;
grant execute on function public.cfx_empresa_guardar(jsonb) to authenticated;

-- ---------- Administrador (lo llama el Centro de Mando) ----------
create or replace function public.cfx_pagos_config() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return (select valor from public.cfx_config where clave = 'pagos');
end $$;

create or replace function public.cfx_pagos_config_guardar(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v jsonb := (select valor from public.cfx_config where clave = 'pagos');
begin
  perform public.super_check();
  if jsonb_typeof(p) <> 'object' then raise exception 'Datos no válidos'; end if;
  if coalesce(p ->> 'link', '') <> '' and (p ->> 'link') !~ '^https://[^ ]+$' then raise exception 'El link de pago debe empezar con https://'; end if;
  if coalesce((p ->> 'comision_pct')::numeric, 0) not between 0 and 20 or coalesce((p #>> '{tarjeta,comision_pct}')::numeric, 0) not between 0 and 20 then raise exception 'El cargo por pago online va de 0 a 20 %%'; end if;
  if coalesce(p #>> '{tarjeta,link}', '') <> '' and (p #>> '{tarjeta,link}') !~ '^https://[^ ]+$' then raise exception 'El link de tarjeta debe empezar con https://'; end if;
  -- Al activar "bloquear hasta el primer pago", solo aplica a los negocios que se registren desde ahora.
  -- También cuando se configura la primera forma de pago (antes nadie podía pagar, así que nadie quedó obligado).
  if coalesce((p #>> '{negocio,exigir_inicio}')::boolean, false) and (not coalesce((v #>> '{negocio,exigir_inicio}')::boolean, false)
     or (coalesce(v ->> 'link', '') = '' and coalesce(v #>> '{transferencia,numero}', '') = '' and coalesce(v #>> '{tarjeta,link}', '') = ''
         and (coalesce(p ->> 'link', '') <> '' or coalesce(p #>> '{transferencia,numero}', '') <> '' or coalesce(p #>> '{tarjeta,link}', '') <> ''))) then
    p := p || jsonb_build_object('inicio_desde', now());
  end if;
  v := v || (p - 'inicio_desde') || case when p ? 'inicio_desde' then jsonb_build_object('inicio_desde', p -> 'inicio_desde') else '{}'::jsonb end;
  update public.cfx_config set valor = v where clave = 'pagos';
  return v;
end $$;

create or replace function public.cfx_pagos_lista(p_estado text default 'pendiente') returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return (select coalesce(jsonb_agg(x order by x.creado desc), '[]') from (
    select id, cuenta, email, nombre, rol, periodo, meses, producto, monto, medio, mp_pago, nota, estado, dias, motivo, creado, resuelto, comprobante is not null as con_comprobante, hasta, regalo, key_regalo, boleta,
      public.cfx_dias_sugeridos(g) as sugeridos,
      (select count(*) from public.cfx_pagos z where z.cuenta = g.cuenta and z.estado = 'aprobado') as aprobados
    from public.cfx_pagos g where p_estado = 'todos' or estado = p_estado order by creado desc limit 200) x);
end $$;

-- G190 b 🧾 Anota (o borra, con '') el N° de la boleta SII de un pago aprobado. Solo admin. Le avisa al cliente la primera vez.
create or replace function public.cfx_pago_boleta(p_id uuid, p_folio text) returns text
language plpgsql security definer set search_path = '' as $$
declare f text := nullif(regexp_replace(coalesce(p_folio, ''), '[\s.]', '', 'g'), ''); g public.cfx_pagos;
begin
  perform public.super_check();
  if f is not null and f !~ '^[0-9]{1,12}$' then raise exception 'El N° de boleta son solo números (hasta 12)'; end if;
  select * into g from public.cfx_pagos where id = p_id for update;
  if g.id is null or g.estado <> 'aprobado' then raise exception 'Solo se anota la boleta de un pago aprobado'; end if;
  update public.cfx_pagos set boleta = f where id = p_id;
  if f is not null and g.boleta is null then
    begin perform public.cfx_avisar(g.cuenta, '🧾 Tu boleta está lista', 'Boleta electrónica SII N° ' || f || ' de tu pago. La ves en Premium → Mis comprobantes.');
    exception when others then null; end;
  end if;
  return f;
end $$;
revoke all on function public.cfx_pago_boleta(uuid, text) from public, anon;
grant execute on function public.cfx_pago_boleta(uuid, text) to authenticated;

create or replace function public.cfx_pago_comprobante(p_id uuid) returns text
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return (select comprobante from public.cfx_pagos where id = p_id);
end $$;

-- Días que corresponden a un pago (siempre días enteros): mensual 30, anual 365, N meses = N × 30, primer pago lo configurado,
-- y "otro monto" en proporción al precio mensual (sin contar el cargo por pago online).
create or replace function public.cfx_dias_sugeridos(g public.cfx_pagos) returns int
language plpgsql stable security definer set search_path = '' as $$
declare c jsonb := (select valor from public.cfx_config where clave = 'pagos'); m numeric; pct numeric; neto numeric;
begin
  if g.periodo = 'inicio' then return coalesce((c #>> '{negocio,inicio_dias}')::int, 30); end if;
  if g.periodo = 'mensual' then return 30; end if;
  if g.periodo = 'anual' then return 365; end if;
  if g.periodo = 'meses' then return 30 * coalesce(g.meses, 1); end if;
  m := nullif((c #>> array[case when g.rol = 'cliente' then 'cliente' else 'negocio' end, 'mensual'])::numeric, 0);
  pct := case g.medio when 'link' then coalesce((c ->> 'comision_pct')::numeric, 0) when 'tarjeta' then coalesce((c #>> '{tarjeta,comision_pct}')::numeric, 0) else 0 end;
  neto := g.monto / (1 + pct / 100);
  return case when m is null then 0 else least(3660, floor(neto * 30 / m))::int end;
end $$;
revoke all on function public.cfx_dias_sugeridos(public.cfx_pagos) from public, anon, authenticated;

-- G87 K · 🔑 Key de 1 uso con lo que se pagó (Premium o módulo/pack, los mismos días). Sirve para 🎁 regalar a otra cuenta y de
-- respaldo si la activación automática falla: el pago queda aprobado con su key (la persona la canjea en Premium/🧩 Módulos).
create or replace function public.cfx_pago_key(g public.cfx_pagos, p_dias int, p_estado text, p_motivo text) returns text
language plpgsql security definer set search_path = '' as $$
declare c text := upper(replace(gen_random_uuid()::text, '-', ''));
begin
  c := 'CFX-' || substr(c, 1, 4) || '-' || substr(c, 5, 4) || '-' || substr(c, 9, 4);
  insert into public.cfx_keys (hash, ultimos, rol, dias, nota, item)
  values (encode(sha256(convert_to(c, 'UTF8')), 'hex'), right(c, 4), case when g.producto is not null then 'negocio' when g.rol = 'cliente' then 'cliente' else 'negocio' end,
          greatest(1, least(3660, p_dias)), left(case when g.regalo then '🎁 Regalo de ' else '🔑 Respaldo de ' end || coalesce(nullif(g.email, ''), g.cuenta::text), 120), coalesce(g.producto, ''));
  update public.cfx_pagos set estado = p_estado, dias = p_dias, key_regalo = c, motivo = left(coalesce(p_motivo, ''), 200), resuelto = now(), comprobante = null where id = g.id;
  perform public.cfx_avisar(g.cuenta, case when g.regalo then '🎁 Tu key de regalo está lista' else '🔑 Tu pago quedó con una key' end,
    'Key ' || c || ' (' || case when g.producto is not null then '🧩 ' || g.producto else 'Premium' end || ', ' || p_dias || ' días). Se canjea en Premium → ¿Tienes una key?');
  return c;
end $$;
revoke all on function public.cfx_pago_key(public.cfx_pagos, int, text, text) from public, anon, authenticated;

-- Aprueba un pago pendiente y activa lo que pagó (lo usan el administrador y el pago automático de Mercado Pago).
create or replace function public.cfx_pago_aprobar(p_id uuid, p_dias int default null, p_motivo text default '') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare g public.cfx_pagos; d int; h timestamptz;
begin
  select * into g from public.cfx_pagos where id = p_id and estado = 'pendiente' for update;
  if g.id is null then raise exception 'Pago no encontrado o ya resuelto'; end if;
  d := coalesce(p_dias, public.cfx_dias_sugeridos(g));
  if d < 0 or d > 3660 then raise exception 'Días no válidos'; end if;
  if g.regalo and d > 0 then
    perform public.cfx_pago_key(g, d, 'aprobado', p_motivo);
    return jsonb_build_object('estado', 'aprobado', 'dias', d, 'hasta', null, 'regalo', true);
  end if;
  if d > 0 and g.producto is not null then h := public.cfx_modulos_dar(public.cfx_negocio_cuenta(g.cuenta), g.producto, d, 'pago');
  elsif d > 0 then h := public.cfx_dar_premium(g.cuenta, g.rol, d); end if;
  update public.cfx_pagos set estado = 'aprobado', dias = d, hasta = h, motivo = left(coalesce(p_motivo, ''), 200), resuelto = now(), comprobante = null where id = p_id;
  perform public.cfx_avisar(g.cuenta, '✅ Pago aprobado', case when h is not null then case when g.producto is not null then '🧩 Módulo activo' else 'Premium activo' end || ' hasta el ' || to_char(h at time zone 'America/Santiago', 'DD/MM/YYYY') || '. ¡Gracias!' else 'Gracias, tu pago quedó registrado.' end);
  return jsonb_build_object('estado', 'aprobado', 'dias', d, 'hasta', h);
end $$;
revoke all on function public.cfx_pago_aprobar(uuid, int, text) from public, anon, authenticated;

create or replace function public.cfx_pago_resolver(p_id uuid, p_aprobar boolean, p_dias int default null, p_motivo text default '') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare g public.cfx_pagos; d int; hasta timestamptz;
begin
  perform public.super_check();
  select * into g from public.cfx_pagos where id = p_id and estado = 'pendiente' for update;
  if g.id is null then raise exception 'Pago no encontrado o ya resuelto'; end if;
  d := coalesce(p_dias, public.cfx_dias_sugeridos(g));
  if p_aprobar then
    return public.cfx_pago_aprobar(p_id, d, p_motivo);
  else
    update public.cfx_pagos set estado = 'rechazado', motivo = left(coalesce(nullif(p_motivo, ''), 'No pudimos validar el comprobante'), 200), resuelto = now(), comprobante = null where id = p_id;
    perform public.cfx_avisar(g.cuenta, '⚠️ Pago rechazado', left(coalesce(nullif(p_motivo, ''), 'No pudimos validar el comprobante'), 200) || '. Puedes subirlo de nuevo.');
  end if;
  return jsonb_build_object('estado', case when p_aprobar then 'aprobado' else 'rechazado' end, 'dias', d, 'hasta', hasta);
end $$;

-- Liberar el registro por N días (0 = terminar ahora). Sin p_dias solo devuelve cómo está.
create or replace function public.cfx_liberar(p_dias int default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v jsonb := (select valor from public.cfx_config where clave = 'liberar');
begin
  perform public.super_check();
  if p_dias is not null then
    if p_dias < 0 or p_dias > 90 then raise exception 'De 0 a 90 días'; end if;
    v := case when p_dias = 0 then coalesce(v, '{}'::jsonb) || jsonb_build_object('hasta', least(coalesce((v ->> 'hasta')::timestamptz, now()), now()))
         else jsonb_build_object('desde', case when (v ->> 'hasta')::timestamptz > now() then v -> 'desde' else to_jsonb(now()) end, 'hasta', now() + make_interval(days => p_dias)) end;
    insert into public.cfx_config (clave, valor) values ('liberar', v) on conflict (clave) do update set valor = excluded.valor;
  end if;
  return jsonb_build_object('desde', v -> 'desde', 'hasta', v -> 'hasta', 'activo', coalesce((v ->> 'hasta')::timestamptz > now(), false));
end $$;
revoke all on function public.cfx_liberar(int) from public, anon;
grant execute on function public.cfx_liberar(int) to authenticated;

-- Cuentas que no pagan el inicio (por ejemplo, las que creas tú de regalo).
create or replace function public.cfx_exento(p_cuenta uuid, p_si boolean, p_nota text default '') returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.super_check();
  if p_si then insert into public.cfx_exentos (cuenta, nota) values (p_cuenta, left(coalesce(p_nota, ''), 200)) on conflict (cuenta) do update set nota = excluded.nota;
  else delete from public.cfx_exentos where cuenta = p_cuenta; end if;
end $$;

create or replace function public.cfx_exento_email(p_email text, p_si boolean) returns text
language plpgsql security definer set search_path = '' as $$
declare u uuid;
begin
  perform public.super_check();
  select id into u from auth.users where lower(email) = lower(trim(coalesce(p_email, '')));
  if u is null then raise exception 'No hay una cuenta con ese correo en esta app'; end if;
  perform public.cfx_exento(u, p_si, 'Desde el Centro de Mando');
  return lower(trim(p_email));
end $$;

revoke all on function public.cfx_exento_email(text, boolean) from public, anon;
grant execute on function public.cfx_exento_email(text, boolean) to authenticated;
revoke all on function public.cfx_pago_estado(), public.cfx_pago_pedir(text, int, text, text, text, text, int, text), public.cfx_pagos_config(), public.cfx_pagos_config_guardar(jsonb),
  public.cfx_pagos_lista(text), public.cfx_pago_comprobante(uuid), public.cfx_pago_resolver(uuid, boolean, int, text), public.cfx_exento(uuid, boolean, text) from public, anon;
grant execute on function public.cfx_pago_estado(), public.cfx_pago_pedir(text, int, text, text, text, text, int, text), public.cfx_pagos_config(), public.cfx_pagos_config_guardar(jsonb),
  public.cfx_pagos_lista(text), public.cfx_pago_comprobante(uuid), public.cfx_pago_resolver(uuid, boolean, int, text), public.cfx_exento(uuid, boolean, text) to authenticated;
revoke all on function public.cfx_yo(), public.cfx_dar_premium(uuid, text, int), public.cfx_avisar(uuid, text, text), public.cfx_avisar_admin(text, text) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- G85 ⚡ Pago AUTOMÁTICO con Mercado Pago (Checkout Pro) para pagar la app: Premium, primer pago y módulos.
--   CodeFix pega SU Access Token una vez en CM → Pagos (se guarda en las 7 apps; nadie lo puede leer después).
--   La persona toca "⚡ Pagar con Mercado Pago" → paga → al volver (o cada 2 min) la base lo confirma con Mercado Pago,
--   activa el plan sola, le llega push "✅ Pago aprobado" y al Centro de Mando "⚡ Pago automático". Sin comprobante.
--   El link general (abierto, con pantallazo) sigue igual: ese lo revisa el administrador.
-- ---------------------------------------------------------------------
do $$ begin create extension if not exists http with schema extensions; exception when others then raise notice 'http: %', sqlerrm; end $$;

create or replace function public.cfx_mp_api(p_token text, p_metodo text, p_ruta text, p_cuerpo jsonb default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare st int; c text;
begin
  perform extensions.http_set_curlopt('CURLOPT_TIMEOUT', '10');
  execute 'select status, content from extensions.http(row($1, $2, $3, $4, $5)::extensions.http_request)' into st, c
    using p_metodo, 'https://api.mercadopago.com' || p_ruta, array[row('Authorization', 'Bearer ' || p_token)::extensions.http_header],
          'application/json', p_cuerpo::text;
  return jsonb_build_object('status', st, 'body', case when c ~ '^\s*[\{\[]' then c::jsonb end);
exception when others then
  return jsonb_build_object('status', 0, 'error', sqlerrm);
end $$;

-- G99 a ⚡ AVISO INSTANTÁNEO de Mercado Pago (webhook). Cada cobro lleva notification_url = función de la app + ?cfx_mp=<ref>.
--   La función solo llama cfx_mp_aviso(ref): NO se confía en lo que manda MP; la base vuelve a preguntarle por ESE cobro.
--   Si no hay URL (o el aviso no llega), todo sigue igual: se confirma al volver y con el cron de cada 1 min.
--   URL: cfx_config 'mp_aviso' → {"url": ...} (opcional) · si no, gancho de la app cfx_mp_aviso_url_app().
create table if not exists public.cfx_mp_avisos (ref text primary key, at timestamptz not null default now());
alter table public.cfx_mp_avisos enable row level security;
revoke all on public.cfx_mp_avisos from anon, authenticated;

create or replace function public.cfx_mp_notif(p_ref text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare u text := (select valor ->> 'url' from public.cfx_config where clave = 'mp_aviso');
begin
  if coalesce(u, '') = '' and to_regprocedure('public.cfx_mp_aviso_url_app()') is not null then
    begin execute 'select public.cfx_mp_aviso_url_app()' into u; exception when others then u := null; end;
  end if;
  if coalesce(u, '') !~ '^https://[^\s"<>?#]+$' or p_ref is null then return '{}'::jsonb; end if;
  return jsonb_build_object('notification_url', u || '?cfx_mp=' || p_ref);
end $$;
revoke all on function public.cfx_mp_notif(text) from public, anon, authenticated;

-- p:<id> = pago de la app (cfx_pagos) · n:<id> = cobro del negocio (mp_negocio.sql) · otra letra = gancho cfx_mp_aviso_app(ref).
create or replace function public.cfx_mp_aviso(p_ref text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare r text := lower(left(coalesce(p_ref, ''), 80)); i uuid; ok boolean := false;
begin
  if r !~ '^[a-z]:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then return false; end if;
  i := substr(r, 3)::uuid;
  -- Freno: el mismo cobro se pregunta a MP como mucho 1 vez cada 5 s (MP manda varios avisos por pago).
  if exists (select 1 from public.cfx_mp_avisos where ref = r and at > now() - interval '5 seconds') then return false; end if;
  insert into public.cfx_mp_avisos (ref) values (r) on conflict (ref) do update set at = now();
  delete from public.cfx_mp_avisos where at < now() - interval '3 days';
  if left(r, 1) in ('p', 'f') then
    if exists (select 1 from public.cfx_pagos where id = i and medio in ('mp', 'flow') and estado = 'pendiente') then ok := public.cfx_mp_confirmar(i) = 'aprobado'; end if;
  elsif left(r, 1) = 'n' then
    if to_regprocedure('public.cfx_mp_neg_confirmar(uuid)') is not null then execute 'select public.cfx_mp_neg_confirmar($1)' into ok using i; end if;
  elsif to_regprocedure('public.cfx_mp_aviso_app(text)') is not null then
    execute 'select public.cfx_mp_aviso_app($1)' into ok using r;
  end if;
  return coalesce(ok, false);
exception when others then return false;
end $$;
revoke all on function public.cfx_mp_aviso(text) from public, anon, authenticated;
grant execute on function public.cfx_mp_aviso(text) to service_role;

-- Lo que cuesta el plan (igual que lo muestra la app): precio (− cupón, o − descuento Premium en módulos) + cargo por pago online.
create or replace function public.cfx_mp_monto(p_periodo text, p_meses int, p_producto text, p_cupon text) returns int
language plpgsql stable security definer set search_path = '' as $$
declare c jsonb := (select valor from public.cfx_config where clave = 'pagos'); y jsonb := public.cfx_yo(); g jsonb; v jsonb; b numeric; d int := 0;
begin
  if p_producto is not null then
    v := public.cfx_venta();
    -- G195: el mismo precio que ve el negocio en 🧩 Módulos (lanzamiento, Premium, oferta o cantidad, cupón de módulos).
    if public.cfx_equipos_n(p_producto) is null and to_regprocedure('public.cfx_modulo_precio_neg(text,uuid,text)') is not null then
      b := (public.cfx_modulo_precio_neg(p_producto, public.cfx_negocio_cuenta((y ->> 'id')::uuid), p_cupon) ->> 'precio')::numeric;
    else
      if public.cfx_negocio_premium(public.cfx_negocio_cuenta((y ->> 'id')::uuid)) then d := greatest(0, least(90, coalesce((v ->> 'descuento_premium')::int, 0))); end if;
      b := round(public.cfx_venta_precio(p_producto) * (100 - d) / 100.0);
    end if;
    if p_periodo = 'anual' then b := b * greatest(1, least(12, coalesce((v ->> 'anual_meses')::int, 10))); end if;
  else
    g := case when y ->> 'rol' = 'cliente' then c -> 'cliente' else c -> 'negocio' end;
    b := case p_periodo when 'inicio' then coalesce(nullif((c #>> '{negocio,inicio}')::numeric, 0), (c #>> '{negocio,mensual}')::numeric)
                        when 'mensual' then (g ->> 'mensual')::numeric when 'meses' then (g ->> 'mensual')::numeric * coalesce(p_meses, 1)
                        when 'anual' then (g ->> 'anual')::numeric end;
    if p_cupon is not null then b := round(b * (100 - public.cfx_cupon_ver(p_cupon)) / 100.0); end if;
  end if;
  b := coalesce(b, 0);
  return (b + ceil(b * coalesce((c ->> 'comision_pct')::numeric, 0) / 100))::int;
end $$;

-- Busca en Mercado Pago el pago aprobado de este cobro; si está (monto completo), lo aprueba y avisa (push a la persona y al CM).
create or replace function public.cfx_mp_confirmar(p_id uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare g public.cfx_pagos; tk text := public.cfx_secreto((select valor ->> 'token' from public.cfx_config where clave = 'mp')); r jsonb; pg jsonb;
begin
  select * into g from public.cfx_pagos where id = p_id for update;
  if g.medio = 'flow' and g.estado = 'pendiente' then return public.cfx_flow_confirmar(p_id); end if;  -- G38
  if g.id is null or g.medio <> 'mp' or g.estado <> 'pendiente' then return g.estado; end if;
  if coalesce(tk, '') = '' then return g.estado; end if;
  r := public.cfx_mp_api(tk, 'GET', '/v1/payments/search?sort=date_created&criteria=desc&external_reference=' || g.id::text);
  select e into pg from jsonb_array_elements(coalesce(r #> '{body,results}', '[]'::jsonb)) e
  where e ->> 'status' = 'approved' and e ->> 'external_reference' = g.id::text
    and coalesce(e ->> 'currency_id', 'CLP') = 'CLP' and (e ->> 'transaction_amount')::numeric >= g.monto
    and not exists (select 1 from public.cfx_pagos z where z.mp_pago = e ->> 'id') limit 1;
  if pg is null then
    -- Abrió Mercado Pago y no pagó en 2 días: se cierra (queda en el historial, nada se borra).
    if g.creado < now() - interval '2 days' then
      update public.cfx_pagos set estado = 'rechazado', motivo = 'No se completó el pago en Mercado Pago', resuelto = now() where id = g.id;
      return 'rechazado';
    end if;
    return g.estado;
  end if;
  update public.cfx_pagos set mp_pago = left(pg ->> 'id', 40) where id = g.id;
  begin
    perform public.cfx_pago_aprobar(g.id, null, '⚡ Mercado Pago n° ' || left(pg ->> 'id', 40));
  exception when others then
    -- G87 K: no se pudo activar solo → el pago igual queda aprobado con una 🔑 key de respaldo (nunca se pierde lo pagado).
    select * into g from public.cfx_pagos where id = p_id;
    perform public.cfx_pago_key(g, public.cfx_dias_sugeridos(g), 'aprobado', '⚡ Mercado Pago n° ' || left(pg ->> 'id', 40) || ' · activación falló (' || left(sqlerrm, 80) || '): key de respaldo');
  end;
  begin
    perform public.cfx_al_cm('⚡ Pago automático aprobado', coalesce(nullif(g.nombre, ''), g.email) || ' · $' || g.monto || coalesce(' · 🧩 ' || g.producto, '') ||
      ' (' || case g.periodo when 'meses' then g.meses || ' meses' else g.periodo end || ', Mercado Pago)' || coalesce(' · cupón ' || g.cupon, ''), 'pago');
  exception when others then null; end;
  return 'aprobado';
end $$;

-- La persona paga: crea el cobro y devuelve la página de Mercado Pago (G38: o la de Flow; p_medio 'mp' | 'flow').
drop function if exists public.cfx_mp_pagar(text, int, text, text, text);
create or replace function public.cfx_auto_pagar(p_medio text, p_periodo text, p_meses int, p_producto text, p_cupon text, p_volver text, p_regalo boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare y jsonb := public.cfx_yo(); m jsonb := public.cfx_llaves((select valor from public.cfx_config where clave = 'mp')); cup text := nullif(upper(trim(coalesce(p_cupon, ''))), '');
        v text := left(coalesce(p_volver, ''), 500); monto int; i uuid; r jsonb; x uuid; tit text;
begin
  if y is null or (y ->> 'id') is null then raise exception 'Inicia sesión'; end if;
  if p_medio not in ('mp', 'flow') or (p_medio = 'mp' and not public.cfx_mp_on()) or (p_medio = 'flow' and not public.cfx_flow_on()) then
    raise exception 'El pago automático no está disponible. Usa el link de pago o la transferencia.'; end if;
  if y ->> 'rol' not in ('negocio', 'cliente') then raise exception 'Pide al dueño de la cuenta que haga el pago'; end if;
  if p_periodo not in ('inicio', 'mensual', 'meses', 'anual') then raise exception 'Elige un plan'; end if;
  if p_periodo = 'meses' and coalesce(p_meses, 0) not between 2 and 11 then raise exception 'Elige de 2 a 11 meses'; end if;
  if coalesce(p_regalo, false) and p_periodo = 'inicio' then raise exception 'El primer pago es para tu cuenta: elige otro plan para regalar'; end if;
  if coalesce(p_regalo, false) and p_producto is not null and y ->> 'rol' <> 'negocio' then raise exception 'Los módulos se regalan desde una cuenta de negocio'; end if;
  if p_producto is not null and not coalesce(p_regalo, false) then
    if public.cfx_negocio_dueno(public.cfx_negocio_cuenta((y ->> 'id')::uuid)) is distinct from (y ->> 'id')::uuid then raise exception 'Pide al dueño del negocio que haga el pago'; end if;  -- G164 b: Billetera (el negocio no es la cuenta)
    if p_periodo not in ('mensual', 'anual') or not public.cfx_venta_item_ok(p_producto) then raise exception 'Módulo no válido'; end if;
    if public.cfx_modulo_pronto(p_producto) is not null then raise exception '🔜 Todavía no disponible: %', public.cfx_modulo_pronto(p_producto); end if;  -- G163
    if cup is not null and public.cfx_equipos_n(p_producto) is not null then cup := null; end if;  -- G195: el cupón de módulos se valida en cfx_mp_monto
  elsif p_producto is not null then
    if p_periodo not in ('mensual', 'anual') or not public.cfx_venta_item_ok(p_producto) then raise exception 'Módulo no válido'; end if;
    if public.cfx_modulo_pronto(p_producto) is not null then raise exception '🔜 Todavía no disponible: %', public.cfx_modulo_pronto(p_producto); end if;  -- G163
    cup := null;
  end if;
  if exists (select 1 from public.cfx_pagos where cuenta = (y ->> 'id')::uuid and estado = 'pendiente' and medio not in ('mp', 'flow')) then raise exception 'Ya tienes un pago en revisión. Te avisamos apenas se apruebe.'; end if;
  if (select count(*) from public.cfx_pagos where cuenta = (y ->> 'id')::uuid and medio in ('mp', 'flow') and creado > now() - interval '1 day') >= 10 then raise exception 'Demasiados intentos hoy. Escribe a soporte.'; end if;
  monto := public.cfx_mp_monto(p_periodo, p_meses, p_producto, cup);
  if monto < 1 then raise exception 'Este plan aún no tiene precio'; end if;
  -- Un intento anterior sin pagar: se revisa (por si sí pagó) y se cierra; nunca se borra.
  for x in select id from public.cfx_pagos where cuenta = (y ->> 'id')::uuid and estado = 'pendiente' and medio in ('mp', 'flow') loop
    if public.cfx_mp_confirmar(x) = 'aprobado' then return jsonb_build_object('ok', true, 'aprobado', true); end if;
    update public.cfx_pagos set estado = 'rechazado', motivo = 'Volviste a pagar en línea', resuelto = now() where id = x and estado = 'pendiente' and mp_pago is null;
  end loop;
  insert into public.cfx_pagos (cuenta, email, nombre, rol, periodo, monto, medio, nota, cupon, meses, producto, mp_desde, regalo)
  values ((y ->> 'id')::uuid, coalesce(y ->> 'email', ''), left(coalesce(y ->> 'nombre', ''), 80), y ->> 'rol', p_periodo, monto, p_medio,
          case when coalesce(p_regalo, false) then '🎁 Regalo · ' else '' end || case p_medio when 'flow' then '⚡ Flow automático' else '⚡ Mercado Pago automático' end, cup,
          case when p_periodo = 'meses' then p_meses end, p_producto, now(), coalesce(p_regalo, false))
  returning id into i;
  tit := case when coalesce(p_regalo, false) then '🎁 Regalo · ' else '' end || case when p_producto is not null then 'Módulo ' || p_producto else 'Premium' end || ' · ' ||
         case p_periodo when 'anual' then '1 año' when 'meses' then p_meses || ' meses' else '1 mes' end;
  if v !~ '^https://[^\s"<>]+$' then v := null; end if;
  if p_medio = 'flow' then return public.cfx_flow_cobro(i, tit, monto, coalesce(y ->> 'email', ''), v); end if;
  r := public.cfx_mp_api(m ->> 'token', 'POST', '/checkout/preferences', jsonb_build_object(
    'items', jsonb_build_array(jsonb_build_object('id', i, 'title', left('CodeFix · ' || tit, 120), 'quantity', 1, 'currency_id', 'CLP', 'unit_price', monto)),
    'external_reference', i::text, 'statement_descriptor', 'CODEFIX',
    'payer', jsonb_build_object('email', coalesce(y ->> 'email', '')),
    'payment_methods', jsonb_build_object('excluded_payment_types', jsonb_build_array(jsonb_build_object('id', 'ticket'))))
    || public.cfx_mp_notif('p:' || i::text)
    || case when v is null then '{}'::jsonb else jsonb_build_object('back_urls', jsonb_build_object('success', v, 'pending', v, 'failure', v), 'auto_return', 'approved') end);
  if coalesce((r ->> 'status')::int, 0) not in (200, 201) or r #>> '{body,init_point}' is null then
    update public.cfx_pagos set estado = 'rechazado', motivo = 'Mercado Pago no respondió', resuelto = now() where id = i;
    return jsonb_build_object('ok', false, 'error', 'Mercado Pago no respondió. Intenta de nuevo o usa el link de pago.');
  end if;
  return jsonb_build_object('ok', true, 'url', r #>> '{body,init_point}', 'id', i, 'monto', monto);
end $$;
revoke all on function public.cfx_auto_pagar(text, text, int, text, text, text, boolean) from public, anon, authenticated;
create or replace function public.cfx_mp_pagar(p_periodo text, p_meses int default null, p_producto text default null, p_cupon text default null, p_volver text default null, p_regalo boolean default false) returns jsonb
language sql security definer set search_path = '' as $$ select public.cfx_auto_pagar('mp', p_periodo, p_meses, p_producto, p_cupon, p_volver, p_regalo) $$;
create or replace function public.cfx_flow_pagar(p_periodo text, p_meses int default null, p_producto text default null, p_cupon text default null, p_volver text default null, p_regalo boolean default false) returns jsonb
language sql security definer set search_path = '' as $$ select public.cfx_auto_pagar('flow', p_periodo, p_meses, p_producto, p_cupon, p_volver, p_regalo) $$;

-- Al volver de Mercado Pago (o al tocar "Ya pagué"): revisa mis cobros abiertos.
create or replace function public.cfx_mp_revisar() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare y jsonb := public.cfx_yo(); x uuid; e text; ok boolean := false;
begin
  if y is null or (y ->> 'id') is null then raise exception 'Inicia sesión'; end if;
  for x in select id from public.cfx_pagos where cuenta = (y ->> 'id')::uuid and estado = 'pendiente' and medio in ('mp', 'flow') loop
    e := public.cfx_mp_confirmar(x); ok := ok or e = 'aprobado';
  end loop;
  -- G108 🔁 renovación automática: al volver de MP también revisa mis suscripciones (cobro nuevo = aprobado).
  begin ok := public.cfx_mp_subs_revisar_mias((y ->> 'id')::uuid) > 0 or ok; exception when others then null; end;
  return jsonb_build_object('aprobado', ok, 'pendiente', exists (select 1 from public.cfx_pagos where cuenta = (y ->> 'id')::uuid and estado = 'pendiente' and medio in ('mp', 'flow')),
    -- G87 K: el último pago automático aprobado (para 🎉 "Activo hasta…", 🧾 comprobante y la 🎁 key).
    'pago', case when ok then (select to_jsonb(q) from (select id, periodo, meses, monto, medio, producto, hasta, dias, regalo, key_regalo, mp_pago, cupon, resuelto, email, nombre, boleta
      from public.cfx_pagos where cuenta = (y ->> 'id')::uuid and estado = 'aprobado' and medio in ('mp', 'flow') order by resuelto desc nulls last limit 1) q) end,
    'subs', public.cfx_mp_subs_de((y ->> 'id')::uuid));
end $$;

-- "Pagar de otra forma": cierra el cobro de Mercado Pago sin pagar (queda en el historial).
create or replace function public.cfx_mp_cancelar() returns void
language plpgsql security definer set search_path = '' as $$
declare y jsonb := public.cfx_yo();
begin
  if y is null or (y ->> 'id') is null then raise exception 'Inicia sesión'; end if;
  perform public.cfx_mp_revisar();
  update public.cfx_pagos set estado = 'rechazado', motivo = 'Elegiste otra forma de pago', resuelto = now()
  where cuenta = (y ->> 'id')::uuid and estado = 'pendiente' and medio in ('mp', 'flow') and mp_pago is null;
end $$;

-- Cada 2 minutos: por si la persona pagó y no volvió a la app.
create or replace function public.cfx_mp_revisar_pendientes() returns int
language plpgsql security definer set search_path = '' as $$
declare x uuid; n int := 0;
begin
  if not (public.cfx_mp_on() or public.cfx_flow_on()) then return 0; end if;
  for x in select id from public.cfx_pagos where estado = 'pendiente' and medio in ('mp', 'flow') order by creado desc limit 60 loop
    begin if public.cfx_mp_confirmar(x) = 'aprobado' then n := n + 1; end if; exception when others then null; end;
  end loop;
  return n;
end $$;

-- ---------- Administrador (CM → Pagos → ⚡ Mercado Pago automático) ----------
create or replace function public.cfx_mp_estado() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare m jsonb := (select valor from public.cfx_config where clave = 'mp');
begin
  perform public.super_check();
  return jsonb_build_object('conectado', coalesce(m ->> 'token', '') <> '', 'activo', public.cfx_mp_on(), 'nick', m ->> 'nick', 'fin', right(public.cfx_secreto(m ->> 'token'), 4),
    'desde', m -> 'desde', 'rotar', coalesce((m ->> 'desde')::timestamptz < now() - interval '365 days', false));
end $$;

-- Conecta (token), prende/pausa (p_activo) o desconecta (sin token y p_activo null).
create or replace function public.cfx_mp_guardar(p_token text, p_activo boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare tk text := nullif(regexp_replace(coalesce(p_token, ''), '\s', '', 'g'), ''); m jsonb := (select valor from public.cfx_config where clave = 'mp'); r jsonb;
begin
  perform public.super_check();
  if tk is null then
    if p_activo is null then delete from public.cfx_config where clave = 'mp';
    elsif coalesce(m ->> 'token', '') = '' then raise exception 'Pega tu Access Token de Mercado Pago';
    else update public.cfx_config set valor = valor || jsonb_build_object('activo', p_activo) where clave = 'mp'; end if;
    return public.cfx_mp_estado();
  end if;
  if tk !~ '^(APP_USR|TEST)-[A-Za-z0-9-]{20,}$' or length(tk) > 300 then raise exception 'Ese no es un Access Token: empieza con APP_USR-'; end if;
  r := public.cfx_mp_api(tk, 'GET', '/users/me');
  if coalesce((r ->> 'status')::int, 0) = 0 then raise exception 'No se pudo conectar con Mercado Pago. Intenta de nuevo.'; end if;
  if (r ->> 'status')::int <> 200 then raise exception 'Mercado Pago no aceptó el token: copia el Access Token de producción'; end if;
  insert into public.cfx_config (clave, valor) values ('mp', jsonb_build_object('token', tk, 'activo', coalesce(p_activo, true),
    'nick', left(coalesce(r #>> '{body,nickname}', r #>> '{body,email}', ''), 80)))
  on conflict (clave) do update set valor = excluded.valor;
  return public.cfx_mp_estado();
end $$;

-- "🔄 Revisar" un cobro de Mercado Pago desde CM → Pagos.
create or replace function public.cfx_mp_revisar_admin(p_id uuid) returns text
language plpgsql security definer set search_path = '' as $$
begin
  perform public.super_check();
  return public.cfx_mp_confirmar(p_id);
end $$;

revoke all on function public.cfx_mp_api(text, text, text, jsonb), public.cfx_mp_monto(text, int, text, text), public.cfx_mp_confirmar(uuid), public.cfx_mp_revisar_pendientes() from public, anon, authenticated;
revoke all on function public.cfx_mp_pagar(text, int, text, text, text, boolean), public.cfx_mp_revisar(), public.cfx_mp_cancelar(), public.cfx_mp_estado(), public.cfx_mp_guardar(text, boolean), public.cfx_mp_revisar_admin(uuid) from public, anon;
revoke all on function public.cfx_flow_pagar(text, int, text, text, text, boolean) from public, anon;
grant execute on function public.cfx_flow_pagar(text, int, text, text, text, boolean) to authenticated;
grant execute on function public.cfx_mp_pagar(text, int, text, text, text, boolean), public.cfx_mp_revisar(), public.cfx_mp_cancelar(), public.cfx_mp_estado(), public.cfx_mp_guardar(text, boolean), public.cfx_mp_revisar_admin(uuid) to authenticated;
do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'cfx-mp';
  perform cron.schedule('cfx-mp', '* * * * *', 'select public.cfx_mp_revisar_pendientes()');
exception when others then
  raise notice 'Revisión de Mercado Pago no programada (%).', sqlerrm;
end $$;

-- ---------------------------------------------------------------------
-- G38 ⚡ FLOW (flow.cl): segundo pago automático para pagar la app, igual que Mercado Pago. Decisión Claude (G33): Flow trae en
--   UNA sola cuenta Webpay (débito/crédito/prepago), transferencia (Khipu) y MACH → Khipu y Webpay directo no hacen falta aparte.
--   CodeFix pega su API Key + Secret Key en CM → Pagos (se guardan en las 7; nadie los lee después). Cobro: medio 'flow' en cfx_pagos;
--   se confirma preguntándole a Flow (getStatusByCommerceId: pagado + monto completo + n° de Flow usado 1 vez) al volver, con el
--   aviso de Flow (función de la app ?cfx_mp=f:<id>, el mismo de MP) y con el cron de cada 1 min. Flow vuelve con POST: la función
--   de la app lo pasa a la página con ?cfx_volver=1 (cfx_pago_volver); si no hay función, vuelve directo a la app.
-- ---------------------------------------------------------------------
alter table public.cfx_pagos add column if not exists volver text;

create or replace function public.cfx_url_cod(p text) returns text
language sql immutable set search_path = '' as $$
  select coalesce(string_agg(case when ch ~ '^[A-Za-z0-9_.~-]$' then ch else regexp_replace(upper(encode(convert_to(ch, 'UTF8'), 'hex')), '(..)', '%\1', 'g') end, '' order by n), '')
  from regexp_split_to_table(coalesce(p, ''), '') with ordinality t(ch, n)
$$;

-- Llama a Flow firmando (HMAC-SHA256 de los parámetros ordenados: nombre+valor). p_cfg: llaves a probar (si no, las guardadas).
create or replace function public.cfx_flow_api(p_metodo text, p_ruta text, p_params jsonb, p_cfg jsonb default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare f jsonb := public.cfx_llaves(coalesce(p_cfg, (select valor from public.cfx_config where clave = 'flow'))); pr jsonb; firma text; q text; st int; c text;
        base text := case when coalesce((f ->> 'sandbox')::boolean, false) then 'https://sandbox.flow.cl/api' else 'https://www.flow.cl/api' end;
begin
  if coalesce(f ->> 'apikey', '') = '' or coalesce(f ->> 'secret', '') = '' then return jsonb_build_object('status', 0, 'error', 'Flow sin llaves'); end if;
  pr := coalesce(p_params, '{}'::jsonb) || jsonb_build_object('apiKey', f ->> 'apikey');
  select string_agg(k || v, '' order by k collate "C"), string_agg(k || '=' || public.cfx_url_cod(v), '&' order by k collate "C") into firma, q from jsonb_each_text(pr) t(k, v);
  q := q || '&s=' || encode(extensions.hmac(convert_to(firma, 'UTF8'), convert_to(f ->> 'secret', 'UTF8'), 'sha256'), 'hex');
  perform extensions.http_set_curlopt('CURLOPT_TIMEOUT', '10');
  if upper(p_metodo) = 'GET' then
    execute 'select status, content from extensions.http(row($1, $2, $3, $4, $5)::extensions.http_request)' into st, c
      using 'GET', base || p_ruta || '?' || q, array[]::extensions.http_header[], null::text, null::text;
  else
    execute 'select status, content from extensions.http(row($1, $2, $3, $4, $5)::extensions.http_request)' into st, c
      using 'POST', base || p_ruta, array[]::extensions.http_header[], 'application/x-www-form-urlencoded', q;
  end if;
  return jsonb_build_object('status', st, 'body', case when c ~ '^\s*[\{\[]' then c::jsonb end);
exception when others then
  return jsonb_build_object('status', 0, 'error', sqlerrm);
end $$;

-- Crea el cobro en Flow (lo llama cfx_auto_pagar con el cobro ya anotado) y devuelve la página de pago.
create or replace function public.cfx_flow_cobro(p_id uuid, p_titulo text, p_monto int, p_email text, p_volver text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n text := public.cfx_mp_notif('f:' || p_id::text) ->> 'notification_url'; r jsonb;
begin
  if coalesce(p_email, '') !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    update public.cfx_pagos set estado = 'rechazado', motivo = 'Falta un correo válido para Flow', resuelto = now() where id = p_id;
    return jsonb_build_object('ok', false, 'error', 'Tu cuenta no tiene un correo válido. Usa otra forma de pago.');
  end if;
  if n is null and p_volver is null then
    update public.cfx_pagos set estado = 'rechazado', motivo = 'Sin dirección de regreso', resuelto = now() where id = p_id;
    return jsonb_build_object('ok', false, 'error', 'Flow no está listo en esta app. Usa otra forma de pago.');
  end if;
  update public.cfx_pagos set volver = p_volver where id = p_id;
  r := public.cfx_flow_api('POST', '/payment/create', jsonb_build_object('commerceOrder', p_id::text, 'subject', left('CodeFix · ' || p_titulo, 120),
    'currency', 'CLP', 'amount', p_monto::text, 'email', p_email, 'paymentMethod', '9',
    'urlConfirmation', coalesce(n, p_volver), 'urlReturn', coalesce(n || '&cfx_volver=1', p_volver)));
  if coalesce((r ->> 'status')::int, 0) <> 200 or coalesce(r #>> '{body,url}', '') !~ '^https://' or coalesce(r #>> '{body,token}', '') = '' then
    update public.cfx_pagos set estado = 'rechazado', motivo = 'Flow no respondió', resuelto = now() where id = p_id;
    return jsonb_build_object('ok', false, 'error', 'Flow no respondió. Intenta de nuevo o usa otra forma de pago.');
  end if;
  return jsonb_build_object('ok', true, 'url', (r #>> '{body,url}') || '?token=' || public.cfx_url_cod(r #>> '{body,token}'), 'id', p_id, 'monto', p_monto);
end $$;

-- Pregunta a Flow por ESTE cobro; pagado (status 2) con el monto completo y un n° de Flow no usado → aprueba y avisa.
create or replace function public.cfx_flow_confirmar(p_id uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare g public.cfx_pagos; r jsonb; b jsonb; nro text;
begin
  select * into g from public.cfx_pagos where id = p_id for update;
  if g.id is null or g.medio <> 'flow' or g.estado <> 'pendiente' then return g.estado; end if;
  r := public.cfx_flow_api('GET', '/payment/getStatusByCommerceId', jsonb_build_object('commerceId', g.id::text));
  b := r -> 'body';
  if coalesce((r ->> 'status')::int, 0) <> 200 or b is null or coalesce((b ->> 'status')::int, 0) <> 2 or b ->> 'commerceOrder' is distinct from g.id::text
     or coalesce(b ->> 'currency', 'CLP') <> 'CLP' or coalesce((b ->> 'amount')::numeric, 0) < g.monto
     or exists (select 1 from public.cfx_pagos z where z.mp_pago = 'flow:' || (b ->> 'flowOrder')) then
    if g.creado < now() - interval '2 days' then
      update public.cfx_pagos set estado = 'rechazado', motivo = 'No se completó el pago en Flow', resuelto = now() where id = g.id;
      return 'rechazado';
    end if;
    return g.estado;
  end if;
  nro := left(b ->> 'flowOrder', 30);
  update public.cfx_pagos set mp_pago = 'flow:' || nro where id = g.id;
  begin
    perform public.cfx_pago_aprobar(g.id, null, '⚡ Flow n° ' || nro);
  exception when others then
    select * into g from public.cfx_pagos where id = p_id;
    perform public.cfx_pago_key(g, public.cfx_dias_sugeridos(g), 'aprobado', '⚡ Flow n° ' || nro || ' · activación falló (' || left(sqlerrm, 80) || '): key de respaldo');
  end;
  begin
    perform public.cfx_al_cm('⚡ Pago automático aprobado', coalesce(nullif(g.nombre, ''), g.email) || ' · $' || g.monto || coalesce(' · 🧩 ' || g.producto, '') ||
      ' (' || case g.periodo when 'meses' then g.meses || ' meses' else g.periodo end || ', Flow)' || coalesce(' · cupón ' || g.cupon, ''), 'pago');
  exception when others then null; end;
  return 'aprobado';
end $$;

-- La función de la app: a dónde vuelve la persona después de Flow (solo cobros de Flow de los últimos 2 días).
create or replace function public.cfx_pago_volver(p_ref text) returns text
language plpgsql stable security definer set search_path = '' as $$
declare r text := lower(left(coalesce(p_ref, ''), 80));
begin
  if r !~ '^[fn]:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then return null; end if;
  if left(r, 1) = 'n' then  -- G107 💳 Flow propio del negocio
    return (select volver from public.cfx_mp_neg_cobros where id = substr(r, 3)::uuid and medio = 'flow' and created_at > now() - interval '2 days' and volver ~ '^https://[^\s"<>]+$');
  end if;
  return (select volver from public.cfx_pagos where id = substr(r, 3)::uuid and medio = 'flow' and creado > now() - interval '2 days' and volver ~ '^https://[^\s"<>]+$');
end $$;

-- ---------- Administrador (CM → Pagos → ⚡ Flow) ----------
create or replace function public.cfx_flow_estado() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare f jsonb := (select valor from public.cfx_config where clave = 'flow');
begin
  perform public.super_check();
  return jsonb_build_object('conectado', coalesce(f ->> 'apikey', '') <> '', 'activo', public.cfx_flow_on(), 'sandbox', coalesce((f ->> 'sandbox')::boolean, false), 'fin', right(public.cfx_secreto(f ->> 'apikey'), 4),
    'desde', f -> 'desde', 'rotar', coalesce((f ->> 'desde')::timestamptz < now() - interval '365 days', false));
end $$;

-- Conecta (llaves), prende/pausa (p_activo) o desconecta (sin llaves y p_activo null). p_sandbox = cuenta de pruebas de Flow.
create or replace function public.cfx_flow_guardar(p_apikey text, p_secret text, p_activo boolean, p_sandbox boolean default false) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare k text := nullif(regexp_replace(coalesce(p_apikey, ''), '\s', '', 'g'), ''); sc text := nullif(regexp_replace(coalesce(p_secret, ''), '\s', '', 'g'), '');
        f jsonb := (select valor from public.cfx_config where clave = 'flow'); cfg jsonb; r jsonb;
begin
  perform public.super_check();
  if k is null and sc is null then
    if p_activo is null then delete from public.cfx_config where clave = 'flow';
    elsif coalesce(f ->> 'apikey', '') = '' then raise exception 'Pega tu API Key y tu Secret Key de Flow';
    else update public.cfx_config set valor = valor || jsonb_build_object('activo', p_activo) where clave = 'flow'; end if;
    return public.cfx_flow_estado();
  end if;
  if k is null or sc is null then raise exception 'Pega las 2 llaves: API Key y Secret Key'; end if;
  if k !~ '^[A-Za-z0-9-]{20,80}$' then raise exception 'Esa no parece una API Key de Flow (Integración → API Keys)'; end if;
  if sc !~ '^[A-Za-z0-9]{20,100}$' then raise exception 'Esa no parece una Secret Key de Flow'; end if;
  cfg := jsonb_build_object('apikey', k, 'secret', sc, 'activo', coalesce(p_activo, true), 'sandbox', coalesce(p_sandbox, false));
  -- Prueba las llaves con un cobro que no existe: 401/403 = llaves malas; cualquier otra respuesta = Flow las aceptó.
  r := public.cfx_flow_api('GET', '/payment/getStatusByCommerceId', jsonb_build_object('commerceId', 'cfx-prueba'), cfg);
  if coalesce((r ->> 'status')::int, 0) = 0 then raise exception 'No se pudo conectar con Flow. Intenta de nuevo.'; end if;
  if (r ->> 'status')::int in (401, 403) then raise exception 'Flow no aceptó las llaves: cópialas de nuevo (¿son de producción o de pruebas?)'; end if;
  insert into public.cfx_config (clave, valor) values ('flow', cfg) on conflict (clave) do update set valor = excluded.valor;
  return public.cfx_flow_estado();
end $$;

revoke all on function public.cfx_url_cod(text), public.cfx_flow_api(text, text, jsonb, jsonb), public.cfx_flow_cobro(uuid, text, int, text, text), public.cfx_flow_confirmar(uuid), public.cfx_pago_volver(text) from public, anon, authenticated;
grant execute on function public.cfx_pago_volver(text) to service_role;
revoke all on function public.cfx_flow_estado(), public.cfx_flow_guardar(text, text, boolean, boolean) from public, anon;
grant execute on function public.cfx_flow_estado(), public.cfx_flow_guardar(text, text, boolean, boolean) to authenticated;

-- G87 E · ↺ Volver a cero los ingresos (solo admin, con registro). NO borra pagos: los ingresos de los resúmenes se cuentan
-- desde esta fecha (los de prueba quedan en el historial). "Contar todo" lo deshace.
create or replace function public.cfx_ingresos_desde() returns timestamptz
language sql stable security definer set search_path = '' as $$
  select coalesce((select (valor ->> 'desde')::timestamptz from public.cfx_config where clave = 'ingresos_cero'), '-infinity'::timestamptz)
$$;
create or replace function public.cfx_ingresos_cero(p_cero boolean default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform public.super_check();
  if p_cero is true then
    insert into public.cfx_config (clave, valor) values ('ingresos_cero', jsonb_build_object('desde', now()))
      on conflict (clave) do update set valor = excluded.valor;
    perform public.cfx_anotar('ingresos a cero', 'Los resúmenes cuentan desde ' || to_char(now() at time zone 'America/Santiago', 'DD-MM-YYYY HH24:MI'));
  elsif p_cero is false then
    delete from public.cfx_config where clave = 'ingresos_cero';
    perform public.cfx_anotar('ingresos a cero', 'Deshecho: vuelve a contar todo el historial');
  end if;
  return jsonb_build_object('desde', nullif(public.cfx_ingresos_desde(), '-infinity'::timestamptz));
end $$;
revoke all on function public.cfx_ingresos_cero(boolean) from public, anon;
grant execute on function public.cfx_ingresos_desde() to anon, authenticated;
grant execute on function public.cfx_ingresos_cero(boolean) to authenticated;

-- ---------------------------------------------------------------------
-- G95 🎁 PRUEBA 7 DÍAS POR BOTÓN: todos parten FREE. "🎁 Probar Pro 7 días" (hoja ⭐ Premium) y "🎁 Probar 7 días" en cada módulo,
--   UNA vez por correo. cfx_pruebas_usadas guarda el hash del correo (no el correo) y NO se borra al eliminar la cuenta ni en la limpieza:
--   si la persona se borra y vuelve con el mismo correo, ya no ve el botón y el servidor lo rechaza. item: 'pro', la clave del módulo o 'pack'.
--   Días: cfx_config 'pagos' → 'prueba_pro_dias' (si no está, los de 🧩 Módulos 'prueba_dias'; 7). 0 = sin prueba.
--   Gancho opcional de la app: cfx_pro_prueba_app(uuid, text, int) → timestamptz (si no está, usa cfx_dar_premium).
-- ---------------------------------------------------------------------
create table if not exists public.cfx_pruebas_usadas (
  hash   text not null,
  item   text not null check (item ~ '^[a-z_:]{2,40}$'),
  creado timestamptz not null default now(),
  primary key (hash, item)
);
alter table public.cfx_pruebas_usadas enable row level security;
revoke all on public.cfx_pruebas_usadas from anon, authenticated;
create or replace function public.cfx_hash_correo(p_email text) returns text
language sql immutable as $$ select encode(sha256(convert_to(lower(btrim(p_email)), 'UTF8')), 'hex') $$;
create or replace function public.cfx_prueba_hash(p_cuenta uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case when nullif(btrim(u.email), '') is not null then public.cfx_hash_correo(u.email) else public.cfx_hash_correo('id:' || u.id::text) end
  from auth.users u where u.id = p_cuenta
$$;
create or replace function public.cfx_prueba_usada(p_cuenta uuid, p_item text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.cfx_pruebas_usadas where hash = public.cfx_prueba_hash(p_cuenta) and item = p_item)
$$;
create or replace function public.cfx_prueba_marcar(p_cuenta uuid, p_item text) returns void
language sql security definer set search_path = '' as $$
  insert into public.cfx_pruebas_usadas (hash, item) select h, p_item from (select public.cfx_prueba_hash(p_cuenta) h) x where h is not null
  on conflict do nothing
$$;
create or replace function public.cfx_pro_prueba_dias() returns int
language sql stable security definer set search_path = '' as $$
  select greatest(0, least(30, coalesce((select (valor ->> 'prueba_pro_dias')::int from public.cfx_config where clave = 'pagos'),
    (select (valor ->> 'prueba_dias')::int from public.cfx_config where clave = 'modulos_venta'), 7)))
$$;
-- ¿Esta cuenta puede tocar 🎁 Probar Pro? (para la hoja ⭐ Premium)
create or replace function public.cfx_pro_prueba(y jsonb) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('dias', d, 'usada', u, 'puede', d > 0 and not u and coalesce(y ->> 'rol', '') in ('negocio', 'cliente')
    and not coalesce((y ->> 'premium_hasta')::timestamptz > now(), false))
  from (select public.cfx_pro_prueba_dias() d, public.cfx_prueba_usada((y ->> 'id')::uuid, 'pro') u) x
$$;
create or replace function public.cfx_pro_probar() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare y jsonb := public.cfx_yo(); u uuid := (y ->> 'id')::uuid; d int := public.cfx_pro_prueba_dias(); h timestamptz;
begin
  if u is null or u <> auth.uid() then raise exception 'Inicia sesión'; end if;
  if coalesce(y ->> 'rol', '') not in ('negocio', 'cliente') then raise exception 'Esta cuenta no puede probar Premium'; end if;
  if d <= 0 then raise exception 'La prueba gratis no está disponible ahora'; end if;
  if coalesce((y ->> 'premium_hasta')::timestamptz > now(), false) then raise exception 'Ya tienes Premium activo'; end if;
  if public.cfx_prueba_usada(u, 'pro') then raise exception 'Ya usaste tu prueba gratis de Premium con este correo'; end if;
  perform public.cfx_prueba_marcar(u, 'pro');
  if to_regprocedure('public.cfx_pro_prueba_app(uuid,text,integer)') is not null then
    execute 'select public.cfx_pro_prueba_app($1, $2, $3)' into h using u, y ->> 'rol', d;
  else h := public.cfx_dar_premium(u, y ->> 'rol', d); end if;
  if h is null then raise exception 'No se pudo activar la prueba'; end if;
  perform public.cfx_anotar('premium', 'prueba gratis ' || d || ' días · ' || u);
  return jsonb_build_object('ok', true, 'hasta', h, 'dias', d);
end $$;
-- G203 BiciTaller #22: ⭐ Premium del CLIENTE con precio $0 (promoción del CM: mensual y anual en 0) → se activa al tiro 30 días, sin pago.
--   Re-ejecutable. Solo cliente; si ya tiene Premium con más de 5 días por delante, no suma (evita acumular sin fin).
create or replace function public.cfx_premium_gratis() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare y jsonb := public.cfx_yo(); u uuid := (y ->> 'id')::uuid; c jsonb := (select valor from public.cfx_config where clave = 'pagos'); h timestamptz;
begin
  if u is null or u <> auth.uid() then raise exception 'Inicia sesión'; end if;
  if coalesce(y ->> 'rol', '') <> 'cliente' then raise exception 'Solo las cuentas de cliente'; end if;
  if coalesce(nullif(c #>> '{cliente,mensual}', '')::numeric, 0) >= 1 or coalesce(nullif(c #>> '{cliente,anual}', '')::numeric, 0) >= 1 then raise exception 'Premium ya no es gratis: elige un plan y paga'; end if;
  if coalesce((y ->> 'premium_hasta')::timestamptz > now() + interval '5 days', false) then
    raise exception 'Ya eres Premium hasta el %', to_char((y ->> 'premium_hasta')::timestamptz at time zone 'America/Santiago', 'DD/MM/YYYY'); end if;
  h := public.cfx_dar_premium(u, 'cliente', 30);
  if h is null then raise exception 'No se pudo activar Premium'; end if;
  perform public.cfx_anotar('premium', 'premium gratis (precio $0) 30 días · ' || u);
  return jsonb_build_object('ok', true, 'hasta', h, 'dias', 30);
end $$;
revoke all on function public.cfx_premium_gratis() from public, anon;
grant execute on function public.cfx_premium_gratis() to authenticated;
-- Centro de Mando → Control → 🎁 Pruebas: quién probó qué y cuándo (correo solo si la cuenta sigue existiendo).
create or replace function public.cfx_pruebas_admin() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return jsonb_build_object('total', (select count(*) from public.cfx_pruebas_usadas),
    'items', (select coalesce(jsonb_object_agg(item, n), '{}') from (select item, count(*) n from public.cfx_pruebas_usadas group by item) x),
    'ultimas', (select coalesce(jsonb_agg(jsonb_build_object('item', p.item, 'creado', p.creado, 'email', coalesce(u.email, '')) order by p.creado desc), '[]')
      from (select * from public.cfx_pruebas_usadas order by creado desc limit 200) p
      left join (select distinct on (h) h, email from (select public.cfx_hash_correo(x.email) h, x.email from auth.users x where nullif(btrim(x.email), '') is not null) y) u on u.h = p.hash));
end $$;
revoke all on function public.cfx_hash_correo(text), public.cfx_prueba_hash(uuid), public.cfx_prueba_usada(uuid, text), public.cfx_prueba_marcar(uuid, text),
  public.cfx_pro_prueba_dias(), public.cfx_pro_prueba(jsonb) from public, anon, authenticated;
revoke all on function public.cfx_pro_probar(), public.cfx_pruebas_admin() from public, anon;
grant execute on function public.cfx_pro_probar(), public.cfx_pruebas_admin() to authenticated;

-- ---------------------------------------------------------------------
-- G108 🔁 RENOVACIÓN AUTOMÁTICA de ⭐ Premium y 🧩 módulos (suscripción "preapproval" de Mercado Pago con la cuenta de CodeFix,
--   el mismo motor de G106). La persona autoriza su tarjeta 1 vez; MP cobra solo cada mes (o cada año). Cada cobro aprobado
--   (CLP, monto completo, n° usado 1 sola vez) crea un pago en cfx_pagos ('🔁 Renovación automática') y se aprueba con
--   cfx_pago_aprobar → suma 30/365 días igual que un pago normal. Si el plan sigue activo, el 1.er cobro es 1 día antes de que venza.
--   Quitar = se apaga EN Mercado Pago (MP caído: no se marca y se reintenta). Sin cupón (el cupón es para un pago suelto).
-- ---------------------------------------------------------------------
create table if not exists public.cfx_mp_subs (
  id          uuid primary key default gen_random_uuid(),
  cuenta      uuid not null,
  email       text not null default '',
  nombre      text not null default '',
  rol         text not null,
  producto    text check (producto is null or producto ~ '^[a-z0-9_]{2,30}$'),
  periodo     text not null check (periodo in ('mensual', 'anual')),
  monto       int not null check (monto > 0),
  pagador     text not null default '',
  preapproval text unique,
  estado      text not null default 'pendiente' check (estado in ('pendiente', 'activa', 'pausada', 'cancelada')),
  inicio      timestamptz,
  cobros      int not null default 0,
  ultimo_at   timestamptz,
  revisado_at timestamptz,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index if not exists cfx_mp_subs_cuenta on public.cfx_mp_subs (cuenta, created_at desc);
alter table public.cfx_mp_subs drop constraint if exists cfx_mp_subs_producto_check;  -- G164 b: 'equipos_N' lleva números
alter table public.cfx_mp_subs add constraint cfx_mp_subs_producto_check check (producto is null or producto ~ '^[a-z0-9_]{2,30}$');
create index if not exists cfx_mp_subs_viva on public.cfx_mp_subs (revisado_at) where estado <> 'cancelada';
alter table public.cfx_mp_subs enable row level security;
revoke all on public.cfx_mp_subs from anon, authenticated;

create table if not exists public.cfx_mp_sub_cobros (
  id   text primary key,           -- n° del cobro autorizado de MP (1 sola vez)
  sub  uuid not null,
  pago uuid,
  at   timestamptz not null default now()
);
alter table public.cfx_mp_sub_cobros enable row level security;
revoke all on public.cfx_mp_sub_cobros from anon, authenticated;

-- Mis renovaciones vivas (para la ventana de pago): [{ producto, periodo, monto, estado, inicio, cobros, ultimo }]
create or replace function public.cfx_mp_subs_de(p_cuenta uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('producto', producto, 'periodo', periodo, 'monto', monto, 'estado', estado, 'inicio', inicio,
    'cobros', cobros, 'ultimo', ultimo_at) order by created_at desc), '[]')
  from public.cfx_mp_subs where cuenta = p_cuenta and estado <> 'cancelada'
$$;

-- La persona prende la renovación automática: devuelve { ok, url } (página de MP para autorizar la tarjeta) o { ok: false, error }.
create or replace function public.cfx_mp_suscribir(p_periodo text, p_producto text default null, p_email text default null, p_volver text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare y jsonb := public.cfx_yo(); u uuid; tk text := public.cfx_secreto((select valor ->> 'token' from public.cfx_config where clave = 'mp'));
        m text := lower(trim(coalesce(p_email, ''))); v text := left(coalesce(p_volver, ''), 500); pr text := nullif(trim(coalesce(p_producto, '')), '');
        monto int; h timestamptz; ini timestamptz; s public.cfx_mp_subs; r jsonb; tit text;
begin
  if y is null or (y ->> 'id') is null then raise exception 'Inicia sesión'; end if;
  u := (y ->> 'id')::uuid;
  if not public.cfx_mp_on() then raise exception 'La renovación automática necesita Mercado Pago. Usa otra forma de pago.'; end if;
  if y ->> 'rol' not in ('negocio', 'cliente') then raise exception 'Pide al dueño de la cuenta que lo active'; end if;
  if p_periodo not in ('mensual', 'anual') then raise exception 'La renovación automática es para 1 mes o 1 año'; end if;
  if pr is not null then
    if public.cfx_negocio_dueno(public.cfx_negocio_cuenta(u)) is distinct from u then raise exception 'Pide al dueño del negocio que lo active'; end if;
    if not public.cfx_venta_item_ok(pr) then raise exception 'Módulo no válido'; end if;
  end if;
  if m !~ '^[^@\s"<>]+@[^@\s"<>]+\.[a-z]{2,}$' or length(m) > 120 then raise exception 'Escribe el correo de tu cuenta de Mercado Pago'; end if;
  if v !~ '^https://[^\s"<>]+$' then raise exception 'Falta la dirección de regreso'; end if;
  if exists (select 1 from public.cfx_mp_subs where cuenta = u and producto is not distinct from pr and estado in ('activa', 'pausada')) then
    raise exception 'Ya se renueva solo'; end if;
  if (select count(*) from public.cfx_mp_subs where cuenta = u and created_at > now() - interval '1 day') >= 10 then raise exception 'Demasiados intentos hoy. Escribe a soporte.'; end if;
  monto := public.cfx_mp_monto(p_periodo, null, pr, null);
  if monto < 1 then raise exception 'Este plan aún no tiene precio'; end if;
  -- Si lo que pagó sigue activo, el 1.er cobro es 1 día antes de que venza (no paga 2 veces lo mismo).
  if pr is null then h := (select max(hasta) from public.cfx_pagos where cuenta = u and producto is null and estado = 'aprobado' and not regalo);
  else h := (select max(hasta) from public.cfx_modulos_negocio where negocio = public.cfx_negocio_cuenta(u) and modulo = any (public.cfx_venta_modulos(pr))); end if;
  ini := greatest(now() + interval '5 minutes', coalesce(h - interval '1 day', now()));
  update public.cfx_mp_subs set estado = 'cancelada', updated_at = now() where cuenta = u and producto is not distinct from pr and estado = 'pendiente';  -- intento sin autorizar
  insert into public.cfx_mp_subs (cuenta, email, nombre, rol, producto, periodo, monto, pagador, inicio)
  values (u, coalesce(y ->> 'email', ''), left(coalesce(y ->> 'nombre', ''), 80), y ->> 'rol', pr, p_periodo, monto, m, ini)
  returning * into s;
  tit := 'CodeFix · ' || case when pr is not null then 'Módulo ' || pr else 'Premium' end || case p_periodo when 'anual' then ' · cada año' else ' · cada mes' end;
  r := public.cfx_mp_api(tk, 'POST', '/preapproval', jsonb_build_object(
    'reason', left(tit, 120), 'external_reference', 's:' || s.id::text, 'payer_email', m, 'back_url', v, 'status', 'pending',
    'auto_recurring', jsonb_build_object('frequency', case p_periodo when 'anual' then 12 else 1 end, 'frequency_type', 'months', 'currency_id', 'CLP',
      'transaction_amount', monto, 'start_date', to_char(ini at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS".000+00:00"'))));
  if coalesce((r ->> 'status')::int, 0) not in (200, 201) or r #>> '{body,init_point}' is null or r #>> '{body,id}' is null then
    delete from public.cfx_mp_subs where id = s.id;
    return jsonb_build_object('ok', false, 'error', coalesce('Mercado Pago: ' || left(r #>> '{body,message}', 160), 'Mercado Pago no respondió. Intenta de nuevo.'));
  end if;
  update public.cfx_mp_subs set preapproval = left(r #>> '{body,id}', 60), revisado_at = now() where id = s.id;
  return jsonb_build_object('ok', true, 'url', r #>> '{body,init_point}', 'monto', monto, 'inicio', ini);
end $$;

-- Un cobro aprobado de la suscripción → pago aprobado (activa/extiende). Si la activación falla, queda con 🔑 key de respaldo.
create or replace function public.cfx_mp_sub_cobro(p_sub uuid, p_cobro text, p_pago text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare s public.cfx_mp_subs; i uuid; g public.cfx_pagos; mot text;
begin
  select * into s from public.cfx_mp_subs where id = p_sub;
  if s.id is null then return false; end if;
  insert into public.cfx_mp_sub_cobros (id, sub) values (left(p_cobro, 40), s.id) on conflict do nothing;
  if not found then return false; end if;
  mot := '🔁 Renovación automática · Mercado Pago n° ' || left(coalesce(p_pago, p_cobro), 40);
  insert into public.cfx_pagos (cuenta, email, nombre, rol, periodo, monto, medio, nota, producto, mp_desde, mp_pago)
  values (s.cuenta, s.email, s.nombre, s.rol, s.periodo, s.monto, 'mp', '🔁 Renovación automática', s.producto, now(),
          case when p_pago is not null and not exists (select 1 from public.cfx_pagos where mp_pago = left(p_pago, 40)) then left(p_pago, 40) end)
  returning id into i;
  update public.cfx_mp_sub_cobros set pago = i where id = left(p_cobro, 40);
  begin
    perform public.cfx_pago_aprobar(i, null, mot);
  exception when others then
    select * into g from public.cfx_pagos where id = i;
    perform public.cfx_pago_key(g, public.cfx_dias_sugeridos(g), 'aprobado', left(mot || ' · activación falló (' || left(sqlerrm, 60) || '): key de respaldo', 200));
  end;
  begin
    perform public.cfx_al_cm('🔁 Renovación automática cobrada', coalesce(nullif(s.nombre, ''), s.email) || ' · $' || s.monto || ' · ' ||
      coalesce('🧩 ' || s.producto, '⭐ Premium') || ' (' || s.periodo || ', Mercado Pago)', 'pago');
  exception when others then null; end;
  return true;
end $$;

-- Pregunta a MP por UNA suscripción: estado + cobros nuevos. Devuelve cuántos cobros nuevos encontró.
create or replace function public.cfx_mp_sub_revisar(p_id uuid) returns int
language plpgsql security definer set search_path = '' as $$
declare s public.cfx_mp_subs; tk text := public.cfx_secreto((select valor ->> 'token' from public.cfx_config where clave = 'mp')); r jsonb; e jsonb; nuevo text; n int := 0;
begin
  select * into s from public.cfx_mp_subs where id = p_id for update skip locked;
  if s.id is null or s.preapproval is null or s.estado = 'cancelada' or coalesce(tk, '') = '' then return 0; end if;
  update public.cfx_mp_subs set revisado_at = now() where id = s.id;
  r := public.cfx_mp_api(tk, 'GET', '/preapproval/' || s.preapproval);
  if coalesce((r ->> 'status')::int, 0) = 200 then
    nuevo := case r #>> '{body,status}' when 'authorized' then 'activa' when 'paused' then 'pausada' when 'cancelled' then 'cancelada' else s.estado end;
    if nuevo <> s.estado then
      update public.cfx_mp_subs set estado = nuevo, updated_at = now() where id = s.id;
      begin
        if nuevo = 'activa' and s.estado = 'pendiente' then
          perform public.cfx_avisar(s.cuenta, '🔁 Renovación automática activa', coalesce('🧩 ' || s.producto, '⭐ Premium') || ': se paga solo ' ||
            case s.periodo when 'anual' then 'cada año' else 'cada mes' end || ' ($' || s.monto || '). 1.er cobro el ' || to_char(s.inicio at time zone 'America/Santiago', 'DD/MM/YYYY') || '.');
          perform public.cfx_al_cm('🔁 Renovación automática nueva', coalesce(nullif(s.nombre, ''), s.email) || ' · ' || coalesce('🧩 ' || s.producto, '⭐ Premium') || ' · $' || s.monto || ' (' || s.periodo || ')', 'pago');
        elsif nuevo = 'cancelada' and s.estado <> 'pendiente' then
          perform public.cfx_avisar(s.cuenta, '🔁 Renovación automática apagada', coalesce('🧩 ' || s.producto, '⭐ Premium') || ' ya no se paga solo. Lo que pagaste sigue activo hasta que venza.');
        end if;
      exception when others then null; end;
      if nuevo = 'cancelada' then return n; end if;
    end if;
  end if;
  r := public.cfx_mp_api(tk, 'GET', '/authorized_payments/search?preapproval_id=' || s.preapproval);
  for e in select x from jsonb_array_elements(coalesce(r #> '{body,results}', '[]'::jsonb)) x
           where coalesce(x #>> '{payment,status}', '') = 'approved' and coalesce(x ->> 'preapproval_id', s.preapproval) = s.preapproval
             and coalesce(x ->> 'currency_id', 'CLP') = 'CLP' and coalesce((x ->> 'transaction_amount')::numeric, 0) >= s.monto
             and x ->> 'id' is not null loop
    if public.cfx_mp_sub_cobro(s.id, e ->> 'id', e #>> '{payment,id}') then
      n := n + 1;
      update public.cfx_mp_subs set cobros = cobros + 1, ultimo_at = now(), estado = case when estado = 'pendiente' then 'activa' else estado end, updated_at = now() where id = s.id;
    end if;
  end loop;
  return n;
end $$;

-- Quitar la renovación automática (lo pagado sigue activo hasta que venza). false = MP no respondió (se reintenta).
create or replace function public.cfx_mp_sub_quitar(p_producto text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare y jsonb := public.cfx_yo(); s public.cfx_mp_subs; tk text := public.cfx_secreto((select valor ->> 'token' from public.cfx_config where clave = 'mp')); r jsonb; todo boolean := true;
        pr text := nullif(trim(coalesce(p_producto, '')), '');
begin
  if y is null or (y ->> 'id') is null then raise exception 'Inicia sesión'; end if;
  for s in select * from public.cfx_mp_subs where cuenta = (y ->> 'id')::uuid and producto is not distinct from pr and estado <> 'cancelada' for update loop
    if s.preapproval is not null and coalesce(tk, '') <> '' then
      r := public.cfx_mp_api(tk, 'PUT', '/preapproval/' || s.preapproval, jsonb_build_object('status', 'cancelled'));
      if coalesce((r ->> 'status')::int, 0) not in (200, 201) and coalesce(r #>> '{body,status}', '') <> 'cancelled' then todo := false; continue; end if;
    end if;
    update public.cfx_mp_subs set estado = 'cancelada', updated_at = now() where id = s.id;
  end loop;
  if not todo then return jsonb_build_object('ok', false, 'error', 'Mercado Pago no respondió. Intenta de nuevo en un rato.'); end if;
  return jsonb_build_object('ok', true);
end $$;

-- Mis suscripciones (al volver de MP / "Ya autoricé"): revisa y devuelve cuántos cobros nuevos hubo.
create or replace function public.cfx_mp_subs_revisar_mias(p_cuenta uuid) returns int
language plpgsql security definer set search_path = '' as $$
declare i uuid; n int := 0;
begin
  for i in select id from public.cfx_mp_subs where cuenta = p_cuenta and estado <> 'cancelada' and preapproval is not null order by created_at desc limit 5 loop
    n := n + public.cfx_mp_sub_revisar(i);
  end loop;
  return n;
end $$;

-- Cron: pendientes (cada 1 min, 2 días; después se dan por abandonadas) · vivas (cada 30 min).
create or replace function public.cfx_mp_subs_revisar() returns int
language plpgsql security definer set search_path = '' as $$
declare i uuid; n int := 0;
begin
  update public.cfx_mp_subs set estado = 'cancelada', updated_at = now() where estado = 'pendiente' and created_at < now() - interval '2 days' and cobros = 0;
  if not public.cfx_mp_on() then return 0; end if;
  for i in select id from public.cfx_mp_subs where estado <> 'cancelada' and preapproval is not null
             and (revisado_at is null or revisado_at < now() - case when estado = 'pendiente' then interval '1 minute' else interval '30 minutes' end)
           order by revisado_at nulls first limit 30 loop
    begin n := n + public.cfx_mp_sub_revisar(i); exception when others then null; end;
  end loop;
  return n;
end $$;

-- CM → Pagos: cuántas renovaciones automáticas hay vivas (y las últimas).
create or replace function public.cfx_mp_subs_admin() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return jsonb_build_object('activas', (select count(*) from public.cfx_mp_subs where estado = 'activa'),
    'items', (select coalesce(jsonb_agg(jsonb_build_object('email', email, 'nombre', nombre, 'producto', producto, 'periodo', periodo, 'monto', monto,
      'estado', estado, 'cobros', cobros, 'ultimo', ultimo_at, 'inicio', inicio) order by created_at desc), '[]')
      from (select * from public.cfx_mp_subs where estado <> 'cancelada' order by created_at desc limit 100) x));
end $$;

revoke all on function public.cfx_mp_subs_de(uuid), public.cfx_mp_sub_cobro(uuid, text, text), public.cfx_mp_sub_revisar(uuid),
  public.cfx_mp_subs_revisar_mias(uuid), public.cfx_mp_subs_revisar() from public, anon, authenticated;
revoke all on function public.cfx_mp_suscribir(text, text, text, text), public.cfx_mp_sub_quitar(text), public.cfx_mp_subs_admin() from public, anon;
grant execute on function public.cfx_mp_suscribir(text, text, text, text), public.cfx_mp_sub_quitar(text), public.cfx_mp_subs_admin() to authenticated;
do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'cfx-mp-subs';
  perform cron.schedule('cfx-mp-subs', '* * * * *', 'select public.cfx_mp_subs_revisar()');
exception when others then
  raise notice 'Revisión de renovaciones automáticas no programada (%).', sqlerrm;
end $$;
-- ---------------------------------------------------------------------
-- CodeFix · Administración común (igual en las 6 apps; se maneja desde el Centro de Mando → Control).
--   Planes (interruptores sí/no y límites), textos, aviso a todos, keys de Premium, cupones de descuento,
--   verificación de identidad y registro de lo que hace el administrador.
--   Cada app define antes: cfx_planes_app(), cfx_plan_guardar_app(text, text, jsonb, jsonb), cfx_textos_app(),
--   cfx_texto_guardar_app(text, text), cfx_destinatarios(text) y cfx_marcar_verificado(uuid, boolean).
-- ---------------------------------------------------------------------
create table if not exists public.cfx_registro (
  id bigserial primary key, quien text not null default '', accion text not null, detalle text not null default '', creado timestamptz not null default now());
create table if not exists public.cfx_keys (
  id uuid primary key default gen_random_uuid(), hash text not null unique, ultimos text not null, rol text not null check (rol in ('negocio', 'cliente')),
  dias int not null check (dias between 1 and 3660), nota text not null default '', creado timestamptz not null default now(),
  usada_por uuid, usada_email text, usada_at timestamptz, revocada boolean not null default false);
-- G81 d: item '' = Premium · clave de un módulo o de un pack = activa ese módulo/pack (solo negocios). 1 uso cada key.
alter table public.cfx_keys add column if not exists item text not null default '';
create table if not exists public.cfx_cupones (
  codigo text primary key check (codigo ~ '^[A-Z0-9-]{3,20}$'), pct int not null check (pct between 1 and 100), usos_max int, usos int not null default 0,
  vence date, activo boolean not null default true, creado timestamptz not null default now());
create table if not exists public.cfx_verificaciones (
  cuenta uuid primary key, email text not null default '', nombre text not null default '', rut text not null, documento text not null default '',
  frente text, reverso text, selfie text, estado text not null default 'pendiente' check (estado in ('pendiente', 'aprobada', 'rechazada')),
  motivo text not null default '', creado timestamptz not null default now(), resuelto timestamptz);
alter table public.cfx_registro enable row level security;
alter table public.cfx_keys enable row level security;
alter table public.cfx_cupones enable row level security;
alter table public.cfx_verificaciones enable row level security;
revoke all on public.cfx_registro, public.cfx_keys, public.cfx_cupones, public.cfx_verificaciones from anon, authenticated;

create or replace function public.cfx_anotar(p_accion text, p_detalle text) returns void
language sql security definer set search_path = '' as $$
  insert into public.cfx_registro (quien, accion, detalle) values (coalesce((select email from auth.users where id = auth.uid()), 'sistema'), left(p_accion, 60), left(coalesce(p_detalle, ''), 400))
$$;
create or replace function public.cfx_registro_lista(p_limite int default 200) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return (select coalesce(jsonb_agg(x order by x.id desc), '[]') from (select * from public.cfx_registro order by id desc limit greatest(1, least(coalesce(p_limite, 200), 2000))) x);
end $$;

-- ---------- Planes: [{grupo, clave, free, premium}] (números o sí/no) ----------
-- Borrar el registro de cambios (el común y el propio de la app, si tiene): lo de más de N días, o todo con 0. Solo el administrador.
create or replace function public.cfx_registro_borrar(p_dias int default 30) returns int
language plpgsql security definer set search_path = '' as $$
declare n int := 0; k int; col text; desde timestamptz := case when coalesce(p_dias, 0) <= 0 then 'infinity'::timestamptz else now() - make_interval(days => p_dias) end;
begin
  perform public.super_check();
  delete from public.cfx_registro where creado < desde; get diagnostics n = row_count;
  if to_regclass('public.auditoria') is not null then
    select c.column_name into col from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'auditoria'
      and c.column_name in ('created_at', 'at', 'creado', 'fecha') and c.data_type like 'timestamp%' order by c.ordinal_position limit 1;
    if col is not null then execute format('delete from public.auditoria where %I < $1', col) using desde; get diagnostics k = row_count; n := n + k; end if;
  end if;
  insert into public.cfx_registro (quien, accion, detalle) values (coalesce((select email from auth.users where id = auth.uid()), 'sistema'), 'registro borrado',
    case when coalesce(p_dias, 0) <= 0 then 'todo' else 'más de ' || p_dias || ' días' end || ' (' || n || ' filas)');
  return n;
end $$;
revoke all on function public.cfx_registro_borrar(int) from public, anon;
grant execute on function public.cfx_registro_borrar(int) to authenticated;

create or replace function public.cfx_planes() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return public.cfx_planes_app();
end $$;
create or replace function public.cfx_plan_guardar(p_grupo text, p_clave text, p_free jsonb, p_premium jsonb) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.super_check();
  if jsonb_typeof(p_free) not in ('number', 'boolean') or jsonb_typeof(p_premium) not in ('number', 'boolean') then raise exception 'Valor no válido'; end if;
  perform public.cfx_plan_guardar_app(p_grupo, p_clave, p_free, p_premium);
  perform public.cfx_anotar('plan', p_grupo || '.' || p_clave || ': gratis ' || p_free::text || ' · premium ' || p_premium::text);
end $$;

-- ---------- Textos: [{clave, valor}] ----------
create or replace function public.cfx_textos() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return public.cfx_textos_app();
end $$;
create or replace function public.cfx_texto_guardar(p_clave text, p_valor text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.super_check();
  perform public.cfx_texto_guardar_app(p_clave, left(coalesce(p_valor, ''), 2000));
  perform public.cfx_anotar('texto', p_clave);
end $$;

-- ---------- Aviso a todos: destino todos | negocios | clientes | premium | gratis ----------
create or replace function public.cfx_aviso_masivo(p_destino text, p_titulo text, p_cuerpo text) returns int
language plpgsql security definer set search_path = '' as $$
declare u uuid; n int := 0;
begin
  perform public.super_check();
  if trim(coalesce(p_titulo, '')) = '' then raise exception 'Escribe el título'; end if;
  if p_destino not in ('todos', 'negocios', 'clientes', 'premium', 'gratis', 'ofertas') then raise exception 'Destino no válido'; end if;
  -- 'ofertas' = publicidad: solo a quienes aceptaron recibir ofertas (consentimiento, sql/legal.sql).
  for u in select d from public.cfx_destinatarios(case when p_destino = 'ofertas' then 'todos' else p_destino end) d where p_destino <> 'ofertas' or public.cfx_acepta(d, 'ofertas') loop
    perform public.cfx_avisar(u, left(p_titulo, 80), left(coalesce(p_cuerpo, ''), 240));
    n := n + 1;
  end loop;
  perform public.cfx_anotar('aviso', p_destino || ' (' || n || '): ' || p_titulo);
  return n;
end $$;

-- ---------- Nueva versión disponible: push a todos al liberar (una sola vez por versión) ----------
-- G44b: el aviso dice SOLO categorías (🔒 Seguridad · ⚙️ Funcionamiento · 🖥️ Sistema · ✏️ Mejoras · 🎁 Premios/novedades), nunca qué se hizo.
-- p_notas trae las categorías (claves seg/func/sis/mej/pre o sus nombres); el texto libre NO llega a los usuarios.
-- El detalle (p_detalle) queda solo para el administrador: en cfx_versiones (sin políticas = nadie lo lee) y en el 📜 Registro.
create table if not exists public.cfx_versiones (version text primary key, notas text not null default '', avisados int not null default 0, creado timestamptz not null default now());
alter table public.cfx_versiones add column if not exists detalle text not null default '';
alter table public.cfx_versiones enable row level security;
create or replace function public.cfx_version_categorias(p text) returns text
language sql immutable set search_path = '' as $$
  select coalesce(string_agg(c.nombre, ' · ' order by c.orden), '')
  from (values (1, '🔒 Seguridad', '(^|[^a-z])seg([^a-z]|$)|🔒|seguridad'), (2, '⚙️ Funcionamiento', '(^|[^a-z])func([^a-z]|$)|⚙|funcionamiento'),
               (3, '🖥️ Sistema', '(^|[^a-z])sis([^a-z]|$)|🖥|sistema'), (4, '✏️ Mejoras', '(^|[^a-z])mej([^a-z]|$)|✏|mejora'),
               (5, '🎁 Premios/novedades', '(^|[^a-z])pre([^a-z]|$)|🎁|premio|novedad')) c(orden, nombre, patron)
  where lower(coalesce(p, '')) ~ c.patron
$$;
drop function if exists public.cfx_avisar_version(text, text, text);
create or replace function public.cfx_avisar_version(p_version text, p_notas text default '', p_app text default '', p_detalle text default '') returns int
language plpgsql security definer set search_path = '' as $$
declare u uuid; n int := 0; v text := trim(coalesce(p_version, '')); cat text := public.cfx_version_categorias(p_notas);
  det text := left(trim(coalesce(nullif(trim(coalesce(p_detalle, '')), ''), p_notas, '')), 400);
begin
  perform public.super_check();
  if v !~ '^[0-9]+(\.[0-9]+){0,3}$' then raise exception 'Versión no válida'; end if;
  if exists (select 1 from public.cfx_versiones where version = v) then return 0; end if;
  for u in select * from public.cfx_destinatarios('todos') loop
    perform public.cfx_avisar(u, '🔄 Nueva versión', left(coalesce(nullif(trim(p_app), '') || ' ', '') || 'v' || v || case when cat <> '' then ': ' || cat else '' end || '. Se actualiza sola al abrirla.', 240));
    n := n + 1;
  end loop;
  insert into public.cfx_versiones (version, notas, avisados, detalle) values (v, cat, n, det);
  perform public.cfx_anotar('version', left('v' || v || ' avisada a ' || n || case when cat <> '' then ' · ' || cat else '' end || case when det <> '' then ' — ' || det else '' end, 500));
  return n;
end $$;
revoke execute on function public.cfx_avisar_version(text, text, text, text) from public, anon;
grant execute on function public.cfx_avisar_version(text, text, text, text) to authenticated;
revoke all on function public.cfx_version_categorias(text) from public, anon, authenticated;

-- ---------- Keys de Premium (de un solo uso). Se guardan cifradas: el código completo solo se ve al crearlas. ----------
drop function if exists public.cfx_keys_crear(int, text, int, text);
create or replace function public.cfx_keys_crear(p_n int, p_rol text, p_dias int, p_nota text default '', p_item text default '') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c text; out jsonb := '[]'::jsonb; it text := trim(coalesce(p_item, ''));
begin
  perform public.super_check();
  if p_rol not in ('negocio', 'cliente') or coalesce(p_dias, 0) not between 1 and 3660 or coalesce(p_n, 0) not between 1 and 50 then raise exception 'Datos no válidos'; end if;
  if it <> '' and (p_rol <> 'negocio' or cardinality(public.cfx_venta_modulos(it)) = 0) then raise exception 'Módulo o pack no válido (las keys de módulos son para negocios)'; end if;
  for i in 1..p_n loop
    c := upper(replace(gen_random_uuid()::text, '-', ''));
    c := 'CFX-' || substr(c, 1, 4) || '-' || substr(c, 5, 4) || '-' || substr(c, 9, 4);
    insert into public.cfx_keys (hash, ultimos, rol, dias, nota, item) values (encode(sha256(convert_to(c, 'UTF8')), 'hex'), right(c, 4), p_rol, p_dias, left(coalesce(p_nota, ''), 120), it);
    out := out || to_jsonb(c);
  end loop;
  perform public.cfx_anotar('keys', p_n || ' keys ' || case when it = '' then 'Premium ' || p_rol else it end || ' de ' || p_dias || ' días');
  return out;
end $$;
-- G81 d: aplica una key ya validada a una cuenta (Premium o módulo/pack). Si el negocio ya tiene todo lo de la key activo, no la gasta.
create or replace function public.cfx_key_dar(k public.cfx_keys, p_cuenta uuid, p_email text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare h timestamptz; n uuid; nom text;
begin
  if coalesce(k.item, '') = '' then
    h := public.cfx_dar_premium(p_cuenta, k.rol, k.dias);
    if h is null then return jsonb_build_object('error', 'No se encontró la cuenta'); end if;
    insert into public.cfx_exentos (cuenta, nota) values (p_cuenta, 'Key ' || k.ultimos) on conflict (cuenta) do nothing;
    nom := 'Premium';
  else
    n := public.cfx_negocio_cuenta(p_cuenta);
    if n is null then return jsonb_build_object('error', 'Esta key es para negocios'); end if;
    nom := coalesce(case when public.cfx_equipos_n(k.item) is not null then '📱 ' || public.cfx_equipos_n(k.item) || ' equipos más' end,  -- G164 b
      (select c.nombre from public.cfx_modulos_catalogo() c where c.clave = k.item), public.cfx_venta() #>> array['packs', k.item, 'nombre'], k.item);
    if cardinality(public.cfx_venta_modulos(k.item)) = 0 then return jsonb_build_object('error', 'Este módulo ya no está disponible'); end if;
    if public.cfx_equipos_n(k.item) is null and not exists (select 1 from unnest(public.cfx_venta_modulos(k.item)) x where not exists (
        select 1 from public.cfx_modulos_negocio m where m.negocio = n and m.modulo = x and m.hasta > now())) then
      return jsonb_build_object('error', 'Ya tienes ' || nom || ' activo. Guarda la key para cuando venza o para otro negocio.');
    end if;
    h := public.cfx_modulos_dar(n, k.item, k.dias, 'pago');
  end if;
  update public.cfx_keys set usada_por = p_cuenta, usada_email = left(coalesce(p_email, ''), 200), usada_at = now() where id = k.id;
  return jsonb_build_object('hasta', h, 'dias', k.dias, 'item', coalesce(k.item, ''), 'nombre', nom);
end $$;
revoke all on function public.cfx_key_dar(public.cfx_keys, uuid, text) from public, anon, authenticated;
create or replace function public.cfx_keys_lista() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return (select coalesce(jsonb_agg(to_jsonb(k) - 'hash' order by k.creado desc), '[]') from (select * from public.cfx_keys order by creado desc limit 300) k);
end $$;
create or replace function public.cfx_key_revocar(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.super_check();
  update public.cfx_keys set revocada = true where id = p_id and usada_por is null;
  perform public.cfx_anotar('key revocada', p_id::text);
end $$;
create or replace function public.cfx_key_canjear(p_codigo text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare y jsonb := public.cfx_yo(); k public.cfx_keys; r jsonb; c text := upper(trim(coalesce(p_codigo, '')));
begin
  if y is null or (y ->> 'id') is null then raise exception 'Inicia sesión'; end if;
  if (select count(*) from public.cfx_registro where accion = 'key fallida' and detalle = (y ->> 'id') and creado > now() - interval '1 hour') >= 10 then
    raise exception 'Demasiados intentos. Prueba en una hora.';
  end if;
  select * into k from public.cfx_keys where hash = encode(sha256(convert_to(c, 'UTF8')), 'hex') for update;
  if k.id is null or k.revocada or k.usada_por is not null then
    -- Sin raise: si no, el registro se deshace y el límite de 10 por hora nunca cuenta (núcleo 2.48).
    insert into public.cfx_registro (quien, accion, detalle) values (coalesce(y ->> 'email', ''), 'key fallida', y ->> 'id');
    return jsonb_build_object('error', 'Key no válida o ya usada');
  end if;
  if k.rol <> coalesce(y ->> 'rol', '') then raise exception 'Esta key es para cuentas de %', case when k.rol = 'negocio' then 'negocio' else 'cliente' end; end if;
  r := public.cfx_key_dar(k, (y ->> 'id')::uuid, y ->> 'email');
  if r ? 'error' then return r; end if;
  perform public.cfx_avisar_admin('🔑 Key canjeada', coalesce(y ->> 'email', '') || ' · ' || (r ->> 'nombre') || ' · ' || k.dias || ' días');
  return r;
end $$;

-- ---------- Cupones de descuento (se aplican al pagar Premium) ----------
create or replace function public.cfx_cupon_ver(p_codigo text) returns int
language plpgsql stable security definer set search_path = '' as $$
declare c public.cfx_cupones;
begin
  if auth.uid() is null then raise exception 'Inicia sesión'; end if;
  select * into c from public.cfx_cupones where codigo = upper(trim(coalesce(p_codigo, '')));
  if c.codigo is null or not c.activo or (c.vence is not null and c.vence < current_date) or (c.usos_max is not null and c.usos >= c.usos_max) then
    raise exception 'Cupón no válido o vencido';
  end if;
  return c.pct;
end $$;
create or replace function public.cfx_cupones_lista() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return (select coalesce(jsonb_agg(to_jsonb(c) order by c.creado desc), '[]') from public.cfx_cupones c);
end $$;
create or replace function public.cfx_cupon_guardar(p_codigo text, p_pct int, p_usos_max int default null, p_vence date default null, p_activo boolean default true) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.super_check();
  insert into public.cfx_cupones (codigo, pct, usos_max, vence, activo) values (upper(trim(p_codigo)), p_pct, p_usos_max, p_vence, coalesce(p_activo, true))
  on conflict (codigo) do update set pct = excluded.pct, usos_max = excluded.usos_max, vence = excluded.vence, activo = excluded.activo;
  perform public.cfx_anotar('cupón', upper(trim(p_codigo)) || ' ' || p_pct || '%');
end $$;
create or replace function public.cfx_cupon_borrar(p_codigo text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.super_check();
  delete from public.cfx_cupones where codigo = upper(trim(p_codigo));
end $$;

-- ---------- Verificación de identidad (RUT, N° de documento, fotos de la cédula y selfie). Las fotos se borran al revisar. ----------
create or replace function public.cfx_rut_ok(r text) returns boolean
language plpgsql immutable as $$
declare s text := upper(regexp_replace(coalesce(r, ''), '[^0-9kK]', '', 'g')); cuerpo text; dv text; suma int := 0; m int := 2; res text;
begin
  if length(s) < 2 then return false; end if;
  cuerpo := left(s, length(s) - 1); dv := right(s, 1);
  if cuerpo !~ '^[0-9]+$' then return false; end if;
  for i in reverse length(cuerpo)..1 loop
    suma := suma + substr(cuerpo, i, 1)::int * m; m := case when m = 7 then 2 else m + 1 end;
  end loop;
  res := case 11 - suma % 11 when 11 then '0' when 10 then 'K' else (11 - suma % 11)::text end;
  return res = dv;
end $$;
create or replace function public.cfx_verif_estado() returns jsonb
language sql stable security definer set search_path = '' as $$
  select (select jsonb_build_object('estado', estado, 'motivo', motivo, 'creado', creado, 'resuelto', resuelto) from public.cfx_verificaciones where cuenta = auth.uid())
$$;
create or replace function public.cfx_verif_enviar(p_rut text, p_documento text, p_frente text, p_reverso text, p_selfie text) returns void
language plpgsql security definer set search_path = '' as $$
declare y jsonb := public.cfx_yo(); r text := upper(regexp_replace(coalesce(p_rut, ''), '[^0-9kK]', '', 'g'));
begin
  if y is null or (y ->> 'id') is null then raise exception 'Inicia sesión'; end if;
  if not public.cfx_rut_ok(r) then raise exception 'RUT no válido'; end if;
  if exists (select 1 from public.cfx_verificaciones where rut = r and cuenta <> (y ->> 'id')::uuid and estado <> 'rechazada') then raise exception 'Ese RUT ya está en otra cuenta'; end if;
  if exists (select 1 from public.cfx_verificaciones where cuenta = (y ->> 'id')::uuid and estado = 'aprobada') then raise exception 'Tu identidad ya está verificada'; end if;
  if coalesce(length(p_frente), 0) < 200 or coalesce(length(p_reverso), 0) < 200 or coalesce(length(p_selfie), 0) < 200 then raise exception 'Faltan fotos'; end if;
  if length(p_frente) > 500000 or length(p_reverso) > 500000 or length(p_selfie) > 500000 then raise exception 'Fotos muy pesadas'; end if;
  insert into public.cfx_verificaciones (cuenta, email, nombre, rut, documento, frente, reverso, selfie, estado, motivo, creado, resuelto)
  values ((y ->> 'id')::uuid, coalesce(y ->> 'email', ''), left(coalesce(y ->> 'nombre', ''), 80), r, left(coalesce(p_documento, ''), 20), p_frente, p_reverso, p_selfie, 'pendiente', '', now(), null)
  on conflict (cuenta) do update set rut = excluded.rut, documento = excluded.documento, frente = excluded.frente, reverso = excluded.reverso, selfie = excluded.selfie,
    estado = 'pendiente', motivo = '', creado = now(), resuelto = null;
  perform public.cfx_avisar_admin('🪪 Verificación por revisar', coalesce(nullif(y ->> 'nombre', ''), y ->> 'email'));
end $$;
create or replace function public.cfx_verif_lista(p_estado text default 'pendiente') returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return (select coalesce(jsonb_agg(x order by x.creado desc), '[]') from (select cuenta, email, nombre, rut, documento, estado, motivo, creado, resuelto
    from public.cfx_verificaciones where p_estado = 'todos' or estado = p_estado order by creado desc limit 200) x);
end $$;
create or replace function public.cfx_verif_fotos(p_cuenta uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return (select jsonb_build_object('frente', frente, 'reverso', reverso, 'selfie', selfie) from public.cfx_verificaciones where cuenta = p_cuenta);
end $$;
create or replace function public.cfx_verif_resolver(p_cuenta uuid, p_aprobar boolean, p_motivo text default '') returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.super_check();
  update public.cfx_verificaciones set estado = case when p_aprobar then 'aprobada' else 'rechazada' end, motivo = left(coalesce(p_motivo, ''), 200),
    resuelto = now(), frente = null, reverso = null, selfie = null where cuenta = p_cuenta and estado = 'pendiente';
  if not found then raise exception 'No hay una verificación pendiente'; end if;
  perform public.cfx_marcar_verificado(p_cuenta, p_aprobar);
  perform public.cfx_avisar(p_cuenta, case when p_aprobar then '🪪 Identidad verificada' else '🪪 Verificación rechazada' end,
    case when p_aprobar then 'Ya apareces como persona verificada.' else coalesce(nullif(p_motivo, ''), 'Revisa las fotos') || '. Puedes enviarla de nuevo.' end);
  perform public.cfx_anotar(case when p_aprobar then 'verificación aprobada' else 'verificación rechazada' end, p_cuenta::text);
end $$;

create or replace function public.cfx_cupon_usado() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.estado = 'aprobado' and old.estado = 'pendiente' and new.cupon is not null then update public.cfx_cupones set usos = usos + 1 where codigo = new.cupon; end if;
  return new;
end $$;
drop trigger if exists cfx_cupon_usado on public.cfx_pagos;
create trigger cfx_cupon_usado after update of estado on public.cfx_pagos for each row execute function public.cfx_cupon_usado();

-- ---------- Verificación humana (Cloudflare Turnstile): la site key es pública; la secret key va en Supabase → Authentication → CAPTCHA ----------
-- y, para las compras/reservas sin cuenta, también aquí (cfx_secretos, nunca sale de la base): la base revisa el token con Cloudflare.
insert into public.cfx_config (clave, valor) values ('humano', '{"site_key": ""}') on conflict (clave) do nothing;
create table if not exists public.cfx_secretos (clave text primary key, valor text not null, updated_at timestamptz not null default now());
alter table public.cfx_secretos enable row level security;
revoke all on public.cfx_secretos from anon, authenticated;
create or replace function public.cfx_humano() returns jsonb
language sql stable security definer set search_path = '' as $$
  select valor || jsonb_build_object('invitados', exists (select 1 from public.cfx_secretos where clave = 'turnstile'))
  from public.cfx_config where clave = 'humano' $$;
drop function if exists public.cfx_humano_guardar(text);
create or replace function public.cfx_humano_guardar(p_site_key text, p_secreto text default null) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.super_check();
  if coalesce(p_site_key, '') <> '' and p_site_key !~ '^[0-9A-Za-z_-]{10,60}$' then raise exception 'Site key no válida'; end if;
  if coalesce(p_secreto, '') <> '' and p_secreto !~ '^[0-9A-Za-z_-]{10,80}$' then raise exception 'Secret key no válida'; end if;
  update public.cfx_config set valor = jsonb_build_object('site_key', coalesce(p_site_key, '')) where clave = 'humano';
  -- null = dejar la secret key como está; '' = quitarla (o si se apaga la site key).
  if coalesce(p_site_key, '') = '' or p_secreto = '' then delete from public.cfx_secretos where clave = 'turnstile';
  elsif p_secreto is not null then
    insert into public.cfx_secretos (clave, valor) values ('turnstile', p_secreto)
    on conflict (clave) do update set valor = excluded.valor, updated_at = now();
  end if;
  perform public.cfx_anotar('humano', case when coalesce(p_site_key, '') = '' then 'apagado' else 'site key ' || right(p_site_key, 4) ||
    case when exists (select 1 from public.cfx_secretos where clave = 'turnstile') then ' + compras sin cuenta' else '' end end);
end $$;
-- ¿El token de Turnstile es de una persona? Sin secret key no se exige. Si Cloudflare no responde, no frena la venta.
create or replace function public.cfx_humano_ok(p_token text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare k text := public.cfx_secreto((select valor from public.cfx_secretos where clave = 'turnstile')); st int; c text;
begin
  if k is null then return true; end if;
  if coalesce(p_token, '') = '' or length(p_token) > 4000 then return false; end if;
  begin
    perform extensions.http_set_curlopt('CURLOPT_TIMEOUT', '5');
    execute 'select status, content from extensions.http(row($1, $2, $3, $4, $5)::extensions.http_request)' into st, c
      using 'POST', 'https://challenges.cloudflare.com/turnstile/v0/siteverify', array[]::extensions.http_header[],
            'application/x-www-form-urlencoded', 'secret=' || k || '&response=' || p_token;
  exception when others then return true;
  end;
  if st is distinct from 200 or c !~ '^\s*\{' then return true; end if;
  return coalesce((c::jsonb ->> 'success')::boolean, false);
end $$;
revoke all on function public.cfx_humano(), public.cfx_humano_guardar(text, text), public.cfx_humano_ok(text) from public, anon, authenticated;
grant execute on function public.cfx_humano() to anon, authenticated;
grant execute on function public.cfx_humano_guardar(text, text) to authenticated;

revoke all on function public.cfx_anotar(text, text), public.cfx_cupon_usado() from public, anon, authenticated;
revoke all on function public.cfx_registro_lista(int), public.cfx_planes(), public.cfx_plan_guardar(text, text, jsonb, jsonb), public.cfx_textos(), public.cfx_texto_guardar(text, text),
  public.cfx_aviso_masivo(text, text, text), public.cfx_keys_crear(int, text, int, text, text), public.cfx_keys_lista(), public.cfx_key_revocar(uuid), public.cfx_key_canjear(text),
  public.cfx_cupon_ver(text), public.cfx_cupones_lista(), public.cfx_cupon_guardar(text, int, int, date, boolean), public.cfx_cupon_borrar(text),
  public.cfx_verif_estado(), public.cfx_verif_enviar(text, text, text, text, text), public.cfx_verif_lista(text), public.cfx_verif_fotos(uuid), public.cfx_verif_resolver(uuid, boolean, text) from public, anon;
grant execute on function public.cfx_registro_lista(int), public.cfx_planes(), public.cfx_plan_guardar(text, text, jsonb, jsonb), public.cfx_textos(), public.cfx_texto_guardar(text, text),
  public.cfx_aviso_masivo(text, text, text), public.cfx_keys_crear(int, text, int, text, text), public.cfx_keys_lista(), public.cfx_key_revocar(uuid), public.cfx_key_canjear(text),
  public.cfx_cupon_ver(text), public.cfx_cupones_lista(), public.cfx_cupon_guardar(text, int, int, date, boolean), public.cfx_cupon_borrar(text),
  public.cfx_verif_estado(), public.cfx_verif_enviar(text, text, text, text, text), public.cfx_verif_lista(text), public.cfx_verif_fotos(uuid), public.cfx_verif_resolver(uuid, boolean, text) to authenticated;
revoke all on function public.cfx_planes_app(), public.cfx_plan_guardar_app(text, text, jsonb, jsonb), public.cfx_textos_app(), public.cfx_texto_guardar_app(text, text),
  public.cfx_destinatarios(text), public.cfx_marcar_verificado(uuid, boolean) from public, anon, authenticated;

-- ---------- Series para el Resumen del Centro de Mando: por mes, cuentas nuevas y pagos/ingresos aprobados (últimos N meses) ----------
create or replace function public.cfx_series(p_meses int default 6) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare n int := greatest(1, least(coalesce(p_meses, 6), 24));
begin
  perform public.super_check();
  return (select jsonb_agg(jsonb_build_object('mes', to_char(m, 'YYYY-MM'),
      'cuentas', (select count(*) from auth.users u where u.created_at >= m and u.created_at < m + interval '1 month'),
      'pagos', (select count(*) from public.cfx_pagos p where p.estado = 'aprobado' and p.creado >= m and p.creado < m + interval '1 month' and p.creado >= public.cfx_ingresos_desde()),
      'ingresos', (select coalesce(sum(p.monto), 0) from public.cfx_pagos p where p.estado = 'aprobado' and p.creado >= m and p.creado < m + interval '1 month' and p.creado >= public.cfx_ingresos_desde())) order by m)
    from generate_series(date_trunc('month', now()) - make_interval(months => n - 1), date_trunc('month', now()), interval '1 month') m);
end $$;
revoke all on function public.cfx_series(int) from public, anon;
grant execute on function public.cfx_series(int) to authenticated;

-- ---------- G197 · Estado de las tareas automáticas (lo usan cfx_servidor y cfx_actualizar_ahora) ----------
-- Antes se buscaba la última ejecución de cada tarea en TODO cron.job_run_details (nunca se limpiaba: con las tareas de cada
-- minuto pasaba el límite de tiempo → "No respondió · canceling statement due to statement timeout" en el carrusel del CM).
-- Ahora mira solo las últimas 60.000 ejecuciones (índice por runid, ~2 días) y la tarea 'cfx-cron-limpia' borra lo de más de 3 días.
create or replace function public.cfx_tareas_estado(p_filtro text default '') returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare t jsonb := '[]';
begin
  execute $q$ with m as (select coalesce(max(runid), 0) - 60000 desde from cron.job_run_details),
      r as (select distinct on (d.jobid) d.jobid, d.end_time, d.status, d.return_message from cron.job_run_details d, m
            where d.runid > m.desde order by d.jobid, d.runid desc)
    select coalesce(jsonb_agg(jsonb_build_object('nombre', j.jobname, 'activa', j.active, 'cada', j.schedule,
        'ultima', r.end_time, 'ok', r.status = 'succeeded', 'error', left(r.return_message, 160)) order by j.jobname), '[]')
    from cron.job j left join r on r.jobid = j.jobid where coalesce($1, '') = '' or j.jobname ~ $1 $q$ into t using p_filtro;
  return t;
exception when others then return '[]';
end $$;
revoke all on function public.cfx_tareas_estado(text) from public, anon, authenticated;
do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'cfx-cron-limpia';
  perform cron.schedule('cfx-cron-limpia', '47 6 * * *', $c$delete from cron.job_run_details where end_time < now() - interval '3 days'$c$);
exception when others then
  raise notice 'Limpieza del historial de tareas no programada (%).', sqlerrm;
end $$;

-- ---------- Servidor (igual en las 7 apps): uso de la base, cuentas, tablas más pesadas y tareas automáticas ----------
-- El Centro de Mando lo muestra en el carrusel de servidores. "tareas" sirve para ver si el envío de push está corriendo.
create or replace function public.cfx_servidor() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare t jsonb := '[]'; tb jsonb;
begin
  perform public.super_check();
  select coalesce(jsonb_agg(x), '[]') into tb from (
    select jsonb_build_object('tabla', c.relname, 'bytes', pg_total_relation_size(c.oid), 'filas', greatest(c.reltuples, 0)::bigint) x
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'r' order by pg_total_relation_size(c.oid) desc limit 6) q;
  t := public.cfx_tareas_estado('');
  return jsonb_build_object('db_bytes', pg_database_size(current_database()), 'limite_bytes', 500 * 1024 * 1024,
    'cuentas', (select count(*) from auth.users), 'tablas', tb, 'tareas', t, 'hora', now());
end $$;
revoke all on function public.cfx_servidor() from public, anon;
grant execute on function public.cfx_servidor() to authenticated;

-- ---------- Actualizar la base ahora (núcleo 2.31, igual en las 7 apps) ----------
-- El Centro de Mando lo usa cuando una base quedó atrás ("se está actualizando sola" que no avanza).
-- Programa una tarea de un solo uso (en máx. 1 minuto, sin el límite de tiempo de la app) que corre auto_actualizar() y anota
-- su resultado en cfx_registro ('auto'): así se ve la causa real si falla (la tarea de cada 10 min siempre figura "ok").
drop function if exists public.cfx_actualizar_ahora();
create or replace function public.cfx_actualizar_ahora(p_programar boolean default true) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare prog text := 'ok'; t jsonb := '[]'; ult jsonb;
begin
  perform public.super_check();
  if p_programar then begin
    execute $q$ select cron.schedule('cfx-ahora', '* * * * *', $c$do $d$ declare r text; begin r := public.auto_actualizar(); perform public.cfx_anotar('auto', r); end $d$; select cron.unschedule('cfx-ahora')$c$) $q$;
  exception when others then prog := sqlerrm;
  end; else prog := ''; end if;
  t := public.cfx_tareas_estado('auto|ahora');
  select coalesce(jsonb_agg(jsonb_build_object('detalle', detalle, 'creado', creado) order by id desc), '[]') into ult
    from (select * from public.cfx_registro where accion = 'auto' order by id desc limit 3) q;
  if p_programar then perform public.cfx_anotar('version', 'Actualizar base ahora: ' || left(prog, 200)); end if;
  return jsonb_build_object('programada', prog, 'tareas', t, 'ultimos', ult, 'hora', now());
end $$;
revoke all on function public.cfx_actualizar_ahora(boolean) from public, anon;
grant execute on function public.cfx_actualizar_ahora(boolean) to authenticated;

-- ---------- G20 · 🏪 Negocios desde el Centro de Mando (Control → app → Negocios) ----------
-- Lista de cuentas de la app, Premium 1 mes / 3 meses / 1 año o quitarlo, e ingresar una key a nombre de esa cuenta.
-- Ganchos de cada app (opcionales: sin ellos se avisa que llega en su turno):
--   cfx_cuentas_app(p_rol text, p_q text) → jsonb [{ id, email, nombre, rol, premium_hasta, creado }] · cfx_quitar_premium(p_cuenta uuid)
create or replace function public.cfx_negocios(p_q text default '', p_rol text default 'negocio') returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare r jsonb;
begin
  perform public.super_check();
  if to_regprocedure('public.cfx_cuentas_app(text,text)') is null then return jsonb_build_object('error', 'Esta app aún no tiene la lista de negocios: llega cuando le toque su turno.'); end if;
  execute 'select public.cfx_cuentas_app($1, $2)' into r using case when p_rol = 'cliente' then 'cliente' else 'negocio' end, left(coalesce(p_q, ''), 80);
  return coalesce(r, '[]'::jsonb);
end $$;
create or replace function public.cfx_premium_cuenta(p_cuenta uuid, p_rol text, p_dias int) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare h timestamptz;
begin
  perform public.super_check();
  if p_cuenta is null or coalesce(p_rol, '') not in ('negocio', 'cliente') or p_dias is null or p_dias > 3660 then return jsonb_build_object('error', 'Datos no válidos'); end if;
  if p_dias > 0 then
    h := public.cfx_dar_premium(p_cuenta, p_rol, p_dias);
    if h is null then return jsonb_build_object('error', 'No se encontró la cuenta'); end if;
    perform public.cfx_avisar(p_cuenta, '⭐ Premium activado', 'Tienes Premium hasta el ' || to_char(h at time zone 'America/Santiago', 'DD-MM-YYYY') || '.');
    perform public.cfx_anotar('premium', p_dias || ' días a ' || p_cuenta);
    return jsonb_build_object('hasta', h);
  end if;
  if to_regprocedure('public.cfx_quitar_premium(uuid)') is null then return jsonb_build_object('error', 'Esta app aún no permite quitar Premium desde aquí.'); end if;
  execute 'select public.cfx_quitar_premium($1)' using p_cuenta;
  perform public.cfx_anotar('premium quitado', p_cuenta::text);
  return jsonb_build_object('hasta', null);
end $$;
create or replace function public.cfx_key_aplicar(p_cuenta uuid, p_rol text, p_email text, p_codigo text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare k public.cfx_keys; r jsonb; c text := upper(trim(coalesce(p_codigo, '')));
begin
  perform public.super_check();
  if p_cuenta is null or coalesce(p_rol, '') not in ('negocio', 'cliente') then return jsonb_build_object('error', 'Datos no válidos'); end if;
  select * into k from public.cfx_keys where hash = encode(sha256(convert_to(c, 'UTF8')), 'hex') for update;
  if k.id is null or k.revocada or k.usada_por is not null then return jsonb_build_object('error', 'Key no válida o ya usada'); end if;
  if k.rol <> p_rol then return jsonb_build_object('error', 'Esta key es para cuentas de ' || k.rol); end if;
  r := public.cfx_key_dar(k, p_cuenta, p_email);
  if r ? 'error' then return r; end if;
  perform public.cfx_avisar(p_cuenta, '🔑 ' || (r ->> 'nombre') || ' activado', 'Tienes ' || (r ->> 'nombre') || ' por ' || k.dias || ' días.');
  perform public.cfx_anotar('key aplicada', '…' || k.ultimos || ' (' || (r ->> 'nombre') || ') a ' || coalesce(p_email, p_cuenta::text));
  return r;
end $$;
revoke all on function public.cfx_negocios(text, text), public.cfx_premium_cuenta(uuid, text, int), public.cfx_key_aplicar(uuid, text, text, text) from public, anon;
grant execute on function public.cfx_negocios(text, text), public.cfx_premium_cuenta(uuid, text, int), public.cfx_key_aplicar(uuid, text, text, text) to authenticated;

-- ---------- G38 · 💰 Dinero (CM → Resumen): ingresos del mes por Premium/módulo, pruebas por vencer y morosos con su WhatsApp ----------
-- Moroso = su último pago aprobado (Premium o módulo) dejó de cubrir en los últimos 60 días, no tiene otro pago en revisión,
-- no está exento y hoy no tiene Premium activo. Solo lee: no cambia nada.
create or replace function public.cfx_tel_de(p_cuenta uuid) returns text
language plpgsql stable security definer set search_path = '' as $$
declare t text; x record;
begin
  for x in select c.table_name, c.column_name from information_schema.columns c
    where c.table_schema = 'public' and c.table_name in ('perfiles', 'profiles') and c.column_name in ('telefono', 'whatsapp', 'phone') order by c.table_name, c.column_name loop
    begin
      execute format('select nullif(trim(%I::text), %L) from public.%I where id = $1', x.column_name, '', x.table_name) into t using p_cuenta;
    exception when others then t := null; end;
    if t is not null then return left(t, 30); end if;
  end loop;
  select coalesce(nullif(u.phone, ''), u.raw_user_meta_data ->> 'telefono', u.raw_user_meta_data ->> 'whatsapp') into t from auth.users u where u.id = p_cuenta;
  return left(nullif(trim(t), ''), 30);
end $$;
create or replace function public.cfx_dinero() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare z text := 'America/Santiago'; m0 timestamptz := date_trunc('month', now() at time zone z) at time zone z;
        m1 timestamptz := date_trunc('month', (now() at time zone z) - interval '1 month') at time zone z;
        d timestamptz := public.cfx_ingresos_desde(); cu jsonb := '[]'; activos uuid[] := '{}'; ve jsonb; mo jsonb;
begin
  perform public.super_check();
  if to_regprocedure('public.cfx_cuentas_app(text,text)') is not null then
    begin
      execute 'select coalesce(public.cfx_cuentas_app(''negocio'', ''''), ''[]''::jsonb) || coalesce(public.cfx_cuentas_app(''cliente'', ''''), ''[]''::jsonb)' into cu;
    exception when others then cu := '[]'; end;
  end if;
  select coalesce(array_agg((e ->> 'id')::uuid), '{}') into activos from jsonb_array_elements(cu) e
    where e ->> 'premium_hasta' is not null and (e ->> 'premium_hasta')::timestamptz > now();
  -- Por vencer en 7 días (sin "para siempre"): prueba = nunca ha pagado; renovación = ya pagó antes.
  select coalesce(jsonb_agg(jsonb_build_object('id', e ->> 'id', 'nombre', coalesce(nullif(e ->> 'nombre', ''), e ->> 'email'), 'email', e ->> 'email', 'rol', e ->> 'rol',
      'hasta', e ->> 'premium_hasta', 'tel', public.cfx_tel_de((e ->> 'id')::uuid),
      'pago', exists (select 1 from public.cfx_pagos p where p.cuenta = (e ->> 'id')::uuid and p.estado = 'aprobado')) order by (e ->> 'premium_hasta')::timestamptz), '[]')
    into ve from (select e from jsonb_array_elements(cu) e where e ->> 'premium_hasta' is not null and e ->> 'premium_hasta' <> 'infinity'
      and (e ->> 'premium_hasta')::timestamptz between now() and now() + interval '7 days' and coalesce((e ->> 'suspendido')::boolean, false) = false limit 100) q;
  select coalesce(jsonb_agg(jsonb_build_object('id', u.cuenta, 'nombre', coalesce(nullif(u.nombre, ''), u.email), 'email', u.email, 'rol', u.rol, 'producto', u.prod,
      'vencio', u.fin, 'monto', u.monto, 'periodo', u.periodo, 'tel', public.cfx_tel_de(u.cuenta)) order by u.fin desc), '[]') into mo
  from (select distinct on (p.cuenta, coalesce(p.producto, '')) p.cuenta, p.nombre, p.email, p.rol, p.producto as prod, p.monto, p.periodo,
          coalesce(p.resuelto, p.creado) + make_interval(days => coalesce(p.dias, 0)) as fin
        from public.cfx_pagos p where p.estado = 'aprobado' and coalesce(p.dias, 0) > 0 and not coalesce(p.regalo, false) and p.key_regalo is null
        order by p.cuenta, coalesce(p.producto, ''), coalesce(p.resuelto, p.creado) + make_interval(days => coalesce(p.dias, 0)) desc) u
  where u.fin between now() - interval '60 days' and now()
    and not (u.prod is null and u.cuenta = any (activos))
    and not exists (select 1 from public.cfx_pagos g where g.cuenta = u.cuenta and g.estado = 'pendiente')
    and not exists (select 1 from public.cfx_exentos x where x.cuenta = u.cuenta);
  return jsonb_build_object('desde', nullif(d, '-infinity'::timestamptz),
    'mes', (select jsonb_build_object('monto', coalesce(sum(monto), 0), 'n', count(*)) from public.cfx_pagos where estado = 'aprobado' and creado >= greatest(m0, d)),
    'anterior', (select jsonb_build_object('monto', coalesce(sum(monto), 0), 'n', count(*)) from public.cfx_pagos where estado = 'aprobado' and creado >= greatest(m1, d) and creado < m0),
    'por', (select coalesce(jsonb_agg(jsonb_build_object('producto', k, 'monto', s, 'n', n) order by s desc), '[]') from (
      select coalesce(producto, 'premium') k, sum(monto) s, count(*) n from public.cfx_pagos where estado = 'aprobado' and creado >= greatest(m0, d) group by 1) q),
    'medios', (select coalesce(jsonb_object_agg(medio, s), '{}') from (select medio, sum(monto) s from public.cfx_pagos where estado = 'aprobado' and creado >= greatest(m0, d) group by 1) q),
    'pendientes', (select count(*) from public.cfx_pagos where estado = 'pendiente' and medio not in ('mp', 'flow')),
    'premium', coalesce(cardinality(activos), 0), 'vencen', ve, 'morosos', mo);
end $$;
revoke all on function public.cfx_tel_de(uuid) from public, anon, authenticated;
revoke all on function public.cfx_dinero() from public, anon;
grant execute on function public.cfx_dinero() to authenticated;
-- ---------------------------------------------------------------------
-- CodeFix · Ayuda (igual en las 6 apps; lo reparte nucleo/sincronizar.py).
--   1) Puente al Centro de Mando: los avisos importantes (pagos por revisar, mensajes de soporte) le llegan al tiro
--      al Centro de Mando. El Centro de Mando vincula cada app solo (cfx_cm_vincular) al abrir Pagos o Mensajes.
--   2) Chat de soporte: cada persona escribe desde su app y tú respondes desde el Centro de Mando → Mensajes.
--   3) Guía para partir: lo que le falta configurar a cada negocio (cfx_guia_app() de cada app). No se marca
--      como listo hasta que de verdad lo hace, y se le recuerda cada vez que entra.
--   Cada app define antes: cfx_guia_app() → [{ k, t, d, ok, ir }].
-- ---------------------------------------------------------------------

-- ---------- 1) Puente al Centro de Mando ----------
create or replace function public.cfx_cm_vincular(p_url text, p_key text, p_secreto text, p_app text) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform public.super_check();
  if coalesce(p_url, '') !~ '^https://[a-z0-9.-]+$' or length(coalesce(p_key, '')) < 20 or length(coalesce(p_secreto, '')) < 24 or coalesce(p_app, '') !~ '^[a-z]{2,20}$' then
    raise exception 'Datos de vínculo no válidos';
  end if;
  insert into public.cfx_config (clave, valor) values ('cm', jsonb_build_object('url', p_url, 'key', p_key, 'secreto', p_secreto, 'app', p_app, 'desde', now()))
  on conflict (clave) do update set valor = excluded.valor;
  return jsonb_build_object('vinculado', true, 'app', p_app);
end $$;

create or replace function public.cfx_cm_estado() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v jsonb := (select valor from public.cfx_config where clave = 'cm');
begin
  perform public.super_check();
  return jsonb_build_object('vinculado', coalesce(v ->> 'secreto', '') <> '', 'app', v ->> 'app', 'url', v ->> 'url', 'desde', v -> 'desde');
end $$;

-- Avisa al Centro de Mando (si la app está vinculada); si no, al administrador de esta app. Nunca hace fallar lo que la llama.
create or replace function public.cfx_al_cm(p_titulo text, p_cuerpo text, p_tipo text default 'aviso') returns void
language plpgsql security definer set search_path = '' as $$
declare v jsonb := (select valor from public.cfx_config where clave = 'cm');
begin
  if coalesce(v ->> 'secreto', '') = '' then
    perform public.cfx_avisar_admin(p_titulo, p_cuerpo);
    return;
  end if;
  begin
    perform net.http_post(
      url := (v ->> 'url') || '/rest/v1/rpc/cfx_aviso_externo',
      body := jsonb_build_object('p_app', v ->> 'app', 'p_secreto', v ->> 'secreto', 'p_titulo', left(p_titulo, 90), 'p_cuerpo', left(coalesce(p_cuerpo, ''), 240), 'p_tipo', p_tipo),
      headers := jsonb_build_object('apikey', v ->> 'key', 'Authorization', 'Bearer ' || (v ->> 'key'), 'Content-Type', 'application/json'));
  exception when others then
    begin perform public.cfx_avisar_admin(p_titulo, p_cuerpo); exception when others then null; end;
  end;
end $$;

-- ---------- 2) Chat de soporte ----------
create table if not exists public.cfx_chat (
  id      bigserial primary key,
  cuenta  uuid not null,
  email   text not null default '',
  nombre  text not null default '',
  rol     text not null default '',
  de      text not null check (de in ('persona', 'soporte')),
  texto   text not null check (length(texto) between 1 and 1000),
  leido   boolean not null default false,
  creado  timestamptz not null default now()
);
create index if not exists cfx_chat_cuenta_idx on public.cfx_chat (cuenta, id);
create index if not exists cfx_chat_sin_leer_idx on public.cfx_chat (de, leido) where not leido;
alter table public.cfx_chat enable row level security;
revoke all on public.cfx_chat from anon, authenticated;

create or replace function public.cfx_chat_mio() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare y jsonb := public.cfx_yo(); u uuid := (y ->> 'id')::uuid;
begin
  if u is null then raise exception 'Inicia sesión'; end if;
  update public.cfx_chat set leido = true where cuenta = u and de = 'soporte' and not leido;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'de', de, 'texto', texto, 'creado', creado) order by id), '[]')
          from (select * from public.cfx_chat where cuenta = u order by id desc limit 100) x);
end $$;

create or replace function public.cfx_chat_sin_leer() returns int
language sql stable security definer set search_path = '' as $$
  select count(*)::int from public.cfx_chat where cuenta = auth.uid() and de = 'soporte' and not leido
$$;

create or replace function public.cfx_chat_enviar(p_texto text) returns bigint
language plpgsql security definer set search_path = '' as $$
declare y jsonb := public.cfx_yo(); u uuid := (y ->> 'id')::uuid; t text := trim(coalesce(p_texto, '')); i bigint;
begin
  if u is null then raise exception 'Inicia sesión'; end if;
  if t = '' then raise exception 'Escribe tu mensaje'; end if;
  if length(t) > 1000 then raise exception 'Máximo 1000 letras'; end if;
  if (select count(*) from public.cfx_chat where cuenta = u and de = 'persona' and creado > now() - interval '1 hour') >= 20 then
    raise exception 'Muchos mensajes seguidos. Espera un poco y te respondemos.';
  end if;
  insert into public.cfx_chat (cuenta, email, nombre, rol, de, texto)
  values (u, coalesce(y ->> 'email', ''), left(coalesce(y ->> 'nombre', ''), 80), coalesce(y ->> 'rol', ''), 'persona', t) returning id into i;
  delete from public.cfx_chat where cuenta = u and creado < now() - interval '365 days';
  perform public.cfx_al_cm('💬 ' || coalesce(nullif(y ->> 'nombre', ''), y ->> 'email', 'Mensaje'), left(t, 200), 'chat');
  return i;
end $$;

-- Administrador: bandeja (una fila por persona), conversación y respuesta.
create or replace function public.cfx_chat_bandeja() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return (select coalesce(jsonb_agg(x order by x.ultimo desc), '[]') from (
    select c.cuenta, max(c.email) as email, max(c.nombre) as nombre, max(c.rol) as rol, max(c.creado) as ultimo,
      (array_agg(c.texto order by c.id desc))[1] as texto, (array_agg(c.de order by c.id desc))[1] as de,
      count(*) filter (where c.de = 'persona' and not c.leido) as sin_leer
    from public.cfx_chat c group by c.cuenta order by max(c.creado) desc limit 200) x);
end $$;

create or replace function public.cfx_chat_hilo(p_cuenta uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform public.super_check();
  update public.cfx_chat set leido = true where cuenta = p_cuenta and de = 'persona' and not leido;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'de', de, 'texto', texto, 'creado', creado) order by id), '[]')
          from (select * from public.cfx_chat where cuenta = p_cuenta order by id desc limit 200) x);
end $$;

create or replace function public.cfx_chat_responder(p_cuenta uuid, p_texto text) returns bigint
language plpgsql security definer set search_path = '' as $$
declare t text := trim(coalesce(p_texto, '')); i bigint; o public.cfx_chat;
begin
  perform public.super_check();
  if t = '' or length(t) > 1000 then raise exception 'Escribe la respuesta (máx. 1000 letras)'; end if;
  select * into o from public.cfx_chat where cuenta = p_cuenta order by id desc limit 1;
  if o.id is null then raise exception 'Conversación no encontrada'; end if;
  insert into public.cfx_chat (cuenta, email, nombre, rol, de, texto, leido) values (p_cuenta, o.email, o.nombre, o.rol, 'soporte', t, false) returning id into i;
  update public.cfx_chat set leido = true where cuenta = p_cuenta and de = 'persona' and not leido;
  perform public.cfx_avisar(p_cuenta, '💬 Soporte te respondió', left(t, 200));
  return i;
end $$;

-- El administrador escribe primero a una cuenta (consejos o recomendaciones): queda en su chat de soporte (🛟) y en CM → Mensajes.
create or replace function public.cfx_chat_iniciar(p_cuenta uuid, p_texto text, p_email text default '', p_nombre text default '', p_rol text default 'negocio') returns bigint
language plpgsql security definer set search_path = '' as $$
declare t text := trim(coalesce(p_texto, '')); i bigint; o public.cfx_chat;
begin
  perform public.super_check();
  if t = '' or length(t) > 1000 then raise exception 'Escribe el mensaje (máx. 1000 letras)'; end if;
  select * into o from public.cfx_chat where cuenta = p_cuenta order by id desc limit 1;
  insert into public.cfx_chat (cuenta, email, nombre, rol, de, texto, leido)
  values (p_cuenta, coalesce(o.email, left(coalesce(p_email, ''), 200)), coalesce(o.nombre, left(coalesce(p_nombre, ''), 120)), coalesce(o.rol, left(coalesce(p_rol, 'negocio'), 20)), 'soporte', t, false)
  returning id into i;
  perform public.cfx_avisar(p_cuenta, '💬 Soporte te escribió', left(t, 200));
  return i;
end $$;
revoke all on function public.cfx_chat_iniciar(uuid, text, text, text, text) from public, anon;
grant execute on function public.cfx_chat_iniciar(uuid, text, text, text, text) to authenticated;

-- ---------- 3) Guía para partir ----------
-- Pendientes de configuración del negocio (los arma cada app) + verificar identidad. Solo para negocios.
create or replace function public.cfx_guia() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare y jsonb := public.cfx_yo(); l jsonb;
begin
  if y is null or (y ->> 'id') is null then raise exception 'Inicia sesión'; end if;
  if y ->> 'rol' <> 'negocio' then return jsonb_build_object('items', '[]'::jsonb, 'sin_leer', public.cfx_chat_sin_leer()); end if;
  l := coalesce(public.cfx_guia_app(), '[]'::jsonb);
  -- Sin guía propia (Centro de Mando): nada que mostrar.
  if jsonb_array_length(l) > 0 and not exists (select 1 from jsonb_array_elements(l) e where e ->> 'k' = 'verificar') then l := l || jsonb_build_array(jsonb_build_object('k', 'verificar', 't', 'Verifica tu identidad',
    'd', 'Tus clientes confían más en un negocio verificado. Toma 2 minutos.',
    'ok', exists (select 1 from public.cfx_verificaciones v where v.cuenta = (y ->> 'id')::uuid and v.estado = 'aprobada'), 'ir', 'verificar')); end if;
  return jsonb_build_object('items', l, 'sin_leer', public.cfx_chat_sin_leer());
end $$;

revoke all on function public.cfx_al_cm(text, text, text) from public, anon, authenticated;
revoke all on function public.cfx_cm_vincular(text, text, text, text), public.cfx_cm_estado(), public.cfx_chat_mio(), public.cfx_chat_sin_leer(), public.cfx_chat_enviar(text),
  public.cfx_chat_bandeja(), public.cfx_chat_hilo(uuid), public.cfx_chat_responder(uuid, text), public.cfx_guia() from public, anon;
grant execute on function public.cfx_cm_vincular(text, text, text, text), public.cfx_cm_estado(), public.cfx_chat_mio(), public.cfx_chat_sin_leer(), public.cfx_chat_enviar(text),
  public.cfx_chat_bandeja(), public.cfx_chat_hilo(uuid), public.cfx_chat_responder(uuid, text), public.cfx_guia() to authenticated;
revoke all on function public.cfx_guia_app() from public, anon, authenticated;

-- ---------- 4) G55 🐞🎁 Reporte de fallas con premio ----------
-- Cualquiera con cuenta (Más → Cuenta y ayuda → 🐞 Reportar una falla) cuenta qué pasó, con foto opcional; la app adjunta sola
-- versión, pantalla, celular y sus últimos errores. Le llega al Centro de Mando (aviso + push) y se ve en CM → Mensajes → 🐞 Fallas.
-- "🎁 Es real" suma 15 días de Premium al negocio (clientes y equipo: solo las gracias, no pagan), una vez por reporte.
create table if not exists public.cfx_fallas (
  id        bigserial primary key,
  cuenta    uuid not null,
  email     text not null default '',
  nombre    text not null default '',
  rol       text not null default '',
  texto     text not null check (length(texto) between 5 and 1500),
  foto      text check (foto is null or (foto ~ '^data:image/(webp|jpeg|png);base64,' and length(foto) <= 400000)),
  datos     jsonb not null default '{}',
  estado    text not null default 'nuevo' check (estado in ('nuevo', 'revisando', 'listo', 'real', 'no')),
  respuesta text not null default '',
  dias      int not null default 0,
  creado    timestamptz not null default now(),
  resuelto  timestamptz
);
-- G155 🔧 'listo' = Claude lo arregló (nota en 'arreglo'); queda abierta hasta que Josué la marca ✅ Revisada en el CM. Nunca se cierra sola.
alter table public.cfx_fallas add column if not exists arreglo text not null default '';
alter table public.cfx_fallas add column if not exists listo timestamptz;
alter table public.cfx_fallas drop constraint if exists cfx_fallas_estado_check;
alter table public.cfx_fallas add constraint cfx_fallas_estado_check check (estado in ('nuevo', 'revisando', 'listo', 'real', 'no'));
create index if not exists cfx_fallas_cuenta_idx on public.cfx_fallas (cuenta, creado);
create index if not exists cfx_fallas_estado_idx on public.cfx_fallas (estado, id);
alter table public.cfx_fallas enable row level security;
revoke all on public.cfx_fallas from anon, authenticated;

create or replace function public.cfx_falla_enviar(p_texto text, p_foto text default null, p_datos jsonb default '{}') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare y jsonb := public.cfx_yo(); u uuid := (y ->> 'id')::uuid; t text := trim(coalesce(p_texto, '')); f text := nullif(trim(coalesce(p_foto, '')), ''); d jsonb := coalesce(p_datos, '{}'); i bigint;
begin
  if u is null then raise exception 'Inicia sesión'; end if;
  if length(t) < 5 then raise exception 'Cuéntanos qué pasó (mínimo 5 letras)'; end if;
  if length(t) > 1500 then raise exception 'Máximo 1500 letras'; end if;
  if f is not null and (f !~ '^data:image/(webp|jpeg|png);base64,' or length(f) > 400000) then raise exception 'La foto no sirve: usa una captura o foto JPG/PNG'; end if;
  if jsonb_typeof(d) <> 'object' or length(d::text) > 8000 then d := '{}'; end if;
  -- G138 (Josué): reportar sin tope chico (antes 3 al día). Solo 1 minuto entre reportes y 30 al día por cuenta, contra el abuso.
  if exists (select 1 from public.cfx_fallas where cuenta = u and creado > now() - interval '1 minute') then raise exception 'Espera 1 minuto antes de enviar otro reporte'; end if;
  if (select count(*) from public.cfx_fallas where cuenta = u and creado > now() - interval '1 day') >= 30 then raise exception 'Ya enviaste 30 reportes hoy. Mañana puedes enviar más 🙏'; end if;
  if (select count(*) from public.cfx_fallas where estado in ('nuevo', 'revisando')) >= 500 then raise exception 'Recibimos muchos reportes. Prueba de nuevo mañana 🙏'; end if;
  delete from public.cfx_fallas where estado in ('real', 'no') and resuelto < now() - interval '180 days';
  insert into public.cfx_fallas (cuenta, email, nombre, rol, texto, foto, datos)
  values (u, coalesce(y ->> 'email', ''), left(coalesce(y ->> 'nombre', ''), 80), coalesce(y ->> 'rol', ''), t, f, d) returning id into i;
  perform public.cfx_al_cm('🐞 Falla: ' || coalesce(nullif(y ->> 'nombre', ''), y ->> 'email', 'reporte'), left(t, 200), 'falla');
  return jsonb_build_object('id', i);
end $$;

-- Mis últimos reportes (para que la persona vea en qué van).
-- premio: si a esta cuenta le tocan los 15 días (solo negocios: clientes y equipo no pagan).
create or replace function public.cfx_fallas_mias() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('premio', coalesce(public.cfx_yo() ->> 'rol', '') = 'negocio', 'lista',
    (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'texto', left(texto, 80), 'estado', estado, 'dias', dias, 'creado', creado) order by id desc), '[]')
     from (select * from public.cfx_fallas where cuenta = auth.uid() order by id desc limit 5) x))
$$;

-- Administrador: lista (sin la foto), detalle (con la foto; lo marca "revisando") y respuesta.
create or replace function public.cfx_fallas_lista(p_estado text default 'abiertos') returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'cuenta', f.cuenta, 'email', f.email, 'nombre', f.nombre, 'rol', f.rol, 'texto', f.texto,
      'con_foto', f.foto is not null, 'datos', f.datos, 'estado', f.estado, 'respuesta', f.respuesta, 'dias', f.dias, 'creado', f.creado, 'resuelto', f.resuelto,
      'arreglo', f.arreglo, 'listo', f.listo,
      'premiados', (select count(*) from public.cfx_fallas g where g.cuenta = f.cuenta and g.estado = 'real')) order by f.id desc), '[]')
    from (select * from public.cfx_fallas where case coalesce(p_estado, 'abiertos') when 'abiertos' then estado in ('nuevo', 'revisando', 'listo') when 'todos' then true else estado = p_estado end
          order by id desc limit 200) f);
end $$;

create or replace function public.cfx_falla_ver(p_id bigint) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare f public.cfx_fallas;
begin
  perform public.super_check();
  update public.cfx_fallas set estado = 'revisando' where id = p_id and estado = 'nuevo';
  select * into f from public.cfx_fallas where id = p_id;
  if f.id is null then raise exception 'Reporte no encontrado'; end if;
  return jsonb_build_object('id', f.id, 'estado', f.estado, 'foto', f.foto);
end $$;

create or replace function public.cfx_falla_resolver(p_id bigint, p_real boolean, p_mensaje text default '', p_dias int default 15) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare f public.cfx_fallas; m text := left(trim(coalesce(p_mensaje, '')), 500); n int := 0; h timestamptz;
begin
  perform public.super_check();
  select * into f from public.cfx_fallas where id = p_id for update;
  if f.id is null then raise exception 'Reporte no encontrado'; end if;
  if f.estado in ('real', 'no') then raise exception 'Este reporte ya se respondió'; end if;
  if p_real then
    if f.rol = 'negocio' then
      n := coalesce(p_dias, 15);
      if n not between 1 and 60 then raise exception 'De 1 a 60 días'; end if;
      h := public.cfx_dar_premium(f.cuenta, f.rol, n);
      if h is null then raise exception 'No se encontró la cuenta (¿la borró?)'; end if;
      perform public.cfx_avisar(f.cuenta, '🎁 Gracias: tu reporte era real', 'Sumamos ' || n || ' días de Premium (hasta el ' || to_char(h at time zone 'America/Santiago', 'DD-MM-YYYY') || '). ' ||
        coalesce(nullif(m, ''), '¡Gracias por ayudarnos a mejorar!'));
    else
      perform public.cfx_avisar(f.cuenta, '🙌 Gracias: tu reporte era real', coalesce(nullif(m, ''), 'Ya lo estamos arreglando. ¡Gracias por ayudarnos a mejorar!'));
    end if;
  else
    perform public.cfx_avisar(f.cuenta, '🐞 Revisamos tu reporte', coalesce(nullif(m, ''),
      'Gracias por avisarnos. Lo revisamos y en ese punto la app funciona bien. Si vuelve a pasar, escríbenos al 💬 Chat con soporte.'));
  end if;
  update public.cfx_fallas set estado = case when p_real then 'real' else 'no' end, respuesta = m, dias = n, resuelto = now() where id = f.id;
  perform public.cfx_anotar('falla', case when p_real then 'real' || case when n > 0 then ' (+' || n || ' días Premium)' else '' end else 'no es falla' end || ' · #' || f.id || ' ' || f.email);
  return jsonb_build_object('estado', case when p_real then 'real' else 'no' end, 'dias', n, 'hasta', h);
end $$;
-- ---------- G155 🔧 Túnel de fallas para Claude ----------
-- Josué crea la llave en CM → Mensajes → 🐞 Fallas → 🔧 Túnel para Claude (el CM la fija en las 6 bases). La base guarda SOLO su huella sha256.
-- Con la llave (cabecera x-tunel-key) se puede: ver las fallas abiertas (sin correo, nombre ni cuenta) y marcarlas 🔧 Lista para revisar.
-- NO se puede responder, premiar, borrar ni cerrar: eso lo hace solo Josué (✅ Revisada / ❌ No es falla / ↩️ Sigue fallando).
create table if not exists public.cfx_tunel (
  id     int primary key default 1 check (id = 1),
  hash   text not null check (hash ~ '^[0-9a-f]{64}$'),
  creado timestamptz not null default now(),
  usado  timestamptz
);
alter table public.cfx_tunel enable row level security;
revoke all on public.cfx_tunel from anon, authenticated;

create or replace function public.cfx_tunel_ok() returns boolean
language plpgsql security definer set search_path = '' as $$
declare k text; h text;
begin
  begin k := (nullif(current_setting('request.headers', true), '')::jsonb) ->> 'x-tunel-key'; exception when others then k := null; end;
  if k is null or length(k) < 32 or length(k) > 200 then return false; end if;
  select t.hash into h from public.cfx_tunel t where t.id = 1;
  if h is null or encode(pg_catalog.sha256(convert_to(k, 'UTF8')), 'hex') <> h then return false; end if;
  update public.cfx_tunel set usado = now() where id = 1 and (usado is null or usado < now() - interval '1 minute');
  return true;
end $$;

-- Admin: crear/cambiar (p_hash = sha256 en hex de la llave) o cerrar (null) el túnel; y ver su estado.
create or replace function public.cfx_tunel_fijar(p_hash text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare h text := lower(trim(coalesce(p_hash, '')));
begin
  perform public.super_check();
  if h = '' then
    delete from public.cfx_tunel where id = 1;
    perform public.cfx_anotar('tunel', '🔧 túnel de fallas cerrado');
    return jsonb_build_object('activo', false);
  end if;
  if h !~ '^[0-9a-f]{64}$' then raise exception 'Llave inválida'; end if;
  insert into public.cfx_tunel (id, hash) values (1, h) on conflict (id) do update set hash = excluded.hash, creado = now(), usado = null;
  perform public.cfx_anotar('tunel', '🔧 llave nueva del túnel de fallas');
  return jsonb_build_object('activo', true);
end $$;

create or replace function public.cfx_tunel_estado() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare t public.cfx_tunel;
begin
  perform public.super_check();
  select * into t from public.cfx_tunel where id = 1;
  return jsonb_build_object('activo', t.id is not null, 'creado', t.creado, 'usado', t.usado);
end $$;

-- Claude (con la llave): fallas abiertas (o todas), sin datos de la persona.
create or replace function public.cfx_tunel_fallas(p_todas boolean default false) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if not public.cfx_tunel_ok() then raise exception 'Sin permiso'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'rol', f.rol, 'texto', f.texto, 'con_foto', f.foto is not null, 'datos', f.datos,
      'estado', f.estado, 'arreglo', f.arreglo, 'respuesta', f.respuesta, 'creado', f.creado, 'listo', f.listo, 'resuelto', f.resuelto) order by f.id), '[]')
    from (select * from public.cfx_fallas where coalesce(p_todas, false) or estado in ('nuevo', 'revisando', 'listo') order by id desc limit 200) f);
end $$;

create or replace function public.cfx_tunel_foto(p_id bigint) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare f text;
begin
  if not public.cfx_tunel_ok() then raise exception 'Sin permiso'; end if;
  select foto into f from public.cfx_fallas where id = p_id;
  return jsonb_build_object('id', p_id, 'foto', f);
end $$;

-- Claude marca 🔧 Lista para revisar (con nota de qué arregló y en qué versión). Josué la revisa y la cierra en el CM.
create or replace function public.cfx_tunel_listo(p_id bigint, p_nota text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n text := left(trim(coalesce(p_nota, '')), 500); f public.cfx_fallas;
begin
  if not public.cfx_tunel_ok() then raise exception 'Sin permiso'; end if;
  if length(n) < 3 then raise exception 'Escribe qué se arregló'; end if;
  update public.cfx_fallas set estado = 'listo', listo = now(),
    arreglo = left(case when arreglo = '' then '' else arreglo || E'\n' end || '🔧 ' || to_char(now() at time zone 'America/Santiago', 'DD-MM HH24:MI') || ' · ' || n, 2000)
    where id = p_id and estado in ('nuevo', 'revisando') returning * into f;
  if f.id is null then raise exception 'Solo se marca una falla abierta (nueva o revisando)'; end if;
  perform public.cfx_anotar('falla', '🔧 lista para revisar · #' || f.id);
  perform public.cfx_al_cm('🔧 Falla #' || f.id || ' lista para revisar', left(n, 200), 'falla');
  return jsonb_build_object('id', f.id, 'estado', f.estado);
end $$;

-- Admin: 📥 Descargar fallas (CM) → fotos de varias fallas de una vez, SIN cambiar su estado (bajarlas no es revisarlas).
create or replace function public.cfx_fallas_fotos(p_ids bigint[]) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  if coalesce(cardinality(p_ids), 0) > 200 then raise exception 'Máximo 200 fallas'; end if;
  return (select coalesce(jsonb_object_agg(f.id::text, f.foto), '{}') from public.cfx_fallas f where f.id = any (p_ids) and f.foto is not null);
end $$;

-- Josué: ↩️ Sigue fallando → vuelve a 'revisando' con su nota (Claude la ve en el túnel).
create or replace function public.cfx_falla_reabrir(p_id bigint, p_nota text default '') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n text := left(trim(coalesce(p_nota, '')), 500); f public.cfx_fallas;
begin
  perform public.super_check();
  update public.cfx_fallas set estado = 'revisando', listo = null,
    arreglo = left(arreglo || E'\n' || '↩️ ' || to_char(now() at time zone 'America/Santiago', 'DD-MM HH24:MI') || ' · Sigue fallando' || case when n = '' then '' else ': ' || n end, 2000)
    where id = p_id and estado = 'listo' returning * into f;
  if f.id is null then raise exception 'Solo se devuelve una falla marcada 🔧 Lista'; end if;
  perform public.cfx_anotar('falla', '↩️ sigue fallando · #' || f.id);
  return jsonb_build_object('id', f.id, 'estado', f.estado);
end $$;
revoke all on function public.cfx_tunel_ok(), public.cfx_tunel_fijar(text), public.cfx_tunel_estado(), public.cfx_tunel_fallas(boolean), public.cfx_tunel_foto(bigint),
  public.cfx_tunel_listo(bigint, text), public.cfx_falla_reabrir(bigint, text), public.cfx_fallas_fotos(bigint[]) from public, anon, authenticated;
grant execute on function public.cfx_tunel_fijar(text), public.cfx_tunel_estado(), public.cfx_falla_reabrir(bigint, text), public.cfx_fallas_fotos(bigint[]) to authenticated;
grant execute on function public.cfx_tunel_fallas(boolean), public.cfx_tunel_foto(bigint), public.cfx_tunel_listo(bigint, text) to anon, authenticated;

revoke all on function public.cfx_falla_enviar(text, text, jsonb), public.cfx_fallas_mias(), public.cfx_fallas_lista(text), public.cfx_falla_ver(bigint),
  public.cfx_falla_resolver(bigint, boolean, text, int) from public, anon;
grant execute on function public.cfx_falla_enviar(text, text, jsonb), public.cfx_fallas_mias(), public.cfx_fallas_lista(text), public.cfx_falla_ver(bigint),
  public.cfx_falla_resolver(bigint, boolean, text, int) to authenticated;

-- ---------- PIN de la app (4 a 6 números), guardado en la cuenta. Se pide al abrir la app y tras 5 min sin usarla. ----------
create table if not exists public.cfx_pin (
  usuario    uuid primary key references auth.users (id) on delete cascade,
  hash       text not null,
  fallos     int not null default 0,
  espera     timestamptz,
  actualizado timestamptz not null default now()
);
alter table public.cfx_pin enable row level security;
revoke all on public.cfx_pin from anon, authenticated;

create or replace function public.cfx_pin_estado() returns boolean
language sql stable security definer set search_path = '' as $$ select exists (select 1 from public.cfx_pin where usuario = auth.uid()) $$;

create or replace function public.cfx_pin_guardar(p_pin text) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Inicia sesión'; end if;
  if coalesce(p_pin, '') = '' then delete from public.cfx_pin where usuario = auth.uid(); return false; end if;
  if p_pin !~ '^[0-9]{4,6}$' then raise exception 'El PIN debe tener de 4 a 6 números'; end if;
  insert into public.cfx_pin (usuario, hash) values (auth.uid(), encode(sha256(convert_to(auth.uid()::text || ':' || p_pin, 'UTF8')), 'hex'))
  on conflict (usuario) do update set hash = excluded.hash, fallos = 0, espera = null, actualizado = now();
  return true;
end $$;

create or replace function public.cfx_pin_verificar(p_pin text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.cfx_pin;
begin
  select * into r from public.cfx_pin where usuario = auth.uid();
  if not found then return jsonb_build_object('ok', true); end if;
  if r.espera is not null and r.espera > now() then return jsonb_build_object('ok', false, 'espera', ceil(extract(epoch from r.espera - now()))); end if;
  if r.hash = encode(sha256(convert_to(auth.uid()::text || ':' || coalesce(p_pin, ''), 'UTF8')), 'hex') then
    update public.cfx_pin set fallos = 0, espera = null where usuario = auth.uid(); return jsonb_build_object('ok', true);
  end if;
  update public.cfx_pin set fallos = case when r.fallos + 1 >= 5 then 0 else r.fallos + 1 end,
    espera = case when r.fallos + 1 >= 5 then now() + interval '5 minutes' else null end where usuario = auth.uid();
  return jsonb_build_object('ok', false, 'quedan', greatest(0, 4 - r.fallos), 'espera', case when r.fallos + 1 >= 5 then 300 else 0 end);
end $$;
revoke all on function public.cfx_pin_estado(), public.cfx_pin_guardar(text), public.cfx_pin_verificar(text) from public, anon;
grant execute on function public.cfx_pin_estado(), public.cfx_pin_guardar(text), public.cfx_pin_verificar(text) to authenticated;
-- ---------------------------------------------------------------------
-- CodeFix · Legal (igual en las 7 apps; lo reparte nucleo/sincronizar.py).
--   Términos y Política de privacidad con versión (Ley 19.628 modificada por la Ley 21.719, vigente desde el 1-dic-2026).
--   El texto vive en nucleo/ayuda.js (CFX_LEGAL.version). Aquí solo queda la prueba de quién aceptó qué versión y cuándo.
--   cfx_legal_estado()          → última versión aceptada por la cuenta (0 = ninguna).
--   cfx_legal_aceptar(version)  → guarda la aceptación (una fila por versión, nunca se pisa).
--   cfx_legal_resumen()         → admin: cuántas cuentas aceptaron cada versión.
-- ---------------------------------------------------------------------
create table if not exists public.cfx_legal (
  cuenta    uuid not null,
  version   int  not null check (version between 1 and 10000),
  aceptado  timestamptz not null default now(),
  agente    text not null default '',
  primary key (cuenta, version)
);
alter table public.cfx_legal enable row level security;
revoke all on public.cfx_legal from anon, authenticated;

create or replace function public.cfx_legal_estado() returns int
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(max(version), 0) from public.cfx_legal where cuenta = auth.uid()
$$;

create or replace function public.cfx_legal_aceptar(p_version int) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare u uuid := auth.uid();
begin
  if u is null then raise exception 'Inicia sesión para aceptar.'; end if;
  if p_version is null or p_version < 1 or p_version > 10000 then raise exception 'Versión no válida.'; end if;
  insert into public.cfx_legal (cuenta, version, agente)
  values (u, p_version, left(coalesce(current_setting('request.headers', true)::jsonb ->> 'user-agent', ''), 300))
  on conflict (cuenta, version) do nothing;
end $$;

create or replace function public.cfx_legal_resumen() returns jsonb
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public.super_check();
  return coalesce((select jsonb_agg(jsonb_build_object('version', version, 'cuentas', n, 'ultima', u) order by version desc)
    from (select version, count(*) n, max(aceptado) u from public.cfx_legal group by version) x), '[]'::jsonb);
end $$;

revoke all on function public.cfx_legal_estado(), public.cfx_legal_aceptar(int), public.cfx_legal_resumen() from public, anon;
grant execute on function public.cfx_legal_estado(), public.cfx_legal_aceptar(int), public.cfx_legal_resumen() to authenticated;

-- ---------------------------------------------------------------------
-- A2 · Consentimientos aparte de los términos (se dan y se retiran cuando quieras; queda el historial).
--   'ofertas'  = novedades y ofertas de CodeFix (parte en NO: solo con consentimiento expreso).
--   'negocios' = ofertas de los negocios donde eres cliente (parte en SÍ por la relación de cliente; se puede retirar).
--   cfx_consent_estado() · cfx_consent_guardar(tipo, si) · cfx_acepta(cuenta, tipo) (uso interno) · admin cfx_consent_resumen().
-- A3 · Derechos del titular (acceso, rectificación, supresión, oposición, portabilidad y bloqueo) con plazo de 30 días (+30 una vez).
--   cfx_mis_datos() → copia de todo lo de la cuenta (acceso y portabilidad al instante; queda registrado como solicitud respondida).
--   cfx_derecho_pedir(tipo, detalle) · cfx_derechos_mios() · admin cfx_derechos_lista(todas) y cfx_derecho_responder(id, accion, respuesta).
-- Brechas de seguridad (registro y aviso a la Agencia y a los afectados): admin cfx_brechas_lista(), cfx_brecha_guardar(jsonb),
--   cfx_brecha_marcar(id, 'agencia' | 'cerrar'), cfx_brecha_avisar(id, destino, titulo, cuerpo). Resumen: cfx_privacidad_resumen().
-- ---------------------------------------------------------------------
create table if not exists public.cfx_consent (
  cuenta uuid not null, tipo text not null check (tipo in ('ofertas', 'negocios')), si boolean not null,
  cambiado timestamptz not null default now(), agente text not null default '', primary key (cuenta, tipo));
create table if not exists public.cfx_consent_hist (
  id bigserial primary key, cuenta uuid not null, tipo text not null, si boolean not null, creado timestamptz not null default now(), agente text not null default '');
create table if not exists public.cfx_derechos (
  id bigserial primary key, cuenta uuid not null, email text not null default '',
  tipo text not null check (tipo in ('acceso', 'rectificacion', 'supresion', 'oposicion', 'portabilidad', 'bloqueo')),
  detalle text not null default '', estado text not null default 'pendiente' check (estado in ('pendiente', 'prorrogada', 'respondida', 'rechazada')),
  creado timestamptz not null default now(), vence timestamptz not null default now() + interval '30 days', respuesta text not null default '', respondido timestamptz);
create index if not exists cfx_derechos_cuenta on public.cfx_derechos (cuenta, creado desc);
create table if not exists public.cfx_brechas (
  id bigserial primary key, detectada timestamptz not null default now(), descripcion text not null, datos text not null default '',
  afectados int not null default 0, riesgo text not null default 'medio' check (riesgo in ('bajo', 'medio', 'alto')), medidas text not null default '',
  agencia timestamptz, titulares timestamptz, avisados int not null default 0, cerrada timestamptz, creado timestamptz not null default now());
alter table public.cfx_consent enable row level security;
alter table public.cfx_consent_hist enable row level security;
alter table public.cfx_derechos enable row level security;
alter table public.cfx_brechas enable row level security;
revoke all on public.cfx_consent, public.cfx_consent_hist, public.cfx_derechos, public.cfx_brechas from anon, authenticated;

create or replace function public.cfx_agente() returns text language sql stable set search_path = '' as $$
  select left(coalesce(current_setting('request.headers', true)::jsonb ->> 'user-agent', ''), 300) $$;
create or replace function public.cfx_acepta(p_cuenta uuid, p_tipo text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select si from public.cfx_consent where cuenta = p_cuenta and tipo = p_tipo), p_tipo = 'negocios') $$;
create or replace function public.cfx_consent_estado() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('ofertas', public.cfx_acepta(auth.uid(), 'ofertas'), 'negocios', public.cfx_acepta(auth.uid(), 'negocios'),
    'cambiado', coalesce((select jsonb_object_agg(tipo, cambiado) from public.cfx_consent where cuenta = auth.uid()), '{}'::jsonb)) $$;
create or replace function public.cfx_consent_guardar(p_tipo text, p_si boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare u uuid := auth.uid();
begin
  if u is null then raise exception 'Inicia sesión.'; end if;
  if p_tipo not in ('ofertas', 'negocios') or p_si is null then raise exception 'Opción no válida.'; end if;
  insert into public.cfx_consent (cuenta, tipo, si, agente) values (u, p_tipo, p_si, public.cfx_agente())
  on conflict (cuenta, tipo) do update set si = excluded.si, cambiado = now(), agente = excluded.agente;
  insert into public.cfx_consent_hist (cuenta, tipo, si, agente) values (u, p_tipo, p_si, public.cfx_agente());
  return public.cfx_consent_estado();
end $$;
create or replace function public.cfx_consent_resumen() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return coalesce((select jsonb_agg(jsonb_build_object('tipo', tipo, 'si', s, 'no', n) order by tipo)
    from (select tipo, count(*) filter (where si) s, count(*) filter (where not si) n from public.cfx_consent group by tipo) x), '[]'::jsonb);
end $$;

-- Copia de los datos de la cuenta: cada tabla con una columna de dueño (cuenta, owner_id, user_id, cliente_id…) = la cuenta.
-- No incluye claves, PIN, tokens ni llaves de API (se quitan esas columnas). Máx. 1000 filas por tabla.
create or replace function public.cfx_mis_datos() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare u uuid := auth.uid(); r record; filas jsonb; out jsonb := '{}'::jsonb; quitar text[];
begin
  if u is null then raise exception 'Inicia sesión.'; end if;
  for r in
    select c.table_schema s, c.table_name t, c.column_name col
    from information_schema.columns c join information_schema.tables tb on tb.table_schema = c.table_schema and tb.table_name = c.table_name and tb.table_type = 'BASE TABLE'
    where c.table_schema in ('public', 'privado') and c.data_type = 'uuid'
      and (c.column_name in ('cuenta', 'owner_id', 'user_id', 'usuario_id', 'cliente_id', 'target_id', 'autor_id', 'creado_por', 'created_by')
        or (c.column_name = 'id' and c.table_name in ('profiles', 'perfiles', 'usuarios', 'cuentas')))
      and c.table_name not in ('cfx_pin', 'cfx_keys', 'boleta_cuentas', 'push_subscriptions', 'app_secrets', 'cfx_verificaciones')
      and c.table_name !~ '(secret|clave|token)'
    order by 1, 2, 3
  loop
    select coalesce(array_agg(column_name::text), '{}') into quitar from information_schema.columns
      where table_schema = r.s and table_name = r.t and column_name ~* '(hash|^pin|pass|token|apikey|api_key|secret|clave|endpoint|^p256dh|^auth$)';
    execute format('select coalesce(jsonb_agg(to_jsonb(x) - $2), ''[]''::jsonb) from (select * from %I.%I where %I = $1 limit 1000) x', r.s, r.t, r.col) into filas using u, quitar;
    if jsonb_array_length(filas) > 0 then
      out := jsonb_set(out, array[r.s || '.' || r.t], coalesce(out -> (r.s || '.' || r.t), '[]'::jsonb) || filas);
    end if;
  end loop;
  insert into public.cfx_derechos (cuenta, email, tipo, detalle, estado, respuesta, respondido)
  values (u, coalesce((select email from auth.users where id = u), ''), 'portabilidad', 'Descarga desde la app', 'respondida', 'Copia entregada al instante (archivo JSON).', now());
  return jsonb_build_object('generado', now(), 'cuenta', jsonb_build_object('id', u, 'email', (select email from auth.users where id = u)),
    'consentimientos', public.cfx_consent_estado(), 'terminos_aceptados', (select coalesce(jsonb_agg(jsonb_build_object('version', version, 'aceptado', aceptado)), '[]'::jsonb) from public.cfx_legal where cuenta = u),
    'datos', out);
end $$;

create or replace function public.cfx_derecho_pedir(p_tipo text, p_detalle text default '') returns bigint
language plpgsql security definer set search_path = '' as $$
declare u uuid := auth.uid(); e text; i bigint; nom text;
begin
  if u is null then raise exception 'Inicia sesión.'; end if;
  if p_tipo not in ('acceso', 'rectificacion', 'supresion', 'oposicion', 'portabilidad', 'bloqueo') then raise exception 'Tipo de solicitud no válido.'; end if;
  if p_tipo in ('rectificacion', 'oposicion') and length(trim(coalesce(p_detalle, ''))) < 3 then raise exception 'Cuéntanos qué dato o qué uso (en pocas palabras).'; end if;
  if (select count(*) from public.cfx_derechos where cuenta = u and estado in ('pendiente', 'prorrogada')) >= 5 then raise exception 'Ya tienes 5 solicitudes en curso: espera la respuesta.'; end if;
  select email into e from auth.users where id = u;
  insert into public.cfx_derechos (cuenta, email, tipo, detalle) values (u, coalesce(e, ''), p_tipo, left(trim(coalesce(p_detalle, '')), 600)) returning id into i;
  nom := case p_tipo when 'acceso' then 'acceso' when 'rectificacion' then 'rectificación' when 'supresion' then 'supresión (borrar)' when 'oposicion' then 'oposición'
    when 'portabilidad' then 'portabilidad' else 'bloqueo' end;
  perform public.cfx_anotar('derecho', 'Solicitud de ' || nom || ' #' || i || ' de ' || coalesce(e, u::text));
  begin perform public.cfx_avisar_admin('🔒 Solicitud de datos: ' || nom, coalesce(e, '') || ' · responder antes del ' || to_char(now() + interval '30 days', 'DD-MM-YYYY')); exception when others then null; end;
  return i;
end $$;
create or replace function public.cfx_derechos_mios() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'tipo', tipo, 'detalle', detalle, 'estado', estado, 'creado', creado, 'vence', vence, 'respuesta', respuesta, 'respondido', respondido) order by creado desc), '[]'::jsonb)
  from (select * from public.cfx_derechos where cuenta = auth.uid() order by creado desc limit 50) x $$;
create or replace function public.cfx_derechos_lista(p_todas boolean default false) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'cuenta', cuenta, 'email', email, 'tipo', tipo, 'detalle', detalle, 'estado', estado, 'creado', creado, 'vence', vence,
      'dias', ceil(extract(epoch from vence - now()) / 86400)::int, 'respuesta', respuesta, 'respondido', respondido) order by (estado in ('pendiente', 'prorrogada')) desc, vence)
    from (select * from public.cfx_derechos where p_todas or estado in ('pendiente', 'prorrogada') order by creado desc limit 300) x), '[]'::jsonb);
end $$;
create or replace function public.cfx_derecho_responder(p_id bigint, p_accion text, p_respuesta text) returns void
language plpgsql security definer set search_path = '' as $$
declare d public.cfx_derechos; t text := left(trim(coalesce(p_respuesta, '')), 800);
begin
  perform public.super_check();
  select * into d from public.cfx_derechos where id = p_id for update;
  if d.id is null then raise exception 'No existe esa solicitud.'; end if;
  if d.estado not in ('pendiente', 'prorrogada') then raise exception 'Esa solicitud ya se respondió.'; end if;
  if length(t) < 3 then raise exception 'Escribe la respuesta (o el motivo).'; end if;
  if p_accion = 'prorrogar' then
    if d.estado = 'prorrogada' then raise exception 'Solo se puede prorrogar una vez.'; end if;
    update public.cfx_derechos set estado = 'prorrogada', vence = vence + interval '30 days', respuesta = t where id = p_id;
    perform public.cfx_avisar(d.cuenta, '🔒 Tu solicitud de datos tomará más tiempo', left('Respondemos antes del ' || to_char(d.vence + interval '30 days', 'DD-MM-YYYY') || '. ' || t, 240));
  elsif p_accion in ('responder', 'rechazar') then
    update public.cfx_derechos set estado = case when p_accion = 'responder' then 'respondida' else 'rechazada' end, respuesta = t, respondido = now() where id = p_id;
    perform public.cfx_avisar(d.cuenta, case when p_accion = 'responder' then '🔒 Respondimos tu solicitud de datos' else '🔒 Tu solicitud de datos no se pudo acoger' end, left(t, 240));
  else raise exception 'Acción no válida.'; end if;
  perform public.cfx_anotar('derecho', p_accion || ' #' || p_id || ' (' || d.tipo || ', ' || d.email || ')');
end $$;

create or replace function public.cfx_brechas_lista() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return coalesce((select jsonb_agg(to_jsonb(b) order by b.detectada desc) from public.cfx_brechas b), '[]'::jsonb);
end $$;
create or replace function public.cfx_brecha_guardar(p jsonb) returns bigint
language plpgsql security definer set search_path = '' as $$
declare i bigint := nullif(p ->> 'id', '')::bigint; d text := left(trim(coalesce(p ->> 'descripcion', '')), 1000);
begin
  perform public.super_check();
  if length(d) < 5 then raise exception 'Describe qué pasó.'; end if;
  if coalesce(p ->> 'riesgo', 'medio') not in ('bajo', 'medio', 'alto') then raise exception 'Riesgo no válido.'; end if;
  if i is null then
    insert into public.cfx_brechas (detectada, descripcion, datos, afectados, riesgo, medidas)
    values (coalesce(nullif(p ->> 'detectada', '')::timestamptz, now()), d, left(coalesce(p ->> 'datos', ''), 500), greatest(coalesce(nullif(p ->> 'afectados', '')::int, 0), 0),
      coalesce(p ->> 'riesgo', 'medio'), left(coalesce(p ->> 'medidas', ''), 1000)) returning id into i;
    perform public.cfx_anotar('brecha', 'Nueva #' || i || ' (' || coalesce(p ->> 'riesgo', 'medio') || '): ' || d);
  else
    update public.cfx_brechas set descripcion = d, datos = left(coalesce(p ->> 'datos', ''), 500), afectados = greatest(coalesce(nullif(p ->> 'afectados', '')::int, 0), 0),
      riesgo = coalesce(p ->> 'riesgo', 'medio'), medidas = left(coalesce(p ->> 'medidas', ''), 1000) where id = i;
    if not found then raise exception 'No existe ese registro.'; end if;
    perform public.cfx_anotar('brecha', 'Editada #' || i);
  end if;
  return i;
end $$;
create or replace function public.cfx_brecha_marcar(p_id bigint, p_que text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.super_check();
  if p_que = 'agencia' then update public.cfx_brechas set agencia = coalesce(agencia, now()) where id = p_id;
  elsif p_que = 'cerrar' then update public.cfx_brechas set cerrada = coalesce(cerrada, now()) where id = p_id;
  else raise exception 'Acción no válida.'; end if;
  if not found then raise exception 'No existe ese registro.'; end if;
  perform public.cfx_anotar('brecha', p_que || ' #' || p_id);
end $$;
create or replace function public.cfx_brecha_avisar(p_id bigint, p_destino text, p_titulo text, p_cuerpo text) returns int
language plpgsql security definer set search_path = '' as $$
declare u uuid; n int := 0;
begin
  perform public.super_check();
  if not exists (select 1 from public.cfx_brechas where id = p_id) then raise exception 'No existe ese registro.'; end if;
  if trim(coalesce(p_titulo, '')) = '' or trim(coalesce(p_cuerpo, '')) = '' then raise exception 'Escribe el título y el mensaje.'; end if;
  if p_destino not in ('todos', 'negocios', 'clientes', 'premium', 'gratis') then raise exception 'Destino no válido'; end if;
  for u in select * from public.cfx_destinatarios(p_destino) loop
    perform public.cfx_avisar(u, left(p_titulo, 80), left(p_cuerpo, 240)); n := n + 1;
  end loop;
  update public.cfx_brechas set titulares = now(), avisados = avisados + n where id = p_id;
  perform public.cfx_anotar('brecha', 'Aviso a ' || p_destino || ' (' || n || ') #' || p_id);
  return n;
end $$;
create or replace function public.cfx_privacidad_resumen() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return jsonb_build_object('pendientes', (select count(*) from public.cfx_derechos where estado in ('pendiente', 'prorrogada')),
    'vencen', (select count(*) from public.cfx_derechos where estado in ('pendiente', 'prorrogada') and vence < now() + interval '5 days'),
    'brechas', (select count(*) from public.cfx_brechas where cerrada is null), 'consent', public.cfx_consent_resumen(), 'legal', public.cfx_legal_resumen());
end $$;

revoke all on function public.cfx_agente(), public.cfx_acepta(uuid, text) from public, anon, authenticated;
revoke all on function public.cfx_consent_estado(), public.cfx_consent_guardar(text, boolean), public.cfx_consent_resumen(), public.cfx_mis_datos(),
  public.cfx_derecho_pedir(text, text), public.cfx_derechos_mios(), public.cfx_derechos_lista(boolean), public.cfx_derecho_responder(bigint, text, text),
  public.cfx_brechas_lista(), public.cfx_brecha_guardar(jsonb), public.cfx_brecha_marcar(bigint, text), public.cfx_brecha_avisar(bigint, text, text, text), public.cfx_privacidad_resumen() from public, anon;
grant execute on function public.cfx_consent_estado(), public.cfx_consent_guardar(text, boolean), public.cfx_consent_resumen(), public.cfx_mis_datos(),
  public.cfx_derecho_pedir(text, text), public.cfx_derechos_mios(), public.cfx_derechos_lista(boolean), public.cfx_derecho_responder(bigint, text, text),
  public.cfx_brechas_lista(), public.cfx_brecha_guardar(jsonb), public.cfx_brecha_marcar(bigint, text), public.cfx_brecha_avisar(bigint, text, text, text), public.cfx_privacidad_resumen() to authenticated;
-- ---------------------------------------------------------------------
-- CodeFix · Referidos (igual en las 7 apps; lo reparte nucleo/sincronizar.py). Se administra desde CM → Control → Referidos.
--   Cada usuario (negocio o cliente, nunca el admin) tiene su código. Quien se registra con él queda asociado a esa cuenta.
--   El admin ve quién invitó a quién, da días de Premium o manda un sticker de ánimo. Premio automático (opcional):
--   cuando el invitado paga su primer Premium, quien lo invitó recibe N días (cfx_config 'referidos' → dias_auto; 0 = apagado).
--   Usa lo que cada app define para los pagos: cfx_yo(), cfx_dar_premium(uuid, text, int) y cfx_avisar(uuid, text, text).
-- ---------------------------------------------------------------------
create table if not exists public.cfx_ref_codigos (cuenta uuid primary key, codigo text not null unique check (codigo ~ '^[A-Z0-9]{4,12}$'), creado timestamptz not null default now());
create table if not exists public.cfx_referidos (
  invitado uuid primary key, invito uuid not null, codigo text not null, email text not null default '', nombre text not null default '',
  creado timestamptz not null default now(), premiado boolean not null default false, dias_dados int not null default 0, stickers int not null default 0);
create index if not exists cfx_referidos_invito_idx on public.cfx_referidos (invito);
alter table public.cfx_ref_codigos enable row level security;
alter table public.cfx_referidos enable row level security;
revoke all on public.cfx_ref_codigos, public.cfx_referidos from anon, authenticated;
insert into public.cfx_config (clave, valor) values ('referidos', '{"dias_auto": 0}') on conflict (clave) do nothing;

-- Mi código para invitar (y cuántos se registraron con él). El admin no tiene.
create or replace function public.cfx_ref_mio() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare y jsonb := public.cfx_yo(); c text; i int := 0;
begin
  if y is null or y ->> 'rol' = 'admin' then return null; end if;
  select codigo into c from public.cfx_ref_codigos where cuenta = (y ->> 'id')::uuid;
  while c is null and i < 20 loop
    c := upper(left(regexp_replace(translate(coalesce(nullif(y ->> 'nombre', ''), split_part(y ->> 'email', '@', 1)), 'áéíóúñÁÉÍÓÚÑ', 'aeiounAEIOUN'), '[^A-Za-z]', '', 'g'), 6));
    c := (case when length(c) < 2 then 'CF' else c end) || lpad((floor(random() * 10000))::int::text, 4, '0'); i := i + 1;
    begin insert into public.cfx_ref_codigos (cuenta, codigo) values ((y ->> 'id')::uuid, c); exception when unique_violation then c := null; end;
  end loop;
  return jsonb_build_object('codigo', c, 'invitados', (select count(*) from public.cfx_referidos where invito = (y ->> 'id')::uuid),
    'pagaron', (select count(*) from public.cfx_referidos r where r.invito = (y ->> 'id')::uuid and r.premiado));
end $$;
-- La cuenta nueva que llegó con un código queda asociada (una sola vez, solo en sus primeros 3 días, nunca consigo misma).
create or replace function public.cfx_ref_registrar(p_codigo text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare y jsonb := public.cfx_yo(); o uuid; quien text;
begin
  if y is null or y ->> 'rol' = 'admin' then return false; end if;
  if (select created_at from auth.users where id = (y ->> 'id')::uuid) < now() - interval '3 days' then return false; end if;
  select cuenta into o from public.cfx_ref_codigos where codigo = upper(trim(p_codigo));
  if o is null or o = (y ->> 'id')::uuid then return false; end if;
  insert into public.cfx_referidos (invitado, invito, codigo, email, nombre) values ((y ->> 'id')::uuid, o, upper(trim(p_codigo)), coalesce(y ->> 'email', ''), coalesce(y ->> 'nombre', ''))
    on conflict (invitado) do nothing;
  if not found then return false; end if;
  quien := coalesce(nullif(y ->> 'nombre', ''), split_part(y ->> 'email', '@', 1));
  perform public.cfx_avisar(o, '🎉 ' || quien || ' se registró con tu código', 'Gracias por recomendarnos. ¡Sigue invitando!');
  return true;
end $$;
-- Panel: quién invitó a quién (con correo de ambos), si el invitado ya pagó y lo que se le ha dado a quien invitó.
create or replace function public.cfx_ref_lista() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare c jsonb := coalesce((select valor from public.cfx_config where clave = 'referidos'), '{}'); d int;
begin
  perform public.super_check();
  -- G198: apps con invitación propia (Barbería, BiciTaller, Billetera): los días son los de la app (gancho cfx_ref_dias_app) → un solo número.
  if to_regprocedure('public.cfx_ref_dias_app(integer)') is not null then
    execute 'select public.cfx_ref_dias_app(null)' into d;
    c := c || jsonb_build_object('dias_auto', coalesce(d, 0), 'propio', true);
  end if;
  return jsonb_build_object('config', c, 'modulo_dias', case when to_regprocedure('public.cfx_venta()') is not null then (public.cfx_venta() ->> 'referido_dias')::int end, 'filas', coalesce((select jsonb_agg(x order by x.creado desc) from (
    select r.invitado, r.email, r.nombre, r.creado, r.codigo, r.invito, u.email invito_email, r.premiado, r.dias_dados, r.stickers,
      exists (select 1 from public.cfx_pagos g where g.cuenta = r.invitado and g.estado = 'aprobado') pago
    from public.cfx_referidos r left join auth.users u on u.id = r.invito limit 1000) x), '[]'));
end $$;
-- Dar días de Premium y/o mandar un sticker (mensaje de ánimo) a quien invita.
create or replace function public.cfx_ref_premiar(p_cuenta uuid, p_dias int default 0, p_mensaje text default '') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare hasta timestamptz; d int := greatest(0, least(coalesce(p_dias, 0), 365)); n int;
begin
  perform public.super_check();
  select count(*) into n from public.cfx_referidos where invito = p_cuenta;
  if n = 0 then raise exception 'Esa cuenta no ha invitado a nadie'; end if;
  if d > 0 then
    hasta := public.cfx_dar_premium(p_cuenta, 'otro', d);
    update public.cfx_referidos set dias_dados = dias_dados + d where invitado = (select invitado from public.cfx_referidos where invito = p_cuenta order by creado desc limit 1);
  end if;
  if coalesce(trim(p_mensaje), '') <> '' or d > 0 then
    perform public.cfx_avisar(p_cuenta, left(coalesce(nullif(trim(p_mensaje), ''), '🏆 ¡Gracias por invitar!'), 90),
      case when d > 0 then '🎁 Te regalamos ' || d || ' días de Premium por recomendarnos (' || n || ' invitado' || case when n > 1 then 's' else '' end || ').' else 'Vas en ' || n || ' invitado' || case when n > 1 then 's' else '' end || '. ¡Sigue así!' end);
    update public.cfx_referidos set stickers = stickers + 1 where invitado = (select invitado from public.cfx_referidos where invito = p_cuenta order by creado desc limit 1);
  end if;
  perform public.cfx_anotar('referido', 'premio a ' || coalesce((select email from auth.users where id = p_cuenta), p_cuenta::text) || ': ' || d || ' días');
  return jsonb_build_object('dias', d, 'hasta', hasta);
end $$;
create or replace function public.cfx_ref_config_guardar(p_dias_auto int) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform public.super_check();
  insert into public.cfx_config (clave, valor) values ('referidos', jsonb_build_object('dias_auto', greatest(0, least(coalesce(p_dias_auto, 0), 365))))
    on conflict (clave) do update set valor = excluded.valor;
  -- G198: un solo lugar → también lo usa la invitación propia de la app (si la tiene).
  if to_regprocedure('public.cfx_ref_dias_app(integer)') is not null then
    execute 'select public.cfx_ref_dias_app($1)' using greatest(0, least(coalesce(p_dias_auto, 0), 365));
  end if;
  return (select valor from public.cfx_config where clave = 'referidos');
end $$;
-- Premio automático: al aprobarse el primer pago del invitado, quien lo invitó recibe dias_auto días (una sola vez por invitado).
create or replace function public.cfx_ref_al_pagar() returns trigger
language plpgsql security definer set search_path = '' as $$
declare r public.cfx_referidos; d int := coalesce(((select valor from public.cfx_config where clave = 'referidos') ->> 'dias_auto')::int, 0);
begin
  if new.estado <> 'aprobado' or old.estado = 'aprobado' then return new; end if;
  select * into r from public.cfx_referidos where invitado = new.cuenta and not premiado for update;
  if r.invitado is null then return new; end if;
  update public.cfx_referidos set premiado = true, dias_dados = dias_dados + case when d > 0 then d else 0 end where invitado = r.invitado;
  if d > 0 then
    perform public.cfx_dar_premium(r.invito, 'otro', d);
    perform public.cfx_avisar(r.invito, '🎁 ¡Ganaste ' || d || ' días de Premium!', coalesce(nullif(r.nombre, ''), split_part(r.email, '@', 1)) || ' pagó su Premium gracias a tu invitación.');
  end if;
  return new;
end $$;
drop trigger if exists cfx_ref_al_pagar on public.cfx_pagos;
create trigger cfx_ref_al_pagar after update of estado on public.cfx_pagos for each row execute function public.cfx_ref_al_pagar();
revoke all on function public.cfx_ref_al_pagar() from public, anon, authenticated;
revoke all on function public.cfx_ref_mio(), public.cfx_ref_registrar(text), public.cfx_ref_lista(), public.cfx_ref_premiar(uuid, int, text), public.cfx_ref_config_guardar(int) from public, anon;
grant execute on function public.cfx_ref_mio(), public.cfx_ref_registrar(text), public.cfx_ref_lista(), public.cfx_ref_premiar(uuid, int, text), public.cfx_ref_config_guardar(int) to authenticated;

-- ---------------------------------------------------------------------
-- CodeFix · Socios comunes (lo reparte nucleo/sincronizar.py). Los usan Billetera, Órbita y Estaciona (las otras apps tienen
-- sus propios socios). El socio entra con su correo y administra igual que el admin (cada app lo reconoce en su función de
-- administrador), pero solo el administrador dueño agrega o quita socios (CM → Control → 🤝 Socios). Lo que hace queda en el registro.
-- ---------------------------------------------------------------------
create table if not exists public.cfx_socios (email text primary key check (email = lower(email) and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  nombre text not null default '' check (length(nombre) <= 60), creado timestamptz not null default now());
alter table public.cfx_socios enable row level security;
revoke all on public.cfx_socios from anon, authenticated;
create or replace function public.cfx_es_socio() returns boolean
language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and exists (select 1 from public.cfx_socios s join auth.users u on lower(u.email) = s.email where u.id = auth.uid())
$$;
create or replace function public.cfx_socios_lista() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return coalesce((select jsonb_agg(jsonb_build_object('email', s.email, 'nombre', s.nombre, 'creado', s.creado, 'tiene_cuenta', exists (select 1 from auth.users u where lower(u.email) = s.email)) order by s.creado) from public.cfx_socios s), '[]');
end $$;
create or replace function public.cfx_socio_guardar(p_email text, p_nombre text default '', p_si boolean default true) returns void
language plpgsql security definer set search_path = '' as $$
declare e text := lower(trim(p_email));
begin
  perform public.super_check();
  if public.cfx_es_socio() then raise exception 'Solo el administrador agrega o quita socios'; end if;
  if coalesce(p_si, true) then
    insert into public.cfx_socios (email, nombre) values (e, left(coalesce(trim(p_nombre), ''), 60)) on conflict (email) do update set nombre = excluded.nombre;
    perform public.cfx_anotar('socio', 'agregó a ' || e);
  else
    delete from public.cfx_socios where email = e;
    perform public.cfx_anotar('socio', 'quitó a ' || e);
  end if;
end $$;
revoke all on function public.cfx_es_socio(), public.cfx_socios_lista(), public.cfx_socio_guardar(text, text, boolean) from public, anon;
grant execute on function public.cfx_es_socio(), public.cfx_socios_lista(), public.cfx_socio_guardar(text, text, boolean) to authenticated;

-- ---------------------------------------------------------------------
-- CodeFix · Inventario (igual en las 6 apps; lo usa el Centro de Mando → Apps → Respaldo y limpieza).
--   Muestra las tablas que esta versión ya NO usa (restos de versiones antiguas) con cuántas filas tienen.
--   Nada se borra solo: las vacías se borran con un toque; las que tienen datos piden descargar el respaldo y escribir "sí".
--   cfx_tablas() = las tablas que crea este archivo (la revisa pruebas/inventario.py --verificar).
-- ---------------------------------------------------------------------
create or replace function public.cfx_tablas() returns text[] language sql immutable as $$ select array['public.auditoria', 'public.cfx_analisis', 'public.cfx_anuncio_vistos', 'public.cfx_anuncios', 'public.cfx_bloqueos', 'public.cfx_boleta_cuentas', 'public.cfx_boletas', 'public.cfx_brechas', 'public.cfx_caja_turnos', 'public.cfx_calificaciones', 'public.cfx_cargas', 'public.cfx_carritos', 'public.cfx_catalogo_propio', 'public.cfx_chat', 'public.cfx_clave_temporal', 'public.cfx_claves', 'public.cfx_config', 'public.cfx_consent', 'public.cfx_consent_hist', 'public.cfx_contador', 'public.cfx_cupones', 'public.cfx_derechos', 'public.cfx_descuentos', 'public.cfx_equipos', 'public.cfx_errores', 'public.cfx_estudio', 'public.cfx_exentos', 'public.cfx_fallas', 'public.cfx_flow_negocio', 'public.cfx_giftcard_usos', 'public.cfx_giftcards', 'public.cfx_hilos', 'public.cfx_keys', 'public.cfx_legal', 'public.cfx_login_fallos', 'public.cfx_login_qr', 'public.cfx_mensajes', 'public.cfx_modulos_bajas', 'public.cfx_modulos_cupones', 'public.cfx_modulos_historial', 'public.cfx_modulos_negocio', 'public.cfx_modulos_ofertas', 'public.cfx_modulos_pruebas', 'public.cfx_modulos_registro', 'public.cfx_mp_avisos', 'public.cfx_mp_neg_cobros', 'public.cfx_mp_neg_sub_pagos', 'public.cfx_mp_neg_subs', 'public.cfx_mp_negocio', 'public.cfx_mp_sub_cobros', 'public.cfx_mp_subs', 'public.cfx_ops', 'public.cfx_opt_historial', 'public.cfx_pagos', 'public.cfx_personal', 'public.cfx_pin', 'public.cfx_pruebas_usadas', 'public.cfx_push_entrega', 'public.cfx_recurrente_cobros', 'public.cfx_recurrentes', 'public.cfx_redes', 'public.cfx_redes_persona', 'public.cfx_ref_codigos', 'public.cfx_referidos', 'public.cfx_registro', 'public.cfx_reportes', 'public.cfx_resenas', 'public.cfx_salud', 'public.cfx_secretos', 'public.cfx_sellos', 'public.cfx_sellos_cfg', 'public.cfx_socios', 'public.cfx_tunel', 'public.cfx_verificaciones', 'public.cfx_versiones', 'public.cm_campanas', 'public.cm_puentes', 'public.compartido_log', 'public.compartidos', 'public.config', 'public.espacios', 'public.invitaciones', 'public.items', 'public.notificaciones', 'public.pagos', 'public.perfiles', 'public.planes', 'public.push_subs', 'public.secretos', 'public.textos', 'public.uso_dia', 'public.vinculos'] $$;
create or replace function public.cfx_inventario() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r record; n bigint; out jsonb := '[]'::jsonb;
begin
  perform public.super_check();
  for r in select s.nspname || '.' || c.relname as t, pg_total_relation_size(c.oid) as b from pg_class c join pg_namespace s on s.oid = c.relnamespace
           where s.nspname in ('public', 'privado') and c.relkind in ('r', 'p') and not (s.nspname || '.' || c.relname = any (public.cfx_tablas()))
           and not exists (select 1 from pg_depend d where d.objid = c.oid and d.deptype = 'e') order by 1
  loop
    execute 'select count(*) from ' || r.t into n;
    out := out || jsonb_build_object('tabla', r.t, 'filas', n, 'bytes', r.b);
  end loop;
  return out;
end $$;
create or replace function public.cfx_inventario_datos(p_tabla text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare j jsonb;
begin
  perform public.super_check();
  if not exists (select 1 from jsonb_array_elements(public.cfx_inventario()) x where x ->> 'tabla' = p_tabla) then raise exception 'Esa tabla no está en la lista de sobrantes'; end if;
  execute 'select coalesce(jsonb_agg(to_jsonb(t)), ''[]'') from (select * from ' || p_tabla || ' limit 20000) t' into j;
  return j;
end $$;
create or replace function public.cfx_inventario_borrar(p_tabla text, p_confirmacion text default '') returns text
language plpgsql security definer set search_path = '' as $$
declare x jsonb;
begin
  perform public.super_check();
  select e into x from jsonb_array_elements(public.cfx_inventario()) e where e ->> 'tabla' = p_tabla;
  if x is null then raise exception 'Esa tabla no está en la lista de sobrantes'; end if;
  if (x ->> 'filas')::bigint > 0 and lower(trim(coalesce(p_confirmacion, ''))) not in ('sí', 'si') then
    raise exception 'La tabla tiene % filas: descarga el respaldo y escribe "sí" para borrarla', x ->> 'filas';
  end if;
  execute 'drop table ' || p_tabla || ' cascade';
  return p_tabla || ' borrada';
end $$;
revoke all on function public.cfx_tablas(), public.cfx_inventario(), public.cfx_inventario_datos(text), public.cfx_inventario_borrar(text, text) from public, anon;
grant execute on function public.cfx_inventario(), public.cfx_inventario_datos(text), public.cfx_inventario_borrar(text, text) to authenticated;

-- ---------- Salud (G8): errores de la app en los teléfonos, ping anti-pausa y último respaldo ----------
-- Errores: carga.js manda cada error de JavaScript (agrupado por mensaje + lugar). Se guardan hasta 300 distintos y 30 días.
create table if not exists public.cfx_errores (
  id bigint generated always as identity primary key, firma text not null unique, mensaje text not null, donde text not null default '',
  pagina text not null default '', navegador text not null default '', version text not null default '', veces int not null default 1,
  con_cuenta boolean not null default false, creado timestamptz not null default now(), ultimo timestamptz not null default now());
-- Salud: 'ping' (lo toca GitHub Actions para que Supabase no pause la base) y 'respaldo' (lo anota el respaldo diario).
create table if not exists public.cfx_salud (clave text primary key, valor jsonb not null default '{}', cuando timestamptz not null default now());
-- B13 Carga real: cuánto demora en abrir cada página en los teléfonos (carga.js, 1 vez por página y sesión). Por día y página; 30 días.
create table if not exists public.cfx_cargas (dia date not null default current_date, pagina text not null, veces int not null default 0, ms bigint not null default 0,
  lcp bigint not null default 0, con_lcp int not null default 0, lentas int not null default 0, cache int not null default 0, primary key (dia, pagina));
alter table public.cfx_cargas enable row level security;
revoke all on public.cfx_cargas from anon, authenticated;
alter table public.cfx_errores enable row level security;
alter table public.cfx_salud enable row level security;
revoke all on public.cfx_errores, public.cfx_salud from anon, authenticated;

-- Sin cuenta también (el error puede pasar antes de entrar). Sin captcha: no crea cuentas ni avisa a nadie,
-- se agrupa por firma, tiene tope de filas y de veces, y se borra solo a los 30 días.
create or replace function public.cfx_error_anotar(p_mensaje text, p_donde text default '', p_pagina text default '', p_navegador text default '', p_version text default '')
returns void language plpgsql security definer set search_path = '' as $$
declare m text := left(coalesce(p_mensaje, ''), 300); d text := left(coalesce(p_donde, ''), 600); f text;
begin
  if m = '' then return; end if;
  f := md5(m || '|' || split_part(d, E'\n', 1));
  update public.cfx_errores set veces = least(veces + 1, 1000000), ultimo = now(), pagina = left(coalesce(p_pagina, ''), 200),
    navegador = left(coalesce(p_navegador, ''), 120), version = left(coalesce(p_version, ''), 20), con_cuenta = con_cuenta or auth.uid() is not null
    where firma = f and ultimo < now() - interval '2 seconds';
  if found or exists (select 1 from public.cfx_errores where firma = f) then return; end if;
  delete from public.cfx_errores where ultimo < now() - interval '30 days';
  if (select count(*) from public.cfx_errores) >= 300 then return; end if;
  insert into public.cfx_errores (firma, mensaje, donde, pagina, navegador, version, con_cuenta)
    values (f, m, d, left(coalesce(p_pagina, ''), 200), left(coalesce(p_navegador, ''), 120), left(coalesce(p_version, ''), 20), auth.uid() is not null)
    on conflict (firma) do nothing;
end $$;
grant execute on function public.cfx_error_anotar(text, text, text, text, text) to anon, authenticated;

-- B13: sin cuenta también (la vitrina la abren clientes sin cuenta). Valores acotados, máximo 40 páginas por día y 1 fila por día y página.
create or replace function public.cfx_carga_anotar(p_pagina text, p_ms int, p_lcp int default null, p_cache boolean default false)
returns void language plpgsql security definer set search_path = '' as $$
declare pg text := left(regexp_replace(lower(coalesce(p_pagina, '')), '[^a-z0-9/_.-]', '', 'g'), 60); m int := least(greatest(coalesce(p_ms, 0), 0), 60000);
  l int := least(greatest(coalesce(p_lcp, 0), 0), 60000);
begin
  if pg = '' or m = 0 then return; end if;
  if not exists (select 1 from public.cfx_cargas where dia = current_date and pagina = pg) then
    if (select count(*) from public.cfx_cargas where dia = current_date) >= 40 then return; end if;
    delete from public.cfx_cargas where dia < current_date - 30;
  end if;
  insert into public.cfx_cargas as c (dia, pagina, veces, ms, lcp, con_lcp, lentas, cache)
    values (current_date, pg, 1, m, l, (l > 0)::int, (m > 3000)::int, coalesce(p_cache, false)::int)
    on conflict (dia, pagina) do update set veces = c.veces + 1, ms = c.ms + excluded.ms, lcp = c.lcp + excluded.lcp, con_lcp = c.con_lcp + excluded.con_lcp,
      lentas = c.lentas + excluded.lentas, cache = c.cache + excluded.cache
    where c.veces < 100000;
end $$;
revoke all on function public.cfx_carga_anotar(text, int, int, boolean) from public;
grant execute on function public.cfx_carga_anotar(text, int, int, boolean) to anon, authenticated;

-- Marca de salud (solo la base: GitHub Actions la llama con la conexión del respaldo; ping la usa por dentro).
create or replace function public.cfx_salud_marca(p_clave text, p_valor jsonb default '{}') returns void
language sql security definer set search_path = '' as $$
  insert into public.cfx_salud (clave, valor, cuando) values (left(p_clave, 40), coalesce(p_valor, '{}'), now())
  on conflict (clave) do update set valor = excluded.valor, cuando = now()
$$;
revoke all on function public.cfx_salud_marca(text, jsonb) from public, anon, authenticated;

-- Ping anti-pausa: el plan gratis de Supabase pausa la base tras 7 días sin uso. GitHub Actions (SaaS: salud.yml) lo llama cada día.
create or replace function public.cfx_ping() returns text
language plpgsql security definer set search_path = '' as $$
begin
  if coalesce((select cuando from public.cfx_salud where clave = 'ping'), '-infinity') < now() - interval '10 minutes' then
    perform public.cfx_salud_marca('ping', '{}');
  end if;
  return 'ok';
end $$;
grant execute on function public.cfx_ping() to anon, authenticated;

-- Centro de Mando → Control → 🩺 Salud.
create or replace function public.cfx_salud() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return jsonb_build_object(
    'ping', (select cuando from public.cfx_salud where clave = 'ping'),
    'respaldo', (select valor || jsonb_build_object('cuando', cuando) from public.cfx_salud where clave = 'respaldo'),
    'analisis', (select valor || jsonb_build_object('cuando', cuando) from public.cfx_salud where clave = 'analisis'),
    'carga', coalesce((select jsonb_agg(c order by c.veces desc) from (select pagina, sum(veces)::int veces, (sum(ms) / nullif(sum(veces), 0))::int ms,
        (sum(lcp) / nullif(sum(con_lcp), 0))::int lcp, sum(lentas)::int lentas, sum(cache)::int cache
      from public.cfx_cargas where dia > current_date - 7 group by pagina order by sum(veces) desc limit 20) c), '[]'),
    'errores_24h', (select coalesce(sum(veces), 0) from public.cfx_errores where ultimo > now() - interval '24 hours'),
    'errores', coalesce((select jsonb_agg(to_jsonb(e) - 'firma' order by e.ultimo desc) from (select * from public.cfx_errores order by ultimo desc limit 100) e), '[]'));
end $$;
revoke all on function public.cfx_salud() from public, anon;
grant execute on function public.cfx_salud() to authenticated;

create or replace function public.cfx_errores_borrar(p_id bigint default null) returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  perform public.super_check();
  delete from public.cfx_errores where p_id is null or id = p_id;
  get diagnostics n = row_count;
  perform public.cfx_anotar('errores borrados', case when p_id is null then 'todos (' || n || ')' else '#' || p_id end);
  return n;
end $$;
revoke all on function public.cfx_errores_borrar(bigint) from public, anon;
grant execute on function public.cfx_errores_borrar(bigint) to authenticated;

-- ---------- G38 · 🔔 Alertas al celular del admin (vía Centro de Mando): negocio nuevo y errores nuevos ----------
-- Cada 15 minutos mira lo nuevo desde la última vez (la primera vez solo marca, no avisa de lo viejo). Un aviso por tipo y vuelta.
-- Los pagos ya avisan solos (💳 por revisar / ⚡ aprobado). La caída de una app la ve 🩺 salud diaria (GitHub) y el carrusel de servidores.
create or replace function public.cfx_alertas_revisar() returns int
language plpgsql security definer set search_path = '' as $$
declare v jsonb := (select valor from public.cfx_salud where clave = 'alertas'); h timestamptz := now(); desde timestamptz; cu jsonb := '[]';
        n int := 0; k int; t text;
begin
  if v is null or (v ->> 'desde') is null then perform public.cfx_salud_marca('alertas', jsonb_build_object('desde', h)); return 0; end if;
  desde := (v ->> 'desde')::timestamptz;
  if to_regprocedure('public.cfx_cuentas_app(text,text)') is not null then
    begin execute 'select coalesce(public.cfx_cuentas_app(''negocio'', ''''), ''[]''::jsonb)' into cu; exception when others then cu := '[]'; end;
    select count(*), min(coalesce(nullif(e ->> 'nombre', ''), e ->> 'email')) into k, t from jsonb_array_elements(cu) e
      where (e ->> 'creado')::timestamptz > desde and (e ->> 'creado')::timestamptz <= h;
    if k > 0 then perform public.cfx_al_cm('🆕 Negocio nuevo', coalesce(t, '') || case when k > 1 then ' y ' || (k - 1) || ' más' else '' end, 'negocio'); n := n + 1; end if;
  end if;
  select count(*), min(left(mensaje, 120)) into k, t from public.cfx_errores where creado > desde and creado <= h;
  if k > 0 then perform public.cfx_al_cm('🩺 ' || k || case when k = 1 then ' error nuevo' else ' errores nuevos' end, coalesce(t, ''), 'error'); n := n + 1; end if;
  perform public.cfx_salud_marca('alertas', jsonb_build_object('desde', h));
  return n;
end $$;
revoke all on function public.cfx_alertas_revisar() from public, anon, authenticated;
do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'cfx-alertas';
  perform cron.schedule('cfx-alertas', '*/15 * * * *', 'select public.cfx_alertas_revisar()');
exception when others then
  raise notice 'Alertas no programadas (%).', sqlerrm;
end $$;
-- ---------- Módulos enchufables (C19): se prenden y apagan desde el Centro de Mando → Mis aplicaciones → 🧩 Módulos ----------
-- Cada app dice qué módulos tiene con el gancho cfx_modulos_app() → text[] (si no lo tiene: ninguno). Por defecto quedan prendidos.
insert into public.cfx_config (clave, valor) values ('modulos', '{}') on conflict (clave) do nothing;

-- G195 🧩 CATÁLOGO = REGISTRO DE MÓDULOS (como una tienda de apps): cada módulo es una FICHA en cfx_modulos_registro y se configura en el
-- CM → Control → 🧩 Módulos (nada a mano en el código). Cada app registra sus fichas con cfx_modulo_registrar(jsonb) / cfx_modulos_fichas(...)
-- (insert … on conflict do nothing: lo que Josué editó NUNCA se pisa). Módulo nuevo (después de la migración) llega APAGADO, de pago y con el
-- precio general. precio null = general · prueba_dias null = general · premium = incluido en Premium · gratis_todos (+ gratis_hasta) = gratis
-- para todos (NUNCA precio 0) · en_packs = entra en el pack '*' · lanzamiento {"precio", "hasta", "primeros"} · precio_prox + precio_desde = 📅 programado.
create table if not exists public.cfx_modulos_registro (
  clave        text primary key check (clave ~ '^[a-z_]{2,30}$'),
  nombre       text not null default '',
  icono        text not null default '',
  detalle      text not null default '',
  orden        int not null default 100,
  prendido     boolean not null default false,
  precio       int check (precio is null or precio between 1 and 1000000),
  prueba_dias  int check (prueba_dias is null or prueba_dias between 0 and 30),
  premium      boolean not null default false,
  gratis_todos boolean not null default false,
  gratis_hasta timestamptz,
  en_packs     boolean not null default true,
  lanzamiento  jsonb,
  precio_prox  int check (precio_prox is null or precio_prox between 1 and 1000000),
  precio_desde date,
  precio_avisado timestamptz,
  recomendado  boolean not null default false,
  rubros       text[],
  creado       timestamptz not null default now(),
  editado      timestamptz
);
alter table public.cfx_modulos_registro enable row level security;
revoke all on public.cfx_modulos_registro from anon, authenticated;

-- Registra una ficha (si ya existe, no la toca). Sin nombre/detalle: los toma de la biblioteca cfx_modulos_catalogo().
-- Migración (la 1.ª vez en esta base): prendido como estaba (cfx_config 'modulos'), su precio de antes, y precio 0 → 🎁 gratis para todos.
create or replace function public.cfx_modulo_registrar(p jsonb) returns boolean
language plpgsql security definer set search_path = '' as $$
declare k text := lower(trim(coalesce(p ->> 'clave', ''))); c record; v jsonb; migrado boolean; pr int; nom text;
begin
  if k !~ '^[a-z_]{2,30}$' then raise exception 'Clave de módulo no válida: %', k; end if;
  if exists (select 1 from public.cfx_modulos_registro where clave = k) then return false; end if;
  v := coalesce((select valor from public.cfx_config where clave = 'modulos_venta'), '{}');
  migrado := coalesce(((select valor from public.cfx_config where clave = 'modulos_registro') ->> 'migrado')::boolean, false);
  begin execute 'select nombre, detalle from public.cfx_modulos_catalogo() where clave = $1' into c using k; exception when others then c := null; end;
  pr := case when (v #>> array['precios', k]) ~ '^\d+$' then (v #>> array['precios', k])::int end;
  nom := coalesce(nullif(trim(p ->> 'nombre'), ''), c.nombre, k);
  insert into public.cfx_modulos_registro (clave, nombre, icono, detalle, orden, prendido, precio, premium, gratis_todos, en_packs)
  values (k, nom, coalesce(nullif(p ->> 'icono', ''), case when nom ~ '^[^A-Za-z0-9ÁÉÍÓÚÑáéíóúñ]+ ' then split_part(nom, ' ', 1) else '' end),
          left(coalesce(nullif(trim(p ->> 'detalle'), ''), c.detalle, ''), 400), coalesce((p ->> 'orden')::int, 100),
          coalesce((p ->> 'prendido')::boolean, ((select valor from public.cfx_config where clave = 'modulos') ->> k)::boolean, not migrado),
          case when pr between 1 and 1000000 then pr end, coalesce((p ->> 'premium')::boolean, false),
          coalesce(pr = 0 and not migrado, false), coalesce((p ->> 'en_packs')::boolean, k <> 'otro_negocio'))
  on conflict (clave) do nothing;
  return true;
end $$;
-- Lo que llama cada app con su lista (en orden) y sus módulos 🌟 incluidos en Premium de fábrica. Deja marcada la migración.
create or replace function public.cfx_modulos_fichas(p_claves text[], p_premium text[] default '{}') returns int
language plpgsql security definer set search_path = '' as $$
declare k text; i int := 0; n int := 0;
begin
  foreach k in array coalesce(p_claves, '{}') loop
    i := i + 1;
    if public.cfx_modulo_registrar(jsonb_build_object('clave', k, 'orden', i * 10, 'premium', k = any(coalesce(p_premium, '{}')))) then n := n + 1; end if;
  end loop;
  insert into public.cfx_config (clave, valor) values ('modulos_registro', jsonb_build_object('migrado', true, 'desde', now()))
  on conflict (clave) do update set valor = jsonb_build_object('desde', now()) || public.cfx_config.valor || '{"migrado": true}';  -- 'desde' = la 1.ª vez
  return n;
end $$;
revoke all on function public.cfx_modulo_registrar(jsonb), public.cfx_modulos_fichas(text[], text[]) from public, anon, authenticated;

-- G195: los módulos de la app = las fichas del registro (en orden). Base sin registro todavía: el gancho viejo cfx_modulos_app().
create or replace function public.cfx_modulos_de_app() returns text[]
language plpgsql stable security definer set search_path = '' as $$
declare r text[];
begin
  if exists (select 1 from public.cfx_modulos_registro) then
    return array(select clave from public.cfx_modulos_registro order by orden, clave);
  end if;
  if to_regprocedure('public.cfx_modulos_app()') is null then return '{}'; end if;
  execute 'select public.cfx_modulos_app()' into r;
  return coalesce(r, '{}');
end $$;

create or replace function public.cfx_modulo(p_clave text) returns boolean
language plpgsql stable security definer set search_path = '' as $$
begin
  if exists (select 1 from public.cfx_modulos_registro) then  -- G195: prendido en el registro
    return coalesce((select prendido from public.cfx_modulos_registro where clave = p_clave), false)  -- y el interruptor viejo (cfx_config) también manda si dice apagado
      and coalesce(((select valor from public.cfx_config where clave = 'modulos') ->> p_clave)::boolean, true);
  end if;
  return p_clave = any(public.cfx_modulos_de_app())
    and coalesce(((select valor from public.cfx_config where clave = 'modulos') ->> p_clave)::boolean, true);
end $$;

-- Para la app (esconde lo apagado): {"chat": true, ...}. Un negocio (o su equipo) ve lo que tiene activo (G19: módulos de pago).
create or replace function public.cfx_modulos() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare n uuid := public.cfx_negocio_cuenta(auth.uid());
begin
  if n is not null and coalesce((public.cfx_venta() ->> 'activo')::boolean, false) then return public.cfx_modulos_de(n); end if;
  return coalesce((select jsonb_object_agg(k, public.cfx_modulo(k)) from unnest(public.cfx_modulos_de_app()) k), '{}');
end $$;

-- Para el Centro de Mando: con nombre y para qué sirve.
create or replace function public.cfx_modulos_admin() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return coalesce((select jsonb_agg(jsonb_build_object('clave', k, 'nombre', coalesce(r.nombre, c.nombre, k), 'detalle', coalesce(r.detalle, c.detalle, ''),
      'activo', public.cfx_modulo(k), 'precio', public.cfx_venta_precio(k), 'nota', case when to_regprocedure('public.cfx_modulo_nota(text)') is not null then public.cfx_modulo_nota(k) end,
      'negocios', (select count(*) from public.cfx_modulos_negocio m where m.modulo = k and m.hasta > now())) order by o)
    from unnest(public.cfx_modulos_de_app()) with ordinality u(k, o)
    left join public.cfx_modulos_registro r on r.clave = k
    left join public.cfx_modulos_catalogo() c on c.clave = k), '[]');
end $$;

create or replace function public.cfx_modulo_guardar(p_clave text, p_activo boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform public.super_check();
  if not coalesce(p_clave = any(public.cfx_modulos_de_app()), false) then raise exception 'Esta app no tiene ese módulo'; end if;
  insert into public.cfx_config (clave, valor) values ('modulos', jsonb_build_object(p_clave, coalesce(p_activo, true)))
  on conflict (clave) do update set valor = public.cfx_config.valor || excluded.valor;
  update public.cfx_modulos_registro set prendido = coalesce(p_activo, true), editado = now() where clave = p_clave;  -- G195
  perform public.cfx_anotar('módulo', p_clave || case when coalesce(p_activo, true) then ' prendido' else ' apagado' end);
  return public.cfx_modulos_admin();
end $$;

revoke all on function public.cfx_modulos_de_app(), public.cfx_modulo(text) from public, anon, authenticated;
revoke all on function public.cfx_modulos(), public.cfx_modulos_admin(), public.cfx_modulo_guardar(text, boolean) from public, anon;
grant execute on function public.cfx_modulos() to anon, authenticated;
grant execute on function public.cfx_modulos_admin(), public.cfx_modulo_guardar(text, boolean) to authenticated;
-- ---------- Módulos de pago por negocio (G19) ----------
-- Cada negocio compra (o prueba 7 días) los módulos que quiere, sea Free o Premium. Se venden sueltos o en packs
-- (Básico, Crecer, Completo). Si "Vender módulos" está apagado en esta app (Centro de Mando → Apps → 🧩), todo sigue como antes:
-- el módulo prendido sirve a todos. Precio 0 = incluido gratis para todos.
-- Gancho opcional de la app: cfx_negocio_cuenta(uuid) → el negocio de esa cuenta (dueño o su equipo); null = no es negocio.
--                            cfx_es_premium(uuid) → si el negocio tiene Premium (descuento en módulos).
create table if not exists public.cfx_modulos_negocio (
  negocio uuid not null,
  modulo  text not null check (modulo ~ '^[a-z_]{2,30}$'),
  hasta   timestamptz not null,
  origen  text not null default 'pago' check (origen in ('prueba', 'pago', 'regalo')),
  avisado timestamptz,
  creado  timestamptz not null default now(),
  primary key (negocio, modulo)
);
create index if not exists cfx_modulos_negocio_hasta_idx on public.cfx_modulos_negocio (hasta);
create table if not exists public.cfx_modulos_pruebas (
  negocio uuid not null,
  item    text not null,
  creado  timestamptz not null default now(),
  primary key (negocio, item)
);
-- G195 🧾 DERECHOS: cada módulo de cada negocio con su ORIGEN y su fecha (hasta = 'infinity' → para siempre, solo regalo).
-- Al vencer un regalo, oferta o prueba el módulo se apaga solo (los datos quedan). Con 🔁 renovación automática: precio_congelado y
-- 3 días de gracia si el cobro falla. Cada alta, cambio o quita queda en cfx_modulos_historial (quién, cuándo, por qué).
alter table public.cfx_modulos_negocio drop constraint if exists cfx_modulos_negocio_origen_check;
alter table public.cfx_modulos_negocio add constraint cfx_modulos_negocio_origen_check
  check (origen in ('prueba', 'pago', 'regalo', 'campana', 'cupon', 'transicion', 'referido'));
alter table public.cfx_modulos_negocio add column if not exists precio_congelado int;
alter table public.cfx_modulos_negocio add column if not exists renovacion_auto boolean not null default false;
alter table public.cfx_modulos_negocio add column if not exists nota text;
alter table public.cfx_modulos_negocio add column if not exists quien text;
alter table public.cfx_modulos_negocio add column if not exists aviso_falla timestamptz;
create table if not exists public.cfx_modulos_historial (
  id      bigserial primary key,
  negocio uuid not null,
  modulo  text not null,
  accion  text not null check (accion in ('alta', 'cambio', 'quita')),
  origen  text,
  hasta   timestamptz,
  antes   timestamptz,
  quien   text,
  motivo  text,
  creado  timestamptz not null default now()
);
create index if not exists cfx_modulos_historial_neg_idx on public.cfx_modulos_historial (negocio, creado desc);
alter table public.cfx_modulos_historial enable row level security;
revoke all on public.cfx_modulos_historial from anon, authenticated;
-- Quién y por qué (lo fija cada función con set_config('cfx.quien' / 'cfx.motivo', …, true); si no, la cuenta que llama o 'sistema').
create or replace function public.cfx_modulos_historial_t() returns trigger
language plpgsql security definer set search_path = '' as $$
declare q text; mo text;
begin
  if tg_op = 'UPDATE' and new.hasta is not distinct from old.hasta and new.origen is not distinct from old.origen then return new; end if;
  q := coalesce(nullif(current_setting('cfx.quien', true), ''), (select u.email from auth.users u where u.id = auth.uid()), 'sistema');
  mo := nullif(current_setting('cfx.motivo', true), '');
  if tg_op = 'DELETE' then
    insert into public.cfx_modulos_historial (negocio, modulo, accion, origen, hasta, antes, quien, motivo) values (old.negocio, old.modulo, 'quita', old.origen, null, old.hasta, left(q, 120), left(mo, 200));
    return old;
  end if;
  insert into public.cfx_modulos_historial (negocio, modulo, accion, origen, hasta, antes, quien, motivo)
  values (new.negocio, new.modulo, case when tg_op = 'INSERT' then 'alta' else 'cambio' end, new.origen, new.hasta, case when tg_op = 'UPDATE' then old.hasta end, left(q, 120), left(coalesce(mo, new.nota), 200));
  return new;
end $$;
drop trigger if exists cfx_modulos_historial_t on public.cfx_modulos_negocio;
create trigger cfx_modulos_historial_t after insert or update or delete on public.cfx_modulos_negocio for each row execute function public.cfx_modulos_historial_t();
revoke all on function public.cfx_modulos_historial_t() from public, anon, authenticated;
alter table public.cfx_modulos_negocio enable row level security;
alter table public.cfx_modulos_pruebas enable row level security;
revoke all on public.cfx_modulos_negocio, public.cfx_modulos_pruebas from anon, authenticated;

-- Precios en pesos al mes. Anual = 10 meses (2 de regalo). Premium paga 20 % menos en módulos y packs.
insert into public.cfx_config (clave, valor) values ('modulos_venta', jsonb_build_object(
  'activo', false, 'prueba_dias', 7, 'descuento_premium', 20, 'anual_meses', 10, 'precio', 990, 'precios', '{}'::jsonb, 'links', '{}'::jsonb,
  'packs', jsonb_build_object(
    'basico',   jsonb_build_object('nombre', '🌱 Básico',   'detalle', 'Para que vuelvan a comprarte', 'precio', 1990, 'modulos', jsonb_build_array('cupones', 'sellos', 'calificaciones')),
    'crecer',   jsonb_build_object('nombre', '🚀 Crecer',   'detalle', 'Vende más todos los días', 'precio', 2990, 'destacado', true,
                                   'modulos', jsonb_build_array('cupones', 'sellos', 'calificaciones', 'chat', 'carrito', 'redes', 'estadisticas')),
    'completo', jsonb_build_object('nombre', '💎 Completo', 'detalle', 'Todos los módulos, también los nuevos', 'precio', 3990, 'modulos', '*'))))
on conflict (clave) do nothing;

-- Nombre y para qué sirve cada módulo (lo usan el Centro de Mando y la pantalla 🧩 Módulos del negocio).
create or replace function public.cfx_modulos_catalogo() returns table (clave text, nombre text, detalle text)
language sql immutable as $$
  values ('chat', '💬 Chat', 'Conversa con tus clientes dentro de la app, con límites contra el spam.'),
         ('calificaciones', '⭐ Calificaciones', 'Tus clientes te califican y tú a ellos: más confianza para comprar.'),
         ('cupones', '🏷️ Cupones', 'Crea códigos de descuento para tus clientes.'),
         ('sellos', '🎟️ Tarjeta de sellos', 'Cada compra suma un sello; al completar la meta, premio.'),
         ('carrito', '🛒 Recordar carrito', 'Si un cliente deja productos en el carrito, al día siguiente le llega un aviso.'),
         ('analisis', '🔎 Para vender más', 'Cada noche: clientes en riesgo, productos quietos, stock que se acaba y grupos de clientes.'),
         ('estadisticas', '📈 Estadísticas', 'Ventas, productos que más dejan y gráficos en vivo.'),
         ('equipo', '🧑‍🍳 Mi equipo', 'Suma vendedores y bodega con su propia cuenta y permisos.'),
         ('campanas', '📣 Campañas automáticas', 'Mensajes automáticos a tus clientes: ofertas, cumpleaños y los que hace tiempo no vuelven.'),
         ('redes', '📲 Vender en redes', 'Pedir por WhatsApp, catálogo para Google e Instagram.'),
         ('webhooks', '🔗 Avisos a tu sistema', 'Cada pedido llega firmado a tu sistema o planilla (webhooks).'),
         ('medicion', '📊 Medir anuncios', 'Meta Pixel y Google Analytics en tu tienda: mide qué anuncio te trae ventas.'),
         ('dominio', '🌐 Dominio propio', 'Tu tienda en tu dirección (mitienda.cl) en vez del link de Despega Pyme.'),
         ('reservas', '📅 Reservas', 'Agenda en línea para tus clientes.'),
         ('recordatorios', '⏰ Recordatorios', 'Avisos automáticos antes de cada cita o vencimiento.'),
         -- G53: módulos de agenda (Barbería primero; sirven para cualquier app con reservas).
         ('antifalta', '💳 Anti-falta', 'Abono obligatorio y bloqueo automático para los clientes que reservan y no llegan.'),
         ('espera', '⏳ Lista de espera', 'Si no hay horas, el cliente se anota y le avisamos apenas se libere una.'),
         ('resenas', '⭐ Reseñas en Google', 'Al cliente feliz le pedimos su reseña en Google: más gente te encuentra.'),
         ('portafolio', '🖼️ Portafolio', 'Fotos de tus mejores trabajos en tu página de reservas.'),
         ('giftcards', '🎁 Gift cards', 'Vende tarjetas de regalo con código para canjear en tu negocio.'),
         ('membresia', '🔁 Membresía', 'Plan mensual para tus clientes (ej. 4 cortes al mes): plata segura cada mes.'),
         ('productos', '🛍️ Productos y stock', 'Vende productos en la caja y lleva su stock.'),
         ('agenda_redes', '🤖 Reservas por WhatsApp e Instagram', 'Link y respuestas listas para que reserven desde tus redes.'),
         -- G59: módulos de taller (BiciTaller primero; sirven para cualquier app con órdenes de trabajo).
         ('presupuesto', '✅ Presupuesto por link', 'El cliente aprueba o rechaza cada arreglo desde su celular: sin llamadas ni reclamos.'),
         ('aviso_lista', '🔔 Aviso "bici lista"', 'Al dejarla lista, el cliente recibe el aviso por WhatsApp con el total y el link; si no la retira, se lo recordamos.'),
         ('mantencion', '⏰ Recordatorio de mantención', 'Cada X meses le avisamos al cliente que le toca mantención: vuelve solo.'),
         ('stock', '📦 Repuestos y stock', 'Stock de repuestos que baja solo con cada orden y pedido a tu proveedor por WhatsApp con un toque.'),
         ('certificadas', '🏷️ Bicis usadas certificadas', 'Vende bicis usadas con informe de 50 puntos, fotos y garantía: se publican en tu página y te escriben por WhatsApp.'),
         ('tradein', '🔄 Parte de pago', 'Calculadora: cuánto ofrecer por la bici usada del cliente para que se lleve una nueva o un arreglo.'),
         ('pasaporte', '🪪 Pasaporte de la bici', 'Sticker QR para el cuadro: historial de mantenciones, dueño y aviso de robo. Quien la escanea sabe si es robada.'),
         ('domicilio', '🚐 Mecánico a domicilio', 'El cliente reserva con su dirección (+ recargo de visita); armas la ruta del día y le avisas “Voy en camino”.'),
         ('garantias', '🛡️ Garantías', 'Garantía del trabajo, repuestos o bici usada, con vencimiento: el cliente la ve en su link y la usa en 1 toque.'),
         ('plan_mant', '🔁 Plan de mantención', 'Tus clientes pagan al mes y tienen visitas incluidas y descuento: plata segura cada mes y vuelven siempre.'),
         -- G94: módulos de cobranza (Billetera primero).
         ('acuerdo', '📝 Acuerdo de pago firmado', 'Armas un plan de pago y el cliente lo acepta desde su link con su nombre: queda firmado, con fecha y calendario.'),
         ('contador', '🧮 Link para el contador', 'Un link de solo lectura con ventas, gastos y cobros del mes y su planilla: sin mandar pantallazos.'),
         ('escalonado', '📈 Cobranza escalonada', 'El mensaje de cobro sube de tono solo según los días de atraso: amable → neutral → firme, respetando la ley.'),
         ('gastos_fijos', '🔁 Gastos fijos automáticos', 'Arriendo, luz o sueldos se anotan solos cada mes en tu caja, el día que elijas.'),
         -- G94: módulos de estacionamientos (Estaciona primero).
         ('destacar', '⭐ Destacado en el mapa', 'Tus estacionamientos salen primero y resaltados en el mapa y la lista: más reservas.'),
         ('acceso', '🔑 Control de acceso con QR', 'Cada reserva trae su pase QR: lo escaneas al entrar y salir y ves si está vigente y su patente.'),
         ('descuentos', '🏷️ Descuento por estadía larga', 'Premia a quien reserva más tiempo: un % menos desde las horas, días o meses que elijas.'),
         ('ganancias', '📊 Ganancias y ocupación', 'Cuánto ganaste por mes, ocupación de cada lugar, mejores días y planilla para Excel.'),
         -- G96: módulos de tienda (Despega primero).
         ('suscripciones', '🔁 Compras recurrentes', 'Lo que tu cliente compra fijo (café, un corte, la mantención…) cada semana, mes o año: le avisamos antes, se crea solo y se cobra (también automático con tarjeta).'),
         ('proveedores', '📦 Stock mínimo y proveedores', 'Te avisa cuando un producto baja de su mínimo y arma el pedido a tu proveedor por WhatsApp con un toque.'),
         -- G96 b: 🏬 sucursales (Despega) y 📣 promos en la app de tus clientes (Despega, Barbería, BiciTaller).
         ('sucursales', '🏬 Sucursales y bodegas', 'Stock separado por local o bodega: vendes en la Caja desde cada sucursal y mueves mercadería entre ellas.'),
         ('promos', '📣 Promo destacada', 'Al abrir la app, tus clientes ven tu oferta en una tarjeta con foto y botón (además de tus ofertas de siempre). Ves cuántos la vieron y la tocaron.'),
         -- G101: 🛒 Mercado Libre (Despega).
         ('mercadolibre', '🛒 Mercado Libre', 'Une tus productos con tus publicaciones de Mercado Libre: vendes allá y se descuenta aquí; cambias el stock aquí y se actualiza allá.'),
         -- G102: 🚚 Courier Chilexpress (Despega).
         ('courier', '🚚 Courier Chilexpress', 'Cotiza el envío y saca la etiqueta de Chilexpress desde el pedido: el código de seguimiento le llega solo a tu cliente.'),
         -- G104: más módulos de cobranza (Billetera).
         ('cuentas_pagar', '📤 Cuentas por pagar', 'Lo que debes a tus proveedores con su vencimiento: te avisamos antes y al pagar queda como gasto en tu caja.'),
         ('cierre_caja', '💵 Caja: abrir y cerrar', 'Abres la caja con tu efectivo y al cerrar cuentas: ves al tiro si cuadra, sobra o falta. Luego la abres otra vez. Queda el historial.'),  -- G198 #20: caja universal (sql/caja.sql)
         ('aviso_vence', '🔔 Aviso de vencimiento automático', 'El día antes y el día que vence, a tu cliente le llega el aviso en su celular con su saldo y link para pagar. Solo, respetando la ley.'),
         -- G104: más módulos de estacionamientos (Estaciona).
         ('tarifas', '🌙 Tarifa fin de semana y noche', 'Cobra distinto el sábado, domingo y de noche: un % más (o menos) que se calcula solo al reservar.'),
         ('frecuentes', '🔁 Clientes frecuentes', 'Ve quién te arrienda más y prémialo solo: un % menos desde su reserva número N. Vuelven siempre.'),
         ('calendario', '📅 Cerrar fechas', 'Cierra días por vacaciones o uso propio: nadie puede reservar esas fechas y la ficha lo muestra.'),
         ('avisame', '🔔 Lista de espera', 'Si tu lugar está ocupado, la gente se anota y le avisamos apenas lo marques disponible: no pierdes al próximo cliente.'),
         -- G112 d: 🎬 Estudio de contenido (las 5 apps con negocios; mismo motor del Centro de Mando, sin IA de pago).
         ('estudio', '🎬 Estudio de contenido', 'Ideas para TikTok, Instagram y Facebook con gancho, guión, copy y hashtags listos para copiar. Arma tu semana y aprende de TUS métricas qué funciona.'),
         -- G164 b: 📱 equipos extra (no es un módulo de la app: se vende por cantidad, 'equipos_N'; núcleo sql/equipos.sql).
         -- G188: 🔀 otro negocio con el mismo correo (Barbería: barbería + spa). Plan y módulos se comparten; se vende aparte (no entra en el pack '*').
         ('otro_negocio', '🔀 Barbería + Spa', 'Abre tu spa (o tu barbería) con el mismo correo: tu Premium y TODOS tus módulos sirven para los dos, sin pagarlos dos veces.'),
         ('equipos', '📱 Equipos extra', 'Más celulares, tablets o computadores conectados a la vez con cada cuenta de tu negocio.')
$$;

-- G164 b · 📱 Equipos extra a la venta: el producto 'equipos_N' = N equipos más (1 a 20) para cada cuenta del negocio.
-- Precio por equipo al mes y si se vende: cfx_config 'equipos' (precio, venta; CM → Control → 📱 Equipos). No depende de "Vender módulos".
create or replace function public.cfx_equipos_n(p_item text) returns int
language sql immutable as $$ select case when p_item ~ '^equipos_([1-9]|1[0-9]|20)$' then substr(p_item, 9)::int end $$;
create or replace function public.cfx_equipos_precio() returns int
language sql stable security definer set search_path = '' as $$
  select greatest(0, least(1000000, coalesce(((select valor from public.cfx_config where clave = 'equipos') ->> 'precio')::int, 500)))
$$;
create or replace function public.cfx_equipos_venta_on() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(((select valor from public.cfx_config where clave = 'equipos') ->> 'venta')::boolean, true) and public.cfx_equipos_precio() > 0
$$;

create or replace function public.cfx_venta() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce((select valor from public.cfx_config where clave = 'modulos_venta'), '{}'::jsonb)
$$;
-- G195: precio de LISTA al mes de un módulo (sin descuentos): 📅 programado ya vigente > el suyo > el general. Base sin registro: como antes.
create or replace function public.cfx_modulo_lista(p_modulo text) returns int
language plpgsql stable security definer set search_path = '' as $$
declare r public.cfx_modulos_registro; v jsonb := public.cfx_venta();
begin
  select * into r from public.cfx_modulos_registro where clave = p_modulo;
  if r.clave is null then return coalesce((v #>> array['precios', p_modulo])::int, (v ->> 'precio')::int, 0); end if;
  return coalesce(case when r.precio_prox is not null and r.precio_desde <= (now() at time zone 'America/Santiago')::date then r.precio_prox end,
                  r.precio, nullif((v ->> 'precio')::int, 0), 990);
end $$;
-- G195: 🎁 gratis para todos (con fecha opcional). Nunca es "precio 0". Base sin registro: precio 0 como antes.
create or replace function public.cfx_modulo_gratis(p_modulo text) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare r public.cfx_modulos_registro;
begin
  select * into r from public.cfx_modulos_registro where clave = p_modulo;
  if r.clave is null then return coalesce((public.cfx_venta() #>> array['precios', p_modulo])::int = 0, false); end if;
  return r.gratis_todos and (r.gratis_hasta is null or r.gratis_hasta > now());
end $$;
-- Precio al mes de un módulo o pack (lista, sin descuentos).
create or replace function public.cfx_venta_precio(p_item text) returns int
language sql stable security definer set search_path = '' as $$
  select case when public.cfx_equipos_n(p_item) is not null then public.cfx_equipos_n(p_item) * public.cfx_equipos_precio()  -- G164 b
    else coalesce((v #>> array['packs', p_item, 'precio'])::int, public.cfx_modulo_lista(p_item)) end
  from (select public.cfx_venta() v) x
$$;
-- ¿Está prendida la venta de módulos en esta app? (si no, todo funciona como antes del G19)
create or replace function public.cfx_venta_on() returns boolean
language sql stable security definer set search_path = '' as $$ select coalesce((public.cfx_venta() ->> 'activo')::boolean, false) $$;
-- ¿Este módulo se vende aparte en esta app? (venta prendida y no es 🎁 gratis para todos)
create or replace function public.cfx_venta_activa(p_modulo text) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.cfx_venta_on() and p_modulo = any(public.cfx_modulos_de_app()) and not public.cfx_modulo_gratis(p_modulo) and public.cfx_venta_precio(p_modulo) > 0
$$;
-- G163 🧩 ¿El módulo FUNCIONA hoy en esta app? Gancho opcional de cada app: cfx_modulo_listo_app(clave) → null = funciona ·
-- texto = por qué todavía no (ej. falta que CodeFix active algo). Con nota: se ve DESHABILITADO con esa nota, no se vende ni se prueba;
-- lo que el negocio ya tiene activo sigue a la vista (🛡️ nada se oculta). Nunca lanza error (si el gancho falla, cuenta como que funciona).
create or replace function public.cfx_modulo_nota(p_modulo text) returns text
language plpgsql stable security definer set search_path = '' as $$
declare r text;
begin
  if to_regprocedure('public.cfx_modulo_listo_app(text)') is null then return null; end if;
  execute 'select public.cfx_modulo_listo_app($1)' into r using p_modulo;
  return nullif(trim(r), '');
exception when others then return null;
end $$;
-- Módulos que trae un pack ('*' = todos los de la app) o el módulo mismo.
create or replace function public.cfx_venta_modulos(p_item text) returns text[]
language plpgsql stable security definer set search_path = '' as $$
declare p jsonb := public.cfx_venta() #> array['packs', p_item];
begin
  if public.cfx_equipos_n(p_item) is not null then return case when public.cfx_equipos_venta_on() then array['equipos'] else '{}'::text[] end; end if;  -- G164 b
  if p is null then return case when p_item = any(public.cfx_modulos_de_app()) then array[p_item] else '{}'::text[] end; end if;
  if p ->> 'modulos' = '*' then  -- G188: otro negocio se compra aparte · G195: los que tienen "en packs" en su ficha
    if exists (select 1 from public.cfx_modulos_registro) then return array(select clave from public.cfx_modulos_registro where en_packs order by orden, clave); end if;
    return array_remove(public.cfx_modulos_de_app(), 'otro_negocio');
  end if;
  return array(select x from jsonb_array_elements_text(coalesce(p -> 'modulos', '[]')) x where x = any(public.cfx_modulos_de_app()));
end $$;
-- ¿Se puede pagar este producto? Módulo o pack con "Vender módulos" prendido, o 📱 equipos extra con su venta prendida (G164 b).
create or replace function public.cfx_venta_item_ok(p_item text) returns boolean
language sql stable security definer set search_path = '' as $$
  select case when public.cfx_equipos_n(p_item) is not null then public.cfx_equipos_venta_on() and cardinality(public.cfx_modulos_de_app()) > 0  -- CM: sin módulos
    else public.cfx_venta_on() and cardinality(public.cfx_venta_modulos(p_item)) > 0 end
$$;

-- G74 b · 🎁 Campaña de lanzamiento: {"modulos": [...], "meses": 3, "hasta": "AAAA-MM-DD"} en cfx_venta() -> 'campana'.
-- Activa hasta el día "hasta" incluido (hora de Chile): sin cron, se apaga sola al pasar la fecha.
-- Módulo o pack que NO se puede vender/probar ahora (null = se puede). Un pack se vende si al menos uno de sus módulos funciona.
create or replace function public.cfx_modulo_pronto(p_item text) returns text
language sql stable security definer set search_path = '' as $$
  select case when not exists (select 1 from unnest(public.cfx_venta_modulos(p_item)) k where public.cfx_modulo_nota(k) is null)
    then (select public.cfx_modulo_nota(k) from unnest(public.cfx_venta_modulos(p_item)) k limit 1) end
$$;
create or replace function public.cfx_campana() returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when public.cfx_venta_on() and jsonb_typeof(c) = 'object' and (c ->> 'hasta') ~ '^\d{4}-\d{2}-\d{2}$'
    and (c ->> 'hasta')::date >= (now() at time zone 'America/Santiago')::date and coalesce((c ->> 'meses')::int, 0) between 1 and 12
    and jsonb_typeof(c -> 'modulos') = 'array' and jsonb_array_length(c -> 'modulos') > 0 then c end
  from (select public.cfx_venta() -> 'campana' c) x
$$;
create or replace function public.cfx_negocio_cuenta(p_cuenta uuid) returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare n uuid;
begin
  if p_cuenta is null then return null; end if;
  if to_regprocedure('public.cfx_negocio_de_cuenta(uuid)') is not null then execute 'select public.cfx_negocio_de_cuenta($1)' into n using p_cuenta;
  elsif to_regprocedure('public.cfx_analisis_negocio(uuid)') is not null then execute 'select public.cfx_analisis_negocio($1)' into n using p_cuenta;
  else n := p_cuenta; end if;
  return n;
end $$;
-- G95: la cuenta del dueño de un negocio. Gancho opcional de la app: cfx_negocio_dueno_app(uuid) → uuid (Billetera: el negocio no es la cuenta).
create or replace function public.cfx_negocio_dueno(p_negocio uuid) returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare d uuid;
begin
  if p_negocio is null then return null; end if;
  if to_regprocedure('public.cfx_negocio_dueno_app(uuid)') is not null then execute 'select public.cfx_negocio_dueno_app($1)' into d using p_negocio; return d; end if;
  return p_negocio;
end $$;
create or replace function public.cfx_negocio_premium(p_negocio uuid) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare r boolean;
begin
  if p_negocio is null or to_regprocedure('public.cfx_es_premium(uuid)') is null then return false; end if;
  execute 'select public.cfx_es_premium($1)' into r using p_negocio;
  return coalesce(r, false);
end $$;
-- G53: ¿el plan del negocio ya trae este módulo? G195: ⭐ "Incluido en Premium" de la ficha (CM) y el negocio es Premium.
-- Gancho opcional de cada app (compatibilidad): cfx_modulo_plan_app(text, uuid) → boolean.
create or replace function public.cfx_modulo_plan(p_modulo text, p_negocio uuid) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare r boolean;
begin
  if p_negocio is null then return false; end if;
  if exists (select 1 from public.cfx_modulos_registro g where g.clave = p_modulo and g.premium) and public.cfx_negocio_premium(p_negocio) then return true; end if;
  if to_regprocedure('public.cfx_modulo_plan_app(text,uuid)') is null then return false; end if;
  execute 'select public.cfx_modulo_plan_app($1, $2)' into r using p_modulo, p_negocio;
  return coalesce(r, false);
end $$;

-- G195 · UNA sola regla de acceso: prendido y (venta apagada = como antes · 🎁 gratis para todos vigente · ⭐ incluido en Premium y el
-- negocio es Premium · derecho vigente: pago, prueba, regalo, campaña, cupón, transición o referido; con 🔁 renovación automática,
-- 3 días de gracia si el cobro falló).
create or replace function public.cfx_modulo_derecho(p_modulo text, p_negocio uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.cfx_modulos_negocio m where m.negocio = p_negocio and m.modulo = p_modulo
    and (m.hasta > now() or (m.renovacion_auto and m.hasta > now() - make_interval(days => greatest(0, least(10, coalesce((public.cfx_venta() ->> 'gracia_dias')::int, 3)))))))
$$;
create or replace function public.cfx_modulo_de(p_modulo text, p_negocio uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.cfx_modulo(p_modulo) and (not public.cfx_venta_activa(p_modulo)
    or public.cfx_modulo_derecho(p_modulo, p_negocio) or public.cfx_modulo_plan(p_modulo, p_negocio))
$$;
create or replace function public.cfx_modulo_mio(p_modulo text) returns boolean
language sql stable security definer set search_path = '' as $$ select public.cfx_modulo_de(p_modulo, public.cfx_negocio_cuenta(auth.uid())) $$;

-- Lo que puede usar cada negocio: {"chat": true, ...}. Para una tienda que ve un cliente.
create or replace function public.cfx_modulos_de(p_negocio uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce((select jsonb_object_agg(k, public.cfx_modulo_de(k, p_negocio)) from unnest(public.cfx_modulos_de_app()) k), '{}')
$$;

-- Activa (o alarga) los módulos de un item por N días; N <= 0 los quita. Devuelve hasta cuándo.
-- G198 #6 💎 ¿Este pack trae ⭐ Premium gratis? El de todos los módulos ('*') sí, salvo "premium": false en su config; otro pack solo con "premium": true.
create or replace function public.cfx_pack_premium(p_item text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((p ->> 'premium')::boolean, p ->> 'modulos' = '*', false) from (select public.cfx_venta() #> array['packs', p_item] p) x
$$;
revoke all on function public.cfx_pack_premium(text) from public, anon, authenticated;
create or replace function public.cfx_modulos_dar(p_negocio uuid, p_item text, p_dias int, p_origen text default 'pago') returns timestamptz
language plpgsql security definer set search_path = '' as $$
declare k text; h timestamptz; mx timestamptz;
begin
  if p_negocio is not null and public.cfx_equipos_n(p_item) is not null then  -- G164 b: 📱 N equipos más (núcleo sql/equipos.sql)
    return public.cfx_equipos_sumar(p_negocio, public.cfx_equipos_n(p_item), p_dias, p_origen);
  end if;
  if p_negocio is null or cardinality(public.cfx_venta_modulos(p_item)) = 0 then raise exception 'Módulo no válido'; end if;
  foreach k in array public.cfx_venta_modulos(p_item) loop
    if coalesce(p_dias, 0) <= 0 then delete from public.cfx_modulos_negocio where negocio = p_negocio and modulo = k; continue; end if;
    -- G195: 🔁 si tiene renovación automática viva de este producto, queda marcada (precio congelado + 3 días de gracia).
    insert into public.cfx_modulos_negocio as m (negocio, modulo, hasta, origen, renovacion_auto, precio_congelado)
    select p_negocio, k, case when p_dias >= 36500 then 'infinity'::timestamptz else now() + make_interval(days => p_dias) end, p_origen,
           s.id is not null, s.monto
    from (select 1) z left join lateral (select x.id, case when x.periodo = 'anual' then round(x.monto / greatest(1, least(12, coalesce((public.cfx_venta() ->> 'anual_meses')::int, 10))))::int else x.monto end monto
      from public.cfx_mp_subs x where x.cuenta = public.cfx_negocio_dueno(p_negocio) and x.estado = 'activa' and p_origen = 'pago' and x.producto is not null
        and k = any(public.cfx_venta_modulos(x.producto)) order by x.created_at desc limit 1) s on true
    on conflict (negocio, modulo) do update set hasta = case when p_dias >= 36500 then 'infinity'::timestamptz else greatest(m.hasta, now()) + make_interval(days => p_dias) end,
      origen = case when excluded.origen = 'prueba' then m.origen else excluded.origen end, avisado = null, aviso_falla = null,
      renovacion_auto = case when excluded.origen = 'pago' then excluded.renovacion_auto else m.renovacion_auto end,
      precio_congelado = case when excluded.origen = 'pago' then excluded.precio_congelado else m.precio_congelado end
    returning hasta into h;
    mx := greatest(mx, h);
  end loop;
  -- G198 #6 💎 El pack con TODOS los módulos (o con "premium": true) PAGADO trae ⭐ Premium gratis por los mismos días (gancho cfx_dar_premium de la app).
  if p_origen = 'pago' and coalesce(p_dias, 0) > 0 and public.cfx_pack_premium(p_item) and to_regprocedure('public.cfx_dar_premium(uuid,text,integer)') is not null then
    begin
      perform public.cfx_dar_premium(public.cfx_negocio_dueno(p_negocio), 'negocio', least(p_dias, 3660));
      perform public.cfx_anotar('premium', '💎 pack ' || p_item || ' → Premium ' || least(p_dias, 3660) || ' días · ' || p_negocio);
    exception when others then raise notice 'Pack con Premium: no se pudo dar Premium (%)', sqlerrm;
    end;
  end if;
  return mx;
end $$;


-- ¿Este negocio puede activar gratis este módulo con la campaña? (una vez por módulo)
create or replace function public.cfx_campana_puede(p_modulo text, p_negocio uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select p_negocio is not null and public.cfx_campana() is not null and public.cfx_campana() -> 'modulos' ? p_modulo
    and public.cfx_modulo(p_modulo) and public.cfx_venta_activa(p_modulo) and not public.cfx_modulo_plan(p_modulo, p_negocio)
    and not exists (select 1 from public.cfx_modulos_pruebas p where p.negocio = p_negocio and p.item = 'campana:' || p_modulo)
$$;

-- Pantalla 🧩 Módulos del negocio (G195): ✅ Incluidos · 🧩 Tuyos (hasta cuándo y por qué) · 🛒 Disponibles. Precio = el de ESTE negocio
-- (cfx_modulo_precio_neg: lanzamiento, Premium, oferta o cantidad), ⭐ Más vendido y Recomendado para ti.
create or replace function public.cfx_modulos_tienda() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v jsonb := public.cfx_venta(); n uuid := public.cfx_negocio_cuenta(auth.uid()); dn uuid; pre boolean; d int; am int; top text[]; rub text;
begin
  if n is null then raise exception 'Solo para negocios'; end if;
  dn := public.cfx_negocio_dueno(n);
  pre := public.cfx_negocio_premium(n);
  d := case when pre then greatest(0, least(90, coalesce((v ->> 'descuento_premium')::int, 0))) else 0 end;
  am := greatest(1, least(12, coalesce((v ->> 'anual_meses')::int, 10)));
  top := array(select m.modulo from public.cfx_modulos_negocio m where m.origen = 'pago' and m.hasta > now() and m.modulo = any(public.cfx_modulos_de_app())
               group by m.modulo order by count(*) desc limit 3);
  if to_regprocedure('public.cfx_negocio_rubro_app(uuid)') is not null then
    begin execute 'select public.cfx_negocio_rubro_app($1)' into rub using n; exception when others then rub := null; end;
  end if;
  return jsonb_build_object('activo', coalesce((v ->> 'activo')::boolean, false), 'premium', pre, 'descuento', d, 'anual_meses', am,
    'descuento_pro', case when pre then 0 else greatest(0, least(90, coalesce((v ->> 'descuento_premium')::int, 0))) end,
    'prueba_dias', coalesce((v ->> 'prueba_dias')::int, 7), 'dueno', dn = auth.uid(),
    'campana', (select jsonb_build_object('meses', (c ->> 'meses')::int, 'hasta', c ->> 'hasta') from (select public.cfx_campana() c) x where c is not null),
    'prueba_pack', exists (select 1 from public.cfx_modulos_pruebas p where p.negocio = n and p.item like 'pack:%') or public.cfx_prueba_usada(dn, 'pack'),  -- G95: por correo
    'cantidad', case when jsonb_typeof(v -> 'cantidad') = 'array' then v -> 'cantidad' else '[]' end,
    'cupones', exists (select 1 from public.cfx_modulos_cupones c where c.activo and (c.hasta is null or c.hasta >= public.cfx_modulos_hoy())),
    'retener', coalesce((v ->> 'retener_meses')::int, 0) > 0,
    'ofertas', coalesce((select jsonb_agg(jsonb_build_object('nombre', o.nombre, 'tipo', o.tipo, 'valor', o.valor, 'hasta', o.hasta, 'items', o.items) order by o.hasta)
      from public.cfx_modulos_ofertas o where o.activo and public.cfx_modulos_hoy() between o.desde and o.hasta and public.cfx_modulo_segmento_ok(o.segmento, o.nuevos_dias, o.negocios, n)), '[]'),
    'modulos', coalesce((select jsonb_agg(jsonb_build_object('clave', k, 'nombre', coalesce(r.nombre, c.nombre, k), 'detalle', coalesce(r.detalle, c.detalle, ''), 'icono', r.icono,
        'precio', (q.pn ->> 'precio')::int, 'lista', (q.pn ->> 'lista')::int, 'base', (q.pn ->> 'base')::int, 'oferta', q.pn -> 'oferta', 'cantidad_pct', q.pn -> 'cantidad',
        'lanzamiento', q.pn -> 'lanzamiento', 'vende', q.vende, 'activo', q.activo, 'plan', q.plan, 'con_premium', coalesce(r.premium, false),
        'hasta', m.hasta, 'siempre', m.hasta = 'infinity'::timestamptz, 'origen', m.origen, 'renovacion', coalesce(m.renovacion_auto, false), 'congelado', m.precio_congelado,
        'por_que', m.nota, 'gracia', m.hasta <= now() and q.derecho,
        'grupo', case when not q.vende or q.plan then 'incluido' when q.derecho then 'tuyo' else 'disponible' end,
        'regalo', public.cfx_campana_puede(k, n) or q.om is not null,
        'regalo_meses', coalesce((q.om ->> 'meses')::int, case when public.cfx_campana_puede(k, n) then (public.cfx_campana() ->> 'meses')::int end),
        'regalo_hasta', coalesce(q.om ->> 'hasta', case when public.cfx_campana_puede(k, n) then public.cfx_campana() ->> 'hasta' end),
        'prueba_usada', exists (select 1 from public.cfx_modulos_pruebas p where p.negocio = n and p.item = k) or public.cfx_prueba_usada(dn, k),
        'prueba_dias', coalesce(r.prueba_dias, (v ->> 'prueba_dias')::int, 7),
        'top', k = any(top), 'recomendado', not q.activo and (coalesce(r.recomendado, false) or (rub is not null and lower(rub) = any(coalesce(r.rubros, '{}')))
          or (m.hasta is not null and m.hasta <= now())),
        'nuevo', r.creado > now() - interval '30 days' and r.creado > coalesce((select (g.valor ->> 'desde')::timestamptz from public.cfx_config g where g.clave = 'modulos_registro'), now()) + interval '1 minute',
        'links', v #> array['links', k], 'nota', public.cfx_modulo_nota(k)) order by u.o)
      from unnest(public.cfx_modulos_de_app()) with ordinality u(k, o)
      left join public.cfx_modulos_registro r on r.clave = k
      left join public.cfx_modulos_catalogo() c on c.clave = k
      left join public.cfx_modulos_negocio m on m.negocio = n and m.modulo = k
      cross join lateral (select public.cfx_modulo_precio_neg(k, n, null) pn, public.cfx_venta_activa(k) vende, public.cfx_modulo_de(k, n) activo,
                                 public.cfx_modulo_plan(k, n) plan, public.cfx_modulo_derecho(k, n) derecho, public.cfx_modulo_oferta_meses(k, n) om) q
      where public.cfx_modulo(k)), '[]'),
    'packs', coalesce((select jsonb_agg(jsonb_build_object('clave', p.key, 'nombre', p.value ->> 'nombre', 'detalle', coalesce(p.value ->> 'detalle', ''),
        'destacado', coalesce((p.value ->> 'destacado')::boolean, false), 'modulos', to_jsonb(public.cfx_venta_modulos(p.key)),
        'precio', (public.cfx_modulo_precio_neg(p.key, n, null) ->> 'precio')::int, 'lista', coalesce((p.value ->> 'precio')::int, 0), 'oferta', public.cfx_modulo_precio_neg(p.key, n, null) -> 'oferta',
        'suelto', (select coalesce(sum(public.cfx_venta_precio(x)), 0) from unnest(public.cfx_venta_modulos(p.key)) x),
        'links', v #> array['links', p.key], 'nota', public.cfx_modulo_pronto(p.key), 'premium', public.cfx_pack_premium(p.key),  -- G198 #6 💎 trae ⭐ Premium
        'pronto', (select coalesce(jsonb_agg(x), '[]') from unnest(public.cfx_venta_modulos(p.key)) x where public.cfx_modulo_nota(x) is not null)) order by coalesce((p.value ->> 'precio')::int, 0))
      from jsonb_each(coalesce(v -> 'packs', '{}')) p where cardinality(public.cfx_venta_modulos(p.key)) > 0), '[]'));
end $$;

-- Probar gratis: cada módulo una vez, y un solo pack por negocio. Solo el dueño. G95: también una vez por CORREO (cfx_pruebas_usadas, no se borra).
-- prueba_dias = 0 → sin prueba gratis.
create or replace function public.cfx_modulo_probar(p_item text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v jsonb := public.cfx_venta(); n uuid := public.cfx_negocio_cuenta(auth.uid()); pack boolean := (public.cfx_venta() #> array['packs', p_item]) is not null;
        dias int := least(30, coalesce((v ->> 'prueba_dias')::int, 7)); h timestamptz;
begin
  if n is null or public.cfx_negocio_dueno(n) is distinct from auth.uid() then raise exception 'Solo el dueño del negocio'; end if;
  if dias <= 0 then raise exception 'La prueba gratis no está disponible ahora'; end if;
  if public.cfx_equipos_n(p_item) is not null then raise exception 'Los equipos extra no tienen prueba gratis'; end if;  -- G164 b
  if not coalesce((v ->> 'activo')::boolean, false) or cardinality(public.cfx_venta_modulos(p_item)) = 0 then raise exception 'Módulo no válido'; end if;
  if pack and exists (select 1 from public.cfx_modulos_pruebas where negocio = n and item like 'pack:%') then raise exception 'Ya usaste la prueba gratis de un pack'; end if;
  if not pack and exists (select 1 from public.cfx_modulos_pruebas where negocio = n and item = p_item) then raise exception 'Ya usaste la prueba gratis de este módulo'; end if;
  if public.cfx_prueba_usada(auth.uid(), case when pack then 'pack' else p_item end) then
    raise exception '%', case when pack then 'Ya usaste la prueba gratis de un pack con este correo' else 'Ya usaste la prueba gratis de este módulo con este correo' end; end if;
  if not pack and public.cfx_modulo_de(p_item, n) then raise exception 'Ya tienes este módulo activo'; end if;
  if public.cfx_modulo_pronto(p_item) is not null then raise exception '🔜 Todavía no disponible: %', public.cfx_modulo_pronto(p_item); end if;  -- G163
  if not pack then dias := least(30, coalesce((select r.prueba_dias from public.cfx_modulos_registro r where r.clave = p_item), dias)); end if;  -- G195: días de la ficha
  if dias <= 0 then raise exception 'Este módulo no tiene prueba gratis'; end if;
  perform set_config('cfx.motivo', '🎁 prueba gratis ' || dias || ' días', true);
  insert into public.cfx_modulos_pruebas (negocio, item) values (n, case when pack then 'pack:' || p_item else p_item end);
  perform public.cfx_prueba_marcar(auth.uid(), case when pack then 'pack' else p_item end);
  -- La prueba no alarga lo que ya está pagado: solo prende lo que no tiene.
  insert into public.cfx_modulos_negocio as m (negocio, modulo, hasta, origen)
  select n, k, now() + make_interval(days => dias), 'prueba' from unnest(public.cfx_venta_modulos(p_item)) k where public.cfx_modulo_nota(k) is null
  on conflict (negocio, modulo) do update set hasta = greatest(m.hasta, excluded.hasta), origen = case when m.hasta > now() then m.origen else 'prueba' end, avisado = null;
  select max(hasta) into h from public.cfx_modulos_negocio where negocio = n and modulo = any(public.cfx_venta_modulos(p_item));
  perform public.cfx_anotar('módulo', 'prueba ' || p_item || ' · ' || n);
  return jsonb_build_object('ok', true, 'hasta', h);
end $$;

-- G74 b: el dueño toca 🎁 Activar → queda al tiro con el módulo N meses. Una vez por módulo y negocio.
-- G195: también las 📢 ofertas de meses gratis del CM (por segmento). Origen 'campana', con fecha: al vencer se apaga (los datos quedan).
create or replace function public.cfx_modulo_campana(p_modulo text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n uuid := public.cfx_negocio_cuenta(auth.uid()); c jsonb := public.cfx_campana(); o jsonb; h timestamptz; mes int; marca text; nom text;
begin
  if n is null or public.cfx_negocio_dueno(n) is distinct from auth.uid() then raise exception 'Solo el dueño del negocio'; end if;
  if public.cfx_modulo_nota(p_modulo) is not null then raise exception '🔜 Todavía no disponible: %', public.cfx_modulo_nota(p_modulo); end if;  -- G163
  if public.cfx_campana_puede(p_modulo, n) then mes := (c ->> 'meses')::int; marca := 'campana:' || p_modulo; nom := 'campaña';
  else
    o := public.cfx_modulo_oferta_meses(p_modulo, n);
    if o is null then
      raise exception '%', case when exists (select 1 from public.cfx_modulos_pruebas p where p.negocio = n and (p.item = 'campana:' || p_modulo or p.item like 'oferta:%:' || p_modulo))
        then 'Ya activaste este regalo' when c is null then 'La campaña ya terminó' else 'Este módulo no está en la campaña' end;
    end if;
    mes := (o ->> 'meses')::int; marca := 'oferta:' || (o ->> 'id') || ':' || p_modulo; nom := coalesce(nullif(o ->> 'nombre', ''), 'oferta');
  end if;
  perform set_config('cfx.motivo', '📢 ' || nom || ': ' || mes || ' mes(es) gratis', true);
  insert into public.cfx_modulos_pruebas (negocio, item) values (n, marca);
  insert into public.cfx_modulos_negocio as m (negocio, modulo, hasta, origen, nota)
  values (n, p_modulo, now() + make_interval(months => mes), 'campana', left('📢 ' || nom, 200))
  on conflict (negocio, modulo) do update set hasta = greatest(m.hasta, now()) + make_interval(months => mes),
    origen = case when m.hasta > now() and m.origen = 'pago' then 'pago' else 'campana' end, nota = excluded.nota, avisado = null
  returning hasta into h;
  perform public.cfx_anotar('módulo', nom || ' ' || p_modulo || ' · ' || n);
  return jsonb_build_object('ok', true, 'hasta', h);
end $$;

-- G195 🔔 Avisos (cron diario): vence en 3 días (pago/prueba) o 7 días (regalo, campaña, cupón, transición, referido) · 💳 cobro automático
-- falló (3 días de gracia antes de apagarse) · 📅 precio programado: avisa N días antes a quien paga a mano y lo aplica el día que parte.
create or replace function public.cfx_modulos_avisar() returns int
language plpgsql security definer set search_path = '' as $$
declare r record; q record; c int := 0; g int := greatest(0, least(10, coalesce((public.cfx_venta() ->> 'gracia_dias')::int, 3)));
        ad int := greatest(1, least(60, coalesce((public.cfx_venta() ->> 'aviso_precio_dias')::int, 7)));
begin
  for r in select m.negocio, min(m.hasta) hasta, bool_and(m.origen in ('pago', 'prueba')) pagados,
                  string_agg(coalesce(k.nombre, m.modulo), ', ' order by m.modulo) nombres
           from public.cfx_modulos_negocio m left join public.cfx_modulos_registro k on k.clave = m.modulo
           where m.avisado is null and not m.renovacion_auto and m.hasta <> 'infinity'::timestamptz and m.modulo <> 'equipos'
             and m.hasta between now() and now() + case when m.origen in ('pago', 'prueba') then interval '3 days' else interval '7 days' end
           group by m.negocio limit 500 loop
    begin
      perform public.cfx_avisar(r.negocio, case when r.pagados then '🧩 Tus módulos vencen pronto' else '🎁 Tu regalo de módulos termina pronto' end, left(r.nombres, 120) || ' · ' ||
        case when r.pagados then 'vence el ' else 'termina el ' end || to_char(r.hasta at time zone 'America/Santiago', 'DD/MM') ||
        '. Después se apaga (tus datos quedan). Renuévalo en 🧩 Módulos y no pierdes nada.');
    exception when foreign_key_violation then null;  -- G197: cuenta borrada → sin aviso (antes caía la tarea entera y nadie recibía el suyo)
    end;
    update public.cfx_modulos_negocio set avisado = now() where negocio = r.negocio and avisado is null and not renovacion_auto and hasta <> 'infinity'::timestamptz
      and hasta between now() and now() + case when origen in ('pago', 'prueba') then interval '3 days' else interval '7 days' end;
    c := c + 1;
  end loop;
  for r in select m.negocio, string_agg(coalesce(k.nombre, m.modulo), ', ' order by m.modulo) nombres
           from public.cfx_modulos_negocio m left join public.cfx_modulos_registro k on k.clave = m.modulo
           where m.renovacion_auto and m.aviso_falla is null and m.hasta < now() and m.hasta > now() - make_interval(days => g)
           group by m.negocio limit 500 loop
    begin
      perform public.cfx_avisar(r.negocio, '⚠️ No pudimos cobrar tu renovación', left(r.nombres, 120) || ': revisa tu tarjeta en Mercado Pago. Tienes ' || g ||
        ' días antes de que se apague (tus datos quedan).');
    exception when foreign_key_violation then null;
    end;
    update public.cfx_modulos_negocio set aviso_falla = now() where negocio = r.negocio and renovacion_auto and aviso_falla is null and hasta < now();
    c := c + 1;
  end loop;
  for r in select g2.clave, g2.nombre, g2.precio_prox, g2.precio_desde from public.cfx_modulos_registro g2
           where g2.precio_prox is not null and g2.precio_avisado is null and g2.precio_desde - ad <= public.cfx_modulos_hoy() loop
    for q in select m.negocio from public.cfx_modulos_negocio m where m.modulo = r.clave and m.origen = 'pago' and m.hasta > now() and not m.renovacion_auto loop
      begin
        perform public.cfx_avisar(q.negocio, '📅 Cambia el precio de ' || r.nombre, 'Desde el ' || to_char(r.precio_desde, 'DD/MM') || ' cuesta $' || r.precio_prox ||
          ' al mes. Con 🔁 renovación automática conservas tu precio actual.');
      exception when foreign_key_violation then null;
      end;
    end loop;
    update public.cfx_modulos_registro set precio_avisado = now() where clave = r.clave;
    c := c + 1;
  end loop;
  update public.cfx_modulos_registro set precio = precio_prox, precio_prox = null, precio_desde = null, precio_avisado = null, editado = now()
  where precio_prox is not null and precio_desde <= public.cfx_modulos_hoy();
  return c;
end $$;

-- Al borrar un negocio (lo llama la app): sus módulos y sus pruebas.
create or replace function public.cfx_modulos_borrar(p_negocio uuid) returns void
language sql security definer set search_path = '' as $$
  delete from public.cfx_modulos_negocio where negocio = p_negocio;
  delete from public.cfx_modulos_pruebas where negocio = p_negocio;
$$;

-- ---------- Centro de Mando ----------
create or replace function public.cfx_venta_admin() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return jsonb_build_object('config', public.cfx_venta(), 'app', to_jsonb(public.cfx_modulos_de_app()),
    'catalogo', (select coalesce(jsonb_agg(jsonb_build_object('clave', k, 'nombre', coalesce(r.nombre, c.nombre, k)) order by o), '[]') from unnest(public.cfx_modulos_de_app()) with ordinality u(k, o)
      left join public.cfx_modulos_registro r on r.clave = k left join public.cfx_modulos_catalogo() c on c.clave = k),
    'activos', (select count(distinct negocio) from public.cfx_modulos_negocio where hasta > now() and origen = 'pago'),
    'pruebas', (select count(distinct negocio) from public.cfx_modulos_negocio where hasta > now() and origen = 'prueba'),
    'campana_on', public.cfx_campana() is not null,
    'campana_usos', (select count(distinct negocio) from public.cfx_modulos_pruebas where item like 'campana:%'),
    'negocios', coalesce((select jsonb_agg(x order by x.hasta) from (
      select m.negocio, coalesce((select u.email from auth.users u where u.id = m.negocio), '') email, min(m.hasta) hasta,
        jsonb_agg(jsonb_build_object('modulo', m.modulo, 'hasta', m.hasta, 'origen', m.origen) order by m.modulo) modulos
      from public.cfx_modulos_negocio m where m.hasta > now() - interval '30 days' group by m.negocio limit 300) x), '[]'));
end $$;

create or replace function public.cfx_venta_guardar(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v jsonb := public.cfx_venta(); l record; u record;
begin
  perform public.super_check();
  if jsonb_typeof(p) <> 'object' then raise exception 'Datos no válidos'; end if;
  v := v || jsonb_strip_nulls(p - 'packs' - 'precios' - 'links' - 'campana')
         || jsonb_build_object('precios', coalesce(p -> 'precios', v -> 'precios', '{}'),   -- llegan completos desde el CM
                               'links', coalesce(p -> 'links', v -> 'links', '{}'),
                               'packs', coalesce(p -> 'packs', v -> 'packs', '{}'));
  if p ? 'campana' then  -- G74 b: null o {} = terminar la campaña ahora
    if coalesce((p #>> '{campana,fin}')::boolean, false) then  -- ⏹️ Terminar hoy: la fecha pasa a ayer (queda el historial)
      if jsonb_typeof(v -> 'campana') = 'object' then
        v := jsonb_set(v, '{campana,hasta}', to_jsonb(to_char((now() at time zone 'America/Santiago')::date - 1, 'YYYY-MM-DD')));
      end if;
    else v := v - 'campana'; end if;
    if jsonb_typeof(p -> 'campana') = 'object' and p -> 'campana' <> '{}'::jsonb and not (p -> 'campana' ? 'fin') then
      if coalesce(p #>> '{campana,meses}', '') !~ '^\d{1,2}$' or (p #>> '{campana,meses}')::int not between 1 and 12 then raise exception 'Meses de regalo: de 1 a 12'; end if;
      if coalesce(p #>> '{campana,hasta}', '') !~ '^\d{4}-\d{2}-\d{2}$' then raise exception 'Elige la fecha de término'; end if;
      if (p #>> '{campana,hasta}')::date < (now() at time zone 'America/Santiago')::date or (p #>> '{campana,hasta}')::date > (now() at time zone 'America/Santiago')::date + 366 then
        raise exception 'La fecha de término va de hoy a un año más'; end if;
      if jsonb_typeof(p #> '{campana,modulos}') <> 'array' or not exists (select 1 from jsonb_array_elements_text(p #> '{campana,modulos}') x where x = any(public.cfx_modulos_de_app())) then
        raise exception 'Elige al menos un módulo'; end if;
      v := v || jsonb_build_object('campana', jsonb_build_object('meses', (p #>> '{campana,meses}')::int, 'hasta', p #>> '{campana,hasta}',
        'modulos', (select jsonb_agg(distinct x) from jsonb_array_elements_text(p #> '{campana,modulos}') x where x = any(public.cfx_modulos_de_app()))));
    end if;
  end if;
  -- G195: cantidad [{n, pct}], retener_meses (0-3), referido_dias (0-365), transicion_meses (0-12), aviso_precio_dias (1-60), gracia_dias (0-10).
  if v ? 'cantidad' and (jsonb_typeof(v -> 'cantidad') <> 'array' or exists (select 1 from jsonb_array_elements(v -> 'cantidad') t
      where coalesce(t ->> 'n', '') !~ '^\d{1,2}$' or coalesce(t ->> 'pct', '') !~ '^\d{1,2}$' or (t ->> 'n')::int < 2 or (t ->> 'pct')::int > 90)) then
    raise exception 'Descuento por cantidad: desde 2 módulos y hasta 90 %%'; end if;
  if coalesce((v ->> 'retener_meses')::numeric, 0) not between 0 and 3 or coalesce((v ->> 'referido_dias')::numeric, 30) not between 0 and 365
     or coalesce((v ->> 'transicion_meses')::numeric, 3) not between 0 and 12 or coalesce((v ->> 'aviso_precio_dias')::numeric, 7) not between 1 and 60
     or coalesce((v ->> 'gracia_dias')::numeric, 3) not between 0 and 10 then
    raise exception 'Revisa: oferta para quedarse 0-3 meses, referidos 0-365 días, transición 0-12 meses, aviso de precio 1-60 días, gracia 0-10 días';
  end if;
  if coalesce((v ->> 'precio')::numeric, 990) < 1 then raise exception 'El precio general nunca es 0 (para regalar usa 🎁 Gratis para todos en la ficha)'; end if;
  if coalesce((v ->> 'precio')::numeric, 0) not between 0 and 1000000 or coalesce((v ->> 'descuento_premium')::numeric, 0) not between 0 and 90
     or coalesce((v ->> 'prueba_dias')::numeric, 7) not between 0 and 30 or coalesce((v ->> 'anual_meses')::numeric, 10) not between 1 and 12 then
    raise exception 'Revisa los números: precio de 0 a 1.000.000, descuento de 0 a 90 %%, prueba de 0 a 30 días, anual de 1 a 12 meses';
  end if;
  for l in select key, value from jsonb_each(coalesce(v -> 'precios', '{}')) loop
    if jsonb_typeof(l.value) <> 'number' or l.value::numeric not between 0 and 1000000 then raise exception 'Precio no válido: %', l.key; end if;
  end loop;
  for l in select key, value from jsonb_each(coalesce(v -> 'links', '{}')) loop
    for u in select key, value from jsonb_each_text(case when jsonb_typeof(l.value) = 'object' then l.value else '{}' end) loop
      if coalesce(u.value, '') <> '' and u.value !~ '^https://[^ ]+$' then raise exception 'El link de % debe empezar con https://', l.key; end if;
    end loop;
  end loop;
  update public.cfx_config set valor = v where clave = 'modulos_venta';
  perform public.cfx_anotar('módulos', 'venta ' || case when coalesce((v ->> 'activo')::boolean, false) then 'prendida' else 'apagada' end);
  return public.cfx_venta_admin();
end $$;

-- Regalar o quitar (p_dias = 0) un módulo o pack a un negocio por su correo.
create or replace function public.cfx_modulo_regalar(p_email text, p_item text, p_dias int) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare u uuid; n uuid; h timestamptz;
begin
  perform public.super_check();
  select id into u from auth.users where lower(email) = lower(trim(coalesce(p_email, '')));
  if u is null then raise exception 'No hay una cuenta con ese correo en esta app'; end if;
  n := public.cfx_negocio_cuenta(u);
  if n is null then raise exception 'Esa cuenta no es un negocio'; end if;
  if coalesce(p_dias, 0) not between 0 and 3660 then raise exception 'De 0 a 3660 días'; end if;
  perform set_config('cfx.motivo', case when coalesce(p_dias, 0) = 0 then 'quitado en el CM' else '🎁 regalo del CM' end, true);
  h := public.cfx_modulos_dar(n, p_item, p_dias, 'regalo');
  if h is not null then perform public.cfx_avisar(n, '🎁 Te regalamos un módulo', coalesce((select c.nombre from public.cfx_modulos_registro c where c.clave = p_item), public.cfx_venta() #>> array['packs', p_item, 'nombre'], p_item) ||
    ' activo hasta el ' || to_char(h at time zone 'America/Santiago', 'DD/MM/YYYY') || '.'); end if;
  perform public.cfx_anotar('módulo', case when h is null then 'quitó ' else 'regaló ' || p_dias || ' días de ' end || p_item || ' a ' || lower(trim(p_email)));
  return public.cfx_venta_admin();
end $$;

revoke all on function public.cfx_modulos_catalogo(), public.cfx_venta(), public.cfx_venta_on(), public.cfx_venta_precio(text), public.cfx_venta_activa(text), public.cfx_venta_modulos(text), public.cfx_modulo_nota(text), public.cfx_modulo_pronto(text),
  public.cfx_equipos_n(text), public.cfx_equipos_precio(), public.cfx_equipos_venta_on(), public.cfx_venta_item_ok(text),
  public.cfx_negocio_cuenta(uuid), public.cfx_negocio_dueno(uuid), public.cfx_negocio_premium(uuid), public.cfx_modulo_plan(text, uuid), public.cfx_modulo_de(text, uuid), public.cfx_modulo_mio(text),
  public.cfx_modulos_dar(uuid, text, int, text), public.cfx_modulos_avisar(), public.cfx_modulos_borrar(uuid), public.cfx_modulo_lista(text), public.cfx_modulo_gratis(text), public.cfx_modulo_derecho(text, uuid),
  public.cfx_campana(), public.cfx_campana_puede(text, uuid) from public, anon, authenticated;
revoke all on function public.cfx_modulos_de(uuid), public.cfx_modulos_tienda(), public.cfx_modulo_probar(text), public.cfx_modulo_campana(text), public.cfx_venta_admin(),
  public.cfx_venta_guardar(jsonb), public.cfx_modulo_regalar(text, text, int) from public, anon;
grant execute on function public.cfx_modulos_de(uuid) to anon, authenticated;
grant execute on function public.cfx_modulos_tienda(), public.cfx_modulo_probar(text), public.cfx_modulo_campana(text), public.cfx_venta_admin(), public.cfx_venta_guardar(jsonb),
  public.cfx_modulo_regalar(text, text, int) to authenticated;
do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'cfx-modulos';
  perform cron.schedule('cfx-modulos', '17 13 * * *', 'select public.cfx_modulos_avisar()');
exception when others then
  raise notice 'Aviso de módulos por vencer no programado (%).', sqlerrm;
end $$;
-- ---------- G195 🧩 MÓDULOS COMERCIALES: oferta (cupones, ofertas por segmento, cantidad, lanzamiento, precio programado), referidos,
-- retención, métricas, regalos en lote, transición y el panel del CM (Control → 🧩 Módulos). Usa modulos.sql + modulos_venta.sql.
-- Todo se configura en el CM; nada a mano en el código. Gratis/regalo/oferta/prueba = DERECHOS con origen y fecha (nunca precio 0).
create table if not exists public.cfx_modulos_cupones (
  codigo      text primary key check (codigo ~ '^[A-Z0-9_-]{3,20}$'),
  tipo        text not null check (tipo in ('pct', 'meses')),
  valor       int not null check (valor between 1 and 90),
  items       text[],                 -- null = todos los módulos y packs
  hasta       date,
  usos_max    int check (usos_max is null or usos_max > 0),
  usos        int not null default 0,
  segmento    text not null default 'todos' check (segmento in ('todos', 'free', 'premium', 'nuevos', 'elegidos')),
  nuevos_dias int,
  negocios    uuid[],
  activo      boolean not null default true,
  creado      timestamptz not null default now()
);
create table if not exists public.cfx_modulos_ofertas (
  id          bigserial primary key,
  nombre      text not null default '',
  tipo        text not null check (tipo in ('pct', 'meses')),
  valor       int not null check (valor between 1 and 90),
  items       text[],
  desde       date not null default current_date,
  hasta       date not null,
  segmento    text not null default 'todos' check (segmento in ('todos', 'free', 'premium', 'nuevos', 'elegidos')),
  nuevos_dias int,
  negocios    uuid[],
  activo      boolean not null default true,
  creado      timestamptz not null default now()
);
create table if not exists public.cfx_modulos_bajas (
  id      bigserial primary key,
  negocio uuid not null,
  item    text not null,
  motivo  text not null default '',
  se_quedo boolean not null default false,
  creado  timestamptz not null default now()
);
alter table public.cfx_modulos_cupones enable row level security;
alter table public.cfx_modulos_ofertas enable row level security;
alter table public.cfx_modulos_bajas enable row level security;
revoke all on public.cfx_modulos_cupones, public.cfx_modulos_ofertas, public.cfx_modulos_bajas from anon, authenticated;

-- Todos los negocios de esta app (la cuenta de cada uno según el gancho de la app).
create or replace function public.cfx_modulos_negocios() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select distinct n from (select public.cfx_negocio_cuenta(u.id) n from auth.users u) x where n is not null
$$;
create or replace function public.cfx_modulos_hoy() returns date
language sql stable as $$ select (now() at time zone 'America/Santiago')::date $$;
-- ¿El negocio cae en el segmento? todos · free · premium · nuevos (< N días) · elegidos.
create or replace function public.cfx_modulo_segmento_ok(p_seg text, p_dias int, p_negocios uuid[], p_negocio uuid) returns boolean
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_negocio is null then return false; end if;
  return case coalesce(p_seg, 'todos')
    when 'todos' then true
    when 'free' then not public.cfx_negocio_premium(p_negocio)
    when 'premium' then public.cfx_negocio_premium(p_negocio)
    when 'nuevos' then coalesce((select u.created_at > now() - make_interval(days => greatest(1, coalesce(p_dias, 30))) from auth.users u where u.id = public.cfx_negocio_dueno(p_negocio)), false)
    when 'elegidos' then p_negocio = any(coalesce(p_negocios, '{}'))
    else false end;
exception when others then return false;
end $$;
-- ¿El item (módulo o pack) entra en la lista (null = todos)? Un módulo entra si está, o si está un pack que lo trae.
create or replace function public.cfx_modulo_item_en(p_item text, p_items text[]) returns boolean
language sql stable security definer set search_path = '' as $$
  select p_items is null or cardinality(p_items) = 0 or p_item = any(p_items)
    or exists (select 1 from unnest(public.cfx_venta_modulos(p_item)) k where k = any(p_items))
$$;

-- 📢 Mejor oferta % vigente para este negocio e item: { id, nombre, pct, hasta } o null.
create or replace function public.cfx_modulo_oferta_pct(p_item text, p_negocio uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', o.id, 'nombre', o.nombre, 'pct', o.valor, 'hasta', o.hasta) from public.cfx_modulos_ofertas o
  where o.activo and o.tipo = 'pct' and public.cfx_modulos_hoy() between o.desde and o.hasta
    and public.cfx_modulo_item_en(p_item, o.items) and public.cfx_modulo_segmento_ok(o.segmento, o.nuevos_dias, o.negocios, p_negocio)
  order by o.valor desc, o.hasta limit 1
$$;
-- 🎁 Oferta de meses gratis que este negocio todavía puede activar para el módulo: { id, nombre, meses, hasta } o null.
create or replace function public.cfx_modulo_oferta_meses(p_modulo text, p_negocio uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', o.id, 'nombre', o.nombre, 'meses', least(12, o.valor), 'hasta', o.hasta) from public.cfx_modulos_ofertas o
  where o.activo and o.tipo = 'meses' and public.cfx_modulos_hoy() between o.desde and o.hasta and public.cfx_venta_activa(p_modulo)
    and public.cfx_modulo_item_en(p_modulo, o.items) and public.cfx_modulo_segmento_ok(o.segmento, o.nuevos_dias, o.negocios, p_negocio)
    and not public.cfx_modulo_plan(p_modulo, p_negocio)
    and not exists (select 1 from public.cfx_modulos_pruebas p where p.negocio = p_negocio and p.item = 'oferta:' || o.id || ':' || p_modulo)
  order by o.valor desc, o.hasta limit 1
$$;
-- 🧺 Descuento por cantidad: cfx_venta() → 'cantidad' [{"n": 2, "pct": 10}, {"n": 3, "pct": 15}]. Cuenta los módulos pagados vivos + este.
create or replace function public.cfx_modulo_cantidad_pct(p_item text, p_negocio uuid) returns int
language sql stable security definer set search_path = '' as $$
  select coalesce(max(least(90, greatest(0, (t ->> 'pct')::int))), 0)
  from jsonb_array_elements(case when jsonb_typeof(public.cfx_venta() -> 'cantidad') = 'array' then public.cfx_venta() -> 'cantidad' else '[]' end) t
  where (public.cfx_venta() #> array['packs', p_item]) is null and (t ->> 'n')::int <= 1 + (select count(*) from public.cfx_modulos_negocio m
    where m.negocio = p_negocio and m.origen = 'pago' and m.hasta > now() and m.modulo <> all(public.cfx_venta_modulos(p_item)) and m.modulo <> 'equipos')
$$;
-- 🚀 Precio de lanzamiento vigente del módulo (o null): ficha.lanzamiento {"precio", "hasta" AAAA-MM-DD, "primeros" N}.
create or replace function public.cfx_modulo_lanzamiento(p_modulo text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select r.lanzamiento from public.cfx_modulos_registro r
  where r.clave = p_modulo and jsonb_typeof(r.lanzamiento) = 'object' and coalesce((r.lanzamiento ->> 'precio')::int, 0) between 1 and public.cfx_modulo_lista(p_modulo) - 1
    and (coalesce(r.lanzamiento ->> 'hasta', '') = '' or (r.lanzamiento ->> 'hasta')::date >= public.cfx_modulos_hoy())
    and (coalesce(r.lanzamiento ->> 'primeros', '') = '' or (select count(*) from public.cfx_modulos_negocio m where m.modulo = p_modulo and m.origen = 'pago' and m.hasta > now()) < (r.lanzamiento ->> 'primeros')::int)
$$;
-- 🏷️ Cupón de módulos válido para este negocio e item (si no, error claro). 1 por negocio.
create or replace function public.cfx_modulo_cupon(p_codigo text, p_item text, p_negocio uuid) returns public.cfx_modulos_cupones
language plpgsql stable security definer set search_path = '' as $$
declare c public.cfx_modulos_cupones;
begin
  select * into c from public.cfx_modulos_cupones where codigo = upper(trim(coalesce(p_codigo, '')));
  if c.codigo is null or not c.activo or (c.hasta is not null and c.hasta < public.cfx_modulos_hoy()) or (c.usos_max is not null and c.usos >= c.usos_max) then
    raise exception 'Cupón no válido o vencido'; end if;
  if not public.cfx_modulo_segmento_ok(c.segmento, c.nuevos_dias, c.negocios, p_negocio) then raise exception 'Este cupón no es para tu cuenta'; end if;
  if p_item is not null and not public.cfx_modulo_item_en(p_item, c.items) then raise exception 'Este cupón no sirve para este módulo'; end if;
  if exists (select 1 from public.cfx_modulos_pruebas p where p.negocio = p_negocio and p.item = 'cupon:' || c.codigo) then raise exception 'Ya usaste este cupón'; end if;
  return c;
end $$;

-- 💲 Precio al mes de un módulo o pack PARA ESTE NEGOCIO (lo que ve y lo que paga, igual): lista → 🚀 lanzamiento → ⭐ Premium −% →
-- la mejor entre 📢 oferta y 🧺 cantidad → 🏷️ cupón (%). Nunca baja de $1 (gratis = derecho, no precio 0).
create or replace function public.cfx_modulo_precio_neg(p_item text, p_negocio uuid, p_cupon text default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v jsonb := public.cfx_venta(); lista int := public.cfx_venta_precio(p_item); base numeric; la jsonb; pre int := 0; o jsonb; ca int; ex int; cu int := 0; por text; f numeric;
begin
  base := lista;
  if (v #> array['packs', p_item]) is null then la := public.cfx_modulo_lanzamiento(p_item); end if;
  if la is not null then base := (la ->> 'precio')::int; end if;
  if public.cfx_negocio_premium(p_negocio) then pre := greatest(0, least(90, coalesce((v ->> 'descuento_premium')::int, 0))); end if;
  o := public.cfx_modulo_oferta_pct(p_item, p_negocio);
  ca := public.cfx_modulo_cantidad_pct(p_item, p_negocio);
  ex := greatest(coalesce((o ->> 'pct')::int, 0), ca);
  por := case when ex = 0 then null when coalesce((o ->> 'pct')::int, 0) >= ca then 'oferta' else 'cantidad' end;
  if p_cupon is not null and nullif(trim(p_cupon), '') is not null then
    declare c public.cfx_modulos_cupones := public.cfx_modulo_cupon(p_cupon, p_item, p_negocio);
    begin if c.tipo = 'pct' then cu := c.valor; else raise exception 'Este cupón regala meses: actívalo en 🧩 Módulos → 🏷️ Tengo un cupón'; end if; end;
  end if;
  f := base * (100 - pre) / 100.0 * (100 - ex) / 100.0 * (100 - cu) / 100.0;
  return jsonb_build_object('lista', lista, 'base', base::int, 'precio', greatest(case when lista > 0 then 1 else 0 end, round(f))::int, 'premium', pre, 'extra', ex, 'por', por,
    'oferta', case when por = 'oferta' then o end, 'cantidad', case when por = 'cantidad' then ca end, 'lanzamiento', la, 'cupon', nullif(cu, 0));
end $$;

-- Lo que el negocio ve al escribir un cupón: { codigo, tipo, valor } (pct = −%; meses = se activa en 🧩 Módulos).
create or replace function public.cfx_modulo_cupon_ver(p_codigo text, p_item text default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare n uuid := public.cfx_negocio_cuenta(auth.uid()); c public.cfx_modulos_cupones;
begin
  if n is null then raise exception 'Solo para negocios'; end if;
  c := public.cfx_modulo_cupon(p_codigo, p_item, n);
  return jsonb_build_object('codigo', c.codigo, 'tipo', c.tipo, 'valor', c.valor, 'pct', case when c.tipo = 'pct' then c.valor end);
end $$;
-- 🏷️ Cupón de MESES GRATIS: lo activa el dueño en 🧩 Módulos (origen 'cupon', con fecha). Si es de %, dice dónde usarlo.
create or replace function public.cfx_modulo_cupon_usar(p_codigo text, p_item text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n uuid := public.cfx_negocio_cuenta(auth.uid()); c public.cfx_modulos_cupones; k text; h timestamptz;
begin
  if n is null or public.cfx_negocio_dueno(n) is distinct from auth.uid() then raise exception 'Solo el dueño del negocio'; end if;
  if not public.cfx_venta_item_ok(coalesce(p_item, '')) then raise exception 'Elige un módulo'; end if;
  c := public.cfx_modulo_cupon(p_codigo, p_item, n);
  if c.tipo = 'pct' then return jsonb_build_object('ok', false, 'tipo', 'pct', 'pct', c.valor, 'codigo', c.codigo); end if;
  perform set_config('cfx.motivo', '🏷️ cupón ' || c.codigo, true);
  foreach k in array public.cfx_venta_modulos(p_item) loop
    if public.cfx_modulo_nota(k) is not null then continue; end if;
    insert into public.cfx_modulos_negocio as m (negocio, modulo, hasta, origen, nota) values (n, k, now() + make_interval(months => c.valor), 'cupon', '🏷️ ' || c.codigo)
    on conflict (negocio, modulo) do update set hasta = greatest(m.hasta, now()) + make_interval(months => c.valor),
      origen = case when m.hasta > now() and m.origen = 'pago' then 'pago' else 'cupon' end, nota = excluded.nota, avisado = null
    returning greatest(coalesce(h, hasta), hasta) into h;
  end loop;
  insert into public.cfx_modulos_pruebas (negocio, item) values (n, 'cupon:' || c.codigo) on conflict do nothing;
  update public.cfx_modulos_cupones set usos = usos + 1 where codigo = c.codigo;
  perform public.cfx_anotar('módulo', 'cupón ' || c.codigo || ' · ' || p_item || ' · ' || n);
  return jsonb_build_object('ok', true, 'tipo', 'meses', 'meses', c.valor, 'hasta', h);
end $$;

-- Al aprobarse un pago de módulo: 🏷️ cuenta el uso del cupón % y 🤝 referidos (al 1.er pago, ambos ganan N días del módulo).
create or replace function public.cfx_modulos_al_pagar() returns trigger
language plpgsql security definer set search_path = '' as $$
declare n uuid; r record; d int; k text; ni uuid;
begin
  if new.estado <> 'aprobado' or old.estado = 'aprobado' or new.producto is null or coalesce(new.regalo, false) or public.cfx_equipos_n(new.producto) is not null then return new; end if;
  n := public.cfx_negocio_cuenta(new.cuenta);
  if n is null then return new; end if;
  if new.cupon is not null and exists (select 1 from public.cfx_modulos_cupones c where c.codigo = new.cupon) then
    insert into public.cfx_modulos_pruebas (negocio, item) values (n, 'cupon:' || new.cupon) on conflict do nothing;
    update public.cfx_modulos_cupones set usos = usos + 1 where codigo = new.cupon;
  end if;
  d := greatest(0, least(365, coalesce((public.cfx_venta() ->> 'referido_dias')::int, 30)));
  k := (public.cfx_venta_modulos(new.producto))[1];
  if d > 0 and k is not null and to_regclass('public.cfx_referidos') is not null
     and not exists (select 1 from public.cfx_modulos_pruebas p where p.negocio = n and p.item = 'referido') then
    select * into r from public.cfx_referidos where invitado = new.cuenta;
    ni := public.cfx_negocio_cuenta(r.invito);
    if ni is not null and ni <> n then
      insert into public.cfx_modulos_pruebas (negocio, item) values (n, 'referido') on conflict do nothing;
      perform set_config('cfx.motivo', '🤝 referido', true);
      foreach ni in array array[n, ni] loop
        insert into public.cfx_modulos_negocio as m (negocio, modulo, hasta, origen, nota) values (ni, k, now() + make_interval(days => d), 'referido', '🤝 referido')
        on conflict (negocio, modulo) do update set hasta = greatest(m.hasta, now()) + make_interval(days => d),
          origen = case when m.hasta > now() and m.origen <> 'prueba' then m.origen else 'referido' end, avisado = null;
        perform public.cfx_avisar(ni, '🤝 ¡Ganaste ' || d || ' días de un módulo!', coalesce((select g.nombre from public.cfx_modulos_registro g where g.clave = k), k) || ': gracias por invitar (o venir invitado) a CodeFix.');
      end loop;
    end if;
  end if;
  return new;
exception when others then return new;  -- nunca frena un pago
end $$;
drop trigger if exists cfx_modulos_al_pagar on public.cfx_pagos;
create trigger cfx_modulos_al_pagar after update of estado on public.cfx_pagos for each row execute function public.cfx_modulos_al_pagar();

-- 🔁 Renovación automática (G108) viva → precio congelado y gracia en sus derechos; al quitarla vuelve a precio vigente (regla 4).
create or replace function public.cfx_modulos_sub_t() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.producto is null or public.cfx_equipos_n(new.producto) is not null then return new; end if;
  update public.cfx_modulos_negocio set renovacion_auto = new.estado = 'activa',
    precio_congelado = case when new.estado = 'activa' then case when new.periodo = 'anual' then round(new.monto / greatest(1, least(12, coalesce((public.cfx_venta() ->> 'anual_meses')::int, 10))))::int else new.monto end end
  where negocio = public.cfx_negocio_cuenta(new.cuenta) and modulo = any(public.cfx_venta_modulos(new.producto)) and origen = 'pago';
  return new;
exception when others then return new;
end $$;
drop trigger if exists cfx_modulos_sub_t on public.cfx_mp_subs;
create trigger cfx_modulos_sub_t after insert or update of estado on public.cfx_mp_subs for each row execute function public.cfx_modulos_sub_t();

-- 💔 Antes de quitar la renovación: motivo breve + (opcional) oferta para quedarse (cfx_venta 'retener_meses', 1 vez por negocio e item).
create or replace function public.cfx_modulo_baja(p_item text, p_motivo text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n uuid := public.cfx_negocio_cuenta(auth.uid()); m int := greatest(0, least(3, coalesce((public.cfx_venta() ->> 'retener_meses')::int, 0)));
begin
  if n is null or public.cfx_negocio_dueno(n) is distinct from auth.uid() then raise exception 'Solo el dueño del negocio'; end if;
  insert into public.cfx_modulos_bajas (negocio, item, motivo) values (n, left(coalesce(p_item, ''), 40), left(coalesce(p_motivo, ''), 120));
  return jsonb_build_object('ok', true, 'oferta_meses', case when m > 0 and not exists (select 1 from public.cfx_modulos_pruebas p where p.negocio = n and p.item = 'retener:' || p_item) then m else 0 end);
end $$;
create or replace function public.cfx_modulo_quedarse(p_item text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n uuid := public.cfx_negocio_cuenta(auth.uid()); m int := greatest(0, least(3, coalesce((public.cfx_venta() ->> 'retener_meses')::int, 0))); h timestamptz;
begin
  if n is null or public.cfx_negocio_dueno(n) is distinct from auth.uid() then raise exception 'Solo el dueño del negocio'; end if;
  if m = 0 or exists (select 1 from public.cfx_modulos_pruebas p where p.negocio = n and p.item = 'retener:' || p_item) then raise exception 'Esta oferta ya no está disponible'; end if;
  insert into public.cfx_modulos_pruebas (negocio, item) values (n, 'retener:' || p_item);
  perform set_config('cfx.motivo', '💔 se quedó: +' || m || ' mes(es)', true);
  update public.cfx_modulos_negocio set hasta = greatest(hasta, now()) + make_interval(months => m), avisado = null
  where negocio = n and modulo = any(public.cfx_venta_modulos(p_item)) and hasta > now();
  update public.cfx_modulos_bajas set se_quedo = true where id = (select max(id) from public.cfx_modulos_bajas where negocio = n and item = p_item);
  select max(hasta) into h from public.cfx_modulos_negocio where negocio = n and modulo = any(public.cfx_venta_modulos(p_item));
  return jsonb_build_object('ok', true, 'meses', m, 'hasta', h);
end $$;

-- 🎁 Dar (o alargar) un derecho a mano. p_dias null = PARA SIEMPRE (solo regalo). Lo pagado no pierde su origen al alargarlo.
create or replace function public.cfx_modulo_dar_derecho(p_negocio uuid, p_modulo text, p_dias int, p_origen text, p_nota text) returns timestamptz
language plpgsql security definer set search_path = '' as $$
declare h timestamptz;
begin
  insert into public.cfx_modulos_negocio as m (negocio, modulo, hasta, origen, nota)
  values (p_negocio, p_modulo, case when p_dias is null then 'infinity'::timestamptz else now() + make_interval(days => p_dias) end, p_origen, left(nullif(trim(coalesce(p_nota, '')), ''), 200))
  on conflict (negocio, modulo) do update set
    hasta = case when p_dias is null then 'infinity'::timestamptz else greatest(m.hasta, now()) + make_interval(days => p_dias) end,
    origen = case when p_dias is not null and m.hasta > now() and m.origen = 'pago' then 'pago' else excluded.origen end,
    nota = coalesce(excluded.nota, m.nota), avisado = null
  returning hasta into h;
  return h;
end $$;

-- ---------- CM → Control → 🧩 Módulos ----------
create or replace function public.cfx_modulos_cm() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare v jsonb := public.cfx_venta();
begin
  perform public.super_check();
  return jsonb_build_object('config', v, 'on', public.cfx_venta_on(), 'campana_on', public.cfx_campana() is not null,
    'registro', exists (select 1 from public.cfx_modulos_registro),
    'negocios', (select count(*) from public.cfx_modulos_negocios()),
    'fichas', coalesce((select jsonb_agg(to_jsonb(r) || jsonb_build_object('lista', public.cfx_modulo_lista(r.clave), 'gratis', public.cfx_modulo_gratis(r.clave),
        'nota', public.cfx_modulo_nota(r.clave), 'nuevo', r.creado > now() - interval '30 days' and r.creado > coalesce((select (g.valor ->> 'desde')::timestamptz from public.cfx_config g where g.clave = 'modulos_registro'), now()) + interval '1 minute',
        'origenes', (select coalesce(jsonb_object_agg(origen, c), '{}') from (select m.origen, count(*) c from public.cfx_modulos_negocio m
                     where m.modulo = r.clave and m.hasta > now() group by m.origen) x)) order by r.orden, r.clave) from public.cfx_modulos_registro r), '[]'),
    'ofertas', coalesce((select jsonb_agg(to_jsonb(o) || jsonb_build_object('vigente', o.activo and public.cfx_modulos_hoy() between o.desde and o.hasta) order by o.hasta desc) from public.cfx_modulos_ofertas o where o.hasta > public.cfx_modulos_hoy() - 90), '[]'),
    'cupones', coalesce((select jsonb_agg(to_jsonb(c) order by c.creado desc) from public.cfx_modulos_cupones c), '[]'),
    'bajas', coalesce((select jsonb_agg(jsonb_build_object('item', b.item, 'motivo', b.motivo, 'se_quedo', b.se_quedo, 'creado', b.creado) order by b.creado desc)
               from (select * from public.cfx_modulos_bajas order by creado desc limit 30) b), '[]'));
end $$;

-- Editar la ficha de un módulo (solo los campos que vienen).
create or replace function public.cfx_modulo_ficha_guardar(p_clave text, p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.cfx_modulos_registro; la jsonb;
begin
  perform public.super_check();
  select * into r from public.cfx_modulos_registro where clave = p_clave for update;
  if r.clave is null then raise exception 'Módulo no encontrado'; end if;
  if jsonb_typeof(p) <> 'object' then raise exception 'Datos no válidos'; end if;
  if p ? 'precio' and p ->> 'precio' is not null and (p ->> 'precio') !~ '^\d{1,7}$' then raise exception 'Precio: un número de 1 a 1.000.000 (vacío = precio general)'; end if;
  if p ? 'precio' and coalesce((p ->> 'precio')::int, 1) not between 1 and 1000000 then raise exception 'El precio nunca es 0: para regalarlo usa 🎁 Gratis para todos'; end if;
  if p ? 'prueba_dias' and p ->> 'prueba_dias' is not null and ((p ->> 'prueba_dias') !~ '^\d{1,2}$' or (p ->> 'prueba_dias')::int > 30) then raise exception 'Prueba: de 0 a 30 días (vacío = general)'; end if;
  if p ? 'precio_prox' and p ->> 'precio_prox' is not null then
    if (p ->> 'precio_prox') !~ '^\d{1,7}$' or (p ->> 'precio_prox')::int not between 1 and 1000000 then raise exception 'Precio programado no válido'; end if;
    if coalesce(p ->> 'precio_desde', '') !~ '^\d{4}-\d{2}-\d{2}$' or (p ->> 'precio_desde')::date <= public.cfx_modulos_hoy() then raise exception 'El precio programado parte desde mañana o después'; end if;
  end if;
  la := case when p ? 'lanzamiento' then p -> 'lanzamiento' else r.lanzamiento end;
  if jsonb_typeof(la) = 'object' then
    if coalesce(la ->> 'precio', '') !~ '^\d{1,7}$' or (la ->> 'precio')::int < 1 then raise exception 'Lanzamiento: escribe el precio'; end if;
    if coalesce(la ->> 'hasta', '') <> '' and (la ->> 'hasta') !~ '^\d{4}-\d{2}-\d{2}$' then raise exception 'Lanzamiento: fecha no válida'; end if;
    if coalesce(la ->> 'primeros', '') <> '' and (la ->> 'primeros') !~ '^\d{1,5}$' then raise exception 'Lanzamiento: N primeros no válido'; end if;
    if coalesce(la ->> 'hasta', '') = '' and coalesce(la ->> 'primeros', '') = '' then raise exception 'Lanzamiento: pon una fecha o los N primeros'; end if;
  else la := null; end if;
  if p ? 'gratis_hasta' and coalesce(p ->> 'gratis_hasta', '') <> '' and (p ->> 'gratis_hasta') !~ '^\d{4}-\d{2}-\d{2}' then raise exception 'Fecha de gratis no válida'; end if;
  update public.cfx_modulos_registro set
    nombre = case when p ? 'nombre' and nullif(trim(p ->> 'nombre'), '') is not null then left(trim(p ->> 'nombre'), 60) else nombre end,
    detalle = case when p ? 'detalle' then left(coalesce(p ->> 'detalle', ''), 400) else detalle end,
    icono = case when p ? 'icono' then left(coalesce(p ->> 'icono', ''), 8) else icono end,
    orden = case when p ? 'orden' and (p ->> 'orden') ~ '^\d{1,4}$' then (p ->> 'orden')::int else orden end,
    prendido = case when p ? 'prendido' then coalesce((p ->> 'prendido')::boolean, prendido) else prendido end,
    precio = case when p ? 'precio' then (p ->> 'precio')::int else precio end,
    prueba_dias = case when p ? 'prueba_dias' then (p ->> 'prueba_dias')::int else prueba_dias end,
    premium = case when p ? 'premium' then coalesce((p ->> 'premium')::boolean, premium) else premium end,
    gratis_todos = case when p ? 'gratis_todos' then coalesce((p ->> 'gratis_todos')::boolean, false) else gratis_todos end,
    gratis_hasta = case when p ? 'gratis_hasta' then case when coalesce(p ->> 'gratis_hasta', '') = '' then null else ((p ->> 'gratis_hasta')::date + 1)::timestamp at time zone 'America/Santiago' end else gratis_hasta end,
    en_packs = case when p ? 'en_packs' then coalesce((p ->> 'en_packs')::boolean, en_packs) else en_packs end,
    lanzamiento = la,
    precio_prox = case when p ? 'precio_prox' then (p ->> 'precio_prox')::int else precio_prox end,
    precio_desde = case when p ? 'precio_prox' then case when p ->> 'precio_prox' is null then null else (p ->> 'precio_desde')::date end else precio_desde end,
    precio_avisado = case when p ? 'precio_prox' then null else precio_avisado end,
    recomendado = case when p ? 'recomendado' then coalesce((p ->> 'recomendado')::boolean, false) else recomendado end,
    rubros = case when p ? 'rubros' and jsonb_typeof(p -> 'rubros') = 'array' then array(select lower(trim(x)) from jsonb_array_elements_text(p -> 'rubros') x where trim(x) <> '') else rubros end,
    editado = now()
  where clave = p_clave;
  if p ? 'prendido' then  -- compatibilidad con el interruptor viejo
    insert into public.cfx_config (clave, valor) values ('modulos', jsonb_build_object(p_clave, coalesce((p ->> 'prendido')::boolean, true)))
    on conflict (clave) do update set valor = public.cfx_config.valor || excluded.valor;
    if coalesce((p ->> 'prendido')::boolean, r.prendido) is distinct from r.prendido then
      perform public.cfx_anotar('módulo', p_clave || case when coalesce((p ->> 'prendido')::boolean, true) then ' prendido' else ' apagado' end);
    end if;
  end if;
  perform public.cfx_anotar('módulo', 'ficha ' || p_clave || ': ' || left(array_to_string(array(select jsonb_object_keys(p)), ', '), 120));
  return public.cfx_modulos_cm();
end $$;

-- Negocios por correo (o parte): sus derechos con origen y fecha + historial.
create or replace function public.cfx_modulo_negocio_admin(p_buscar text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare b text := lower(trim(coalesce(p_buscar, '')));
begin
  perform public.super_check();
  if length(b) < 3 then raise exception 'Escribe al menos 3 letras del correo'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('negocio', x.n, 'email', x.email, 'premium', public.cfx_negocio_premium(x.n),
      'derechos', (select coalesce(jsonb_agg(jsonb_build_object('modulo', m.modulo, 'nombre', coalesce(g.nombre, m.modulo), 'origen', m.origen, 'hasta', m.hasta,
          'vigente', m.hasta > now(), 'renovacion', m.renovacion_auto, 'congelado', m.precio_congelado, 'nota', m.nota) order by m.hasta desc), '[]')
        from public.cfx_modulos_negocio m left join public.cfx_modulos_registro g on g.clave = m.modulo where m.negocio = x.n),
      'historial', (select coalesce(jsonb_agg(jsonb_build_object('modulo', h.modulo, 'accion', h.accion, 'origen', h.origen, 'hasta', h.hasta, 'antes', h.antes,
          'quien', h.quien, 'motivo', h.motivo, 'creado', h.creado) order by h.creado desc), '[]')
        from (select * from public.cfx_modulos_historial where negocio = x.n order by creado desc limit 40) h)))
    from (select distinct on (n) n, email from (select public.cfx_negocio_cuenta(u.id) n, u.email from auth.users u where lower(u.email) like '%' || b || '%' limit 50) y
          where n is not null limit 10) x), '[]');
end $$;

-- Regalar / alargar / quitar a un negocio. p_dias: null = para siempre · 0 = quitar · N = días.
create or replace function public.cfx_modulo_derecho_admin(p_negocio uuid, p_item text, p_dias int, p_nota text default '') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare k text; h timestamptz; nom text;
begin
  perform public.super_check();
  if p_negocio is null or cardinality(public.cfx_venta_modulos(p_item)) = 0 then raise exception 'Módulo no válido'; end if;
  if p_dias is not null and p_dias not between 0 and 3660 then raise exception 'De 0 a 3660 días (vacío = para siempre)'; end if;
  perform set_config('cfx.motivo', left(coalesce(nullif(trim(p_nota), ''), case when p_dias = 0 then 'quitado en el CM' else '🎁 regalo del CM' end), 200), true);
  perform set_config('cfx.quien', 'CM', true);
  foreach k in array public.cfx_venta_modulos(p_item) loop
    if p_dias = 0 then delete from public.cfx_modulos_negocio where negocio = p_negocio and modulo = k;
    else h := greatest(h, public.cfx_modulo_dar_derecho(p_negocio, k, p_dias, 'regalo', p_nota)); end if;
  end loop;
  nom := coalesce((select g.nombre from public.cfx_modulos_registro g where g.clave = p_item), public.cfx_venta() #>> array['packs', p_item, 'nombre'], p_item);
  if h is not null then perform public.cfx_avisar(p_negocio, '🎁 Te regalamos un módulo', nom ||
    case when h = 'infinity' then ' es tuyo para siempre.' else ' activo hasta el ' || to_char(h at time zone 'America/Santiago', 'DD/MM/YYYY') || '.' end); end if;
  perform public.cfx_anotar('módulo', case when p_dias = 0 then 'quitó ' else 'regaló ' || coalesce(p_dias::text, '∞') || ' días de ' end || p_item || ' a ' || p_negocio);
  return jsonb_build_object('ok', true, 'hasta', h);
end $$;

-- 🎁 Regalar en lote: {items:[...], segmento, nuevos_dias, emails:[...], dias (null = para siempre), nota}. Devuelve cuántos negocios.
create or replace function public.cfx_modulos_lote(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare its text[]; seg text := coalesce(p ->> 'segmento', 'todos'); dias int; n uuid; it text; k text; c int := 0; ems text[]; lista uuid[];
begin
  perform public.super_check();
  its := array(select x from jsonb_array_elements_text(coalesce(p -> 'items', '[]')) x where cardinality(public.cfx_venta_modulos(x)) > 0);
  if cardinality(its) = 0 then raise exception 'Elige al menos un módulo o pack'; end if;
  if p ->> 'dias' is not null and ((p ->> 'dias') !~ '^\d{1,4}$' or (p ->> 'dias')::int not between 1 and 3660) then raise exception 'Días: de 1 a 3660 (vacío = para siempre)'; end if;
  dias := (p ->> 'dias')::int;
  ems := array(select lower(trim(x)) from jsonb_array_elements_text(coalesce(p -> 'emails', '[]')) x where trim(x) <> '');
  if cardinality(ems) > 0 then
    lista := array(select distinct public.cfx_negocio_cuenta(u.id) from auth.users u where lower(u.email) = any(ems) and public.cfx_negocio_cuenta(u.id) is not null);
    if cardinality(lista) = 0 then raise exception 'Ningún correo es de un negocio en esta app'; end if;
  else
    if seg not in ('todos', 'free', 'premium', 'nuevos') then raise exception 'Segmento no válido'; end if;
    lista := array(select x from public.cfx_modulos_negocios() x where public.cfx_modulo_segmento_ok(seg, (p ->> 'nuevos_dias')::int, null, x) limit 5000);
  end if;
  perform set_config('cfx.motivo', left(coalesce(nullif(trim(p ->> 'nota'), ''), '🎁 regalo en lote'), 200), true);
  perform set_config('cfx.quien', 'CM', true);
  foreach n in array lista loop
    foreach it in array its loop
      foreach k in array public.cfx_venta_modulos(it) loop perform public.cfx_modulo_dar_derecho(n, k, dias, 'regalo', p ->> 'nota'); end loop;
    end loop;
    perform public.cfx_avisar(n, '🎁 Te regalamos módulos', left(array_to_string(array(select coalesce((select g.nombre from public.cfx_modulos_registro g where g.clave = i), public.cfx_venta() #>> array['packs', i, 'nombre'], i) from unnest(its) i), ', '), 120) ||
      case when dias is null then ': son tuyos para siempre.' else ' por ' || dias || ' días. Míralos en 🧩 Módulos.' end);
    c := c + 1;
  end loop;
  perform public.cfx_anotar('módulo', 'regalo en lote a ' || c || ' negocio(s): ' || array_to_string(its, ', '));
  return jsonb_build_object('ok', true, 'negocios', c);
end $$;

-- 📢 Ofertas con fecha por segmento (amplía la campaña G74 b): tipo pct (−% al precio) o meses (🎁 se activan gratis).
create or replace function public.cfx_modulo_oferta_guardar(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare i bigint := nullif(p ->> 'id', '')::bigint; t text := p ->> 'tipo'; val int; its text[]; neg uuid[];
begin
  perform public.super_check();
  if t not in ('pct', 'meses') then raise exception 'Elige el tipo: %% de descuento o meses gratis'; end if;
  if coalesce(p ->> 'valor', '') !~ '^\d{1,2}$' then raise exception 'Escribe el valor'; end if;
  val := (p ->> 'valor')::int;
  if (t = 'pct' and val not between 1 and 90) or (t = 'meses' and val not between 1 and 12) then raise exception 'Descuento de 1 a 90 %% · meses de 1 a 12'; end if;
  if coalesce(p ->> 'hasta', '') !~ '^\d{4}-\d{2}-\d{2}$' or (p ->> 'hasta')::date < public.cfx_modulos_hoy() then raise exception 'Elige la fecha de término (hoy o después)'; end if;
  if coalesce(p ->> 'segmento', 'todos') not in ('todos', 'free', 'premium', 'nuevos', 'elegidos') then raise exception 'Segmento no válido'; end if;
  its := case when jsonb_typeof(p -> 'items') = 'array' and jsonb_array_length(p -> 'items') > 0 then array(select x from jsonb_array_elements_text(p -> 'items') x) end;
  neg := case when p ->> 'segmento' = 'elegidos' then array(select distinct public.cfx_negocio_cuenta(u.id) from auth.users u
           where lower(u.email) in (select lower(trim(x)) from jsonb_array_elements_text(coalesce(p -> 'emails', '[]')) x) and public.cfx_negocio_cuenta(u.id) is not null) end;
  if p ->> 'segmento' = 'elegidos' and cardinality(neg) = 0 then raise exception 'Escribe los correos de los negocios elegidos'; end if;
  if i is null then
    insert into public.cfx_modulos_ofertas (nombre, tipo, valor, items, desde, hasta, segmento, nuevos_dias, negocios)
    values (left(coalesce(nullif(trim(p ->> 'nombre'), ''), case when t = 'pct' then val || '% de descuento' else val || ' meses gratis' end), 60), t, val, its,
      coalesce(nullif(p ->> 'desde', '')::date, public.cfx_modulos_hoy()), (p ->> 'hasta')::date, coalesce(p ->> 'segmento', 'todos'), nullif(p ->> 'nuevos_dias', '')::int, neg);
  else
    update public.cfx_modulos_ofertas set nombre = left(coalesce(nullif(trim(p ->> 'nombre'), ''), nombre), 60), tipo = t, valor = val, items = its,
      desde = coalesce(nullif(p ->> 'desde', '')::date, desde), hasta = (p ->> 'hasta')::date, segmento = coalesce(p ->> 'segmento', 'todos'),
      nuevos_dias = nullif(p ->> 'nuevos_dias', '')::int, negocios = neg, activo = coalesce((p ->> 'activo')::boolean, true) where id = i;
  end if;
  perform public.cfx_anotar('módulos', 'oferta ' || t || ' ' || val || ' hasta ' || (p ->> 'hasta'));
  return public.cfx_modulos_cm();
end $$;
create or replace function public.cfx_modulo_oferta_fin(p_id bigint) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform public.super_check();
  update public.cfx_modulos_ofertas set activo = false where id = p_id;  -- queda en el historial
  return public.cfx_modulos_cm();
end $$;
-- 🏷️ Cupones de módulos: {codigo, tipo pct|meses, valor, items, hasta, usos_max, segmento, nuevos_dias, emails, activo}.
create or replace function public.cfx_modulo_cupon_guardar(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare cod text := upper(trim(coalesce(p ->> 'codigo', ''))); t text := p ->> 'tipo'; val int; neg uuid[];
begin
  perform public.super_check();
  if cod !~ '^[A-Z0-9_-]{3,20}$' then raise exception 'Código: de 3 a 20 letras o números, sin espacios'; end if;
  if t not in ('pct', 'meses') then raise exception 'Elige el tipo: %% o meses gratis'; end if;
  if coalesce(p ->> 'valor', '') !~ '^\d{1,2}$' then raise exception 'Escribe el valor'; end if;
  val := (p ->> 'valor')::int;
  if (t = 'pct' and val not between 1 and 90) or (t = 'meses' and val not between 1 and 12) then raise exception 'Descuento de 1 a 90 %% · meses de 1 a 12'; end if;
  if coalesce(p ->> 'hasta', '') <> '' and (p ->> 'hasta') !~ '^\d{4}-\d{2}-\d{2}$' then raise exception 'Fecha no válida'; end if;
  if coalesce(p ->> 'usos_max', '') <> '' and (p ->> 'usos_max') !~ '^\d{1,6}$' then raise exception 'Usos máximos no válidos'; end if;
  if coalesce(p ->> 'segmento', 'todos') not in ('todos', 'free', 'premium', 'nuevos', 'elegidos') then raise exception 'Segmento no válido'; end if;
  neg := case when p ->> 'segmento' = 'elegidos' then array(select distinct public.cfx_negocio_cuenta(u.id) from auth.users u
           where lower(u.email) in (select lower(trim(x)) from jsonb_array_elements_text(coalesce(p -> 'emails', '[]')) x) and public.cfx_negocio_cuenta(u.id) is not null) end;
  insert into public.cfx_modulos_cupones (codigo, tipo, valor, items, hasta, usos_max, segmento, nuevos_dias, negocios, activo)
  values (cod, t, val, case when jsonb_typeof(p -> 'items') = 'array' and jsonb_array_length(p -> 'items') > 0 then array(select x from jsonb_array_elements_text(p -> 'items') x) end,
    nullif(p ->> 'hasta', '')::date, nullif(p ->> 'usos_max', '')::int, coalesce(p ->> 'segmento', 'todos'), nullif(p ->> 'nuevos_dias', '')::int, neg, coalesce((p ->> 'activo')::boolean, true))
  on conflict (codigo) do update set tipo = excluded.tipo, valor = excluded.valor, items = excluded.items, hasta = excluded.hasta, usos_max = excluded.usos_max,
    segmento = excluded.segmento, nuevos_dias = excluded.nuevos_dias, negocios = excluded.negocios, activo = excluded.activo;
  perform public.cfx_anotar('módulos', 'cupón ' || cod);
  return public.cfx_modulos_cm();
end $$;

-- 📊 Métricas por módulo: activos por origen, ingresos del mes, prueba → pago, bajas (30 días), ranking.
create or replace function public.cfx_modulos_metricas() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare ini timestamptz := date_trunc('month', now() at time zone 'America/Santiago') at time zone 'America/Santiago';
begin
  perform public.super_check();
  return jsonb_build_object('mes', to_char(now() at time zone 'America/Santiago', 'MM/YYYY'),
    'ingresos_mes', (select coalesce(sum(monto), 0) from public.cfx_pagos where estado = 'aprobado' and producto is not null and resuelto >= ini),
    'modulos', coalesce((select jsonb_agg(x order by (x ->> 'pagando')::int desc, (x ->> 'activos')::int desc) from (
      select jsonb_build_object('clave', r.clave, 'nombre', r.nombre,
        'activos', (select count(*) from public.cfx_modulos_negocio m where m.modulo = r.clave and m.hasta > now()),
        'pagando', (select count(*) from public.cfx_modulos_negocio m where m.modulo = r.clave and m.hasta > now() and m.origen = 'pago'),
        'origenes', (select coalesce(jsonb_object_agg(origen, c), '{}') from (select m.origen, count(*) c from public.cfx_modulos_negocio m where m.modulo = r.clave and m.hasta > now() group by m.origen) o),
        'ingresos_mes', (select coalesce(sum(p.monto), 0) from public.cfx_pagos p where p.estado = 'aprobado' and p.producto = r.clave and p.resuelto >= ini),
        'pruebas', (select count(*) from public.cfx_modulos_pruebas t where t.item = r.clave),
        'convertidos', (select count(distinct t.negocio) from public.cfx_modulos_pruebas t where t.item = r.clave
           and exists (select 1 from public.cfx_modulos_historial h where h.negocio = t.negocio and h.modulo = r.clave and h.origen = 'pago' and h.creado >= t.creado)),
        'bajas', (select count(*) from public.cfx_modulos_bajas b where b.item = r.clave and b.creado > now() - interval '30 days')
                 + (select count(*) from public.cfx_modulos_negocio m where m.modulo = r.clave and m.origen = 'pago' and m.hasta between now() - interval '30 days' and now())) x
      from public.cfx_modulos_registro r) z), '[]'),
    'packs', coalesce((select jsonb_agg(jsonb_build_object('clave', p.producto, 'ingresos_mes', p.s)) from (select producto, sum(monto) s from public.cfx_pagos
       where estado = 'aprobado' and resuelto >= ini and producto is not null and public.cfx_venta() #> array['packs', producto] is not null group by producto) p), '[]'));
end $$;

-- 5) 🔀 TRANSICIÓN al prender la venta: 🎁 N meses (config 'transicion_meses', 3; 0 = nada) de los módulos que cada negocio USÓ.
-- Gancho opcional de la app: cfx_modulos_usados_app(uuid) → text[] (sin gancho: los módulos prendidos que no son gratis ni vienen en su plan).
-- p_confirmar false = vista previa. true = da los regalos (origen 'transicion'), avisa a cada negocio y prende la venta.
create or replace function public.cfx_modulos_usados(p_negocio uuid) returns text[]
language plpgsql stable security definer set search_path = '' as $$
declare r text[];
begin
  if to_regprocedure('public.cfx_modulos_usados_app(uuid)') is not null then
    begin execute 'select public.cfx_modulos_usados_app($1)' into r using p_negocio; exception when others then r := null; end;
  end if;
  return array(select k from unnest(coalesce(r, public.cfx_modulos_de_app())) k where public.cfx_modulo(k) and not public.cfx_modulo_gratis(k)
    and public.cfx_modulo_nota(k) is null and not public.cfx_modulo_plan(k, p_negocio));
end $$;
create or replace function public.cfx_modulos_transicion(p_confirmar boolean, p_meses int default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v jsonb := public.cfx_venta(); m int; n uuid; u text[]; k text; neg int := 0; cuenta jsonb := '{}'; tot int := 0;
begin
  perform public.super_check();
  m := greatest(0, least(12, coalesce(p_meses, (v ->> 'transicion_meses')::int, 3)));
  if public.cfx_venta_on() and p_confirmar then raise exception 'La venta de módulos ya está prendida en esta app'; end if;
  if p_confirmar then perform set_config('cfx.motivo', '🔀 transición: ' || m || ' mes(es) de regalo', true); perform set_config('cfx.quien', 'CM', true); end if;
  for n in select x from public.cfx_modulos_negocios() x limit 5000 loop
    u := array(select k2 from unnest(public.cfx_modulos_usados(n)) k2 where not exists (select 1 from public.cfx_modulos_negocio d where d.negocio = n and d.modulo = k2 and d.hasta > now()));
    if cardinality(u) = 0 then continue; end if;
    neg := neg + 1; tot := tot + cardinality(u);
    foreach k in array u loop cuenta := jsonb_set(cuenta, array[k], to_jsonb(coalesce((cuenta ->> k)::int, 0) + 1)); end loop;
    if p_confirmar and m > 0 then
      foreach k in array u loop
        insert into public.cfx_modulos_negocio as d (negocio, modulo, hasta, origen, nota) values (n, k, now() + make_interval(months => m), 'transicion', '🔀 regalo de bienvenida')
        on conflict (negocio, modulo) do update set hasta = excluded.hasta, origen = 'transicion', nota = excluded.nota, avisado = null, renovacion_auto = false where d.hasta <= now();
      end loop;
      perform public.cfx_avisar(n, '🎁 ' || m || (case when m = 1 then ' mes' else ' meses' end) || ' de regalo en tus módulos', 'Los módulos que usas ahora se venden aparte. Te regalamos ' || m ||
        (case when m = 1 then ' mes' else ' meses' end) || ': siguen activos hasta el ' || to_char((now() + make_interval(months => m)) at time zone 'America/Santiago', 'DD/MM/YYYY') ||
        '. Después eliges cuáles mantener en 🧩 Módulos. Tus datos quedan siempre.');
    end if;
  end loop;
  if p_confirmar then
    update public.cfx_config set valor = valor || jsonb_build_object('activo', true, 'transicion', jsonb_build_object('fecha', now(), 'meses', m, 'negocios', neg)) where clave = 'modulos_venta';
    perform public.cfx_anotar('módulos', 'venta prendida con transición: ' || neg || ' negocio(s), ' || m || ' mes(es) de regalo');
  end if;
  return jsonb_build_object('ok', true, 'confirmado', p_confirmar, 'meses', m, 'negocios', neg, 'derechos', tot, 'modulos', cuenta,
    'total', (select count(*) from public.cfx_modulos_negocios()));
end $$;

-- 🔧 Túnel (solo lectura, para Claude con la llave del túnel G155): cómo están los módulos en esta base.
create or replace function public.cfx_tunel_modulos() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if not public.cfx_tunel_ok() then raise exception 'Sin acceso'; end if;
  return jsonb_build_object('venta', public.cfx_venta_on(), 'registro', (select count(*) from public.cfx_modulos_registro),
    'prendidos', (select count(*) from public.cfx_modulos_registro where prendido),
    'negocios', (select count(*) from public.cfx_modulos_negocios()),
    'derechos', (select coalesce(jsonb_object_agg(modulo, o), '{}') from (select modulo, jsonb_object_agg(origen, c) o from (select modulo, origen, count(*) c from public.cfx_modulos_negocio
                 where hasta > now() group by modulo, origen) a group by modulo) b));
end $$;

revoke all on function public.cfx_modulos_negocios(), public.cfx_modulos_hoy(), public.cfx_modulo_segmento_ok(text, int, uuid[], uuid), public.cfx_modulo_item_en(text, text[]),
  public.cfx_modulo_oferta_pct(text, uuid), public.cfx_modulo_oferta_meses(text, uuid), public.cfx_modulo_cantidad_pct(text, uuid), public.cfx_modulo_lanzamiento(text),
  public.cfx_modulo_cupon(text, text, uuid), public.cfx_modulo_precio_neg(text, uuid, text), public.cfx_modulos_al_pagar(), public.cfx_modulos_sub_t(),
  public.cfx_modulo_dar_derecho(uuid, text, int, text, text), public.cfx_modulos_usados(uuid) from public, anon, authenticated;
revoke all on function public.cfx_modulo_cupon_ver(text, text), public.cfx_modulo_cupon_usar(text, text), public.cfx_modulo_baja(text, text), public.cfx_modulo_quedarse(text),
  public.cfx_modulos_cm(), public.cfx_modulo_ficha_guardar(text, jsonb), public.cfx_modulo_negocio_admin(text), public.cfx_modulo_derecho_admin(uuid, text, int, text),
  public.cfx_modulos_lote(jsonb), public.cfx_modulo_oferta_guardar(jsonb), public.cfx_modulo_oferta_fin(bigint), public.cfx_modulo_cupon_guardar(jsonb),
  public.cfx_modulos_metricas(), public.cfx_modulos_transicion(boolean, int), public.cfx_tunel_modulos() from public, anon;
grant execute on function public.cfx_modulo_cupon_ver(text, text), public.cfx_modulo_cupon_usar(text, text), public.cfx_modulo_baja(text, text), public.cfx_modulo_quedarse(text),
  public.cfx_modulos_cm(), public.cfx_modulo_ficha_guardar(text, jsonb), public.cfx_modulo_negocio_admin(text), public.cfx_modulo_derecho_admin(uuid, text, int, text),
  public.cfx_modulos_lote(jsonb), public.cfx_modulo_oferta_guardar(jsonb), public.cfx_modulo_oferta_fin(bigint), public.cfx_modulo_cupon_guardar(jsonb),
  public.cfx_modulos_metricas(), public.cfx_modulos_transicion(boolean, int) to authenticated;
grant execute on function public.cfx_tunel_modulos() to anon, authenticated;
-- ---------- Chat entre personas (C14): las mismas reglas en todas las apps (módulo 'chat') ----------
-- Reglas: hasta N mensajes seguidos sin respuesta (el gancho decide N; null = sin límite, p. ej. el admin), 100 al día,
-- bloquear (ninguno de los dos escribe), reportar (le llega al admin) y borrar la conversación (para los dos).
-- Ganchos que pone cada app que usa el chat (y 'chat' en cfx_modulos_app()):
--   cfx_chat_puede(a, b) boolean         ¿a puede escribirle a b?
--   cfx_chat_seguidos(a, b) int          mensajes seguidos sin respuesta (null = sin límite)
--   cfx_chat_quien(u) jsonb              {"nombre": ..., "rol": ...} para la lista y los reportes
--   cfx_chat_aviso(para, de, texto) void push al que recibe (con el link a la conversación)
--   cfx_chat_suspender(u) void           el admin suspende una cuenta reportada
create table if not exists public.cfx_mensajes (
  id      uuid primary key default gen_random_uuid(),
  de      uuid not null references auth.users (id) on delete cascade,
  para    uuid not null references auth.users (id) on delete cascade,
  texto   text not null check (char_length(texto) between 1 and 1000),
  creado  timestamptz not null default now(),
  leido   timestamptz
);
create index if not exists cfx_mensajes_par_idx on public.cfx_mensajes (least(de, para), greatest(de, para), creado desc);
create index if not exists cfx_mensajes_para_idx on public.cfx_mensajes (para) where leido is null;
create index if not exists cfx_mensajes_de_idx on public.cfx_mensajes (de, creado);
create index if not exists cfx_mensajes_creado_idx on public.cfx_mensajes (creado);
create table if not exists public.cfx_bloqueos (
  quien   uuid not null references auth.users (id) on delete cascade,
  a       uuid not null references auth.users (id) on delete cascade,
  creado  timestamptz not null default now(),
  primary key (quien, a)
);
create table if not exists public.cfx_reportes (
  id        uuid primary key default gen_random_uuid(),
  quien     uuid not null references auth.users (id) on delete cascade,
  a         uuid not null references auth.users (id) on delete cascade,
  mensaje   uuid references public.cfx_mensajes (id) on delete set null,
  motivo    text not null,
  extracto  text not null default '',
  resuelto  boolean not null default false,
  creado    timestamptz not null default now()
);
alter table public.cfx_mensajes enable row level security;
alter table public.cfx_bloqueos enable row level security;
alter table public.cfx_reportes enable row level security;
revoke all on public.cfx_mensajes, public.cfx_bloqueos, public.cfx_reportes from anon, authenticated;

create or replace function public.cfx_msg_listo() returns uuid
language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Inicia sesión primero'; end if;
  if not public.cfx_modulo('chat') then raise exception 'El chat no está disponible en esta app'; end if;
  return auth.uid();
end $$;

create or replace function public.cfx_msg_bloqueado(p_uno uuid, p_otro uuid) returns boolean
language plpgsql stable security definer set search_path = '' as $$
begin
  return exists (select 1 from public.cfx_bloqueos x where (x.quien = p_uno and x.a = p_otro) or (x.quien = p_otro and x.a = p_uno));
end $$;

-- Cuántos me quedan seguidos con "otro": {"restantes": n, "limite": n} (null = sin límite).
create or replace function public.cfx_msg_restantes(p_otro uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare u uuid := public.cfx_msg_listo(); lim int := public.cfx_chat_seguidos(u, p_otro); n int;
begin
  if lim is null then return jsonb_build_object('restantes', null, 'limite', null); end if;
  select count(*) into n from public.cfx_mensajes m where m.de = u and m.para = p_otro
    and m.creado > coalesce((select max(x.creado) from public.cfx_mensajes x where x.de = p_otro and x.para = u), '-infinity');
  return jsonb_build_object('restantes', greatest(0, lim - n), 'limite', lim);
end $$;

-- Enviar: {"ok": true, "id", "restantes"} o {"ok": false, "error"}.
create or replace function public.cfx_msg_enviar(p_para uuid, p_texto text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare u uuid := public.cfx_msg_listo(); t text := trim(coalesce(p_texto, '')); lim int; r jsonb; i uuid;
begin
  if t = '' then return jsonb_build_object('ok', false, 'error', 'Escribe un mensaje'); end if;
  if char_length(t) > 1000 then return jsonb_build_object('ok', false, 'error', 'Máximo 1000 caracteres por mensaje'); end if;
  if p_para is null or not coalesce(public.cfx_chat_puede(u, p_para), false) then
    return jsonb_build_object('ok', false, 'error', 'No puedes escribirle a esta cuenta');
  end if;
  lim := public.cfx_chat_seguidos(u, p_para);
  -- G19: con el chat a la venta, el negocio de la conversación debe tenerlo (con soporte siempre se puede).
  if lim is not null and public.cfx_chat_seguidos(p_para, u) is not null and public.cfx_venta_activa('chat') then
    if public.cfx_negocio_cuenta(u) is not null and not public.cfx_modulo_de('chat', public.cfx_negocio_cuenta(u)) then
      return jsonb_build_object('ok', false, 'error', 'El chat es un módulo. Actívalo en Ajustes → 🧩 Módulos');
    end if;
    if public.cfx_negocio_cuenta(p_para) is not null and not public.cfx_modulo_de('chat', public.cfx_negocio_cuenta(p_para)) then
      return jsonb_build_object('ok', false, 'error', 'Esta tienda no tiene chat. Escríbele por WhatsApp');
    end if;
  end if;
  if lim is not null then
    if public.cfx_msg_bloqueado(u, p_para) then return jsonb_build_object('ok', false, 'error', 'La conversación está bloqueada'); end if;
    if (public.cfx_msg_restantes(p_para) ->> 'restantes')::int <= 0 then
      return jsonb_build_object('ok', false, 'error', case when lim = 1
        then 'Envías 1 mensaje a la vez. Espera la respuesta para escribir de nuevo.'
        else 'Ya enviaste ' || lim || ' mensajes seguidos. Espera la respuesta para escribir de nuevo.' end);
    end if;
    if (select count(*) from public.cfx_mensajes where de = u and creado > now() - interval '1 day') >= 100 then
      return jsonb_build_object('ok', false, 'error', 'Llegaste al máximo de 100 mensajes por día');
    end if;
  end if;
  insert into public.cfx_mensajes (de, para, texto) values (u, p_para, t) returning id into i;
  perform public.cfx_chat_aviso(p_para, u, t);
  r := public.cfx_msg_restantes(p_para);
  return jsonb_build_object('ok', true, 'id', i, 'restantes', r -> 'restantes');
end $$;

-- Mis conversaciones: [{otro, nombre, rol, ultimo, ultimo_at, mio, no_leidos, bloqueado}] (las 100 más recientes).
create or replace function public.cfx_msg_lista() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare u uuid := public.cfx_msg_listo();
begin
  return coalesce((with z as (select case when m.de = u then m.para else m.de end as otro, m.texto, m.creado, m.de = u as mio
                               from public.cfx_mensajes m where m.de = u or m.para = u),
                          l as (select distinct on (otro) * from z order by otro, creado desc),
                          t as (select * from l order by creado desc limit 100)
    select jsonb_agg(jsonb_build_object('otro', t.otro, 'nombre', coalesce(q.v ->> 'nombre', 'Cuenta'), 'rol', coalesce(q.v ->> 'rol', ''),
      'ultimo', t.texto, 'ultimo_at', t.creado, 'mio', t.mio,
      'no_leidos', (select count(*) from public.cfx_mensajes x where x.de = t.otro and x.para = u and x.leido is null),
      'bloqueado', exists (select 1 from public.cfx_bloqueos b where b.quien = u and b.a = t.otro)) order by t.creado desc)
    from t cross join lateral (select public.cfx_chat_quien(t.otro) as v) q), '[]');
end $$;

create or replace function public.cfx_msg_sin_leer() returns int
language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null or not public.cfx_modulo('chat') then return 0; end if;
  return (select count(*)::int from public.cfx_mensajes where para = auth.uid() and leido is null);
end $$;

-- Una conversación (las últimas 200; marca como leídos los recibidos): [{id, mio, texto, creado, leido}].
create or replace function public.cfx_msg_hilo(p_otro uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare u uuid := public.cfx_msg_listo();
begin
  update public.cfx_mensajes set leido = now() where de = p_otro and para = u and leido is null;
  return coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'mio', m.de = u, 'texto', m.texto, 'creado', m.creado, 'leido', m.leido) order by m.creado)
    from (select * from public.cfx_mensajes x where (x.de = u and x.para = p_otro) or (x.de = p_otro and x.para = u)
          order by x.creado desc limit 200) m), '[]');
end $$;

create or replace function public.cfx_msg_bloquear(p_otro uuid, p_bloquear boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare u uuid := public.cfx_msg_listo();
begin
  if p_otro is null or p_otro = u then raise exception 'Cuenta no válida'; end if;
  if p_bloquear then insert into public.cfx_bloqueos (quien, a) values (u, p_otro) on conflict do nothing;
  else delete from public.cfx_bloqueos where quien = u and a = p_otro; end if;
end $$;

create or replace function public.cfx_msg_reportar(p_mensaje uuid, p_motivo text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare u uuid := public.cfx_msg_listo(); m public.cfx_mensajes;
begin
  select * into m from public.cfx_mensajes where id = p_mensaje and para = u;
  if m.id is null then return jsonb_build_object('ok', false, 'error', 'Mensaje no encontrado'); end if;
  if (select count(*) from public.cfx_reportes where quien = u and creado > now() - interval '1 day') >= 10 then
    return jsonb_build_object('ok', false, 'error', 'Máximo 10 reportes por día');
  end if;
  insert into public.cfx_reportes (quien, a, mensaje, motivo, extracto)
  values (u, m.de, m.id, left(coalesce(nullif(trim(p_motivo), ''), 'Sin motivo'), 300), left(m.texto, 300));
  perform public.cfx_avisar_admin('🚩 Nuevo reporte en el chat', left(m.texto, 100));
  return jsonb_build_object('ok', true);
end $$;

-- Borra la conversación completa (para los dos).
create or replace function public.cfx_msg_borrar(p_otro uuid) returns int
language plpgsql security definer set search_path = '' as $$
declare u uuid := public.cfx_msg_listo(); n int;
begin
  delete from public.cfx_mensajes where (de = u and para = p_otro) or (de = p_otro and para = u);
  get diagnostics n = row_count;
  return n;
end $$;

-- Administrador: reportes sin resolver y resolverlos (descartar o suspender a la cuenta reportada).
create or replace function public.cfx_msg_reportes() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'motivo', r.motivo, 'extracto', r.extracto, 'creado', r.creado,
      'quien', coalesce(public.cfx_chat_quien(r.quien) ->> 'nombre', ''), 'a', coalesce(public.cfx_chat_quien(r.a) ->> 'nombre', ''),
      'quien_email', (select email from auth.users where id = r.quien), 'a_email', (select email from auth.users where id = r.a)) order by r.creado desc)
    from public.cfx_reportes r where not r.resuelto), '[]');
end $$;

create or replace function public.cfx_msg_resolver(p_id uuid, p_suspender boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.cfx_reportes;
begin
  perform public.super_check();
  update public.cfx_reportes set resuelto = true where id = p_id and not resuelto returning * into r;
  if r.id is null then raise exception 'El reporte ya fue atendido'; end if;
  if p_suspender then perform public.cfx_chat_suspender(r.a); end if;
  perform public.cfx_anotar('reporte chat', case when p_suspender then 'suspendida ' else 'descartado ' end || coalesce((select email from auth.users where id = r.a), ''));
end $$;

revoke all on function public.cfx_msg_listo(), public.cfx_msg_bloqueado(uuid, uuid) from public, anon, authenticated;
revoke all on function public.cfx_msg_restantes(uuid), public.cfx_msg_enviar(uuid, text), public.cfx_msg_lista(), public.cfx_msg_sin_leer(),
  public.cfx_msg_hilo(uuid), public.cfx_msg_bloquear(uuid, boolean), public.cfx_msg_reportar(uuid, text), public.cfx_msg_borrar(uuid),
  public.cfx_msg_reportes(), public.cfx_msg_resolver(uuid, boolean) from public, anon;
grant execute on function public.cfx_msg_restantes(uuid), public.cfx_msg_enviar(uuid, text), public.cfx_msg_lista(), public.cfx_msg_sin_leer(),
  public.cfx_msg_hilo(uuid), public.cfx_msg_bloquear(uuid, boolean), public.cfx_msg_reportar(uuid, text), public.cfx_msg_borrar(uuid),
  public.cfx_msg_reportes(), public.cfx_msg_resolver(uuid, boolean) to authenticated;

-- ---------- G128 💬 Chat DEL PEDIDO (hilo ligado a una referencia, no aparece en Mensajes) ----------
-- Solo para clientes CON cuenta y su tienda. Sin cuenta: el enlace /r/ + WhatsApp. Es parte del pedido (no es el módulo 'chat').
-- A los 7 días de cerrado el pedido se borran sus mensajes (cron diario 'cfx-hilos'); el pedido queda como registro.
-- Ganchos que pone cada app que lo usa (sin ganchos todo responde "no disponible"):
--   cfx_hilo_app(ref, u) jsonb   {"ok": bool, "tienda": bool, "cerrado": timestamptz|null, "existe": bool}
--                                 ¿u participa en el hilo ref? (u null = la limpieza pregunta si existe y cuándo cerró)
--   cfx_hilo_aviso_app(ref, de, texto) void  push al otro lado (con el link al pedido)
create table if not exists public.cfx_hilos (
  id      uuid primary key default gen_random_uuid(),
  ref     text not null check (char_length(ref) between 3 and 80),
  de      uuid not null references auth.users (id) on delete cascade,
  tienda  boolean not null default false,
  texto   text not null check (char_length(texto) between 1 and 1000),
  creado  timestamptz not null default now(),
  leido   timestamptz
);
create index if not exists cfx_hilos_ref_idx on public.cfx_hilos (ref, creado);
create index if not exists cfx_hilos_de_idx on public.cfx_hilos (de, creado);
alter table public.cfx_hilos enable row level security;
revoke all on public.cfx_hilos from anon, authenticated;

create or replace function public.cfx_hilo_quien(p_ref text, u uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare r jsonb;
begin
  if to_regprocedure('public.cfx_hilo_app(text,uuid)') is null or coalesce(p_ref, '') = '' then return jsonb_build_object('ok', false, 'existe', false); end if;
  execute 'select public.cfx_hilo_app($1, $2)' into r using left(p_ref, 80), u;
  return coalesce(r, jsonb_build_object('ok', false, 'existe', false));
end $$;

-- Ver el hilo (marca como leídos los del otro lado): {"ok", "abierto", "mensajes": [{id, mio, tienda, texto, creado, leido}]}.
create or replace function public.cfx_hilo_ver(p_ref text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare q jsonb := public.cfx_hilo_quien(p_ref, auth.uid()); t boolean;
begin
  if auth.uid() is null or not coalesce((q ->> 'ok')::boolean, false) then return jsonb_build_object('ok', false, 'error', 'Chat no disponible para este pedido'); end if;
  t := coalesce((q ->> 'tienda')::boolean, false);
  update public.cfx_hilos set leido = now() where ref = p_ref and tienda <> t and leido is null;
  return jsonb_build_object('ok', true, 'abierto', q ->> 'cerrado' is null, 'cerrado', q -> 'cerrado',
    'mensajes', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'mio', m.de = auth.uid(), 'tienda', m.tienda, 'texto', m.texto,
      'creado', m.creado, 'leido', m.leido) order by m.creado)
      from (select * from public.cfx_hilos where ref = p_ref order by creado desc limit 200) m), '[]'));
end $$;

-- Escribir: hasta 1000 caracteres, 60 al día por persona y 200 por pedido. Se puede hasta que se borra (7 días después de cerrar).
create or replace function public.cfx_hilo_enviar(p_ref text, p_texto text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare q jsonb := public.cfx_hilo_quien(p_ref, auth.uid()); t text := trim(coalesce(p_texto, '')); i uuid;
begin
  if auth.uid() is null or not coalesce((q ->> 'ok')::boolean, false) then return jsonb_build_object('ok', false, 'error', 'Chat no disponible para este pedido'); end if;
  if t = '' then return jsonb_build_object('ok', false, 'error', 'Escribe un mensaje'); end if;
  if char_length(t) > 1000 then return jsonb_build_object('ok', false, 'error', 'Máximo 1000 caracteres por mensaje'); end if;
  if (q ->> 'cerrado') is not null and (q ->> 'cerrado')::timestamptz < now() - interval '7 days' then
    return jsonb_build_object('ok', false, 'error', 'Este pedido cerró hace más de 7 días');
  end if;
  if (select count(*) from public.cfx_hilos where de = auth.uid() and creado > now() - interval '1 day') >= 60 then
    return jsonb_build_object('ok', false, 'error', 'Llegaste al máximo de 60 mensajes por día');
  end if;
  if (select count(*) from public.cfx_hilos where ref = p_ref) >= 200 then
    return jsonb_build_object('ok', false, 'error', 'Este pedido llegó a 200 mensajes: sigue por WhatsApp');
  end if;
  insert into public.cfx_hilos (ref, de, tienda, texto) values (p_ref, auth.uid(), coalesce((q ->> 'tienda')::boolean, false), t) returning id into i;
  if to_regprocedure('public.cfx_hilo_aviso_app(text,uuid,text)') is not null then
    begin execute 'select public.cfx_hilo_aviso_app($1, $2, $3)' using p_ref, auth.uid(), t; exception when others then null; end;
  end if;
  return jsonb_build_object('ok', true, 'id', i);
end $$;

-- Sin leer por hilo, para las listas: [{ref, n}] (solo los refs donde participo; máx. 300).
create or replace function public.cfx_hilos_sin_leer(p_refs text[]) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null then return '[]'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('ref', z.ref, 'n', z.n)) from (
    select r.ref, (select count(*)::int from public.cfx_hilos h where h.ref = r.ref and h.leido is null and h.tienda <> (w.q ->> 'tienda')::boolean) n
    from (select distinct x as ref from unnest((coalesce(p_refs, '{}'::text[]))[1:300]) x
          where exists (select 1 from public.cfx_hilos h where h.ref = x and h.leido is null)) r
    cross join lateral (select public.cfx_hilo_quien(r.ref, auth.uid()) q) w
    where coalesce((w.q ->> 'ok')::boolean, false)) z where z.n > 0), '[]');
end $$;

-- Cada noche: borra los mensajes de pedidos cerrados hace más de 7 días (o que ya no existen).
create or replace function public.cfx_hilos_limpiar() returns int
language plpgsql security definer set search_path = '' as $$
declare r text; q jsonb; n int := 0; k int;
begin
  for r in select distinct ref from public.cfx_hilos loop
    q := public.cfx_hilo_quien(r, null);
    if not coalesce((q ->> 'existe')::boolean, false) or ((q ->> 'cerrado') is not null and (q ->> 'cerrado')::timestamptz < now() - interval '7 days') then
      delete from public.cfx_hilos where ref = r;
      get diagnostics k = row_count; n := n + k;
    end if;
  end loop;
  return n;
end $$;
revoke all on function public.cfx_hilo_quien(text, uuid), public.cfx_hilos_limpiar() from public, anon, authenticated;
revoke all on function public.cfx_hilo_ver(text), public.cfx_hilo_enviar(text, text), public.cfx_hilos_sin_leer(text[]) from public, anon;
grant execute on function public.cfx_hilo_ver(text), public.cfx_hilo_enviar(text, text), public.cfx_hilos_sin_leer(text[]) to authenticated;
do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'cfx-hilos';
  perform cron.schedule('cfx-hilos', '52 7 * * *', 'select public.cfx_hilos_limpiar()');
exception when others then
  raise notice 'Limpieza del chat de pedidos no programada (%).', sqlerrm;
end $$;
-- ---------- Calificaciones en dos direcciones (C15): el cliente califica al negocio y el negocio al cliente (módulo 'calificaciones') ----------
-- Una calificación por "ref" (pedido, reserva, arriendo…) y por lado. Estrellas 1-5 y comentario opcional (300).
-- Gancho que pone cada app que las usa (y 'calificaciones' en cfx_modulos_app()):
--   cfx_calif_ref(ref, u) jsonb   quién califica esa ref: {"ref": text, "negocio": uuid, "cliente": uuid|null, "cliente_ref": text|null, "de_negocio": bool}
--                                 ("ref" = la referencia de verdad, p. ej. el id del pedido cuando llega su token)
--                                 o {"error": "..."} (no existe, aún no se puede, no es tuyo). u puede ser null (invitado con token).
-- Para mostrar: cfx_calif_negocio(n) y cfx_calif_cliente(c, ref) → {"promedio", "total"}; cfx_calif_hecha(ref, de_negocio).
-- Si el módulo está apagado no se califica, los promedios vuelven null y cfx_calif_hecha dice true (no aparece "Califica").
create table if not exists public.cfx_calificaciones (
  ref          text not null,
  de_negocio   boolean not null,
  negocio_id   uuid not null,
  cliente_id   uuid references auth.users (id) on delete set null,
  cliente_ref  text,
  estrellas    int not null check (estrellas between 1 and 5),
  comentario   text not null default '' check (char_length(comentario) <= 300),
  creado       timestamptz not null default now(),
  primary key (ref, de_negocio)
);
create index if not exists cfx_calif_negocio_idx on public.cfx_calificaciones (negocio_id) where not de_negocio;
create index if not exists cfx_calif_cliente_idx on public.cfx_calificaciones (cliente_id) where de_negocio;
create index if not exists cfx_calif_cref_idx on public.cfx_calificaciones (cliente_ref) where de_negocio and cliente_ref is not null;
alter table public.cfx_calificaciones enable row level security;
revoke all on public.cfx_calificaciones from anon, authenticated;

-- Calificar: {"ok": true} o {"ok": false, "error"}.
create or replace function public.cfx_calificar(p_ref text, p_estrellas int, p_comentario text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r jsonb;
begin
  if not public.cfx_modulo('calificaciones') then return jsonb_build_object('ok', false, 'error', 'Las calificaciones no están disponibles'); end if;
  if p_estrellas is null or p_estrellas < 1 or p_estrellas > 5 then return jsonb_build_object('ok', false, 'error', 'Elige de 1 a 5 estrellas'); end if;
  if coalesce(trim(p_ref), '') = '' then return jsonb_build_object('ok', false, 'error', 'No encontrado'); end if;
  r := public.cfx_calif_ref(p_ref, auth.uid());
  if r is null or r ? 'error' or r ->> 'negocio' is null then return jsonb_build_object('ok', false, 'error', coalesce(r ->> 'error', 'No encontrado')); end if;
  if not public.cfx_modulo_de('calificaciones', (r ->> 'negocio')::uuid) then return jsonb_build_object('ok', false, 'error', 'Las calificaciones no están disponibles'); end if;
  insert into public.cfx_calificaciones (ref, de_negocio, negocio_id, cliente_id, cliente_ref, estrellas, comentario)
  values (coalesce(r ->> 'ref', p_ref), coalesce((r ->> 'de_negocio')::boolean, false), (r ->> 'negocio')::uuid, (r ->> 'cliente')::uuid,
          nullif(left(r ->> 'cliente_ref', 60), ''), p_estrellas, left(trim(coalesce(p_comentario, '')), 300))
  on conflict (ref, de_negocio) do nothing;
  if not found then return jsonb_build_object('ok', false, 'error', 'Ya fue calificado'); end if;
  -- G205 c ⭐ cliente feliz (4-5 ★): el link de Google del negocio si tiene el módulo 'resenas' (CFX_RESENAS.pedir lo muestra).
  return jsonb_build_object('ok', true, 'google', case when p_estrellas >= 4 and not coalesce((r ->> 'de_negocio')::boolean, false)
    and to_regprocedure('public.cfx_resenas_link(uuid)') is not null then public.cfx_resenas_link((r ->> 'negocio')::uuid) end);
end $$;

-- ¿Ya calificó ese lado? (con el módulo apagado: true, para no pedirlo)
create or replace function public.cfx_calif_hecha(p_ref text, p_de_negocio boolean) returns boolean
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.cfx_modulo('calificaciones') then return true; end if;
  if public.cfx_venta_activa('calificaciones') and not coalesce(public.cfx_modulo_de('calificaciones', (public.cfx_calif_ref(p_ref, auth.uid()) ->> 'negocio')::uuid), false) then return true; end if;
  return exists (select 1 from public.cfx_calificaciones where ref = p_ref and de_negocio = p_de_negocio);
end $$;

-- Lo que los clientes dicen del negocio.
create or replace function public.cfx_calif_negocio(p_negocio uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.cfx_modulo_de('calificaciones', p_negocio) then return null; end if;
  return (select jsonb_build_object('promedio', round(avg(estrellas), 1), 'total', count(*))
          from public.cfx_calificaciones where negocio_id = p_negocio and not de_negocio);
end $$;

-- Lo que los negocios dicen del cliente (por su cuenta o, si es invitado, por su referencia: teléfono…).
create or replace function public.cfx_calif_cliente(p_cliente uuid, p_cliente_ref text default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.cfx_modulo_mio('calificaciones') or (p_cliente is null and coalesce(p_cliente_ref, '') = '') then return null; end if;
  return (select jsonb_build_object('promedio', round(avg(estrellas), 1), 'total', count(*))
          from public.cfx_calificaciones where de_negocio
            and ((p_cliente is not null and cliente_id = p_cliente) or (p_cliente is null and cliente_ref = p_cliente_ref)));
end $$;

-- Al borrar un negocio o una ref (lo llama la app).
create or replace function public.cfx_calif_borrar(p_negocio uuid, p_ref text default null) returns void
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.cfx_calificaciones where negocio_id = p_negocio and (p_ref is null or ref = p_ref);
end $$;

revoke all on function public.cfx_calif_hecha(text, boolean), public.cfx_calif_negocio(uuid), public.cfx_calif_cliente(uuid, text),
  public.cfx_calif_borrar(uuid, text) from public, anon, authenticated;
revoke all on function public.cfx_calificar(text, int, text) from public;
grant execute on function public.cfx_calificar(text, int, text) to anon, authenticated;
-- ---------- Cupones del negocio y tarjeta de sellos (C16): módulos 'cupones' y 'sellos' ----------
-- OJO: no son los cupones del Premium (cfx_cupones / cfx_cupon_ver, los crea el admin). Estos los crea cada negocio para SUS clientes.
-- Ganchos que pone cada app que los usa (y 'cupones' / 'sellos' en cfx_modulos_app()):
--   cfx_fid_dueno(u) uuid                  negocio que administra la cuenta u (null = no es negocio)
--   cfx_fid_activo(negocio, modulo) bool   ¿el plan del negocio incluye ese módulo? (p. ej. solo Pro)
--   cfx_fid_cliente(u, negocio) bool       ¿u es cliente de ese negocio? (ve sus sellos y prueba cupones)
--   cfx_sellos_aviso(negocio, cliente, premio) void   push al cliente que completó la tarjeta
-- La app usa, dentro de sus funciones: cfx_desc_pct + cfx_desc_usar (al crear el pedido), cfx_sello_sumar (al entregar)
-- y cfx_sellos_cfg_de (para mostrar la tarjeta). cfx_fid_borrar al borrar un negocio.
create table if not exists public.cfx_descuentos (
  id          uuid primary key default gen_random_uuid(),
  owner_id    uuid not null,
  codigo      text not null check (codigo ~ '^[A-Z0-9]{3,20}$'),
  porcentaje  int not null check (porcentaje between 1 and 90),
  hasta       date,
  activo      boolean not null default true,
  usos        int not null default 0,
  creado      timestamptz not null default now(),
  unique (owner_id, codigo)
);
create table if not exists public.cfx_sellos_cfg (
  owner_id  uuid primary key,
  meta      int not null check (meta between 2 and 30),
  premio    text check (char_length(premio) <= 80),
  creado    timestamptz not null default now()
);
create table if not exists public.cfx_sellos (
  negocio_id  uuid not null,
  cliente_id  uuid not null references auth.users (id) on delete cascade,
  cantidad    int not null default 0,
  premios     int not null default 0,
  actualizado timestamptz not null default now(),
  primary key (negocio_id, cliente_id)
);
create index if not exists cfx_sellos_cliente_idx on public.cfx_sellos (cliente_id);
alter table public.cfx_descuentos enable row level security;
alter table public.cfx_sellos_cfg enable row level security;
alter table public.cfx_sellos enable row level security;
revoke all on public.cfx_descuentos, public.cfx_sellos_cfg, public.cfx_sellos from anon, authenticated;

create or replace function public.cfx_desc_codigo(p_codigo text) returns text
language sql immutable set search_path = '' as $$ select upper(regexp_replace(coalesce(p_codigo, ''), '[^A-Za-z0-9]', '', 'g')) $$;

-- El negocio de la cuenta, si el módulo está prendido y su plan lo incluye.
create or replace function public.cfx_fid_mio(p_modulo text) returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare n uuid;
begin
  if not public.cfx_modulo(p_modulo) then
    raise exception '% no está disponible en esta app', case p_modulo when 'cupones' then 'Los cupones' else 'La tarjeta de sellos' end;
  end if;
  n := public.cfx_fid_dueno(auth.uid());
  if n is null then raise exception 'Solo el negocio'; end if;
  if public.cfx_venta_on() then
    if not public.cfx_modulo_de(p_modulo, n) then
      raise exception '% Actívalo en Ajustes → 🧩 Módulos', case p_modulo when 'cupones' then 'Los cupones son un módulo.' else 'La tarjeta de sellos es un módulo.' end;
    end if;
  elsif not coalesce(public.cfx_fid_activo(n, p_modulo), false) then
    raise exception '% de la versión Pro', case p_modulo when 'cupones' then 'Los cupones son' else 'La tarjeta de sellos es' end;
  end if;
  return n;
end $$;

-- ¿El negocio puede usar el módulo ahora? (prendido + su plan)
create or replace function public.cfx_fid_ok(p_negocio uuid, p_modulo text) returns boolean
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_negocio is null or not public.cfx_modulo(p_modulo) then return false; end if;
  if public.cfx_venta_on() then return public.cfx_modulo_de(p_modulo, p_negocio); end if;
  return coalesce(public.cfx_fid_activo(p_negocio, p_modulo), false);
end $$;

-- ---------- Cupones ----------
create or replace function public.cfx_desc_guardar(p_codigo text, p_porcentaje int, p_hasta date) returns void
language plpgsql security definer set search_path = '' as $$
declare n uuid := public.cfx_fid_mio('cupones'); c text := public.cfx_desc_codigo(p_codigo);
begin
  if length(c) < 3 or length(c) > 20 then raise exception 'El código debe tener entre 3 y 20 letras o números'; end if;
  if p_porcentaje is null or p_porcentaje < 1 or p_porcentaje > 90 then raise exception 'El descuento debe ser entre 1 y 90 por ciento'; end if;
  if (select count(*) from public.cfx_descuentos where owner_id = n) >= 50
     and not exists (select 1 from public.cfx_descuentos where owner_id = n and codigo = c) then raise exception 'Máximo 50 cupones'; end if;
  insert into public.cfx_descuentos (owner_id, codigo, porcentaje, hasta) values (n, c, p_porcentaje, p_hasta)
  on conflict (owner_id, codigo) do update set porcentaje = excluded.porcentaje, hasta = excluded.hasta, activo = true;
end $$;

create or replace function public.cfx_desc_borrar(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.cfx_descuentos where id = p_id and owner_id = public.cfx_fid_dueno(auth.uid());
end $$;

-- Mis cupones: [{id, codigo, porcentaje, hasta, activo, usos}]
create or replace function public.cfx_desc_lista() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare n uuid := public.cfx_fid_mio('cupones');
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'codigo', c.codigo, 'porcentaje', c.porcentaje, 'hasta', c.hasta,
    'activo', c.activo, 'usos', c.usos) order by c.creado desc) from public.cfx_descuentos c where c.owner_id = n), '[]');
end $$;

-- Porcentaje de un cupón vigente (null = no sirve). Interna: la app la usa al armar el pedido.
create or replace function public.cfx_desc_pct(p_negocio uuid, p_codigo text) returns int
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.cfx_fid_ok(p_negocio, 'cupones') then return null; end if;
  return (select c.porcentaje from public.cfx_descuentos c
          where c.owner_id = p_negocio and c.codigo = public.cfx_desc_codigo(p_codigo) and c.activo and (c.hasta is null or c.hasta >= current_date));
end $$;

-- Suma un uso (la app la llama cuando el pedido ya quedó guardado).
create or replace function public.cfx_desc_usar(p_negocio uuid, p_codigo text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.cfx_descuentos set usos = usos + 1 where owner_id = p_negocio and codigo = public.cfx_desc_codigo(p_codigo);
end $$;

-- El cliente prueba un cupón: devuelve el porcentaje o avisa que no sirve.
create or replace function public.cfx_desc_validar(p_negocio uuid, p_codigo text) returns int
language plpgsql stable security definer set search_path = '' as $$
declare pct int;
begin
  if not public.cfx_modulo('cupones') then raise exception 'Cupón no válido o vencido'; end if;
  if not coalesce(public.cfx_fid_cliente(auth.uid(), p_negocio), false) then raise exception 'Sin permiso'; end if;
  pct := public.cfx_desc_pct(p_negocio, p_codigo);
  if pct is null then raise exception 'Cupón no válido o vencido'; end if;
  return pct;
end $$;

-- ---------- Tarjeta de sellos ----------
-- El negocio la arma (meta 2-30 y premio) o la apaga (meta null).
create or replace function public.cfx_sellos_guardar(p_meta int, p_premio text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n uuid;
begin
  if p_meta is null then
    n := public.cfx_fid_dueno(auth.uid());
    if n is null then raise exception 'Solo el negocio'; end if;
    delete from public.cfx_sellos_cfg where owner_id = n;
    return null;
  end if;
  n := public.cfx_fid_mio('sellos');
  if p_meta < 2 or p_meta > 30 then raise exception 'La tarjeta debe tener entre 2 y 30 sellos'; end if;
  insert into public.cfx_sellos_cfg (owner_id, meta, premio) values (n, p_meta, nullif(left(trim(coalesce(p_premio, '')), 80), ''))
  on conflict (owner_id) do update set meta = excluded.meta, premio = excluded.premio;
  return public.cfx_sellos_cfg_de(n);
end $$;

-- La tarjeta del negocio {meta, premio} (null = no tiene, módulo apagado o su plan no la incluye).
create or replace function public.cfx_sellos_cfg_de(p_negocio uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.cfx_fid_ok(p_negocio, 'sellos') then return null; end if;
  return (select jsonb_build_object('meta', c.meta, 'premio', c.premio) from public.cfx_sellos_cfg c where c.owner_id = p_negocio);
end $$;

-- Mis sellos en un negocio: {cantidad, premios, meta, premio} o null.
create or replace function public.cfx_sellos_mios(p_negocio uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare c jsonb := public.cfx_sellos_cfg_de(p_negocio);
begin
  if c is null then return null; end if;
  if not coalesce(public.cfx_fid_cliente(auth.uid(), p_negocio), false) then return null; end if;
  return c || coalesce((select jsonb_build_object('cantidad', s.cantidad, 'premios', s.premios) from public.cfx_sellos s
                        where s.negocio_id = p_negocio and s.cliente_id = auth.uid()), jsonb_build_object('cantidad', 0, 'premios', 0));
end $$;

-- Suma un sello (al entregar una compra). Al llegar a la meta: vuelve a 0, suma un premio y avisa. Devuelve {cantidad, premio} o null.
create or replace function public.cfx_sello_sumar(p_negocio uuid, p_cliente uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c jsonb := public.cfx_sellos_cfg_de(p_negocio); s public.cfx_sellos;
begin
  if c is null or p_cliente is null then return null; end if;
  insert into public.cfx_sellos (negocio_id, cliente_id, cantidad) values (p_negocio, p_cliente, 1)
  on conflict (negocio_id, cliente_id) do update set cantidad = public.cfx_sellos.cantidad + 1, actualizado = now() returning * into s;
  if s.cantidad >= (c ->> 'meta')::int then
    update public.cfx_sellos set cantidad = 0, premios = premios + 1 where negocio_id = p_negocio and cliente_id = p_cliente;
    perform public.cfx_sellos_aviso(p_negocio, p_cliente, c ->> 'premio');
    return jsonb_build_object('cantidad', 0, 'premio', true);
  end if;
  return jsonb_build_object('cantidad', s.cantidad, 'premio', false);
end $$;

-- Al borrar un negocio (lo llama la app): sus cupones, su tarjeta y los sellos de sus clientes.
create or replace function public.cfx_fid_borrar(p_negocio uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.cfx_descuentos where owner_id = p_negocio;
  delete from public.cfx_sellos_cfg where owner_id = p_negocio;
  delete from public.cfx_sellos where negocio_id = p_negocio;
end $$;

revoke all on function public.cfx_desc_codigo(text), public.cfx_fid_mio(text), public.cfx_fid_ok(uuid, text), public.cfx_desc_pct(uuid, text),
  public.cfx_desc_usar(uuid, text), public.cfx_sellos_cfg_de(uuid), public.cfx_sello_sumar(uuid, uuid), public.cfx_fid_borrar(uuid)
  from public, anon, authenticated;
revoke all on function public.cfx_desc_guardar(text, int, date), public.cfx_desc_borrar(uuid), public.cfx_desc_lista(), public.cfx_desc_validar(uuid, text),
  public.cfx_sellos_guardar(int, text), public.cfx_sellos_mios(uuid) from public, anon;
grant execute on function public.cfx_desc_guardar(text, int, date), public.cfx_desc_borrar(uuid), public.cfx_desc_lista(), public.cfx_desc_validar(uuid, text),
  public.cfx_sellos_guardar(int, text), public.cfx_sellos_mios(uuid) to authenticated;
-- ---------- 🛒 Carrito y 🚚 despacho (C17) ----------
-- Carrito guardado en la nube (para recordarle al cliente lo que dejó) y el cálculo del despacho por comuna y al resto de Chile (2.58).
-- Ganchos que pone cada app que lo usa (y 'carrito' en cfx_modulos_app() para el recordatorio):
--   cfx_carrito_puede(u, negocio) bool           ¿u puede guardar carrito en ese negocio? (es su cliente, puede comprar)
--   cfx_carrito_aviso(cliente, negocio, n) bool  manda el recordatorio (push); false = no corresponde (plan, vacaciones…)
-- La app usa: cfx_carrito_vaciar (al crear el pedido), cfx_carritos_recordar (pg_cron, cada hora), cfx_carrito_borrar (al borrar una cuenta).
-- Despacho (sin tabla: cada app guarda su { retiro, gratis_desde, zonas: [{comuna, precio}] } donde quiera):
--   cfx_despacho_limpio(p) → la misma config revisada (o error claro) · cfx_despacho_costo(cfg, entrega, direccion, monto) → {costo, comuna} o {error}
create table if not exists public.cfx_carritos (
  cliente     uuid not null references auth.users (id) on delete cascade,
  negocio     uuid not null,
  items       jsonb not null default '[]'::jsonb,
  actualizado timestamptz not null default now(),
  avisado     timestamptz,
  primary key (cliente, negocio)
);
create index if not exists cfx_carritos_negocio_idx on public.cfx_carritos (negocio);
create index if not exists cfx_carritos_aviso_idx on public.cfx_carritos (actualizado) where avisado is null;
alter table public.cfx_carritos enable row level security;
revoke all on public.cfx_carritos from anon, authenticated;

-- El cliente guarda su carrito (hasta 50 productos). Vacío = se borra.
create or replace function public.cfx_carrito_guardar(p_negocio uuid, p_items jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare l jsonb := '[]'::jsonb; it jsonb; ok boolean := false;
begin
  if auth.uid() is null or p_negocio is null or to_regprocedure('public.cfx_carrito_puede(uuid,uuid)') is null then return; end if;
  execute 'select public.cfx_carrito_puede($1, $2)' into ok using auth.uid(), p_negocio;
  if not coalesce(ok, false) or jsonb_typeof(coalesce(p_items, '[]'::jsonb)) <> 'array' then return; end if;
  for it in select * from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) limit 50 loop
    continue when jsonb_typeof(it) <> 'object' or coalesce(it ->> 'clave', '') = '';
    l := l || jsonb_build_object('clave', left(it ->> 'clave', 60), 'cant', least(greatest(coalesce((it ->> 'cant')::int, 1), 1), 99), 'nombre', left(it ->> 'nombre', 80));
  end loop;
  if jsonb_array_length(l) = 0 then
    delete from public.cfx_carritos where cliente = auth.uid() and negocio = p_negocio;
  else
    insert into public.cfx_carritos (cliente, negocio, items) values (auth.uid(), p_negocio, l)
    on conflict (cliente, negocio) do update set items = excluded.items, actualizado = now(), avisado = null
      where public.cfx_carritos.items is distinct from excluded.items;
  end if;
end $$;

create or replace function public.cfx_carrito_vaciar(p_cliente uuid, p_negocio uuid) returns void
language sql security definer set search_path = '' as $$ delete from public.cfx_carritos where cliente = p_cliente and negocio = p_negocio $$;
create or replace function public.cfx_carrito_borrar(p_cuenta uuid) returns void
language sql security definer set search_path = '' as $$ delete from public.cfx_carritos where cliente = p_cuenta or negocio = p_cuenta $$;

-- Cada hora: carritos sin pedir de hace más de 20 horas (y menos de 4 días) reciben UN aviso, de 10 a 20 h de Chile.
create or replace function public.cfx_carritos_recordar() returns int
language plpgsql security definer set search_path = '' as $$
declare r record; n int := 0; ok boolean; h int := extract(hour from now() at time zone 'America/Santiago');
begin
  if h < 10 or h > 20 or not public.cfx_modulo('carrito') or to_regprocedure('public.cfx_carrito_aviso(uuid,uuid,integer)') is null then return 0; end if;
  for r in select * from public.cfx_carritos where avisado is null and actualizado < now() - interval '20 hours' and actualizado > now() - interval '4 days' limit 500 loop
    if not public.cfx_modulo_de('carrito', r.negocio) then  -- G19: la tienda no tiene el módulo (no se vuelve a revisar)
      update public.cfx_carritos set avisado = now() where cliente = r.cliente and negocio = r.negocio; continue;
    end if;
    execute 'select public.cfx_carrito_aviso($1, $2, $3)' into ok using r.cliente, r.negocio, jsonb_array_length(r.items);
    update public.cfx_carritos set avisado = now() where cliente = r.cliente and negocio = r.negocio;
    if coalesce(ok, false) then n := n + 1; end if;
  end loop;
  return n;
end $$;

-- ---------- Despacho por comuna ----------
create or replace function public.cfx_comuna_norm(t text) returns text
language sql immutable set search_path = '' as $$ select lower(trim(translate(coalesce(t, ''), 'ÁÉÍÓÚÜÑáéíóúüñ', 'AEIOUUNaeiouun'))) $$;

create or replace function public.cfx_despacho_limpio(p jsonb) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare z jsonb; l jsonb := '[]'::jsonb; vistas text[] := '{}'; rm text;
begin
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Datos no válidos'; end if;
  for z in select * from jsonb_array_elements(case when jsonb_typeof(p -> 'zonas') = 'array' then p -> 'zonas' else '[]'::jsonb end) loop
    if coalesce(trim(z ->> 'comuna'), '') = '' then continue; end if;
    if length(z ->> 'comuna') > 40 then raise exception 'Nombre de comuna muy largo'; end if;
    if coalesce((z ->> 'precio')::numeric, -1) not between 0 and 200000 then raise exception 'El despacho a % debe costar entre $0 y $200.000', z ->> 'comuna'; end if;
    if public.cfx_comuna_norm(z ->> 'comuna') = any (vistas) then raise exception 'La comuna % está repetida', z ->> 'comuna'; end if;
    vistas := vistas || public.cfx_comuna_norm(z ->> 'comuna');
    l := l || jsonb_build_object('comuna', trim(z ->> 'comuna'), 'precio', round((z ->> 'precio')::numeric));
  end loop;
  if jsonb_array_length(l) > 80 then raise exception 'Máximo 80 comunas'; end if;
  -- Resto de Chile (regiones y comunas que no están en la lista): 'no' | 'fijo' (un precio) | 'por_pagar' (lo paga quien recibe al courier).
  -- G102 b 'courier' = la app cotiza con el courier (Despega: Chilexpress); precio = respaldo si el courier no responde (0 = por pagar).
  rm := coalesce(nullif(p #>> '{resto,modo}', ''), 'no');
  if rm not in ('no', 'fijo', 'por_pagar', 'courier') then raise exception 'Elige cómo despachas al resto de Chile'; end if;
  if rm = 'fijo' and coalesce((p #>> '{resto,precio}')::numeric, -1) not between 0 and 200000 then raise exception 'El despacho al resto de Chile debe costar entre $0 y $200.000'; end if;
  if rm = 'courier' and coalesce((p #>> '{resto,precio}')::numeric, 0) not between 0 and 200000 then raise exception 'El precio de respaldo debe ser entre $0 y $200.000'; end if;
  if not coalesce((p ->> 'retiro')::boolean, true) and jsonb_array_length(l) = 0 and rm = 'no' then raise exception 'Activa el retiro en tienda o agrega al menos una comuna de despacho'; end if;
  if coalesce((p ->> 'gratis_desde')::numeric, 0) not between 0 and 10000000 then raise exception 'Monto de despacho gratis no válido'; end if;
  return jsonb_build_object('retiro', coalesce((p ->> 'retiro')::boolean, true), 'gratis_desde', round(coalesce((p ->> 'gratis_desde')::numeric, 0)), 'zonas', l,
    'resto', jsonb_build_object('modo', rm, 'precio', case when rm in ('fijo', 'courier') then round(coalesce((p #>> '{resto,precio}')::numeric, 0)) else 0 end));
end $$;

-- La comuna va al final de la dirección ("…, Ñuñoa"). Sin zonas ni resto de Chile: se coordina con el negocio ($0 aquí).
-- Comuna fuera de la lista: con resto 'fijo' cobra ese precio; con 'por_pagar' $0 y por_pagar = true (lo paga quien recibe); con 'courier' la app cotiza (G102 b).
create or replace function public.cfx_despacho_costo(p_cfg jsonb, p_entrega text, p_direccion text, p_monto numeric) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare c jsonb := coalesce(p_cfg, '{}'::jsonb); com text; z jsonb; rm text := coalesce(nullif(p_cfg #>> '{resto,modo}', ''), 'no'); orig text;
  gratis boolean := coalesce((p_cfg ->> 'gratis_desde')::numeric, 0) > 0 and p_monto >= (p_cfg ->> 'gratis_desde')::numeric;
begin
  if p_entrega is distinct from 'despacho' or (jsonb_array_length(coalesce(c -> 'zonas', '[]'::jsonb)) = 0 and rm = 'no') then return jsonb_build_object('costo', 0, 'comuna', null); end if;
  orig := left(trim(regexp_replace(coalesce(p_direccion, ''), '^.*,', '')), 60);
  com := public.cfx_comuna_norm(orig);
  select e into z from jsonb_array_elements(coalesce(c -> 'zonas', '[]'::jsonb)) e where public.cfx_comuna_norm(e ->> 'comuna') = com limit 1;
  if z is null then
    if com = '' or position(',' in coalesce(p_direccion, '')) = 0 then return jsonb_build_object('error', 'Escribe la dirección y la comuna de despacho'); end if;
    if rm = 'fijo' then return jsonb_build_object('comuna', orig, 'costo', case when gratis then 0 else greatest(0, coalesce((c #>> '{resto,precio}')::numeric, 0)) end); end if;
    if rm = 'por_pagar' then return jsonb_build_object('comuna', orig, 'costo', 0, 'por_pagar', true); end if;
    -- 'courier': la app reemplaza el costo con la tarifa (cotizar = true). Si la app no cotiza, vale el respaldo (o por pagar si es $0).
    if rm = 'courier' then return jsonb_build_object('comuna', orig, 'cotizar', not gratis, 'respaldo', greatest(0, coalesce((c #>> '{resto,precio}')::numeric, 0)),
      'costo', case when gratis then 0 else greatest(0, coalesce((c #>> '{resto,precio}')::numeric, 0)) end,
      'por_pagar', not gratis and coalesce((c #>> '{resto,precio}')::numeric, 0) = 0); end if;
    return jsonb_build_object('error', 'Esta tienda no despacha a esa comuna. Elige otra comuna o retiro en tienda.');
  end if;
  return jsonb_build_object('comuna', z ->> 'comuna', 'costo', case when gratis then 0 else greatest(0, coalesce((z ->> 'precio')::numeric, 0)) end);
end $$;

-- G96 🛒 Carritos olvidados (módulo 'carrito'): el negocio ve quién dejó productos sin pedir y le escribe por WhatsApp con un toque.
-- Gancho de la app: cfx_carrito_contacto_app(cliente uuid, negocio uuid) → {"nombre", "tel"} (null = no mostrar a ese cliente).
alter table public.cfx_carritos add column if not exists wa_at timestamptz;
create or replace function public.cfx_carritos_mios() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare n uuid := public.cfx_negocio_cuenta(auth.uid()); r record; c jsonb; out jsonb := '[]'::jsonb;
begin
  if n is null then raise exception 'Solo para negocios'; end if;
  if not public.cfx_modulo_de('carrito', n) then raise exception '🛒 Recordar carrito es un módulo 🧩: actívalo en Más → Mi plan y módulos'; end if;
  if to_regprocedure('public.cfx_carrito_contacto_app(uuid,uuid)') is null then return out; end if;
  for r in select * from public.cfx_carritos where negocio = n and actualizado > now() - interval '14 days' order by actualizado desc limit 100 loop
    execute 'select public.cfx_carrito_contacto_app($1, $2)' into c using r.cliente, n;
    continue when c is null;
    out := out || jsonb_build_object('cliente', r.cliente, 'nombre', c ->> 'nombre', 'tel', c ->> 'tel', 'items', r.items,
      'actualizado', r.actualizado, 'avisado', r.avisado, 'wa_at', r.wa_at);
  end loop;
  return out;
end $$;
-- Al tocar 💬 WhatsApp queda anotado (para no escribirle dos veces).
create or replace function public.cfx_carrito_wa(p_cliente uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare n uuid := public.cfx_negocio_cuenta(auth.uid());
begin
  if n is null or not public.cfx_modulo_de('carrito', n) then raise exception 'Sin permiso'; end if;
  update public.cfx_carritos set wa_at = now() where negocio = n and cliente = p_cliente;
end $$;
revoke all on function public.cfx_carritos_mios(), public.cfx_carrito_wa(uuid) from public, anon;
grant execute on function public.cfx_carritos_mios(), public.cfx_carrito_wa(uuid) to authenticated;
revoke all on function public.cfx_carrito_vaciar(uuid, uuid), public.cfx_carrito_borrar(uuid), public.cfx_carritos_recordar(), public.cfx_comuna_norm(text),
  public.cfx_despacho_limpio(jsonb), public.cfx_despacho_costo(jsonb, text, text, numeric) from public, anon, authenticated;
revoke all on function public.cfx_carrito_guardar(uuid, jsonb) from public, anon;
grant execute on function public.cfx_carrito_guardar(uuid, jsonb) to authenticated;
do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'cfx-carritos';
  perform cron.schedule('cfx-carritos', '23 * * * *', 'select public.cfx_carritos_recordar()');
exception when others then
  raise notice 'Recordatorio de carritos no programado (%).', sqlerrm;
end $$;
-- ---------- 🧹 Limpieza (C18): una sola lista para el Centro de Mando → Mis aplicaciones → ↻ → 🧹 Respaldo y limpieza ----------
-- Lo del núcleo (claves "n_…") se borra solo cada noche si la limpieza automática está prendida (por defecto sí).
-- Lo propio de cada app viene del gancho cfx_limpieza_app() → [{clave, titulo, detalle, filas}] y cfx_limpiar_app(clave) → int
-- (la app ya lo borra sola con su propio horario; aquí se puede borrar a mano).
create index if not exists cfx_registro_creado_idx on public.cfx_registro (creado);
create index if not exists cfx_errores_ultimo_idx on public.cfx_errores (ultimo);
insert into public.cfx_config (clave, valor) values ('limpieza_auto', 'true') on conflict (clave) do nothing;

create or replace function public.cfx_limpieza_nucleo() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  return jsonb_build_array(
    jsonb_build_object('clave', 'n_registro', 'titulo', 'Registro de cambios', 'detalle', 'Más de 180 días.', 'auto', true,
      'filas', (select count(*) from public.cfx_registro where creado < now() - interval '180 days')),
    jsonb_build_object('clave', 'n_errores', 'titulo', 'Errores de la app', 'detalle', 'Sin repetirse hace más de 30 días.', 'auto', true,
      'filas', (select count(*) from public.cfx_errores where ultimo < now() - interval '30 days')),
    jsonb_build_object('clave', 'n_reportes', 'titulo', 'Reportes del chat ya revisados', 'detalle', 'Más de 90 días.', 'auto', true,
      'filas', (select count(*) from public.cfx_reportes where resuelto and creado < now() - interval '90 days')),
    jsonb_build_object('clave', 'n_carritos', 'titulo', 'Carritos abandonados', 'detalle', 'Sin tocar hace más de 30 días.', 'auto', true,
      'filas', (select count(*) from public.cfx_carritos where actualizado < now() - interval '30 days')))
    -- G131 b: se borra desde el CM por la API de Storage (no por SQL); las que algo aún usa se quedan.
    || jsonb_build_array(jsonb_build_object('clave', 'n_fotos_cuentas', 'titulo', '🖼️ Fotos de cuentas borradas', 'detalle', 'En Storage; las que algo aún usa se quedan.', 'auto', false, 'storage', true,
      'filas', public.cfx_fotos_sin_cuenta_n()));
end $$;

-- G131 b: cuántas fotos hay en carpetas de cuentas que ya no existen (rápido, sin revisar tablas). Sin Storage → 0.
create or replace function public.cfx_fotos_sin_cuenta_n() returns int
language plpgsql stable security definer set search_path = '' as $$
declare n int := 0;
begin
  if to_regclass('storage.objects') is null then return 0; end if;
  execute $q$select count(*) from storage.objects o where o.bucket_id = 'vitrina'
    and split_part(o.name, '/', 1) ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    and not exists (select 1 from auth.users x where x.id::text = split_part(o.name, '/', 1))$q$ into n;
  return n;
exception when others then return 0;
end $$;
revoke all on function public.cfx_fotos_sin_cuenta_n() from public, anon, authenticated;

create or replace function public.cfx_limpiar_nucleo(p_clave text) returns int
language plpgsql security definer set search_path = '' as $$
declare n int := 0;
begin
  if p_clave = 'n_registro' then delete from public.cfx_registro where creado < now() - interval '180 days';
  elsif p_clave = 'n_errores' then delete from public.cfx_errores where ultimo < now() - interval '30 days';
  elsif p_clave = 'n_reportes' then delete from public.cfx_reportes where resuelto and creado < now() - interval '90 days';
  elsif p_clave = 'n_carritos' then delete from public.cfx_carritos where actualizado < now() - interval '30 days';
  else return 0; end if;
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function public.cfx_limpieza() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare a jsonb := '[]';
begin
  perform public.super_check();
  if to_regprocedure('public.cfx_limpieza_app()') is not null then
    execute 'select public.cfx_limpieza_app()' into a;
  end if;
  return public.cfx_limpieza_nucleo() || coalesce(a, '[]');
end $$;

create or replace function public.cfx_limpiar(p_clave text) returns int
language plpgsql security definer set search_path = '' as $$
declare n int := 0;
begin
  perform public.super_check();
  if p_clave like 'n\_%' then
    if not exists (select 1 from jsonb_array_elements(public.cfx_limpieza_nucleo()) x where x ->> 'clave' = p_clave) then raise exception 'Opción no válida'; end if;
    n := public.cfx_limpiar_nucleo(p_clave);
  elsif to_regprocedure('public.cfx_limpiar_app(text)') is not null then
    execute 'select public.cfx_limpiar_app($1)' into n using p_clave;
  else raise exception 'Opción no válida'; end if;
  perform public.cfx_anotar('limpieza', p_clave || ': ' || coalesce(n, 0) || ' borrados');
  return coalesce(n, 0);
end $$;

-- Cada noche (pg_cron 'cfx-limpieza'): borra lo del núcleo marcado "auto" y anota cuánto.
create or replace function public.cfx_limpieza_auto() returns int
language plpgsql security definer set search_path = '' as $$
declare x jsonb; n int := 0;
begin
  if not coalesce(((select valor from public.cfx_config where clave = 'limpieza_auto') #>> '{}')::boolean, true) then return 0; end if;
  for x in select * from jsonb_array_elements(public.cfx_limpieza_nucleo()) loop
    if (x ->> 'auto')::boolean and (x ->> 'filas')::int > 0 then n := n + public.cfx_limpiar_nucleo(x ->> 'clave'); end if;
  end loop;
  insert into public.cfx_salud (clave, valor, cuando) values ('limpieza', jsonb_build_object('filas', n), now())
  on conflict (clave) do update set valor = excluded.valor, cuando = excluded.cuando;
  if n > 0 then perform public.cfx_anotar('limpieza automática', n || ' filas viejas borradas'); end if;
  return n;
end $$;

-- Interruptor del Centro de Mando: { activo, ultima, filas }.
create or replace function public.cfx_limpieza_auto_ver() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return jsonb_build_object('activo', coalesce(((select valor from public.cfx_config where clave = 'limpieza_auto') #>> '{}')::boolean, true),
    'ultima', (select cuando from public.cfx_salud where clave = 'limpieza'), 'filas', (select (valor ->> 'filas')::int from public.cfx_salud where clave = 'limpieza'));
end $$;
create or replace function public.cfx_limpieza_auto_guardar(p_activo boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform public.super_check();
  insert into public.cfx_config (clave, valor) values ('limpieza_auto', to_jsonb(coalesce(p_activo, true)))
  on conflict (clave) do update set valor = excluded.valor;
  perform public.cfx_anotar('limpieza automática', case when coalesce(p_activo, true) then 'prendida' else 'apagada' end);
  return public.cfx_limpieza_auto_ver();
end $$;

revoke all on function public.cfx_limpieza_nucleo(), public.cfx_limpiar_nucleo(text), public.cfx_limpieza_auto() from public, anon, authenticated;
revoke all on function public.cfx_limpieza(), public.cfx_limpiar(text), public.cfx_limpieza_auto_ver(), public.cfx_limpieza_auto_guardar(boolean) from public, anon;
grant execute on function public.cfx_limpieza(), public.cfx_limpiar(text), public.cfx_limpieza_auto_ver(), public.cfx_limpieza_auto_guardar(boolean) to authenticated;
do $$
begin
  if to_regprocedure('public.cfx_limpieza_app()') is not null then revoke all on function public.cfx_limpieza_app() from public, anon, authenticated; end if;
  if to_regprocedure('public.cfx_limpiar_app(text)') is not null then revoke all on function public.cfx_limpiar_app(text) from public, anon, authenticated; end if;
end $$;
do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'cfx-limpieza';
  perform cron.schedule('cfx-limpieza', '40 7 * * *', 'select public.cfx_limpieza_auto()');
exception when others then
  raise notice 'Limpieza automática no programada (%).', sqlerrm;
end $$;
-- ---------- ⚡ G200 · Optimizar (CM → Control → ⚡ Optimizar): liberar espacio en las 6 apps desde un solo lugar ----------
-- Genérico: detecta solo las tablas de avisos, registros y fotos de CADA app (por nombre de tabla y columnas), sin código propio por app.
-- 🛡️ Reglas: SOLO el administrador (los socios no) · el administrador y los socios son INMUNES (nunca se borran ni ellos ni sus datos) ·
-- primero se MIRA (cfx_opt_ver, solo lee) y después se HACE (cfx_opt_hacer; lo grave pide escribir la confirmación) ·
-- cada operación deja un registro chiquito en cfx_opt_historial (qué, cuántas filas, cuánto pesaban y en qué tablas).
-- Qué (p_que): avisos_version · avisos_comprobantes · avisos (todos) · registros (actividad, errores, cargas) ·
--   fotos (compactar: quita las fotos guardadas dentro de la base en filas de más de N días; la fila queda como registro liviano) ·
--   usuario (una cuenta y todo lo suyo) · vaciar (todas las cuentas y sus datos, menos las inmunes; la configuración queda).
create table if not exists public.cfx_opt_historial (
  id bigserial primary key, cuando timestamptz not null default now(), quien text not null default '', que text not null,
  dias int not null default 0, filas bigint not null default 0, bytes bigint not null default 0, detalle jsonb not null default '{}');
alter table public.cfx_opt_historial enable row level security;
revoke all on public.cfx_opt_historial from anon, authenticated;
insert into public.cfx_config (clave, valor) values ('optimizar', '{"activo": false, "hora": 4, "avisos_dias": 30, "registros_dias": 90, "fotos_dias": 180}')
on conflict (clave) do nothing;

-- Solo el administrador: el chequeo de admin de la app y además NO socio (el socio nunca borra, G90).
create or replace function public.cfx_opt_chk() returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.super_check();
  if to_regprocedure('public.cfx_es_socio()') is not null and public.cfx_es_socio() then raise exception 'Solo el administrador puede optimizar.'; end if;
end $$;

-- 🛡️ Cuentas inmunes: quien llama (ya pasó como admin) + el admin de la app (admin_email / admin_id, según la app) + rol admin en perfiles + socios.
create or replace function public.cfx_opt_inmunes() returns uuid[]
language plpgsql stable security definer set search_path = '' as $$
declare ids uuid[] := '{}'; em text[] := '{}'; ex text[]; ri uuid[]; x uuid; t text; f text; r record;
begin
  if auth.uid() is not null then ids := ids || auth.uid(); end if;
  if to_regprocedure('public.admin_email()') is not null then
    begin execute 'select lower(public.admin_email())' into t; if t is not null then em := em || t; end if; exception when others then null; end;
  end if;
  foreach f in array array['public.admin_id()', 'public._admin_id()', 'privado.admin_id()'] loop
    if to_regprocedure(f) is not null then
      begin execute 'select ' || f into x; if x is not null then ids := ids || x; end if; exception when others then null; end;
    end if;
  end loop;
  for r in select c.table_name tb, c.column_name k from information_schema.columns c
           where c.table_schema = 'public' and c.table_name in ('profiles', 'perfiles') and c.column_name in ('role', 'rol') loop
    begin
      execute format('select coalesce(array_agg(id), ''{}'') from public.%I where lower(%I::text) in (''admin'', ''super'', ''superadmin'', ''administrador'')', r.tb, r.k) into ri;
      ids := ids || ri;
    exception when others then null; end;
  end loop;
  if to_regclass('public.cfx_socios') is not null then
    execute 'select coalesce(array_agg(lower(email)), ''{}'') from public.cfx_socios' into ex;
    em := em || ex;
  end if;
  select ids || coalesce(array_agg(u.id), '{}') into ids from auth.users u where lower(u.email) = any(em);
  return (select coalesce(array_agg(distinct v), '{}') from unnest(ids) v where v is not null);
end $$;

-- Tablas de avisos de la app (campanita): notificaciones (CM, Billetera, BiciTaller, Estaciona) · notifications (Despega) · avisos (Barbería).
create or replace function public.cfx_opt_avisos_tablas() returns table(tabla text, titulo text, cuerpo text, fecha text)
language plpgsql stable security definer set search_path = '' as $$
declare r record;
begin
  for r in select c.oid, c.relname t from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where n.nspname = 'public' and c.relkind = 'r' and c.relname in ('notificaciones', 'notifications', 'avisos') loop
    tabla := format('public.%I', r.t);
    titulo := (select a.attname from pg_attribute a where a.attrelid = r.oid and a.attnum > 0 and not a.attisdropped and a.attname in ('titulo', 'title') limit 1);
    cuerpo := coalesce((select a.attname from pg_attribute a where a.attrelid = r.oid and a.attnum > 0 and not a.attisdropped and a.attname in ('cuerpo', 'body') limit 1), titulo);
    fecha := (select a.attname from pg_attribute a where a.attrelid = r.oid and a.attnum > 0 and not a.attisdropped and a.attname in ('created_at', 'creado', 'send_at')
              order by array_position(array['created_at', 'creado', 'send_at'], a.attname::text) limit 1);
    if titulo is not null and fecha is not null then return next; end if;
  end loop;
end $$;

-- Tablas de registros (actividad, errores, cargas, intentos de clave) con su columna de fecha. cfx_salud y cfx_analisis NO (son estado, no historial).
create or replace function public.cfx_opt_registros_tablas() returns table(tabla text, fecha text)
language plpgsql stable security definer set search_path = '' as $$
declare r record; orden text[] := array['ultimo', 'creado', 'created_at', 'dia', 'updated_at', 'fecha', 'cuando'];
begin
  for r in select c.oid, n.nspname s, c.relname t from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where n.nspname in ('public', 'privado') and c.relkind = 'r'
             and c.relname in ('cfx_registro', 'cfx_errores', 'cfx_cargas', 'cfx_login_fallos', 'auditoria', 'compartido_log') loop
    tabla := format('%I.%I', r.s, r.t);
    fecha := (select a.attname from pg_attribute a where a.attrelid = r.oid and a.attnum > 0 and not a.attisdropped and a.attname = any(orden)
              order by array_position(orden, a.attname::text) limit 1);
    if fecha is not null then return next; end if;
  end loop;
end $$;

-- Tablas que NUNCA se tocan al borrar cuentas (configuración, secretos, versiones, socios, este historial).
create or replace function public.cfx_opt_nunca() returns text[]
language sql immutable set search_path = '' as $$
  select array['cfx_config', 'config', 'app_settings', 'app_secrets', 'cfx_secretos', 'secreto', 'secretos', 'planes', 'textos', 'cfx_versiones',
    'actualizaciones', 'cfx_socios', 'cfx_cupones', 'cfx_brechas', 'cm_puentes', 'limites', 'cfx_opt_historial', 'cfx_salud', 'cfx_analisis']
$$;

-- Quita las fotos (texto "data:image…") de un JSON: en listas se sacan, en objetos quedan en null. Lo demás queda igual.
create or replace function public.cfx_opt_sin_fotos(j jsonb) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare r jsonb;
begin
  if j is null then return null; end if;
  case jsonb_typeof(j)
    when 'string' then return case when (j #>> '{}') like 'data:image%' then 'null'::jsonb else j end;
    when 'array' then
      select coalesce(jsonb_agg(public.cfx_opt_sin_fotos(e) order by o), '[]'::jsonb) into r
      from jsonb_array_elements(j) with ordinality x(e, o) where not (jsonb_typeof(e) = 'string' and (e #>> '{}') like 'data:image%');
      return r;
    when 'object' then
      select coalesce(jsonb_object_agg(k, public.cfx_opt_sin_fotos(v)), '{}'::jsonb) into r from jsonb_each(j) x(k, v);
      return r;
    else return j;
  end case;
end $$;

-- Borrar o contar filas de un SELECT/DELETE armado aquí mismo: devuelve {filas, bytes}. Siempre en tablas que este archivo eligió (nombres con %I).
create or replace function public.cfx_opt_filas(p_tabla text, p_cond text, p_borrar boolean, p_ids uuid[] default '{}', p_emails text[] default '{}') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n bigint; b bigint;
begin
  if p_borrar then
    execute format('with d as (delete from %s x where %s returning pg_column_size(x.*) z) select count(*), coalesce(sum(z), 0) from d', p_tabla, p_cond) into n, b using p_ids, p_emails;
  else
    execute format('select count(*), coalesce(sum(pg_column_size(x.*)), 0) from %s x where %s', p_tabla, p_cond) into n, b using p_ids, p_emails;
  end if;
  return jsonb_build_object('filas', n, 'bytes', b);
end $$;

-- Cuentas: barre todas las tablas de la app buscando columnas de cuenta (mismo criterio probado en L1).
-- p_modo 'usuario' → filas de esas cuentas · 'vaciar' → filas de cualquier cuenta que NO esté en p_ids (inmunes).
create or replace function public.cfx_opt_barrer(p_modo text, p_ids uuid[], p_emails text[], p_borrar boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r record; c record; cond text; res jsonb := '{}'; x jsonb; pasada int; total bigint; n bigint := 0; b bigint := 0;
  usr text := '^(owner_id|user_id|usuario|usuario_id|cuenta|negocio|negocio_id|cliente_id|invitado|invito|usada_por|created_by|quien|'
    || 'de|para|target_id|anulada_por|aprobada_por|creada_por|anulado_por|creado_por|enviado_por|revisado_por|ultimo_autor|objetivo)$';
  logs text[] := array['cfx_registro', 'cfx_errores', 'cfx_cargas', 'cfx_login_fallos', 'auditoria', 'compartido_log'];
begin
  for pasada in 1..(case when p_borrar then 4 else 1 end) loop
    total := 0;
    for r in select t.oid, s.nspname sch, t.relname tab from pg_class t join pg_namespace s on s.oid = t.relnamespace
             where s.nspname in ('public', 'privado') and t.relkind = 'r' and not t.relname = any(public.cfx_opt_nunca())
               and not (p_modo = 'vaciar' and t.relname = any(logs)) order by t.relname loop
      cond := null;
      for c in select a.attname, a.atttypid from pg_attribute a where a.attrelid = r.oid and a.attnum > 0 and not a.attisdropped
          and ((a.atttypid = 'uuid'::regtype and a.attname <> 'id' and (a.attname ~ usr or exists (select 1 from pg_constraint k
                 where k.conrelid = r.oid and k.contype = 'f' and a.attnum = any(k.conkey)
                   and k.confrelid in ('auth.users'::regclass, coalesce(to_regclass('public.profiles'), 0), coalesce(to_regclass('public.perfiles'), 0)))))
            or (a.atttypid = 'uuid'::regtype and a.attname = 'id' and r.tab in ('profiles', 'perfiles'))
            or (format_type(a.atttypid, null) in ('text', 'character varying', 'citext') and a.attname ~ '^(email|correo|email_directo|invitado_correo|usada_email|quien_email)$')) loop
        cond := coalesce(cond || ' or ', '') || case
          when p_modo = 'vaciar' and c.atttypid = 'uuid'::regtype then format('(x.%I is not null and x.%I <> all($1))', c.attname, c.attname)
          when p_modo = 'vaciar' then format('(coalesce(x.%I, '''') <> '''' and lower(x.%I) <> all($2))', c.attname, c.attname)
          when c.atttypid = 'uuid'::regtype then format('x.%I = any($1)', c.attname)
          else format('lower(x.%I) = any($2)', c.attname) end;
      end loop;
      if cond is null then continue; end if;
      begin
        x := public.cfx_opt_filas(format('%I.%I', r.sch, r.tab), cond, p_borrar, p_ids, p_emails);
        if (x ->> 'filas')::bigint > 0 then
          res := jsonb_set(res, array[r.sch || '.' || r.tab], to_jsonb(coalesce((res ->> (r.sch || '.' || r.tab))::bigint, 0) + (x ->> 'filas')::bigint));
          n := n + (x ->> 'filas')::bigint; b := b + (x ->> 'bytes')::bigint; total := total + (x ->> 'filas')::bigint;
        end if;
      exception when others then
        -- Otra tabla aún la usa: se reintenta en la pasada siguiente (al final queda anotada con ⚠️).
        if not p_borrar or pasada = 4 then res := jsonb_set(res, array['⚠️ ' || r.tab], to_jsonb(left(sqlerrm, 80))); end if;
      end;
    end loop;
    exit when p_borrar and total = 0 and pasada > 1;
  end loop;
  return jsonb_build_object('filas', n, 'bytes', b, 'tablas', res);
end $$;

-- Fotos dentro de la base (texto "data:image…" o JSON con fotos) en filas de más de p_dias días. Por lotes (p_lote filas por tabla) para no pasar el tiempo límite.
create or replace function public.cfx_opt_fotos(p_dias int, p_borrar boolean, p_lote int default 300) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r record; c record; fecha text; cond text; sets text; mide text; ids tid[]; n bigint; b bigint; tn bigint := 0; tb bigint := 0; quedan bigint := 0; q bigint;
  res jsonb := '{}'; orden text[] := array['created_at', 'creado', 'creada', 'fecha', 'created', 'updated_at', 'actualizado'];
begin
  for r in select t.oid, s.nspname sch, t.relname tab from pg_class t join pg_namespace s on s.oid = t.relnamespace
           where s.nspname in ('public', 'privado') and t.relkind = 'r' and not t.relname = any(public.cfx_opt_nunca()) order by t.relname loop
    fecha := (select a.attname from pg_attribute a where a.attrelid = r.oid and a.attnum > 0 and not a.attisdropped and a.attname = any(orden)
              and format_type(a.atttypid, null) in ('timestamp with time zone', 'timestamp without time zone', 'date') order by array_position(orden, a.attname::text) limit 1);
    if fecha is null then continue; end if;
    cond := null; sets := null; mide := null;
    for c in select a.attname k, a.attnotnull nn, format_type(a.atttypid, null) ty from pg_attribute a
             where a.attrelid = r.oid and a.attnum > 0 and not a.attisdropped and a.attgenerated = ''
               and format_type(a.atttypid, null) in ('text', 'character varying', 'jsonb', 'json') loop
      if c.ty in ('jsonb', 'json') then
        cond := coalesce(cond || ' or ', '') || format('x.%I::text like ''%%"data:image%%''', c.k);
        sets := coalesce(sets || ', ', '') || format('%I = case when %I::text like ''%%"data:image%%'' then public.cfx_opt_sin_fotos(%I::jsonb)::%s else %I end', c.k, c.k, c.k, c.ty, c.k);
        mide := coalesce(mide || ' + ', '') || format('case when x.%I::text like ''%%"data:image%%'' then octet_length(x.%I::text) else 0 end', c.k, c.k);
      else
        cond := coalesce(cond || ' or ', '') || format('x.%I like ''data:image%%''', c.k);
        sets := coalesce(sets || ', ', '') || format('%I = case when %I like ''data:image%%'' then %s else %I end', c.k, c.k, case when c.nn then '''''' else 'null' end, c.k);
        mide := coalesce(mide || ' + ', '') || format('case when x.%I like ''data:image%%'' then octet_length(x.%I) else 0 end', c.k, c.k);
      end if;
    end loop;
    if cond is null then continue; end if;
    cond := format('x.%I < now() - make_interval(days => $1) and (%s)', fecha, cond);
    begin
      if p_borrar then
        execute format('select array_agg(ctid), count(*), coalesce(sum(z), 0) from (select x.ctid, (%s) z from %I.%I x where %s limit $2) y', mide, r.sch, r.tab, cond)
          into ids, n, b using greatest(p_dias, 0), greatest(coalesce(p_lote, 300), 1);
        if n > 0 then execute format('update %I.%I set %s where ctid = any($1)', r.sch, r.tab, sets) using ids; end if;
        execute format('select count(*) from %I.%I x where %s', r.sch, r.tab, cond) into q using greatest(p_dias, 0);
        quedan := quedan + q;
      else
        execute format('select count(*), coalesce(sum(%s), 0) from %I.%I x where %s', mide, r.sch, r.tab, cond) into n, b using greatest(p_dias, 0);
      end if;
      if n > 0 then res := jsonb_set(res, array[r.sch || '.' || r.tab], to_jsonb(n)); tn := tn + n; tb := tb + b; end if;
    exception when others then
      res := jsonb_set(res, array['⚠️ ' || r.tab], to_jsonb(left(sqlerrm, 80)));
    end;
  end loop;
  return jsonb_build_object('filas', tn, 'bytes', tb, 'tablas', res, 'quedan', quedan);
end $$;

-- Motor común (sin chequeo: lo llaman cfx_opt_ver / cfx_opt_hacer / cfx_opt_auto). p_borrar = false → solo cuenta (vista previa).
create or replace function public.cfx_opt_correr(p_que text, p_dias int, p_email text, p_borrar boolean, p_lote int default 300) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r record; x jsonb; res jsonb := '{}'; n bigint := 0; b bigint := 0; d int := greatest(coalesce(p_dias, 0), 0); filtro text;
  inm uuid[]; em text[]; u record; cuentas bigint := 0;
begin
  if p_que in ('avisos_version', 'avisos_comprobantes', 'avisos') then
    for r in select * from public.cfx_opt_avisos_tablas() loop
      filtro := case p_que
        when 'avisos_version' then format('(x.%I ilike ''%%nueva versi%%'')', r.titulo)
        when 'avisos_comprobantes' then format('(x.%I ilike ''%%comprobante%%'' or coalesce(x.%I, '''') ilike ''%%comprobante%%'')', r.titulo, r.cuerpo)
        else 'true' end || case when d > 0 then format(' and x.%I < now() - interval ''%s days''', r.fecha, d) else '' end;
      x := public.cfx_opt_filas(r.tabla, filtro, p_borrar);
      if (x ->> 'filas')::bigint > 0 then res := res || jsonb_build_object(r.tabla, (x ->> 'filas')::bigint); end if;
      n := n + (x ->> 'filas')::bigint; b := b + (x ->> 'bytes')::bigint;
    end loop;
  elsif p_que = 'registros' then
    for r in select * from public.cfx_opt_registros_tablas() loop
      x := public.cfx_opt_filas(r.tabla, case when d > 0 then format('x.%I < now() - interval ''%s days''', r.fecha, d) else 'true' end, p_borrar);
      if (x ->> 'filas')::bigint > 0 then res := res || jsonb_build_object(r.tabla, (x ->> 'filas')::bigint); end if;
      n := n + (x ->> 'filas')::bigint; b := b + (x ->> 'bytes')::bigint;
    end loop;
  elsif p_que = 'fotos' then
    return public.cfx_opt_fotos(d, p_borrar, p_lote);
  elsif p_que = 'usuario' then
    inm := public.cfx_opt_inmunes();
    select id, lower(email) email into u from auth.users where lower(email) = lower(trim(coalesce(p_email, ''))) limit 1;
    if u.id is null then raise exception 'No hay ninguna cuenta con ese correo en esta app.'; end if;
    if u.id = any(inm) then raise exception '🛡️ Esa cuenta es inmune (administrador o socio): no se borra.'; end if;
    x := public.cfx_opt_barrer('usuario', array[u.id], array[u.email], p_borrar);
    if p_borrar then delete from auth.users where id = u.id; end if;
    return x || jsonb_build_object('cuentas', 1);
  elsif p_que = 'vaciar' then
    if auth.uid() is null then raise exception 'Vaciar solo se hace a mano, con tu sesión de administrador.'; end if;
    if to_regclass('public.cm_puentes') is not null then raise exception 'El Centro de Mando no se vacía (ahí vive tu administración).'; end if;
    if to_regclass('public.base_contenido') is not null or to_regclass('public.guia_redes') is not null then raise exception 'Esta es la base de Cerebro: aquí no se vacía.'; end if;
    inm := public.cfx_opt_inmunes();
    if not auth.uid() = any(inm) then raise exception 'No pude asegurar tu cuenta como inmune: no borro nada.'; end if;
    select coalesce(array_agg(lower(email)), '{}') into em from auth.users where id = any(inm) and email is not null;
    select count(*) into cuentas from auth.users where not (id = any(inm));
    -- 1) Avisos y registros completos · 2) datos de todas las cuentas no inmunes · 3) las cuentas (correo y clave).
    x := public.cfx_opt_correr('avisos', 0, '', p_borrar); res := res || (x -> 'tablas'); n := n + (x ->> 'filas')::bigint; b := b + (x ->> 'bytes')::bigint;
    x := public.cfx_opt_correr('registros', 0, '', p_borrar); res := res || (x -> 'tablas'); n := n + (x ->> 'filas')::bigint; b := b + (x ->> 'bytes')::bigint;
    x := public.cfx_opt_barrer('vaciar', inm, em, p_borrar); res := res || (x -> 'tablas'); n := n + (x ->> 'filas')::bigint; b := b + (x ->> 'bytes')::bigint;
    if p_borrar then delete from auth.users where not (id = any(inm)); end if;
    return jsonb_build_object('filas', n, 'bytes', b, 'tablas', res, 'cuentas', cuentas, 'inmunes', coalesce(array_length(inm, 1), 0));
  else
    raise exception 'Opción no válida';
  end if;
  return jsonb_build_object('filas', n, 'bytes', b, 'tablas', res);
end $$;

-- 👀 Vista previa (SOLO LEE): cuánto se borraría, en qué tablas y cuánto pesa. Para usuario devuelve también la cuenta encontrada.
create or replace function public.cfx_opt_ver(p_que text, p_dias int default 0, p_email text default '') returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform public.cfx_opt_chk();
  return public.cfx_opt_correr(p_que, p_dias, p_email, false) || jsonb_build_object('que', p_que, 'dias', greatest(coalesce(p_dias, 0), 0),
    'base', pg_database_size(current_database()), 'inmunes', coalesce(array_length(public.cfx_opt_inmunes(), 1), 0));
end $$;

-- 🗑️ Hacerlo. Usuario: p_confirmar = el correo · Vaciar: p_confirmar = 'VACIAR'. Fotos va por lotes: el CM repite mientras 'quedan' > 0.
create or replace function public.cfx_opt_hacer(p_que text, p_dias int default 0, p_email text default '', p_confirmar text default '', p_lote int default 300) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare x jsonb; quien text;
begin
  perform public.cfx_opt_chk();
  if p_que = 'usuario' and lower(trim(coalesce(p_confirmar, ''))) <> lower(trim(coalesce(p_email, ''))) then raise exception 'Escribe el correo de la cuenta para confirmar.'; end if;
  if p_que = 'vaciar' and upper(trim(coalesce(p_confirmar, ''))) <> 'VACIAR' then raise exception 'Escribe VACIAR para confirmar.'; end if;
  x := public.cfx_opt_correr(p_que, p_dias, p_email, true, least(greatest(coalesce(p_lote, 300), 1), 2000));
  quien := coalesce((select email from auth.users where id = auth.uid()), '');
  if (x ->> 'filas')::bigint > 0 or p_que in ('usuario', 'vaciar') then
    insert into public.cfx_opt_historial (quien, que, dias, filas, bytes, detalle)
    values (quien, p_que || case when p_que = 'usuario' then ': ' || lower(trim(p_email)) else '' end, greatest(coalesce(p_dias, 0), 0),
            (x ->> 'filas')::bigint, (x ->> 'bytes')::bigint, coalesce(x -> 'tablas', '{}'));
    delete from public.cfx_opt_historial where id < (select min(id) from (select id from public.cfx_opt_historial order by id desc limit 500) k);
    perform public.cfx_anotar('optimizar', left(p_que || ': ' || (x ->> 'filas') || ' filas · ' || pg_size_pretty((x ->> 'bytes')::bigint), 200));
  end if;
  return x;
end $$;

-- 📏 Peso de la app (rápido, solo lee): base, tablas más pesadas, avisos, registros, cuentas, inmunes y Storage.
create or replace function public.cfx_opt_peso() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r record; av bigint := 0; rg bigint := 0; k bigint; st bigint := 0; top jsonb;
begin
  perform public.cfx_opt_chk();
  for r in select * from public.cfx_opt_avisos_tablas() loop execute format('select count(*) from %s', r.tabla) into k; av := av + k; end loop;
  for r in select * from public.cfx_opt_registros_tablas() loop execute format('select count(*) from %s', r.tabla) into k; rg := rg + k; end loop;
  select coalesce(jsonb_agg(jsonb_build_object('tabla', t, 'bytes', z, 'filas', greatest(f, 0)) order by z desc), '[]') into top from (
    select n.nspname || '.' || c.relname t, pg_total_relation_size(c.oid) z, c.reltuples::bigint f from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where c.relkind = 'r' and n.nspname in ('public', 'privado') order by 2 desc limit 8) q;
  if to_regclass('storage.objects') is not null then
    begin execute 'select coalesce(sum((metadata->>''size'')::bigint), 0) from storage.objects' into st; exception when others then st := 0; end;
  end if;
  return jsonb_build_object('base', pg_database_size(current_database()), 'tablas', top, 'avisos', av, 'registros', rg,
    'cuentas', (select count(*) from auth.users), 'inmunes', coalesce(array_length(public.cfx_opt_inmunes(), 1), 0), 'storage', st,
    'ultima', (select max(cuando) from public.cfx_opt_historial));
end $$;

-- 🗃️ Lo que ya se optimizó (el registro chiquito).
create or replace function public.cfx_opt_historial_ver(p_n int default 30) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform public.cfx_opt_chk();
  return coalesce((select jsonb_agg(to_jsonb(h) order by h.id desc) from (select * from public.cfx_opt_historial order by id desc limit least(greatest(coalesce(p_n, 30), 1), 200)) h), '[]');
end $$;

-- 🌙 Automático: { activo, hora (0-23, Chile), avisos_dias, registros_dias, fotos_dias } (0 = esa parte no se hace sola). Nunca borra cuentas.
create or replace function public.cfx_opt_config_ver() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform public.cfx_opt_chk();
  return coalesce((select valor from public.cfx_config where clave = 'optimizar'), '{}') ||
    jsonb_build_object('ultima', (select cuando from public.cfx_salud where clave = 'optimizar'), 'ultima_filas', (select valor -> 'filas' from public.cfx_salud where clave = 'optimizar'));
end $$;
create or replace function public.cfx_opt_config_guardar(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v jsonb;
begin
  perform public.cfx_opt_chk();
  v := jsonb_build_object('activo', coalesce((p ->> 'activo')::boolean, false),
    'hora', least(greatest(coalesce((p ->> 'hora')::int, 4), 0), 23),
    'avisos_dias', least(greatest(coalesce((p ->> 'avisos_dias')::int, 30), 0), 3650),
    'registros_dias', least(greatest(coalesce((p ->> 'registros_dias')::int, 90), 0), 3650),
    'fotos_dias', least(greatest(coalesce((p ->> 'fotos_dias')::int, 180), 0), 3650));
  insert into public.cfx_config (clave, valor) values ('optimizar', v) on conflict (clave) do update set valor = excluded.valor;
  perform public.cfx_anotar('optimizar', 'automático ' || case when (v ->> 'activo')::boolean then 'prendido · ' || (v ->> 'hora') || ':00' else 'apagado' end);
  return public.cfx_opt_config_ver();
end $$;

-- Corre cada hora (pg_cron 'cfx-optimizar'); trabaja solo a la hora elegida (hora de Chile, cambia sola en verano/invierno) y 1 vez al día.
create or replace function public.cfx_opt_auto() returns bigint
language plpgsql security definer set search_path = '' as $$
declare v jsonb := coalesce((select valor from public.cfx_config where clave = 'optimizar'), '{}'); hoy date := (now() at time zone 'America/Santiago')::date;
  x jsonb; tablas jsonb := '{}'; n bigint := 0; b bigint := 0; parte text; dias int; vueltas int;
begin
  if not coalesce((v ->> 'activo')::boolean, false) then return 0; end if;
  if extract(hour from now() at time zone 'America/Santiago')::int <> coalesce((v ->> 'hora')::int, 4) then return 0; end if;
  if exists (select 1 from public.cfx_salud where clave = 'optimizar' and (cuando at time zone 'America/Santiago')::date = hoy) then return 0; end if;
  foreach parte in array array['avisos', 'registros', 'fotos'] loop
    dias := coalesce((v ->> (parte || '_dias'))::int, 0);
    if dias <= 0 then continue; end if;
    vueltas := 0;
    loop
      x := public.cfx_opt_correr(parte, dias, '', true, 300);
      tablas := tablas || coalesce(x -> 'tablas', '{}'); n := n + (x ->> 'filas')::bigint; b := b + (x ->> 'bytes')::bigint;
      vueltas := vueltas + 1;
      exit when parte <> 'fotos' or coalesce((x ->> 'quedan')::bigint, 0) = 0 or (x ->> 'filas')::bigint = 0 or vueltas >= 20;
    end loop;
  end loop;
  insert into public.cfx_salud (clave, valor, cuando) values ('optimizar', jsonb_build_object('filas', n, 'bytes', b), now())
  on conflict (clave) do update set valor = excluded.valor, cuando = excluded.cuando;
  if n > 0 then
    insert into public.cfx_opt_historial (quien, que, filas, bytes, detalle) values ('🌙 automático', 'automático', n, b, tablas);
    perform public.cfx_anotar('optimizar', '🌙 automático: ' || n || ' filas · ' || pg_size_pretty(b));
  end if;
  return n;
end $$;

revoke all on function public.cfx_opt_inmunes(), public.cfx_opt_avisos_tablas(), public.cfx_opt_registros_tablas(), public.cfx_opt_nunca(), public.cfx_opt_sin_fotos(jsonb),
  public.cfx_opt_filas(text, text, boolean, uuid[], text[]), public.cfx_opt_barrer(text, uuid[], text[], boolean), public.cfx_opt_fotos(int, boolean, int),
  public.cfx_opt_correr(text, int, text, boolean, int), public.cfx_opt_auto(), public.cfx_opt_chk() from public, anon, authenticated;
revoke all on function public.cfx_opt_ver(text, int, text), public.cfx_opt_hacer(text, int, text, text, int), public.cfx_opt_peso(), public.cfx_opt_historial_ver(int),
  public.cfx_opt_config_ver(), public.cfx_opt_config_guardar(jsonb) from public, anon;
grant execute on function public.cfx_opt_ver(text, int, text), public.cfx_opt_hacer(text, int, text, text, int), public.cfx_opt_peso(), public.cfx_opt_historial_ver(int),
  public.cfx_opt_config_ver(), public.cfx_opt_config_guardar(jsonb) to authenticated;
do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'cfx-optimizar';
  perform cron.schedule('cfx-optimizar', '23 * * * *', 'select public.cfx_opt_auto()');
exception when others then
  raise notice 'Optimización automática no programada (%).', sqlerrm;
end $$;

-- ---------- Analítica (E24 · E25 · E27): el análisis nocturno lo hace Python en GitHub Actions (SaaS: analisis.yml + analisis/analisis.py) ----------
-- 1) Python lee cfx_analisis_datos() con la conexión del respaldo (solo la base: nadie con cuenta puede llamarla).
-- 2) Calcula tendencias de la app (CM → 📊 Analítica) y, por negocio, clientes que dejaron de comprar y productos quietos (E27).
-- 3) Lo devuelve con cfx_analisis_guardar(): una fila 'app' y una por negocio en cfx_analisis.
-- Ganchos de cada app (opcionales; sin ellos hay solo números generales):
--   cfx_analisis_datos_app() → {ventas: [{n, c, f, m, l: [[clave, cant]]}], clientes: {c: {nombre, tel}}, productos: [{n, k, nombre, stock, creado}],
--                               negocios: [{id, nombre, creado, ingreso}]}
--   cfx_analisis_negocio(u) → uuid del negocio que ve ese usuario (null: ninguno). Módulo 'analisis' (🧩 en el CM).
create table if not exists public.cfx_analisis (clave text primary key, datos jsonb not null default '{}', calculado timestamptz not null default now());
alter table public.cfx_analisis enable row level security;
revoke all on public.cfx_analisis from anon, authenticated;

create or replace function public.cfx_analisis_datos() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare a jsonb; d date := (now() at time zone 'America/Santiago')::date;
begin
  if to_regprocedure('public.cfx_analisis_datos_app()') is not null then execute 'select public.cfx_analisis_datos_app()' into a; end if;
  return jsonb_build_object('hoy', d, 'modulo', public.cfx_modulo('analisis'),
    'usuarios', (select jsonb_build_object('total', count(*),
        'activos7', count(*) filter (where last_sign_in_at > now() - interval '7 days'),
        'activos30', count(*) filter (where last_sign_in_at > now() - interval '30 days'),
        'dias', coalesce((select jsonb_object_agg(x.f, x.n) from (select (created_at at time zone 'America/Santiago')::date f, count(*) n from auth.users
          where created_at > now() - interval '61 days' and deleted_at is null group by 1) x), '{}'))
      from auth.users where deleted_at is null),
    'ingresos', coalesce((select jsonb_object_agg(x.f, x.m) from (select (coalesce(resuelto, creado) at time zone 'America/Santiago')::date f, sum(monto) m
      from public.cfx_pagos where estado = 'aprobado' and coalesce(resuelto, creado) > now() - interval '61 days' and coalesce(resuelto, creado) >= public.cfx_ingresos_desde() group by 1) x), '{}'),
    'premium', (select count(distinct cuenta) from public.cfx_pagos where estado = 'aprobado' and coalesce(resuelto, creado) > now() - interval '30 days'),
    'previo', coalesce((select jsonb_object_agg(clave, datos -> 'mov') from public.cfx_analisis where clave <> 'app' and datos ? 'mov'), '{}'),
    'app', a);
end $$;

create or replace function public.cfx_analisis_guardar(p jsonb) returns int
language plpgsql security definer set search_path = '' as $$
declare n int := 0; k text; v jsonb;
begin
  if jsonb_typeof(p -> 'app') = 'object' then
    insert into public.cfx_analisis (clave, datos, calculado) values ('app', p -> 'app', now())
    on conflict (clave) do update set datos = excluded.datos, calculado = now();
  end if;
  delete from public.cfx_analisis where clave <> 'app' and not (coalesce(p -> 'negocios', '{}') ? clave);
  for k, v in select * from jsonb_each(coalesce(p -> 'negocios', '{}')) loop
    insert into public.cfx_analisis (clave, datos, calculado) values (k, v, now())
    on conflict (clave) do update set datos = excluded.datos, calculado = now();
    n := n + 1;
  end loop;
  perform public.cfx_salud_marca('analisis', jsonb_build_object('negocios', n, 'run', coalesce(p ->> 'run', '')));
  return n;
end $$;
revoke all on function public.cfx_analisis_datos(), public.cfx_analisis_guardar(jsonb) from public, anon, authenticated;

-- Centro de Mando → 📊 Analítica.
create or replace function public.cfx_analisis_app() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return (select datos || jsonb_build_object('calculado', calculado) from public.cfx_analisis where clave = 'app');
end $$;
revoke all on function public.cfx_analisis_app() from public, anon;
grant execute on function public.cfx_analisis_app() to authenticated;

-- Para el negocio (E27): sus clientes en riesgo y productos quietos (sin la foto interna del stock).
create or replace function public.cfx_analisis_mio() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare n uuid;
begin
  if auth.uid() is null or not public.cfx_modulo('analisis') or to_regprocedure('public.cfx_analisis_negocio(uuid)') is null then return null; end if;
  execute 'select public.cfx_analisis_negocio($1)' into n using auth.uid();
  if n is null or not public.cfx_modulo_de('analisis', n) then return null; end if;
  return (select (datos - 'mov') || jsonb_build_object('calculado', calculado) from public.cfx_analisis where clave = n::text);
end $$;
revoke all on function public.cfx_analisis_mio() from public, anon;
grant execute on function public.cfx_analisis_mio() to authenticated;

-- ---------- G32 d · 🔑 Entrar con QR (núcleo): el celular con sesión aprueba y el computador entra sin escribir la clave ----------
-- 1) El computador (sin cuenta) pide un código: cfx_qr_crear → { token (va en el QR), codigo (6 letras para escribir), secreto (solo el PC) }.
-- 2) El celular con sesión lo abre o lo escribe: cfx_qr_ver muestra qué computador es → "Sí, entrar" = cfx_qr_aprobar.
-- 3) El computador pregunta cada 2 s (cfx_qr_estado). Aprobado → la Edge Function (clave de servidor) canjea UNA vez (cfx_qr_canjear)
--    y devuelve un enlace mágico de un solo uso; el computador lo usa y queda con sesión. Vence a los 2 minutos.
create table if not exists public.cfx_login_qr (
  token       text primary key,
  codigo      text not null,
  secreto     text not null,              -- sha256 del secreto (el secreto real solo lo tiene el computador)
  equipo      text,
  user_id     uuid references auth.users(id) on delete cascade,
  aprobado_at timestamptz,
  usado_at    timestamptz,
  created_at  timestamptz not null default now()
);
create index if not exists cfx_login_qr_codigo on public.cfx_login_qr (codigo);
alter table public.cfx_login_qr enable row level security;
revoke all on public.cfx_login_qr from anon, authenticated;

create or replace function public.cfx_qr_crear(p_equipo text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare t text; c text; s text; L text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'; b bytea; i int;
begin
  delete from public.cfx_login_qr where created_at < now() - interval '10 minutes';
  if (select count(*) from public.cfx_login_qr where created_at > now() - interval '2 minutes') > 300 then
    return jsonb_build_object('ok', false, 'error', 'Muchos intentos. Espera un minuto.');
  end if;
  t := encode(extensions.gen_random_bytes(18), 'hex');
  s := encode(extensions.gen_random_bytes(24), 'hex');
  loop
    b := extensions.gen_random_bytes(6); c := '';
    for i in 0..5 loop c := c || substr(L, 1 + get_byte(b, i) % length(L), 1); end loop;
    exit when not exists (select 1 from public.cfx_login_qr where codigo = c and usado_at is null);
  end loop;
  insert into public.cfx_login_qr (token, codigo, secreto, equipo)
  values (t, c, encode(extensions.digest(s, 'sha256'), 'hex'), left(nullif(regexp_replace(coalesce(p_equipo, ''), '[^[:alnum:] ·.()-]', '', 'g'), ''), 60));
  return jsonb_build_object('ok', true, 'token', t, 'codigo', c, 'secreto', s, 'vence', 120);
end $$;
grant execute on function public.cfx_qr_crear(text) to anon, authenticated;

-- p = token del QR o el código de 6 letras. Solo códigos de menos de 2 minutos, sin aprobar.
create or replace function public.cfx_qr_buscar(p text) returns public.cfx_login_qr
language sql stable security definer set search_path = '' as $$
  select * from public.cfx_login_qr
  where (token = lower(trim(p)) or codigo = upper(regexp_replace(coalesce(p, ''), '[^A-Za-z0-9]', '', 'g')))
    and created_at > now() - interval '2 minutes' and aprobado_at is null and usado_at is null
  order by created_at desc limit 1 $$;
revoke all on function public.cfx_qr_buscar(text) from public, anon, authenticated;

create or replace function public.cfx_qr_ver(p text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare q public.cfx_login_qr := public.cfx_qr_buscar(p);
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'error', 'Primero inicia sesión en este celular'); end if;
  if q.token is null then return jsonb_build_object('ok', false, 'error', 'El código venció o no existe. En el computador toca "Otro código".'); end if;
  return jsonb_build_object('ok', true, 'equipo', coalesce(q.equipo, 'Computador'),
    'segundos', greatest(0, 120 - extract(epoch from now() - q.created_at)::int));
end $$;
revoke all on function public.cfx_qr_ver(text) from public, anon;
grant execute on function public.cfx_qr_ver(text) to authenticated;

-- El computador pregunta: esperando | aprobado | vencido (con su secreto: nadie más puede preguntar).
create or replace function public.cfx_qr_estado(p_token text, p_secreto text) returns text
language sql stable security definer set search_path = '' as $$
  select coalesce((select case when usado_at is not null then 'vencido'
                               when aprobado_at is not null and aprobado_at > now() - interval '2 minutes' then 'aprobado'
                               when aprobado_at is null and created_at > now() - interval '2 minutes' then 'esperando'
                               else 'vencido' end
    from public.cfx_login_qr where token = p_token and secreto = encode(extensions.digest(coalesce(p_secreto, ''), 'sha256'), 'hex')), 'vencido') $$;
grant execute on function public.cfx_qr_estado(text, text) to anon, authenticated;


-- ---------- G32 f · 🔒 3 claves malas: no se bloquea la cuenta, solo la clave y el QR; se entra con el enlace al correo (gratis) ----------
-- Se cuenta por correo (exista o no la cuenta: no revela nada). Al entrar con el enlace (amr otp/magiclink) se desbloquea.
create table if not exists public.cfx_login_fallos (
  email      text primary key,
  fallos     int not null default 0,
  updated_at timestamptz not null default now()
);
alter table public.cfx_login_fallos enable row level security;
revoke all on public.cfx_login_fallos from anon, authenticated;

create or replace function public.cfx_login_bloqueado(p_email text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select fallos >= 3 from public.cfx_login_fallos where email = lower(trim(coalesce(p_email, '')))), false) $$;
grant execute on function public.cfx_login_bloqueado(text) to anon, authenticated;

-- Clave mala → suma 1 y responde si quedó bloqueada (y cuántos intentos quedan).
create or replace function public.cfx_login_fallo(p_email text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e text := lower(trim(coalesce(p_email, ''))); n int;
begin
  if e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then return jsonb_build_object('ok', false); end if;
  delete from public.cfx_login_fallos where updated_at < now() - interval '30 days';
  insert into public.cfx_login_fallos (email, fallos) values (e, 1)
  on conflict (email) do update set fallos = least(public.cfx_login_fallos.fallos + 1, 99), updated_at = now()
  returning fallos into n;
  return jsonb_build_object('ok', true, 'bloqueado', n >= 3, 'quedan', greatest(0, 3 - n));
end $$;
grant execute on function public.cfx_login_fallo(text) to anon, authenticated;

-- Con sesión: clave correcta (sin bloqueo) o entró por el enlace del correo → contador a cero. 'estaba' = venía bloqueada (ofrecer cambiar la clave).
create or replace function public.cfx_login_desbloquear() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e text := lower(coalesce(auth.jwt() ->> 'email', '')); f int; enlace boolean;
begin
  if auth.uid() is null or e = '' then return jsonb_build_object('ok', false); end if;
  enlace := exists (select 1 from jsonb_array_elements(coalesce(auth.jwt() -> 'amr', '[]'::jsonb)) a where a ->> 'method' in ('otp', 'magiclink', 'email/signup', 'recovery'));
  select fallos into f from public.cfx_login_fallos where email = e;
  if f is null then return jsonb_build_object('ok', true, 'estaba', false); end if;
  if f >= 3 and not enlace then return jsonb_build_object('ok', false, 'bloqueado', true); end if;
  delete from public.cfx_login_fallos where email = e;
  return jsonb_build_object('ok', true, 'estaba', f >= 3);
end $$;
revoke all on function public.cfx_login_desbloquear() from public, anon;
grant execute on function public.cfx_login_desbloquear() to authenticated;

-- Aprobar (celular) y canjear (solo la Edge Function, clave de servidor: marca el código usado UNA vez y entrega el correo).
-- El QR también queda cerrado mientras la cuenta esté protegida.
create or replace function public.cfx_qr_aprobar(p text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare q public.cfx_login_qr := public.cfx_qr_buscar(p);
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'error', 'Primero inicia sesión en este celular'); end if;
  if public.cfx_login_bloqueado(auth.jwt() ->> 'email') then return jsonb_build_object('ok', false, 'error', '🔒 Tu cuenta está protegida por 3 claves malas. Entra en el computador con el enlace de tu correo.'); end if;
  if q.token is null then return jsonb_build_object('ok', false, 'error', 'El código venció o no existe. En el computador toca "Otro código".'); end if;
  update public.cfx_login_qr set user_id = auth.uid(), aprobado_at = now() where token = q.token and aprobado_at is null;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.cfx_qr_aprobar(text) from public, anon;
grant execute on function public.cfx_qr_aprobar(text) to authenticated;

create or replace function public.cfx_qr_canjear(p_token text, p_secreto text) returns text
language plpgsql security definer set search_path = '' as $$
declare u uuid; m text;
begin
  update public.cfx_login_qr set usado_at = now()
  where token = p_token and secreto = encode(extensions.digest(coalesce(p_secreto, ''), 'sha256'), 'hex')
    and aprobado_at is not null and aprobado_at > now() - interval '2 minutes' and usado_at is null
  returning user_id into u;
  if u is null then return null; end if;
  m := (select email from auth.users where id = u);
  if public.cfx_login_bloqueado(m) then return null; end if;
  return m;
end $$;
revoke all on function public.cfx_qr_canjear(text, text) from public, anon, authenticated;
grant execute on function public.cfx_qr_canjear(text, text) to service_role;

-- ---------- Seguridad (A7): lo que puede hacer alguien sin cuenta (anon) y los buckets de archivos ----------
-- Va al final del núcleo: así alcanza a todas las funciones de la app.
-- 1) En Supabase anon recibe permiso para TODA función nueva ("revoke ... from public" no se lo quita). Las que lo primero que hacen es
--    exigir ser admin igual fallarían: se les quita el permiso a anon (no cambia nada para quien tiene cuenta).
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as fn from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prokind = 'f' and has_function_privilege('anon', p.oid, 'execute')
      and p.prolang = (select oid from pg_language where lanname = 'plpgsql')
      and substring(lower(p.prosrc) from '\mbegin\M(.*)$') ~ ('^\s*perform\s+' || regexp_replace(lower('public.super_check()'), '([().])', '\\\1', 'g') || '\s*;')
  loop
    execute 'revoke execute on function ' || f.fn || ' from public, anon';
  end loop;
end $$;
revoke execute on function public.cfx_anotar(text, text) from public, anon;

-- 2) Buckets públicos (se ven con su dirección): solo fotos y de hasta 5 MB, si la app no puso otro límite.
update storage.buckets set file_size_limit = 5242880 where public and file_size_limit is null;
update storage.buckets set allowed_mime_types = array['image/webp', 'image/jpeg', 'image/png'] where public and allowed_mime_types is null;

-- 3) Revisión para el Centro de Mando → Control → 🛡️ Seguridad.
create or replace function public.cfx_seguridad() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return jsonb_build_object(
    'sin_rls', coalesce((select jsonb_agg(c.relname order by c.relname) from pg_class c join pg_namespace n on n.oid = c.relnamespace
      where n.nspname = 'public' and c.relkind in ('r', 'p') and not c.relrowsecurity
        and (has_table_privilege('anon', c.oid, 'select') or has_table_privilege('anon', c.oid, 'insert,update,delete'))), '[]'),
    'anon_escribe', coalesce((select jsonb_agg(p.tablename || ' · ' || lower(p.cmd) order by p.tablename) from pg_policies p
      where p.schemaname = 'public' and p.cmd <> 'SELECT' and (p.roles @> '{anon}' or p.roles @> '{public}')), '[]'),
    'anon_lee', coalesce((select jsonb_agg(distinct p.tablename) from pg_policies p
      where p.schemaname = 'public' and p.cmd in ('SELECT', 'ALL') and (p.roles @> '{anon}' or p.roles @> '{public}')), '[]'),
    'funciones_anon', coalesce((select jsonb_agg(p.proname order by p.proname) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
      where n.nspname = 'public' and p.prokind = 'f' and p.prosecdef and has_function_privilege('anon', p.oid, 'execute')), '[]'),
    'buckets', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'publico', b.public, 'mb', round(b.file_size_limit / 1048576.0, 1),
        'tipos', b.allowed_mime_types,
        'anon_lista', exists (select 1 from pg_policies p where p.schemaname = 'storage' and p.tablename = 'objects'
          and p.cmd in ('SELECT', 'ALL') and (p.roles @> '{anon}' or p.roles @> '{public}'))) order by b.id) from storage.buckets b), '[]'),
    'humano', public.cfx_humano() - 'site_key' || jsonb_build_object('activo', coalesce(public.cfx_humano() ->> 'site_key', '') <> ''));
end $$;
revoke all on function public.cfx_seguridad() from public, anon;
grant execute on function public.cfx_seguridad() to authenticated;

-- G87 C · 🔑 Clave temporal: la cuenta que crea el admin (o a la que le restablece la clave) debe crear su clave al entrar.
-- Solo guarda el correo (nunca la clave). El admin la marca; la persona la borra al guardar su clave nueva.
create table if not exists public.cfx_clave_temporal (email text primary key, creado timestamptz not null default now());
alter table public.cfx_clave_temporal enable row level security;
revoke all on public.cfx_clave_temporal from anon, authenticated;
create or replace function public.cfx_clave_temporal_marcar(p_email text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.super_check();
  if coalesce(p_email, '') !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Correo no válido'; end if;
  insert into public.cfx_clave_temporal (email) values (lower(trim(p_email))) on conflict (email) do update set creado = now();
  perform public.cfx_anotar('clave temporal', lower(trim(p_email)));
end $$;
create or replace function public.cfx_clave_debo() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.cfx_clave_temporal t join auth.users u on lower(u.email) = t.email where u.id = auth.uid())
$$;
create or replace function public.cfx_clave_cambiada() returns void
language sql security definer set search_path = '' as $$
  delete from public.cfx_clave_temporal where email = (select lower(email) from auth.users where id = auth.uid())
$$;
revoke all on function public.cfx_clave_temporal_marcar(text), public.cfx_clave_debo(), public.cfx_clave_cambiada() from public, anon;
grant execute on function public.cfx_clave_temporal_marcar(text), public.cfx_clave_debo(), public.cfx_clave_cambiada() to authenticated;
-- ---------- G33 🌐 Dominio de CodeFix (núcleo 2.69, se puede volver a correr) ----------
-- El CM (Control → 🌐 Dominio) arma los dominios en Cloudflare y le guarda a cada app su dirección: ej. https://despega.codefix.cl/
-- "activo" = Cloudflare ya lo sirve. Mientras no esté activo (o vacío) todo sigue en workers.dev como hoy.
-- Público (no es secreto): las apps lo usan para armar links, QR y correos.
insert into public.cfx_config (clave, valor) values ('sitio', '{"dominio": "", "url": "", "activo": false}') on conflict (clave) do nothing;
create or replace function public.cfx_sitio() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce((select valor from public.cfx_config where clave = 'sitio'), '{"dominio": "", "url": "", "activo": false}'::jsonb) $$;
revoke all on function public.cfx_sitio() from public;
grant execute on function public.cfx_sitio() to anon, authenticated;
-- Dirección de la app para correos y links del servidor: null si no hay dominio activo (se usa la de siempre).
create or replace function public.cfx_sitio_url() returns text
language sql stable security definer set search_path = '' as $$
  select case when (valor->>'activo')::boolean and coalesce(valor->>'url', '') <> '' then valor->>'url' end
  from public.cfx_config where clave = 'sitio' $$;
revoke all on function public.cfx_sitio_url() from public;
grant execute on function public.cfx_sitio_url() to anon, authenticated;
create or replace function public.cfx_sitio_guardar(p_dominio text, p_url text, p_activo boolean default false) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare d text := nullif(lower(trim(regexp_replace(coalesce(p_dominio, ''), '^https?://|/.*$|\.$', '', 'gi'))), '');
        u text := nullif(lower(trim(coalesce(p_url, ''))), '');
begin
  perform public.super_check();
  if d is not null and (d !~ '^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,24}$' or length(d) > 80) then raise exception 'Escribe solo el dominio, ej: codefix.cl'; end if;
  if u is not null and (u !~ '^https://([a-z0-9-]+\.)+[a-z]{2,24}/$' or d is null or right(u, length(d) + 1) <> d || '/') then raise exception 'Dirección no válida'; end if;
  insert into public.cfx_config (clave, valor) values ('sitio', jsonb_build_object('dominio', coalesce(d, ''), 'url', coalesce(u, ''), 'activo', d is not null and u is not null and coalesce(p_activo, false)))
    on conflict (clave) do update set valor = excluded.valor;
  return public.cfx_sitio();
end $$;
revoke all on function public.cfx_sitio_guardar(text, text, boolean) from public, anon;
grant execute on function public.cfx_sitio_guardar(text, text, boolean) to authenticated;
-- ---------- G61 a · 📲 Push insistente (núcleo): cada aviso se reenvía hasta que el celular confirma que llegó ----------
-- La función de la app (enviar/servidor) anota cada envío por dispositivo (cfx_push_anotar) con un "grupo" (= el aviso).
-- El service worker, al recibirlo, confirma (cfx_push_recibido) → se cortan los reenvíos de ese aviso en TODOS los dispositivos.
-- Sin confirmación se reenvía a los 1, 2, 5, 10, 15 y 30 min y luego cada 1 h, hasta 48 h (más es spam: Google/Apple lo bloquean).
-- Abrir la app también corta lo pendiente de ese celular (cfx_push_abri). Suscripción muerta (404/410) → cfx_push_muerto.
create table if not exists public.cfx_push_entrega (
  id          bigserial primary key,
  grupo       uuid not null,
  endpoint    text not null,
  p256dh      text not null,
  auth        text not null,
  payload     text not null,
  intentos    int not null default 0,
  proximo     timestamptz not null default now() + interval '1 minute',
  recibido_at timestamptz,
  created_at  timestamptz not null default now(),
  unique (grupo, endpoint)
);
create index if not exists cfx_push_entrega_prox on public.cfx_push_entrega (proximo) where recibido_at is null;
create index if not exists cfx_push_entrega_end on public.cfx_push_entrega (endpoint);
alter table public.cfx_push_entrega enable row level security;
revoke all on public.cfx_push_entrega from anon, authenticated;

-- p_lista: [{ grupo, endpoint, p256dh, auth, payload }] (solo la función de la app, con la clave de servidor)
create or replace function public.cfx_push_anotar(p_lista jsonb) returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  insert into public.cfx_push_entrega (grupo, endpoint, p256dh, auth, payload)
  select (x->>'grupo')::uuid, x->>'endpoint', x->>'p256dh', x->>'auth', x->>'payload'
  from jsonb_array_elements(coalesce(p_lista, '[]'::jsonb)) x
  where x->>'grupo' ~ '^[0-9a-f-]{36}$' and coalesce(x->>'endpoint', '') like 'https://%'
  on conflict (grupo, endpoint) do nothing;
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.cfx_push_anotar(jsonb) from public, anon, authenticated;
grant execute on function public.cfx_push_anotar(jsonb) to service_role;

-- Lo que toca reenviar ahora (y deja agendado el siguiente intento). Limpia lo viejo.
create or replace function public.cfx_push_tomar(p_max int default 200) returns setof public.cfx_push_entrega
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.cfx_push_entrega where created_at < now() - interval '50 hours' or recibido_at < now() - interval '1 day';
  return query
  update public.cfx_push_entrega e set intentos = e.intentos + 1,
    proximo = now() + case e.intentos when 0 then interval '1 minute' when 1 then interval '3 minutes' when 2 then interval '5 minutes'
      when 3 then interval '5 minutes' when 4 then interval '15 minutes' else interval '1 hour' end
  where e.id in (select x.id from public.cfx_push_entrega x where x.recibido_at is null and x.proximo <= now() and x.created_at > now() - interval '48 hours'
                 order by x.proximo limit greatest(1, least(coalesce(p_max, 200), 500)) for update skip locked)
  returning e.*;
end $$;
revoke all on function public.cfx_push_tomar(int) from public, anon, authenticated;
grant execute on function public.cfx_push_tomar(int) to service_role;

-- El service worker confirma que llegó (el grupo es un uuid al azar que solo viaja cifrado en el aviso).
create or replace function public.cfx_push_recibido(p_grupo uuid) returns boolean
language sql security definer set search_path = '' as $$
  with u as (update public.cfx_push_entrega set recibido_at = now() where grupo = p_grupo and recibido_at is null returning 1)
  select count(*) > 0 from u;
$$;
grant execute on function public.cfx_push_recibido(uuid) to anon, authenticated;

-- Abrir la app en un celular = ya vio sus avisos: se corta lo pendiente de ese celular (y de esos avisos en los otros).
create or replace function public.cfx_push_abri(p_endpoint text) returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  update public.cfx_push_entrega set recibido_at = now()
  where recibido_at is null and grupo in (select grupo from public.cfx_push_entrega where endpoint = p_endpoint and recibido_at is null);
  get diagnostics n = row_count;
  return n;
end $$;
grant execute on function public.cfx_push_abri(text) to anon, authenticated;

-- Suscripción dada de baja (404/410): no se reintenta más a ese celular.
create or replace function public.cfx_push_muerto(p_endpoint text) returns void
language sql security definer set search_path = '' as $$ delete from public.cfx_push_entrega where endpoint = p_endpoint; $$;
revoke all on function public.cfx_push_muerto(text) from public, anon, authenticated;
grant execute on function public.cfx_push_muerto(text) to service_role;

-- ---------------------------------------------------------------------
-- 🧾 Boleta SII del núcleo (G92, desde Despega): el negocio guarda sus datos de emisor y emite la boleta de una venta.
--   Manual: la emite gratis en el SII y anota el N° (folio). Automática: con su API key de OpenFactura (Haulmer) la boleta
--   electrónica (tipo 39, precios con IVA) sale sola. La API key queda solo en la base (al dueño se le muestran 4 caracteres).
--   Gancho por app: cfx_boleta_negocio_app(p_dueno) → negocio de quien llama (null = sin permiso). Cada app lo redefine DESPUÉS
--   de este bloque; el de aquí no da permiso a nadie. Los montos SIEMPRE salen de la base (la app manda solo la venta: ref).
--   Despega mantiene su boleta_* propia (pedidos de la tienda online).
-- ---------------------------------------------------------------------
create table if not exists public.cfx_boleta_cuentas (
  negocio_id uuid primary key,
  modo       text not null default 'manual' check (modo in ('manual', 'openfactura')),
  apikey     text,
  rut        text not null,
  razon      text not null,
  giro       text not null,
  direccion  text not null,
  comuna     text not null,
  auto       boolean not null default true,
  updated_at timestamptz not null default now()
);
alter table public.cfx_boleta_cuentas enable row level security;
revoke all on public.cfx_boleta_cuentas from anon, authenticated;
create table if not exists public.cfx_boletas (
  negocio_id uuid not null,
  ref        text not null check (ref ~ '^[A-Za-z0-9_:-]{4,80}$'),
  total      numeric not null default 0,
  folio      text,
  url        text,
  error      text,
  intentos   int not null default 0,
  created_at timestamptz not null default now(),
  primary key (negocio_id, ref)
);
alter table public.cfx_boletas enable row level security;
revoke all on public.cfx_boletas from anon, authenticated;

do $$ begin
  if not exists (select 1 from pg_proc where proname = 'cfx_boleta_negocio_app' and pronamespace = 'public'::regnamespace) then
    execute 'create function public.cfx_boleta_negocio_app(p_dueno boolean) returns uuid language sql stable as $f$ select null::uuid $f$';
  end if;
end $$;

-- RUT normal '12345678-5' o null (dígito verificador con cfx_rut_ok).
create or replace function public.cfx_rut_normal(p text) returns text
language sql immutable set search_path = '' as $$
  select case when public.cfx_rut_ok(r) and r ~ '^[0-9]{7,8}[0-9K]$' then ltrim(left(r, -1), '0') || '-' || right(r, 1) end
  from (select upper(regexp_replace(coalesce(p, ''), '[^0-9kK]', '', 'g')) r) x
$$;

create or replace function public.cfx_boleta_estado() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare n uuid := public.cfx_boleta_negocio_app(false); d boolean := public.cfx_boleta_negocio_app(true) is not null; b public.cfx_boleta_cuentas;
begin
  if n is null then return jsonb_build_object('puede', false); end if;
  select * into b from public.cfx_boleta_cuentas where negocio_id = n;
  return jsonb_build_object('puede', true, 'dueno', d, 'conectado', b.negocio_id is not null, 'modo', coalesce(b.modo, 'manual'), 'rut', b.rut, 'razon', b.razon,
    'giro', b.giro, 'direccion', b.direccion, 'comuna', b.comuna, 'auto', coalesce(b.auto, true), 'fin', case when d then right(b.apikey, 4) end);
end $$;

-- El dueño guarda sus datos (p null = quitar). apikey vacía mantiene la anterior.
create or replace function public.cfx_boleta_guardar(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  n uuid := public.cfx_boleta_negocio_app(true); md text := coalesce(p ->> 'modo', 'manual'); rt text := public.cfx_rut_normal(p ->> 'rut');
  k text := nullif(regexp_replace(coalesce(p ->> 'apikey', ''), '\s', '', 'g'), ''); t text;
begin
  if n is null then raise exception 'Solo el dueño del negocio'; end if;
  if p is null then delete from public.cfx_boleta_cuentas where negocio_id = n; return public.cfx_boleta_estado(); end if;
  if md not in ('manual', 'openfactura') then raise exception 'Modo no válido'; end if;
  if rt is null then raise exception 'RUT no válido: revisa el número y el dígito verificador'; end if;
  foreach t in array array['razon', 'giro', 'direccion', 'comuna'] loop
    if length(trim(coalesce(p ->> t, ''))) < 2 then
      raise exception 'Falta %', case t when 'razon' then 'la razón social' when 'giro' then 'el giro' when 'direccion' then 'la dirección' else 'la comuna' end;
    end if;
  end loop;
  if k is not null and k !~ '^[A-Za-z0-9_-]{16,120}$' then raise exception 'Esa no parece una API key de OpenFactura'; end if;
  if md = 'openfactura' and k is null and not exists (select 1 from public.cfx_boleta_cuentas where negocio_id = n and apikey is not null) then
    raise exception 'Pega tu API key de OpenFactura';
  end if;
  insert into public.cfx_boleta_cuentas (negocio_id, modo, apikey, rut, razon, giro, direccion, comuna, auto)
  values (n, md, k, rt, left(trim(p ->> 'razon'), 100), left(trim(p ->> 'giro'), 80), left(trim(p ->> 'direccion'), 70), left(trim(p ->> 'comuna'), 20), coalesce((p ->> 'auto')::boolean, true))
  on conflict (negocio_id) do update set modo = excluded.modo, apikey = coalesce(excluded.apikey, public.cfx_boleta_cuentas.apikey), rut = excluded.rut, razon = excluded.razon,
    giro = excluded.giro, direccion = excluded.direccion, comuna = excluded.comuna, auto = excluded.auto, updated_at = now();
  return public.cfx_boleta_estado();
end $$;

-- Boleta tipo 39 en el formato de OpenFactura. items = [{ nombre, cant, subtotal }]; si suman más que el total, la diferencia va como descuento.
create or replace function public.cfx_boleta_dte(p_items jsonb, p_total numeric, c public.cfx_boleta_cuentas) returns jsonb
language plpgsql stable set search_path = '' as $$
declare det jsonb := '[]'::jsonb; l jsonb; n int := 0; suma numeric := 0; m numeric; q numeric; tot numeric := round(p_total); neto numeric; d numeric;
begin
  for l in select * from jsonb_array_elements(coalesce(p_items, '[]')) loop
    exit when n >= 59;
    q := greatest(coalesce((l ->> 'cant')::numeric, 1), 1); m := round(coalesce((l ->> 'subtotal')::numeric, 0));
    if m <= 0 then continue; end if;
    n := n + 1; suma := suma + m;
    det := det || jsonb_build_object('NroLinDet', n, 'NmbItem', left(coalesce(nullif(trim(l ->> 'nombre'), ''), 'Producto'), 80), 'QtyItem', q, 'PrcItem', round(m / q, 2), 'MontoItem', m);
  end loop;
  if suma < tot then n := n + 1; det := det || jsonb_build_object('NroLinDet', n, 'NmbItem', 'Otros', 'QtyItem', 1, 'PrcItem', tot - suma, 'MontoItem', tot - suma); suma := tot; end if;
  d := suma - tot; neto := round(tot / 1.19);
  return jsonb_build_object('response', jsonb_build_array('FOLIO', 'SELF_SERVICE'), 'dte', jsonb_build_object(
    'Encabezado', jsonb_build_object(
      'IdDoc', jsonb_build_object('TipoDTE', 39, 'Folio', 0, 'FchEmis', to_char(now() at time zone 'America/Santiago', 'YYYY-MM-DD'), 'IndServicio', 3),
      'Emisor', jsonb_build_object('RUTEmisor', c.rut, 'RznSocEmisor', c.razon, 'GiroEmisor', c.giro, 'DirOrigen', c.direccion, 'CmnaOrigen', c.comuna),
      'Receptor', jsonb_build_object('RUTRecep', '66666666-6'),
      'Totales', jsonb_build_object('MntNeto', neto, 'IVA', tot - neto, 'MntTotal', tot)),
    'Detalle', det) || case when d > 0 then jsonb_build_object('DscRcgGlobal', jsonb_build_array(
      jsonb_build_object('NroLinDR', 1, 'TpoMov', 'D', 'GlosaDR', 'Descuento', 'TpoValor', '$', 'ValorDR', d))) else '{}'::jsonb end);
end $$;

create or replace function public.cfx_of_api(p_key text, p_cuerpo jsonb, p_idem text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare st int; c text;
begin
  perform extensions.http_set_curlopt('CURLOPT_TIMEOUT', '15');
  execute 'select status, content from extensions.http(row($1, $2, $3, $4, $5)::extensions.http_request)' into st, c
    using 'POST', 'https://api.haulmer.com/v2/dte/document',
          array[row('apikey', p_key)::extensions.http_header, row('Idempotency-Key', p_idem)::extensions.http_header], 'application/json', p_cuerpo::text;
  return jsonb_build_object('status', st, 'body', case when c ~ '^\s*[\{\[]' then c::jsonb end);
exception when others then
  return jsonb_build_object('status', 0, 'error', sqlerrm);
end $$;

-- Interna (la llama la función de cada app, que ya revisó el permiso y armó los ítems DESDE LA BASE).
-- p_folio = N° anotado a mano (modo manual); null = OpenFactura. Una boleta por venta: si ya tiene folio, la devuelve.
create or replace function public.cfx_boleta_crear(p_negocio uuid, p_ref text, p_items jsonb, p_total numeric, p_folio text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c public.cfx_boleta_cuentas; b public.cfx_boletas; r jsonb; f text; e text; fm text := nullif(regexp_replace(coalesce(p_folio, ''), '\D', '', 'g'), '');
begin
  if p_negocio is null or p_ref !~ '^[A-Za-z0-9_:-]{4,80}$' then raise exception 'Venta no válida'; end if;
  select * into b from public.cfx_boletas where negocio_id = p_negocio and ref = p_ref;
  if b.folio is not null and (b.url is not null or fm is null) then return jsonb_build_object('ok', true, 'folio', b.folio, 'url', b.url); end if;
  if round(coalesce(p_total, 0)) < 1 then raise exception 'La venta no tiene monto'; end if;
  select * into c from public.cfx_boleta_cuentas where negocio_id = p_negocio;
  if fm is not null or c.negocio_id is null or c.modo <> 'openfactura' then
    if fm is null then return jsonb_build_object('ok', false, 'manual', true, 'error', 'Escribe el N° (folio) de la boleta del SII'); end if;
    if length(fm) > 10 then raise exception 'El N° de boleta tiene hasta 10 dígitos'; end if;
    insert into public.cfx_boletas (negocio_id, ref, total, folio) values (p_negocio, p_ref, round(p_total), fm)
    on conflict (negocio_id, ref) do update set folio = excluded.folio, total = excluded.total, error = null;
    return jsonb_build_object('ok', true, 'folio', fm);
  end if;
  if c.apikey is null then raise exception 'Pega tu API key de OpenFactura en 🧾 Boleta SII'; end if;
  r := public.cfx_of_api(c.apikey, public.cfx_boleta_dte(p_items, p_total, c), 'cfx-' || p_negocio::text || '-' || p_ref);
  f := nullif(coalesce(r #>> '{body,FOLIO}', r #>> '{body,folio}'), '');
  if coalesce((r ->> 'status')::int, 0) in (200, 201) and f is not null then
    insert into public.cfx_boletas (negocio_id, ref, total, folio, url) values (p_negocio, p_ref, round(p_total), left(f, 20),
      case when r #>> '{body,SELF_SERVICE,url}' ~ '^https://[^\s"<>]+$' then left(r #>> '{body,SELF_SERVICE,url}', 500) end)
    on conflict (negocio_id, ref) do update set folio = excluded.folio, url = excluded.url, total = excluded.total, error = null
    returning * into b;
    return jsonb_build_object('ok', true, 'folio', b.folio, 'url', b.url);
  end if;
  e := left(coalesce(case when (r ->> 'status')::int = 0 then 'No se pudo conectar con OpenFactura' end,
                     r #>> '{body,error,message}', r #>> '{body,message}', 'OpenFactura respondió ' || coalesce(r ->> 'status', '?')), 200);
  if (r ->> 'status')::int in (401, 403) then e := 'OpenFactura no aceptó la API key'; end if;
  insert into public.cfx_boletas (negocio_id, ref, total, error, intentos) values (p_negocio, p_ref, round(p_total), e, 1)
  on conflict (negocio_id, ref) do update set error = excluded.error, intentos = public.cfx_boletas.intentos + 1;
  return jsonb_build_object('ok', false, 'error', e);
end $$;
revoke all on function public.cfx_boleta_crear(uuid, text, jsonb, numeric, text), public.cfx_of_api(text, jsonb, text) from public, anon, authenticated;
revoke all on function public.cfx_boleta_estado(), public.cfx_boleta_guardar(jsonb) from public, anon;
grant execute on function public.cfx_boleta_estado(), public.cfx_boleta_guardar(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- CodeFix · 📣 Anuncios (G93 · G87 D). Solo promos PROPIAS (de CodeFix a quienes usan las apps), nunca publicidad de terceros.
--   CM → Control → 📣 Anuncios: Campaña → Conjuntos (a quién) → Anuncios (título, texto, imagen, botón). Se publican en cada app elegida.
--   En la app: tarjeta con ✕ (no vuelve a salir a esa persona) · cuenta vistas, clics y cierres (1 vez por persona).
-- ---------------------------------------------------------------------
create table if not exists public.cfx_anuncios (
  id uuid primary key, campana uuid not null, campana_nombre text not null default '' check (length(campana_nombre) <= 60),
  conjunto text not null default '' check (length(conjunto) <= 60),
  publico text not null default 'todos' check (publico in ('todos', 'negocios', 'clientes', 'premium', 'gratis')),
  titulo text not null check (length(titulo) between 1 and 80), texto text not null default '' check (length(texto) <= 240),
  imagen text not null default '' check (length(imagen) <= 90000 and (imagen = '' or imagen ~ '^https://' or imagen ~ '^data:image/(png|jpeg|webp);base64,')),
  boton text not null default '' check (length(boton) <= 30),
  link text not null default '' check (length(link) <= 500 and (link = '' or link ~ '^(https://|/|#)')),
  desde date, hasta date, activo boolean not null default true, orden int not null default 0, creado timestamptz not null default now());
create index if not exists cfx_anuncios_campana_idx on public.cfx_anuncios (campana);
create table if not exists public.cfx_anuncio_vistos (
  anuncio uuid not null references public.cfx_anuncios (id) on delete cascade, cuenta uuid not null,
  visto timestamptz not null default now(), clic timestamptz, cerrado timestamptz, primary key (anuncio, cuenta));
-- G96 b 📣 Promos del negocio a SUS clientes: misma tabla, con negocio (null = de CodeFix). Solo las ven sus clientes (gancho de la app).
alter table public.cfx_anuncios add column if not exists negocio uuid;
create index if not exists cfx_anuncios_negocio_idx on public.cfx_anuncios (negocio) where negocio is not null;
alter table public.cfx_anuncios enable row level security;
alter table public.cfx_anuncio_vistos enable row level security;
revoke all on public.cfx_anuncios, public.cfx_anuncio_vistos from anon, authenticated;

-- Publicar una campaña completa en ESTA app: reemplaza sus anuncios (los que ya no vienen se borran). Solo admin.
create or replace function public.cfx_anuncios_publicar(p_campana uuid, p_nombre text, p_lista jsonb) returns int
language plpgsql security definer set search_path = '' as $$
declare a jsonb; n int := 0; ids uuid[] := '{}';
begin
  perform public.super_check();
  if p_campana is null or jsonb_typeof(coalesce(p_lista, 'null')) <> 'array' or jsonb_array_length(p_lista) > 30 then raise exception 'Datos no válidos'; end if;
  for a in select * from jsonb_array_elements(p_lista) loop
    ids := ids || (a ->> 'id')::uuid;
    insert into public.cfx_anuncios as x (id, campana, campana_nombre, conjunto, publico, titulo, texto, imagen, boton, link, desde, hasta, activo, orden)
    values ((a ->> 'id')::uuid, p_campana, left(trim(coalesce(p_nombre, '')), 60), left(trim(coalesce(a ->> 'conjunto', '')), 60), coalesce(nullif(a ->> 'publico', ''), 'todos'),
            left(trim(coalesce(a ->> 'titulo', '')), 80), left(trim(coalesce(a ->> 'texto', '')), 240), trim(coalesce(a ->> 'imagen', '')), left(trim(coalesce(a ->> 'boton', '')), 30),
            trim(coalesce(a ->> 'link', '')), nullif(a ->> 'desde', '')::date, nullif(a ->> 'hasta', '')::date, coalesce((a ->> 'activo')::boolean, true), n)
    on conflict (id) do update set campana = excluded.campana, campana_nombre = excluded.campana_nombre, conjunto = excluded.conjunto, publico = excluded.publico,
      titulo = excluded.titulo, texto = excluded.texto, imagen = excluded.imagen, boton = excluded.boton, link = excluded.link, desde = excluded.desde,
      hasta = excluded.hasta, activo = excluded.activo, orden = excluded.orden
    where x.campana = p_campana;
    n := n + 1;
  end loop;
  delete from public.cfx_anuncios where campana = p_campana and not (id = any (ids));
  perform public.cfx_anotar('anuncios', 'Campaña "' || left(coalesce(p_nombre, ''), 60) || '": ' || n || ' anuncio(s)');
  return n;
end $$;

-- Quitar una campaña de ESTA app (se borran sus anuncios y contadores). Solo admin.
create or replace function public.cfx_anuncios_quitar(p_campana uuid) returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  perform public.super_check();
  delete from public.cfx_anuncios where campana = p_campana; get diagnostics n = row_count;
  perform public.cfx_anotar('anuncios', 'Campaña quitada (' || n || ')');
  return n;
end $$;

-- Resultados por anuncio en ESTA app (vistas, clics, cierres = personas distintas). Solo admin.
create or replace function public.cfx_anuncios_admin() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform public.super_check();
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'campana', a.campana, 'titulo', a.titulo, 'activo', a.activo,
    'vistas', (select count(*) from public.cfx_anuncio_vistos v where v.anuncio = a.id),
    'clics', (select count(*) from public.cfx_anuncio_vistos v where v.anuncio = a.id and v.clic is not null),
    'cierres', (select count(*) from public.cfx_anuncio_vistos v where v.anuncio = a.id and v.cerrado is not null)) order by a.creado) from public.cfx_anuncios a where a.negocio is null), '[]');
end $$;

-- G96 b 📣 PROMOS DEL NEGOCIO. Gancho de cada app que tiene clientes con cuenta (y 'promos' en cfx_modulos_app()):
--   cfx_promo_negocios_app(u) jsonb   [{"n": negocio, "nombre": "Barbería Juan"}] de los que u es cliente (sin gancho: ninguno).
-- Módulo 'promos' (con la venta de módulos apagada: Premium). Máx. 3 activas y 10 guardadas por negocio. Validado aquí.
create or replace function public.cfx_promo_negocios(u uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare r jsonb;
begin
  if u is null or to_regprocedure('public.cfx_promo_negocios_app(uuid)') is null then return '[]'; end if;
  execute 'select public.cfx_promo_negocios_app($1)' into r using u;
  return case when jsonb_typeof(r) = 'array' then r else '[]' end;
end $$;
create or replace function public.cfx_promos_puede(n uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select n is not null and case when public.cfx_venta_on() and 'promos' = any (public.cfx_modulos_de_app()) then public.cfx_modulo_de('promos', n)
    else public.cfx_negocio_premium(n) end
$$;
-- El negocio de quien llama, solo si es el dueño (null si no).
create or replace function public.cfx_promo_mi_negocio() returns uuid
language sql stable security definer set search_path = '' as $$
  select n from (select public.cfx_negocio_cuenta(auth.uid()) n) x where n is not null and public.cfx_negocio_dueno(n) = auth.uid()
$$;
create or replace function public.cfx_promos_mias() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare n uuid := public.cfx_promo_mi_negocio();
begin
  if n is null then raise exception 'Solo el dueño del negocio'; end if;
  return jsonb_build_object('puede', public.cfx_promos_puede(n), 'lista', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'titulo', a.titulo, 'texto', a.texto,
    'imagen', a.imagen, 'boton', a.boton, 'link', a.link, 'desde', a.desde, 'hasta', a.hasta, 'activo', a.activo,
    'vistas', (select count(*) from public.cfx_anuncio_vistos v where v.anuncio = a.id),
    'clics', (select count(*) from public.cfx_anuncio_vistos v where v.anuncio = a.id and v.clic is not null),
    'cierres', (select count(*) from public.cfx_anuncio_vistos v where v.anuncio = a.id and v.cerrado is not null)) order by a.creado desc)
    from public.cfx_anuncios a where a.negocio = n), '[]'));
end $$;
create or replace function public.cfx_promo_guardar(p jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare n uuid := public.cfx_promo_mi_negocio(); i uuid := nullif(p ->> 'id', '')::uuid; r uuid; act boolean := coalesce((p ->> 'activo')::boolean, true);
  lk text := trim(coalesce(p ->> 'link', '')); de date := nullif(p ->> 'desde', '')::date; ha date := nullif(p ->> 'hasta', '')::date;
begin
  if n is null then raise exception 'Solo el dueño del negocio'; end if;
  if not public.cfx_promos_puede(n) then raise exception '📣 Promo destacada es un módulo 🧩: actívalo en Mi plan y módulos'; end if;
  if length(trim(coalesce(p ->> 'titulo', ''))) = 0 then raise exception 'Escribe el título de la promo'; end if;
  if lk <> '' and lk !~ '^https://' then raise exception 'El link debe partir con https://'; end if;
  if ha is not null and de is not null and ha < de then raise exception 'La fecha de término es antes del inicio'; end if;
  if i is null and (select count(*) from public.cfx_anuncios where negocio = n) >= 10 then raise exception 'Máximo 10 promos guardadas: borra alguna'; end if;
  if act and (select count(*) from public.cfx_anuncios where negocio = n and activo and id is distinct from i) >= 3 then raise exception 'Máximo 3 promos activas a la vez: pausa alguna'; end if;
  if i is null then
    insert into public.cfx_anuncios (id, campana, negocio, publico, titulo, texto, imagen, boton, link, desde, hasta, activo)
    values (gen_random_uuid(), gen_random_uuid(), n, 'clientes', left(trim(p ->> 'titulo'), 80), left(trim(coalesce(p ->> 'texto', '')), 240), trim(coalesce(p ->> 'imagen', '')),
            case when lk = '' then '' else left(trim(coalesce(nullif(p ->> 'boton', ''), 'Ver')), 30) end, lk, de, ha, act) returning id into r;
  else
    update public.cfx_anuncios set titulo = left(trim(p ->> 'titulo'), 80), texto = left(trim(coalesce(p ->> 'texto', '')), 240), imagen = trim(coalesce(p ->> 'imagen', '')),
      boton = case when lk = '' then '' else left(trim(coalesce(nullif(p ->> 'boton', ''), 'Ver')), 30) end, link = lk, desde = de, hasta = ha, activo = act
    where id = i and negocio = n returning id into r;
    if r is null then raise exception 'Promo no encontrada'; end if;
  end if;
  return r;
end $$;
create or replace function public.cfx_promo_borrar(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare n uuid := public.cfx_promo_mi_negocio();
begin
  if n is null then raise exception 'Solo el dueño del negocio'; end if;
  delete from public.cfx_anuncios where id = p_id and negocio = n;
end $$;
revoke all on function public.cfx_promo_negocios(uuid), public.cfx_promos_puede(uuid), public.cfx_promo_mi_negocio() from public, anon, authenticated;
revoke all on function public.cfx_promos_mias(), public.cfx_promo_guardar(jsonb), public.cfx_promo_borrar(uuid) from public, anon;
grant execute on function public.cfx_promos_mias(), public.cfx_promo_guardar(jsonb), public.cfx_promo_borrar(uuid) to authenticated;

-- Lo que ve la persona: anuncios activos, vigentes, de su público y que no cerró (máx. 3). La app no los pide para admin/socio.
create or replace function public.cfx_anuncios_ver() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare u uuid := auth.uid(); hoy date := (now() at time zone 'America/Santiago')::date;
begin
  if u is null then return '[]'; end if;
  -- G96 b: + 📣 promos de los negocios de los que es cliente (con el nombre del negocio en 'de'), después de las de CodeFix.
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'titulo', a.titulo, 'texto', a.texto, 'imagen', a.imagen, 'boton', a.boton, 'link', a.link, 'de', a.de) order by a.k, a.orden, a.creado)
    from (select a.*, case when a.negocio is null then 0 else 1 end k, (select x ->> 'nombre' from jsonb_array_elements(ng) x where x ->> 'n' = a.negocio::text limit 1) de
          from public.cfx_anuncios a, (select public.cfx_promo_negocios(u) ng) g
          where a.activo and (a.desde is null or a.desde <= hoy) and (a.hasta is null or a.hasta >= hoy)
            and not exists (select 1 from public.cfx_anuncio_vistos v where v.anuncio = a.id and v.cuenta = u and v.cerrado is not null)
            and (case when a.negocio is null then a.publico = 'todos' or u in (select d from public.cfx_destinatarios(a.publico) d)
                      else exists (select 1 from jsonb_array_elements(ng) x where x ->> 'n' = a.negocio::text) and public.cfx_promos_puede(a.negocio) end)
          order by case when a.negocio is null then 0 else 1 end, a.orden, a.creado limit 3) a), '[]');
end $$;

-- Marca vista / clic / cierre (una fila por persona y anuncio: no se infla contando de nuevo).
create or replace function public.cfx_anuncio_marcar(p_id uuid, p_que text) returns void
language plpgsql security definer set search_path = '' as $$
declare u uuid := auth.uid();
begin
  if u is null or p_que not in ('vista', 'clic', 'cierre') or not exists (select 1 from public.cfx_anuncios where id = p_id) then return; end if;
  insert into public.cfx_anuncio_vistos (anuncio, cuenta) values (p_id, u) on conflict do nothing;
  if p_que = 'clic' then update public.cfx_anuncio_vistos set clic = coalesce(clic, now()) where anuncio = p_id and cuenta = u;
  elsif p_que = 'cierre' then update public.cfx_anuncio_vistos set cerrado = coalesce(cerrado, now()) where anuncio = p_id and cuenta = u; end if;
end $$;
revoke all on function public.cfx_anuncios_publicar(uuid, text, jsonb), public.cfx_anuncios_quitar(uuid), public.cfx_anuncios_admin(), public.cfx_anuncios_ver(), public.cfx_anuncio_marcar(uuid, text) from public, anon;
grant execute on function public.cfx_anuncios_publicar(uuid, text, jsonb), public.cfx_anuncios_quitar(uuid), public.cfx_anuncios_admin(), public.cfx_anuncios_ver(), public.cfx_anuncio_marcar(uuid, text) to authenticated;

-- ---------------------------------------------------------------------
-- G98 ⚡ MERCADO PAGO PROPIO DE CADA NEGOCIO (cobrar a SUS clientes: abonos, arriendos, órdenes…). La plata llega directo al negocio.
--   El dueño pega su Access Token una vez (cfx_mp_neg_guardar; nadie lo puede leer después, ni el equipo ni la app).
--   La app crea un cobro con cfx_mp_neg_cobro(negocio, ref, título, monto, volver, vence) → url de Mercado Pago.
--   Al volver (cfx_mp_neg_revisar(ref)) o cada 1 min (cron 'cfx-mp-neg') la BASE consulta a Mercado Pago: aprobado + CLP + monto
--   completo + n° de pago usado 1 sola vez → marca el cobro pagado y llama al gancho de la app cfx_mp_neg_pagado_app(ref, pago, monto).
--   ref = '<tipo>:<id>' (ej. 'reserva:uuid'); la app decide qué hacer al pagarse (agendar, extender, etc.).
--   Despega tiene su propio mp_cuentas (pedidos) desde antes: no se toca.
-- ---------------------------------------------------------------------
create table if not exists public.cfx_mp_negocio (
  negocio    uuid primary key,
  token      text not null,
  nick       text,
  activo     boolean not null default true,
  updated_at timestamptz not null default now()
);
alter table public.cfx_mp_negocio enable row level security;
alter table public.cfx_mp_negocio add column if not exists llave_desde timestamptz not null default now(); -- G112 c2
revoke all on public.cfx_mp_negocio from anon, authenticated;

create table if not exists public.cfx_mp_neg_cobros (
  id         uuid primary key default gen_random_uuid(),
  negocio    uuid not null,
  ref        text not null,
  titulo     text,
  monto      int not null check (monto > 0),
  vence      timestamptz,
  pago       text unique,
  pagado_at  timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists cfx_mp_neg_cobros_ref on public.cfx_mp_neg_cobros (ref, created_at desc);
create index if not exists cfx_mp_neg_cobros_pend on public.cfx_mp_neg_cobros (created_at) where pago is null;
alter table public.cfx_mp_neg_cobros enable row level security;
revoke all on public.cfx_mp_neg_cobros from anon, authenticated;

-- El negocio de quien llama, solo si es el dueño (null si no).
create or replace function public.cfx_mp_neg_mio() returns uuid
language sql stable security definer set search_path = '' as $$
  select n from (select public.cfx_negocio_cuenta(auth.uid()) n) x where n is not null and public.cfx_negocio_dueno(n) = auth.uid()
$$;

-- G107: "cobro automático" = su ⚡ Mercado Pago O su 💳 Flow (Webpay). cfx_mp_neg_mp = solo Mercado Pago (suscripciones G106).
create table if not exists public.cfx_flow_negocio (
  negocio    uuid primary key,
  apikey     text not null,
  secret     text not null,
  sandbox    boolean not null default false,
  activo     boolean not null default true,
  updated_at timestamptz not null default now()
);
alter table public.cfx_flow_negocio enable row level security;
alter table public.cfx_flow_negocio add column if not exists llave_desde timestamptz not null default now(); -- G112 c2
revoke all on public.cfx_flow_negocio from anon, authenticated;
alter table public.cfx_mp_neg_cobros add column if not exists medio text not null default 'mp';
alter table public.cfx_mp_neg_cobros add column if not exists volver text;

-- G162: el token del Mercado Pago del negocio: su cfx_mp_negocio o, si la app tiene el suyo de antes, el gancho
--   cfx_mp_neg_token_app(negocio, solo_activo) → token (Despega: mp_cuentas). p_activo = solo si está activo.
create or replace function public.cfx_mp_neg_tk(p_negocio uuid, p_activo boolean default true) returns text
language plpgsql stable security definer set search_path = '' as $$
declare tk text;
begin
  if p_negocio is null then return null; end if;
  select public.cfx_secreto(token) into tk from public.cfx_mp_negocio where negocio = p_negocio and (activo or not coalesce(p_activo, true));
  if tk is null and to_regprocedure('public.cfx_mp_neg_token_app(uuid, boolean)') is not null then
    execute 'select public.cfx_mp_neg_token_app($1, $2)' into tk using p_negocio, coalesce(p_activo, true);
  end if;
  return nullif(tk, '');
end $$;
revoke all on function public.cfx_mp_neg_tk(uuid, boolean) from public, anon, authenticated;
create or replace function public.cfx_mp_neg_mp(p_negocio uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.cfx_mp_neg_tk(p_negocio, true) is not null
$$;
create or replace function public.cfx_flow_neg_on(p_negocio uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.cfx_flow_negocio where negocio = p_negocio and activo)
$$;
create or replace function public.cfx_mp_neg_activo(p_negocio uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.cfx_mp_neg_mp(p_negocio) or public.cfx_flow_neg_on(p_negocio)
$$;
-- Para la pantalla del cliente: qué botones mostrar.
create or replace function public.cfx_mp_neg_medios(p_negocio uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('mp', public.cfx_mp_neg_mp(p_negocio), 'flow', public.cfx_flow_neg_on(p_negocio))
$$;

create or replace function public.cfx_mp_neg_estado() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('dueno', n is not null, 'conectado', m.negocio is not null, 'activo', coalesce(m.activo, false), 'nick', m.nick, 'fin', right(public.cfx_secreto(m.token), 4),
    'desde', m.llave_desde, 'rotar', coalesce(m.llave_desde < now() - interval '365 days', false))
  from (select public.cfx_mp_neg_mio() n) x left join public.cfx_mp_negocio m on m.negocio = x.n
$$;

-- El dueño conecta (token), activa/pausa (p_activo) o desconecta (sin token y p_activo null).
create or replace function public.cfx_mp_neg_guardar(p_token text, p_activo boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n uuid := public.cfx_mp_neg_mio(); tk text := nullif(regexp_replace(coalesce(p_token, ''), '\s', '', 'g'), ''); r jsonb;
begin
  if n is null then raise exception 'Solo el dueño del negocio'; end if;
  if tk is null then
    if p_activo is null then delete from public.cfx_mp_negocio where negocio = n;
    else
      update public.cfx_mp_negocio set activo = p_activo, updated_at = now() where negocio = n;
      if not found and p_activo then raise exception 'Pega tu Access Token de Mercado Pago'; end if;
    end if;
    return public.cfx_mp_neg_estado();
  end if;
  if tk !~ '^(APP_USR|TEST)-[A-Za-z0-9-]{20,}$' or length(tk) > 300 then raise exception 'Ese no es un Access Token: empieza con APP_USR-'; end if;
  r := public.cfx_mp_api(tk, 'GET', '/users/me');
  if coalesce((r ->> 'status')::int, 0) = 0 then raise exception 'No se pudo conectar con Mercado Pago. Intenta de nuevo.'; end if;
  if (r ->> 'status')::int <> 200 then raise exception 'Mercado Pago no aceptó el token: copia el Access Token de producción'; end if;
  insert into public.cfx_mp_negocio (negocio, token, nick, activo)
  values (n, tk, left(coalesce(r #>> '{body,nickname}', r #>> '{body,email}', ''), 80), coalesce(p_activo, true))
  on conflict (negocio) do update set token = excluded.token, nick = excluded.nick, activo = excluded.activo, updated_at = now();
  return public.cfx_mp_neg_estado();
end $$;

-- La app pide el cobro (solo desde sus funciones; no se llama directo). Devuelve { ok, url } o { ok: false, error }.
-- G107: p_medio 'mp' | 'flow' (null = Mercado Pago si está, si no Flow).
drop function if exists public.cfx_mp_neg_cobro(uuid, text, text, int, text, timestamptz);
create or replace function public.cfx_mp_neg_cobro(p_negocio uuid, p_ref text, p_titulo text, p_monto int, p_volver text, p_vence timestamptz default null, p_medio text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare tk text; c public.cfx_mp_neg_cobros; r jsonb; v text := left(coalesce(p_volver, ''), 500);
        md text := coalesce(p_medio, case when public.cfx_mp_neg_mp(p_negocio) then 'mp' else 'flow' end);
begin
  if md = 'flow' then return public.cfx_flow_neg_cobro(p_negocio, p_ref, p_titulo, p_monto, p_volver, p_vence); end if;
  tk := public.cfx_mp_neg_tk(p_negocio, true);
  if tk is null then return jsonb_build_object('ok', false, 'error', 'Este negocio no tiene Mercado Pago activo'); end if;
  if coalesce(p_monto, 0) < 1 then return jsonb_build_object('ok', false, 'error', 'Monto no válido'); end if;
  if p_vence is not null and p_vence < now() + interval '1 minute' then return jsonb_build_object('ok', false, 'error', 'Se pasó el tiempo para pagar'); end if;
  if exists (select 1 from public.cfx_mp_neg_cobros where ref = p_ref and pago is not null) then return jsonb_build_object('ok', false, 'error', 'Esto ya está pagado'); end if;
  if v !~ '^https://[^\s"<>]+$' then v := null; end if;
  insert into public.cfx_mp_neg_cobros (negocio, ref, titulo, monto, vence) values (p_negocio, left(p_ref, 120), left(coalesce(p_titulo, 'Pago'), 120), p_monto, p_vence)
  returning * into c;
  r := public.cfx_mp_api(tk, 'POST', '/checkout/preferences', jsonb_build_object(
    'items', jsonb_build_array(jsonb_build_object('id', c.id, 'title', c.titulo, 'quantity', 1, 'currency_id', 'CLP', 'unit_price', c.monto)),
    'external_reference', c.id::text,
    'payment_methods', jsonb_build_object('excluded_payment_types', jsonb_build_array(jsonb_build_object('id', 'ticket'))))
    || public.cfx_mp_notif('n:' || c.id::text)
    || case when p_vence is null then '{}'::jsonb else jsonb_build_object('expires', true,
         'expiration_date_to', to_char(p_vence at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS".000+00:00"')) end
    || case when v is null then '{}'::jsonb else jsonb_build_object('back_urls', jsonb_build_object('success', v, 'pending', v, 'failure', v), 'auto_return', 'approved') end);
  if coalesce((r ->> 'status')::int, 0) not in (200, 201) or r #>> '{body,init_point}' is null then
    delete from public.cfx_mp_neg_cobros where id = c.id;
    return jsonb_build_object('ok', false, 'error', 'Mercado Pago no respondió. Intenta de nuevo o usa otro medio de pago.');
  end if;
  return jsonb_build_object('ok', true, 'url', r #>> '{body,init_point}');
end $$;

-- Pregunta a Mercado Pago por UN cobro; si está aprobado (CLP, monto completo, n° no usado) lo marca y llama al gancho de la app.
create or replace function public.cfx_mp_neg_confirmar(p_id uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
declare c public.cfx_mp_neg_cobros; tk text; r jsonb; pg jsonb;
begin
  select * into c from public.cfx_mp_neg_cobros where id = p_id for update skip locked;
  if c.id is null then return false; end if;
  if c.pago is not null then return true; end if;
  if c.medio = 'flow' then return public.cfx_flow_neg_confirmar(c); end if;  -- G107
  tk := public.cfx_mp_neg_tk(c.negocio, false);
  if tk is null then return false; end if;
  r := public.cfx_mp_api(tk, 'GET', '/v1/payments/search?sort=date_created&criteria=desc&external_reference=' || c.id::text);
  select e into pg from jsonb_array_elements(coalesce(r #> '{body,results}', '[]'::jsonb)) e
  where e ->> 'status' = 'approved' and e ->> 'external_reference' = c.id::text
    and coalesce(e ->> 'currency_id', 'CLP') = 'CLP' and (e ->> 'transaction_amount')::numeric >= c.monto
    and not exists (select 1 from public.cfx_mp_neg_cobros u where u.pago = left(e ->> 'id', 40)) limit 1;
  if pg is null then return false; end if;
  update public.cfx_mp_neg_cobros set pago = left(pg ->> 'id', 40), pagado_at = now() where id = c.id;
  if c.ref like 'rcob:%' then perform public.cfx_recurrente_cobrado(c.ref, left(pg ->> 'id', 40), c.monto, 'mp');  -- G162 🔁
  elsif to_regprocedure('public.cfx_mp_neg_pagado_app(text, text, integer)') is not null then
    execute 'select public.cfx_mp_neg_pagado_app($1, $2, $3)' using c.ref, left(pg ->> 'id', 40), c.monto;
  end if;
  return true;
end $$;

-- Al volver de Mercado Pago: revisa los cobros de esa referencia (la app lo llama dentro de su propia función, con su control de acceso).
create or replace function public.cfx_mp_neg_revisar(p_ref text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare i uuid;
begin
  if exists (select 1 from public.cfx_mp_neg_cobros where ref = p_ref and pago is not null) then return true; end if;
  for i in select id from public.cfx_mp_neg_cobros where ref = p_ref and pago is null and created_at > now() - interval '3 days' order by created_at desc limit 5 loop
    if public.cfx_mp_neg_confirmar(i) then return true; end if;
  end loop;
  return false;
end $$;

create or replace function public.cfx_mp_neg_pagado(p_ref text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.cfx_mp_neg_cobros where ref = p_ref and pago is not null)
$$;

-- Cada 1 min: cobros abiertos de los últimos 2 días (por si la persona no volvió a la página).
create or replace function public.cfx_mp_neg_revisar_pendientes() returns int
language plpgsql security definer set search_path = '' as $$
declare i uuid; n int := 0;
begin
  for i in select id from public.cfx_mp_neg_cobros c where pago is null and created_at > now() - interval '2 days'
             and (vence is null or vence > now() - interval '30 minutes')
             and not exists (select 1 from public.cfx_mp_neg_cobros p where p.ref = c.ref and p.pago is not null)
           order by created_at desc limit 40 loop
    if public.cfx_mp_neg_confirmar(i) then n := n + 1; end if;
  end loop;
  delete from public.cfx_mp_neg_cobros where pago is null and created_at < now() - interval '30 days';
  return n;
end $$;

-- ---------------------------------------------------------------------
-- G107 💳 FLOW PROPIO DE CADA NEGOCIO (Webpay débito/crédito, transferencia y MACH; la plata llega a SU cuenta Flow).
--   Mismo molde que su Mercado Pago: el dueño pega API Key + Secret Key 1 vez (nadie las lee después). El cobro va en
--   cfx_mp_neg_cobros (medio 'flow'), se confirma con getStatusByCommerceId (pagado + CLP + monto completo + n° de Flow 1 vez)
--   al volver, con el aviso de Flow (función ?cfx_mp=n:<id>) y con el cron 'cfx-mp-neg' → mismo gancho cfx_mp_neg_pagado_app.
--   Flow exige el correo de quien paga: el de la persona con sesión; si no hay (invitado), el del dueño (le llega el recibo).
-- ---------------------------------------------------------------------
create or replace function public.cfx_flow_neg_cfg(p_negocio uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('apikey', public.cfx_secreto(apikey), 'secret', public.cfx_secreto(secret), 'sandbox', sandbox) from public.cfx_flow_negocio where negocio = p_negocio
$$;

create or replace function public.cfx_flow_neg_cobro(p_negocio uuid, p_ref text, p_titulo text, p_monto int, p_volver text, p_vence timestamptz default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare f jsonb; c public.cfx_mp_neg_cobros; r jsonb; v text := left(coalesce(p_volver, ''), 500); n text; em text;
begin
  if not public.cfx_flow_neg_on(p_negocio) then return jsonb_build_object('ok', false, 'error', 'Este negocio no tiene Webpay (Flow) activo'); end if;
  f := public.cfx_flow_neg_cfg(p_negocio);
  if coalesce(p_monto, 0) < 350 then return jsonb_build_object('ok', false, 'error', 'Webpay cobra desde $350. Usa otro medio de pago.'); end if;
  if p_vence is not null and p_vence < now() + interval '1 minute' then return jsonb_build_object('ok', false, 'error', 'Se pasó el tiempo para pagar'); end if;
  if exists (select 1 from public.cfx_mp_neg_cobros where ref = p_ref and pago is not null) then return jsonb_build_object('ok', false, 'error', 'Esto ya está pagado'); end if;
  if v !~ '^https://[^\s"<>]+$' then v := null; end if;
  select email into em from auth.users where id = auth.uid();
  if coalesce(em, '') !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then select email into em from auth.users where id = public.cfx_negocio_dueno(p_negocio); end if;
  if coalesce(em, '') !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then return jsonb_build_object('ok', false, 'error', 'Falta un correo para Webpay. Usa otro medio de pago.'); end if;
  insert into public.cfx_mp_neg_cobros (negocio, ref, titulo, monto, vence, medio, volver)
  values (p_negocio, left(p_ref, 120), left(coalesce(p_titulo, 'Pago'), 120), p_monto, p_vence, 'flow', v) returning * into c;
  n := public.cfx_mp_notif('n:' || c.id::text) ->> 'notification_url';
  if n is null and v is null then
    delete from public.cfx_mp_neg_cobros where id = c.id;
    return jsonb_build_object('ok', false, 'error', 'Webpay no está listo en esta app. Usa otro medio de pago.');
  end if;
  r := public.cfx_flow_api('POST', '/payment/create', jsonb_build_object('commerceOrder', c.id::text, 'subject', c.titulo,
    'currency', 'CLP', 'amount', c.monto::text, 'email', lower(em), 'paymentMethod', '9',
    'urlConfirmation', coalesce(n, v), 'urlReturn', coalesce(n || '&cfx_volver=1', v))
    || case when p_vence is null then '{}'::jsonb else jsonb_build_object('timeout', greatest(120, least(86400, extract(epoch from p_vence - now())::int))::text) end, f);
  if coalesce((r ->> 'status')::int, 0) <> 200 or coalesce(r #>> '{body,url}', '') !~ '^https://' or coalesce(r #>> '{body,token}', '') = '' then
    delete from public.cfx_mp_neg_cobros where id = c.id;
    return jsonb_build_object('ok', false, 'error', 'Webpay (Flow) no respondió. Intenta de nuevo o usa otro medio de pago.');
  end if;
  return jsonb_build_object('ok', true, 'url', (r #>> '{body,url}') || '?token=' || public.cfx_url_cod(r #>> '{body,token}'));
end $$;

create or replace function public.cfx_flow_neg_confirmar(c public.cfx_mp_neg_cobros) returns boolean
language plpgsql security definer set search_path = '' as $$
declare f jsonb := public.cfx_flow_neg_cfg(c.negocio); r jsonb; b jsonb; nro text;
begin
  if f is null then return false; end if;
  r := public.cfx_flow_api('GET', '/payment/getStatusByCommerceId', jsonb_build_object('commerceId', c.id::text), f);
  b := r -> 'body';
  if coalesce((r ->> 'status')::int, 0) <> 200 or b is null or coalesce((b ->> 'status')::int, 0) <> 2 or b ->> 'commerceOrder' is distinct from c.id::text
     or coalesce(b ->> 'currency', 'CLP') <> 'CLP' or coalesce((b ->> 'amount')::numeric, 0) < c.monto or coalesce(b ->> 'flowOrder', '') = '' then return false; end if;
  nro := 'flow:' || left(b ->> 'flowOrder', 34);
  if exists (select 1 from public.cfx_mp_neg_cobros u where u.pago = nro) then return false; end if;
  update public.cfx_mp_neg_cobros set pago = nro, pagado_at = now() where id = c.id;
  if c.ref like 'rcob:%' then perform public.cfx_recurrente_cobrado(c.ref, nro, c.monto, 'flow');  -- G162 🔁
  elsif to_regprocedure('public.cfx_mp_neg_pagado_app(text, text, integer)') is not null then
    execute 'select public.cfx_mp_neg_pagado_app($1, $2, $3)' using c.ref, nro, c.monto;
  end if;
  return true;
end $$;

create or replace function public.cfx_flow_neg_estado() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('dueno', n is not null, 'conectado', f.negocio is not null, 'activo', coalesce(f.activo, false), 'sandbox', coalesce(f.sandbox, false), 'fin', right(public.cfx_secreto(f.apikey), 4),
    'desde', f.llave_desde, 'rotar', coalesce(f.llave_desde < now() - interval '365 days', false))
  from (select public.cfx_mp_neg_mio() n) x left join public.cfx_flow_negocio f on f.negocio = x.n
$$;

-- El dueño conecta (llaves), activa/pausa (p_activo) o desconecta (sin llaves y p_activo null).
create or replace function public.cfx_flow_neg_guardar(p_apikey text, p_secret text, p_activo boolean, p_sandbox boolean default false) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n uuid := public.cfx_mp_neg_mio(); k text := nullif(regexp_replace(coalesce(p_apikey, ''), '\s', '', 'g'), '');
        sc text := nullif(regexp_replace(coalesce(p_secret, ''), '\s', '', 'g'), ''); r jsonb;
begin
  if n is null then raise exception 'Solo el dueño del negocio'; end if;
  if k is null and sc is null then
    if p_activo is null then delete from public.cfx_flow_negocio where negocio = n;
    else
      update public.cfx_flow_negocio set activo = p_activo, updated_at = now() where negocio = n;
      if not found and p_activo then raise exception 'Pega tu API Key y tu Secret Key de Flow'; end if;
    end if;
    return public.cfx_flow_neg_estado();
  end if;
  if k is null or sc is null then raise exception 'Pega las 2 llaves: API Key y Secret Key'; end if;
  if k !~ '^[A-Za-z0-9-]{20,80}$' then raise exception 'Esa no parece una API Key de Flow (Integración → API Keys)'; end if;
  if sc !~ '^[A-Za-z0-9]{20,100}$' then raise exception 'Esa no parece una Secret Key de Flow'; end if;
  r := public.cfx_flow_api('GET', '/payment/getStatusByCommerceId', jsonb_build_object('commerceId', 'cfx-prueba'),
    jsonb_build_object('apikey', k, 'secret', sc, 'sandbox', coalesce(p_sandbox, false)));
  if coalesce((r ->> 'status')::int, 0) = 0 then raise exception 'No se pudo conectar con Flow. Intenta de nuevo.'; end if;
  if (r ->> 'status')::int in (401, 403) then raise exception 'Flow no aceptó las llaves: cópialas de nuevo (¿son de producción o de pruebas?)'; end if;
  insert into public.cfx_flow_negocio (negocio, apikey, secret, sandbox, activo) values (n, k, sc, coalesce(p_sandbox, false), coalesce(p_activo, true))
  on conflict (negocio) do update set apikey = excluded.apikey, secret = excluded.secret, sandbox = excluded.sandbox, activo = excluded.activo, updated_at = now();
  return public.cfx_flow_neg_estado();
end $$;

revoke all on function public.cfx_flow_neg_cfg(uuid), public.cfx_flow_neg_cobro(uuid, text, text, int, text, timestamptz), public.cfx_flow_neg_confirmar(public.cfx_mp_neg_cobros) from public, anon, authenticated;
revoke all on function public.cfx_flow_neg_estado(), public.cfx_flow_neg_guardar(text, text, boolean, boolean) from public, anon;
grant execute on function public.cfx_flow_neg_estado(), public.cfx_flow_neg_guardar(text, text, boolean, boolean) to authenticated;

revoke all on function public.cfx_mp_neg_mio(), public.cfx_mp_neg_activo(uuid), public.cfx_mp_neg_cobro(uuid, text, text, int, text, timestamptz, text),
  public.cfx_mp_neg_mp(uuid), public.cfx_flow_neg_on(uuid), public.cfx_mp_neg_medios(uuid),
  public.cfx_mp_neg_confirmar(uuid), public.cfx_mp_neg_revisar(text), public.cfx_mp_neg_pagado(text), public.cfx_mp_neg_revisar_pendientes() from public, anon, authenticated;
revoke all on function public.cfx_mp_neg_estado(), public.cfx_mp_neg_guardar(text, boolean) from public, anon;
grant execute on function public.cfx_mp_neg_estado(), public.cfx_mp_neg_guardar(text, boolean) to authenticated;
do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'cfx-mp-neg';
  perform cron.schedule('cfx-mp-neg', '* * * * *', 'select public.cfx_mp_neg_revisar_pendientes()');
exception when others then
  raise notice 'Revisión de Mercado Pago de los negocios no programada (%).', sqlerrm;
end $$;

-- ---------------------------------------------------------------------
-- G106 ⚡ PAGO AUTOMÁTICO CON TARJETA (suscripción "preapproval" de Mercado Pago, con el MP PROPIO del negocio).
--   La persona autoriza su tarjeta 1 vez en Mercado Pago; MP la cobra sola cada mes, sin que nadie toque nada.
--   La app crea la suscripción con cfx_mp_neg_suscribir(negocio, ref, título, monto, correo, volver, inicio) → url de MP.
--   La BASE pregunta a MP (al volver y con el cron 'cfx-mp-neg'): estado de la suscripción + cobros aprobados (CLP, monto
--   completo, cada cobro 1 sola vez) → gancho de la app cfx_mp_neg_sub_app(ref, evento, pago, monto); evento = 'activa' | 'cobro' | 'cancelada'.
--   cfx_mp_neg_sub_cancelar(ref) la apaga EN Mercado Pago (si MP no responde, no se marca: se reintenta).
-- ---------------------------------------------------------------------
create table if not exists public.cfx_mp_neg_subs (
  id          uuid primary key default gen_random_uuid(),
  negocio     uuid not null,
  ref         text not null,
  titulo      text,
  monto       int not null check (monto > 0),
  preapproval text unique,
  estado      text not null default 'pendiente' check (estado in ('pendiente', 'activa', 'pausada', 'cancelada')),
  cobros      int not null default 0,
  ultimo_at   timestamptz,
  revisado_at timestamptz,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index if not exists cfx_mp_neg_subs_ref on public.cfx_mp_neg_subs (ref, created_at desc);
create index if not exists cfx_mp_neg_subs_viva on public.cfx_mp_neg_subs (revisado_at) where estado <> 'cancelada';
alter table public.cfx_mp_neg_subs enable row level security;
revoke all on public.cfx_mp_neg_subs from anon, authenticated;

create table if not exists public.cfx_mp_neg_sub_pagos (
  id    text primary key,          -- n° del cobro autorizado de MP (1 sola vez)
  sub   uuid not null,
  pago  text,
  monto int not null,
  at    timestamptz not null default now()
);
alter table public.cfx_mp_neg_sub_pagos enable row level security;
revoke all on public.cfx_mp_neg_sub_pagos from anon, authenticated;

create or replace function public._cfx_mp_neg_sub_gancho(p_ref text, p_evento text, p_pago text, p_monto int) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if p_ref like 'rec:%' then perform public.cfx_recurrente_auto_evento(p_ref, p_evento, p_pago, p_monto); return; end if;  -- G162 🔁
  if to_regprocedure('public.cfx_mp_neg_sub_app(text, text, text, integer)') is not null then
    execute 'select public.cfx_mp_neg_sub_app($1, $2, $3, $4)' using p_ref, p_evento, p_pago, p_monto;
  end if;
end $$;

-- La app pide la suscripción (solo desde sus funciones). Devuelve { ok, url } o { ok: false, error }.
-- G162: p_dias (7…365) = cada cuántos días cobra MP (null = 1 vez al mes, como siempre).
create or replace function public.cfx_mp_neg_suscribir_cada(p_negocio uuid, p_ref text, p_titulo text, p_monto int, p_email text, p_volver text, p_inicio timestamptz, p_dias int) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare tk text; s public.cfx_mp_neg_subs; r jsonb; v text := left(coalesce(p_volver, ''), 500); m text := lower(trim(coalesce(p_email, '')));
  ini timestamptz := greatest(coalesce(p_inicio, now()), now() + interval '5 minutes');
begin
  tk := public.cfx_mp_neg_tk(p_negocio, true);
  if tk is null then return jsonb_build_object('ok', false, 'error', 'Este negocio no tiene Mercado Pago activo'); end if;
  if coalesce(p_monto, 0) < 1 then return jsonb_build_object('ok', false, 'error', 'Monto no válido'); end if;
  if m !~ '^[^@\s"<>]+@[^@\s"<>]+\.[a-z]{2,}$' or length(m) > 120 then return jsonb_build_object('ok', false, 'error', 'Escribe el correo de tu cuenta de Mercado Pago'); end if;
  if v !~ '^https://[^\s"<>]+$' then return jsonb_build_object('ok', false, 'error', 'Falta la dirección de regreso'); end if;
  if exists (select 1 from public.cfx_mp_neg_subs where ref = p_ref and estado in ('activa', 'pausada')) then
    return jsonb_build_object('ok', false, 'error', 'Ya tienes el pago automático');
  end if;
  update public.cfx_mp_neg_subs set estado = 'cancelada', updated_at = now() where ref = p_ref and estado = 'pendiente';  -- intento anterior sin autorizar
  insert into public.cfx_mp_neg_subs (negocio, ref, titulo, monto) values (p_negocio, left(p_ref, 120), left(coalesce(p_titulo, 'Pago mensual'), 120), p_monto)
  returning * into s;
  r := public.cfx_mp_api(tk, 'POST', '/preapproval', jsonb_build_object(
    'reason', s.titulo, 'external_reference', s.id::text, 'payer_email', m, 'back_url', v, 'status', 'pending',
    'auto_recurring', jsonb_build_object('frequency', case when p_dias between 7 and 365 then p_dias else 1 end, 'frequency_type', case when p_dias between 7 and 365 then 'days' else 'months' end, 'currency_id', 'CLP', 'transaction_amount', s.monto,
      'start_date', to_char(ini at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS".000+00:00"'))));
  if coalesce((r ->> 'status')::int, 0) not in (200, 201) or r #>> '{body,init_point}' is null or r #>> '{body,id}' is null then
    delete from public.cfx_mp_neg_subs where id = s.id;
    return jsonb_build_object('ok', false, 'error', coalesce('Mercado Pago: ' || left(r #>> '{body,message}', 160), 'Mercado Pago no respondió. Intenta de nuevo.'));
  end if;
  update public.cfx_mp_neg_subs set preapproval = left(r #>> '{body,id}', 60), revisado_at = now() where id = s.id;
  return jsonb_build_object('ok', true, 'url', r #>> '{body,init_point}');
end $$;

create or replace function public.cfx_mp_neg_suscribir(p_negocio uuid, p_ref text, p_titulo text, p_monto int, p_email text, p_volver text, p_inicio timestamptz default null) returns jsonb
language sql security definer set search_path = '' as $$ select public.cfx_mp_neg_suscribir_cada(p_negocio, p_ref, p_titulo, p_monto, p_email, p_volver, p_inicio, null) $$;

-- Pregunta a MP por UNA suscripción: estado + cobros nuevos. Devuelve cuántos cobros nuevos encontró.
create or replace function public.cfx_mp_neg_sub_revisar(p_id uuid) returns int
language plpgsql security definer set search_path = '' as $$
declare s public.cfx_mp_neg_subs; tk text; r jsonb; e jsonb; nuevo text; n int := 0;
begin
  select * into s from public.cfx_mp_neg_subs where id = p_id for update skip locked;
  if s.id is null or s.preapproval is null or s.estado = 'cancelada' then return 0; end if;
  tk := public.cfx_mp_neg_tk(s.negocio, false);
  if tk is null then return 0; end if;
  update public.cfx_mp_neg_subs set revisado_at = now() where id = s.id;
  r := public.cfx_mp_api(tk, 'GET', '/preapproval/' || s.preapproval);
  if coalesce((r ->> 'status')::int, 0) = 200 then
    nuevo := case r #>> '{body,status}' when 'authorized' then 'activa' when 'paused' then 'pausada' when 'cancelled' then 'cancelada' else s.estado end;
    if nuevo <> s.estado then
      update public.cfx_mp_neg_subs set estado = nuevo, updated_at = now() where id = s.id;
      if nuevo in ('activa', 'cancelada') then perform public._cfx_mp_neg_sub_gancho(s.ref, nuevo, null, s.monto); end if;
    end if;
  end if;
  r := public.cfx_mp_api(tk, 'GET', '/authorized_payments/search?preapproval_id=' || s.preapproval);
  for e in select x from jsonb_array_elements(coalesce(r #> '{body,results}', '[]'::jsonb)) x
           where coalesce(x #>> '{payment,status}', '') = 'approved' and coalesce(x ->> 'preapproval_id', s.preapproval) = s.preapproval
             and coalesce(x ->> 'currency_id', 'CLP') = 'CLP' and coalesce((x ->> 'transaction_amount')::numeric, 0) >= s.monto
             and x ->> 'id' is not null loop
    insert into public.cfx_mp_neg_sub_pagos (id, sub, pago, monto) values (left(e ->> 'id', 40), s.id, left(e #>> '{payment,id}', 40), s.monto)
    on conflict do nothing;
    if found then
      n := n + 1;
      update public.cfx_mp_neg_subs set cobros = cobros + 1, ultimo_at = now(), estado = case when estado = 'pendiente' then 'activa' else estado end, updated_at = now() where id = s.id;
      perform public._cfx_mp_neg_sub_gancho(s.ref, 'cobro', left(coalesce(e #>> '{payment,id}', e ->> 'id'), 40), s.monto);
    end if;
  end loop;
  return n;
end $$;

-- La app revisa las suscripciones de una referencia (al volver de MP), dentro de su propia función con su control de acceso.
create or replace function public.cfx_mp_neg_sub_revisar_ref(p_ref text) returns int
language plpgsql security definer set search_path = '' as $$
declare i uuid; n int := 0;
begin
  for i in select id from public.cfx_mp_neg_subs where ref = p_ref and estado <> 'cancelada' order by created_at desc limit 3 loop
    n := n + public.cfx_mp_neg_sub_revisar(i);
  end loop;
  return n;
end $$;

-- Lo que la app muestra: la suscripción viva más nueva de esa referencia (o null).
create or replace function public.cfx_mp_neg_sub_ver(p_ref text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('estado', estado, 'monto', monto, 'cobros', cobros, 'ultimo', ultimo_at, 'desde', created_at)
  from public.cfx_mp_neg_subs where ref = p_ref and estado <> 'cancelada' order by created_at desc limit 1
$$;

-- Apaga en Mercado Pago todas las suscripciones vivas de esa referencia. false = MP no respondió (no se marca; se reintenta).
create or replace function public.cfx_mp_neg_sub_cancelar(p_ref text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare s public.cfx_mp_neg_subs; tk text; r jsonb; todo boolean := true;
begin
  for s in select * from public.cfx_mp_neg_subs where ref = p_ref and estado <> 'cancelada' for update loop
    tk := public.cfx_mp_neg_tk(s.negocio, false);
    if s.preapproval is not null and tk is not null then
      r := public.cfx_mp_api(tk, 'PUT', '/preapproval/' || s.preapproval, jsonb_build_object('status', 'cancelled'));
      if coalesce((r ->> 'status')::int, 0) not in (200, 201) and coalesce(r #>> '{body,status}', '') <> 'cancelled' then todo := false; continue; end if;
    end if;
    update public.cfx_mp_neg_subs set estado = 'cancelada', updated_at = now() where id = s.id;
  end loop;
  return todo;
end $$;

-- Cron: pendientes (cada 1 min, 2 días; después se dan por abandonadas) · vivas (cada 30 min).
create or replace function public.cfx_mp_neg_subs_revisar() returns int
language plpgsql security definer set search_path = '' as $$
declare i uuid; n int := 0;
begin
  update public.cfx_mp_neg_subs set estado = 'cancelada', updated_at = now() where estado = 'pendiente' and created_at < now() - interval '2 days' and cobros = 0;
  for i in select id from public.cfx_mp_neg_subs where estado <> 'cancelada' and preapproval is not null
             and (revisado_at is null or revisado_at < now() - case when estado = 'pendiente' then interval '1 minute' else interval '30 minutes' end)
           order by revisado_at nulls first limit 30 loop
    n := n + public.cfx_mp_neg_sub_revisar(i);
  end loop;
  return n;
end $$;

revoke all on function public._cfx_mp_neg_sub_gancho(text, text, text, int), public.cfx_mp_neg_suscribir(uuid, text, text, int, text, text, timestamptz), public.cfx_mp_neg_suscribir_cada(uuid, text, text, int, text, text, timestamptz, int),
  public.cfx_mp_neg_sub_revisar(uuid), public.cfx_mp_neg_sub_revisar_ref(text), public.cfx_mp_neg_sub_ver(text), public.cfx_mp_neg_sub_cancelar(text),
  public.cfx_mp_neg_subs_revisar() from public, anon, authenticated;
do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'cfx-mp-neg-subs';
  perform cron.schedule('cfx-mp-neg-subs', '* * * * *', 'select public.cfx_mp_neg_subs_revisar()');
exception when others then
  raise notice 'Revisión de pagos automáticos no programada (%).', sqlerrm;
end $$;

-- ---------- G112 c1 · 🔒 Llaves de pago y secretos a Supabase Vault (se puede volver a correr) ----------
-- G112 c2 · 🔄 Fecha de cada llave (llave_desde / 'desde'): las pantallas avisan a los 12 meses "Cámbiala".
-- Al guardar una llave (CM → Pagos, el dueño en su app, Turnstile, GitHub, Cloudflare) un trigger la pasa a Vault y en la tabla queda
-- solo 'vault:<nombre>'. Al desconectar se borra también de Vault. Sin Vault: queda como antes (la base vieja no se rompe).
create or replace function public._cfx_vault_cfg() returns trigger
language plpgsql security definer set search_path = '' as $$
declare k text; nueva boolean := false;
begin
  if tg_op = 'DELETE' then perform public.cfx_secreto_quitar('cfx_cfg_' || old.clave || '_'); return old; end if;
  if new.clave not in ('mp', 'flow') then return new; end if;
  foreach k in array array['token', 'apikey', 'secret'] loop
    if coalesce(new.valor ->> k, '') <> '' and new.valor ->> k not like 'vault:%' then
      -- G112 c2: ¿es una llave nueva? (no la misma que ya estaba) → se anota la fecha para avisar a los 12 meses.
      nueva := nueva or tg_op = 'INSERT' or new.valor ->> k is distinct from public.cfx_secreto(old.valor ->> k);
      new.valor := jsonb_set(new.valor, array[k], to_jsonb(public.cfx_secreto_poner('cfx_cfg_' || new.clave || '_' || k, new.valor ->> k)));
    end if;
  end loop;
  if nueva or (not new.valor ? 'desde' and coalesce(new.valor ->> 'token', new.valor ->> 'apikey', '') <> '') then
    new.valor := new.valor || jsonb_build_object('desde', now());
  end if;
  return new;
end $$;
create or replace function public._cfx_vault_mp_neg() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'DELETE' then perform public.cfx_secreto_quitar('cfx_mpneg_' || old.negocio); return old; end if;
  if tg_op = 'INSERT' or (new.token not like 'vault:%' and new.token is distinct from public.cfx_secreto(old.token)) then new.llave_desde := now(); end if;
  new.token := public.cfx_secreto_poner('cfx_mpneg_' || new.negocio, new.token);
  return new;
end $$;
create or replace function public._cfx_vault_flow_neg() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'DELETE' then perform public.cfx_secreto_quitar('cfx_flowneg_' || old.negocio || '_'); return old; end if;
  if tg_op = 'INSERT' or (new.apikey not like 'vault:%' and new.apikey is distinct from public.cfx_secreto(old.apikey))
     or (new.secret not like 'vault:%' and new.secret is distinct from public.cfx_secreto(old.secret)) then new.llave_desde := now(); end if;
  new.apikey := public.cfx_secreto_poner('cfx_flowneg_' || new.negocio || '_apikey', new.apikey);
  new.secret := public.cfx_secreto_poner('cfx_flowneg_' || new.negocio || '_secret', new.secret);
  return new;
end $$;
create or replace function public._cfx_vault_secretos() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'DELETE' then perform public.cfx_secreto_quitar('cfx_sec_' || old.clave || '_'); return old; end if;
  new.valor := public.cfx_secreto_poner('cfx_sec_' || new.clave || '_', new.valor);
  return new;
end $$;
revoke all on function public._cfx_vault_cfg(), public._cfx_vault_mp_neg(), public._cfx_vault_flow_neg(), public._cfx_vault_secretos() from public, anon, authenticated;
drop trigger if exists cfx_vault on public.cfx_config;
create trigger cfx_vault before insert or update on public.cfx_config for each row execute function public._cfx_vault_cfg();
drop trigger if exists cfx_vault_borrar on public.cfx_config;
create trigger cfx_vault_borrar after delete on public.cfx_config for each row when (old.clave in ('mp', 'flow')) execute function public._cfx_vault_cfg();
drop trigger if exists cfx_vault on public.cfx_mp_negocio;
create trigger cfx_vault before insert or update on public.cfx_mp_negocio for each row execute function public._cfx_vault_mp_neg();
drop trigger if exists cfx_vault_borrar on public.cfx_mp_negocio;
create trigger cfx_vault_borrar after delete on public.cfx_mp_negocio for each row execute function public._cfx_vault_mp_neg();
drop trigger if exists cfx_vault on public.cfx_flow_negocio;
create trigger cfx_vault before insert or update on public.cfx_flow_negocio for each row execute function public._cfx_vault_flow_neg();
drop trigger if exists cfx_vault_borrar on public.cfx_flow_negocio;
create trigger cfx_vault_borrar after delete on public.cfx_flow_negocio for each row execute function public._cfx_vault_flow_neg();
drop trigger if exists cfx_vault on public.cfx_secretos;
create trigger cfx_vault before insert or update on public.cfx_secretos for each row execute function public._cfx_vault_secretos();
drop trigger if exists cfx_vault_borrar on public.cfx_secretos;
create trigger cfx_vault_borrar after delete on public.cfx_secretos for each row execute function public._cfx_vault_secretos();
-- Las llaves que ya estaban (en texto) pasan a Vault al correr este archivo (el trigger hace el trabajo; si no hay Vault, no cambia nada).
do $$
begin
  if public.cfx_vault_hay() then
    update public.cfx_config set valor = valor where clave in ('mp', 'flow') and valor::text !~ '"(token|apikey|secret)": "vault:';
    update public.cfx_mp_negocio set token = token where token not like 'vault:%';
    update public.cfx_flow_negocio set apikey = apikey where apikey not like 'vault:%' or secret not like 'vault:%';
    update public.cfx_secretos set valor = valor where valor not like 'vault:%';
  end if;
end $$;
-- La función de servidor (Cloudflare) abre su token con esto: solo la llave de servicio puede llamarla.
create or replace function public.cfx_secreto_srv(p_clave text) returns text
language sql stable security definer set search_path = '' as $$
  select public.cfx_secreto(valor) from public.cfx_secretos where clave = p_clave $$;
revoke all on function public.cfx_secreto_srv(text) from public, anon, authenticated;
do $$ begin grant execute on function public.cfx_secreto_srv(text) to service_role; exception when others then null; end $$;
-- ---------- G112 d · 🎬 Estudio de contenido (módulo 'estudio' de las 5 apps con negocios) ----------
-- Mismo motor que el 🎬 Estudio del Centro de Mando (est-motor.js, SIN API de IA): el negocio arma su base de temas, genera ideas
-- (gancho, guión, copy, hashtags, CTA, hora) y anota sus métricas para que el motor aprenda. Datos PRIVADOS de cada negocio:
-- la tabla no tiene políticas (nadie la lee directo); solo el dueño, por estas funciones. Leer y borrar: siempre (🛡️ sus datos
-- nunca se ocultan). Crear o cambiar: con el módulo (o Premium si la venta de módulos está apagada), igual que 📣 promos.
create table if not exists public.cfx_estudio (
  id      uuid primary key default gen_random_uuid(),
  negocio uuid not null,
  tipo    text not null check (tipo in ('conf', 'base', 'idea')),
  titulo  text not null default '' check (length(titulo) <= 300),
  fecha   date,
  estado  text not null default 'pendiente' check (estado in ('pendiente', 'grabada', 'publicada', 'abierto')),
  datos   jsonb not null default '{}' check (jsonb_typeof(datos) = 'object' and pg_column_size(datos) <= 6000),
  creado  timestamptz not null default now()
);
create index if not exists cfx_estudio_negocio_idx on public.cfx_estudio (negocio, tipo);
alter table public.cfx_estudio enable row level security;
revoke all on public.cfx_estudio from anon, authenticated;

-- El negocio de quien llama, solo si es el dueño (null si no).
create or replace function public.cfx_estudio_negocio() returns uuid
language sql stable security definer set search_path = '' as $$
  select n from (select public.cfx_negocio_cuenta(auth.uid()) n) x where n is not null and public.cfx_negocio_dueno(n) = auth.uid()
$$;
create or replace function public.cfx_estudio_puede(n uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select n is not null and case when public.cfx_venta_on() and 'estudio' = any (public.cfx_modulos_de_app()) then public.cfx_modulo_de('estudio', n)
    else public.cfx_negocio_premium(n) end
$$;
create or replace function public.cfx_estudio_fila(e public.cfx_estudio) returns jsonb
language sql immutable as $$
  select jsonb_build_object('id', e.id, 'tipo', e.tipo, 'titulo', e.titulo, 'fecha', e.fecha, 'estado', e.estado, 'datos', e.datos, 'created_at', e.creado)
$$;
create or replace function public.cfx_estudio_mio() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare n uuid := public.cfx_estudio_negocio();
begin
  if n is null then raise exception 'Solo el dueño del negocio'; end if;
  return jsonb_build_object('puede', public.cfx_estudio_puede(n),
    'lista', coalesce((select jsonb_agg(public.cfx_estudio_fila(e) order by e.creado) from public.cfx_estudio e where e.negocio = n), '[]'));
end $$;
-- Guarda una fila o una lista (máx. 500 por vez). Con id = cambia esa fila (solo la del mismo negocio); sin id = nueva.
-- Topes por negocio: 3000 filas de base, 3000 ideas, 1 configuración. Devuelve las filas guardadas.
create or replace function public.cfx_estudio_guardar(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n uuid := public.cfx_estudio_negocio(); x jsonb; r public.cfx_estudio; out jsonb := '[]'; i uuid; t text; es text; f date; d jsonb;
begin
  if n is null then raise exception 'Solo el dueño del negocio'; end if;
  if not public.cfx_estudio_puede(n) then raise exception '🎬 Estudio de contenido es un módulo 🧩: pruébalo gratis o actívalo en Mi plan y módulos'; end if;
  if jsonb_typeof(p) = 'object' then p := jsonb_build_array(p); end if;
  if jsonb_typeof(p) is distinct from 'array' or jsonb_array_length(p) = 0 then raise exception 'Nada que guardar'; end if;
  if jsonb_array_length(p) > 500 then raise exception 'Máximo 500 filas por vez'; end if;
  for x in select * from jsonb_array_elements(p) loop
    i := nullif(x ->> 'id', '')::uuid;
    d := coalesce(x -> 'datos', '{}'); if jsonb_typeof(d) <> 'object' then d := '{}'; end if;
    if pg_column_size(d) > 6000 then raise exception 'Idea muy larga'; end if;
    f := case when coalesce(x ->> 'fecha', '') ~ '^\d{4}-\d{2}-\d{2}' then left(x ->> 'fecha', 10)::date end;
    if i is not null then
      update public.cfx_estudio set titulo = left(trim(coalesce(x ->> 'titulo', titulo)), 300),
        fecha = case when x ? 'fecha' then f else fecha end,
        estado = case when x ->> 'estado' in ('pendiente', 'grabada', 'publicada', 'abierto') then x ->> 'estado' else estado end,
        datos = case when x ? 'datos' then d else datos end
      where id = i and negocio = n returning * into r;
      if r.id is null then raise exception 'No encontrada'; end if;
    else
      t := x ->> 'tipo';
      if t is null or t not in ('conf', 'base', 'idea') then raise exception 'Tipo inválido'; end if;
      if t = 'conf' and exists (select 1 from public.cfx_estudio where negocio = n and tipo = 'conf') then
        update public.cfx_estudio set datos = d where negocio = n and tipo = 'conf' returning * into r;
      else
        if (select count(*) from public.cfx_estudio where negocio = n and tipo = t) >= 3000 then
          raise exception 'Llegaste al máximo de 3000 %: borra algunas', case when t = 'base' then 'filas de base' else 'ideas' end; end if;
        es := case when x ->> 'estado' in ('pendiente', 'grabada', 'publicada', 'abierto') then x ->> 'estado' when t = 'idea' then 'pendiente' else 'abierto' end;
        insert into public.cfx_estudio (negocio, tipo, titulo, fecha, estado, datos)
        values (n, t, left(trim(coalesce(x ->> 'titulo', '')), 300), f, es, d) returning * into r;
      end if;
    end if;
    out := out || jsonb_build_array(public.cfx_estudio_fila(r)); r := null;
  end loop;
  return out;
end $$;
-- Borrar es siempre posible (son sus datos), con o sin el módulo.
create or replace function public.cfx_estudio_borrar(p_ids uuid[]) returns int
language plpgsql security definer set search_path = '' as $$
declare n uuid := public.cfx_estudio_negocio(); k int;
begin
  if n is null then raise exception 'Solo el dueño del negocio'; end if;
  delete from public.cfx_estudio where negocio = n and id = any (coalesce(p_ids, '{}'));
  get diagnostics k = row_count;
  return k;
end $$;
revoke all on function public.cfx_estudio_negocio(), public.cfx_estudio_puede(uuid), public.cfx_estudio_fila(public.cfx_estudio) from public, anon, authenticated;
revoke all on function public.cfx_estudio_mio(), public.cfx_estudio_guardar(jsonb), public.cfx_estudio_borrar(uuid[]) from public, anon;
grant execute on function public.cfx_estudio_mio(), public.cfx_estudio_guardar(jsonb), public.cfx_estudio_borrar(uuid[]) to authenticated;
-- ===================== G122 🖼️ Fotos a Storage (núcleo) =====================
-- Bucket público 'vitrina': cada uno sube SOLO a su carpeta (<su id>/<uuid>.webp), hasta 700 KB, solo imágenes. Nadie lista lo ajeno.
-- Las apps aceptan en sus fotos de vitrina el texto base64 de siempre O una URL de este bucket (cfx_foto_ok). Lo viejo sigue igual.
-- G131 b 🧹 Carpeta de una CUENTA BORRADA: solo el admin (Centro de Mando) la ve y la borra por la API de Storage.
-- Nunca lanza error (va dentro de las reglas de Storage): ante la duda, false.
create or replace function public.cfx_foto_sin_cuenta(p_name text) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare c text := split_part(coalesce(p_name, ''), '/', 1);
begin
  if c !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' or (select auth.uid()) is null then return false; end if;
  if exists (select 1 from auth.users where id = c::uuid) then return false; end if;
  perform public.super_check();
  return true;
exception when others then return false;
end $$;
revoke all on function public.cfx_foto_sin_cuenta(text) from public, anon;
grant execute on function public.cfx_foto_sin_cuenta(text) to authenticated;
do $$ begin
  if to_regclass('storage.buckets') is not null then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('vitrina', 'vitrina', true, 716800, array['image/webp', 'image/jpeg', 'image/png'])
    on conflict (id) do update set public = true, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;
    drop policy if exists cfx_vitrina_subir on storage.objects;
    drop policy if exists cfx_vitrina_ver on storage.objects;
    drop policy if exists cfx_vitrina_borrar on storage.objects;
    create policy cfx_vitrina_subir on storage.objects for insert to authenticated
      with check (bucket_id = 'vitrina' and (storage.foldername(name))[1] = (select auth.uid())::text);
    create policy cfx_vitrina_ver on storage.objects for select to authenticated
      using ((bucket_id = 'vitrina' and (storage.foldername(name))[1] = (select auth.uid())::text) or (bucket_id = 'vitrina' and public.cfx_foto_sin_cuenta(name)));
    create policy cfx_vitrina_borrar on storage.objects for delete to authenticated
      using ((bucket_id = 'vitrina' and (storage.foldername(name))[1] = (select auth.uid())::text) or (bucket_id = 'vitrina' and public.cfx_foto_sin_cuenta(name)));
  end if;
end $$;

-- ¿Es una foto de la nube (bucket vitrina de Supabase)? Con p_uid: además, ¿la subió esa persona?
create or replace function public.cfx_foto_nube(t text, p_uid uuid default null) returns boolean
language sql immutable set search_path = '' as $$
  select coalesce(t, '') ~ '^https://[a-z0-9-]+\.supabase\.co/storage/v1/object/public/vitrina/[0-9a-f-]{36}/[0-9a-f-]{36}\.(webp|jpg|png)$'
    and (p_uid is null or split_part(split_part(t, '/vitrina/', 2), '/', 1) = p_uid::text)
$$;
-- Foto de vitrina válida: vacía, base64 liviano (≤ maxlen) o de la nube.
create or replace function public.cfx_foto_ok(t text, maxlen int) returns boolean
language sql immutable set search_path = '' as $$
  select coalesce(t, '') = '' or (t ~ '^data:image/(jpeg|png|webp);base64,[A-Za-z0-9+/=]+$' and length(t) <= maxlen) or public.cfx_foto_nube(t)
$$;
grant execute on function public.cfx_foto_nube(text, uuid), public.cfx_foto_ok(text, int) to authenticated, anon;

-- G122 b 🧹 Fotos huérfanas: de una lista de MIS archivos (<uuid>.webp de mi carpeta), ¿cuáles NO aparecen en ninguna tabla?
-- Busca en TODAS las columnas de texto/json/arreglo de la app (también respaldos), así nunca se borra una foto en uso.
-- Ante cualquier duda (nombre raro, error al leer una tabla) devuelve vacío: no se borra nada.
-- Interno: de los archivos p_nombres de la carpeta u, ¿cuáles aparecen en alguna tabla? null = no se pudo leer todo (no borrar nada).
create or replace function public.cfx_fotos_en_uso(u uuid, p_nombres text[]) returns text[]
language plpgsql stable security definer set search_path = '' as $$
declare pat text; r record; txt text; n text; usados text[] := '{}';
begin
  pat := '%/vitrina/' || u::text || '/%';
  for r in select c.table_schema s, c.table_name t, c.column_name col
      from information_schema.columns c join information_schema.tables tb on tb.table_schema = c.table_schema and tb.table_name = c.table_name
      where tb.table_type = 'BASE TABLE' and c.data_type in ('text', 'character varying', 'jsonb', 'json', 'ARRAY')
        and c.table_schema not in ('storage', 'auth', 'information_schema', 'vault', 'pgsodium', 'pgsodium_masks', 'realtime', '_realtime',
          'supabase_functions', 'supabase_migrations', 'extensions', 'graphql', 'graphql_public', 'net', 'cron', 'pgbouncer', '_analytics')
        and c.table_schema !~ '^pg_' loop
    begin
      execute format('select string_agg(%I::text, '' '') from %I.%I where %I::text like $1', r.col, r.s, r.t, r.col) into txt using pat;
    exception when others then return null;
    end;
    if txt is not null then
      foreach n in array p_nombres loop
        if position(u::text || '/' || n in txt) > 0 then usados := usados || n; end if;
      end loop;
    end if;
  end loop;
  return usados;
end $$;
revoke all on function public.cfx_fotos_en_uso(uuid, text[]) from public, anon, authenticated;

create or replace function public.cfx_fotos_libres(p_nombres text[]) returns text[]
language plpgsql security definer set search_path = '' as $$
declare u uuid := auth.uid(); n text; usados text[]; libres text[] := '{}';
begin
  if u is null or coalesce(array_length(p_nombres, 1), 0) = 0 or array_length(p_nombres, 1) > 1000 then return '{}'; end if;
  foreach n in array p_nombres loop
    if n is null or n !~ '^[0-9a-f-]{36}\.(webp|jpg|png)$' then return '{}'; end if;
  end loop;
  usados := public.cfx_fotos_en_uso(u, p_nombres);
  if usados is null then return '{}'; end if;
  foreach n in array p_nombres loop
    if not (n = any(usados)) then libres := libres || n; end if;
  end loop;
  return libres;
end $$;
revoke all on function public.cfx_fotos_libres(text[]) from public, anon;
grant execute on function public.cfx_fotos_libres(text[]) to authenticated;

-- G131 b 🧹 Fotos de CUENTAS BORRADAS (solo admin): archivos 'carpeta/archivo' que ya no usa ninguna tabla → el CM los borra por Storage.
-- Las que algo aún usa (respaldos, otra fila) se quedan. Hasta 1000 por vez.
create or replace function public.cfx_fotos_sin_cuenta() returns text[]
language plpgsql security definer set search_path = '' as $$
declare r record; usados text[]; n text; sale text[] := '{}';
begin
  perform public.super_check();
  if to_regclass('storage.objects') is null then return '{}'; end if;
  for r in execute $q$select split_part(name, '/', 1) c, array_agg(split_part(name, '/', 2) order by name) a from storage.objects
      where bucket_id = 'vitrina' and split_part(name, '/', 1) ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        and split_part(name, '/', 2) ~ '^[0-9a-f-]{36}\.(webp|jpg|png)$'
        and not exists (select 1 from auth.users x where x.id::text = split_part(name, '/', 1))
      group by 1 order by 1$q$ loop
    usados := public.cfx_fotos_en_uso(r.c::uuid, r.a);
    if usados is null then return '{}'; end if;
    foreach n in array r.a loop
      if not (n = any(usados)) then sale := sale || (r.c || '/' || n); end if;
      if array_length(sale, 1) >= 1000 then return sale; end if;
    end loop;
  end loop;
  return sale;
end $$;
revoke all on function public.cfx_fotos_sin_cuenta() from public, anon;
grant execute on function public.cfx_fotos_sin_cuenta() to authenticated;
-- ---------------------------------------------------------------------
-- CodeFix · G140 🎨 Personalizar (igual en las 7 apps; lo reparte nucleo/sincronizar.py).
--   Lo que cada persona elige en Mi perfil → 🎨 Personalizar (colores a su gusto, letra y barra de abajo) queda en su cuenta:
--   en otro celular se ve igual. El color y el modo de la app los guarda cada app como antes.
--   cfx_personal()                → lo guardado de la cuenta ({} si nada).
--   cfx_personal_guardar(datos)   → guarda solo lo permitido (col, letra, barra, v) y con tamaño acotado.
-- ---------------------------------------------------------------------
create table if not exists public.cfx_personal (
  cuenta   uuid primary key references auth.users (id) on delete cascade,
  datos    jsonb not null default '{}'::jsonb,
  cambiado timestamptz not null default now()
);
alter table public.cfx_personal enable row level security;
revoke all on public.cfx_personal from anon, authenticated;

create or replace function public.cfx_personal() returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select datos from public.cfx_personal where cuenta = auth.uid()), '{}'::jsonb)
$$;

create or replace function public.cfx_personal_guardar(p_datos jsonb) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare u uuid := auth.uid(); d jsonb;
begin
  if u is null then raise exception 'Inicia sesión para guardar.'; end if;
  if p_datos is null or jsonb_typeof(p_datos) <> 'object' then raise exception 'Datos no válidos.'; end if;
  if octet_length(p_datos::text) > 6000 then raise exception 'Demasiados datos.'; end if;
  d := jsonb_strip_nulls(jsonb_build_object(
    'v', case when jsonb_typeof(p_datos -> 'v') = 'number' then p_datos -> 'v' end,
    'col', case when jsonb_typeof(p_datos -> 'col') = 'object' then p_datos -> 'col' end,
    'letra', case when jsonb_typeof(p_datos -> 'letra') = 'object' then p_datos -> 'letra' end,
    'barra', case when jsonb_typeof(p_datos -> 'barra') = 'object' then p_datos -> 'barra' end));
  insert into public.cfx_personal (cuenta, datos, cambiado) values (u, d, now())
  on conflict (cuenta) do update set datos = excluded.datos, cambiado = now();
end $$;

revoke all on function public.cfx_personal(), public.cfx_personal_guardar(jsonb) from public, anon;
grant execute on function public.cfx_personal(), public.cfx_personal_guardar(jsonb) to authenticated;
-- ---------------------------------------------------------------------
-- CodeFix · G141 a 🔗 Mis redes (igual en las 7 apps; lo reparte nucleo/sincronizar.py).
--   El dueño pega el link de su perfil (Instagram, TikTok, Facebook, YouTube, X, Threads, LinkedIn, WhatsApp, Pinterest,
--   Spotify o su web) y su página pública muestra botones con ícono. Gratis (FREE opera completo).
--   cfx_redes_mias()            → { lista: [{red, url}] } del negocio de quien llama (dueño o equipo; solo lectura para el equipo).
--   cfx_redes_guardar(p_lista)  → solo el DUEÑO; valida en el servidor red, https y dominio de cada red (máx. 12).
--   cfx_redes_publicas(p_llave) → lista pública (anon). La app traduce su llave pública (slug, código…) con el gancho
--                                 cfx_redes_llave_app(text) → uuid del negocio; sin gancho → [] (nunca error).
-- ---------------------------------------------------------------------
create table if not exists public.cfx_redes (
  negocio  uuid primary key,
  lista    jsonb not null default '[]'::jsonb check (jsonb_typeof(lista) = 'array' and pg_column_size(lista) <= 4000),
  cambiado timestamptz not null default now()
);
alter table public.cfx_redes enable row level security;
revoke all on public.cfx_redes from anon, authenticated;
-- G144 d: sin_wa = el dueño QUITÓ a propósito el WhatsApp del registro (no se vuelve a poner solo).
alter table public.cfx_redes add column if not exists sin_wa boolean not null default false;

-- Dominio permitido por red ('web' = cualquier https).
create or replace function public.cfx_red_ok(p_red text, p_url text) returns boolean
language sql immutable set search_path = '' as $$
  select coalesce(p_url, '') ~ '^https://[^\s<>"''`\\]{3,200}$' and case p_red
    when 'instagram' then p_url ~* '^https://([a-z0-9-]+\.)?instagram\.com/'
    when 'facebook' then p_url ~* '^https://([a-z0-9-]+\.)?(facebook\.com|fb\.com|fb\.me)/'
    when 'tiktok' then p_url ~* '^https://([a-z0-9-]+\.)?tiktok\.com/'
    when 'youtube' then p_url ~* '^https://([a-z0-9-]+\.)?(youtube\.com|youtu\.be)/'
    when 'x' then p_url ~* '^https://([a-z0-9-]+\.)?(x\.com|twitter\.com)/'
    when 'threads' then p_url ~* '^https://([a-z0-9-]+\.)?threads\.(net|com)/'
    when 'linkedin' then p_url ~* '^https://([a-z0-9-]+\.)?linkedin\.com/'
    when 'whatsapp' then p_url ~* '^https://(wa\.me|([a-z0-9-]+\.)?whatsapp\.com)/'
    when 'pinterest' then p_url ~* '^https://([a-z0-9-]+\.)?(pinterest\.[a-z.]{2,6}|pin\.it)/'
    when 'spotify' then p_url ~* '^https://open\.spotify\.com/'
    when 'web' then true
    else false end
$$;

-- G144 d 💬 El WhatsApp del registro pasa solo a las redes: gancho por app cfx_whatsapp_app(negocio) → número (sin gancho → nada;
--   Estaciona no lo tiene: son personas, su número no se publica). Nunca lanza error.
create or replace function public.cfx_redes_wa(p_negocio uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare t text;
begin
  if p_negocio is null or to_regprocedure('public.cfx_whatsapp_app(uuid)') is null then return null; end if;
  execute 'select public.cfx_whatsapp_app($1)' into t using p_negocio;
  t := regexp_replace(coalesce(t, ''), '\D', '', 'g');
  if t ~ '^9\d{8}$' then t := '56' || t; end if;
  if t !~ '^\d{10,15}$' then return null; end if;
  return jsonb_build_object('red', 'whatsapp', 'url', 'https://wa.me/' || t, 'auto', true);  -- auto: no lo guardó el dueño (la app suma sus redes antiguas)
exception when others then return null;
end $$;
-- Lista guardada + el WhatsApp del registro si no hay uno (y el dueño no lo quitó).
create or replace function public.cfx_redes_con_wa(p_negocio uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare l jsonb; sw boolean; w jsonb;
begin
  select r.lista, r.sin_wa into l, sw from public.cfx_redes r where r.negocio = p_negocio;
  l := coalesce(l, '[]'::jsonb);
  if coalesce(sw, false) or exists (select 1 from jsonb_array_elements(l) e where e ->> 'red' = 'whatsapp') or jsonb_array_length(l) >= 12 then return l; end if;
  w := public.cfx_redes_wa(p_negocio);
  return case when w is null then l else jsonb_build_array(w) || l end;
exception when others then return coalesce(l, '[]'::jsonb);
end $$;

create or replace function public.cfx_redes_mias() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare n uuid := public.cfx_negocio_cuenta(auth.uid());
begin
  if n is null then return jsonb_build_object('lista', '[]'::jsonb, 'dueno', false); end if;
  return jsonb_build_object('lista', public.cfx_redes_con_wa(n), 'dueno', public.cfx_negocio_dueno(n) = auth.uid());
end $$;

-- G142 c: validar una lista (la usan las redes del negocio y las de cada persona). Lanza error con el link malo.
create or replace function public.cfx_redes_limpiar(p_lista jsonb) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare x jsonb; r text; u text; out jsonb := '[]'::jsonb;
begin
  if p_lista is null or jsonb_typeof(p_lista) <> 'array' then raise exception 'Lista no válida.'; end if;
  if jsonb_array_length(p_lista) > 12 then raise exception 'Máximo 12 redes.'; end if;
  for x in select * from jsonb_array_elements(p_lista) loop
    r := lower(coalesce(x ->> 'red', '')); u := trim(coalesce(x ->> 'url', ''));
    if not public.cfx_red_ok(r, u) then raise exception 'Link no válido para %: %', r, left(u, 80); end if;
    -- G144 d: un solo WhatsApp por lista.
    if r = 'whatsapp' and exists (select 1 from jsonb_array_elements(out) y where y ->> 'red' = 'whatsapp' and y ->> 'url' <> u) then
      raise exception 'Ya tienes un WhatsApp en tus redes: deja uno solo.';
    end if;
    if not exists (select 1 from jsonb_array_elements(out) y where y ->> 'url' = u) then
      out := out || jsonb_build_array(jsonb_build_object('red', r, 'url', u));
    end if;
  end loop;
  return out;
end $$;

create or replace function public.cfx_redes_guardar(p_lista jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n uuid := public.cfx_negocio_cuenta(auth.uid()); out jsonb;
begin
  if auth.uid() is null then raise exception 'Inicia sesión para guardar.'; end if;
  if n is null or public.cfx_negocio_dueno(n) is distinct from auth.uid() then raise exception 'Solo el dueño del negocio cambia sus redes.'; end if;
  out := public.cfx_redes_limpiar(p_lista);
  -- G144 d: si guarda sin WhatsApp habiendo uno en el registro, es porque lo quitó → no se vuelve a poner solo.
  insert into public.cfx_redes (negocio, lista, cambiado, sin_wa) values (n, out, now(),
    not exists (select 1 from jsonb_array_elements(out) y where y ->> 'red' = 'whatsapp') and public.cfx_redes_wa(n) is not null)
  on conflict (negocio) do update set lista = excluded.lista, cambiado = now(), sin_wa = excluded.sin_wa;
  return jsonb_build_object('ok', true, 'lista', out);
end $$;

-- G142 c 📱 Redes POR PERSONA (barbero, mecánico… como Booksy): cada cuenta del equipo de un negocio tiene las suyas.
--   cfx_redes_persona_mias() / cfx_redes_persona_guardar(lista) → las propias (solo quien es parte de un negocio).
--   cfx_redes_equipo(llave) → { "<id de la persona>": [redes] } del equipo de ese negocio (pública, nunca error).
create table if not exists public.cfx_redes_persona (
  cuenta   uuid primary key references auth.users (id) on delete cascade,
  lista    jsonb not null default '[]'::jsonb,
  cambiado timestamptz not null default now()
);
alter table public.cfx_redes_persona enable row level security;
revoke all on public.cfx_redes_persona from anon, authenticated;

create or replace function public.cfx_redes_persona_mias() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('lista', coalesce((select r.lista from public.cfx_redes_persona r where r.cuenta = auth.uid()), '[]'::jsonb), 'dueno', true,
    'equipo', public.cfx_negocio_cuenta(auth.uid()) is not null)
$$;

create or replace function public.cfx_redes_persona_guardar(p_lista jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare out jsonb;
begin
  if auth.uid() is null then raise exception 'Inicia sesión para guardar.'; end if;
  if public.cfx_negocio_cuenta(auth.uid()) is null then raise exception 'Tus redes personales son para quienes atienden en un negocio.'; end if;
  out := public.cfx_redes_limpiar(p_lista);
  insert into public.cfx_redes_persona (cuenta, lista, cambiado) values (auth.uid(), out, now())
  on conflict (cuenta) do update set lista = excluded.lista, cambiado = now();
  return jsonb_build_object('ok', true, 'lista', out);
end $$;

create or replace function public.cfx_redes_equipo(p_llave text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare n uuid;
begin
  if coalesce(p_llave, '') = '' or length(p_llave) > 120 or to_regprocedure('public.cfx_redes_llave_app(text)') is null then return '{}'::jsonb; end if;
  begin execute 'select public.cfx_redes_llave_app($1)' into n using p_llave; exception when others then return '{}'::jsonb; end;
  if n is null then return '{}'::jsonb; end if;
  return coalesce((select jsonb_object_agg(r.cuenta::text, r.lista) from public.cfx_redes_persona r
    where jsonb_array_length(r.lista) > 0 and public.cfx_negocio_cuenta(r.cuenta) = n), '{}'::jsonb);
exception when others then return '{}'::jsonb;
end $$;

-- Pública: nunca lanza error (llave rara, sin gancho o sin redes → []).
create or replace function public.cfx_redes_publicas(p_llave text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare n uuid;
begin
  if coalesce(p_llave, '') = '' or length(p_llave) > 120 or to_regprocedure('public.cfx_redes_llave_app(text)') is null then return '[]'::jsonb; end if;
  begin execute 'select public.cfx_redes_llave_app($1)' into n using p_llave; exception when others then return '[]'::jsonb; end;
  if n is null then return '[]'::jsonb; end if;
  return public.cfx_redes_con_wa(n);
end $$;

revoke all on function public.cfx_red_ok(text, text), public.cfx_redes_mias(), public.cfx_redes_guardar(jsonb), public.cfx_redes_publicas(text) from public, anon, authenticated;
revoke all on function public.cfx_redes_wa(uuid), public.cfx_redes_con_wa(uuid) from public, anon, authenticated;
revoke all on function public.cfx_redes_limpiar(jsonb), public.cfx_redes_persona_mias(), public.cfx_redes_persona_guardar(jsonb), public.cfx_redes_equipo(text) from public, anon, authenticated;
grant execute on function public.cfx_redes_persona_mias(), public.cfx_redes_persona_guardar(jsonb) to authenticated;
grant execute on function public.cfx_redes_equipo(text) to anon, authenticated;
grant execute on function public.cfx_redes_mias(), public.cfx_redes_guardar(jsonb) to authenticated;
grant execute on function public.cfx_redes_publicas(text) to anon, authenticated;
-- ---------------------------------------------------------------------
-- CodeFix · G142 b 📚 Catálogo de texto: lo que cada negocio escribe y no estaba en la lista de fábrica (nucleo/catalogo.js)
--   queda en SU lista (marcas, modelos, colores…) y le aparece al autocompletar. Igual en las 7 (lo reparte nucleo/sincronizar.py).
--   cfx_catalogo_mio(lista)          → ['Bici Pepe 3000', …] (las más usadas primero; máx. 300).
--   cfx_catalogo_sumar(lista, valor) → suma o cuenta 1 uso más (máx. 500 por lista y negocio; nunca molesta: sin negocio no hace nada).
-- ---------------------------------------------------------------------
create table if not exists public.cfx_catalogo_propio (
  negocio uuid not null,
  lista   text not null check (lista ~ '^[a-z_]{2,20}$'),
  valor   text not null check (length(valor) between 2 and 60),
  usos    int not null default 1,
  creado  timestamptz not null default now()
);
create unique index if not exists cfx_catalogo_propio_uq on public.cfx_catalogo_propio (negocio, lista, lower(valor));
alter table public.cfx_catalogo_propio enable row level security;
revoke all on public.cfx_catalogo_propio from anon, authenticated;

create or replace function public.cfx_catalogo_mio(p_lista text) returns jsonb
language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select jsonb_agg(valor order by usos desc, creado desc) from (
    select valor, usos, creado from public.cfx_catalogo_propio
    where negocio = public.cfx_negocio_cuenta(auth.uid()) and lista = p_lista order by usos desc, creado desc limit 300) x), '[]'::jsonb)
$$;

create or replace function public.cfx_catalogo_sumar(p_lista text, p_valor text) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
declare n uuid := public.cfx_negocio_cuenta(auth.uid()); v text := regexp_replace(trim(coalesce(p_valor, '')), '[[:cntrl:]]|\s+', ' ', 'g');
begin
  if n is null or coalesce(p_lista, '') !~ '^[a-z_]{2,20}$' or length(v) not between 2 and 60 then return; end if;
  update public.cfx_catalogo_propio set usos = usos + 1 where negocio = n and lista = p_lista and lower(valor) = lower(v);
  if found or (select count(*) from public.cfx_catalogo_propio where negocio = n and lista = p_lista) >= 500 then return; end if;
  insert into public.cfx_catalogo_propio (negocio, lista, valor) values (n, p_lista, v) on conflict do nothing;
end $$;

revoke all on function public.cfx_catalogo_mio(text), public.cfx_catalogo_sumar(text, text) from public, anon;
grant execute on function public.cfx_catalogo_mio(text), public.cfx_catalogo_sumar(text, text) to authenticated;
-- ---------------------------------------------------------------------
-- CodeFix · G142 b 👤 Clientes sin cuenta que después se registran: el negocio crea al cliente con su CORREO (y sus bicis, órdenes…);
--   cuando esa persona CONFIRMA ese correo, cada app le asocia lo suyo con el gancho cfx_reclamar_app(cuenta, correo).
--   🛡️ Nunca sin correo verificado: el disparador solo corre cuando auth.users.email_confirmed_at pasa a tener fecha.
--   Si el gancho falla, el registro sigue igual (nunca bloquea la cuenta).
--   cfx_correo_verificado(correo) → id de la cuenta con ese correo YA confirmado (o null); para asociar al tiro al crear.
-- ---------------------------------------------------------------------
create or replace function public.cfx_correo_verificado(p_correo text) returns uuid
language sql stable security definer set search_path = public, pg_temp as $$
  select u.id from auth.users u where lower(u.email) = lower(trim(coalesce(p_correo, ''))) and length(trim(coalesce(p_correo, ''))) > 3
    and u.email_confirmed_at is not null limit 1
$$;
revoke all on function public.cfx_correo_verificado(text) from public, anon, authenticated;

create or replace function public.cfx_reclamar_correo() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.email_confirmed_at is not null and new.email is not null and (tg_op = 'INSERT' or old.email_confirmed_at is null or lower(old.email) is distinct from lower(new.email))
     and to_regprocedure('public.cfx_reclamar_app(uuid, text)') is not null then
    begin
      execute 'select public.cfx_reclamar_app($1, $2)' using new.id, lower(new.email);
    exception when others then null;  -- nunca bloquear el registro
    end;
  end if;
  return new;
end $$;
revoke all on function public.cfx_reclamar_correo() from public, anon, authenticated;
drop trigger if exists zz_cfx_reclamar on auth.users;
create trigger zz_cfx_reclamar after insert or update of email_confirmed_at, email on auth.users
  for each row execute function public.cfx_reclamar_correo();

-- ═══ G160 🧩 TIPO DE VENTA (núcleo) ═══
-- 📦 producto (stock + retiro/despacho) · 🛠️ servicio (local/domicilio/en línea) · 🔑 digital (llega al validar el pago).
-- Tipo automático si el dueño no lo eligió: con stock (aunque sea 0) → 📦 (nunca se pierde un stock) · nombre/categoría → 🛠️ o 🔑 · resto → 📦.
-- NO depende solo de la categoría: el nombre también cuenta y el dueño siempre puede cambiarlo (tipo_manual).
create or replace function public.cfx_tipo_adivinar(p_nombre text, p_categoria text default '', p_stock numeric default null) returns text
language sql immutable set search_path = '' as $$
  select case
    when p_stock is not null then 'producto'
    when lower(coalesce(p_nombre, '') || ' ' || coalesce(p_categoria, '')) ~ '(licencia|\mkey\M|c[oó]digo de acceso|acceso digital|activaci[oó]n|suscripci|curso online|curso en l[ií]nea|e-?book|descargable|gift ?card digital)' then 'digital'
    when lower(coalesce(p_nombre, '') || ' ' || coalesce(p_categoria, '')) ~ '(servic|manten|diagn|asesor|clase|corte|reparac|instalaci|consult|visita|revisi[oó]n|limpieza|lavado|afinad|ajuste|taller de|sesi[oó]n|tratamiento|masaje|barba|peinado|tintura)' then 'servicio'
    else 'producto' end
$$;
grant execute on function public.cfx_tipo_adivinar(text, text, numeric) to anon, authenticated;

-- 🔑 CLAVES DE UN SOLO USO: cada acceso digital entregado lleva una clave que se amarra a UNA cuenta al canjearla.
--   ref = identificador secreto del comprador sin cuenta (token del pedido) · pedido = referencia visible para el dueño.
create table if not exists public.cfx_claves (
  id           uuid primary key default gen_random_uuid(),
  negocio      uuid not null,
  item         text not null default '',
  nombre       text not null default '',
  pedido       text not null default '',
  ref          text,
  acceso       text not null default '',
  clave        text not null unique,
  canjeado_por uuid,
  canjeado_ref text,
  canjeado_at  timestamptz,
  anulada_at   timestamptz,
  reemplaza    uuid,
  created_at   timestamptz not null default now()
);
-- G160 b: 🔑 por período (pago mensual 30 días / anual 365; null = sin vencer). Vence contando desde que se canjea.
alter table public.cfx_claves add column if not exists dias int;
alter table public.cfx_claves add column if not exists vence_at timestamptz;
create index if not exists cfx_claves_negocio on public.cfx_claves (negocio, created_at desc);
alter table public.cfx_claves enable row level security;
revoke all on public.cfx_claves from anon, authenticated;

-- Clave legible al azar: XXXX-XXXX-XXXX (sin 0/O/1/I para dictarla sin errores).
create or replace function public.cfx_clave_nueva() returns text
language plpgsql volatile set search_path = '' as $$
declare a text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; s text := ''; i int;
begin
  for i in 1..12 loop
    s := s || substr(a, 1 + (get_byte(extensions.gen_random_bytes(1), 0) % 32), 1);
    if i in (4, 8) then s := s || '-'; end if;
  end loop;
  return s;
end $$;

-- Interna (la llama el servidor de cada app al liberar el pago). Nunca la llama la pantalla.
drop function if exists public.cfx_clave_emitir(uuid, text, text, text, text, text, uuid);
create or replace function public.cfx_clave_emitir(p_negocio uuid, p_item text, p_nombre text, p_pedido text, p_ref text, p_acceso text, p_reemplaza uuid default null, p_dias int default null) returns text
language plpgsql security definer set search_path = '' as $$
declare k text; n int := 0;
begin
  loop
    k := public.cfx_clave_nueva(); n := n + 1;
    begin
      insert into public.cfx_claves (negocio, item, nombre, pedido, ref, acceso, clave, reemplaza, dias)
      values (p_negocio, left(coalesce(p_item, ''), 80), left(coalesce(p_nombre, ''), 120), left(coalesce(p_pedido, ''), 80), p_ref, left(coalesce(p_acceso, ''), 500), k, p_reemplaza,
              case when p_dias between 1 and 3660 then p_dias end);
      return k;
    exception when unique_violation then if n > 5 then raise; end if;
    end;
  end loop;
end $$;
revoke all on function public.cfx_clave_nueva(), public.cfx_clave_emitir(uuid, text, text, text, text, text, uuid, int) from public, anon, authenticated;

-- El cliente canjea: queda amarrada a su cuenta (o, sin cuenta, al token secreto de su pedido). Otra cuenta → "ya fue usada".
create or replace function public.cfx_clave_canjear(p_clave text, p_ref text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c public.cfx_claves; u uuid := auth.uid(); k text := upper(regexp_replace(coalesce(p_clave, ''), '[^A-Za-z0-9]', '', 'g'));
begin
  if char_length(k) <> 12 then return jsonb_build_object('ok', false, 'error', 'Revisa la clave (12 letras y números)'); end if;
  k := substr(k, 1, 4) || '-' || substr(k, 5, 4) || '-' || substr(k, 9, 4);
  select * into c from public.cfx_claves where clave = k for update;
  if c.id is null then return jsonb_build_object('ok', false, 'error', 'Clave no encontrada'); end if;
  if c.anulada_at is not null then return jsonb_build_object('ok', false, 'error', 'Esta clave fue anulada: pide la nueva a la tienda'); end if;
  if c.canjeado_at is not null then
    if (u is not null and c.canjeado_por = u) or (u is null and c.canjeado_por is null and p_ref is not null and c.canjeado_ref = p_ref) then
      if c.vence_at is not null and c.vence_at < now() then return jsonb_build_object('ok', false, 'error', 'Tu acceso venció el ' || to_char(c.vence_at at time zone 'America/Santiago', 'DD-MM-YYYY') || ': renueva tu pago'); end if;
      return jsonb_build_object('ok', true, 'nombre', c.nombre, 'acceso', c.acceso, 'ya', true, 'vence', c.vence_at);
    end if;
    return jsonb_build_object('ok', false, 'error', 'Esta clave ya fue usada');
  end if;
  if u is null and (p_ref is null or c.ref is null or p_ref <> c.ref) then return jsonb_build_object('ok', false, 'error', 'Entra a tu cuenta para canjear la clave'); end if;
  update public.cfx_claves set canjeado_por = u, canjeado_ref = case when u is null then p_ref end, canjeado_at = now(),
    vence_at = case when c.dias is not null then now() + make_interval(days => c.dias) end where id = c.id returning * into c;
  return jsonb_build_object('ok', true, 'nombre', c.nombre, 'acceso', c.acceso, 'vence', c.vence_at);
end $$;
grant execute on function public.cfx_clave_canjear(text, text) to anon, authenticated;

-- El dueño ve a quién se entregó cada clave (p_pedido opcional).
create or replace function public.cfx_clave_lista(p_negocio uuid, p_pedido text default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null or public.cfx_negocio_dueno(p_negocio) is distinct from auth.uid() then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'nombre', c.nombre, 'pedido', c.pedido, 'clave', c.clave, 'fecha', c.created_at,
      'canjeado_at', c.canjeado_at, 'anulada', c.anulada_at is not null, 'dias', c.dias, 'vence', c.vence_at,
      'quien', case when c.canjeado_por is not null then (select coalesce(nullif(u.raw_user_meta_data ->> 'nombre', ''), u.email) from auth.users u where u.id = c.canjeado_por)
                    when c.canjeado_at is not null then 'Comprador sin cuenta' end) order by c.created_at desc)
    from (select * from public.cfx_claves where negocio = p_negocio and (p_pedido is null or pedido = p_pedido) order by created_at desc limit 200) c), '[]'::jsonb);
end $$;
grant execute on function public.cfx_clave_lista(uuid, text) to authenticated;

-- 🔄 Reponer: la vieja queda ANULADA (no se borra) y nace una nueva con el mismo acceso. Gancho opcional por app: cfx_clave_repuesta_app(vieja, nueva).
create or replace function public.cfx_clave_reponer(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c public.cfx_claves; k text;
begin
  select * into c from public.cfx_claves where id = p_id for update;
  if c.id is null or auth.uid() is null or public.cfx_negocio_dueno(c.negocio) is distinct from auth.uid() then return jsonb_build_object('ok', false, 'error', 'Clave no encontrada'); end if;
  if c.anulada_at is not null then return jsonb_build_object('ok', false, 'error', 'Esa clave ya fue anulada'); end if;
  update public.cfx_claves set anulada_at = now() where id = c.id;
  k := public.cfx_clave_emitir(c.negocio, c.item, c.nombre, c.pedido, c.ref, c.acceso, c.id, c.dias);
  if to_regprocedure('public.cfx_clave_repuesta_app(text, text)') is not null then
    execute 'select public.cfx_clave_repuesta_app($1, $2)' using c.clave, k;
  end if;
  return jsonb_build_object('ok', true, 'clave', k);
end $$;
grant execute on function public.cfx_clave_reponer(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- G162 🔁 COMPRAS RECURRENTES (módulo 'suscripciones', las 5 apps con negocio). El dueño arma lo que su cliente compra fijo
--   (productos, servicios o accesos) y cada 7…365 días: 🔔 aviso X días antes · el día que toca se crea solo · 💳 cobro.
--   Cobro: ⚡ automático con tarjeta (Mercado Pago del negocio, el cliente autoriza 1 vez) o link de pago del día
--   (⚡ MP / 💳 Webpay del negocio, si lo tiene) o el dueño marca ✅ pagado (🏦 transferencia / efectivo).
--   Ganchos opcionales de la app (to_regprocedure):
--     cfx_recurrente_armar_app(negocio uuid, items jsonb) jsonb → { lineas:[{clave,nombre,cant,precio,tipo}], total } o { error }  (precios reales)
--     cfx_recurrente_cliente_app(negocio uuid, cuenta uuid) boolean → ¿esa cuenta es cliente del negocio? (sin gancho: la cuenta no se amarra)
--     cfx_recurrente_crear_app(rec uuid) jsonb → el día que toca: { ok, ref, total } | { omitir:true } | { ok:false, error }  (Despega: crea el pedido)
--     cfx_recurrente_puede_app(negocio uuid) boolean → si la app tiene su propio candado del módulo (Despega: pro_o_modulo)
--   Lo pagado por ⚡ automático cuando hay una referencia de la app (ej. 'pedido:<id>') va al gancho de siempre cfx_mp_neg_pagado_app.
--   Referencias de Mercado Pago/Flow: 'rec:<id>' = pago automático · 'rcob:<id>' = link de pago de un período.
-- ---------------------------------------------------------------------
create table if not exists public.cfx_recurrentes (
  id          uuid primary key default gen_random_uuid(),
  negocio     uuid not null,
  cuenta      uuid,                       -- cliente con cuenta en la app (opcional)
  nombre      text not null,
  whatsapp    text,
  correo      text,
  items       jsonb not null default '[]'::jsonb,
  total       int not null default 0,
  cada        int not null default 30 check (cada between 7 and 365),
  aviso       int not null default 1 check (aviso between 0 and 30),
  entrega     text not null default 'retiro' check (entrega in ('retiro', 'despacho')),
  direccion   text,
  proxima     date not null,
  activa      boolean not null default true,
  auto        boolean not null default false,  -- ⚡ pago automático autorizado en Mercado Pago
  veces       int not null default 0,
  error       text,
  avisado     date,
  origen      text,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index if not exists cfx_recurrentes_negocio_idx on public.cfx_recurrentes (negocio, created_at desc);
create index if not exists cfx_recurrentes_proxima_idx on public.cfx_recurrentes (proxima) where activa;
create index if not exists cfx_recurrentes_cuenta_idx on public.cfx_recurrentes (cuenta);
alter table public.cfx_recurrentes enable row level security;
revoke all on public.cfx_recurrentes from anon, authenticated;

-- Cada período (lo cobrado queda aunque se borre la compra recurrente: no lleva FK).
create table if not exists public.cfx_recurrente_cobros (
  id         uuid primary key default gen_random_uuid(),
  rec        uuid not null,
  negocio    uuid not null,
  fecha      date not null,
  monto      int not null default 0,
  estado     text not null default 'pendiente' check (estado in ('pendiente', 'pagado', 'fallo')),
  ref        text,                        -- lo que creó la app (ej. 'pedido:<id>')
  url        text,                        -- link de pago del período
  medio      text,
  pago       text,
  nota       text,
  created_at timestamptz not null default now(),
  pagado_at  timestamptz,
  unique (rec, fecha)
);
create index if not exists cfx_recurrente_cobros_neg_idx on public.cfx_recurrente_cobros (negocio, fecha desc);
alter table public.cfx_recurrente_cobros enable row level security;
revoke all on public.cfx_recurrente_cobros from anon, authenticated;

create or replace function public._cfx_rec_hoy() returns date language sql stable set search_path = '' as $$ select (now() at time zone 'America/Santiago')::date $$;
-- El negocio de quien llama, solo si es el dueño.
create or replace function public._cfx_rec_negocio() returns uuid
language sql stable security definer set search_path = '' as $$
  select n from (select public.cfx_negocio_cuenta(auth.uid()) n) x where n is not null and public.cfx_negocio_dueno(n) = auth.uid()
$$;
create or replace function public.cfx_recurrente_puede(n uuid) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare r boolean;
begin
  if n is null then return false; end if;
  if to_regprocedure('public.cfx_recurrente_puede_app(uuid)') is not null then
    execute 'select public.cfx_recurrente_puede_app($1)' into r using n; return coalesce(r, false);
  end if;
  return case when public.cfx_venta_on() and 'suscripciones' = any (public.cfx_modulos_de_app()) then public.cfx_modulo_de('suscripciones', n) else public.cfx_negocio_premium(n) end;
end $$;
create or replace function public._cfx_rec_avisar(u uuid, t text, c text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if u is null or to_regprocedure('public.cfx_avisar(uuid, text, text)') is null then return; end if;
  perform public.cfx_avisar(u, left(t, 80), left(coalesce(c, ''), 240));
exception when others then null;  -- un aviso nunca frena el cobro
end $$;
create or replace function public._cfx_rec_plata(m numeric) returns text language sql immutable set search_path = '' as $$ select '$' || to_char(coalesce(m, 0), 'FM999G999G999') $$;
create or replace function public._cfx_rec_tienda(n uuid) returns text
language plpgsql stable security definer set search_path = '' as $$
declare t text;
begin
  if to_regprocedure('public.cfx_negocio_nombre_app(uuid)') is not null then execute 'select public.cfx_negocio_nombre_app($1)' into t using n; end if;
  return coalesce(nullif(trim(t), ''), 'Tu negocio');
end $$;

-- Arma las líneas: con el gancho de la app (precios reales) o tal como las escribió el dueño (nombre, cant, precio, tipo).
create or replace function public._cfx_rec_armar(n uuid, p_items jsonb) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare it jsonb; l jsonb := '[]'::jsonb; a jsonb; tot numeric := 0; nom text; c int; pr numeric; tp text;
begin
  if jsonb_typeof(coalesce(p_items, 'null'::jsonb)) <> 'array' or jsonb_array_length(p_items) = 0 then return jsonb_build_object('error', 'Agrega al menos un producto o servicio'); end if;
  if to_regprocedure('public.cfx_recurrente_armar_app(uuid, jsonb)') is not null then
    execute 'select public.cfx_recurrente_armar_app($1, $2)' into a using n, p_items;
    return coalesce(a, jsonb_build_object('error', 'No se pudo armar'));
  end if;
  for it in select * from jsonb_array_elements(p_items) limit 30 loop
    continue when jsonb_typeof(it) <> 'object';
    nom := nullif(left(regexp_replace(trim(coalesce(it ->> 'nombre', '')), '[[:cntrl:]]|\s+', ' ', 'g'), 80), '');
    continue when nom is null;
    c := least(greatest(coalesce(nullif(it ->> 'cant', '')::numeric, 1)::int, 1), 99);
    pr := coalesce(nullif(it ->> 'precio', '')::numeric, -1);
    if pr < 0 or pr > 99999999 then return jsonb_build_object('error', 'Revisa el precio de "' || nom || '"'); end if;
    tp := case when it ->> 'tipo' in ('producto', 'servicio', 'digital') then it ->> 'tipo' else public.cfx_tipo_adivinar(nom, '', null) end;
    l := l || jsonb_build_object('clave', nullif(left(it ->> 'clave', 60), ''), 'nombre', nom, 'cant', c, 'precio', round(pr), 'tipo', tp);
    tot := tot + round(pr) * c;
  end loop;
  if jsonb_array_length(l) = 0 then return jsonb_build_object('error', 'Agrega al menos un producto o servicio'); end if;
  return jsonb_build_object('lineas', l, 'total', tot);
end $$;

create or replace function public.cfx_recurrente_json(x public.cfx_recurrentes) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', x.id, 'cuenta', x.cuenta, 'nombre', x.nombre, 'whatsapp', x.whatsapp, 'correo', x.correo, 'items', x.items, 'total', x.total,
    'cada', x.cada, 'aviso', x.aviso, 'entrega', x.entrega, 'direccion', x.direccion, 'proxima', x.proxima, 'activa', x.activa, 'auto', x.auto,
    'veces', x.veces, 'error', x.error, 'tienda', public._cfx_rec_tienda(x.negocio), 'al_mes', round(x.total * 30.0 / x.cada),
    'pendiente', (select jsonb_build_object('id', c.id, 'fecha', c.fecha, 'monto', c.monto, 'url', c.url, 'ref', c.ref)
                  from public.cfx_recurrente_cobros c where c.rec = x.id and c.estado = 'pendiente' order by c.fecha desc limit 1),
    'historial', (select coalesce(jsonb_agg(jsonb_build_object('fecha', c.fecha, 'monto', c.monto, 'estado', c.estado, 'medio', c.medio) order by c.fecha desc), '[]'::jsonb)
                  from (select * from public.cfx_recurrente_cobros c where c.rec = x.id order by c.fecha desc limit 12) c))
$$;

-- El dueño crea o edita. p = { id?, cuenta?, nombre, whatsapp?, correo?, items:[…], cada, aviso, entrega, direccion, proxima }.
create or replace function public.cfx_recurrente_guardar(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n uuid := public._cfx_rec_negocio(); x public.cfx_recurrentes; v public.cfx_recurrentes; a jsonb; ok boolean := false;
  cu uuid; nom text := nullif(left(regexp_replace(trim(coalesce(p ->> 'nombre', '')), '[[:cntrl:]]|\s+', ' ', 'g'), 80), '');
  wa text := regexp_replace(coalesce(p ->> 'whatsapp', ''), '\D', '', 'g'); co text := lower(trim(coalesce(p ->> 'correo', '')));
  v_cada int; v_av int; ent text := coalesce(nullif(p ->> 'entrega', ''), 'retiro');
  dir text := nullif(left(trim(coalesce(p ->> 'direccion', '')), 200), ''); desde date; hoy date := public._cfx_rec_hoy(); fis boolean;
begin
  if n is null then return jsonb_build_object('ok', false, 'error', 'Solo el dueño del negocio'); end if;
  if not public.cfx_recurrente_puede(n) then return jsonb_build_object('ok', false, 'error', '🔁 Compras recurrentes es un módulo 🧩: actívalo en Mi plan y módulos'); end if;
  begin
    cu := nullif(p ->> 'cuenta', '')::uuid; v_cada := coalesce(nullif(p ->> 'cada', '')::int, 30); v_av := coalesce(nullif(p ->> 'aviso', '')::int, 1);
    desde := coalesce(nullif(p ->> 'proxima', '')::date, hoy);
  exception when others then return jsonb_build_object('ok', false, 'error', 'Revisa los datos');
  end;
  if cu is not null then
    if to_regprocedure('public.cfx_recurrente_cliente_app(uuid, uuid)') is not null then execute 'select public.cfx_recurrente_cliente_app($1, $2)' into ok using n, cu; end if;
    if not coalesce(ok, false) then cu := null; end if;
  end if;
  if nom is null then return jsonb_build_object('ok', false, 'error', 'Escribe el nombre del cliente'); end if;
  if length(wa) = 9 and wa like '9%' then wa := '56' || wa; elsif length(wa) = 8 then wa := '569' || wa; end if;
  if wa <> '' and wa !~ '^\d{10,15}$' then return jsonb_build_object('ok', false, 'error', 'Revisa el WhatsApp (+56 9…)'); end if;
  if co <> '' and (co !~ '^[^@\s"<>]+@[^@\s"<>]+\.[a-z]{2,}$' or length(co) > 120) then return jsonb_build_object('ok', false, 'error', 'Revisa el correo'); end if;
  if v_cada < 7 or v_cada > 365 then return jsonb_build_object('ok', false, 'error', 'Elige cada cuántos días: de 7 a 365'); end if;
  if v_av < 0 or v_av > 30 or v_av >= v_cada then return jsonb_build_object('ok', false, 'error', 'El aviso tiene que ser antes del próximo (0 a 30 días)'); end if;
  if desde < hoy then return jsonb_build_object('ok', false, 'error', 'La primera fecha no puede ser antes de hoy'); end if;
  a := public._cfx_rec_armar(n, p -> 'items');
  if a ? 'error' then return jsonb_build_object('ok', false, 'error', a ->> 'error'); end if;
  -- Entrega (misma regla que CFX_TIPO.entregas): sin nada 📦 físico → sin retiro ni despacho.
  fis := exists (select 1 from jsonb_array_elements(a -> 'lineas') l where coalesce(l ->> 'tipo', 'producto') = 'producto');
  if not fis then ent := 'retiro'; dir := null; end if;
  if ent not in ('retiro', 'despacho') then return jsonb_build_object('ok', false, 'error', 'Elige retiro o despacho'); end if;
  if ent = 'despacho' and dir is null then return jsonb_build_object('ok', false, 'error', 'Escribe la dirección de despacho'); end if;
  if nullif(p ->> 'id', '') is null then
    if (select count(*) from public.cfx_recurrentes where negocio = n) >= 300 then return jsonb_build_object('ok', false, 'error', 'Máximo 300 compras recurrentes'); end if;
    insert into public.cfx_recurrentes (negocio, cuenta, nombre, whatsapp, correo, items, total, cada, aviso, entrega, direccion, proxima)
    values (n, cu, nom, nullif(wa, ''), nullif(co, ''), a -> 'lineas', round((a ->> 'total')::numeric), v_cada, v_av, ent, case when ent = 'despacho' then dir end, desde) returning * into x;
    perform public._cfx_rec_avisar(cu, '🔁 Compra recurrente lista', public._cfx_rec_tienda(n) || ' te la armará cada ' || v_cada || ' días (' ||
      public._cfx_rec_plata(x.total) || '). Te avisamos antes y puedes pausarla cuando quieras.');
  else
    select * into v from public.cfx_recurrentes where id = (p ->> 'id')::uuid and negocio = n for update;
    if v.id is null then return jsonb_build_object('ok', false, 'error', 'Compra recurrente no encontrada'); end if;
    update public.cfx_recurrentes set cuenta = cu, nombre = nom, whatsapp = nullif(wa, ''), correo = nullif(co, ''), items = a -> 'lineas',
      total = round((a ->> 'total')::numeric), cada = v_cada, aviso = v_av, entrega = ent, direccion = case when ent = 'despacho' then dir end,
      proxima = desde, error = null, avisado = case when desde = v.proxima then avisado end, updated_at = now() where id = v.id returning * into x;
    -- Cambió el monto o cada cuánto: el ⚡ automático viejo ya no sirve (se apaga en MP; el cliente lo vuelve a autorizar).
    if v.auto and (x.total <> v.total or x.cada <> v.cada) then
      if public.cfx_mp_neg_sub_cancelar('rec:' || x.id) then update public.cfx_recurrentes set auto = false where id = x.id returning * into x; end if;
    end if;
  end if;
  return jsonb_build_object('ok', true, 'rec', public.cfx_recurrente_json(x));
end $$;

-- Lista del dueño + 📊 resumen ($ al mes, cobrado y por cobrar este mes, próximas fechas de 30 días).
create or replace function public.cfx_recurrente_lista() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare n uuid := public._cfx_rec_negocio(); hoy date := public._cfx_rec_hoy(); ini date := date_trunc('month', public._cfx_rec_hoy())::date;
begin
  if n is null then return jsonb_build_object('ok', false, 'error', 'Solo el dueño del negocio'); end if;
  return jsonb_build_object('ok', true, 'puede', public.cfx_recurrente_puede(n), 'mp', public.cfx_mp_neg_mp(n), 'cobro', public.cfx_mp_neg_activo(n),
    'items', (select coalesce(jsonb_agg(public.cfx_recurrente_json(x) order by x.activa desc, x.proxima), '[]'::jsonb) from public.cfx_recurrentes x where x.negocio = n),
    'resumen', jsonb_build_object(
      'activas', (select count(*) from public.cfx_recurrentes where negocio = n and activa),
      'al_mes', (select coalesce(round(sum(total * 30.0 / cada)), 0) from public.cfx_recurrentes where negocio = n and activa),
      'cobrado_mes', (select coalesce(sum(monto), 0) from public.cfx_recurrente_cobros where negocio = n and estado = 'pagado' and fecha >= ini),
      'por_cobrar', (select coalesce(sum(monto), 0) from public.cfx_recurrente_cobros where negocio = n and estado = 'pendiente'),
      'proximas', (select coalesce(jsonb_agg(jsonb_build_object('fecha', f, 'nombre', nombre, 'total', total) order by f, nombre), '[]'::jsonb) from (
          select (x.proxima + k * x.cada) f, x.nombre, x.total from public.cfx_recurrentes x, generate_series(0, 52) k
          where x.negocio = n and x.activa and x.proxima + k * x.cada <= hoy + 30 order by 1 limit 12) z)));
end $$;

-- Las mías (el cliente con cuenta): ver, pausar/seguir, pagar el período y ⚡ pago automático.
create or replace function public.cfx_recurrente_mias() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(public.cfx_recurrente_json(x) || jsonb_build_object('mp', public.cfx_mp_neg_mp(x.negocio)) order by x.proxima), '[]'::jsonb)
  from public.cfx_recurrentes x where auth.uid() is not null and x.cuenta = auth.uid()
$$;

-- Pausar o seguir: el dueño o el mismo cliente. Al pausar se apaga el ⚡ automático en Mercado Pago (si MP no responde, no se pausa).
create or replace function public.cfx_recurrente_estado(p_id uuid, p_activa boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare x public.cfx_recurrentes; hoy date := public._cfx_rec_hoy(); soy_cli boolean;
begin
  select * into x from public.cfx_recurrentes where id = p_id and auth.uid() is not null
    and (public.cfx_negocio_dueno(negocio) = auth.uid() or cuenta = auth.uid()) for update;
  if x.id is null then return jsonb_build_object('ok', false, 'error', 'Compra recurrente no encontrada'); end if;
  soy_cli := x.cuenta = auth.uid() and public.cfx_negocio_dueno(x.negocio) is distinct from auth.uid();
  if not coalesce(p_activa, false) and x.auto then
    if not public.cfx_mp_neg_sub_cancelar('rec:' || x.id) then return jsonb_build_object('ok', false, 'error', 'Mercado Pago no respondió: intenta de nuevo en un rato'); end if;
  end if;
  update public.cfx_recurrentes set activa = coalesce(p_activa, false), error = null, auto = case when coalesce(p_activa, false) then auto else false end,
    proxima = case when coalesce(p_activa, false) and proxima < hoy then hoy else proxima end, updated_at = now() where id = x.id returning * into x;
  if soy_cli then
    perform public._cfx_rec_avisar(public.cfx_negocio_dueno(x.negocio), case when x.activa then '🔁 Compra recurrente retomada' else '⏸️ Compra recurrente pausada' end,
      x.nombre || case when x.activa then ' la retomó.' else ' la pausó.' end);
  end if;
  return jsonb_build_object('ok', true, 'rec', public.cfx_recurrente_json(x));
end $$;

-- Borrar (el dueño). Lo cobrado queda en el historial del negocio.
create or replace function public.cfx_recurrente_borrar(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare x public.cfx_recurrentes;
begin
  select * into x from public.cfx_recurrentes where id = p_id and negocio = public._cfx_rec_negocio() for update;
  if x.id is null then return jsonb_build_object('ok', false, 'error', 'Compra recurrente no encontrada'); end if;
  if x.auto and not public.cfx_mp_neg_sub_cancelar('rec:' || x.id) then return jsonb_build_object('ok', false, 'error', 'Mercado Pago no respondió: intenta de nuevo en un rato'); end if;
  delete from public.cfx_recurrentes where id = x.id;
  return jsonb_build_object('ok', true);
end $$;

-- ✅ El dueño marca pagado un período (🏦 transferencia, efectivo…). Lo de la app (ej. pedidos de Despega) se paga en la app.
create or replace function public.cfx_recurrente_pagado(p_cobro uuid, p_nota text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c public.cfx_recurrente_cobros;
begin
  select * into c from public.cfx_recurrente_cobros where id = p_cobro and negocio = public._cfx_rec_negocio() for update;
  if c.id is null then return jsonb_build_object('ok', false, 'error', 'Cobro no encontrado'); end if;
  if c.estado = 'pagado' then return jsonb_build_object('ok', true); end if;
  if c.ref is not null then return jsonb_build_object('ok', false, 'error', 'Este se paga en su pedido'); end if;
  update public.cfx_recurrente_cobros set estado = 'pagado', medio = 'manual', pagado_at = now(), nota = nullif(left(trim(coalesce(p_nota, '')), 120), '') where id = c.id;
  return jsonb_build_object('ok', true);
end $$;

-- 💳 Link de pago de un período (⚡ MP o 💳 Webpay del negocio). Dueño o cliente. Si ya hay uno, lo devuelve.
create or replace function public.cfx_recurrente_pagar(p_cobro uuid, p_volver text default null, p_medio text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c public.cfx_recurrente_cobros; x public.cfx_recurrentes; r jsonb;
begin
  select * into c from public.cfx_recurrente_cobros where id = p_cobro;
  select * into x from public.cfx_recurrentes where id = c.rec;
  if c.id is null or auth.uid() is null or not (public.cfx_negocio_dueno(c.negocio) = auth.uid() or x.cuenta = auth.uid()) then
    return jsonb_build_object('ok', false, 'error', 'Cobro no encontrado');
  end if;
  if c.estado = 'pagado' or public.cfx_mp_neg_revisar('rcob:' || c.id) then return jsonb_build_object('ok', true, 'pagado', true); end if;
  if c.ref is not null then return jsonb_build_object('ok', false, 'error', 'Este se paga en su pedido'); end if;
  if not public.cfx_mp_neg_activo(c.negocio) then return jsonb_build_object('ok', false, 'error', 'El negocio no tiene pago en línea: págale por transferencia'); end if;
  if c.url is not null and p_volver is null and p_medio is null then return jsonb_build_object('ok', true, 'url', c.url); end if;
  r := public.cfx_mp_neg_cobro(c.negocio, 'rcob:' || c.id, left('🔁 ' || public._cfx_rec_tienda(c.negocio), 120), c.monto, p_volver, null, p_medio);
  if coalesce((r ->> 'ok')::boolean, false) then update public.cfx_recurrente_cobros set url = left(r ->> 'url', 500) where id = c.id; end if;
  return r;
end $$;

-- ⚡ Pago automático (Mercado Pago del negocio): el cliente autoriza su tarjeta 1 vez y MP cobra solo cada X días.
--   Lo pide el cliente (Mis compras recurrentes) o el dueño (le manda el link por WhatsApp). Correo = el de Mercado Pago de quien paga.
create or replace function public.cfx_recurrente_auto(p_id uuid, p_correo text, p_volver text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare x public.cfx_recurrentes; hoy date := public._cfx_rec_hoy();
begin
  select * into x from public.cfx_recurrentes where id = p_id and auth.uid() is not null and (public.cfx_negocio_dueno(negocio) = auth.uid() or cuenta = auth.uid());
  if x.id is null then return jsonb_build_object('ok', false, 'error', 'Compra recurrente no encontrada'); end if;
  if not x.activa then return jsonb_build_object('ok', false, 'error', 'Primero retómala (▶️ Seguir)'); end if;
  if x.auto then return jsonb_build_object('ok', false, 'error', 'Ya tiene el pago automático'); end if;
  if not public.cfx_mp_neg_mp(x.negocio) then return jsonb_build_object('ok', false, 'error', 'El negocio no tiene ⚡ Mercado Pago conectado'); end if;
  if x.total < 1 then return jsonb_build_object('ok', false, 'error', 'El monto es $0'); end if;
  return public.cfx_mp_neg_suscribir_cada(x.negocio, 'rec:' || x.id, left('🔁 ' || public._cfx_rec_tienda(x.negocio) || ' · cada ' || x.cada || ' días', 120), x.total,
    coalesce(nullif(p_correo, ''), x.correo), p_volver, greatest(x.proxima, hoy)::timestamptz + interval '12 hours', x.cada);
end $$;
-- Al volver de Mercado Pago: revisa el ⚡ automático y el link del período.
create or replace function public.cfx_recurrente_revisar(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare x public.cfx_recurrentes; c uuid;
begin
  select * into x from public.cfx_recurrentes where id = p_id and auth.uid() is not null and (public.cfx_negocio_dueno(negocio) = auth.uid() or cuenta = auth.uid());
  if x.id is null then return jsonb_build_object('ok', false, 'error', 'Compra recurrente no encontrada'); end if;
  perform public.cfx_mp_neg_sub_revisar_ref('rec:' || x.id);
  for c in select id from public.cfx_recurrente_cobros where rec = x.id and estado = 'pendiente' and ref is null loop perform public.cfx_mp_neg_revisar('rcob:' || c); end loop;
  select * into x from public.cfx_recurrentes where id = p_id;
  return jsonb_build_object('ok', true, 'rec', public.cfx_recurrente_json(x));
end $$;

-- Lo llama mp_negocio.sql: un link de período pagado ('rcob:<id>').
create or replace function public.cfx_recurrente_cobrado(p_ref text, p_pago text, p_monto int, p_medio text default 'mp') returns void
language plpgsql security definer set search_path = '' as $$
declare c public.cfx_recurrente_cobros; x public.cfx_recurrentes;
begin
  if p_ref !~ '^rcob:[0-9a-f-]{36}$' then return; end if;
  update public.cfx_recurrente_cobros set estado = 'pagado', pago = left(p_pago, 60), medio = coalesce(p_medio, 'mp'), pagado_at = now()
  where id = substr(p_ref, 6)::uuid and estado <> 'pagado' returning * into c;
  if c.id is null then return; end if;
  select * into x from public.cfx_recurrentes where id = c.rec;
  perform public._cfx_rec_avisar(public.cfx_negocio_dueno(c.negocio), '💰 Pago recibido', coalesce(x.nombre, 'Un cliente') || ' pagó su compra recurrente: ' || public._cfx_rec_plata(c.monto) || '.');
end $$;
-- Lo llama mp_negocio.sql: eventos del ⚡ automático ('rec:<id>'): 'activa' | 'cobro' | 'cancelada'.
create or replace function public.cfx_recurrente_auto_evento(p_ref text, p_evento text, p_pago text, p_monto int) returns void
language plpgsql security definer set search_path = '' as $$
declare x public.cfx_recurrentes; c public.cfx_recurrente_cobros;
begin
  if p_ref !~ '^rec:[0-9a-f-]{36}$' then return; end if;
  select * into x from public.cfx_recurrentes where id = substr(p_ref, 5)::uuid for update;
  if x.id is null then return; end if;
  if p_evento = 'activa' then
    update public.cfx_recurrentes set auto = true, updated_at = now() where id = x.id;
    perform public._cfx_rec_avisar(public.cfx_negocio_dueno(x.negocio), '⚡ Pago automático activado', x.nombre || ' autorizó su tarjeta: se cobra solo cada ' || x.cada || ' días.');
  elsif p_evento = 'cancelada' then
    update public.cfx_recurrentes set auto = false, updated_at = now() where id = x.id;
    perform public._cfx_rec_avisar(public.cfx_negocio_dueno(x.negocio), '⚠️ Pago automático apagado', x.nombre || ': su pago automático se canceló en Mercado Pago.');
  elsif p_evento = 'cobro' then
    select * into c from public.cfx_recurrente_cobros where rec = x.id and estado = 'pendiente' order by fecha limit 1 for update;
    if c.id is null then  -- llegó antes del día: queda pagado por adelantado para la próxima fecha
      insert into public.cfx_recurrente_cobros (rec, negocio, fecha, monto, estado, medio, pago, pagado_at)
      values (x.id, x.negocio, x.proxima, coalesce(p_monto, x.total), 'pagado', 'auto', left(p_pago, 60), now()) on conflict (rec, fecha) do nothing;
    else
      update public.cfx_recurrente_cobros set estado = 'pagado', medio = 'auto', pago = left(p_pago, 60), pagado_at = now() where id = c.id;
      if c.ref is not null and to_regprocedure('public.cfx_mp_neg_pagado_app(text, text, integer)') is not null then
        execute 'select public.cfx_mp_neg_pagado_app($1, $2, $3)' using c.ref, left(p_pago, 40), coalesce(p_monto, c.monto);
      end if;
    end if;
    perform public._cfx_rec_avisar(public.cfx_negocio_dueno(x.negocio), '💰 Cobro automático', x.nombre || ': ' || public._cfx_rec_plata(p_monto) || ' cobrado solo.');
  end if;
end $$;

-- Cada mañana (pg_cron 'cfx-recurrentes'): 🔔 avisos X días antes y lo que toca hoy.
create or replace function public.cfx_recurrentes_correr() returns int
language plpgsql security definer set search_path = '' as $$
declare x public.cfx_recurrentes; c public.cfx_recurrente_cobros; r jsonb; k int := 0; hoy date := public._cfx_rec_hoy(); t text; d int;
begin
  -- 🔔 Aviso antes
  for x in select * from public.cfx_recurrentes where activa and aviso > 0 and proxima > hoy and proxima - aviso <= hoy and avisado is distinct from proxima
           order by proxima limit 1000 for update skip locked loop
    d := x.proxima - hoy; t := public._cfx_rec_tienda(x.negocio);
    perform public._cfx_rec_avisar(x.cuenta, '🔔 ' || case when d = 1 then 'Mañana' else 'En ' || d || ' días' end || ': tu compra de ' || t,
      public._cfx_rec_plata(x.total) || case when x.auto then ' · se cobra solo ⚡' else '' end || '. Si no la quieres esta vez, pausa en Mis compras recurrentes.');
    perform public._cfx_rec_avisar(public.cfx_negocio_dueno(x.negocio), '🔔 ' || case when d = 1 then 'Mañana' else 'En ' || d || ' días' end || ' toca: ' || x.nombre,
      '🔁 ' || public._cfx_rec_plata(x.total) || ' · cada ' || x.cada || ' días.');
    update public.cfx_recurrentes set avisado = proxima where id = x.id;
  end loop;
  -- 📅 Lo que toca hoy
  for x in select * from public.cfx_recurrentes where activa and proxima <= hoy order by proxima limit 500 for update skip locked loop
    if not public.cfx_recurrente_puede(x.negocio) then
      update public.cfx_recurrentes set error = 'Sin el módulo 🔁 activo', proxima = hoy + 1 where id = x.id; continue;
    end if;
    insert into public.cfx_recurrente_cobros (rec, negocio, fecha, monto) values (x.id, x.negocio, x.proxima, x.total) on conflict (rec, fecha) do nothing;
    select * into c from public.cfx_recurrente_cobros where rec = x.id and fecha = x.proxima;
    r := null;
    if to_regprocedure('public.cfx_recurrente_crear_app(uuid)') is not null then
      begin execute 'select public.cfx_recurrente_crear_app($1)' into r using x.id;
      exception when others then r := jsonb_build_object('ok', false, 'error', left(sqlerrm, 200)); end;
      if coalesce((r ->> 'omitir')::boolean, false) then update public.cfx_recurrentes set proxima = hoy + 1 where id = x.id; continue; end if;
      if not coalesce((r ->> 'ok')::boolean, false) then
        update public.cfx_recurrente_cobros set estado = case when estado = 'pagado' then estado else 'fallo' end, nota = left(r ->> 'error', 200) where id = c.id;
        update public.cfx_recurrentes set error = left(coalesce(r ->> 'error', 'No se pudo crear'), 200), veces = veces, proxima = greatest(proxima, hoy) + cada, updated_at = now() where id = x.id;
        perform public._cfx_rec_avisar(public.cfx_negocio_dueno(x.negocio), '⚠️ No se pudo crear una compra recurrente', x.nombre || ': ' || left(coalesce(r ->> 'error', ''), 120));
        continue;
      end if;
      update public.cfx_recurrente_cobros set ref = left(r ->> 'ref', 120), monto = coalesce(round((r ->> 'total')::numeric)::int, monto) where id = c.id returning * into c;
      -- ya estaba pagado por el ⚡ automático (llegó antes): se le pasa a la app
      if c.estado = 'pagado' and c.ref is not null and to_regprocedure('public.cfx_mp_neg_pagado_app(text, text, integer)') is not null then
        execute 'select public.cfx_mp_neg_pagado_app($1, $2, $3)' using c.ref, c.pago, c.monto;
      end if;
    else
      t := public._cfx_rec_tienda(x.negocio);
      if c.estado = 'pendiente' and not x.auto and public.cfx_mp_neg_activo(x.negocio) and c.monto > 0 and c.url is null then
        r := public.cfx_mp_neg_cobro(x.negocio, 'rcob:' || c.id, left('🔁 ' || t, 120), c.monto, null, null, null);
        if coalesce((r ->> 'ok')::boolean, false) then update public.cfx_recurrente_cobros set url = left(r ->> 'url', 500) where id = c.id; end if;
      end if;
      perform public._cfx_rec_avisar(x.cuenta, '🔁 Hoy toca tu compra de ' || t, public._cfx_rec_plata(c.monto) ||
        case when c.estado = 'pagado' or x.auto then ' · se cobra solo ⚡' else ' · págala en Mis compras recurrentes.' end);
      perform public._cfx_rec_avisar(public.cfx_negocio_dueno(x.negocio), '🔁 Hoy toca: ' || x.nombre,
        public._cfx_rec_plata(c.monto) || case when c.estado = 'pagado' or x.auto then ' · ⚡ automático' else ' · envíale el cobro 📲 desde Compras recurrentes.' end);
    end if;
    update public.cfx_recurrentes set veces = veces + 1, error = null, proxima = greatest(proxima, hoy) + cada, updated_at = now() where id = x.id;
    k := k + 1;
  end loop;
  return k;
end $$;

revoke all on public.cfx_recurrentes, public.cfx_recurrente_cobros from anon, authenticated;
revoke all on function public._cfx_rec_negocio(), public._cfx_rec_avisar(uuid, text, text), public._cfx_rec_tienda(uuid), public._cfx_rec_armar(uuid, jsonb),
  public.cfx_recurrente_json(public.cfx_recurrentes), public.cfx_recurrente_puede(uuid), public.cfx_recurrente_cobrado(text, text, int, text),
  public.cfx_recurrente_auto_evento(text, text, text, int), public.cfx_recurrentes_correr() from public, anon, authenticated;
revoke all on function public.cfx_recurrente_guardar(jsonb), public.cfx_recurrente_lista(), public.cfx_recurrente_mias(), public.cfx_recurrente_estado(uuid, boolean),
  public.cfx_recurrente_borrar(uuid), public.cfx_recurrente_pagado(uuid, text), public.cfx_recurrente_pagar(uuid, text, text), public.cfx_recurrente_auto(uuid, text, text),
  public.cfx_recurrente_revisar(uuid) from public, anon;
grant execute on function public.cfx_recurrente_guardar(jsonb), public.cfx_recurrente_lista(), public.cfx_recurrente_mias(), public.cfx_recurrente_estado(uuid, boolean),
  public.cfx_recurrente_borrar(uuid), public.cfx_recurrente_pagado(uuid, text), public.cfx_recurrente_pagar(uuid, text, text), public.cfx_recurrente_auto(uuid, text, text),
  public.cfx_recurrente_revisar(uuid) to authenticated;
do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'cfx-recurrentes';
  perform cron.schedule('cfx-recurrentes', '5 12 * * *', 'select public.cfx_recurrentes_correr()');
exception when others then
  raise notice 'Compras recurrentes no programadas (%).', sqlerrm;
end $$;
-- ---------- G164 📱 Equipos por cuenta (máx. 3 por defecto) ----------
-- Cada inicio de sesión de Supabase (auth.sessions, el session_id del token) es un "equipo". Al abrir la app, el núcleo (equipos.js)
-- llama a cfx_equipo_registrar con un id al azar guardado en ese equipo y su nombre ("Chrome · Android").
-- · Si ya hay tantos equipos abiertos como el tope → este queda PENDIENTE y la app muestra "elige cuál cerrar": nunca entra uno más sin cerrar otro.
--   Un pendiente que no elige se cierra solo a los 10 minutos (cron 'cfx-equipos' y en cada registro): el servidor manda, no la pantalla.
-- · Cerrar = se borra su sesión en auth.sessions (se acaba su token de refresco) + marca 'cerrado': ese equipo, al abrir, vuelve al ingreso.
-- · Tope: CM → Control → 📱 Equipos (por app, por defecto 3) + equipos extra comprados o regalados (cfx_modulos_negocio, módulo 'equipos').
-- · Administrador: sin tope. Re-entrar en el mismo equipo no suma: cierra su sesión vieja.
-- · G164 b: ✏️ cada equipo puede llevar un nombre propio ("Caja del local"), que sigue al equipo aunque vuelva a entrar.
--   📱 Equipos extra a la VENTA por cantidad ('equipos_N' en 🧩 Módulos y en Mis equipos; precio por equipo en cfx_config 'equipos').
create table if not exists public.cfx_equipos (
  sesion      uuid primary key,
  usuario     uuid not null,
  dispositivo text not null check (dispositivo ~ '^[A-Za-z0-9-]{8,64}$'),
  nombre      text not null default 'Equipo' check (char_length(nombre) <= 80),
  creado      timestamptz not null default now(),
  visto       timestamptz not null default now(),
  pendiente   timestamptz,
  cerrado     timestamptz
);
alter table public.cfx_equipos add column if not exists propio text check (propio is null or char_length(propio) <= 40);  -- G164 b ✏️
-- G164 b: cuántos equipos extra compró el negocio (null = los 'extra' de la app, como antes).
alter table public.cfx_modulos_negocio add column if not exists cantidad int check (cantidad is null or cantidad between 1 and 50);
create index if not exists cfx_equipos_usuario_idx on public.cfx_equipos (usuario) where cerrado is null;
alter table public.cfx_equipos enable row level security;
revoke all on public.cfx_equipos from anon, authenticated;
insert into public.cfx_config (clave, valor) values ('equipos', jsonb_build_object('tope', 3, 'extra', 2, 'precio', 500, 'venta', true)) on conflict (clave) do nothing;

create or replace function public.cfx_equipos_conf() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('tope', greatest(1, least(20, coalesce((c ->> 'tope')::int, 3))), 'extra', greatest(0, least(20, coalesce((c ->> 'extra')::int, 2))),
    'precio', greatest(0, least(1000000, coalesce((c ->> 'precio')::int, 500))), 'venta', coalesce((c ->> 'venta')::boolean, true))
  from (select coalesce((select valor from public.cfx_config where clave = 'equipos'), '{}'::jsonb) c) x
$$;
-- ¿Es administrador? (sin tope). public.super_check() lanza error si no lo es.
create or replace function public.cfx_equipos_admin() returns boolean
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return true;
exception when others then return false;
end $$;
-- Tope de una cuenta = tope de la app + extras si su negocio tiene 'equipos' activo. null = sin tope (admin).
create or replace function public.cfx_sesion_tope(p_usuario uuid) returns int
language plpgsql stable security definer set search_path = '' as $$
declare c jsonb := public.cfx_equipos_conf(); n uuid;
begin
  if p_usuario = auth.uid() and public.cfx_equipos_admin() then return null; end if;
  begin n := public.cfx_negocio_cuenta(p_usuario); exception when others then n := null; end;
  return (c ->> 'tope')::int + coalesce((select coalesce(m.cantidad, (c ->> 'extra')::int) from public.cfx_modulos_negocio m  -- G164 b: los comprados
    where m.negocio = coalesce(n, p_usuario) and m.modulo = 'equipos' and m.hasta > now()), 0);
end $$;
-- G164 b · Compra de N equipos extra por p_dias (lo llama cfx_modulos_dar con 'equipos_N'). La compra fija CUÁNTOS extra tiene el negocio:
-- misma cantidad → se alarga; otra cantidad → los días que le quedaban se convierten en proporción (nada se pierde). p_dias <= 0 = quitar.
create or replace function public.cfx_equipos_sumar(p_negocio uuid, p_cant int, p_dias int, p_origen text default 'pago') returns timestamptz
language plpgsql security definer set search_path = '' as $$
declare m public.cfx_modulos_negocio; ant int; h timestamptz;
begin
  if p_negocio is null or coalesce(p_cant, 0) not between 1 and 20 then raise exception 'Cantidad de equipos no válida'; end if;
  if coalesce(p_dias, 0) <= 0 then delete from public.cfx_modulos_negocio where negocio = p_negocio and modulo = 'equipos'; return null; end if;
  select * into m from public.cfx_modulos_negocio where negocio = p_negocio and modulo = 'equipos' for update;
  if m.negocio is not null and m.hasta > now() then
    ant := coalesce(m.cantidad, (public.cfx_equipos_conf() ->> 'extra')::int);
    h := case when ant = p_cant then m.hasta + make_interval(days => p_dias)
              else now() + make_interval(days => p_dias) + (m.hasta - now()) * ant / p_cant end;
    update public.cfx_modulos_negocio set hasta = h, cantidad = p_cant, avisado = null,
      origen = case when p_origen = 'prueba' then origen else coalesce(p_origen, 'pago') end where negocio = p_negocio and modulo = 'equipos';
  else
    h := now() + make_interval(days => p_dias);
    insert into public.cfx_modulos_negocio as q (negocio, modulo, hasta, origen, cantidad) values (p_negocio, 'equipos', h, coalesce(p_origen, 'pago'), p_cant)
    on conflict (negocio, modulo) do update set hasta = excluded.hasta, origen = excluded.origen, cantidad = excluded.cantidad, avisado = null;
  end if;
  return h;
end $$;
-- Cierra un equipo: marca y borra su sesión (su token de refresco deja de servir).
create or replace function public.cfx_equipo_cortar(p_sesion uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.cfx_equipos set cerrado = coalesce(cerrado, now()), pendiente = null where sesion = p_sesion;
  begin delete from auth.sessions where id = p_sesion; exception when others then null; end;
end $$;
-- Limpia lo de una cuenta: sesiones que ya no existen (cerró sesión o venció) y pendientes de más de 10 minutos.
create or replace function public.cfx_equipos_limpiar(p_usuario uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare s uuid;
begin
  update public.cfx_equipos e set cerrado = now(), pendiente = null
   where (p_usuario is null or e.usuario = p_usuario) and e.cerrado is null and not exists (select 1 from auth.sessions a where a.id = e.sesion);
  for s in select sesion from public.cfx_equipos where (p_usuario is null or usuario = p_usuario) and cerrado is null and pendiente < now() - interval '10 minutes' loop
    perform public.cfx_equipo_cortar(s);
  end loop;
  delete from public.cfx_equipos where cerrado < now() - interval '30 days';
end $$;
-- Mis equipos abiertos (el actual primero), sin datos de otros.
create or replace function public.cfx_equipos_lista(p_usuario uuid, p_sid uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('sesion', sesion, 'nombre', coalesce(propio, nombre), 'tipo', nombre, 'propio', propio,  -- G164 b ✏️
      'creado', creado, 'visto', visto, 'este', sesion = p_sid, 'pendiente', pendiente is not null)
    order by (sesion = p_sid) desc, visto desc), '[]'::jsonb)
  from public.cfx_equipos where usuario = p_usuario and cerrado is null
$$;
create or replace function public.cfx_equipo_sid() returns uuid
language plpgsql stable security definer set search_path = '' as $$
begin
  return nullif(auth.jwt() ->> 'session_id', '')::uuid;
exception when others then return null;
end $$;

-- Al abrir la app: { ok } · { cerrada } (este equipo se cerró: volver al ingreso) · { exceso, tope, equipos } (elegir cuál cerrar).
create or replace function public.cfx_equipo_registrar(p_dispositivo text, p_nombre text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare u uuid := auth.uid(); sid uuid := public.cfx_equipo_sid(); t int; abiertos int; e public.cfx_equipos; s uuid;
  disp text := left(regexp_replace(coalesce(p_dispositivo, ''), '[^A-Za-z0-9-]', '', 'g'), 64);
  nom text := left(nullif(trim(regexp_replace(coalesce(p_nombre, ''), '[<>\r\n\t]', '', 'g')), ''), 80);
begin
  if u is null or sid is null then return jsonb_build_object('ok', true); end if;
  if char_length(disp) < 8 then return jsonb_build_object('error', 'Equipo sin identificar'); end if;
  perform public.cfx_equipos_limpiar(u);
  select * into e from public.cfx_equipos where sesion = sid;
  if found and (e.cerrado is not null or e.usuario <> u) then return jsonb_build_object('cerrada', true); end if;
  if not found and not exists (select 1 from auth.sessions where id = sid) then return jsonb_build_object('cerrada', true); end if;
  -- Mismo equipo con otra sesión abierta (volvió a entrar): la vieja se cierra, no suma.
  for s in select sesion from public.cfx_equipos where usuario = u and dispositivo = disp and sesion <> sid and cerrado is null loop
    perform public.cfx_equipo_cortar(s);
  end loop;
  insert into public.cfx_equipos as q (sesion, usuario, dispositivo, nombre, propio) values (sid, u, disp, coalesce(nom, 'Equipo'),
    (select x.propio from public.cfx_equipos x where x.usuario = u and x.dispositivo = disp and x.propio is not null order by x.visto desc limit 1))  -- G164 b: su nombre lo sigue
  on conflict (sesion) do update set visto = now(), dispositivo = excluded.dispositivo, nombre = coalesce(nom, q.nombre);
  t := public.cfx_sesion_tope(u);
  select count(*) into abiertos from public.cfx_equipos where usuario = u and cerrado is null and pendiente is null and sesion <> sid;
  if t is not null and abiertos >= t then
    update public.cfx_equipos set pendiente = coalesce(pendiente, now()) where sesion = sid;
    return jsonb_build_object('exceso', true, 'tope', t, 'equipos', public.cfx_equipos_lista(u, sid),
      'venta', public.cfx_equipos_venta_on() and cardinality(public.cfx_modulos_de_app()) > 0);  -- G164 b: "súmalos en 🧩 Módulos"
  end if;
  update public.cfx_equipos set pendiente = null where sesion = sid;
  return jsonb_build_object('ok', true, 'tope', t);
end $$;

-- ⚙️ Mi cuenta → 📱 Mis equipos.
create or replace function public.cfx_equipos_mios() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare u uuid := auth.uid();
begin
  if u is null then return jsonb_build_object('error', 'Inicia sesión'); end if;
  perform public.cfx_equipos_limpiar(u);
  return jsonb_build_object('tope', public.cfx_sesion_tope(u), 'equipos', public.cfx_equipos_lista(u, public.cfx_equipo_sid()));
end $$;
-- Cerrar uno de MIS equipos (también este). Si este estaba pendiente y ya cabe, entra.
create or replace function public.cfx_equipo_cerrar(p_sesion uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare u uuid := auth.uid(); sid uuid := public.cfx_equipo_sid();
begin
  if u is null then return jsonb_build_object('error', 'Inicia sesión'); end if;
  if not exists (select 1 from public.cfx_equipos where sesion = p_sesion and usuario = u and cerrado is null) then return jsonb_build_object('error', 'Ese equipo ya no está abierto'); end if;
  perform public.cfx_equipo_cortar(p_sesion);
  return jsonb_build_object('ok', true, 'este', p_sesion = sid);
end $$;

-- G164 b ✏️ Ponerle nombre a uno de MIS equipos ("Caja del local"). Vacío = vuelve al automático ("Chrome · Android").
create or replace function public.cfx_equipo_nombrar(p_sesion uuid, p_nombre text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare u uuid := auth.uid(); nom text := left(nullif(trim(regexp_replace(coalesce(p_nombre, ''), '[<>\r\n\t]', '', 'g')), ''), 40); d text;
begin
  if u is null then return jsonb_build_object('error', 'Inicia sesión'); end if;
  select dispositivo into d from public.cfx_equipos where sesion = p_sesion and usuario = u and cerrado is null;
  if d is null then return jsonb_build_object('error', 'Ese equipo ya no está abierto'); end if;
  update public.cfx_equipos set propio = nom where usuario = u and dispositivo = d;  -- también sus sesiones viejas: el nombre sigue al equipo
  return jsonb_build_object('ok', true, 'nombre', nom);
end $$;
-- G164 b 📱 Para la tarjeta "Más equipos" (🧩 Módulos y Mis equipos): cuántos tiene, cuántos compró y a qué precio (con su descuento Premium).
create or replace function public.cfx_equipos_venta() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare u uuid := auth.uid(); n uuid; c jsonb := public.cfx_equipos_conf(); v jsonb := public.cfx_venta(); m public.cfx_modulos_negocio; d int := 0; dp int; pre boolean := false; t int;
begin
  if u is null then return jsonb_build_object('error', 'Inicia sesión'); end if;
  begin n := public.cfx_negocio_cuenta(u); exception when others then n := null; end;
  t := public.cfx_sesion_tope(u);
  if n is null or t is null or cardinality(public.cfx_modulos_de_app()) = 0 then return jsonb_build_object('venta', false, 'tope', t); end if;  -- clientes (no pagan), administrador (sin tope) y CM (sin módulos)
  pre := public.cfx_negocio_premium(n);
  dp := greatest(0, least(90, coalesce((v ->> 'descuento_premium')::int, 0)));
  if pre then d := dp; end if;
  select * into m from public.cfx_modulos_negocio where negocio = n and modulo = 'equipos' and hasta > now();
  return jsonb_build_object('venta', public.cfx_equipos_venta_on(), 'dueno', public.cfx_negocio_dueno(n) = u, 'tope', t, 'base', (c ->> 'tope')::int,
    'extra', case when m.negocio is not null then coalesce(m.cantidad, (c ->> 'extra')::int) else 0 end, 'hasta', m.hasta, 'origen', m.origen,
    'lista', public.cfx_equipos_precio(), 'precio', round(public.cfx_equipos_precio() * (100 - d) / 100.0)::int, 'descuento', d, 'premium', pre,
    'descuento_pro', case when pre then 0 else dp end, 'anual_meses', greatest(1, least(12, coalesce((v ->> 'anual_meses')::int, 10))), 'max', 20,
    'abiertos', (select count(*) from public.cfx_equipos where usuario = u and cerrado is null and pendiente is null));
end $$;

-- CM → Control → 📱 Equipos: tope de la app y cuántos suma el extra.
create or replace function public.cfx_equipos_conf_admin() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform public.super_check();
  return public.cfx_equipos_conf() || jsonb_build_object('cuentas', (select count(distinct usuario) from public.cfx_equipos where cerrado is null),
    'abiertos', (select count(*) from public.cfx_equipos where cerrado is null),
    'extras', (select count(*) from public.cfx_modulos_negocio where modulo = 'equipos' and hasta > now()),
    'vendidos', (select coalesce(sum(coalesce(cantidad, 0)), 0) from public.cfx_modulos_negocio where modulo = 'equipos' and hasta > now() and origen = 'pago'));
end $$;
-- G164 b: + precio por equipo extra al mes y si se vende (null = deja lo que había).
drop function if exists public.cfx_equipos_guardar(int, int);
create or replace function public.cfx_equipos_guardar(p_tope int, p_extra int, p_precio int default null, p_venta boolean default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c jsonb := public.cfx_equipos_conf(); pr int := coalesce(p_precio, (public.cfx_equipos_conf() ->> 'precio')::int); ve boolean := coalesce(p_venta, (public.cfx_equipos_conf() ->> 'venta')::boolean);
begin
  perform public.super_check();
  if coalesce(p_tope, 0) not between 1 and 20 or coalesce(p_extra, -1) not between 0 and 20 then return jsonb_build_object('error', 'Tope de 1 a 20 y extra de 0 a 20'); end if;
  if pr not between 0 and 1000000 then return jsonb_build_object('error', 'Precio por equipo de $0 a $1.000.000'); end if;
  insert into public.cfx_config (clave, valor) values ('equipos', jsonb_build_object('tope', p_tope, 'extra', p_extra, 'precio', pr, 'venta', ve))
  on conflict (clave) do update set valor = excluded.valor;
  begin perform public.cfx_anotar('equipos', 'tope ' || p_tope || ' + extra ' || p_extra || ' · $' || pr || ' por equipo' || case when ve then '' else ' (venta apagada)' end); exception when others then null; end;
  return public.cfx_equipos_conf_admin();
end $$;
-- ➕ Equipos extra a una cuenta por su correo (p_dias = 0 los quita). Queda como el módulo 'equipos' de su negocio.
create or replace function public.cfx_equipos_dar(p_email text, p_dias int) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare u uuid; n uuid;
begin
  perform public.super_check();
  select id into u from auth.users where lower(email) = lower(trim(coalesce(p_email, '')));
  if u is null then return jsonb_build_object('error', 'No hay una cuenta con ese correo en esta app'); end if;
  if coalesce(p_dias, -1) not between 0 and 3660 then return jsonb_build_object('error', 'De 0 a 3660 días'); end if;
  begin n := public.cfx_negocio_cuenta(u); exception when others then n := null; end;
  n := coalesce(n, u);
  if p_dias = 0 then delete from public.cfx_modulos_negocio where negocio = n and modulo = 'equipos';
  else insert into public.cfx_modulos_negocio as m (negocio, modulo, hasta, origen) values (n, 'equipos', now() + make_interval(days => p_dias), 'regalo')
       on conflict (negocio, modulo) do update set hasta = greatest(m.hasta, now()) + make_interval(days => p_dias), avisado = null; end if;
  begin perform public.cfx_anotar('equipos', case when p_dias = 0 then 'quitó extra a ' else 'dio ' || p_dias || ' días de extra a ' end || lower(trim(p_email))); exception when others then null; end;
  return public.cfx_equipos_conf_admin() || jsonb_build_object('ok', true);
end $$;

revoke all on function public.cfx_equipos_conf(), public.cfx_equipos_admin(), public.cfx_sesion_tope(uuid), public.cfx_equipo_cortar(uuid), public.cfx_equipos_limpiar(uuid),
  public.cfx_equipos_lista(uuid, uuid), public.cfx_equipo_sid(), public.cfx_equipos_sumar(uuid, int, int, text) from public, anon, authenticated;
revoke all on function public.cfx_equipo_registrar(text, text), public.cfx_equipos_mios(), public.cfx_equipo_cerrar(uuid), public.cfx_equipos_conf_admin(),
  public.cfx_equipos_guardar(int, int, int, boolean), public.cfx_equipos_dar(text, int), public.cfx_equipo_nombrar(uuid, text), public.cfx_equipos_venta() from public, anon;
grant execute on function public.cfx_equipo_registrar(text, text), public.cfx_equipos_mios(), public.cfx_equipo_cerrar(uuid), public.cfx_equipos_conf_admin(),
  public.cfx_equipos_guardar(int, int, int, boolean), public.cfx_equipos_dar(text, int), public.cfx_equipo_nombrar(uuid, text), public.cfx_equipos_venta() to authenticated;
do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'cfx-equipos';
  perform cron.schedule('cfx-equipos', '*/10 * * * *', 'select public.cfx_equipos_limpiar(null)');
exception when others then
  raise notice 'Limpieza de equipos no programada (%).', sqlerrm;
end $$;

-- ---------------------------------------------------------------------
-- G198 #20 💵 CAJA UNIVERSAL (módulo 'cierre_caja': Billetera, Despega, BiciTaller, Estaciona y Barbería; UI: nucleo/cierre.js = CFX_CIERRE).
--   🔓 Abrir caja (con cuánto efectivo partes) → se vende → 🔒 Cerrar caja (cuentas el efectivo: cuadra, sobra o falta) → 🔓 abrir otra vez.
--   Una sola caja abierta por negocio (índice parcial). Cuenta desde el último cierre (o desde las 00:00 de hoy si fue antes):
--   si olvidaste abrir, lo vendido en el día igual entra. Lo que se cierra queda en el historial (nada se borra).
--   Ganchos opcionales de la app (to_regprocedure):
--     cfx_caja_efectivo_app(negocio uuid, desde timestamptz, hasta timestamptz) jsonb → { ventas, abonos, gastos, otros, otros_gastos }
--        (efectivo que entró/salió en ese rango, calculado en la base). Sin gancho: lo manda la app (Despega: Caja guarda sus ventas
--        en el teléfono) o se escribe a mano.
--     cfx_caja_puede_app(negocio uuid) boolean → candado propio del módulo (sin gancho: cfx_modulo_de('cierre_caja')).
-- ---------------------------------------------------------------------
create table if not exists public.cfx_caja_turnos (
  id uuid primary key default gen_random_uuid(),
  negocio uuid not null,
  abierta timestamptz not null default now(),   -- cuándo se tocó 🔓 Abrir
  desde timestamptz not null default now(),     -- desde cuándo cuenta lo vendido (último cierre o 00:00 de hoy)
  abrio uuid,
  inicial int not null default 0 check (inicial between 0 and 99999999),
  cerrada timestamptz,
  cerro uuid,
  mov jsonb not null default '{}',
  esperado int,
  contado int check (contado is null or contado between 0 and 99999999),
  diferencia int,
  retiro int not null default 0 check (retiro between 0 and 99999999),
  nota text not null default '' check (char_length(nota) <= 200),
  legado text unique                            -- Billetera: 'cierre:<id>' de cierres_caja (G104), migrado sin perder nada
);
create unique index if not exists cfx_caja_turnos_abierta on public.cfx_caja_turnos (negocio) where cerrada is null;
create index if not exists cfx_caja_turnos_neg on public.cfx_caja_turnos (negocio, abierta desc);
alter table public.cfx_caja_turnos enable row level security;
revoke all on public.cfx_caja_turnos from anon, authenticated;

create or replace function public._cfx_caja_neg() returns uuid
language sql stable security definer set search_path = '' as $$ select public.cfx_negocio_cuenta(auth.uid()) $$;
create or replace function public.cfx_caja_puede(n uuid) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare r boolean;
begin
  if n is null then return false; end if;
  if to_regprocedure('public.cfx_caja_puede_app(uuid)') is not null then
    execute 'select public.cfx_caja_puede_app($1)' into r using n; return coalesce(r, false);
  end if;
  return public.cfx_modulo_de('cierre_caja', n);
end $$;
-- Montos de la pantalla: enteros de 0 a 99.999.999 (lo demás = 0).
create or replace function public._cfx_caja_int(v jsonb, k text) returns int
language sql immutable set search_path = '' as $$
  select case when jsonb_typeof(v -> k) = 'number' then greatest(0, least(99999999, round((v ->> k)::numeric)::int)) else 0 end
$$;
-- Efectivo del rango: el gancho de la app manda; sin gancho, lo que trae la pantalla (fuente 'app' o 'mano').
create or replace function public._cfx_caja_mov(n uuid, d timestamptz, h timestamptz, p jsonb) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare r jsonb;
begin
  if to_regprocedure('public.cfx_caja_efectivo_app(uuid, timestamptz, timestamptz)') is not null then
    execute 'select public.cfx_caja_efectivo_app($1, $2, $3)' into r using n, d, h;
    r := coalesce(r, '{}');
    return jsonb_build_object('fuente', 'base', 'ventas', public._cfx_caja_int(r, 'ventas'), 'abonos', public._cfx_caja_int(r, 'abonos'),
      'gastos', public._cfx_caja_int(r, 'gastos'), 'otros', public._cfx_caja_int(r, 'otros'), 'otros_gastos', public._cfx_caja_int(r, 'otros_gastos'));
  end if;
  p := case when jsonb_typeof(p) = 'object' then p else '{}' end;
  return jsonb_build_object('fuente', case when p ->> 'fuente' = 'app' then 'app' else 'mano' end, 'ventas', public._cfx_caja_int(p, 'ventas'),
    'abonos', public._cfx_caja_int(p, 'abonos'), 'gastos', public._cfx_caja_int(p, 'gastos'), 'otros', public._cfx_caja_int(p, 'otros'),
    'otros_gastos', public._cfx_caja_int(p, 'otros_gastos'));
end $$;
create or replace function public._cfx_caja_json(t public.cfx_caja_turnos) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('id', t.id, 'abierta', t.abierta, 'desde', t.desde, 'inicial', t.inicial, 'cerrada', t.cerrada, 'mov', t.mov,
    'esperado', t.esperado, 'contado', t.contado, 'diferencia', t.diferencia, 'retiro', t.retiro, 'nota', t.nota,
    'dia', (coalesce(t.cerrada, t.abierta) at time zone 'America/Santiago')::date, 'legado', t.legado is not null)
$$;
-- Desde cuándo cuenta una caja que se abre ahora: el último cierre o las 00:00 de hoy (lo que sea más tarde).
create or replace function public._cfx_caja_desde(n uuid) returns timestamptz
language sql stable security definer set search_path = '' as $$
  select greatest(((now() at time zone 'America/Santiago')::date)::timestamp at time zone 'America/Santiago',
    coalesce((select max(cerrada) from public.cfx_caja_turnos where negocio = n), '-infinity'::timestamptz))
$$;

-- Estado: { puede, auto (la base calcula el efectivo), abierta (con mov y esperado al momento), sugerido, historial[30] }.
-- p_mov = lo que la pantalla sabe del efectivo de la caja abierta (solo si la app no tiene gancho).
create or replace function public.cfx_caja_estado(p_mov jsonb default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n uuid := public._cfx_caja_neg(); t public.cfx_caja_turnos; m jsonb; ult public.cfx_caja_turnos;
begin
  if n is null then return jsonb_build_object('ok', false, 'error', 'Inicia sesión con tu negocio'); end if;
  if not public.cfx_caja_puede(n) then return jsonb_build_object('ok', true, 'puede', false); end if;
  select * into t from public.cfx_caja_turnos where negocio = n and cerrada is null;
  select * into ult from public.cfx_caja_turnos where negocio = n and cerrada is not null order by cerrada desc limit 1;
  if t.id is not null then m := public._cfx_caja_mov(n, t.desde, now(), p_mov); end if;
  return jsonb_build_object('ok', true, 'puede', true,
    'auto', to_regprocedure('public.cfx_caja_efectivo_app(uuid, timestamptz, timestamptz)') is not null,
    'abierta', case when t.id is null then null else public._cfx_caja_json(t) || jsonb_build_object('mov', m,
      'esperado', t.inicial + (m ->> 'ventas')::int + (m ->> 'abonos')::int - (m ->> 'gastos')::int) end,
    'desde', case when t.id is null then public._cfx_caja_desde(n) end,
    'sugerido', coalesce(greatest(0, ult.contado - coalesce(ult.retiro, 0)), 0),
    'ultima', case when ult.id is null then null else public._cfx_caja_json(ult) end,
    'historial', coalesce((select jsonb_agg(public._cfx_caja_json(h) order by h.cerrada desc) from
      (select * from public.cfx_caja_turnos where negocio = n and cerrada is not null order by cerrada desc limit 30) h), '[]'));
end $$;

-- 🔓 Abrir caja. Si ya hay una abierta, la devuelve (no se abren dos).
create or replace function public.cfx_caja_abrir(p_inicial int, p_nota text default '') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n uuid := public._cfx_caja_neg(); t public.cfx_caja_turnos;
begin
  if n is null then return jsonb_build_object('ok', false, 'error', 'Inicia sesión con tu negocio'); end if;
  if not public.cfx_caja_puede(n) then return jsonb_build_object('ok', false, 'error', 'El módulo 💵 Caja no está activo'); end if;
  if coalesce(p_inicial, -1) not between 0 and 99999999 then return jsonb_build_object('ok', false, 'error', 'Escribe con cuánto efectivo partes (0 si nada)'); end if;
  select * into t from public.cfx_caja_turnos where negocio = n and cerrada is null;
  if t.id is not null then return jsonb_build_object('ok', true, 'ya', true, 'turno', public._cfx_caja_json(t)); end if;
  begin
    insert into public.cfx_caja_turnos (negocio, desde, abrio, inicial, nota)
    values (n, public._cfx_caja_desde(n), auth.uid(), p_inicial, left(coalesce(p_nota, ''), 200)) returning * into t;
  exception when unique_violation then
    select * into t from public.cfx_caja_turnos where negocio = n and cerrada is null;
    return jsonb_build_object('ok', true, 'ya', true, 'turno', public._cfx_caja_json(t));
  end;
  return jsonb_build_object('ok', true, 'turno', public._cfx_caja_json(t));
end $$;

-- 🔒 Cerrar caja: el esperado lo calcula la base (gancho) o sale de p_mov; queda la diferencia. Después se puede abrir otra.
create or replace function public.cfx_caja_cerrar(p_contado int, p_retiro int default 0, p_nota text default '', p_mov jsonb default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n uuid := public._cfx_caja_neg(); t public.cfx_caja_turnos; m jsonb; esp int; d uuid;
begin
  if n is null then return jsonb_build_object('ok', false, 'error', 'Inicia sesión con tu negocio'); end if;
  if not public.cfx_caja_puede(n) then return jsonb_build_object('ok', false, 'error', 'El módulo 💵 Caja no está activo'); end if;
  if coalesce(p_contado, -1) not between 0 and 99999999 then return jsonb_build_object('ok', false, 'error', 'Escribe cuánto efectivo contaste'); end if;
  if coalesce(p_retiro, 0) not between 0 and p_contado then return jsonb_build_object('ok', false, 'error', 'Lo que sacaste no puede ser más que lo que contaste'); end if;
  select * into t from public.cfx_caja_turnos where negocio = n and cerrada is null for update;
  if t.id is null then return jsonb_build_object('ok', false, 'error', 'La caja ya está cerrada: ábrela para empezar otra'); end if;
  m := public._cfx_caja_mov(n, t.desde, now(), p_mov);
  esp := t.inicial + (m ->> 'ventas')::int + (m ->> 'abonos')::int - (m ->> 'gastos')::int;
  update public.cfx_caja_turnos set cerrada = now(), cerro = auth.uid(), mov = m, esperado = esp, contado = p_contado,
    diferencia = p_contado - esp, retiro = coalesce(p_retiro, 0), nota = left(coalesce(nullif(trim(coalesce(p_nota, '')), ''), t.nota), 200)
  where id = t.id returning * into t;
  d := public.cfx_negocio_dueno(n);
  if t.diferencia <> 0 and d is distinct from auth.uid() and to_regprocedure('public.cfx_avisar(uuid, text, text)') is not null then
    begin
      execute 'select public.cfx_avisar($1, $2, $3)' using d, '💵 Cierre de caja con diferencia',
        case when t.diferencia > 0 then 'Sobran $' else 'Faltan $' end || to_char(abs(t.diferencia), 'FM999G999G999');
    exception when others then null; end;
  end if;
  return jsonb_build_object('ok', true, 'turno', public._cfx_caja_json(t));
end $$;

-- ↩️ Reabrir la última caja cerrada (te equivocaste al contar): solo si no hay otra abierta y se cerró hace menos de 24 horas.
create or replace function public.cfx_caja_reabrir() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n uuid := public._cfx_caja_neg(); t public.cfx_caja_turnos;
begin
  if n is null or not public.cfx_caja_puede(n) then return jsonb_build_object('ok', false, 'error', 'El módulo 💵 Caja no está activo'); end if;
  if exists (select 1 from public.cfx_caja_turnos where negocio = n and cerrada is null) then return jsonb_build_object('ok', false, 'error', 'Ya hay una caja abierta'); end if;
  select * into t from public.cfx_caja_turnos where negocio = n and cerrada is not null and legado is null order by cerrada desc limit 1 for update;
  if t.id is null or t.cerrada < now() - interval '24 hours' then return jsonb_build_object('ok', false, 'error', 'Solo se puede reabrir la última, el mismo día'); end if;
  update public.cfx_caja_turnos set cerrada = null, cerro = null, esperado = null, contado = null, diferencia = null, retiro = 0 where id = t.id returning * into t;
  return jsonb_build_object('ok', true, 'turno', public._cfx_caja_json(t));
end $$;
revoke all on function public._cfx_caja_neg(), public.cfx_caja_puede(uuid), public._cfx_caja_mov(uuid, timestamptz, timestamptz, jsonb),
  public._cfx_caja_json(public.cfx_caja_turnos), public._cfx_caja_desde(uuid), public._cfx_caja_int(jsonb, text) from public, anon, authenticated;
revoke all on function public.cfx_caja_estado(jsonb), public.cfx_caja_abrir(int, text), public.cfx_caja_cerrar(int, int, text, jsonb), public.cfx_caja_reabrir() from public, anon;
grant execute on function public.cfx_caja_estado(jsonb), public.cfx_caja_abrir(int, text), public.cfx_caja_cerrar(int, int, text, jsonb), public.cfx_caja_reabrir() to authenticated;

-- ---------------------------------------------------------------------
-- G199 📴 APPS SIN INTERNET · lado servidor de CFX_COLA (nucleo/cola.js). Igual en las 6 bases.
--   Lo anotado sin red se sube después y puede llegar 2 veces (se cortó la señal justo después de enviar, 2 pestañas…).
--   Cada escritura de la bandeja lleva op_id (uuid): cfx_ops guarda qué op_id ya se hizo y su resultado → el 2.º envío
--   devuelve el MISMO resultado sin volver a hacerlo (nunca duplica).
--   ▶ cfx_op(p_op_id, p_rpc, p_args): despachador único. Llama a public.<p_rpc>(p_args) COMO el usuario (security invoker:
--     mismos permisos y validaciones que llamarla directo) y anota el resultado en la misma transacción.
--     Así NINGUNA RPC de las apps cambia de firma: las apps viejas siguen igual y toda RPC queda idempotente vía la cola.
--     · Si la RPC falla (raise) → se deshace todo, incluido el op_id: el reintento vuelve a intentarlo.
--     · Si devuelve {error: …} (rechazo suave) → no se guarda el op_id: el reintento vuelve a intentarlo.
--     · Dos envíos simultáneos del mismo op_id: el 2.º espera al 1.º (llave primaria) y devuelve su resultado.
--   ▶ Para una RPC que prefiera recibir p_op_id ella misma: cfx_op_hecha(op_id) / cfx_op_guardar(op_id, rpc, resultado).
--   Se borran solos a los 45 días (la bandeja reintenta mucho antes).
-- ---------------------------------------------------------------------
create table if not exists public.cfx_ops (
  op_id uuid primary key,
  uid uuid,
  rpc text not null default '',
  resultado jsonb,
  creado timestamptz not null default now()
);
create index if not exists cfx_ops_creado on public.cfx_ops (creado);
alter table public.cfx_ops enable row level security;  -- sin policies: solo por las funciones de abajo
revoke all on public.cfx_ops from anon, authenticated;

-- Reserva el op_id. null = es nuevo (seguir) · jsonb {hecho: true, resultado} = ya se hizo (no repetir).
create or replace function public.cfx_op_tomar(p_op_id uuid, p_rpc text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.cfx_ops; n int;
begin
  if p_op_id is null then return null; end if;
  insert into public.cfx_ops (op_id, uid, rpc) values (p_op_id, auth.uid(), left(coalesce(p_rpc, ''), 80))
    on conflict (op_id) do nothing;
  get diagnostics n = row_count;
  if n = 1 then
    if random() < 0.01 then delete from public.cfx_ops where creado < now() - interval '45 days'; end if;
    return null;
  end if;
  select * into r from public.cfx_ops where op_id = p_op_id;
  -- Otro usuario no puede leer el resultado ajeno adivinando un op_id
  if r.uid is distinct from auth.uid() then return jsonb_build_object('hecho', true, 'resultado', jsonb_build_object('error', 'Operación repetida')); end if;
  return jsonb_build_object('hecho', true, 'resultado', r.resultado);
end $$;

create or replace function public.cfx_op_guardar(p_op_id uuid, p_rpc text, p_resultado jsonb)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_op_id is null then return; end if;
  -- {error} = rechazo suave: se suelta el op_id para que el reintento vuelva a probar
  if jsonb_typeof(p_resultado) = 'object' and p_resultado ? 'error' and p_resultado->>'error' is not null then
    delete from public.cfx_ops where op_id = p_op_id and uid is not distinct from auth.uid();
    return;
  end if;
  insert into public.cfx_ops (op_id, uid, rpc, resultado) values (p_op_id, auth.uid(), left(coalesce(p_rpc, ''), 80), p_resultado)
    on conflict (op_id) do update set resultado = excluded.resultado where public.cfx_ops.uid is not distinct from auth.uid();
end $$;

-- ¿Ya se hizo? (para RPC que reciben p_op_id directo): devuelve el resultado guardado o null.
create or replace function public.cfx_op_hecha(p_op_id uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select case when o.resultado is null then 'null'::jsonb else o.resultado end
    from public.cfx_ops o where o.op_id = p_op_id and o.uid is not distinct from auth.uid()
$$;

drop function if exists public.cfx_op(uuid, text, jsonb);
create function public.cfx_op(p_op_id uuid, p_rpc text, p_args jsonb default '{}')
returns jsonb language plpgsql security invoker set search_path = public as $$
declare
  ya jsonb; f record; partes text[] := '{}'; k text; t text; i int; sqlx text; res jsonb;
  claves text[];
begin
  if auth.uid() is null then return jsonb_build_object('error', 'Inicia sesión de nuevo'); end if;
  if p_rpc is null or p_rpc !~ '^[a-z_][a-z0-9_]{0,62}$' or p_rpc ~ '^(cfx_op|cfx_op_)' then
    raise exception 'cfx_op: RPC no válida (%)', coalesce(p_rpc, 'null') using errcode = 'P0001';
  end if;
  p_args := coalesce(p_args, '{}'::jsonb);
  if jsonb_typeof(p_args) <> 'object' then raise exception 'cfx_op: p_args debe ser un objeto' using errcode = '22023'; end if;
  select coalesce(array_agg(x), '{}') into claves from jsonb_object_keys(p_args) x;

  -- La función: public.<p_rpc> cuyos parámetros (con nombre) cubren las claves y que tiene todo lo obligatorio
  -- (mismo criterio que PostgREST; entre varias, la de menos parámetros).
  select p.oid, p.proretset, p.prorettype, p.proargtypes, p.pronargs, ent.nombres
    into f
    from pg_proc p join pg_namespace s on s.oid = p.pronamespace
    cross join lateral (
      select array_agg(u.n order by u.o) as nombres   -- solo los de entrada, en el orden de proargtypes
        from unnest(coalesce(p.proargnames, '{}'), coalesce(p.proargmodes::text[], array_fill('i'::text, array[cardinality(coalesce(p.proargnames, '{}'))])))
             with ordinality u(n, m, o)
       where u.m in ('i', 'b', 'v')) ent
   where s.nspname = 'public' and p.proname = p_rpc and p.prokind = 'f' and (p.proargnames is not null or p.pronargs = 0)
     and claves <@ coalesce(ent.nombres, '{}')
     and not exists (select 1 from generate_series(1, p.pronargs - p.pronargdefaults) g
                      where not (ent.nombres[g] = any (claves)))
   order by p.pronargs limit 1;
  if f.oid is null then
    raise exception 'cfx_op: no existe public.%(%)', p_rpc, array_to_string(claves, ', ') using errcode = 'P0001';
  end if;

  ya := public.cfx_op_tomar(p_op_id, p_rpc);
  if ya is not null then return ya->'resultado'; end if;

  for i in 1 .. f.pronargs loop
    k := f.nombres[i];
    continue when k is null;
    continue when not (k = any (claves));
    t := format_type(f.proargtypes[i - 1], null);
    if t in ('jsonb', 'json') then
      partes := partes || format('%I => ($1->%L)::%s', k, k, t);
    elsif t like '%[]' then
      partes := partes || format('%I => (case when jsonb_typeof($1->%L) = ''array'' then array(select jsonb_array_elements_text($1->%L)) end)::%s', k, k, k, t);
    else
      partes := partes || format('%I => ($1->>%L)::%s', k, k, t);
    end if;
  end loop;

  sqlx := format('public.%I(%s)', p_rpc, array_to_string(partes, ', '));
  if f.prorettype = 'void'::regtype then
    execute 'select ' || sqlx || '::text' using p_args;  -- void: igual que PostgREST (null)
    res := 'null'::jsonb;
  elsif f.proretset then
    execute format('select coalesce(jsonb_agg(to_jsonb(x)), ''[]'') from %s x', sqlx) into res using p_args;
  else
    execute format('select to_jsonb(x) from %s x', sqlx) into res using p_args;
  end if;

  perform public.cfx_op_guardar(p_op_id, p_rpc, coalesce(res, 'null'::jsonb));
  return res;
end $$;

revoke all on function public.cfx_op_tomar(uuid, text) from public, anon;
revoke all on function public.cfx_op_guardar(uuid, text, jsonb) from public, anon;
revoke all on function public.cfx_op_hecha(uuid) from public, anon;
revoke all on function public.cfx_op(uuid, text, jsonb) from public, anon;
grant execute on function public.cfx_op_tomar(uuid, text) to authenticated;
grant execute on function public.cfx_op_guardar(uuid, text, jsonb) to authenticated;
grant execute on function public.cfx_op_hecha(uuid) to authenticated;
grant execute on function public.cfx_op(uuid, text, jsonb) to authenticated;
-- ---------------------------------------------------------------------
-- G205 a 🧮 LINK PARA EL CONTADOR (módulo 'contador'; motor de Billetera G94 llevado al núcleo · UI: nucleo/contador.js = CFX_CONTADOR).
--   El dueño crea un link de solo lectura (…/contador/?t=<token>) y se lo manda a su contador: ve ventas, gastos y cobros de cada mes
--   y baja la planilla para Excel. Sin cuenta y sin nombres de clientes.
--   Gancho de la app (to_regprocedure, obligatorio para mostrar datos):
--     cfx_contador_app(negocio uuid, mes date) jsonb → { negocio: 'nombre',
--        caja:   [{ tipo: 'ingreso'|'gasto', categoria, total, n }],          (resumen del mes)
--        cobros: [{ t: 'Fiado del mes', v: 12000 }, …],                       (líneas extra: fiado, abonos, por cobrar…)
--        filas:  [{ fecha 'AAAA-MM-DD', tipo, categoria, descripcion, medio, monto }] }  (planilla, máx. 3000)
--   Sin gancho: el link abre pero dice que esta app aún no tiene datos para el contador.
--   Billetera (G94) guardaba el token en negocios.contador_token: su instalar.sql lo copia aquí (re-ejecutable) y sus funciones viejas
--   contador_link / contador_ver quedan como atajos a estas, así los links ya mandados siguen abriendo.
-- ---------------------------------------------------------------------
create table if not exists public.cfx_contador (
  negocio uuid primary key,
  token text not null unique check (token ~ '^[A-Za-z0-9_=-]{20,40}$'),
  creado timestamptz not null default now()
);
alter table public.cfx_contador enable row level security;
revoke all on public.cfx_contador from anon, authenticated;

-- El negocio de quien llama, solo si es el dueño (null si no).
create or replace function public._cfx_contador_mio() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare n uuid := public.cfx_negocio_cuenta(auth.uid());
begin
  if auth.uid() is null or n is null then return null; end if;
  if public.cfx_negocio_dueno(n) is distinct from auth.uid() then return null; end if;
  return n;
end $$;

-- Dueño: el link actual (null = apagado). Para pintar la pantalla 🧮.
create or replace function public.cfx_contador_estado() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare n uuid := public._cfx_contador_mio();
begin
  if n is null then return jsonb_build_object('dueno', false); end if;
  return jsonb_build_object('dueno', true, 'activo', public.cfx_modulo_de('contador', n),
    'token', (select c.token from public.cfx_contador c where c.negocio = n),
    'datos', to_regprocedure('public.cfx_contador_app(uuid, date)') is not null);
end $$;

-- Dueño: crear (o devolver el mismo) link · p_on=false lo apaga (el link viejo deja de abrir).
create or replace function public.cfx_contador_link(p_on boolean) returns text
language plpgsql security definer set search_path = '' as $$
declare n uuid := public._cfx_contador_mio(); t text;
begin
  if n is null then raise exception 'Solo el dueño'; end if;
  if not public.cfx_modulo_de('contador', n) then raise exception 'Activa el módulo 🧮 Link para el contador'; end if;
  if not coalesce(p_on, false) then delete from public.cfx_contador where negocio = n; return null; end if;
  select c.token into t from public.cfx_contador c where c.negocio = n;
  if t is null then
    t := replace(replace(replace(encode(extensions.gen_random_bytes(18), 'base64'), '/', '_'), '+', '-'), '=', '');
    insert into public.cfx_contador (negocio, token) values (n, t) on conflict (negocio) do nothing;
    select c.token into t from public.cfx_contador c where c.negocio = n;
  end if;
  return t;
end $$;

-- Público (contador, sin cuenta): el mes pedido ('AAAA-MM'; vacío = este mes).
create or replace function public.cfx_contador_ver(p_token text, p_mes text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare n uuid; d date; r jsonb;
begin
  if coalesce(p_token, '') !~ '^[A-Za-z0-9_=-]{20,40}$' then raise exception 'Link no válido'; end if;
  select c.negocio into n from public.cfx_contador c where c.token = p_token;
  if n is null or not public.cfx_modulo_de('contador', n) then raise exception 'Este link ya no está activo'; end if;
  d := case when coalesce(p_mes, '') ~ '^\d{4}-(0[1-9]|1[0-2])$' then (p_mes || '-01')::date
            else date_trunc('month', now() at time zone 'America/Santiago')::date end;
  if to_regprocedure('public.cfx_contador_app(uuid, date)') is null then
    return jsonb_build_object('negocio', '', 'mes', to_char(d, 'YYYY-MM'), 'caja', '[]'::jsonb, 'cobros', '[]'::jsonb, 'filas', '[]'::jsonb, 'sin_datos', true);
  end if;
  execute 'select public.cfx_contador_app($1, $2)' into r using n, d;
  r := coalesce(r, '{}');
  if r ->> 'error' is not null then raise exception '%', r ->> 'error'; end if;
  return jsonb_build_object('negocio', coalesce(r ->> 'negocio', ''), 'mes', to_char(d, 'YYYY-MM'),
    'caja', case when jsonb_typeof(r -> 'caja') = 'array' then r -> 'caja' else '[]'::jsonb end,
    'cobros', case when jsonb_typeof(r -> 'cobros') = 'array' then r -> 'cobros' else '[]'::jsonb end,
    'filas', case when jsonb_typeof(r -> 'filas') = 'array' then r -> 'filas' else '[]'::jsonb end);
end $$;

revoke all on function public._cfx_contador_mio(), public.cfx_contador_estado(), public.cfx_contador_link(boolean), public.cfx_contador_ver(text, text) from public, anon;
grant execute on function public.cfx_contador_estado(), public.cfx_contador_link(boolean) to authenticated;
grant execute on function public.cfx_contador_ver(text, text) to anon, authenticated;
do $$ begin
  if to_regprocedure('public.cfx_contador_app(uuid, date)') is not null then
    revoke all on function public.cfx_contador_app(uuid, date) from public, anon, authenticated;
  end if;
end $$;
-- ---------------------------------------------------------------------
-- G205 c ⭐ RESEÑAS EN GOOGLE (módulo 'resenas'; une Barbería G53 + BiciTaller G74c · UI: nucleo/resenas.js = CFX_RESENAS).
--   El dueño pega el link de Google (Maps → tu negocio → Pedir reseñas). Se puede guardar siempre (para no perderlo),
--   pero al cliente feliz (4-5 ★) solo se le muestra si el negocio tiene el módulo.
--   negocio = cfx_negocio_cuenta(cuenta) (la cuenta del dueño en todas las apps).
--   Gancho opcional de la app (to_regprocedure): cfx_resenas_app(negocio uuid) → text = el link viejo guardado en la tabla de la app
--   (Barbería: barberias.google_resenas · BiciTaller: talleres.google_resenas). Así los links de antes se siguen viendo aunque
--   la copia (insert … on conflict do nothing, en el instalar de cada app) no haya corrido. Una fila con link '' = el dueño lo borró.
-- ---------------------------------------------------------------------
create table if not exists public.cfx_resenas (
  negocio uuid primary key,
  link text not null default '' check (link = '' or (link ~ '^https://[^ <>"]+$' and length(link) <= 300)),
  actualizado timestamptz not null default now()
);
alter table public.cfx_resenas enable row level security;
revoke all on public.cfx_resenas from anon, authenticated;

-- El link guardado del negocio (sin mirar el módulo): el del núcleo y, si no hay fila, el viejo de la app.
create or replace function public._cfx_resenas_de(p_negocio uuid) returns text
language plpgsql stable security definer set search_path = '' as $$
declare l text;
begin
  if p_negocio is null then return null; end if;
  select r.link into l from public.cfx_resenas r where r.negocio = p_negocio;
  if found then return nullif(l, ''); end if;
  if to_regprocedure('public.cfx_resenas_app(uuid)') is not null then
    execute 'select public.cfx_resenas_app($1)' into l using p_negocio;
    if coalesce(l, '') ~ '^https://[^ <>"]+$' then return left(l, 300); end if;
  end if;
  return null;
end $$;

-- Público: el link para pedir la reseña (null si no hay o el módulo está apagado).
create or replace function public.cfx_resenas_link(p_negocio uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case when public.cfx_modulo_de('resenas', p_negocio) then public._cfx_resenas_de(p_negocio) end
$$;

-- Guardar (lo usan la pantalla del núcleo y las funciones viejas de cada app). '' o null = borrar.
create or replace function public._cfx_resenas_poner(p_negocio uuid, p_link text) returns text
language plpgsql security definer set search_path = '' as $$
declare l text := coalesce(nullif(trim(coalesce(p_link, '')), ''), '');
begin
  if p_negocio is null then return null; end if;
  if l <> '' and l !~ '^https://[^ <>"]+$' then raise exception 'El link de Google debe empezar con https://'; end if;
  l := left(l, 300);
  insert into public.cfx_resenas (negocio, link) values (p_negocio, l)
  on conflict (negocio) do update set link = excluded.link, actualizado = now();
  return nullif(l, '');
end $$;

-- Dueño: estado para pintar la pantalla ⭐.
create or replace function public.cfx_resenas_estado() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare n uuid := public.cfx_negocio_cuenta(auth.uid());
begin
  if auth.uid() is null or n is null or public.cfx_negocio_dueno(n) is distinct from auth.uid() then return jsonb_build_object('dueno', false); end if;
  return jsonb_build_object('dueno', true, 'activo', public.cfx_modulo_de('resenas', n), 'link', public._cfx_resenas_de(n));
end $$;

-- Dueño: guardar el link (se puede aunque el módulo esté apagado, para no perderlo).
create or replace function public.cfx_resenas_guardar(p_link text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n uuid := public.cfx_negocio_cuenta(auth.uid()); l text;
begin
  if auth.uid() is null or n is null or public.cfx_negocio_dueno(n) is distinct from auth.uid() then raise exception 'Solo el dueño'; end if;
  l := public._cfx_resenas_poner(n, p_link);
  return jsonb_build_object('ok', true, 'link', l);
end $$;

revoke all on function public._cfx_resenas_de(uuid), public._cfx_resenas_poner(uuid, text) from public, anon, authenticated;
revoke all on function public.cfx_resenas_link(uuid), public.cfx_resenas_estado(), public.cfx_resenas_guardar(text) from public, anon;
grant execute on function public.cfx_resenas_link(uuid) to anon, authenticated;
grant execute on function public.cfx_resenas_estado(), public.cfx_resenas_guardar(text) to authenticated;
do $$ begin
  if to_regprocedure('public.cfx_resenas_app(uuid)') is not null then
    revoke all on function public.cfx_resenas_app(uuid) from public, anon, authenticated;
  end if;
end $$;
-- ---------------------------------------------------------------------
-- G205 d 🎁 GIFT CARDS (módulo 'giftcards'; une Despega G96 + Barbería G53 · UI: nucleo/giftcards.js = CFX_GIFTCARDS).
--   El dueño vende una tarjeta con código (GCxxxxxxxx, vence en 1 año) y el equipo la canjea hasta agotar el saldo.
--   negocio = el "local" donde vale la tarjeta. Por defecto cfx_negocio_cuenta(cuenta); la app puede decir otro con ganchos
--   opcionales (to_regprocedure):
--     cfx_giftcards_yo_app() → jsonb {negocio uuid, dueno bool, staff bool}  (quién llama: dueño vende/anula, staff canjea)
--     cfx_giftcards_modulo_app(negocio uuid) → bool                          (si el local tiene el módulo; por defecto cfx_modulo_de)
--     cfx_giftcards_vendida_app(id uuid, medio text) → void                  (anotar la venta en la caja de la app)
--   Las tarjetas viejas de cada app (giftcards / bar_giftcards) se copian aquí con el MISMO id (insert … on conflict do nothing,
--   en el instalar de cada app). Las tablas viejas NO se borran.
-- ---------------------------------------------------------------------
create table if not exists public.cfx_giftcards (
  id          uuid primary key default gen_random_uuid(),
  negocio     uuid not null,
  codigo      text not null unique,
  monto       int not null check (monto between 1000 and 1000000),
  saldo       int not null check (saldo >= 0),
  para        text,
  de          text,
  medio       text,
  vence       date not null,
  anulada     boolean not null default false,
  creada_por  uuid,
  created_at  timestamptz not null default now()
);
create index if not exists cfx_giftcards_negocio_idx on public.cfx_giftcards (negocio, created_at desc);
alter table public.cfx_giftcards enable row level security;
revoke all on public.cfx_giftcards from anon, authenticated;
create table if not exists public.cfx_giftcard_usos (
  id          uuid primary key default gen_random_uuid(),
  giftcard    uuid not null references public.cfx_giftcards (id) on delete cascade,
  monto       int not null,
  donde       text not null default 'caja' check (donde in ('caja', 'pedido', 'devuelto', 'reserva')),
  ref         uuid,
  por         uuid,
  created_at  timestamptz not null default now()
);
create index if not exists cfx_giftcard_usos_idx on public.cfx_giftcard_usos (giftcard, created_at desc);
alter table public.cfx_giftcard_usos enable row level security;
revoke all on public.cfx_giftcard_usos from anon, authenticated;

create or replace function public._cfx_gc_cod(p text) returns text
language sql immutable set search_path = '' as $$ select upper(regexp_replace(coalesce(p, ''), '[^A-Za-z0-9]', '', 'g')) $$;
create or replace function public._cfx_gc_hoy() returns date
language sql stable set search_path = '' as $$ select (now() at time zone 'America/Santiago')::date $$;

-- ¿El local tiene el módulo?
create or replace function public._cfx_gc_modulo(p_negocio uuid) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare r boolean;
begin
  if p_negocio is null then return false; end if;
  if to_regprocedure('public.cfx_giftcards_modulo_app(uuid)') is not null then
    execute 'select public.cfx_giftcards_modulo_app($1)' into r using p_negocio; return coalesce(r, false);
  end if;
  return public.cfx_modulo_de('giftcards', p_negocio);
end $$;

-- Quién llama: {negocio, dueno, staff, modulo} ({} = nadie).
create or replace function public._cfx_gc_yo() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare r jsonb; n uuid;
begin
  if auth.uid() is null then return '{}'; end if;
  if to_regprocedure('public.cfx_giftcards_yo_app()') is not null then
    execute 'select public.cfx_giftcards_yo_app()' into r;
  else
    n := public.cfx_negocio_cuenta(auth.uid());
    if n is not null then r := jsonb_build_object('negocio', n, 'dueno', public.cfx_negocio_dueno(n) = auth.uid(), 'staff', true); end if;
  end if;
  if r is null or r ->> 'negocio' is null then return '{}'; end if;
  return r || jsonb_build_object('modulo', public._cfx_gc_modulo((r ->> 'negocio')::uuid));
end $$;

create or replace function public.cfx_giftcard_json(g public.cfx_giftcards) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('id', g.id, 'codigo', g.codigo, 'monto', g.monto, 'saldo', g.saldo, 'para', g.para, 'de', g.de, 'medio', g.medio,
    'vence', g.vence, 'anulada', g.anulada, 'vigente', not g.anulada and g.saldo > 0 and g.vence >= public._cfx_gc_hoy(), 'created_at', g.created_at)
$$;

-- Dueño: vender una gift card (entra a la caja de la app si la app tiene el gancho).
create or replace function public.cfx_giftcard_crear(p_monto int, p_para text default null, p_de text default null, p_medio text default 'efectivo') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare y jsonb := public._cfx_gc_yo(); n uuid; g public.cfx_giftcards; c text;
begin
  if not coalesce((y ->> 'dueno')::boolean, false) then raise exception 'Solo el dueño vende gift cards'; end if;
  if not (y ->> 'modulo')::boolean then raise exception '🎁 Gift cards es un módulo 🧩: actívalo en Más → Módulos'; end if;
  n := (y ->> 'negocio')::uuid;
  if coalesce(p_monto, 0) not between 1000 and 1000000 then raise exception 'Monto entre $1.000 y $1.000.000'; end if;
  if (select count(*) from public.cfx_giftcards where negocio = n and created_at > now() - interval '1 day') >= 50 then raise exception 'Máximo 50 gift cards por día'; end if;
  loop
    c := 'GC' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
    exit when not exists (select 1 from public.cfx_giftcards where codigo = c);
  end loop;
  insert into public.cfx_giftcards (negocio, codigo, monto, saldo, para, de, medio, vence, creada_por)
  values (n, c, p_monto, p_monto, left(nullif(trim(p_para), ''), 60), left(nullif(trim(p_de), ''), 60),
          case when p_medio in ('efectivo', 'tarjeta', 'transferencia') then p_medio else 'efectivo' end,
          public._cfx_gc_hoy() + 365, auth.uid()) returning * into g;
  if to_regprocedure('public.cfx_giftcards_vendida_app(uuid,text)') is not null then
    execute 'select public.cfx_giftcards_vendida_app($1, $2)' using g.id, g.medio;
  end if;
  return public.cfx_giftcard_json(g);
end $$;

-- Dueño: las últimas 100, lo vendido este mes y el saldo vigente por canjear.
create or replace function public.cfx_giftcard_lista() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare y jsonb := public._cfx_gc_yo(); n uuid;
begin
  if not coalesce((y ->> 'dueno')::boolean, false) then raise exception 'Solo el dueño'; end if;
  n := (y ->> 'negocio')::uuid;
  return jsonb_build_object('activo', (y ->> 'modulo')::boolean,
    'lista', (select coalesce(jsonb_agg(public.cfx_giftcard_json(g) order by g.created_at desc), '[]') from
      (select * from public.cfx_giftcards where negocio = n order by created_at desc limit 100) g),
    'vendido_mes', (select coalesce(sum(monto), 0) from public.cfx_giftcards where negocio = n and not anulada and created_at >= date_trunc('month', now())),
    'saldo', (select coalesce(sum(saldo), 0) from public.cfx_giftcards where negocio = n and not anulada and vence >= public._cfx_gc_hoy()));
end $$;

-- Equipo: ver una tarjeta por su código.
create or replace function public.cfx_giftcard_buscar(p_codigo text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare y jsonb := public._cfx_gc_yo(); g public.cfx_giftcards;
begin
  if not coalesce((y ->> 'staff')::boolean, false) then raise exception 'Sin permiso'; end if;
  select * into g from public.cfx_giftcards where negocio = (y ->> 'negocio')::uuid and codigo = public._cfx_gc_cod(p_codigo);
  if g.id is null then raise exception 'No existe una gift card con ese código'; end if;
  return public.cfx_giftcard_json(g);
end $$;

-- Equipo: canjear (descuenta del saldo).
create or replace function public.cfx_giftcard_canjear(p_codigo text, p_monto int) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare y jsonb := public._cfx_gc_yo(); g public.cfx_giftcards;
begin
  if not coalesce((y ->> 'staff')::boolean, false) then raise exception 'Sin permiso'; end if;
  if not (y ->> 'modulo')::boolean then raise exception '🎁 Gift cards es un módulo 🧩: actívalo en Más → Módulos'; end if;
  select * into g from public.cfx_giftcards where negocio = (y ->> 'negocio')::uuid and codigo = public._cfx_gc_cod(p_codigo) for update;
  if g.id is null then raise exception 'No existe una gift card con ese código'; end if;
  if g.anulada then raise exception 'Esta gift card está anulada'; end if;
  if g.vence < public._cfx_gc_hoy() then raise exception 'Esta gift card venció el %', to_char(g.vence, 'DD/MM/YYYY'); end if;
  if coalesce(p_monto, 0) <= 0 then raise exception 'Escribe cuánto se descuenta'; end if;
  if p_monto > g.saldo then raise exception 'Le queda $% de saldo', replace(to_char(g.saldo, 'FM999,999,999'), ',', '.'); end if;
  update public.cfx_giftcards set saldo = saldo - p_monto where id = g.id returning * into g;
  insert into public.cfx_giftcard_usos (giftcard, monto, donde, por) values (g.id, p_monto, 'caja', auth.uid());
  return public.cfx_giftcard_json(g);
end $$;

-- Dueño: anular.
create or replace function public.cfx_giftcard_anular(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare y jsonb := public._cfx_gc_yo();
begin
  if not coalesce((y ->> 'dueno')::boolean, false) then raise exception 'Solo el dueño'; end if;
  update public.cfx_giftcards set anulada = true where id = p_id and negocio = (y ->> 'negocio')::uuid;
  if not found then raise exception 'Gift card no encontrada'; end if;
end $$;

-- Interno (pedidos/reservas de la app): tarjeta vigente de ese local o null.
create or replace function public.cfx_giftcard_valida(p_negocio uuid, p_codigo text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select public.cfx_giftcard_json(g) from public.cfx_giftcards g
  where g.negocio = p_negocio and g.codigo = public._cfx_gc_cod(p_codigo) and not g.anulada and g.saldo > 0 and g.vence >= public._cfx_gc_hoy()
    and public._cfx_gc_modulo(p_negocio)
$$;
-- Interno: usar hasta p_monto (devuelve lo usado).
create or replace function public._cfx_giftcard_usar(p_negocio uuid, p_codigo text, p_monto int, p_ref uuid, p_donde text default 'pedido') returns int
language plpgsql security definer set search_path = '' as $$
declare g public.cfx_giftcards; m int;
begin
  select * into g from public.cfx_giftcards where negocio = p_negocio and codigo = public._cfx_gc_cod(p_codigo) and not anulada for update;
  if g.id is null or coalesce(p_monto, 0) <= 0 then return 0; end if;
  m := least(g.saldo, p_monto);
  if m <= 0 then return 0; end if;
  update public.cfx_giftcards set saldo = saldo - m where id = g.id;
  insert into public.cfx_giftcard_usos (giftcard, monto, donde, ref, por) values (g.id, m, coalesce(p_donde, 'pedido'), p_ref, auth.uid());
  return m;
end $$;
-- Interno: el pedido se canceló → el saldo vuelve.
create or replace function public._cfx_giftcard_devolver(p_negocio uuid, p_codigo text, p_monto int, p_ref uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare g uuid;
begin
  if coalesce(p_monto, 0) <= 0 then return; end if;
  select id into g from public.cfx_giftcards where negocio = p_negocio and codigo = public._cfx_gc_cod(p_codigo);
  if g is null then return; end if;
  update public.cfx_giftcards set saldo = saldo + p_monto where id = g;
  insert into public.cfx_giftcard_usos (giftcard, monto, donde, ref) values (g, -p_monto, 'devuelto', p_ref);
end $$;

revoke all on function public._cfx_gc_cod(text), public._cfx_gc_hoy(), public._cfx_gc_modulo(uuid), public._cfx_gc_yo(), public.cfx_giftcard_json(public.cfx_giftcards),
  public.cfx_giftcard_valida(uuid, text), public._cfx_giftcard_usar(uuid, text, int, uuid, text), public._cfx_giftcard_devolver(uuid, text, int, uuid) from public, anon, authenticated;
revoke all on function public.cfx_giftcard_crear(int, text, text, text), public.cfx_giftcard_lista(), public.cfx_giftcard_buscar(text),
  public.cfx_giftcard_canjear(text, int), public.cfx_giftcard_anular(uuid) from public, anon;
grant execute on function public.cfx_giftcard_crear(int, text, text, text), public.cfx_giftcard_lista(), public.cfx_giftcard_buscar(text),
  public.cfx_giftcard_canjear(text, int), public.cfx_giftcard_anular(uuid) to authenticated;
do $$ begin
  if to_regprocedure('public.cfx_giftcards_yo_app()') is not null then revoke all on function public.cfx_giftcards_yo_app() from public, anon, authenticated; end if;
  if to_regprocedure('public.cfx_giftcards_modulo_app(uuid)') is not null then revoke all on function public.cfx_giftcards_modulo_app(uuid) from public, anon, authenticated; end if;
  if to_regprocedure('public.cfx_giftcards_vendida_app(uuid,text)') is not null then revoke all on function public.cfx_giftcards_vendida_app(uuid, text) from public, anon, authenticated; end if;
end $$;
-- <<< CFX núcleo

-- ---------- 4.31 · G33 🌐 Token de Cloudflare del dominio (se puede volver a correr) ----------
-- Se pega 1 vez en CM → Control → 🌐 Dominio. Queda en cfx_secretos (nadie lo lee desde la app; solo la función "servidor").
create or replace function public.cfx_cf_token_guardar(p_token text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare t text := trim(coalesce(p_token, ''));
begin
  perform public.super_check();
  if t = '' then delete from public.cfx_secretos where clave = 'cloudflare'; return false; end if;
  if t !~ '^[A-Za-z0-9_-]{30,80}$' then raise exception 'Ese no parece un token de Cloudflare (copia el que sale al crearlo)'; end if;
  insert into public.cfx_secretos (clave, valor) values ('cloudflare', t) on conflict (clave) do update set valor = excluded.valor, updated_at = now();
  return true;
end $$;
create or replace function public.cfx_cf_token_hay() returns boolean
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.super_check();
  return exists (select 1 from public.cfx_secretos where clave = 'cloudflare');
end $$;
revoke all on function public.cfx_cf_token_guardar(text), public.cfx_cf_token_hay() from public, anon;
grant execute on function public.cfx_cf_token_guardar(text), public.cfx_cf_token_hay() to authenticated;

-- La versión de la app ya no se libera al correr este archivo: se libera desde el panel (Actualizar la app → Liberar).

select 'Centro de Mando instalado v' || public.db_version() as resultado;
