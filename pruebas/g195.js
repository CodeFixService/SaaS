// G195 · 🧩 MÓDULOS COMERCIALES (modelo "derechos de uso"): registro de fichas, derechos con origen y fecha, historial, una sola regla de
// acceso, Premium de fábrica, precio por negocio (lanzamiento, oferta por segmento, cantidad, cupón), 📅 precio programado, 🤝 referidos,
// 🔁 gracia, 💔 baja con oferta, 🎁 lote y para siempre, 📊 métricas, 🔀 transición. + 🧭 migración de Barbería (lo pagado queda igual)
// + 📱 tienda (Incluidos · Tuyos · Disponibles) + 🛸 CM → Control → 🧩 Módulos. FALLA con lo viejo (no hay registro ni cfx_modulos_cm).
// Uso: node g195.js
const fs = require('fs');
const { abrir } = require('./h'); const { execSync } = require('./apps6'); const { crear } = require('./sim');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const ADM = 'juanjosuecastilloloyola@gmail.com';
const comoDe = (su) => async (email, expr, args) => (await su("select " + expr + " as r from (select set_config('request.jwt.claim.sub', (select id::text from auth.users where email = $1), true)) x", [email].concat(args || [])))[0].r;
const falla = async (pr) => { try { await pr; return ''; } catch (e) { return e.message; } };
const PSQL = 'psql -h /var/tmp/pgb -p 54329 -U postgres -v ON_ERROR_STOP=1 -q';
const SED = "sed -E 's/create extension if not exists (http|pg_cron|pg_net)[^;]*;/create schema if not exists extensions;/I'";
const dias = (h) => Math.round((new Date(h) - Date.now()) / 864e5);

async function migracionBarberia() {
  // Base con el instalar.sql de main (viejo) + un negocio con derechos → instalar el nuevo encima: todo queda igual.
  const DB = 'g195_bar';
  execSync(`${PSQL} -d postgres -c "drop database if exists ${DB} with (force)" -c "create database ${DB}" >/dev/null && ${PSQL} -d ${DB} -f ${__dirname}/stub.sql >/dev/null 2>&1`);
  execSync(`git -C /home/user/Barberia show origin/main:supabase/instalar.sql | ${SED} > /tmp/g195_viejo.sql && ${PSQL} -d ${DB} -f /tmp/g195_viejo.sql >/dev/null 2>&1`);
  const t = await abrir('/home/user/Barberia', DB, { sinBase: true }).catch(() => null);
  if (!t) { ok(false, 'abrir base vieja de Barbería'); return; }
  const su = t.sim.su, como = comoDe(su);
  try {
    await t.sim.crearUsuario(ADM, 'admin123').catch(() => {});
    await su("select public.preparar_invitacion((select id from auth.users where email = $1), 'dueno@b.cl', 'Dueño', 'owner', '+56911111111', 'Barbería Uno')", [ADM]).catch(() => {});
    const o = await t.sim.crearUsuario('dueno@b.cl', 'clave123').catch((e) => ({ e }));
    const n = (await su("select id from auth.users where email = 'dueno@b.cl'"))[0];
    if (!n) { ok(false, 'crear dueño en la base vieja: ' + (o.e && o.e.message)); return; }
    await su("update public.cfx_config set valor = valor || '{\"activo\": true, \"precios\": {\"espera\": 0, \"resenas\": 1500}}' where clave = 'modulos_venta'");
    await su("insert into public.cfx_config (clave, valor) values ('modulos', '{\"portafolio\": false}') on conflict (clave) do update set valor = excluded.valor");
    await su("insert into public.cfx_modulos_negocio (negocio, modulo, hasta, origen) values ($1, 'antifalta', '2027-03-01T12:00:00Z', 'pago'), ($1, 'giftcards', '2027-01-10T12:00:00Z', 'regalo'), ($1, 'membresia', now() + interval '5 days', 'prueba')", [n.id]);
    const antes = await su("select modulo, hasta, origen from public.cfx_modulos_negocio where negocio = $1 order by modulo", [n.id]);
    execSync(`${SED} /home/user/Barberia/supabase/instalar.sql > /tmp/g195_nuevo.sql && ${PSQL} -d ${DB} -f /tmp/g195_nuevo.sql >/dev/null 2>&1 && ${PSQL} -d ${DB} -f /tmp/g195_nuevo.sql >/dev/null 2>&1`);
    const desp = await su("select modulo, hasta, origen from public.cfx_modulos_negocio where negocio = $1 order by modulo", [n.id]);
    ok(JSON.stringify(antes) === JSON.stringify(desp), '🧭 Barbería: lo pagado, regalado y en prueba queda IGUAL (mismo "hasta") tras actualizar 2 veces');
    const R = await su("select clave, prendido, precio, premium, gratis_todos from public.cfx_modulos_registro order by orden");
    const r = (k) => R.find((x) => x.clave === k) || {};
    ok(R.length === 15 && r('recordatorios').premium && r('sellos').premium && r('campanas').premium && !r('espera').premium, '⭐ Barbería: 15 fichas; Premium de fábrica = ⏰ recordatorios · 🎟️ sellos · 📣 campañas');
    ok(r('espera').gratis_todos && r('espera').precio === null, '🎁 precio 0 de antes → "gratis para todos" (nunca precio 0)');
    ok(r('resenas').precio === 1500 && !r('portafolio').prendido && r('antifalta').prendido, '💲 precio propio y prendido/apagado de antes se conservan');
    // Premium de Barbería: el servidor lo da (antes cfx_modulo_de no miraba el plan)
    await su("update public.profiles set plan = 'premium', premium_until = now() + interval '30 days' where email = 'dueno@b.cl'");
    ok(await como('dueno@b.cl', "public.cfx_modulo_de('recordatorios', $2)", [n.id]) === true, '⭐ Barbería Premium: el servidor deja usar ⏰ recordatorios (regla única)');
    const T = await como('dueno@b.cl', 'public.cfx_modulos_tienda()');
    ok((T.modulos.find((x) => x.clave === 'sellos') || {}).grupo === 'incluido' && (T.modulos.find((x) => x.clave === 'antifalta') || {}).grupo === 'tuyo', '🧩 tienda: sellos en ✅ Incluidos, anti-falta en 🧩 Tuyos');
  } catch (e) { ok(false, 'migración Barbería: ' + e.message); } finally { await t.cerrar(); }
}

(async () => {
  await migracionBarberia();
  execSync(__dirname + '/base.sh /home/user/Aplicaciones g195_apl', { stdio: 'ignore' });
  const t = await abrir('/home/user/Aplicaciones', 'g195_apl'); const su = t.sim.su, como = comoDe(su);
  try {
    const a = await t.sim.crearUsuario('ana@x.cl', 'clave123', { tipo: 'negocio', empresa: 'Tienda Ana' });
    const b = await t.sim.crearUsuario('beto@x.cl', 'clave123', { tipo: 'negocio', empresa: 'Tienda Beto' });
    await t.sim.crearUsuario('caro@x.cl', 'clave123', { tipo: 'negocio', empresa: 'Tienda Caro' });
    await t.sim.crearUsuario(ADM, 'admin123', {}).catch(() => {});
    await su("update public.profiles set role = 'admin' where email = $1", [ADM]).catch(() => {});
    await su('update public.profiles set terms_at = now()');
    await su("update public.profiles set plan = 'pro', pro_until = now() + interval '30 days' where email = 'beto@x.cl'");
    const adm = (expr, args) => como(ADM, expr, args);
    // 1) Registro
    const R = await su("select clave, prendido, premium from public.cfx_modulos_registro order by orden");
    ok(R.length === 22 && R.every((x) => x.prendido), '📋 Despega: 22 fichas (G198: + 💵 caja) en el registro, prendidas como antes');
    ok(R.filter((x) => x.premium).map((x) => x.clave).sort().join() === 'cupones,equipo,estadisticas', '⭐ Premium de fábrica: 📈 estadísticas · 🏷️ cupones · 🧑‍🍳 equipo');
    // 1 b) 🆕 módulo nuevo: trae su ficha y se registra solo → APAGADO, de pago, precio general; aparece en el CM
    await su("update public.cfx_config set valor = jsonb_set(valor, '{desde}', to_jsonb(now() - interval '1 hour')) where clave = 'modulos_registro'");
    await su(`select public.cfx_modulo_registrar('{"clave": "nuevo_mod", "nombre": "🧪 Módulo nuevo", "detalle": "De prueba"}')`);
    await su(`select public.cfx_modulo_registrar('{"clave": "nuevo_mod", "nombre": "otro nombre"}')`);
    const nm = (await su("select prendido, precio, nombre from public.cfx_modulos_registro where clave = 'nuevo_mod'"))[0];
    ok(nm && !nm.prendido && nm.precio === null && nm.nombre === '🧪 Módulo nuevo', '🆕 módulo nuevo: llega APAGADO, precio general, y no se pisa al re-registrar');
    const cm0 = await adm('public.cfx_modulos_cm()');
    ok(cm0.fichas.some((x) => x.clave === 'nuevo_mod' && x.nuevo), '🆕 aparece al tiro en el CM (✨ nuevo)');
    await su("delete from public.cfx_modulos_registro where clave = 'nuevo_mod'");
    // 2) Venta apagada = como hoy; prendida = de pago
    ok(await como('ana@x.cl', "public.cfx_modulo_mio('chat')") === true, '🔌 venta apagada: todo como antes (chat sirve a todos)');
    await su("update public.cfx_config set valor = valor || '{\"activo\": true, \"precio\": 1000, \"descuento_premium\": 20}' where clave = 'modulos_venta'");
    ok(await como('ana@x.cl', "public.cfx_modulo_mio('chat')") === false, '💰 venta prendida: chat es de pago (Free sin derecho)');
    ok(await como('ana@x.cl', "public.cfx_modulo_mio('estadisticas')") === false && await como('beto@x.cl', "public.cfx_modulo_mio('estadisticas')") === true, '⭐ estadísticas: Premium sí, Free no');
    // 3) Ficha: precio nunca 0, gratis para todos con fecha, prueba por ficha
    ok(/nunca es 0/.test(await falla(adm("public.cfx_modulo_ficha_guardar('chat', '{\"precio\": 0}')"))), '⛔ precio 0 rechazado (gratis = derecho)');
    await adm("public.cfx_modulo_ficha_guardar('redes', jsonb_build_object('gratis_todos', true, 'gratis_hasta', (current_date + 3)::text))");
    ok(await como('ana@x.cl', "public.cfx_modulo_mio('redes')") === true, '🎁 redes gratis para todos (con fecha)');
    await su("update public.cfx_modulos_registro set gratis_hasta = now() - interval '1 minute' where clave = 'redes'");
    ok(await como('ana@x.cl', "public.cfx_modulo_mio('redes')") === false, '⏰ al vencer el "gratis para todos" se apaga');
    await adm("public.cfx_modulo_ficha_guardar('carrito', '{\"prueba_dias\": 3}')");
    const pr = await como('ana@x.cl', "public.cfx_modulo_probar('carrito')");
    ok(pr.ok && dias(pr.hasta) === 3, '🎁 prueba con los días de la ficha (3)');
    // 4) Precio por negocio: lanzamiento, oferta por segmento, cantidad, Premium; = lo que cobra
    await adm("public.cfx_modulo_ficha_guardar('webhooks', jsonb_build_object('lanzamiento', jsonb_build_object('precio', 500, 'hasta', (current_date + 10)::text, 'primeros', '')))");
    let T = await como('ana@x.cl', 'public.cfx_modulos_tienda()'), m = (k) => T.modulos.find((x) => x.clave === k) || {};
    ok(m('webhooks').precio === 500 && m('webhooks').lista === 1000, '🚀 precio de lanzamiento 500 (lista 1000)');
    await adm("public.cfx_modulo_oferta_guardar(jsonb_build_object('nombre', 'Navidad', 'tipo', 'pct', 'valor', '25', 'hasta', (current_date + 5)::text, 'segmento', 'free'))");
    T = await como('ana@x.cl', 'public.cfx_modulos_tienda()');
    const Tb = await como('beto@x.cl', 'public.cfx_modulos_tienda()'), mb = (k) => Tb.modulos.find((x) => x.clave === k) || {};
    ok(m('chat').precio === 750 && m('chat').oferta && m('chat').oferta.pct === 25, '📢 oferta −25% solo Free: Ana paga 750');
    ok(mb('chat').precio === 800 && !mb('chat').oferta, '⭐ Beto (Premium) no entra en la oferta: −20% = 800');
    ok(await como('ana@x.cl', "public.cfx_mp_monto('mensual', null, 'chat', null)") === 750, '💳 cobra lo mismo que muestra (750)');
    await su("update public.cfx_config set valor = valor || '{\"cantidad\": [{\"n\": 2, \"pct\": 30}]}' where clave = 'modulos_venta'");
    await su("insert into public.cfx_modulos_negocio (negocio, modulo, hasta, origen) values ($1, 'sellos', now() + interval '20 days', 'pago')", [b.id]);
    ok((await como('beto@x.cl', "public.cfx_modulo_precio_neg('chat', $2)", [b.id])).precio === 560, '🧺 cantidad: 2.º módulo −30% (+ Premium −20%) = 560');
    // 5) Cupones: meses gratis (1 por negocio) y % al pagar
    await adm("public.cfx_modulo_cupon_guardar('{\"codigo\": \"MES1\", \"tipo\": \"meses\", \"valor\": \"1\"}')");
    const cu = await como('ana@x.cl', "public.cfx_modulo_cupon_usar('MES1', 'calificaciones')");
    ok(cu.ok && dias(cu.hasta) >= 28, '🏷️ cupón MES1: 1 mes gratis de ⭐ calificaciones');
    ok(/Ya usaste/.test(await falla(como('ana@x.cl', "public.cfx_modulo_cupon_usar('MES1', 'calificaciones')"))), '🏷️ 1 vez por negocio');
    await adm("public.cfx_modulo_cupon_guardar('{\"codigo\": \"MENOS50\", \"tipo\": \"pct\", \"valor\": \"50\"}')");
    ok(await como('ana@x.cl', "public.cfx_mp_monto('mensual', null, 'chat', 'MENOS50')") === 375, '🏷️ cupón −50% al pagar: 750 → 375');
    // 6) Oferta de meses gratis (activar) · origen campana
    await adm("public.cfx_modulo_oferta_guardar(jsonb_build_object('nombre', 'Bienvenida', 'tipo', 'meses', 'valor', '2', 'hasta', (current_date + 5)::text, 'segmento', 'todos', 'items', jsonb_build_array('medicion')))");
    const of = await como('caro@x.cl', "public.cfx_modulo_campana('medicion')");
    const dc = (await su("select origen, nota from public.cfx_modulos_negocio m join auth.users u on u.id = m.negocio where u.email = 'caro@x.cl' and modulo = 'medicion'"))[0] || {};
    ok(of.ok && dc.origen === 'campana' && dias(of.hasta) >= 58, '📢 oferta 2 meses gratis: origen "campana" con fecha');
    // 7) Regalo para siempre + historial + vence un regalo → se apaga
    await adm("public.cfx_modulo_derecho_admin($2::uuid, 'dominio', null, 'compensación')", [a.id]);
    T = await como('ana@x.cl', 'public.cfx_modulos_tienda()');
    ok(m('dominio').siempre && m('dominio').grupo === 'tuyo', '🎁 regalo PARA SIEMPRE (🧩 Tuyos, "para siempre")');
    const H = await su("select accion, origen, motivo, quien from public.cfx_modulos_historial where negocio = $1 and modulo = 'dominio'", [a.id]);
    ok(H.length === 1 && H[0].motivo === 'compensación' && H[0].quien === 'CM', '📜 historial: quién (CM), cuándo y por qué');
    await su("update public.cfx_modulos_negocio set hasta = now() - interval '1 minute' where negocio = $1 and modulo = 'calificaciones'", [a.id]);
    ok(await como('ana@x.cl', "public.cfx_modulo_mio('calificaciones')") === false, '⏰ vence el cupón → se apaga (los datos quedan)');
    // 8) 🔁 Renovación automática: precio congelado + 3 días de gracia
    await su("insert into public.cfx_mp_subs (cuenta, rol, producto, periodo, monto, estado) values ($1, 'negocio', 'sellos', 'mensual', 640, 'activa')", [b.id]);
    const sb = (await su("select renovacion_auto, precio_congelado from public.cfx_modulos_negocio where negocio = $1 and modulo = 'sellos'", [b.id]))[0];
    ok(sb.renovacion_auto && sb.precio_congelado === 640, '🔁 renovación automática: precio congelado 640');
    await su("update public.cfx_modulos_negocio set hasta = now() - interval '1 day' where negocio = $1 and modulo = 'sellos'", [b.id]);
    ok(await como('beto@x.cl', "public.cfx_modulo_mio('sellos')") === true, '💳 cobro falló: sigue 3 días de gracia');
    ok(await su("select public.cfx_modulos_avisar() n").then((r) => r[0].n >= 1), '🔔 aviso "no pudimos cobrar"');
    await su("update public.cfx_modulos_negocio set hasta = now() - interval '4 days' where negocio = $1 and modulo = 'sellos'", [b.id]);
    ok(await como('beto@x.cl', "public.cfx_modulo_mio('sellos')") === false, '⛔ pasada la gracia se apaga');
    // 9) 💔 baja con motivo + oferta para quedarse
    await su("update public.cfx_modulos_negocio set hasta = now() + interval '10 days' where negocio = $1 and modulo = 'sellos'", [b.id]);
    await su("update public.cfx_config set valor = valor || '{\"retener_meses\": 1}' where clave = 'modulos_venta'");
    const bj = await como('beto@x.cl', "public.cfx_modulo_baja('sellos', 'Muy caro')");
    const qd = await como('beto@x.cl', "public.cfx_modulo_quedarse('sellos')");
    ok(bj.oferta_meses === 1 && qd.ok && dias(qd.hasta) >= 38, '💔 baja "Muy caro" → 🎁 se queda con +1 mes');
    // 10) 🤝 referidos: al 1.er pago de módulo, ambos ganan
    await su("insert into public.cfx_referidos (invitado, invito, codigo) values ($1, $2, 'ANA1234')", [b.id, a.id]);
    const pg = await como('beto@x.cl', "public.cfx_pago_pedir('mensual', 800, 'transferencia', $2, '', null, null, 'cupones')", ['data:image/png;base64,' + 'A'.repeat(300)]);
    await su("select public.cfx_pago_aprobar($1, 30, '')", [pg]);
    const rf = await su("select negocio, origen, hasta from public.cfx_modulos_negocio where modulo = 'cupones' order by negocio");
    const ra = rf.find((x) => x.negocio === a.id), rb = rf.find((x) => x.negocio === b.id);
    ok(ra && ra.origen === 'referido' && rb && dias(rb.hasta) >= 58, '🤝 referido: Ana gana 30 días de 🏷️ cupones y Beto suma 30 a su pago');
    // 11) 📅 precio programado: avisa y se aplica
    await su("update public.cfx_modulos_registro set precio_prox = 1500, precio_desde = current_date + 3 where clave = 'chat'");
    await su("insert into public.cfx_modulos_negocio (negocio, modulo, hasta, origen) values ($1, 'chat', now() + interval '20 days', 'pago') on conflict do nothing", [a.id]);
    await su('select public.cfx_modulos_avisar()');
    const nt = await su("select count(*)::int n from public.notifications where target_id = $1 and title like '📅%'", [a.id]);
    ok(nt[0].n === 1, '📅 aviso de cambio de precio a quien paga a mano');
    await su("update public.cfx_modulos_registro set precio_desde = current_date where clave = 'chat'"); await su('select public.cfx_modulos_avisar()');
    ok((await su("select precio from public.cfx_modulos_registro where clave = 'chat'"))[0].precio === 1500, '📅 el día que parte, queda el precio nuevo');
    // 12) 🎁 lote para siempre a Free · 📊 métricas · 🔧 túnel sin llave
    const lt = await adm("public.cfx_modulos_lote('{\"items\": [\"promos\"], \"segmento\": \"free\", \"dias\": null, \"nota\": \"lanzamiento\"}')");
    const lp = await su("select count(*)::int n from public.cfx_modulos_negocio where modulo = 'promos' and hasta = 'infinity'");
    ok(lt.negocios >= 2 && lp[0].n === lt.negocios, '🎁 regalo en lote PARA SIEMPRE a los Free (' + lt.negocios + ')');
    const M = await adm('public.cfx_modulos_metricas()');
    ok(M.modulos.length === 22 && M.ingresos_mes >= 800, '📊 métricas por módulo (ingresos del mes ' + M.ingresos_mes + ')');
    ok(/Sin acceso/.test(await falla(su('select public.cfx_tunel_modulos()'))), '🔧 túnel de módulos: sin llave, nada');
    // 13) 🔀 transición: vista previa y prender
    await su("update public.cfx_config set valor = valor || '{\"activo\": false}' where clave = 'modulos_venta'");
    const vp = await adm('public.cfx_modulos_transicion(false, 3)');
    ok(vp.negocios >= 1 && !vp.confirmado, '🔀 vista previa: ' + vp.negocios + ' negocio(s), ' + vp.derechos + ' módulo(s)');
    const vc = await adm('public.cfx_modulos_transicion(true, 3)');
    const tr = await su("select count(*)::int n from public.cfx_modulos_negocio where origen = 'transicion'");
    ok(vc.confirmado && tr[0].n === vp.derechos && await su("select public.cfx_venta_on() v").then((r) => r[0].v), '🔀 confirmar: regalos de bienvenida + venta prendida');
    ok(/ya está prendida/.test(await falla(adm('public.cfx_modulos_transicion(true, 3)'))), '🔀 no se repite');
    // 14) 📱 Tienda del negocio
    const { page: p } = await t.nuevo();
    await p.setViewportSize({ width: 320, height: 760 });
    await p.goto(t.base + '/'); await p.waitForTimeout(1200);
    await p.fill('input[type=email]:visible', 'ana@x.cl'); await p.fill('input[type=password]:visible', 'clave123'); await p.press('input[type=password]:visible', 'Enter');
    await p.waitForTimeout(3000); await t.sinModales(p);
    await p.goto(t.base + '/#modulos'); await p.reload(); await p.waitForTimeout(4000); await t.sinModales(p);
    const v = await p.evaluate(() => {
      const z = document.querySelector('#modTienda'), txt = z ? z.textContent : '';
      return { tuyos: /Tuyos/.test(txt), dispo: /Disponibles/.test(txt), inc: /Incluidos/.test(txt), siempre: /para siempre/.test(txt), oferta: /Navidad/.test(txt), cup: !!z.querySelector('#cfxmCup') || /Tengo un cupón/.test(txt) };
    });
    ok(v.tuyos && v.dispo && v.inc, '📱 tienda: ✅ Incluidos · 🧩 Tuyos · 🛒 Disponibles');
    ok(v.siempre && v.oferta && v.cup, '📱 "para siempre", oferta Navidad y 🏷️ Tengo un cupón a la vista');
    ok(await t.anchoOk(p), '📱 320 px sin scroll de lado');
    await p.screenshot({ path: __dirname + '/capturas/aplicaciones/g195_tienda.png', fullPage: true }).catch(() => {});
  } catch (e) { console.log('ERROR', e); f++; } finally { await t.cerrar(); }
  await panelCM();
  console.log(f ? '✗ ' + f + ' fallaron' : '✓ G195 todo ok'); process.exit(f ? 1 : 0);
})();

// 15) 🛸 CM → Control → 🧩 Módulos (Apps → 🧩 Módulos lleva ahí)
async function panelCM() {
  execSync(__dirname + '/base.sh /home/user/saas g195_cm', { stdio: 'ignore' });
  const t = await abrir('/home/user/saas', 'g195_cm');
  const ap = crear({ db: 'g195_apl', funciones: { enviar: () => ({ ok: true }) }, log: (m) => t.errores.push(m) });
  const p = t.page, REPOS = { SaaS: '/home/user/SaaS', Aplicaciones: '/home/user/Aplicaciones' };
  try {
    await t.ctx.route(/raw\.githubusercontent\.com\/CodeFixService\//, (r) => {
      const u = new URL(r.request().url()), [, , repo, , ...ruta] = u.pathname.split('/'), fi = (REPOS[repo] || '') + '/' + ruta.join('/');
      return fs.existsSync(fi) ? r.fulfill({ status: 200, body: fs.readFileSync(fi) }) : r.fulfill({ status: 404, body: '' });
    });
    await ap.conectar(t.ctx, /https:\/\/gilsamacgappycibcqhq\.supabase\.co\//);
    await t.sim.crearUsuario(ADM, 'admin123').catch(() => {});
    await p.setViewportSize({ width: 360, height: 780 });
    await p.goto(t.base + '/');
    await p.fill('input[type=email]', ADM); await p.fill('input[type=password]', 'admin123'); await p.press('input[type=password]', 'Enter');
    await p.waitForURL(/admin/); await p.waitForTimeout(800);
    await p.goto(t.base + '/admin/#apps'); await p.waitForTimeout(3000); await t.sinModales();
    const card = p.locator('[data-app=aplicaciones]');
    await card.locator('[data-a=con]').click(); await p.waitForTimeout(400);
    await p.fill('dialog #ce', ADM); await p.fill('dialog #cp', 'admin123'); await p.click('dialog #cok'); await p.waitForTimeout(2500);
    await card.locator('[data-a=mod]').click(); await p.waitForTimeout(2500);
    ok(/Módulos/.test(await p.locator('[data-s].on').textContent()) && await p.locator('#ctlCuerpo [data-ficha]').count() === 22, '🛸 Apps → 🧩 Módulos lleva a Control → 🧩 Módulos (22 fichas)');
    await p.click('#mCuerpo [data-f=premium]'); await p.waitForTimeout(300);
    ok(await p.locator('#ctlCuerpo [data-ficha]').count() === 3, '🛸 filtro ⭐ Premium: 3');
    await p.click('#ctlCuerpo [data-ficha=cupones]'); await p.waitForTimeout(400);
    await p.fill('dialog #fPr', '1200'); await p.click('dialog #fOk'); await p.waitForTimeout(1500);
    ok((await ap.su("select precio from public.cfx_modulos_registro where clave = 'cupones'"))[0].precio === 1200, '🛸 ficha: precio 1200 guardado');
    for (const k of ['precios', 'ofertas', 'cupones', 'negocio', 'lote', 'metricas', 'venta']) { await p.click('#ctlCuerpo [data-t=' + k + ']'); await p.waitForTimeout(900); }
    ok(/Ingresos de módulos/.test(await p.locator('#ctlCuerpo').textContent()) === false && /venta ya está prendida/.test(await p.locator('#mCuerpo').textContent()), '🛸 pestañas abren (Venta: ya prendida)');
    await p.click('#ctlCuerpo [data-t=negocio]'); await p.waitForTimeout(500);
    await p.fill('#nB', 'ana@'); await p.click('#nOk'); await p.waitForTimeout(1500);
    ok(/para siempre/.test(await p.locator('#nR').textContent()) && /Historial/.test(await p.locator('#nR').textContent()), '🛸 por negocio: derechos con origen/fecha + historial');
    ok(await t.anchoOk(p), '🛸 360 px sin scroll de lado');
    await t.foto('g195_cm_modulos');
    ok(!t.errores.filter((e) => !/favicon|404|net::/.test(e)).length, 'sin errores: ' + t.errores.slice(0, 3).join(' | '));
  } catch (e) { ok(false, 'CM: ' + e.message); }
  await t.cerrar(); await ap.cerrar?.();
}
