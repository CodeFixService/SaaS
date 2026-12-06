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
  perform <CHK>;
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
  perform <CHK>;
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
  perform <CHK>;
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
  perform <CHK>;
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
  perform <CHK>;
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
  perform <CHK>;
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
  perform <CHK>;
  update public.cfx_modulos_ofertas set activo = false where id = p_id;  -- queda en el historial
  return public.cfx_modulos_cm();
end $$;
-- 🏷️ Cupones de módulos: {codigo, tipo pct|meses, valor, items, hasta, usos_max, segmento, nuevos_dias, emails, activo}.
create or replace function public.cfx_modulo_cupon_guardar(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare cod text := upper(trim(coalesce(p ->> 'codigo', ''))); t text := p ->> 'tipo'; val int; neg uuid[];
begin
  perform <CHK>;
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
  perform <CHK>;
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
  perform <CHK>;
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
