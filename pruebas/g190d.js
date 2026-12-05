// G190 d (cadena 4/6) ⚠️ freno para cobrar + 🧾 resumen F29 en el CM. Uso: node g190d.js   (FALLA con el código viejo: sin aviso de RUT ni F29)
// 1) CM → Pagos: sin razón social/RUT en CFX_EMPRESA → tarjeta "⚠️ Antes de cobrar…" (no bloquea: la lista y los precios siguen). Con datos → no sale.
// 2) CM → 💰 Dinero → 🧾 F29 del mes: total, neto = total/1,19, IVA = total − neto, con/sin N° de boleta, solo aprobados del mes; 📥 Excel.
const { chromium } = require('playwright');
const S = '/home/user/SaaS/';
let fallas = 0;
const ok = (c, m) => { if (!c) { fallas++; console.log('FALLA: ' + m); } else console.log('ok', m); };
const hoy = new Date(), mesAnt = new Date(hoy.getFullYear(), hoy.getMonth() - 1, 15, 12);
const ym = (d) => d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0');
const PAGOS = [   // mes anterior: 11.900 con boleta + 5.950 sin boleta (+ uno de otro mes que NO cuenta)
  { id: '1', estado: 'aprobado', monto: 11900, resuelto: mesAnt.toISOString(), creado: mesAnt.toISOString(), boleta: '77', email: 'a@x.cl', periodo: 'mensual' },
  { id: '2', estado: 'aprobado', monto: 5950, resuelto: mesAnt.toISOString(), creado: mesAnt.toISOString(), email: 'b@x.cl', producto: 'agenda' },
  { id: '3', estado: 'aprobado', monto: 99999, resuelto: '2020-01-05T12:00:00Z', creado: '2020-01-05T12:00:00Z', email: 'c@x.cl', periodo: 'anual' }
];
const STUB = (lista) => `
  window.App = { esc: (s) => String(s == null ? '' : s).replace(/[&<>"']/g, (c) => '&#' + c.charCodeAt(0) + ';'), toast: (t) => { window.__toast = t; }, confirmar: async () => true,
    hace: () => 'hace 1 h', fCorta: (s) => s, rpc: async () => ({}),
    modal: (h) => { const d = document.createElement('div'); d.className = 'modal'; d.innerHTML = h; document.body.appendChild(d); d.close = () => d.remove(); return d; } };
  window.MisApps = { APPS: [{ id: 'barberia', nombre: 'Reservaki · Barbería', web: 'https://x' }], estado: { barberia: { conectado: true } }, preparar: async () => {},
    cliente: () => ({}), conectar: () => {},
    rpcDe: async (c, f, a) => f === 'cfx_dinero' ? { mes: { monto: 0, n: 0 }, anterior: { monto: 0 }, morosos: [], vencen: [] }
      : f === 'cfx_pagos_lista' ? JSON.parse(${JSON.stringify(JSON.stringify(lista))}).filter((g) => a.p_estado === 'todos' || g.estado === a.p_estado)
      : f === 'cfx_liberar' ? { activo: false } : f === 'cfx_mp_estado' || f === 'cfx_flow_estado' ? {} : f === 'cfx_mp_subs_admin' ? { items: [] } : null };
  window.CFX_RESPALDO = { excel: (n, h) => { window.__excel = { n, h }; } };`;
(async () => {
  const b = await chromium.launch(); const p = await b.newPage();
  for (const conRut of [false, true]) {
    await p.setContent('<!doctype html><html><body><div id="pg"></div><div id="din"></div></body></html>');
    await p.addScriptTag({ content: STUB(PAGOS) });
    await p.addScriptTag({ path: S + 'nucleo/empresa.js' });
    if (conRut) await p.evaluate(() => { const E = window.CFX_EMPRESA; window.CFX_EMPRESA = Object.assign({}, E, { lista: () => true }); });
    await p.addScriptTag({ path: S + 'admin/pagos.js' });
    await p.evaluate(() => window.PagosCentral.render(document.getElementById('pg')));
    await p.waitForTimeout(300);
    const t = await p.evaluate(() => document.getElementById('pg').innerText);
    if (!conRut) {
      ok(/Antes de cobrar: faltan los datos de tu empresa \(RUT\)/.test(t), 'Pagos: sin RUT → ⚠️ tarjeta "Antes de cobrar"');
      ok(/LANZAMIENTO/.test(t) && /Guardar en todas las apps/.test(t) && /Por revisar/.test(t), 'Pagos: avisa pero no bloquea (precios y lista siguen)');
    } else ok(!/Antes de cobrar/.test(t), 'Pagos: con razón social y RUT → sin aviso');
  }
  // 💰 Dinero → F29
  await p.addScriptTag({ path: S + 'admin/dinero.js' });
  await p.evaluate(() => window.DineroCM.montar(document.getElementById('din')));
  await p.waitForTimeout(200);
  ok(await p.$('#din [data-f29]') !== null, 'Dinero: botón 🧾 F29 del mes');
  const r = await p.evaluate((a) => window.DineroCM && window.DineroCM.f29 ? window.DineroCM.f29(a[0], a[1]) : null, [PAGOS, ym(mesAnt)]);
  ok(r && r.total === 17850 && r.neto === 15000 && r.iva === 2850 && r.n === 2 && r.con === 1 && r.sin === 1, 'F29: total 17.850, neto 15.000, IVA 2.850, 1 con y 1 sin boleta (otro mes no cuenta) ' + JSON.stringify(r && { t: r.total, n: r.neto, i: r.iva, c: r.con, s: r.sin }));
  const r2 = await p.evaluate((a) => window.DineroCM.f29([{ estado: 'pendiente', monto: 1000, creado: a + '-03' }, { estado: 'rechazado', monto: 2000, creado: a + '-03' }], a), ym(mesAnt)).catch(() => null);
  ok(r2 && r2.total === 0 && r2.n === 0, 'F29: pendientes y rechazados no cuentan');
  await p.click('#din [data-f29]').catch(() => {});
  await p.waitForTimeout(300);
  const tm = await p.evaluate(() => (document.querySelector('.modal #f29R') || {}).innerText || '');
  ok(/17\.850/.test(tm) && /15\.000/.test(tm) && /2\.850/.test(tm), 'F29: la ventana muestra total/neto/IVA del mes anterior');
  await p.click('.modal [data-f29x]').catch(() => {});
  const x = await p.evaluate(() => window.__excel || null);
  ok(x && /^f29-codefix-/.test(x.n) && x.h.Resumen[0].IVA === 2850 && x.h.Pagos.length === 2 && x.h.Pagos.some((g) => g['N° boleta'] === '77'), 'F29: 📥 Excel con Resumen y Pagos (N° boleta)');
  await b.close();
  console.log(fallas ? '✗ G190d: ' + fallas + ' falla(s)' : '✓ G190d: freno para cobrar + F29 OK');
  process.exit(fallas ? 1 : 0);
})();
