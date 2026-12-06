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
  perform <CHK>;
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
  perform <CHK>;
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
