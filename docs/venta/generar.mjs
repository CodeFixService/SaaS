// G190 e · Pone (o actualiza) los QR de los afiches de docs/venta/*.html.
// Uso (desde SaaS/docs/venta):  npm i --no-save qrcode@1.5.4 && node generar.mjs [dominio]
//   sin dominio → https://<worker>.<cuenta>.workers.dev/<ruta>   ·   con dominio (ej. codefix.cl) → https://<sub>.<dominio>/<ruta>
// Cada QR del afiche es:  <div class="qr" data-app="<worker>" data-ruta="<ruta>">…</div><!--/qr-->
import { readFileSync, writeFileSync, readdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import QR from 'qrcode';

const CUENTA = 'juanjosuecastilloloyola.workers.dev';  // = CUENTA_WORKERS de nucleo/ayuda.js
const SUBS = { saas: 'cm', aplicaciones: 'despega', barberia: 'barberia', emprendedor: 'billetera', taller: 'bicitaller', estacionamiento: 'estaciona' };  // = SUBS de nucleo/ayuda.js
const dominio = (process.argv[2] || '').toLowerCase();
if (dominio && !/^[a-z0-9.-]+\.[a-z]{2,24}$/.test(dominio)) { console.error('Dominio no válido: ' + dominio); process.exit(1); }
export const url = (app, ruta) => 'https://' + (dominio ? SUBS[app] + '.' + dominio : app + '.' + CUENTA) + '/' + (ruta || '');

const dir = process.env.VENTA || dirname(fileURLToPath(import.meta.url));
let total = 0;
for (const f of readdirSync(dir).filter((x) => /^afiche-.*\.html$/.test(x))) {
  const ruta = join(dir, f);
  const html = readFileSync(ruta, 'utf8');
  const jobs = [];
  html.replace(/<div class="qr" data-app="([a-z]+)" data-ruta="([^"]*)">[\s\S]*?<\/div><!--\/qr-->/g, (m, app, r) => { jobs.push([m, app, r]); return m; });
  let out = html;
  for (const [m, app, r] of jobs) {
    if (!SUBS[app]) throw new Error(f + ': app desconocida ' + app);
    const svg = (await QR.toString(url(app, r), { type: 'svg', errorCorrectionLevel: 'M', margin: 0, color: { dark: '#111111', light: '#ffffff' } }))
      .replace('<svg ', '<svg role="img" aria-label="Código QR" ').replace(/\n/g, '');
    out = out.replace(m, '<div class="qr" data-app="' + app + '" data-ruta="' + r + '">' + svg + '</div><!--/qr-->');
    total++;
  }
  writeFileSync(ruta, out);
  console.log(f + ': ' + jobs.length + ' QR');
}
console.log('Listo: ' + total + ' QR → ' + (dominio || CUENTA));
