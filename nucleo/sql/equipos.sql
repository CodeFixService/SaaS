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
-- ¿Es administrador? (sin tope). <CHK> lanza error si no lo es.
create or replace function public.cfx_equipos_admin() returns boolean
language plpgsql stable security definer set search_path = '' as $$
begin
  perform <CHK>;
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
  perform <CHK>;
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
  perform <CHK>;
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
  perform <CHK>;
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
