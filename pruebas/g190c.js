// G190 c ⚖️ Avisos legales que faltaban (parte 3/6). Uso: node g190c.js
// 1) BiciTaller p/: antes de pedir la ubicación a quien escanea, aviso "se le envía al dueño de esta bici para recuperarla",
//    y la ubicación se pide SOLO al tocar el botón (antes se pedía sola al abrir). 2) Privacidad de BiciTaller explica el rastreo.
// 3) Despega legal sin "no hay devolución"; Barbería/Billetera/Despega con retracto de 10 días como los términos v3; Billetera con aviso de 15 días.
const { chromium } = require('playwright');
const fs = require('fs');
const R = '/home/user/';
const leer = (f) => fs.readFileSync(R + f, 'utf8');
const malos = [];
const p = leer('Taller/p/index.html');
if (!/Al compartir tu ubicación se le envía al dueño de esta bici[^<]*para recuperarla/.test(p)) malos.push('Taller p/: falta el aviso antes de pedir la ubicación');
const js = p.split("$('bUbi').onclick = pedir;")[1] || '';
if (!js || /^\s*pedir\(\);/m.test(js)) malos.push('Taller p/: la ubicación se sigue pidiendo sola al abrir (sin tocar el botón)');
const dl = leer('Aplicaciones/apps/legal/index.html');
if (/no hay devolución/.test(dl)) malos.push('Despega legal: aún dice "no hay devolución"');
if (!/política de cada tienda y la Ley 19\.496/.test(dl)) malos.push('Despega legal: falta política de cada tienda + Ley 19.496');
for (const f of ['Aplicaciones/apps/legal/index.html', 'Barberia/legal.html', 'Emprendedor/legal/index.html'])
  if (!/retractarte dentro de 10 días/.test(leer(f))) malos.push(f + ': sin retracto de 10 días (términos v3)');
const em = leer('Emprendedor/legal/index.html');
if (/no se reembolsan/.test(em)) malos.push('Billetera legal: "no se reembolsan" choca con el retracto');
if (!/15 días de anticipación/.test(em)) malos.push('Billetera legal: cambios sin aviso de 15 días');
if (/suscripción mensual que se paga/.test(leer('Barberia/legal.html'))) malos.push('Barbería legal: dice solo mensual (hay anual)');
(async () => {
  const b = await chromium.launch(); const pg = await b.newPage();
  for (const [app, dir] of [['taller', 'Taller/shared/'], ['taller', 'Estacionamiento/js/']]) {
    await pg.setContent('<!doctype html><html><head></head><body></body></html>');
    for (const s of ['seguro.js', 'iconos.js', 'ui.js', 'empresa.js', 'ayuda.js']) await pg.addScriptTag({ path: R + dir + s }).catch(() => {});
    await pg.waitForTimeout(200);
    const t = await pg.evaluate((a) => { window.CFX_LEGAL.privacidad(a); return document.body.innerText; }, app);
    if (!/Rastreo de bici robada/.test(t) || !/se le envía al dueño de esa bici/.test(t)) malos.push(dir + 'ayuda.js: privacidad de BiciTaller sin el rastreo');
  }
  await b.close();
  console.log(malos.length ? '✗ G190c\n- ' + malos.join('\n- ') : '✓ G190c: avisos legales OK (rastreo, devoluciones, retracto)');
  process.exit(malos.length ? 1 : 0);
})();
