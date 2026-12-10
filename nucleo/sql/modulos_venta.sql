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
  perform <CHK>;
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
  perform <CHK>;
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
  perform <CHK>;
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
