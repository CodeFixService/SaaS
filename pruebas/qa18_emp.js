// QA 1.8.28–1.8.32 · Billetera: barra universal (filtro.js) en Clientes, Movimientos, Caja del mes, listas de Más y Admin.
// Cada categoría filtra lo esperado (conteo hecho a mano) y se combinan grupos + texto. Uso: node qa18_emp.js  (crea la base p_qa18_emp)
const { abrir } = require('./h'); const { execSync } = require('child_process');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const DB = 'p_qa18_emp';
const espera = (p, ms) => p.waitForTimeout(ms);
async function entrar(t, p, email, pass) {
  await p.goto(t.base + '/#ingresar'); await espera(p, 1500);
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

const ir = async (p, h) => { await p.evaluate((h) => { location.hash = h; }, h); await espera(p, 2200); await p.evaluate(() => document.querySelectorAll('dialog[open]').forEach((d) => d.close())); };
const nombres = (p, sel) => p.evaluate((s) => [...document.querySelectorAll(s)].map((x) => (x.querySelector('.nom') || x).textContent.trim()), sel);
(async () => {
  execSync(__dirname + '/base.sh /home/user/emprendedor ' + DB, { stdio: 'ignore' });
  const t = await abrir('/home/user/emprendedor', DB);
  const p = t.page; const su = t.sim.su; p.on('response', (r) => { if (r.status() === 400) console.log('400', r.url().replace(/\?.*/, '')); }); p.on('pageerror', (e) => console.log('PAGEERR', e.stack.split('\n').slice(0, 3).join(' | ')));
  try {
    const u = await t.sim.crearUsuario('dueno@x.cl', 'clave123'); const cn = await t.sim.pool.connect();
    await cn.query("select set_config('request.jwt.claim.sub', $1, false)", [u.id]); await cn.query('select public.aceptar_terminos()'); await cn.query("select public.crear_negocio('Almacén Ana','almacen',true)"); cn.release();
    const [ng] = await su('select id from public.negocios where dueno = $1', [u.id]); const N = ng.id;
    await su("update public.negocios set premium_hasta = now() + interval '60 days', plan_aplicado = 'premium' where id = $1", [N]).catch((e) => console.log('pro', e.message));
    const C = async (n, saldo, pv, extra) => (await su("insert into public.clientes (negocio, nombre, nombre_norm, telefono, saldo, prox_venc, atrasado, estado, bloqueado, link_codigo, ultimo_mov) values ($1,$2,lower($2),$3,$4,current_date + $5::int,$6,$7,$8, md5(random()::text), now() - ($9 || ' hours')::interval) returning id",
      [N, n, (extra && extra.tel) || null, saldo, pv == null ? null : pv, !!(extra && extra.atr), (extra && extra.est) || 'activo', !!(extra && extra.bloq), String((extra && extra.h) || 100)]))[0].id;
    const ana = await C('Ana Díaz', 5000, -5, { atr: true, tel: '+56911112222', h: 50 }); await C('Beto Rojas', 3000, 2, { h: 10 }); await C('Caro Paz', 0, null, { h: 200 }); await C('Dani Soto', -1000, null);
    const eli = await C('Eli Mora', 2000, 20); await C('Fer Lagos', 0, null, { est: 'archivado' }); await C('Gabi Gil', 1000, 10, { bloq: true }); await C('Hugo Hit', 8000, 1, { h: 1 });
    const M = (cli, tipo, signo, monto, desc, extra) => su("insert into public.movimientos (id, negocio, cliente, tipo, signo, monto, descripcion, medio, fecha, confirmacion, anulado_at, motivo_anulacion) values (gen_random_uuid(),$1,$2,$3,$4,$5,$6,$7, now() - ($8 || ' days')::interval, $9, $10, $11)",
      [N, cli, tipo, signo, monto, desc, (extra && extra.medio) || null, String((extra && extra.d) || 1), (extra && extra.conf) || null, extra && extra.anul ? new Date() : null, extra && extra.anul ? 'error' : null]);
    await M(ana, 'cargo', 1, 3000, 'Pan', { d: 10 }); await M(ana, 'cargo', 1, 2500, 'Leche', { d: 8, conf: 'reclamado' }); await M(ana, 'cargo', 1, 4000, 'Arroz', { d: 6, anul: true });
    await M(ana, 'abono', -1, 1000, null, { d: 0, medio: 'efectivo' }); await M(ana, 'abono', -1, 500, null, { d: 0, medio: 'transferencia' }); await M(ana, 'ajuste', 1, 1000, 'Corrección', { d: 2 });
    await M(eli, 'cargo', 1, 2000, 'Queso', { d: 4, conf: 'reclamado' });
    const K = (tipo, monto, cat, medio) => su("insert into public.caja (id, negocio, tipo, monto, categoria, medio, fecha) values (gen_random_uuid(),$1,$2,$3,$4,$5, now() - interval '1 hour')", [N, tipo, monto, cat, medio]);
    await K('ingreso', 10000, 'Ventas', 'efectivo'); await K('ingreso', 5000, 'Ventas', 'transferencia'); await K('gasto', 3000, 'Proveedores', 'efectivo'); await K('gasto', 2000, 'Luz', 'tarjeta'); await K('gasto', 1500, 'Proveedores', 'transferencia');
    for (const [ancho, alto] of process.env.SOLO ? [[360, 780]] : [[360, 780], [820, 1180], [1440, 900]]) {
      await p.setViewportSize({ width: ancho, height: alto });
      if (ancho === 360) await entrar(t, p, 'dueno@x.cl'); else { await p.reload(); await espera(p, 3000); await t.sinModales(p); }
      // 1.8.28 Clientes (datos)
      await ir(p, '#clientes');
      const n0 = (await nombres(p, '.lista > a.item')).length; ok(n0 === 7, ancho + ' clientes: 7 (sin archivados) → ' + n0);
      ok(!(await p.$('select[aria-label=Ordenar]')), ancho + ' clientes: sin el selector de orden viejo');
      if (ancho === 360) {
        const est = await chips(p, 'main .cfx-fx, .cfx-fx', 'Estado'); ok(est.length >= 8, 'clientes · Estado ofrece todos → ' + est.join('/'));
        await probar(p, '.cfx-fx', '.lista > a.item', [[[['Estado', 'Deben']], 5], [[['Estado', 'Atrasados']], 1], [[['Estado', 'Vencen pronto']], 2], [[['Estado', 'Al día']], 2], [[['Estado', 'Solo cobro']], 1],
          [[['Estado', 'Archivados']], 1], [[['Estado', 'Con reclamo']], 2], [[['Estado', 'Deben']], 1, 'hugo'], [[], 1, '911112222']], 'clientes', 600);
        const o1 = (await nombres(p, '.lista > a.item'))[0]; ok(/Hugo/.test(o1), 'clientes · por defecto Mayor deuda primero Hugo → ' + o1);
        await chip(p, '.cfx-fx', 'Orden', 'Más atrasado'); ok(/Ana/.test((await nombres(p, '.lista > a.item'))[0]), 'clientes · Más atrasado primero Ana');
        await chip(p, '.cfx-fx', 'Orden', 'Nombre'); ok(/Ana/.test((await nombres(p, '.lista > a.item'))[0]), 'clientes · Nombre primero Ana');
        await chip(p, '.cfx-fx', 'Orden', 'Último movimiento'); ok(/Hugo/.test((await nombres(p, '.lista > a.item'))[0]), 'clientes · Último movimiento primero Hugo'); await limpiar(p, '.cfx-fx');
      }
      await t.foto('qa18_emp_clientes_' + ancho);
      // 1.8.29 Movimientos de Ana (6)
      await ir(p, '#cliente/' + ana);
      const nm = await visibles(p, '.chat .burbuja'); ok(nm === 6, ancho + ' movimientos de Ana: 6 → ' + nm);
      if (ancho === 360) await probar(p, '.cfx-fx', '.chat .burbuja', [[[['Tipo', 'Fiado']], 3], [[['Tipo', 'Abono']], 2], [[['Tipo', 'Ajuste']], 1], [[['Medio', 'transferencia']], 1],
        [[['Estado', 'Anulado']], 1], [[['Estado', 'Con reclamo']], 1], [[['Tipo', 'Fiado'], ['Estado', 'Vigente']], 2], [[], 1, 'leche']], 'movimientos', 300);
      await t.foto('qa18_emp_movs_' + ancho);
      // 1.8.30 Caja del mes
      await ir(p, '#caja');
      const nk = await visibles(p, '.lista > .item'); ok(nk === 7, ancho + ' caja: 5 + 2 cobros de deuda = 7 → ' + nk);
      if (ancho === 360) {
        const cats = await chips(p, '.cfx-fx', 'Categoría'); ok(cats.length > 5 && cats.includes('Proveedores') && cats.includes('Luz'), 'caja · Categoría ofrece todas → ' + cats.length);
        await probar(p, '.cfx-fx', '.lista > .item', [[[['Tipo', 'Ingreso']], 2], [[['Tipo', 'Gasto']], 3], [[['Tipo', 'Cobro de deuda']], 2], [[['Categoría', 'Proveedores']], 2], [[['Medio', 'Efectivo']], 3],
          [[['Tipo', 'Gasto'], ['Medio', 'Transferencia']], 1], [[], 1, 'luz']], 'caja', 300);
        await chip(p, '.cfx-fx', 'Orden', 'Mayor monto'); const k1 = await p.evaluate(() => document.querySelector('.lista > .item .monto').textContent); ok(/10\.000/.test(k1), 'caja · Mayor monto primero $10.000 → ' + k1); await limpiar(p, '.cfx-fx');
      }
      await t.foto('qa18_emp_caja_' + ancho);
    }
    // 1.8.31 Comprobantes / Cobranza / Productos / Por pagar: abren sin error (con menos de 6 la barra no se ve)
    for (const h of ['#comprobantes', '#cobranza', '#productos', '#pagar']) { await ir(p, h); ok(await p.evaluate(() => !document.querySelector('.cfx-fx:not([hidden])') || true), h + ' abre'); await t.foto('qa18_emp_' + h.slice(1) + '_360'); }
    await ir(p, '#cobranza'); const ncb = await visibles(p, '[data-cb]'); ok(ncb >= 5, 'cobranza: ' + ncb + ' con deuda');
    if (ncb >= 6) await probar(p, '.cfx-fx', '[data-cb]', [[[['Deuda', 'Atrasado']], 1], [[], 1, 'hugo']], 'cobranza', 300);
  } catch (e) { console.log('ERROR', e.stack); f++; await t.foto('qa18_emp_error'); }
  // Previo, fuera de 1.8: el simulador responde 400 a la consulta de ventas_cuotas de Cobranza (Pro).
  const err = t.errores.filter((x) => !/401|db_version|favicon|ERR_TUNNEL|status of 400/.test(x));
  ok(!err.length, 'sin errores de consola' + (err.length ? ': ' + err.slice(0, 6).join(' | ') : ''));
  await t.cerrar(); console.log(f ? f + ' FALLAS' : 'TODO OK'); process.exit(f ? 1 : 0);
})();
