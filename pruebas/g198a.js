// G198 a · Parte 1/6 (núcleo visual) · FALLA con lo viejo. Uso: node g198a.js   (sin base: sirve los archivos reales del núcleo)
// BiciTaller #18 + Estaciona #1: globo rojo SOLO con avisos (0 = no se ve), arriba y en la barra de abajo, en las 6 (iconos.js + tema.css).
// Despega #21: color y degradado al tiro: lo de la última vez se pinta antes del primer cuadro (carga.js) y lo nuevo que aparece
//   (navegar, tocar un menú) sale YA con el degradado, sin pasar por el color liso (ayuda.js).
// CM #5: stock de Repuestos (BiciTaller) en su columna: mismo tamaño y centrado en todas las filas (aunque el nombre sea largo).
const fs = require('fs'), path = require('path');
const { chromium } = require('playwright');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const N = '/home/user/saas/nucleo/', T = '/home/user/taller/';
const APPS = { saas: 'shared', Aplicaciones: 'shared', barberia: 'shared', emprendedor: 'js', taller: 'shared', estacionamiento: 'js' };
(async () => {
  const b = await chromium.launch();
  const ctx = await b.newContext({ viewport: { width: 320, height: 640 }, colorScheme: 'dark' });
  const archivos = {};
  await ctx.route('http://g198.test/**', (r) => {
    const u = new URL(r.request().url()), p = u.pathname.slice(1);
    if (archivos[p] != null) return r.fulfill({ body: archivos[p], contentType: 'text/html' });
    const real = p.startsWith('n/') ? N + p.slice(2) : p.startsWith('t/') ? T + p.slice(2) : null;
    if (!real || !fs.existsSync(real)) return r.fulfill({ status: 404, body: '' });
    r.fulfill({ body: fs.readFileSync(real), contentType: real.endsWith('.css') ? 'text/css' : 'application/javascript' });
  });
  const p = await ctx.newPage(); const errs = []; p.on('pageerror', (e) => errs.push(e.message));

  // ---------- Globos (#18 BiciTaller / #1 Estaciona) ----------
  archivos['globos.html'] = '<!doctype html><html><head><link rel="stylesheet" href="/n/tema.css"><script src="/n/iconos.js"></script></head><body>' +
    '<header><a class="icon-btn" id="campana">🔔<i class="badge on" id="bA">0</i></a></header><main><span class="pill bad" id="stock">0</span></main>' +
    '<nav class="tabs"><button>Reservas<span class="badge" id="bR">0</span></button><button>Chat<i class="badge on" id="bC">3</i></button><button>Mensajes<i class="num" id="bN">0</i></button></nav></body></html>';
  await p.goto('http://g198.test/globos.html'); await p.waitForTimeout(300);
  const vis = (id) => p.evaluate((i) => { const e = document.getElementById(i); return getComputedStyle(e).display !== 'none'; }, id);
  ok(!(await vis('bR')) && !(await vis('bN')), '#18 barra de abajo: globo con 0 no se ve (Reservas / Mensajes)');
  ok(!(await vis('bA')), '#1 arriba: la campana con 0 no muestra globo');
  ok(await vis('bC'), 'con avisos (3) el globo SÍ se ve');
  ok(await vis('stock'), 'un 0 que es dato (.pill de stock) se sigue viendo');
  await p.evaluate(() => { document.getElementById('bC').textContent = '0'; document.getElementById('bR').textContent = '2'; });
  await p.waitForTimeout(150);
  ok(!(await vis('bC')) && await vis('bR'), 'al cambiar el número: 3 → 0 se esconde y 0 → 2 aparece');
  ok(Object.values(APPS).length === 6 && Object.entries(APPS).every(([r, d]) => /cfx-cero/.test(fs.readFileSync('/home/user/' + r + '/' + d + '/iconos.js', 'utf8')) &&
    /\.cfx-cero \{ display: none/.test(fs.readFileSync('/home/user/' + r + '/' + (r === 'estacionamiento' ? 'css' : r === 'emprendedor' ? 'css' : d) + '/tema.css', 'utf8'))), 'sincronizado en las 6 apps');

  // ---------- Colores (#21 Despega, en las 6) ----------
  // 1) Lo guardado se pinta ANTES de cualquier otro script (carga.js va en el <head> de las 6).
  archivos['col.html'] = '<!doctype html><html><head><script src="/n/carga.js"></script><script>window.__antes = { fondo: document.documentElement.style.getPropertyValue("--cfx-fondo"), m2: document.documentElement.style.getPropertyValue("--cfx-marca2"), deg: document.documentElement.classList.contains("cfx-col-deg") };</script></head><body></body></html>';
  await p.goto('http://g198.test/col.html');
  await p.evaluate(() => { const r = document.documentElement; r.style.setProperty('--brand', '#7c3aed'); r.style.setProperty('--cfx-fondo', '#101820'); r.style.setProperty('--cfx-marca2', '#ec4899'); r.classList.add('cfx-col-deg', 'cfx-col-fondo'); });
  await p.waitForTimeout(600);
  await p.reload(); await p.waitForTimeout(100);
  const antes = await p.evaluate(() => window.__antes);
  ok(antes.fondo === '#101820' && antes.m2 === '#ec4899' && antes.deg, '#21 al abrir: fondo y degradado de la última vez puestos antes del primer cuadro (' + JSON.stringify(antes) + ')');
  // 2) Lo nuevo que aparece sale YA con degradado (sin esperar 150 ms con el color liso).
  archivos['deg.html'] = '<!doctype html><html><head><meta name="theme-color" content="#000"><script src="/n/carga.js"></script><style>.p{background:var(--brand);color:#fff}</style></head><body><main id="m"><button class="p" id="b0">Uno</button></main><script src="/n/ayuda.js"></script></body></html>';
  await p.goto('http://g198.test/deg.html'); await p.waitForTimeout(800);
  const r1 = await p.evaluate(() => new Promise((listo) => {
    const L = window.CFX_COLORES; if (!L) return listo({ error: 'sin CFX_COLORES' });
    const m = L.oscuro() ? 'oscuro' : 'claro'; L.guardar(m, { marca2: '#ec4899' }, true); L.pintar();
    const viejo = !!document.getElementById('b0').dataset.cfxDeg;  // mismo cuadro que el cambio de color
    setTimeout(() => {  // más tarde (otra pantalla): aparece un botón nuevo
      const b = document.createElement('button'); b.className = 'p'; b.id = 'b1'; b.textContent = 'Nuevo';
      document.getElementById('m').appendChild(b);
      // Lo que se ve en el PRÓXIMO cuadro (requestAnimationFrame corre justo antes de pintarlo)
      requestAnimationFrame(() => listo({ viejo, nuevo: !!b.dataset.cfxDeg, img: getComputedStyle(b).backgroundImage.slice(0, 15) }));
    }, 400);
  }));
  ok(r1.viejo, '#21 al cambiar el color: el principal y el degradado se pintan en el MISMO cuadro');
  ok(r1.nuevo && /gradient/.test(r1.img), '#21 botón nuevo (navegar/tocar menú): ya trae el degradado en su primer cuadro (' + JSON.stringify(r1) + ')');
  const r2 = await p.evaluate(() => new Promise((listo) => {
    const b = document.getElementById('b0'); b.className = ''; // deja de ser del color de la app (p. ej. pestaña que se apaga)
    requestAnimationFrame(() => listo(!b.dataset.cfxDeg));
  }));
  ok(r2, '#21 al apagarse una pestaña su degradado se va en el mismo cuadro');
  ok(!errs.length, 'sin errores de JS (' + errs.slice(0, 2).join(' | ') + ')');

  // ---------- CM #5 · stock de Repuestos ----------
  const js = fs.readFileSync(T + 'taller/taller.js', 'utf8');
  ok(/<span class="pill tl-stock ' \+ \(x\.stock === 0/.test(js) && /'" title="Stock">' \+ x\.stock \+ '<\/span><div class="grow"><b>'/.test(js), 'CM #5 el stock va en su columna, antes del nombre (misma estructura en cada fila)');
  archivos['stock.html'] = '<!doctype html><html class="dark" data-theme="dark"><head><link rel="stylesheet" href="/t/shared/app.css"><link rel="stylesheet" href="/t/shared/tema.css"><script src="/t/shared/iconos.js"></script></head><body><ul class="list">' +
    [['Cable de cambio', 1], ['Cadena 10 velocidades para bici de ruta', 0], ['Cable de freno', 0], ['Cámara 29 x 2.10 válvula presta larga', 12], ['Parche', 120]].map(([n, s]) =>
      '<li><span class="pill tl-stock ' + (s ? 'ok' : 'bad') + '">' + s + '</span><div class="grow"><b>' + n + '</b><div class="sub">$3.000 · sin mínimo</div></div><button class="small ghost">➖</button><button class="small ghost">➕</button><button class="small ghost">✏️</button></li>').join('') + '</ul></body></html>';
  await p.goto('http://g198.test/stock.html'); await p.waitForTimeout(400);
  const cajas = await p.$$eval('.tl-stock', (l) => l.map((e) => { const r = e.getBoundingClientRect(), li = e.closest('li').getBoundingClientRect(); return { x: Math.round(r.left), w: Math.round(r.width), h: Math.round(r.height), centro: Math.round((r.top + r.bottom) / 2 - (li.top + li.bottom) / 2) }; }));
  const cortos = cajas.slice(0, 4);
  ok(new Set(cajas.map((c) => c.x)).size === 1, 'CM #5 todos los puntitos alineados en la misma columna (' + cajas.map((c) => c.x).join(',') + ')');
  ok(new Set(cortos.map((c) => c.w + 'x' + c.h)).size === 1 && cortos[0].w === cortos[0].h, 'CM #5 mismo tamaño y redondos (' + cortos.map((c) => c.w + 'x' + c.h).join(' ') + ')');
  ok(cajas.every((c) => Math.abs(c.centro) <= 1), 'CM #5 centrados en su fila (desfase ' + cajas.map((c) => c.centro).join(',') + ')');
  ok(await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth), 'CM #5 nada se sale a 320 px');
  await b.close();
  console.log(f ? '✗ ' + f + ' fallas' : '✓ todo OK'); process.exit(f ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
