// QA 1.8.1–1.8.14 · Despega: barra universal (filtro.js) en Pedidos (+ bandejas), Cupones, Caja (Vender, Productos, Inventario, Reporte, Gastos) y Fichas (Clientes).
// Cada categoría filtra lo esperado (conteo hecho a mano) y se combinan grupos + texto. Uso: node qa18_apl.js  (crea la base p_qa18_apl)
const { abrir } = require('./h'); const { execSync } = require('child_process');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const DB = 'p_qa18_apl';
const espera = (p, ms) => p.waitForTimeout(ms);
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


(async () => {
  execSync(__dirname + '/base.sh /home/user/Aplicaciones ' + DB, { stdio: 'ignore' });
  const t = await abrir('/home/user/Aplicaciones', DB);
  const p = t.page; const su = t.sim.su; const errs = [];
  p.on('pageerror', (e) => { errs.push(e.message); console.log('PAGEERR', e.stack.split('\n').slice(0, 3).join(' | ')); });
  try {
    const u = await t.sim.crearUsuario('tienda@x.cl', 'clave123', { tipo: 'negocio', empresa: 'Codex' });
    await su("insert into public.user_invites (email, nombre, role, negocio_id) values ('cli@x.cl','Ana','client',$1)", [u.id]);
    await t.sim.crearUsuario('cli@x.cl', 'clave123');
    await su('update public.profiles set terms_at = now()');
    const [{ id }] = await su("select id from public.profiles where email = 'tienda@x.cl'");
    const [{ id: cid }] = await su("select id from public.profiles where email = 'cli@x.cl'");
    await su("update public.profiles set slug = 'codex', telefono = '56912345678', plan = 'pro', pro_until = now() + interval '30 days' where id = $1", [id]);
    await su("update public.cfx_config set valor = valor || '{\"activo\": true}' where clave = 'modulos_venta'");
    await su("insert into public.cfx_modulos_negocio (negocio, modulo, origen, hasta) values ($1, 'cupones', 'pago', now() + interval '30 days') on conflict do nothing", [id]);
    // Pedidos: 8 activos + 3 de historial. Recibido 3 (2 despacho), Preparando 2, Listo 2, En camino 1 · Entregado 2, Cancelado 1.
    const P = (estado, entrega, total, h, dir) => su("insert into public.pedidos (negocio_id, cliente_id, lineas, subtotal, total, entrega, direccion, estado, created_at) values ($1,$2,'[{\"nombre\":\"Polera\",\"cant\":1,\"precio\":1000,\"subtotal\":1000,\"clave\":\"p1\"}]',$3,$3,$4,$5,$6, now() - ($7 || ' hours')::interval)",
      [id, cid, total, entrega, dir || (entrega === 'despacho' ? 'Av. Siempre Viva 742' : null), estado, String(h)]);
    await P('recibido', 'despacho', 5000, 1, 'Calle Lejana 1'); await P('recibido', 'despacho', 9000, 2); await P('recibido', 'retiro', 3000, 3);
    await P('preparando', 'retiro', 4000, 4); await P('preparando', 'despacho', 7000, 5); await P('listo', 'retiro', 2000, 6); await P('listo', 'retiro', 1500, 7);
    await P('en_camino', 'despacho', 6000, 8); await P('entregado', 'retiro', 1000, 30); await P('entregado', 'despacho', 2500, 40); await P('cancelado', 'retiro', 800, 50);
    // Cupones: 3 vigentes (1 sin fecha), 4 vencidos → 7.
    const CU = (c, pct, hasta, usos) => su("insert into public.cfx_descuentos (owner_id, codigo, porcentaje, hasta, usos) values ($1,$2,$3,$4,$5)", [id, c, pct, hasta, usos]);
    await CU('HOY10', 10, '2099-01-01', 3); await CU('SIEMPRE5', 5, null, 9); await CU('VERANO20', 20, '2099-02-01', 0);
    await CU('VIEJO1', 15, '2020-01-01', 1); await CU('VIEJO2', 30, '2020-01-02', 2); await CU('VIEJO3', 25, '2020-01-03', 0); await CU('VIEJO4', 50, '2020-01-04', 4);

    await p.setViewportSize({ width: 360, height: 740 });
    await p.goto(t.base + '/'); await espera(p, 1200);
    await p.evaluate(() => { localStorage.clear(); localStorage.setItem('cfx:tour:orbita-inicio', '1'); });
    await p.goto(t.base + '/'); await espera(p, 1200);
    await p.fill('input[type=email]:visible', 'tienda@x.cl'); await p.fill('input[type=password]:visible', 'clave123'); await p.press('input[type=password]:visible', 'Enter'); await espera(p, 3500);

    // ---------- Pedidos ----------
    await p.goto(t.base + '/apps/pedidos/'); await espera(p, 3500); await t.sinModales(p);
    ok(await visibles(p, '[data-ped]') === 8, 'pedidos: sin comprobantes abre Activos con 8 → ' + await visibles(p, '[data-ped]'));
    const est = (await chips(p, '#fxPed', 'Estado')).map((x) => x.replace(/^[^\p{L}]+/u, ''));
    ok(est.length >= 11 && ['Esperando pago', 'Comprobante por revisar', 'Recibido', 'Entregado', 'Expirado'].every((x) => est.includes(x)), 'pedidos · Estado ofrece los 10 estados con nombre ' + JSON.stringify(est));
    await probar(p, '#fxPed', '[data-ped]', [
      [[['Estado', 'Recibido']], 3], [[['Estado', 'Preparando']], 2], [[['Estado', 'Listo']], 2], [[['Estado', 'En camino']], 1],
      [[['Entrega', 'Despacho']], 4], [[['Entrega', 'Retiro en tienda']], 4], [[['Estado', 'Recibido'], ['Entrega', 'Despacho']], 2],
      [[['Estado', 'Recibido']], 1, 'lejana'], [[], 0, 'zzz']], 'pedidos');
    // Estado de otra bandeja → se pasa a Historial.
    await chip(p, '#fxPed', 'Estado', 'Entregado'); await espera(p, 2500);
    ok(await visibles(p, '[data-ped]') === 2 && await p.evaluate(() => document.querySelector('#filtros [data-f="historial"]').classList.contains('on')), 'pedidos · elegir Entregado se pasa a Historial → 2');
    await chip(p, '#fxPed', 'Estado', 'Cancelado'); await espera(p, 800);
    ok(await visibles(p, '[data-ped]') === 1, 'pedidos · Cancelado en Historial → 1');
    // Tocar la bandeja Activos a mano suelta el estado de Historial.
    await p.click('#filtros [data-f="activos"]'); await espera(p, 2500);
    ok(await visibles(p, '[data-ped]') === 8, 'pedidos · tocar Activos suelta "Cancelado" → 8');
    await limpiar(p, '#fxPed');
    // Orden: Mayor monto.
    await chip(p, '#fxPed', 'Orden', 'Mayor monto');
    const prim = await p.evaluate(() => { const v = [...document.querySelectorAll('[data-ped]')].find((x) => !x.classList.contains('cfx-fx-no') && x.getClientRects().length); return v && v.dataset.cfxMonto; });
    ok(prim === '9000', 'pedidos · Mayor monto primero $9.000 → ' + prim);
    await limpiar(p, '#fxPed');
    await t.foto('qa18-apl-pedidos', p);
    // Memoria (clave): recargar recuerda Estado=Listo.
    await chip(p, '#fxPed', 'Estado', 'Listo'); await p.reload(); await espera(p, 3500);
    ok(await visibles(p, '[data-ped]') === 2, 'pedidos · recargar recuerda Listo → 2');
    await limpiar(p, '#fxPed');

    // Cupones
    await p.click('nav.tabs button[data-v="cupones"]'); await espera(p, 2000);
    const cupN = await p.evaluate(() => document.querySelectorAll('#cupones [data-cup]').length);
    if (cupN) {
      await probar(p, '#fxCup', '#cupones [data-cup]', [[[['Estado', 'Vigente']], 3], [[['Estado', 'Vencido']], 4], [[['Estado', 'Sin vencimiento']], 1], [[], 1, 'verano']], 'cupones');
    } else ok(false, 'cupones: no se listan (' + await p.evaluate(() => [document.getElementById('cupLock').className, document.getElementById('cupPro').className, document.getElementById('cupones').innerText.slice(0, 80)].join(' / ')) + ') ' + JSON.stringify(await su('select public.cfx_modulo(\'cupones\') m')));

    // ---------- Caja ----------
    const uid = id; const hoy = new Date().toISOString().slice(0, 10);
    const prods = [
      { id: 'a', nombre: 'Coca 1L', precio: 1500, costo: 0, stock: 0, categoria: 'Bebidas', publicado: true },
      { id: 'b', nombre: 'Agua', precio: 800, costo: 0, stock: 2, categoria: 'Bebidas', publicado: true, foto: 'data:x' },
      { id: 'c', nombre: 'Jugo', precio: 1200, costo: 0, stock: 3, categoria: 'Bebidas' },
      { id: 'd', nombre: 'Papas', precio: 2000, costo: 0, stock: 10, categoria: 'Snacks', publicado: true },
      { id: 'e', nombre: 'Maní', precio: 900, costo: 0, stock: 20, categoria: 'Snacks', publicado: true },
      { id: 'f', nombre: 'Galletas', precio: 1100, costo: 0, stock: '', categoria: 'Snacks' },
      { id: 'g', nombre: 'Bolsa', precio: 100, costo: 0, stock: '' },
      { id: 'h', nombre: 'Envoltura regalo', precio: 3000, costo: 0, stock: '', tipo: 'servicio' }];
    const now = Date.now(); const V = (i, medio, precio, folio) => Object.assign({ id: 'v' + i, t: now - i * 60000, medio, items: [{ id: 'a', nombre: 'Coca 1L', precio, cant: 1 }] }, folio ? { boleta: { folio } } : {});
    const ventas = [V(1, 'efectivo', 1000), V(2, 'efectivo', 5000, '777'), V(3, 'efectivo', 1500), V(4, 'efectivo', 2000), V(5, 'transferencia', 3000), V(6, 'transferencia', 800), V(7, 'tarjeta', 1200)];
    const gastos = ['Luz', 'Agua', 'Arriendo', 'Internet', 'Gas', 'Proveedor pan', 'Bolsas'].map((c, i) => ({ id: 'g' + i, concepto: c, monto: (i + 1) * 1000, fecha: hoy }));
    await p.evaluate(([uid, prods, ventas, gastos]) => { localStorage.setItem('caja:migrado', '1'); localStorage.setItem('caja:' + uid + ':catalogoV35', 'true'); localStorage.setItem('caja:' + uid + ':productos', JSON.stringify(prods));
      localStorage.setItem('caja:' + uid + ':ventas', JSON.stringify(ventas)); localStorage.setItem('caja:' + uid + ':gastos', JSON.stringify(gastos)); }, [uid, prods, ventas, gastos]);
    await p.goto(t.base + '/apps/caja/'); await espera(p, 3500); await t.sinModales(p);
    const prodsVis = (s) => p.evaluate((s) => [...document.querySelectorAll(s)].filter((x) => x.getClientRects().length).length, s);
    ok((await chips(p, '#fxVen', 'Categoría')).length === 3, 'caja vender · Categoría: Todas + Bebidas + Snacks ' + JSON.stringify(await chips(p, '#fxVen', 'Categoría')));
    for (const [c, n] of [['Bebidas', 3], ['Snacks', 3]]) { await limpiar(p, '#fxVen'); await chip(p, '#fxVen', 'Categoría', c); ok(await prodsVis('#prods .prod[data-id]') === n, 'caja vender: Categoría=' + c + ' → ' + await prodsVis('#prods .prod[data-id]') + ' (esperado ' + n + ')'); }
    await limpiar(p, '#fxVen'); await texto(p, '#fxVen', 'pap'); ok(await prodsVis('#prods .prod[data-id]') === 1, 'caja vender: "pap" → 1'); await texto(p, '#fxVen', '');
    await p.click('nav.tabs button[data-v="productos"]'); await espera(p, 1200);
    const LP = async (casos) => { for (const [pasos, n, q] of casos) { await limpiar(p, '#fxProd'); for (const [g, c] of pasos) await chip(p, '#fxProd', g, c); if (q) await texto(p, '#fxProd', q);
      const m = await p.evaluate(() => [...document.querySelectorAll('#listaProds .linea')].length); ok(m === n, 'caja productos: ' + pasos.map((x) => x.join('=')).join(' + ') + (q ? ' "' + q + '"' : '') + ' → ' + m + ' (esperado ' + n + ')'); if (q) await texto(p, '#fxProd', ''); } await limpiar(p, '#fxProd'); };
    await LP([[[], 8], [[['Categoría', 'Bebidas']], 3], [[['En catálogo', 'Publicado']], 4], [[['En catálogo', 'No publicado']], 4], [[['Tipo', 'Servicio']], 1],
      [[['Stock', 'Agotado']], 1], [[['Stock', 'Bajo (3 o menos)']], 2], [[['Stock', 'Con stock']], 2], [[['Stock', 'Sin control de stock']], 3], [[['Foto', 'Con foto']], 1],
      [[['Categoría', 'Snacks'], ['Stock', 'Con stock']], 2], [[['Categoría', 'Bebidas']], 1, 'jugo']]);
    // Inventario
    const IV = async (c, n) => { await limpiar(p, '#fxInv'); if (c) await chip(p, '#fxInv', 'Stock', c); const m = await p.evaluate(() => [...document.querySelectorAll('#invLista > .linea')].length); ok(m === n, 'caja inventario: Stock=' + (c || 'todos') + ' → ' + m + ' (esperado ' + n + ')'); };
    await IV('', 5); await IV('Agotado', 1); await IV('Bajo (3 o menos)', 2); await IV('Con stock', 2); await limpiar(p, '#fxInv');
    // Reporte
    await p.click('nav.tabs button[data-v="reporte"]'); await espera(p, 1200);
    await probar(p, '#fxRep', '#r-lista [data-venta]', [[[], 7], [[['Medio de pago', 'Efectivo']], 4], [[['Medio de pago', 'Transferencia']], 2], [[['Medio de pago', 'Tarjeta']], 1],
      [[['Boleta SII', 'Con folio']], 1], [[['Medio de pago', 'Efectivo'], ['Boleta SII', 'Sin folio']], 3], [[], 1, '777']], 'caja reporte');
    // Finanzas → gastos
    await p.click('nav.tabs button[data-v="finanzas"]'); await espera(p, 1200);
    await probar(p, '#fxGas', '#fGastos [data-gasto]', [[[], 7], [[], 1, 'arriendo'], [[], 1, 'agua'], [[], 0, 'zzz']], 'caja gastos');
    await t.foto('qa18-apl-caja', p);

    // ---------- Fichas: Clientes ----------
    const cl = [['Ana', '56911111111', 'VIP'], ['Beto', '56922222222', 'VIP'], ['Caro', '56933333333', 'Mayorista'], ['Dani', '56944444444', 'Mayorista'], ['Eli', '56955555555', ''], ['Fer', '', ''], ['Gabi', '56977777777', '']]
      .map(([n, tel, tag], i) => ({ id: 'c' + i, nombre: n, tel, tag }));
    await p.evaluate(([uid, cl]) => { localStorage.setItem('fichas:migrado', '1'); localStorage.setItem('fichas:' + uid + ':clientes', JSON.stringify(cl)); }, [uid, cl]);
    await p.goto(t.base + '/apps/fichas/#clientes'); await espera(p, 3500); await t.sinModales(p);
    await p.evaluate(() => { const b = document.querySelector('[data-v="clientes"], [data-tab="clientes"]'); if (b) b.click(); }); await espera(p, 1000);
    await probar(p, '#fxCli', '#clientes [data-cli]', [[[], 8], [[['Etiqueta', 'VIP']], 2], [[['Etiqueta', 'Mayorista']], 2], [[['Tipo', 'Solo WhatsApp']], 7], [[['Tipo', 'Con la app']], 1], [[['WhatsApp', 'Sin WhatsApp']], 2],
      [[['Tipo', 'Solo WhatsApp'], ['WhatsApp', 'Sin WhatsApp']], 1],
      [[['Etiqueta', 'VIP']], 1, 'beto'], [[], 1, '56955']], 'fichas clientes');
    await t.foto('qa18-apl-fichas', p);

    ok(!errs.length, 'sin errores de página ' + JSON.stringify(errs.slice(0, 3)));
  } catch (e) { console.log('✗ EXCEPCIÓN', e.stack); f++; }
  console.log(f ? 'FALLAS: ' + f : 'TODO OK'); await t.cerrar(); process.exit(f ? 1 : 0);
})();
