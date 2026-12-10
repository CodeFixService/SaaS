// G199 parte 2 · 📴 CFX_COLA (núcleo): modo avión con Playwright (context.setOffline).
// Falla con lo viejo (no existe cola.js / window.CFX_COLA). Uso: node g199b.js [repo]  (por defecto Emprendedor = Billetera, el piloto)
// 3 verificaciones: sin red queda ⏳ · al volver la red sube solo en orden con p_op_id · rechazo del servidor → ⚠️ visible.
const http = require('http');
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const REPO = '/home/user/' + (process.argv[2] || 'Emprendedor');
const JS = fs.existsSync(path.join(REPO, 'js/ui.js')) ? 'js' : 'shared';
const CAP = path.join(__dirname, 'capturas', 'g199b'); fs.mkdirSync(CAP, { recursive: true });
let fallas = 0;
const ok = (c, m) => { console.log((c ? '✅ ' : '❌ ') + m); if (!c) fallas++; };

const PAGINA = '<!doctype html><html lang="es"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">' +
  '<link rel="stylesheet" href="/' + (JS === 'js' ? 'css' : 'shared') + '/tema.css"><script src="/' + JS + '/cola.js"></script></head>' +
  '<body style="background:var(--cfx-fondo,#111);color:var(--cfx-texto,#eee)"><header style="height:56px">Prueba</header><button id="pagar">Pagar con Mercado Pago</button>' +
  '<script src="/' + (fs.existsSync(path.join(REPO, 'vendor/supabase.js')) ? '' : 'shared/') + 'vendor/supabase.js"></script><script src="/' + JS + '/ui.js"></script></body></html>';

(async () => {
  const llamadas = [];
  let rechazar = false;
  const srv = http.createServer((req, res) => {
    const u = new URL(req.url, 'http://x');
    if (u.pathname === '/prueba.html') { res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' }); return res.end(PAGINA); }
    if (u.pathname.startsWith('/sb/')) {
      let b = ''; req.on('data', (c) => { b += c; }); req.on('end', () => {
        const cab = { 'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': '*', 'Access-Control-Allow-Methods': '*' };
        if (req.method === 'OPTIONS') { res.writeHead(204, cab); return res.end(); }
        let rpc = u.pathname.split('/').pop(), args = b ? JSON.parse(b) : {}, opId = null;
        if (rpc === 'cfx_op') { opId = args.p_op_id; rpc = args.p_rpc; args = args.p_args || {}; }  // parte 3: la cola envía por cfx_op
        if (rpc === 'ventas_hoy') { res.writeHead(200, cab); return res.end(JSON.stringify([{ total: 5000 }])); }
        if (rechazar && rpc === 'anotar') { res.writeHead(400, cab); return res.end(JSON.stringify({ code: 'P0001', message: 'Hora ya tomada', details: null, hint: null })); }
        // Idempotente como cfx_ops (parte 3): el mismo op_id no se anota dos veces.
        if (!llamadas.some((x) => x.opId && x.opId === opId)) llamadas.push({ rpc, args, opId });
        res.writeHead(200, cab); res.end(JSON.stringify({ ok: true, monto: args.p_monto }));
      });
      return;
    }
    const f = path.join(REPO, decodeURIComponent(u.pathname));
    if (!f.startsWith(REPO) || !fs.existsSync(f) || fs.statSync(f).isDirectory()) { res.writeHead(404); return res.end('404'); }
    res.writeHead(200, { 'Content-Type': /\.js$/.test(f) ? 'application/javascript' : /\.css$/.test(f) ? 'text/css' : 'application/octet-stream', 'Cache-Control': 'no-store' });
    fs.createReadStream(f).pipe(res);
  });
  await new Promise((r) => srv.listen(0, r));
  const BASE = 'http://localhost:' + srv.address().port;
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ viewport: { width: 320, height: 640 }, colorScheme: 'dark', serviceWorkers: 'block' });
  const p = await ctx.newPage();
  const errores = []; p.on('pageerror', (e) => errores.push(e.message));
  const conectar = () => p.evaluate((u) => { window.sbP = supabase.createClient(u + '/sb', 'anon', { auth: { persistSession: false } }); CFX_COLA.usar(window.sbP, { app: 'billetera' }); return true; }, BASE);
  await p.goto(BASE + '/prueba.html');
  ok(await p.evaluate(() => !!window.CFX_COLA), 'window.CFX_COLA existe (núcleo cola.js cargado en el <head>)');
  if (!(await p.evaluate(() => !!window.CFX_COLA))) { await browser.close(); srv.close(); console.log('\n❌ ' + fallas + ' falla(s)'); process.exit(1); }
  await conectar();

  // 1) Sin red: se anota ⏳, no llega al servidor, el indicador lo muestra
  await ctx.setOffline(true); await p.waitForTimeout(200);
  const r1 = await p.evaluate(() => CFX_COLA.poner('anotar', { p_monto: 1000 }, { etiqueta: 'Venta $1.000' }));
  const r2 = await p.evaluate(() => CFX_COLA.poner('anotar', { p_monto: 2000 }, { etiqueta: 'Venta $2.000' }));
  await p.waitForTimeout(200);
  const pil = await p.textContent('#cfxCola').catch(() => '');
  ok(r1.estado === 'pendiente' && r2.estado === 'pendiente' && llamadas.length === 0 && /Sin conexión/.test(pil) && /2 pendientes/.test(pil), 'sin red: queda ⏳ en el teléfono · "' + pil + '"');

  // 2) Vuelve la red → sube solo, en orden, con p_op_id y sin duplicar
  await ctx.setOffline(false);
  await p.waitForFunction(() => CFX_COLA.estado().pendientes === 0, null, { timeout: 8000 }).catch(() => {});
  ok(llamadas.length === 2 && llamadas[0].args.p_monto === 1000 && llamadas[0].opId === r1.op_id && await p.evaluate(() => document.getElementById('cfxCola').hidden), 'vuelve la red: se subió todo solo, en orden, con p_op_id');

  // 3) Rechazo del servidor → ⚠️ visible (nunca se pierde en silencio)
  rechazar = true;
  const r3 = await p.evaluate(() => CFX_COLA.poner('anotar', { p_monto: 3000 }, { etiqueta: 'Reserva 10:00' }));
  await p.waitForTimeout(100);
  ok(r3.estado === 'error' && /rechazado/.test(await p.textContent('#cfxCola')) && !errores.length, 'rechazo del servidor → ⚠️ con motivo ("' + r3.motivo + '")');

  await browser.close(); srv.close();
  console.log(fallas ? '\n❌ ' + fallas + ' falla(s)' : '\n✅ g199b OK');
  process.exit(fallas ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
