// G204 · Despega #28: el color que eliges para "Íconos y botón +" se respeta en el + (antes quedaba plomo con color de app en degradado).
// Como Despega: --brand-ink oscuro (core.js tinta). Sin base: carga solo el núcleo (ayuda.js) en una página en blanco. Uso: node g204.js [ruta de ayuda.js]
const path = require('path');
const { chromium } = require('playwright');
const AYUDA = process.argv[2] || path.join(__dirname, '..', 'nucleo', 'ayuda.js');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
(async () => {
  const b = await chromium.launch(); const p = await b.newPage();
  p.on('pageerror', (e) => console.log('  (error de página) ' + e.message));
  await p.setContent('<!doctype html><html style="--brand:#3b8ed8;--brand-ink:#0f172a"><body><nav class="cfx-barra"><button class="cfx-mas"><span>+</span></button></nav></body></html>');
  await p.addScriptTag({ path: AYUDA });
  const ink = (g) => p.evaluate((g) => { window.CFX_COLORES.pintar(g); return getComputedStyle(document.documentElement).getPropertyValue('--cfx-mas-ink').trim(); }, g);
  // 1) Despega #28: + blanco con degradado azul → rosado queda BLANCO (antes #333333, plomo).
  const blanco = await ink({ icono: '#ffffff', marca2: '#e27b8b' });
  ok(blanco === '#ffffff', 'el + blanco con degradado queda blanco: ' + blanco);
  // 2) Otro color elegido (amarillo) también se respeta con degradado (antes #4b3d06, café oscuro).
  const amarillo = await ink({ icono: '#facc15', marca2: '#e27b8b' });
  ok(amarillo === '#facc15', 'el + amarillo con degradado queda amarillo: ' + amarillo);
  // 3) No se rompe lo de antes: un color que casi no se ve sobre el botón se sigue corrigiendo, y sin color elegido el + se lee (3:1).
  const casi = await ink({ icono: '#3c8fd9' });
  const nada = await ink({ marca2: '#e27b8b' });
  const c = await p.evaluate((x) => [window.CFX_COLORES.contraste(x, '#3b8ed8'), window.CFX_COLORES.contraste(x, '#e27b8b')], nada);
  ok(casi !== '#3c8fd9' && Math.min(...c) >= 3, 'casi igual al botón se corrige (' + casi + ') y el + por defecto se lee (' + nada + ' ' + c.map((v) => v.toFixed(2)) + ')');
  await b.close(); console.log(f ? '✗ ' + f + ' fallaron' : '✓ G204 OK'); process.exit(f ? 1 : 0);
})();
