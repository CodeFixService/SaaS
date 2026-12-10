// G198 c · Parte 3/6 (Mi plan universal) · FALLA con lo viejo. Uso: node g198c.js   (sin base: sirve los archivos reales del núcleo)
// Despega #22 + #19 ↩️ + BiciTaller #19: "Mi plan" igual en las apps con la maqueta BiciTaller/Billetera: tu plan (+ uso) · Gratis y Premium
// lado a lado (cuál tienes) · abajo 🧩 Módulos: packs + cada módulo suelto. Ningún texto cortado letra a letra, de 320 px a PC, en oscuro.
const fs = require('fs');
const { chromium } = require('playwright');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const H = '/home/user/', N = H + 'saas/nucleo/';
const leer = (p) => { try { return fs.readFileSync(p, 'utf8'); } catch (e) { return ''; } };

// ---------- 1) Las 5 apps usan el mismo "Mi plan" del núcleo ----------
const APPS = [['Despega', 'aplicaciones/index.html'], ['Barbería', 'barberia/shared/perfil.js'], ['Billetera', 'emprendedor/js/app.js'],
  ['BiciTaller', 'taller/taller/taller.js'], ['Estaciona', 'estacionamiento/js/app.js']];
for (const [n, p] of APPS) ok(/CFX_PLAN\.pintar\(/.test(leer(H + p)), n + ': Mi plan usa CFX_PLAN.pintar (núcleo)');
for (const r of ['saas/admin', 'aplicaciones/shared', 'barberia/shared', 'emprendedor/js', 'taller/shared', 'estacionamiento/js']) {
  const a = leer(H + r + '/premium.js');
  if (a) ok(a === leer(N + 'premium.js'), r + '/premium.js = núcleo (sincronizado)');
}
// Billetera y BiciTaller (las maquetas) además muestran los módulos dentro de Mi plan; Billetera conserva su tabla Free/Pro.
ok(/modulos: esDueno\(\) &&/.test(leer(H + 'emprendedor/js/app.js')) && /comparar: comp/.test(leer(H + 'emprendedor/js/app.js')), 'Billetera: tabla Free/Pro + Módulos en Mi plan');
ok(/modulos: P\.dueno &&/.test(leer(H + 'taller/taller/taller.js')), 'BiciTaller: Módulos en Mi plan');

// ---------- 2) Se ve bien (320 / 384 / 1280 px, oscuro) ----------
(async () => {
  const b = await chromium.launch();
  const html = '<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><link rel="stylesheet" href="/n/tema.css">' +
    '<style>body{margin:0;background:#0f172a;color:#e5e7eb}main{padding:12px 16px}</style></head><body><main id="m"></main>' +
    ['seguro.js', 'iconos.js', 'premium.js', 'modulos.js'].map((s) => '<script src="/n/' + s + '"></script>').join('') + '</body></html>';
  const D = { activo: true, dueno: true, premium: true, descuento: 20, anual_meses: 10, prueba_dias: 7, cupones: false,
    packs: [{ clave: 'pack_basico', nombre: 'Básico', detalle: 'Para que vuelvan a comprarte', precio: 1393, lista: 1990, suelto: 2970, modulos: ['cupones', 'sellos', 'calificaciones'] },
      { clave: 'pack_completo', nombre: 'Completo', detalle: 'Todos los módulos, también los nuevos', precio: 2793, lista: 3990, suelto: 20790, destacado: true,
        modulos: ['chat', 'calificaciones', 'cupones', 'sellos', 'carrito', 'vender', 'estadisticas', 'equipo'] }],
    modulos: [['cupones', 'Cupones'], ['sellos', 'Tarjeta de sellos'], ['calificaciones', 'Calificaciones'], ['chat', 'Chat'], ['carrito', 'Recordar carrito'],
      ['vender', 'Para vender más por WhatsApp'], ['estadisticas', 'Estadísticas'], ['equipo', 'Equipo']].map(([c, n], i) =>
      ({ clave: c, nombre: n, detalle: 'Descripción del módulo ' + n + ' para tu negocio', precio: 990, lista: 990, vende: true, activo: i === 0, origen: 'pago', hasta: '2027-01-10', grupo: i === 0 ? 'tuyo' : 'disponible' })) };
  const CX = { config: { negocio: { mensual: 4900, anual: 39000 } }, ultimo: null };
  for (const [w, h] of [[320, 700], [384, 800], [1280, 900]]) {
    const ctx = await b.newContext({ viewport: { width: w, height: h }, colorScheme: 'dark' });
    await ctx.route('http://g198.test/**', (r) => {
      const p = new URL(r.request().url()).pathname;
      if (p === '/plan.html') return r.fulfill({ body: html, contentType: 'text/html; charset=utf-8' });
      const real = p.startsWith('/n/') ? N + p.slice(3) : null;
      if (!real || !fs.existsSync(real)) return r.fulfill({ status: 404, body: '' });
      r.fulfill({ body: fs.readFileSync(real), contentType: real.endsWith('.css') ? 'text/css; charset=utf-8' : 'application/javascript; charset=utf-8' });
    });
    const p = await ctx.newPage();
    await p.goto('http://g198.test/plan.html');
    const hay = await p.evaluate(([D, CX]) => {
      if (!window.CFX_PLAN) return false;
      const rpc = async (fn) => fn === 'cfx_modulos_tienda' ? D : fn === 'cfx_pago_estado' ? CX : null;
      window.CFX_PLAN.pintar(document.getElementById('m'), { rpc, plan: 'premium', hasta: '2028-04-13', nombre: 'Premium', dueno: true, pagar: () => {},
        uso: [{ t: 'Reservas online este mes', n: 1, de: 1000 }, { t: 'Servicios', n: 23, de: 60 }, { t: 'Clientes con cuenta', n: 1, de: null }],
        free: { nombre: 'Gratis', descripcion: 'Lo básico para recibir reservas online.', beneficios: ['Página de reservas con tu logo y colores', 'Hasta 30 reservas online al mes', 'Abono con comprobante y agenda con bloqueos'] },
        premium: { nombre: 'Premium', descripcion: 'Todo para hacer crecer tu taller.', beneficios: ['Reservas online casi ilimitadas (1000 al mes)', 'Hasta 10 mecánicos o recepción con su propia cuenta'] },
        comparar: [['Clientes activos', 50, '♾️']], modulos: { alCambiar: () => {} } });
      return true;
    }, [D, CX]);
    ok(hay, w + ' px: existe CFX_PLAN (núcleo premium.js)');
    if (!hay) { await ctx.close(); continue; }
    await p.waitForTimeout(400);
    const r = await p.evaluate(() => {
      const q = (s) => document.querySelector(s), t = (s) => (q(s) || {}).textContent || '';
      const planes = [...document.querySelectorAll('.cfxp-plan')];
      // ¿Alguna palabra quedó partida en 2 líneas?
      const malas = [];
      document.querySelectorAll('.cfxp h3, .cfxp h4, .cfxp p, .cfxp li, .cfxp button, .cfxp .cfxp-f, .cfxm h3, .cfxm p, .cfxm-chips span, .cfxm button').forEach((el) => {
        const tw = document.createTreeWalker(el, NodeFilter.SHOW_TEXT); let n;
        while ((n = tw.nextNode())) {
          const re = /[A-Za-zÁÉÍÓÚáéíóúñÑ$.\d]{3,}/g; let m;
          while ((m = re.exec(n.data))) {
            const g = document.createRange(); g.setStart(n, m.index); g.setEnd(n, m.index + m[0].length);
            if (new Set([...g.getClientRects()].map((x) => Math.round(x.top))).size > 1) malas.push(m[0]);
          }
        }
      });
      const fuera = [...document.querySelectorAll('.cfxp *')].filter((e) => e.getBoundingClientRect().right > innerWidth + 1 && e.getClientRects().length).map((e) => e.className || e.tagName).slice(0, 4);
      return { yo: t('[data-cfxp-yo]'), barras: document.querySelectorAll('[data-cfxp-yo] .cfxp-barra').length, planes: planes.length,
        free: planes[0] && planes[0].textContent, pro: planes[1] && planes[1].textContent, tuyo: planes.map((x) => x.classList.contains('cfxp-on')),
        lado: planes.length === 2 && Math.abs(planes[0].getBoundingClientRect().top - planes[1].getBoundingClientRect().top) < 2,
        mods: t('[data-cfxp-mods]'), packs: document.querySelectorAll('[data-cfxp-mods] .cfxm-pack').length, sueltos: document.querySelectorAll('[data-cfxp-mods] .cfxm-mod').length,
        orden: q('.cfxp-planes') && q('[data-cfxp-mods]') ? !!(q('.cfxp-planes').compareDocumentPosition(q('[data-cfxp-mods]')) & 4) : false,
        malas, fuera, scroll: document.documentElement.scrollWidth <= innerWidth + 1 };
    });
    ok(/Premium activo/.test(r.yo) && /Hasta el 13 de abril de 2028/.test(r.yo) && /Tu uso/.test(r.yo) && r.barras === 2 && /sin límite/.test(r.yo), w + ' px: tu plan con hasta cuándo y uso (barras; sin límite sin barra)');
    ok(r.planes === 2 && /Gratis/.test(r.free) && /Premium/.test(r.pro) && /\$4\.900/.test(r.pro) && /\$39\.000/.test(r.pro), w + ' px: Gratis y Premium con precio de cfx_pago_estado');
    ok(r.tuyo[0] === false && r.tuyo[1] === true && /Tu plan/.test(r.pro) && /Renovar/.test(r.pro), w + ' px: marca cuál tienes (Premium) y botón Renovar');
    ok(w < 600 ? !r.lado : r.lado, w + ' px: ' + (w < 600 ? 'uno bajo el otro' : 'lado a lado'));
    ok(/Módulos/.test(r.mods) && r.packs === 2 && r.sueltos === 8 && r.orden, w + ' px: abajo 🧩 Módulos con packs + cada módulo suelto');
    ok(!r.malas.length, w + ' px: ningún texto partido letra a letra' + (r.malas.length ? ' (' + [...new Set(r.malas)].slice(0, 6).join(', ') + ')' : ''));
    ok(r.scroll && !r.fuera.length, w + ' px: nada se sale del ancho' + (r.fuera.length ? ' (' + r.fuera.join(', ') + ')' : ''));
    if (w === 384) await p.screenshot({ path: '/tmp/claude-0/s/440752061548/scratchpad/g198c-384.png', fullPage: true }).catch(() => {});
    await ctx.close();
  }
  // Plan gratis: marca Gratis y el botón dice Pasar a Premium; sin dueño, no hay botón ni módulos.
  const ctx = await b.newContext({ viewport: { width: 360, height: 700 }, colorScheme: 'dark' });
  await ctx.route('http://g198.test/**', (r) => {
    const p = new URL(r.request().url()).pathname;
    if (p === '/plan.html') return r.fulfill({ body: html, contentType: 'text/html; charset=utf-8' });
    const real = N + p.slice(3);
    r.fulfill(fs.existsSync(real) ? { body: fs.readFileSync(real), contentType: real.endsWith('.css') ? 'text/css' : 'application/javascript' } : { status: 404, body: '' });
  });
  const p = await ctx.newPage(); await p.goto('http://g198.test/plan.html');
  const g = await p.evaluate(() => {
    if (!window.CFX_PLAN) return null;
    const m = document.getElementById('m');
    window.CFX_PLAN.pintar(m, { plan: 'free', nombre: 'Pro', pagar: () => {}, free: { beneficios: ['a'] }, premium: { mensual: 3000, beneficios: ['b'] } });
    const a = { yo: m.querySelector('[data-cfxp-yo]').textContent, on: [...m.querySelectorAll('.cfxp-plan')].map((x) => x.classList.contains('cfxp-on')), btn: (m.querySelector('[data-cfxp-pagar]') || {}).textContent };
    window.CFX_PLAN.pintar(m, { plan: 'free', dueno: false, noDueno: 'Pídele al dueño', modulos: {}, rpc: async () => ({}), free: {}, premium: {} });
    return Object.assign(a, { sinBtn: !m.querySelector('[data-cfxp-pagar]') && /Pídele al dueño/.test(m.textContent), sinMods: !m.querySelector('[data-cfxp-mods]') });
  });
  ok(g && /Plan Gratis/.test(g.yo) && g.on[0] && !g.on[1] && /Pasar a Pro/.test(g.btn), 'Free: marca Gratis y "Pasar a Pro"');
  ok(g && g.sinBtn && g.sinMods, 'Sin ser dueño: sin botón de pago ni módulos, con el aviso');
  await b.close();
  console.log(f ? '\n✗ ' + f + ' fallaron' : '\n✓ g198c OK');
  process.exit(f ? 1 : 0);
})();
