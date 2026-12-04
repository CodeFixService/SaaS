// QA 1.8.16–1.8.20 · Barbería: barra universal (filtro.js) en Clientes, Caja, Productos, Gift cards, Servicios, Calificaciones, Mis horas y Admin.
// Cada categoría filtra lo esperado (conteo hecho a mano) y se combinan dos grupos + texto. Uso: node qa18_bar.js  (crea la base p_qa18_bar)
const { abrir } = require('./h'); const { execSync } = require('child_process');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const DB = 'p_qa18_bar';
async function entrar(t, p, email, pass, url) {
  await p.goto(t.base + (url || '/')); await p.waitForTimeout(1500);
  await p.fill('input[type=email]:visible', email); await p.fill('input[type=password]:visible', pass || 'clave123'); await p.press('input[type=password]:visible', 'Enter');
  await p.waitForTimeout(3500); await t.sinModales(p);
}
// Abre la barra (si está cerrada), toca el chip de un grupo y devuelve cuántos se ven.
async function chip(p, fx, grupo, texto) {
  return p.evaluate(async ([fx, grupo, texto]) => {
    const n = document.querySelector(fx); const b = n.querySelector('.cfx-fx-btn'); if (b && b.getAttribute('aria-expanded') !== 'true') b.click();
    const g = [...n.querySelectorAll('.cfx-fx-g')].find((x) => x.querySelector('.cfx-fx-gt').textContent.trim().toLowerCase() === grupo.toLowerCase());
    if (!g) return 'sin grupo ' + grupo;
    const c = [...g.querySelectorAll('.cfx-fx-chip')].find((x) => x.textContent.trim() === texto); if (!c) return 'sin chip ' + texto + ' (' + [...g.querySelectorAll('.cfx-fx-chip')].map((x) => x.textContent.trim()).join('/') + ')';
    c.click(); await new Promise((r) => setTimeout(r, 250)); return 'ok';
  }, [fx, grupo, texto]);
}
const visibles = (p, sel) => p.evaluate((s) => [...document.querySelectorAll(s)].filter((x) => !x.classList.contains('cfx-fx-no') && x.getClientRects().length).length, sel);
const texto = (p, fx, q) => p.evaluate(async ([fx, q]) => { const i = document.querySelector(fx + ' input.cfx-fx-q'); if (!i) return; i.value = q; i.dispatchEvent(new Event('input', { bubbles: true })); await new Promise((r) => setTimeout(r, 400)); }, [fx, q]);
const limpiar = (p, fx) => p.evaluate(async (fx) => { const l = document.querySelector(fx + ' .cfx-fx-lim'); if (l) l.click(); await new Promise((r) => setTimeout(r, 300)); }, fx);
const chips = (p, fx, grupo) => p.evaluate(([fx, grupo]) => { const g = [...document.querySelectorAll(fx + ' .cfx-fx-g')].find((x) => x.querySelector('.cfx-fx-gt').textContent.trim().toLowerCase() === grupo.toLowerCase());
  return g ? [...g.querySelectorAll('.cfx-fx-chip')].map((x) => x.textContent.trim()) : []; }, [fx, grupo]);
async function probar(p, fx, sel, casos, nombre) {
  for (const [pasos, esperado, q] of casos) {
    await limpiar(p, fx); if (q != null) await texto(p, fx, '');
    let r = 'ok';
    for (const [g, c] of pasos) { r = await chip(p, fx, g, c); if (r !== 'ok') break; }
    if (q) await texto(p, fx, q);
    const n = r === 'ok' ? await visibles(p, sel) : r;
    ok(n === esperado, nombre + ': ' + pasos.map((x) => x.join('=')).join(' + ') + (q ? ' + "' + q + '"' : '') + ' → ' + n + ' (esperado ' + esperado + ')');
    if (q) await texto(p, fx, '');
  }
  await limpiar(p, fx);
}
(async () => {
  execSync(__dirname + '/base.sh /home/user/barberia ' + DB, { stdio: 'ignore' });
  const t = await abrir('/home/user/barberia', DB);
  const p = t.page; const su = t.sim.su;
  try {
    const ADM = 'juanjosuecastilloloyola@gmail.com'; await t.sim.crearUsuario(ADM, 'admin123');
    await su('select public.preparar_invitacion((select id from public.profiles where email = $1), $2, $3, $4, $5, $6)', [ADM, 'dueno@x.cl', 'Rodrigo', 'owner', '+56911111111', 'Barbería Hermanos']);
    await t.sim.crearUsuario('dueno@x.cl', 'clave123');
    const [o] = await su("select id, barberia_id from public.profiles where email = 'dueno@x.cl'"); const bid = o.barberia_id;
    await su("update public.profiles set plan = 'premium', premium_until = now() + interval '60 days' where id = $1", [o.id]);
    const inv = (e, n, r) => su('select public.preparar_invitacion($1,$2,$3,$4,$5,null)', [o.id, e, n, r, '+5698' + Math.floor(1e6 + Math.random() * 8e6)]);
    await inv('pedro@x.cl', 'Pedro Soto', 'barber'); await t.sim.crearUsuario('pedro@x.cl', 'clave123');
    await su("update public.profiles set role = 'barber', barberia_id = $1, nombre = 'Pedro Soto' where email = 'pedro@x.cl'", [bid]);
    const [pe] = await su("select id from public.profiles where email = 'pedro@x.cl'");
    const cl = [['ana@x.cl', 'Ana Díaz', "plan = 'premium', premium_until = now() + interval '30 days'"], ['beto@x.cl', 'Beto Rojas', 'bloqueado = true'], ['carla@x.cl', 'Carla Paz', 'bloqueado = false'], ['dani@x.cl', 'Dani Lagos', 'bloqueado = false']];
    await inv('socio@x.cl', 'Sofía Socia', 'client'); await t.sim.crearUsuario('socio@x.cl', 'clave123');
    await su("update public.profiles set role = 'socio', barberia_id = null, permisos = '{\"crear\": true}'::jsonb where email = 'socio@x.cl'");
    for (const [e, n, x] of cl) { await inv(e, n, 'client'); await t.sim.crearUsuario(e, 'clave123'); await su("update public.profiles set role = 'client', barberia_id = $1, nombre = $2, " + x + ' where email = $3', [bid, n, e]); }
    await su("update public.profiles set clave_temporal = false, tour_visto = true, terms_at = now() where true").catch(() => {});
    const id = async (e) => (await su('select id from public.profiles where email = $1', [e]))[0].id;
    const ana = await id('ana@x.cl'), beto = await id('beto@x.cl'), carla = await id('carla@x.cl');
    const res = async (cli, barb, dias, estado, extra) => su("insert into public.reservas (barberia_id, barbero_id, cliente_id, cliente_nombre, cliente_tel, inicio, fin, servicios, total, estado) values ($1,$2,$3,$4,$5, now() + ($6 || ' days')::interval, now() + ($6 || ' days')::interval + interval '30 min', $7, 10000, $8)",
      [bid, barb, cli, extra && extra.n || null, extra && extra.tel || null, String(dias), JSON.stringify([{ nombre: extra && extra.s || 'Corte' }]), estado]);
    // Ana: 2 atendidas con Pedro (último) · Beto: 1 no_vino con dueño · Carla: hora próxima con Pedro · Dani: nada. Invitados: Luis (atendida), Marta (próxima)
    await res(ana, o.id, -20, 'atendida'); await res(ana, pe.id, -2, 'atendida'); await res(beto, o.id, -5, 'no_vino'); await res(carla, pe.id, 3, 'agendada');
    await res(null, o.id, -3, 'atendida', { n: 'Luis Invitado', tel: '+56922222222' }); await res(null, pe.id, 2, 'agendada', { n: 'Marta Invitada', tel: '+56933333333' });
    // Caja: 3 cortes efectivo (1 con abono), 2 transferencia, 1 producto, 1 gift card
    const caja = [['Corte', 10000, 'efectivo', 0, o.id], ['Corte + barba', 15000, 'efectivo', 3000, o.id], ['Barba', 6000, 'efectivo', 0, pe.id], ['Corte', 10000, 'transferencia', 0, pe.id],
      ['Fade', 12000, 'transferencia', 0, o.id], ['🛍️ Pomada', 8000, 'efectivo', 0, o.id], ['🎁 Gift card GC1', 20000, 'transferencia', 0, o.id]];
    for (const [s, m, me, ab, b] of caja) await su("insert into public.caja (barberia_id, barbero_id, servicio, monto, medio, abono, cliente_nombre, fecha) values ($1,$2,$3,$4,$5,$6,'Ana Díaz', now() - interval '1 hour')", [bid, b, s, m, me, ab]);
    // Productos (stock 0, 1, 2, 5, 9, 12; uno oculto) · Gift cards · Servicios (6+, 1 oculto) · Calificaciones (7)
    for (const [n, pr, st, ac] of [['Pomada', 8000, 0, true], ['Cera', 7000, 1, true], ['Shampoo', 9000, 2, true], ['Aceite barba', 12000, 5, true], ['Peine', 3000, 9, false], ['Gel', 5000, 12, true]])
      await su('insert into public.bar_productos (barberia_id, nombre, precio, stock, activo) values ($1,$2,$3,$4,$5)', [bid, n, pr, st, ac]);
    for (const [c, m, s, v, an] of [['GC1', 20000, 20000, 200, false], ['GC2', 10000, 4000, 100, false], ['GC3', 15000, 0, 100, false], ['GC4', 10000, 5000, -10, false], ['GC5', 10000, 10000, 100, true], ['GC6', 30000, 30000, 300, false]])
      await su("insert into public.bar_giftcards (barberia_id, codigo, monto, saldo, para, vence, anulada) values ($1,$2,$3,$4,'Pepe', current_date + $5::int, $6)", [bid, c, m, s, v, an]);
    await su('delete from public.servicios where barberia_id = $1', [bid]);
    for (const [n, pr, cat, vis, i] of [['Corte clásico', 10000, 'Cortes', true, 1], ['Fade', 12000, 'Cortes', true, 2], ['Barba', 6000, 'Barba', true, 3], ['Corte + barba', 15000, 'Combos', true, 4], ['Cejas', 3000, 'Extras', false, 5], ['Lavado', 4000, 'Extras', true, 6]])
      await su('insert into public.servicios (barberia_id, nombre, precio, categoria, visible, orden) values ($1,$2,$3,$4,$5,$6)', [bid, n, pr, cat, vis, i]);
    for (const [e, c] of [[5, 'Excelente'], [5, null], [4, 'Bien'], [3, null], [2, 'Lento'], [1, 'Mal'], [5, 'Top']])
      await su("insert into public.calificaciones (barberia_id, autor, cliente_nombre, estrellas, comentario) values ($1,'cliente','Cliente X',$2,$3)", [bid, e, c]);
    await su("update public.caja set cliente_id = $1 where servicio = 'Barba'", [ana]);
    for (const m of ['productos', 'giftcards']) await su("insert into public.cfx_modulos_negocio (negocio, modulo, hasta) values ($1,$2, now() + interval '30 days') on conflict do nothing", [o.id, m]).catch((e) => console.log('mod', e.message));

    for (const [ancho, alto] of process.env.SOLO ? [] : [[360, 780], [820, 1180], [1440, 900]]) {
      await p.setViewportSize({ width: ancho, height: alto });
      if (ancho !== 360) { await p.reload(); await p.waitForTimeout(2500); await t.sinModales(p); }
      else await entrar(t, p, 'dueno@x.cl');
      // 1.8.16 Clientes
      await p.goto(t.base + '/equipo/#clientes'); await p.waitForTimeout(2500); await t.sinModales(p);
      const tot = await visibles(p, '#lCli li[data-i]');
      ok(tot === 6, ancho + ' clientes: 6 (4 con cuenta + 2 sin) → ' + tot);
      ok(!(await p.$('[data-f="cuenta"]')) && !(await p.$('#fCli')), ancho + ' clientes: sin los botones/buscador viejos');
      if (ancho === 360) {
        const bs = await chips(p, '#fxCli', 'Último barbero'); ok(bs.includes('Pedro Soto') && bs.includes('Rodrigo'), 'clientes: Último barbero ofrece a todos (' + bs.join('/') + ')');
        await probar(p, '#fxCli', '#lCli li[data-i]', [
          [[['Cuenta', 'Con cuenta']], 4], [[['Cuenta', 'Sin cuenta']], 2], [[['Marca', 'Premium']], 1], [[['Marca', 'Bloqueado']], 1], [[['Marca', 'Con hora próxima']], 2],
          [[['Marca', 'Faltó alguna vez']], 1], [[['Marca', 'Sin visitas aún']], 4], [[['Marca', 'Lista negra']], 0], [[['Último barbero', 'Pedro Soto']], 1],
          [[['Cuenta', 'Sin cuenta'], ['Marca', 'Con hora próxima']], 1], [[['Cuenta', 'Con cuenta']], 1, 'carla'], [[], 1, '922222222']], 'clientes');
        await chip(p, '#fxCli', 'Orden', 'A–Z');
        const az = await p.evaluate(() => [...document.querySelectorAll('#lCli li[data-i] b')].map((b) => b.textContent)[0]); ok(az === 'Ana Díaz', 'clientes A–Z primero Ana → ' + az);
        await chip(p, '#fxCli', 'Orden', 'Más visitas');
        const mv = await p.evaluate(() => [...document.querySelectorAll('#lCli li[data-i] b')].map((b) => b.textContent)[0]); ok(mv === 'Ana Díaz', 'clientes Más visitas primero Ana → ' + mv);
        await limpiar(p, '#fxCli');
        await chip(p, '#fxCli', 'Cuenta', 'Sin cuenta'); await p.reload(); await p.waitForTimeout(2500); await t.sinModales(p);
        ok(await visibles(p, '#lCli li[data-i]') === 2, 'clientes: recuerda lo elegido (clave)'); await limpiar(p, '#fxCli');
        await chip(p, '#fxCli', 'Marca', 'Lista negra'); const v = await p.evaluate(() => (document.querySelector('#lCli .cfx-fx-vacio, #v-clientes .cfx-fx-vacio') || {}).textContent || '');
        ok(/coincide/.test(v), 'clientes: vacío claro → ' + v); await limpiar(p, '#fxCli');
      }
      await t.foto('qa18_bar_clientes_' + ancho);
      // 1.8.17 Caja
      await p.goto(t.base + '/equipo/#caja'); await p.waitForTimeout(2500); await t.sinModales(p);
      ok(await visibles(p, '#lCaja li[data-k]') === 7, ancho + ' caja: 7 movimientos');
      if (ancho === 360) {
        const bb = await chips(p, '#fxCaja', 'Barbero'); ok(bb.length === 3, 'caja: Barbero Todos/Yo/Pedro → ' + bb.join('/'));
        await probar(p, '#fxCaja', '#lCaja li[data-k]', [
          [[['Medio', '💵 Efectivo']], 4], [[['Medio', '🏦 Transferencia']], 3], [[['Medio', '💳 Con abono']], 1], [[['Tipo', 'Corte / servicio']], 5], [[['Tipo', '🛍️ Producto']], 1],
          [[['Tipo', '🎁 Gift card']], 1], [[['Tipo', '🔁 Membresía']], 0], [[['Barbero', 'Pedro Soto']], 2], [[['Medio', '🏦 Transferencia'], ['Barbero', 'Yo']], 2],
          [[['Medio', '💵 Efectivo']], 2, 'corte'], [[], 1, 'fade']], 'caja');
        await chip(p, '#fxCaja', 'Orden', 'Mayor monto');
        const m1 = await p.evaluate(() => document.querySelector('#lCaja li[data-k] b').textContent); ok(/Gift card GC1/.test(m1), 'caja Mayor monto primero la gift card → ' + m1); await limpiar(p, '#fxCaja');
      }
      await t.foto('qa18_bar_caja_' + ancho);
      // 1.8.18 Más → Productos, Gift cards, Servicios, Calificaciones
      await p.goto(t.base + '/equipo/#productos'); await p.waitForTimeout(2500); await t.sinModales(p);
      const np = await visibles(p, '#lProd li[data-p]'); ok(np === 6, ancho + ' productos: 6 → ' + np);
      if (ancho === 360) await probar(p, '#fxProd', '#lProd li[data-p]', [[[['Stock', 'Agotado']], 1], [[['Stock', 'Quedan pocos']], 2], [[['Stock', 'Con stock']], 3], [[['En la caja', 'Oculto']], 1],
        [[['Stock', 'Con stock'], ['En la caja', 'Visible']], 2], [[], 1, 'cera']], 'productos');
      await t.foto('qa18_bar_productos_' + ancho);
      await p.goto(t.base + '/equipo/#giftcards'); await p.waitForTimeout(2500); await t.sinModales(p);
      const ng = await visibles(p, '#lGc li[data-gc]'); ok(ng === 6, ancho + ' gift cards: 6 → ' + ng);
      if (ancho === 360) await probar(p, '#fxGc', '#lGc li[data-gc]', [[[['Estado', 'Vigente']], 3], [[['Estado', 'Usada (sin saldo)']], 1], [[['Estado', 'Vencida']], 1], [[['Estado', 'Anulada']], 1], [[], 1, 'gc6']], 'gift cards');
      await t.foto('qa18_bar_giftcards_' + ancho);
      await p.goto(t.base + '/equipo/#servicios'); await p.waitForTimeout(2500); await t.sinModales(p);
      const ns = await visibles(p, '#lSer .serv'); ok(ns === 6, ancho + ' servicios: 6 → ' + ns);
      if (ancho === 360) {
        const cats = await chips(p, '#fxSer', 'Categoría'); ok(['Cortes', 'Barba', 'Combos', 'Extras'].every((c) => cats.includes(c)), 'servicios: todas las categorías → ' + cats.join('/'));
        await probar(p, '#fxSer', '#lSer .serv', [[[['Clientes', 'Oculto']], 1], [[['Categoría', 'Cortes']], 2], [[['Categoría', 'Extras'], ['Clientes', 'Visible']], 1], [[], 1, 'lavado']], 'servicios');
        await chip(p, '#fxSer', 'Orden', 'Menor precio'); const s1 = await p.evaluate(() => document.querySelector('#lSer .serv b').textContent.trim()); ok(/^Cejas/.test(s1), 'servicios Menor precio primero Cejas → ' + s1); await limpiar(p, '#fxSer');
      }
      await t.foto('qa18_bar_servicios_' + ancho);
      await p.goto(t.base + '/equipo/#calificaciones'); await p.waitForTimeout(2500); await t.sinModales(p);
      const nc = await visibles(p, '#lCal li'); ok(nc === 7, ancho + ' calificaciones: 7 → ' + nc);
      if (ancho === 360) await probar(p, '#fxCal', '#lCal li', [[[['Estrellas', '★★★★★']], 3], [[['Estrellas', '★']], 1], [[['Comentario', 'Sin comentario']], 2], [[['Estrellas', '★★★★★'], ['Comentario', 'Con comentario']], 2], [[], 1, 'lento']], 'calificaciones');
      await t.foto('qa18_bar_calif_' + ancho);
    }
    // 1.8.19 Cliente → Mis horas (Ana: 2 pasadas; se agregan 4 más para pasar el mínimo de 6)
    await res(ana, pe.id, 5, 'agendada'); await res(ana, o.id, 9, 'agendada', { s: 'Fade' }); await res(ana, o.id, -40, 'anulada'); await res(ana, pe.id, -60, 'atendida', { s: 'Barba' });
    const c = await t.nuevo(); const pc = c.page || c; await pc.setViewportSize({ width: 360, height: 780 });
    await entrar(t, pc, 'ana@x.cl', 'clave123', '/cliente/'); await pc.goto(t.base + '/cliente/#horas'); await pc.waitForTimeout(2500); await t.sinModales(pc);
    ok(await visibles(pc, '[data-hr]') === 6, 'mis horas: 6 → ' + await visibles(pc, '[data-hr]'));
    await probar(pc, '#fxHoras', '[data-hr]', [[[['Estado', 'Próximas']], 2], [[['Estado', 'Pasadas']], 3], [[['Estado', 'Anuladas']], 1], [[['Barbero', 'Pedro Soto']], 3], [[['Estado', 'Pasadas'], ['Barbero', 'Pedro Soto']], 2], [[], 1, 'fade']], 'mis horas');
    await chip(pc, '#fxHoras', 'Estado', 'Próximas'); ok(await pc.evaluate(() => document.getElementById('lHist').hidden), 'mis horas: Historial se esconde si no hay nada'); await limpiar(pc, '#fxHoras');
    await t.foto('qa18_bar_horas_360', pc);
    // 1.8.20 Admin
    const a = await t.nuevo(); const pa = a.page || a; if (process.env.SOLO) pa.on('framenavigated', (fr) => { if (fr === pa.mainFrame()) console.log('nav', fr.url()); }); await pa.setViewportSize({ width: 360, height: 780 });
    await entrar(t, pa, 'socio@x.cl', 'clave123', '/'); if (process.env.SOLO) console.log('tras entrar', pa.url()); await pa.goto(t.base + '/admin/#barberias'); await pa.waitForTimeout(3000); await t.sinModales(pa);
    if (process.env.SOLO) { console.log(pa.url(), (await pa.evaluate(() => document.body.innerText)).slice(0, 600)); await t.foto('qa18_bar_admin_dbg', pa); }
    ok(await visibles(pa, '[data-b]') === 1, 'admin: 1 barbería');
    await probar(pa, '#fxB', '[data-b]', [[[['Plan', '⭐ Premium']], 1], [[['Plan', 'Free']], 0], [[['Origen', 'Creada por CodeFix']], 1], [[['Actividad', '⛔ Suspendidas']], 0], [[], 1, 'hermanos']], 'admin barberías');
    await t.foto('qa18_bar_admin_360', pa);
    await pa.goto(t.base + '/admin/#usuarios'); await pa.waitForTimeout(3000); await t.sinModales(pa);
    const nu = await visibles(pa, '[data-u]'); ok(nu === 4, 'admin usuarios clientes: 4 → ' + nu);
    const ob = await chips(pa, '#fxB', 'Barbería'); ok(ob.includes('Barbería Hermanos'), 'admin usuarios: Barbería ofrece todas → ' + ob.join('/'));
    await probar(pa, '#fxB', '[data-u]', [[[['Plan', '⭐ Premium']], 1], [[['Barbería', 'Barbería Hermanos']], 4], [[], 1, 'beto']], 'admin usuarios');
    await t.foto('qa18_bar_admin_us_360', pa);
  } catch (e) { console.log('ERROR', e.stack); f++; await t.foto('qa18_bar_error'); }
  const err = t.errores.filter((x) => !/401|db_version|favicon|ERR_TUNNEL/.test(x));
  ok(!err.length, 'sin errores de consola' + (err.length ? ': ' + err.slice(0, 6).join(' | ') : ''));
  await t.cerrar(); console.log(f ? f + ' FALLAS' : 'TODO OK'); process.exit(f ? 1 : 0);
})();
