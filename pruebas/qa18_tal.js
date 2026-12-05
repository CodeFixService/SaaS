// QA 1.8.21–1.8.24 · BiciTaller: barra universal (filtro.js) en Reservas, Clientes, Más (Órdenes, Caja, Repuestos) y Admin.
// Cada categoría filtra lo esperado (conteo hecho a mano) y se combinan grupos + texto. Uso: node qa18_tal.js  (crea la base p_qa18_tal)
const { abrir } = require('./h'); const { execSync } = require('child_process');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const DB = 'p_qa18_tal';
const espera = (p, ms) => p.waitForTimeout(ms);
async function entrar(t, p, email, pass) {
  await p.goto(t.base + '/'); await espera(p, 1500);
  await p.fill('input[type=email]:visible', email); await p.fill('input[type=password]:visible', pass || 'clave123'); await p.press('input[type=password]:visible', 'Enter');
  await espera(p, 3500); await t.sinModales(p);
}
async function chip(p, fx, grupo, texto) {
  return p.evaluate(async ([fx, grupo, texto]) => {
    const n = document.querySelector(fx); if (!n) return 'sin barra ' + fx; const b = n.querySelector('.cfx-fx-btn'); if (b && b.getAttribute('aria-expanded') !== 'true') b.click();
    const g = [...n.querySelectorAll('.cfx-fx-g')].find((x) => x.querySelector('.cfx-fx-gt').textContent.trim().toLowerCase() === grupo.toLowerCase());
    if (!g) return 'sin grupo ' + grupo;
    const se = (z) => z.replace(/^[^\p{L}\p{N}]+/u, '').trim(); const c = [...g.querySelectorAll('.cfx-fx-chip')].find((x) => x.textContent.trim() === texto || se(x.textContent.trim()) === texto); if (!c) return 'sin chip ' + texto + ' (' + [...g.querySelectorAll('.cfx-fx-chip')].map((x) => x.textContent.trim()).join('/') + ')';
    c.click(); await new Promise((r) => setTimeout(r, 300)); return 'ok';
  }, [fx, grupo, texto]);
}
const visibles = (p, sel) => p.evaluate((s) => [...document.querySelectorAll(s)].filter((x) => !x.classList.contains('cfx-fx-no') && x.getClientRects().length).length, sel);
const texto = (p, fx, q) => p.evaluate(async ([fx, q]) => { const i = document.querySelector(fx + ' input.cfx-fx-q'); if (!i) return; i.value = q; i.dispatchEvent(new Event('input', { bubbles: true })); await new Promise((r) => setTimeout(r, 400)); }, [fx, q]);
const limpiar = (p, fx) => p.evaluate(async (fx) => { const l = document.querySelector(fx + ' .cfx-fx-lim'); if (l && !l.hidden) l.click(); await new Promise((r) => setTimeout(r, 300)); }, fx);
const chips = (p, fx, grupo) => p.evaluate(([fx, grupo]) => { const g = [...document.querySelectorAll(fx + ' .cfx-fx-g')].find((x) => x.querySelector('.cfx-fx-gt').textContent.trim().toLowerCase() === grupo.toLowerCase());
  return g ? [...g.querySelectorAll('.cfx-fx-chip')].map((x) => x.textContent.trim()) : []; }, [fx, grupo]);
async function probar(p, fx, sel, casos, nombre, esperaMs) {
  for (const [pasos, esperado, q] of casos) {
    await limpiar(p, fx); if (esperaMs) await espera(p, esperaMs);
    let r = 'ok';
    for (const [g, c] of pasos) { r = await chip(p, fx, g, c); if (r !== 'ok') break; if (esperaMs) await espera(p, esperaMs); }
    if (q) await texto(p, fx, q);
    const n = r === 'ok' ? await visibles(p, sel) : r;
    ok(n === esperado, nombre + ': ' + pasos.map((x) => x.join('=')).join(' + ') + (q ? ' + "' + q + '"' : '') + ' → ' + n + ' (esperado ' + esperado + ')');
    if (q) await texto(p, fx, '');
  }
  await limpiar(p, fx); if (esperaMs) await espera(p, esperaMs);
}
const tab = (p, v) => p.evaluate((v) => document.querySelector('nav [data-v="' + v + '"], [data-v="' + v + '"]').click(), v);
const sec = (p, m) => p.evaluate((m) => { document.querySelector('#mSeg [data-m="' + m + '"]').click(); }, m);
const seg = (p, b) => p.evaluate((b) => document.querySelector('#rSeg [data-f="' + b + '"]').click(), b);
const bandeja = (p) => p.evaluate(() => (document.querySelector('#rSeg .on') || {}).dataset.f);

(async () => {
  execSync(__dirname + '/base.sh /home/user/taller ' + DB, { stdio: 'ignore' });
  const t = await abrir('/home/user/taller', DB);
  const p = t.page; const su = t.sim.su;
  try {
    await t.sim.crearUsuario('taller@x.cl', 'clave123', { rol: 'taller', taller_nombre: 'Bici Ana', nombre: 'Ana' });
    await su('update public.perfiles set terminos_at = now()').catch(() => {});
    const [ta] = await su("select id from public.talleres where nombre = 'Bici Ana'"); const T = ta.id;
    await su("update public.talleres set premium_hasta = now() + interval '60 days', comuna = 'Ñuñoa' where id = $1", [T]);
    await su('delete from public.servicios where taller_id = $1', [T]);
    const sv = {};
    for (const [n, pr] of [['Mantención', 25000], ['Frenos', 12000], ['Cadena', 8000]]) sv[n] = (await su('insert into public.servicios (taller_id, nombre, precio) values ($1,$2,$3) returning id', [T, n, pr]))[0].id;
    const R = async (d, n, tel, s, est, ab, extra) => (await su("insert into public.reservas (taller_id, servicio_id, servicio_nombre, precio, fecha, hora, hora_fin, nombre, telefono, tel_norm, bici, estado, abono_estado, abono_monto, total) " +
      "values ($1,$2,$3,10000, current_date + $4::int, '10:00', '11:00', $5, $6, $6, $7, $8, $9, 5000, $10) returning id", [T, sv[s], s, d, n, tel, (extra && extra.bici) || 'Trek', est, ab, (extra && extra.total) || 10000]))[0].id;
    // Por revisar 2 · Próximas 2 · En el taller 3 · Esperando pago 1 · Historial: completada 2, no_asistio 1, cancelada (devolver) 1
    await R(0, 'Pablo Paz', '+56911111111', 'Mantención', 'en_revision', 'en_revision'); await R(0, 'Rosa Ruiz', '+56922222222', 'Frenos', 'en_revision', 'en_revision', { bici: 'Oxford' });
    await R(2, 'Carlos Cid', '+56933333333', 'Frenos', 'confirmada', 'pagado'); await R(5, 'Diana Díaz', '+56944444444', 'Cadena', 'confirmada', 'sin_abono');
    const o1 = await R(0, 'Elena Eyz', '+56955555555', 'Mantención', 'recibida', 'pagado', { total: 30000 }); const o2 = await R(0, 'Fede Fox', '+56966666666', 'Frenos', 'en_reparacion', 'pagado', { total: 15000 });
    await R(0, 'Gabi Gil', '+56977777777', 'Cadena', 'lista', 'aplicado', { total: 9000 });
    await R(0, 'Hugo Hit', '+56988888888', 'Mantención', 'por_pagar', 'pendiente');
    await R(-10, 'Pablo Paz', '+56911111111', 'Mantención', 'completada', 'aplicado'); await R(-20, 'Ivo Ibar', '+56999999999', 'Frenos', 'completada', 'sin_abono');
    await R(-5, 'Juan Jara', '+56912121212', 'Cadena', 'no_asistio', 'perdido'); await R(-3, 'Kari Kun', '+56913131313', 'Frenos', 'cancelada', 'devolver');
    // Caja de hoy: 6 cobros (3 efectivo, 2 transferencia, 1 tarjeta; 2 de orden)
    for (const [m, tot, n, res] of [['efectivo', 5000, 'Mostrador', null], ['efectivo', 30000, 'Elena Eyz', o1], ['efectivo', 2000, 'Mostrador', null], ['transferencia', 15000, 'Fede Fox', o2], ['transferencia', 7000, 'Mostrador', null], ['tarjeta', 4000, 'Mostrador', null]])
      await su("insert into public.caja (taller_id, fecha, medio, total, nombre, reserva_id, items) values ($1, current_date, $2, $3, $4, $5, '[{\"nombre\":\"Parche\",\"cant\":1,\"precio\":1000}]')", [T, m, tot, n, res]);
    // Repuestos: sin stock 1 · por pedir 2 · OK 3
    for (const [n, st, mi] of [['Cámara 29', 0, 2], ['Pastillas', 1, 3], ['Cadena 11v', 2, 2], ['Cable freno', 10, 2], ['Parche', 20, 0], ['Grasa', 5, 1]])
      await su('insert into public.repuestos (taller_id, nombre, precio, stock, minimo) values ($1,$2,3000,$3,$4)', [T, n, st, mi]);

    for (const [ancho, alto] of process.env.SOLO ? [[360, 780]] : [[360, 780], [820, 1180], [1440, 900]]) {
      await p.setViewportSize({ width: ancho, height: alto });
      if (ancho === 360) await entrar(t, p, 'taller@x.cl'); else { await p.reload(); await espera(p, 3000); await t.sinModales(p); }
      // 1.8.21 Reservas
      await tab(p, 'reservas'); await espera(p, 2000); await t.sinModales(p);
      if (ancho === 360) {
        await seg(p, 'revisar'); await espera(p, 1500);
        ok(await visibles(p, '#rLista [data-rx]') === 2, 'reservas · Por revisar: 2');
        ok(!(await p.$('#rBuscar')), 'reservas: sin el buscador viejo');
        const est = await chips(p, '#fxRes', 'Estado'); ok(est.length === 13, 'reservas · Estado ofrece los 12 (+ Todos) → ' + est.join('/'));
        const ab = await chips(p, '#fxRes', 'Abono'); ok(ab.length === 12, 'reservas · Abono ofrece los 11 (+ Todos)');
        const ser = await chips(p, '#fxRes', 'Servicio'); ok(['Mantención', 'Frenos', 'Cadena'].every((x) => ser.includes(x)), 'reservas · Servicio ofrece todos → ' + ser.join('/'));
        await chip(p, '#fxRes', 'Estado', 'Confirmada'); await espera(p, 1500);
        ok(await bandeja(p) === 'proximas' && await visibles(p, '#rLista [data-rx]') === 2, 'reservas · Estado=Confirmada abre Próximas → ' + await bandeja(p));
        await chip(p, '#fxRes', 'Estado', 'Completada'); await espera(p, 1500);
        ok(await bandeja(p) === 'historial' && await visibles(p, '#rLista [data-rx]') === 2, 'reservas · Estado=Completada abre Historial (2)');
        await probar(p, '#fxRes', '#rLista [data-rx]', [[[['Estado', 'No llegó']], 1], [[['Estado', 'Cancelada']], 1], [[['Servicio', 'Frenos']], 2], [[['Abono', 'Sin abono']], 1],
          [[['Estado', 'Completada'], ['Servicio', 'Mantención']], 1], [[], 1, '56999999999']], 'reservas (Historial)', 1200);
        await seg(p, 'taller'); await espera(p, 1500);
        ok(await visibles(p, '#rLista [data-rx]') === 3, 'reservas · En el taller: 3');
        await probar(p, '#fxRes', '#rLista [data-rx]', [[[['Estado', 'Recibida']], 1], [[['Estado', 'En reparación']], 1], [[['Abono', 'Abono pagado']], 2], [[], 1, 'gabi']], 'reservas (En el taller)', 1200);
        await chip(p, '#fxRes', 'Estado', 'Lista'); await espera(p, 1200); await seg(p, 'revisar'); await espera(p, 1500);
        ok(await visibles(p, '#rLista [data-rx]') === 2, 'reservas: al cambiar de bandeja a mano se suelta el estado de otra (2 por revisar)');
      }
      await t.foto('qa18_tal_reservas_' + ancho);
      // 1.8.22 Clientes
      await tab(p, 'clientes'); await espera(p, 2500); await t.sinModales(p);
      const nc = await visibles(p, '#cLista [data-cl]'); ok(nc >= 10, ancho + ' clientes: ' + nc);
      if (ancho === 360) await probar(p, '#fxCli', '#cLista [data-cl]', [[[['Cuenta', 'Con app']], 0], [[['Cuenta', 'Sin app']], nc], [[], 1, 'rosa'], [[], 1, '56912121212']], 'clientes');
      await t.foto('qa18_tal_clientes_' + ancho);
      // 1.8.23 Más → Órdenes (3 < 6: sin barra), Caja, Repuestos
      await tab(p, 'mas'); await espera(p, 1500); await t.sinModales(p);
      await sec(p, 'ordenes'); await espera(p, 2000);
      ok(await visibles(p, '[data-oid]') === 3 && await p.evaluate(() => document.querySelector('#fxOrd').hidden), ancho + ' órdenes: 3, barra escondida (menos de 6)');
      await t.foto('qa18_tal_ordenes_' + ancho);
      await t.sinModales(p); await tab(p, 'mas'); await espera(p, 800);
      await sec(p, 'caja'); await espera(p, 2000);
      ok(await visibles(p, 'li[data-k]') === 6, ancho + ' caja: 6 cobros');
      if (ancho === 360) {
        await probar(p, '#fxKaja', 'li[data-k]', [[[['Medio', 'Efectivo']], 3], [[['Medio', 'Transferencia']], 2], [[['Medio', 'Tarjeta']], 1], [[['Tipo', 'Orden']], 2], [[['Tipo', 'Mostrador']], 4],
          [[['Medio', 'Efectivo'], ['Tipo', 'Mostrador']], 2], [[], 1, 'elena']], 'caja');
        await chip(p, '#fxKaja', 'Orden', 'Mayor monto'); const m1 = await p.evaluate(() => document.querySelector('li[data-k] b').textContent); ok(/30\.000/.test(m1), 'caja · Mayor monto primero $30.000 → ' + m1); await limpiar(p, '#fxKaja');
      }
      await t.foto('qa18_tal_caja_' + ancho);
      await t.sinModales(p); await tab(p, 'mas'); await espera(p, 800);
      await sec(p, 'stock'); await espera(p, 2000);
      ok(await visibles(p, 'li[data-rp]') === 6, ancho + ' repuestos: 6');
      if (ancho === 360) {
        await probar(p, '#fxRep', 'li[data-rp]', [[[['Stock', 'Sin stock']], 1], [[['Stock', 'Por pedir']], 2], [[['Stock', 'OK']], 3], [[['En tu tienda', 'No']], 6], [[['Proveedor', 'Sin proveedor']], 6], [[], 1, 'grasa']], 'repuestos');
        await chip(p, '#fxRep', 'Orden', 'Menos stock'); const r1 = await p.evaluate(() => document.querySelector('li[data-rp] b').textContent); ok(r1 === 'Cámara 29', 'repuestos · Menos stock primero Cámara 29 → ' + r1); await limpiar(p, '#fxRep');
      }
      await t.foto('qa18_tal_repuestos_' + ancho);
      await t.sinModales(p);
    }
    // Usadas, Pasaportes, Garantías y Planes: abren sin errores (con menos de 6 la barra no se ve)
    for (const m of ['usadas', 'pasaporte', 'garantias', 'planes']) { await t.sinModales(p); await tab(p, 'mas'); await espera(p, 800); await sec(p, m); await espera(p, 1800);
      ok(await p.evaluate(() => !document.querySelector('.err')), 'más · ' + m + ' abre sin error'); await t.foto('qa18_tal_' + m + '_360'); }
    await t.sinModales(p);
    // Órdenes con 6: aparece la barra y filtra por estado
    for (const n of ['Lalo', 'Memo', 'Nico']) await R(0, n + ' Lo', '+5698' + n.length + '000000', 'Frenos', 'esperando_repuesto', 'pagado');
    await p.setViewportSize({ width: 360, height: 780 }); await p.reload(); await espera(p, 3000); await t.sinModales(p);
    await tab(p, 'mas'); await espera(p, 1500); await sec(p, 'ordenes'); await espera(p, 2000);
    await probar(p, '#fxOrd', '[data-oid]', [[[['Estado', 'Esperando repuesto']], 3], [[['Estado', 'Lista']], 1], [[['Servicio', 'Frenos']], 4], [[], 1, 'elena']], 'órdenes (6)');
    await t.foto('qa18_tal_ordenes6_360');
    // 1.8.24 Admin
    await t.sim.crearUsuario('taller2@x.cl', 'clave123', { rol: 'taller', taller_nombre: 'Bici Sur', nombre: 'Sur' });
    await su("update public.talleres set premium_hasta = now() - interval '1 day', comuna = 'Providencia' where nombre = 'Bici Sur'");
    await t.sim.crearUsuario('socio@x.cl', 'clave123', { rol: 'taller', taller_nombre: 'Taller Socia', nombre: 'Sofía' }); await su("update public.perfiles set rol = 'socio', taller_id = null where email = 'socio@x.cl'").catch((e) => console.log('socio', e.message)); await su("delete from public.talleres where nombre = 'Taller Socia'").catch((e) => console.log('del', e.message));
    await t.sim.crearUsuario('eva@x.cl', 'clave123', { rol: 'taller', taller_nombre: 'Taller Eva', nombre: 'Eva Equipo' });
    await su("update public.perfiles set rol = 'equipo', taller_id = $1 where email = 'eva@x.cl'", [T]); await su("delete from public.talleres where nombre = 'Taller Eva'");
    const a = await t.nuevo(); const pa = a.page; await pa.setViewportSize({ width: 360, height: 780 });
    await entrar(t, pa, 'socio@x.cl', 'clave123'); await pa.goto(t.base + '/admin/'); await espera(pa, 3000); await t.sinModales(pa);
    if (!/\/admin\//.test(pa.url())) console.log('admin → ' + pa.url() + ' (el admin va al CM: se prueba con un socio si existe)');
    else {
      await tab(pa, 'talleres'); await espera(pa, 2500);
      ok(await visibles(pa, '[data-ta]') === 2, 'admin talleres: 2');
      await probar(pa, '#fxTal', '[data-ta]', [[[['Plan', '⭐ Premium']], 1], [[['Plan', 'Gratis']], 1], [[['Comuna', 'Ñuñoa']], 1], [[], 1, 'sur']], 'admin talleres');
      await t.foto('qa18_tal_admin_360', pa);
      await tab(pa, 'clientes'); await espera(pa, 2500);
      const nu = await visibles(pa, '#cLista [data-cl]'); ok(nu >= 1, 'admin usuarios: ' + nu);
      const ot = await chips(pa, '#fxCli', 'Taller'); ok(ot.includes('Bici Ana') && ot.includes('Bici Sur'), 'admin usuarios · Taller ofrece todos → ' + ot.join('/'));
      await probar(pa, '#fxCli', '#cLista [data-cl]', [[[['Rol', 'Equipo']], 1], [[['Rol', 'Clientes']], nu - 1], [[['Taller', 'Bici Sur']], 0], [[['Taller', 'Bici Ana'], ['Rol', 'Equipo']], 1], [[], 1, 'eva']], 'admin usuarios');
      await t.foto('qa18_tal_admin_us_360', pa);
    }
  } catch (e) { console.log('ERROR', e.stack); f++; await t.foto('qa18_tal_error'); }
  const err = t.errores.filter((x) => !/401|db_version|favicon|ERR_TUNNEL/.test(x));
  ok(!err.length, 'sin errores de consola' + (err.length ? ': ' + err.slice(0, 6).join(' | ') : ''));
  await t.cerrar(); console.log(f ? f + ' FALLAS' : 'TODO OK'); process.exit(f ? 1 : 0);
})();
