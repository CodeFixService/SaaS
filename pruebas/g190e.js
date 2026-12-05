// G190 e (cadena 5/6) 🖨️ material de venta en docs/venta/. Uso: node g190e.js   (FALLA con lo viejo: la carpeta no existía)
// 1) 3 afiches A4 (Reservaki, BiciTaller, CodeFix con las 5 apps): QR ya incrustados (sin internet), caben en UNA hoja A4 y no se cortan.
// 2) index.html: links a los 3 afiches + mensaje general + 3 textos por app (15), sin scroll lateral a 360 px.
// 3) Nada personal ni promesas que no existan: sin correo/nombre de Josué, sin precios fijos en los afiches, sin "no hay devolución".
// 4) Si hay jsqr + pngjs (npm i --no-save jsqr@1.4.0 pngjs@7.0.0 en esta carpeta), además LEE cada QR y revisa su URL.
const fs = require('fs'); const { chromium } = require('playwright');
const V = '/home/user/SaaS/docs/venta/';
let fallas = 0;
const ok = (c, m) => { if (!c) { fallas++; console.log('FALLA: ' + m); } else console.log('ok', m); };
let jsQR = null, PNG = null; try { jsQR = require('jsqr'); PNG = require('pngjs').PNG; } catch (e) { console.log('(sin jsqr/pngjs: no se leen los QR)'); }
const ESPERA = { reservaki: ['barberia/registro/'], bicitaller: ['taller/n/'],
  codefix: ['aplicaciones/', 'barberia/registro/', 'emprendedor/#crear', 'taller/n/', 'estacionamiento/'] };
(async () => {
  const b = await chromium.launch();
  for (const [n, urls] of Object.entries(ESPERA)) {
    const f = V + 'afiche-' + n + '.html';
    ok(fs.existsSync(f), n + ': existe el afiche'); if (!fs.existsSync(f)) continue;
    const h = fs.readFileSync(f, 'utf8');
    const qrs = h.match(/<div class="qr" data-app="[a-z]+" data-ruta="[^"]*"><svg[\s\S]*?<\/svg><\/div><!--\/qr-->/g) || [];
    ok(qrs.length === urls.length, n + ': ' + urls.length + ' QR incrustados (hay ' + qrs.length + ')');
    ok(!/<script\s+src|https:\/\/fonts\./.test(h), n + ': sin archivos de afuera (imprime sin internet)');
    ok(!/\$\s?\d/.test(h.replace(/<svg[\s\S]*?<\/svg>/g, '')), n + ': sin precios fijos (cambian en el CM)');
    const p = await b.newPage({ viewport: { width: 900, height: 1300 } });
    await p.goto('file://' + f);
    const m = await p.evaluate(() => { const h = document.querySelector('.hoja'); return { alto: h.clientHeight, cont: h.scrollHeight, ancho: h.clientWidth }; });
    ok(m.cont <= m.alto + 1 && Math.abs(m.alto / m.ancho - 297 / 210) < 0.01, n + ': cabe en la hoja A4 (' + m.cont + ' ≤ ' + m.alto + ')');
    const pdf = await p.pdf({ format: 'A4', printBackground: true, preferCSSPageSize: true });
    ok((pdf.toString('latin1').match(/\/Type\s*\/Page[^s]/g) || []).length === 1, n + ': imprime en 1 sola hoja');
    if (jsQR) {
      const loc = p.locator('.qr'); const leidas = [];
      for (let i = 0; i < await loc.count(); i++) { const img = PNG.sync.read(await loc.nth(i).screenshot()); const r = jsQR(new Uint8ClampedArray(img.data), img.width, img.height); leidas.push(r ? r.data : ''); }
      urls.forEach((u, i) => { const [w, ...r] = u.split('/'); ok(new RegExp('^https://' + w + '\\.[a-z0-9.-]+/' + r.join('/').replace(/[#.]/g, '\\$&') + '$').test(leidas[i]), n + ': QR ' + (i + 1) + ' se lee → ' + w + '/' + r.join('/')); });
    }
    const c = await b.newPage({ viewport: { width: 360, height: 700 } }); await c.goto('file://' + f);
    ok(await c.evaluate(() => document.documentElement.scrollWidth <= 360), n + ': a 360 px sin scroll lateral');
    await p.close(); await c.close();
  }
  const fi = V + 'index.html'; ok(fs.existsSync(fi), 'index.html existe');
  if (fs.existsSync(fi)) {
    const p = await b.newPage({ viewport: { width: 360, height: 700 } }); await p.goto('file://' + fi);
    const r = await p.evaluate(() => ({ af: [...document.querySelectorAll('.afiches a')].map((a) => a.getAttribute('href')), txt: document.querySelectorAll('.txt pre').length,
      apps: [...document.querySelectorAll('#apps .app')].map((s) => s.id + ':' + s.querySelectorAll('pre').length), sinLink: [...document.querySelectorAll('#apps pre')].filter((x) => /\{link\}/.test(x.textContent)).length,
      w: document.documentElement.scrollWidth }));
    ok(['afiche-reservaki.html', 'afiche-bicitaller.html', 'afiche-codefix.html'].every((x) => r.af.includes(x) && fs.existsSync(V + x)), 'index enlaza los 3 afiches');
    ok(r.apps.length === 5 && r.apps.every((x) => x.endsWith(':3')) && r.txt === 16, '3 textos por app (5 apps) + mensaje general: ' + r.apps.join(' '));
    ok(r.sinLink === 0, 'todos los {link} reemplazados');
    ok(r.w <= 360, 'index a 360 px sin scroll lateral');
    await p.close();
  }
  const todo = (fs.existsSync(V) ? fs.readdirSync(V) : []).map((x) => fs.readFileSync(V + x, 'utf8')).join('\n');
  ok(!/@gmail|Josu[eé]/i.test(todo.replace(/[a-z]+\.workers\.dev/g, '')), 'sin correo ni nombre de Josué en el material (fuera de la cuenta workers.dev de los links)');
  ok(!/no hay devoluci/i.test(todo), 'sin "no hay devolución" (choca con el retracto)');
  ok(/^docs\/venta\/\*\.mjs$/m.test(fs.readFileSync('/home/user/SaaS/.assetsignore', 'utf8')), 'generar.mjs no se publica (.assetsignore)');
  await b.close();
  console.log(fallas ? '❌ ' + fallas + ' falla(s)' : '✅ G190 e OK'); process.exit(fallas ? 1 : 0);
})();
