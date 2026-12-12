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
