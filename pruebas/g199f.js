// G199 parte 6 · 📴 Barbería por CFX_COLA — modo avión real (context.setOffline) con la app y la base local.
// 3 verificaciones clave (pedido de Josué). FALLA con lo viejo (K.rpc directo: sin red no queda nada anotado).
//  1) Sin red: 2 horas a la MISMA hora quedan ⏳ (no se pierden) y la agenda (ocupacion) sale de la copia guardada.
//  2) Con red: la 1.ª sube 1 sola vez por cfx_op (nunca duplica).
//  3) 🟡 La 2.ª (hora ya tomada) el servidor la rechaza → queda ⚠️ en la bandeja con el motivo (nunca se pierde en silencio).
// Uso: node g199f.js
process.env.ANCHO = process.env.ANCHO || '320';
const { abrir } = require('./h'); const { APPS, entrar, execSync } = require('./apps6');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const pendientes = (p) => p.evaluate(async () => (window.CFX_COLA ? await CFX_COLA.pendientes() : []).map((o) => o.rpc + ':' + o.estado + (o.motivo ? ':' + o.motivo : '')));
(async () => {
  const [repo, db, prep] = APPS.barberia;
  execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
  const t = await abrir(repo, db); const p = t.page;
  try {
    const [url, email] = await prep(t);
    await entrar(p, t.base, url, email, 'clave123');
    await p.goto(t.base + '/equipo/#hoy'); await p.waitForTimeout(3500); await t.sinModales(p);
    const yo = (await t.sim.su("select id from public.profiles where email = 'dueno@x.cl'"))[0].id;
    const ser = (await t.sim.su('select id from public.servicios where barberia_id = (select barberia_id from public.profiles where email = $1) limit 1', ['dueno@x.cl']))[0].id;
    const d = new Date(Date.now() + 2 * 864e5); d.setHours(11, 0, 0, 0); const ini = d.toISOString();
    const rango = { p_desde: new Date(Date.now() - 864e5).toISOString().slice(0, 10), p_hasta: new Date(Date.now() + 9 * 864e5).toISOString().slice(0, 10) };
    const antes = await p.evaluate((a) => Cuenta.rpc('ocupacion', a).then((x) => !!x, () => false), rango);  // con red: queda la copia guardada
    await t.ctx.setOffline(true); await p.waitForTimeout(300);
    const hora = (n) => p.evaluate(([b, i, s, n]) => Cuenta.rpc('crear_hora', { p_barbero: b, p_inicio: i, p_servicios: [s], p_cliente: null, p_nombre: n, p_minutos: 30, p_nota: '', p_telefono: null })
      .then(() => 'hecho', (e) => (e.cola ? 'cola:' : 'error:') + e.message), [yo, ini, ser, n]);
    const r1 = await hora('Juan sin red'), r2 = await hora('Pedro sin red');
    const copia = await p.evaluate((a) => Cuenta.rpc('ocupacion', a).then((x) => x ? 'copia' : 'nada', (e) => 'error:' + e.message), rango);
    const sinRed = await pendientes(p), pil = await p.locator('#cfxCola').innerText().catch(() => '');
    await t.foto('g199f-barberia-sin-red');
    ok(antes && /^cola:/.test(r1) && /^cola:/.test(r2) && copia === 'copia' && sinRed.length === 2 && sinRed.every((x) => /^crear_hora:pendiente$/.test(x)) && /Sin conexión/.test(pil),
      '1) Sin red: 2 horas ⏳ (' + pil.replace(/\s+/g, ' ') + ') y la agenda sale de la copia (' + [r1, r2, copia].join(' · ') + ')');
    await t.ctx.setOffline(false); await p.waitForTimeout(5000);
    await p.evaluate(() => CFX_COLA.enviar()); await p.waitForTimeout(800);
    const k = await t.sim.su("select (select count(*)::int from public.reservas where cliente_nombre in ('Juan sin red', 'Pedro sin red')) n, (select count(*)::int from public.cfx_ops where rpc = 'crear_hora') op");
    ok(k[0].n === 1 && k[0].op === 1, '2) Con red: la 1.ª hora sube 1 sola vez por cfx_op ' + JSON.stringify(k[0]));
    const fin = await pendientes(p);
    await t.foto('g199f-barberia-rechazo');
    ok(fin.length === 1 && /^crear_hora:error:.*ocupada/i.test(fin[0]), '3) 🟡 Hora ya tomada: rechazada al volver queda ⚠️ con el motivo (' + fin.join(', ') + ')');
  } catch (e) { ok(false, 'Barbería: ' + e.message.split('\n')[0]); await t.foto('g199f-barberia-error').catch(() => {}); } finally { await t.cerrar(); }
  console.log(f ? '✗ ' + f + ' fallas' : '✓ g199f OK'); process.exit(f ? 1 : 0);
})();
