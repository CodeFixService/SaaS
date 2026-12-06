// G192 🧮 Calculadora FLOTANTE (núcleo 3.98, CFX_CALC.flotante): solo en la pantalla de venta, se arrastra con el dedo y queda ahí,
// desaparece al cambiar de pestaña/pantalla, "Usar" entrega el monto. Además revisa que Despega (Caja → Vender) y Billetera
// (Anotar fiado/abono y Venta o ingreso) la usen. FALLA con lo viejo (no existía flotante). Uso: node g191.js
const { chromium } = require('playwright');
const fs = require('fs');
const R = '/home/user/';
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
(async () => {
  // 1) Las apps la usan donde corresponde
  const caja = fs.readFileSync(R + 'Aplicaciones/apps/caja/app.js', 'utf8');
  ok(/CFX_CALC\.flotante\(\{ en: \$\('v-vender'\)/.test(caja), 'Despega: flotante atada a Caja → Vender');
  ok(/agregar\(\{ id: 'otro-' \+ Core\.uid\(\), nombre: 'Monto calculado'/.test(caja), 'Despega: "Usar" agrega el monto a la venta');
  const bil = fs.readFileSync(R + 'Emprendedor/js/app.js', 'utf8');
  ok((bil.match(/CFX_CALC\.flotante\(\{ en: pantalla/g) || []).length === 2, 'Billetera: flotante en Anotar y en Venta o ingreso');
  for (const r of ['Aplicaciones/shared/ui.js', 'Emprendedor/js/ui.js']) ok(fs.readFileSync(R + r, 'utf8').includes('function flotante('), r + ' sincronizado');

  // 2) Comportamiento en el navegador (teléfono 384×800)
  const b = await chromium.launch(); const p = await b.newPage({ viewport: { width: 384, height: 800 }, hasTouch: true });
  await p.route('http://prueba.local/', (r) => r.fulfill({ contentType: 'text/html', body: '<!doctype html><html><head></head><body></body></html>' }));
  await p.goto('http://prueba.local/');
  await p.setContent('<!doctype html><html><head></head><body><nav><button id="tV">Vender</button><button id="tR">Reporte</button></nav>' +
    '<section id="vV" style="height:300px">venta <b id="tot">0</b></section><section id="vR" style="display:none">reporte</section></body></html>');
  await p.addScriptTag({ path: R + 'SaaS/nucleo/iconos.js' }).catch(() => {});
  await p.addScriptTag({ path: R + 'SaaS/nucleo/ui.js' });
  ok(await p.evaluate(() => typeof (window.CFX_CALC && CFX_CALC.flotante) === 'function'), 'CFX_CALC.flotante existe');
  if (!f) {
    await p.evaluate(() => {
      document.getElementById('tV').onclick = () => { vV.style.display = ''; vR.style.display = 'none'; };
      document.getElementById('tR').onclick = () => { vV.style.display = 'none'; vR.style.display = ''; };
      window.F = CFX_CALC.flotante({ en: document.getElementById('vV'), id: 'prueba', alUsar: (n) => { document.getElementById('tot').textContent = n; } });
    });
    const B = '.cfx-calc-f';
    await p.waitForTimeout(100);
    ok(await p.isVisible(B), 'se ve en la pantalla de venta');
    const box = await p.locator(B).boundingBox();
    ok(box.x + box.width <= 384 && box.y + box.height <= 800 && box.width === 56, 'cabe en la pantalla (56 px, dentro de 384×800)');
    await p.click('#tR'); await p.waitForTimeout(450);
    ok(!(await p.isVisible(B)), 'desaparece al cambiar de pestaña');
    await p.click('#tV'); await p.waitForTimeout(450);
    ok(await p.isVisible(B), 'vuelve al volver a Vender');
    // arrastrar
    const a = await p.locator(B).boundingBox();
    await p.mouse.move(a.x + 28, a.y + 28); await p.mouse.down(); await p.mouse.move(a.x - 150, a.y - 200, { steps: 8 }); await p.mouse.up();
    await p.waitForTimeout(100);
    const c = await p.locator(B).boundingBox();
    ok(Math.abs(c.x - (a.x - 178)) < 4 && Math.abs(c.y - (a.y - 228)) < 4, 'se arrastra y queda donde se suelta');
    ok(!(await p.isVisible('dialog[open]')), 'arrastrar NO abre la calculadora');
    ok(await p.evaluate(() => !!localStorage.getItem('cfx-calc-flot-prueba')), 'recuerda dónde quedó');
    // tocar → calcular → Usar
    await p.click(B); await p.waitForTimeout(200);
    ok(await p.isVisible('dialog[open] .cfx-calc-k'), 'un toque abre la calculadora');
    ok(!(await p.isVisible(B)), 'con la calculadora abierta el botón no estorba');
    for (const k of ['1', '2', '0', '0', '*', '3']) await p.click('dialog[open] [data-k="' + k + '"]');
    await p.click('dialog[open] [data-usar]'); await p.waitForTimeout(400);
    ok(await p.textContent('#tot') === '3600', '"Usar" entrega el monto (1200 × 3 = ' + await p.textContent('#tot') + ')');
    ok(await p.isVisible(B), 'al cerrar vuelve el botón');
    // otra pantalla (se repinta): el elemento se va → el botón se quita solo
    await p.evaluate(() => document.getElementById('vV').remove()); await p.waitForTimeout(450);
    ok(await p.locator(B).count() === 0, 'se quita solo cuando la pantalla de venta deja de existir');
    // una nueva conserva la posición guardada
    await p.evaluate(() => { const s = document.createElement('section'); s.id = 'vV2'; s.textContent = 'x'; document.body.append(s); CFX_CALC.flotante({ en: s, id: 'prueba', alUsar() {} }); });
    await p.waitForTimeout(100);
    const e = await p.locator(B).boundingBox();
    ok(Math.abs(e.x - c.x) < 4 && Math.abs(e.y - c.y) < 4, 'al volver a la venta aparece donde lo dejaste');
    await p.screenshot({ path: '/tmp/claude-0/s/721487489223/scratchpad/g192.png' });
  }
  await b.close();
  console.log(f ? '✗ ' + f + ' fallas' : '✓ G192 todo bien'); process.exit(f ? 1 : 0);
})();
