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
