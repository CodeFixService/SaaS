// G198 b · Parte 2/6 (arreglos puntuales por app) · FALLA con lo viejo. Uso: node g198b.js   (sin base: sirve los archivos reales)
// BiciTaller #16: "Revisión de tu bici" (✓ Bien): ningún nombre se parte letra a letra ("Neumático/s"), de 320 px a PC.
// BiciTaller #17: "📋 Ingreso de la bici" con sus botones: el título se lee entero (nunca "Ingres/o de la/bici").
// Despega #14: el código del producto se encuentra en TODOS los buscadores, con o sin ceros (00025 = 0025 = 25).
// Despega #23: la píldora de la tienda sigue el horario: Abierto · Cierra pronto (≤ 10 min) · Cerrado · Abre pronto (≤ 10 min).
const fs = require('fs');
const { chromium } = require('playwright');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const T = '/home/user/taller/', D = '/home/user/Aplicaciones/', N = '/home/user/saas/nucleo/';
const leer = (p) => fs.readFileSync(p, 'utf8');
(async () => {
  const b = await chromium.launch();
  const archivos = {};
  const servir = async (ctx) => ctx.route('http://g198.test/**', (r) => {
    const p = new URL(r.request().url()).pathname.slice(1);
    if (archivos[p] != null) return r.fulfill({ body: archivos[p], contentType: 'text/html; charset=utf-8' });
    const real = p.startsWith('t/') ? T + p.slice(2) : p.startsWith('d/') ? D + p.slice(2) : p.startsWith('n/') ? N + p.slice(2) : null;
    if (!real || !fs.existsSync(real)) return r.fulfill({ status: 404, body: '' });
    r.fulfill({ body: fs.readFileSync(real), contentType: real.endsWith('.css') ? 'text/css; charset=utf-8' : 'application/javascript; charset=utf-8' });
  });
  // ¿Alguna palabra del elemento quedó partida en 2 líneas?
  const partidas = (p, sel) => p.evaluate((s) => {
    const malas = [];
    document.querySelectorAll(s).forEach((el) => {
      const w = document.createTreeWalker(el, NodeFilter.SHOW_TEXT); let n;
      while ((n = w.nextNode())) {
        const re = /[A-Za-zÁÉÍÓÚáéíóúñÑ]{2,}/g; let m;
        while ((m = re.exec(n.data))) {
          const r = document.createRange(); r.setStart(n, m.index); r.setEnd(n, m.index + m[0].length);
          const tops = new Set([...r.getClientRects()].map((x) => Math.round(x.top)));
          if (tops.size > 1) malas.push(m[0]);
        }
      }
    });
    return malas;
  }, sel);

  // ---------- BiciTaller #16 y #17 (320 px, 384 px y PC; oscuro) ----------
  const estiloR = (/<style>([\s\S]*?)<\/style>/.exec(leer(T + 'r/index.html')) || [])[1] || '';
  const ck = [['Frenos', 'bien'], ['Neumáticos', 'bien'], ['Dirección', 'bien'], ['Suspensión', 'bien'], ['Transmisión', 'ajuste'], ['Rodamientos', 'cambio']];
  archivos['r.html'] = '<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1"><link rel="stylesheet" href="/t/shared/app.css"><link rel="stylesheet" href="/t/shared/tema.css"><style>' + estiloR + '</style></head><body><main class="wrap">' +
    '<div class="card"><h2>🧾 Revisión de tu bici</h2><div class="check" id="check">' + ck.map(([n, v]) => '<div class="ck ' + v + '"><b>' + n + '</b> <span>✅ ' + (v === 'bien' ? 'Bien' : v === 'ajuste' ? 'Ajustar' : 'Cambiar') + '</span></div>').join('') + '</div></div></main></body></html>';
  // La fila real de taller.js (se arma igual que en la ficha de la reserva).
  const js = leer(T + 'taller/taller.js'), i0 = js.indexOf('<div class="card" id="dIngC">'), fila = i0 > 0 ? js.slice(i0, js.indexOf('</div>', js.indexOf('id="dDoc"')) + 6) : '';
  const filaHtml = fila.replace(/' \+\s*\(ingresoListo\(\)[\s\S]*?: ''\) \+\s*'/, '<button class="small ghost" id="dIng" type="button">＋ Completar</button>')
    .replace(/' \+ \(r\.servicio_nombre[\s\S]*?\) \+ '/, 'Orden de trabajo');
  ok(/Ingreso de la bici/.test(filaHtml) && /Completar/.test(filaHtml) && !/' \+/.test(filaHtml), '#17 se encontró la fila del ingreso en taller.js');
  archivos['ing.html'] = '<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1"><link rel="stylesheet" href="/t/shared/app.css"><link rel="stylesheet" href="/t/shared/tema.css"></head><body><main class="wrap">' + filaHtml + '<p class="sub">Sin ingreso</p></div></main></body></html>';
  for (const [w, h] of [[320, 640], [384, 800], [1280, 800]]) {
    const ctx = await b.newContext({ viewport: { width: w, height: h }, colorScheme: 'dark' }); await servir(ctx);
    const p = await ctx.newPage();
    await p.goto('http://g198.test/r.html'); await p.waitForTimeout(150);
    const m1 = await partidas(p, '#check .ck');
    ok(!m1.length, '#16 ' + w + ' px: revisión sin palabras partidas' + (m1.length ? ' (' + m1.join(', ') + ')' : ''));
    const dentro = await p.evaluate(() => [...document.querySelectorAll('#check .ck')].every((c) => c.scrollWidth <= c.clientWidth + 1));
    ok(dentro, '#16 ' + w + ' px: nada se sale de su cuadro');
    await p.goto('http://g198.test/ing.html'); await p.waitForTimeout(150);
    const m2 = await partidas(p, '#dIngC h2, #dIngC button');
    ok(!m2.length, '#17 ' + w + ' px: "Ingreso de la bici" y sus botones enteros' + (m2.length ? ' (partidas: ' + m2.join(', ') + ')' : ''));
    await ctx.close();
  }

  // ---------- Despega #14: código con o sin ceros ----------
  const ctx = await b.newContext({ viewport: { width: 320, height: 640 }, colorScheme: 'dark' }); await servir(ctx);
  const p = await ctx.newPage(); const errs = []; p.on('pageerror', (e) => errs.push(e.message));
  archivos['core.html'] = '<!doctype html><html><head></head><body><script src="/d/shared/core.js"></script></body></html>';
  await p.goto('http://g198.test/core.html'); await p.waitForTimeout(200);
  const cb = await p.evaluate(() => { const C = window.Core; if (!C || !C.codBuscar) return null; const t = (c, q) => C.codBuscar(c).includes(q);
    return { a: t('00025', '0025'), b: t('00025', '25'), c: t('00025', '00025'), d: t('25', '0025'), e: t('25', '00025'), f: !t('00025', '125'), g: t('AB-12', 'AB-12'), h: C.codBuscar(null) === '' }; });
  ok(cb && Object.values(cb).every(Boolean), '#14 Core.codBuscar: 00025 ↔ 0025 ↔ 25 se encuentran (y 125 no) ' + JSON.stringify(cb));
  const caja = leer(D + 'apps/caja/app.js');
  ok((caja.match(/Core\.codBuscar\(p\.codigo\)/g) || []).length >= 4, '#14 Caja: vender (cajón y lista), inventario y productos buscan por código');
  ok(/codBuscar\(codigos\[i\.clave\]\)/.test(leer(D + 't/index.html')), '#14 tienda pública (t/) busca por código con o sin ceros');
  const cat = leer(D + 'apps/catalogo/index.html');
  ok(/catalogo_codigos/.test(cat) && /accFx\(\(i\) => Core\.codBuscar\(codigos\[i\.clave\]\)\)/.test(cat), '#14 catálogo del cliente busca por código');
  ok(/catalogo_codigos[\s\S]{0,200}extra: Core\.codBuscar/.test(leer(D + 'index.html')), '#14 buscador universal (CFX_BUSCAR) encuentra productos por código');
  // CFX_CAJON (núcleo): busca también en "extra" (lo que no se ve).
  archivos['cj.html'] = '<!doctype html><html><head><link rel="stylesheet" href="/n/tema.css"></head><body><div id="c"></div><script src="/n/ui.js"></script></body></html>';
  await p.goto('http://g198.test/cj.html'); await p.waitForTimeout(200);
  const cj = await p.evaluate(async () => {
    if (!window.CFX_CAJON) return 'sin CFX_CAJON';
    const items = Array.from({ length: 9 }, (_, i) => ({ id: 'p' + i, t: 'Producto ' + i, sub: i === 3 ? 'Cód. 25' : '', extra: i === 3 ? '25 00025' : '' }));
    const cj = CFX_CAJON.montar(document.getElementById('c'), { titulo: 'Productos', items, buscar: 'Buscar', abierto: true });
    cj.abrir && cj.abrir();
    const inp = document.querySelector('#c input[type=search]'); if (!inp) return 'sin buscador';
    inp.value = '0025'; inp.dispatchEvent(new Event('input', { bubbles: true }));
    await new Promise((r) => setTimeout(r, 300));
    const vis = [...document.querySelectorAll('#c .cj-cuerpo [data-cj-id]')].map((e) => e.textContent.trim().slice(0, 12));
    return vis.join('|');
  });
  ok(/Producto 3/.test(cj) && !/Producto 1/.test(cj), '#14 cajón del núcleo: "0025" encuentra el producto con código 25 (' + cj + ')');
  ['saas/shared', 'Aplicaciones/shared', 'barberia/shared', 'emprendedor/js', 'taller/shared', 'estacionamiento/js'].forEach((d) => {
    if (!/x\.extra \|\| ''/.test(leer('/home/user/' + d + '/ui.js')) || !/horarioEstado/.test(leer('/home/user/' + d + '/vitrina.js'))) ok(false, 'núcleo sin sincronizar en ' + d);
  });

  // ---------- Despega #23: estado según horario (hora de Chile) ----------
  archivos['vt.html'] = '<!doctype html><html><head><link rel="stylesheet" href="/n/tema.css"></head><body><div id="perfil"></div><script src="/n/seguro.js"></script><script src="/n/vitrina.js"></script></body></html>';
  const H = 'Lun a Vie 9:00–19:00 · Sáb 10:00–14:00 · Dom 9:00–19:00';
  // Jueves 10/12/2026 en Chile (UTC−3 en verano).
  const cl = (hhmm) => '2026-12-10T' + hhmm + ':00-03:00';
  const casos = [['23:50', 'cerrado'], ['12:00', 'abierto'], ['18:55', 'cierra'], ['08:52', 'abre'], ['08:40', 'cerrado'], ['19:00', 'cerrado']];
  for (const [hora, esperado] of casos) {
    await p.clock.setFixedTime(new Date(cl(hora)));
    await p.goto('http://g198.test/vt.html'); await p.waitForTimeout(150);
    const r = await p.evaluate((h) => { const V = window.CodeFixVitrina; if (!V) return null;
      V.montar(document.getElementById('perfil'), { empresa: 'CodeFix', abierto: true, horario: h });
      const e = V.horarioEstado ? V.horarioEstado(h) : null;
      return { k: e && e.k, txt: [...document.querySelectorAll('.pf-pill')].map((x) => x.textContent.trim()).join(' | ') }; }, H);
    const txt = { cerrado: /Cerrado/, abierto: /^Abierto|\| ?Abierto|🟢\s*Abierto|Abierto$/, cierra: /Cierra pronto/, abre: /Abre pronto/ }[esperado];
    ok(r && r.k === esperado && txt.test(r.txt) && (esperado === 'abierto' || !/(^|\s)Abierto/.test(r.txt)), '#23 ' + hora + ' → ' + esperado + ' (' + (r && r.txt) + ')');
  }
  await p.clock.setFixedTime(new Date('2026-12-13T08:55:00-03:00'));  // domingo
  const dom = await p.evaluate((h) => window.CodeFixVitrina.horarioEstado(h), H);
  ok(dom && dom.k === 'abre' && dom.min === 5, '#23 domingo 8:55 → abre pronto en 5 min');
  const sin = await p.evaluate(() => { const V = window.CodeFixVitrina; const d = document.getElementById('perfil'); V.montar(d, { empresa: 'X', abierto: true, horario: 'cuando se pueda' }); return d.textContent; });
  ok(/Abierto/.test(sin), '#23 horario escrito a mano que no se entiende: queda "Abierto" como antes');
  const man = await p.evaluate((h) => { const d = document.getElementById('perfil'); window.CodeFixVitrina.montar(d, { empresa: 'X', abierto: false, horario: h }); return d.textContent; }, H);
  ok(/Cerrado ahora/.test(man), '#23 si el dueño la cerró a mano, manda "Cerrado" aunque sea horario de atención');
  ok(!errs.length, 'sin errores de página ' + errs.join(' | '));
  await b.close();
  console.log(f ? '\n✗ ' + f + ' fallas' : '\n✓ G198 b OK'); process.exit(f ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
