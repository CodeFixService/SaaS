// G199 parte 2 · 📴 CFX_COLA (núcleo): modo avión con Playwright (context.setOffline).
// Falla con lo viejo (no existe cola.js / window.CFX_COLA). Uso: node g199b.js [repo]  (por defecto Emprendedor = Billetera, el piloto)
// Revisa: sin red se anota ⏳ y queda en IndexedDB (sobrevive a recargar) · indicador "📴 Sin conexión · N pendientes" · al volver la red
// sube solo, en orden, con p_op_id y sin duplicar · rechazo del servidor → ⚠️ en la bandeja (reintentar/descartar con CFX_DIALOGO) ·
// lecturas guardadas ("hace X min") · botón 🔴 que necesita red queda deshabilitado con nota · 320 px oscuro sin desborde.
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
  let rechazar = false, baseVieja = false;
  const srv = http.createServer((req, res) => {
    const u = new URL(req.url, 'http://x');
    if (u.pathname === '/prueba.html') { res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' }); return res.end(PAGINA); }
    if (u.pathname.startsWith('/sb/')) {
      let b = ''; req.on('data', (c) => { b += c; }); req.on('end', () => {
        const cab = { 'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': '*', 'Access-Control-Allow-Methods': '*' };
        if (req.method === 'OPTIONS') { res.writeHead(204, cab); return res.end(); }
        let rpc = u.pathname.split('/').pop(), args = b ? JSON.parse(b) : {}, opId = null;
        // cfx_op (parte 3): la cola manda { p_op_id, p_rpc, p_args }; base vieja sin cfx_op → 404 PGRST202 y la cola llama directo
        if (rpc === 'cfx_op') {
          if (baseVieja) { res.writeHead(404, cab); return res.end(JSON.stringify({ code: 'PGRST202', message: 'Could not find the function public.cfx_op(p_args, p_op_id, p_rpc) in the schema cache', details: null, hint: null })); }
          opId = args.p_op_id; rpc = args.p_rpc; args = args.p_args || {};
        }
        if (rpc === 'ventas_hoy') { res.writeHead(200, cab); return res.end(JSON.stringify([{ total: 5000 }])); }
        if (rechazar && rpc === 'anotar') { res.writeHead(400, cab); return res.end(JSON.stringify({ code: 'P0001', message: 'Hora ya tomada', details: null, hint: null })); }
        // Idempotente como cfx_ops (parte 3): el mismo p_op_id no se anota dos veces.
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

  // 1) Lectura con red → queda guardada
  const l1 = await p.evaluate(() => CFX_COLA.leer('ventas-hoy', () => window.sbP.rpc('ventas_hoy')));
  ok(l1 && !l1.viejo && l1.datos && l1.datos[0].total === 5000, 'lectura con red: datos frescos y guardados');
  await p.evaluate(() => CFX_COLA.necesitaRed(document.getElementById('pagar'), 'Mercado Pago necesita internet'));

  // 2) Modo avión
  await ctx.setOffline(true);
  await p.waitForTimeout(300);
  ok(await p.evaluate(() => document.getElementById('pagar').disabled), '🔴 botón que necesita red queda deshabilitado sin conexión');
  ok(/necesita internet/.test(await p.getAttribute('#pagar', 'title') || ''), '🔴 con nota "necesita internet"');
  const r1 = await p.evaluate(() => CFX_COLA.poner('anotar', { p_monto: 1000 }, { etiqueta: 'Venta $1.000' }));
  const r2 = await p.evaluate(() => CFX_COLA.poner('anotar', { p_monto: 2000 }, { etiqueta: 'Venta $2.000' }));
  ok(r1.estado === 'pendiente' && r2.estado === 'pendiente' && r1.op_id !== r2.op_id, 'sin red: poner() devuelve ⏳ pendiente con op_id (no se pierde)');
  await p.waitForTimeout(200);
  const pil = await p.textContent('#cfxCola').catch(() => '');
  ok(/Sin conexión/.test(pil) && /2 pendientes/.test(pil), 'indicador: "' + pil + '"');
  const l2 = await p.evaluate(() => CFX_COLA.leer('ventas-hoy', () => window.sbP.rpc('ventas_hoy')));
  ok(l2.viejo && l2.datos && l2.datos[0].total === 5000 && /recién|hace/.test(l2.hace), 'lectura sin red: muestra la guardada (' + l2.hace + ')');
  await p.click('#cfxCola');
  await p.waitForSelector('.cfx-cola-c');
  ok(/Venta \$1\.000/.test(await p.textContent('.cfx-cola-c')), 'tocar el indicador abre la bandeja con lo pendiente');
  await p.screenshot({ path: path.join(CAP, 'bandeja-320-oscuro.png') });
  ok(await p.evaluate(() => document.documentElement.scrollWidth <= 320), '320 px: sin desborde horizontal');
  await p.click('.cfx-cola-c [data-c]');
  ok(llamadas.length === 0, 'sin red no llegó nada al servidor');

  // 3) Sobrevive a recargar (IndexedDB): recarga con red pero SIN cliente aún
  await ctx.setOffline(false);
  await p.reload();
  const pend = await p.evaluate(() => CFX_COLA.pendientes().then((l) => l.map((o) => o.etiqueta)));
  ok(pend.length === 2 && pend[0] === 'Venta $1.000', 'tras recargar siguen los 2 pendientes, en orden (IndexedDB)');

  // 4) Vuelve la red + la app entrega su cliente → sube solo, en orden, con p_op_id
  await conectar();
  await p.waitForFunction(() => CFX_COLA.estado().pendientes === 0, null, { timeout: 8000 }).catch(() => {});
  ok(llamadas.length === 2 && llamadas[0].args.p_monto === 1000 && llamadas[1].args.p_monto === 2000, 'al volver la red se subió todo, en orden (' + llamadas.length + ')');
  ok(llamadas.every((x) => /^[0-9a-f-]{36}$/.test(x.opId || '') && !('p_op_id' in x.args)) && llamadas[0].opId === r1.op_id, 'cada envío va por cfx_op con p_op_id (uuid) = op_id; la RPC no cambia');
  ok(await p.evaluate(() => document.getElementById('cfxCola').hidden), 'con red y nada pendiente el indicador se oculta');
  ok(await p.evaluate(() => !document.getElementById('pagar').disabled), 'con red el botón 🔴 vuelve a funcionar');

  // 5) Con red: poner() responde al tiro con el resultado del servidor
  const r3 = await p.evaluate(() => CFX_COLA.poner('anotar', { p_monto: 3000 }));
  ok(r3.estado === 'hecho' && r3.resultado && r3.resultado.monto === 3000, 'con red: igual que hoy (hecho + resultado)');

  // 5b) Con la app abierta: se corta la red, se anota, vuelve la red → sube solo (evento online), sin duplicar
  await ctx.setOffline(true); await p.waitForTimeout(150);
  const r5 = await p.evaluate(() => CFX_COLA.poner('anotar', { p_monto: 5000 }));
  await ctx.setOffline(false);
  await p.waitForFunction(() => CFX_COLA.estado().pendientes === 0, null, { timeout: 8000 }).catch(() => {});
  ok(r5.estado === 'pendiente' && llamadas.filter((x) => x.args.p_monto === 5000).length === 1, 'vuelve la señal con la app abierta → se sube sola, una vez');

  // 6) Rechazo del servidor → ⚠️ en la bandeja; descartar pide CFX_DIALOGO
  rechazar = true;
  const r4 = await p.evaluate(() => CFX_COLA.poner('anotar', { p_monto: 4000 }, { etiqueta: 'Reserva 10:00' }));
  ok(r4.estado === 'error' && /Hora ya tomada/.test(r4.motivo), 'rechazo del servidor → ⚠️ con motivo ("' + r4.motivo + '")');
  await p.waitForTimeout(100);
  ok(/rechazado/.test(await p.textContent('#cfxCola')), 'indicador avisa el rechazado (nunca se pierde en silencio)');
  await p.click('#cfxCola'); await p.waitForSelector('.cfx-cola-c [data-x]');
  await p.screenshot({ path: path.join(CAP, 'rechazo-320-oscuro.png') });
  await p.click('.cfx-cola-c [data-x]');
  await p.waitForSelector('.cfx-dlg-si');
  ok(/Descartar/.test(await p.textContent('.cfx-dlg-c')), 'descartar pregunta con CFX_DIALOGO (no confirm de Chrome)');
  await p.click('.cfx-dlg-si');
  await p.waitForFunction(() => CFX_COLA.estado().errores === 0, null, { timeout: 3000 }).catch(() => {});
  ok(await p.evaluate(() => CFX_COLA.estado().errores === 0), 'descartado tras confirmar');
  ok(errores.length === 0, 'sin errores de consola' + (errores.length ? ': ' + errores.join(' | ') : ''));

  // 7) Base vieja sin cfx_op (aún no actualizada) → la cola llama la RPC directo, como hoy
  rechazar = false; baseVieja = true;
  const r8 = await p.evaluate(() => CFX_COLA.poner('anotar', { p_monto: 8000 }));
  ok(r8.estado === 'hecho' && llamadas.some((x) => x.args.p_monto === 8000 && !x.opId), 'base sin cfx_op → directo, igual que hoy');

  await browser.close(); srv.close();
  console.log(fallas ? '\n❌ ' + fallas + ' falla(s)' : '\n✅ g199b OK');
  process.exit(fallas ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
