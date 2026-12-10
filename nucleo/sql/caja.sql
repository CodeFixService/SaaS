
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
