// G199 parte 5 · 📴 BiciTaller + Estaciona por CFX_COLA — modo avión real (context.setOffline) con las apps y la base local.
// 3 verificaciones clave (pedido de Josué). FALLA con lo viejo (escrituras directas: sin red no queda nada anotado).
//  1) BiciTaller: servicio nuevo desde Más → Servicios sin red → ⏳ → con red queda 1 vez (taller_fila_guardar por cfx_op; antes .from().insert).
//  2) Estaciona: patente sin red → ⏳ y "mis patentes" se ve con la copia guardada → con red sube 1 vez.
//  3) Estaciona 🟡: pedir arriendo sin red → ⏳ → al volver el servidor lo rechaza → queda ⚠️ con el motivo (nunca se pierde en silencio).
// Uso: node g199e.js
process.env.ANCHO = process.env.ANCHO || '320';
const { abrir } = require('./h'); const { APPS, entrar, execSync } = require('./apps6');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const pendientes = (p) => p.evaluate(async () => (window.CFX_COLA ? await CFX_COLA.pendientes() : []).map((o) => o.rpc + ':' + o.estado + (o.motivo ? ':' + o.motivo : '')));
(async () => {
  { // 🚲 BiciTaller
    const [repo, db, prep] = APPS.bicitaller;
    execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
    const t = await abrir(repo, db); const p = t.page;
    try {
      const [url, email] = await prep(t);
      await entrar(p, t.base, url, email, 'clave123');
      await p.goto(t.base + '/taller/#mas'); await p.reload(); await p.waitForTimeout(3500); await t.sinModales(p);
      await p.click('text=Servicios >> visible=true'); await p.waitForTimeout(1500);
      await t.ctx.setOffline(true); await p.waitForTimeout(300);
      await p.click('#sNuevo'); await p.fill('#eN', 'Cambio de cadena sin red'); await p.fill('#eP', '9990'); await p.click('#eOk'); await p.waitForTimeout(1200);
      const sinRed = await pendientes(p), abierto = await p.locator('#eOk').isVisible().catch(() => false);
      const nada = (await t.sim.su("select count(*)::int n from public.servicios where nombre = 'Cambio de cadena sin red'"))[0].n;
      await t.foto('g199e-bicitaller-sin-red');
      await t.ctx.setOffline(false); await p.waitForTimeout(5000);
      await p.evaluate(() => CFX_COLA.enviar()); await p.waitForTimeout(800);
      const k = await t.sim.su("select s.precio, (select count(*)::int from public.cfx_ops o where o.rpc = 'taller_fila_guardar') op from public.servicios s where nombre = 'Cambio de cadena sin red'");
      ok(sinRed.length === 1 && /^taller_fila_guardar:pendiente$/.test(sinRed[0]) && !abierto && nada === 0 && k.length === 1 && k[0].precio === 9990 && k[0].op === 1 && (await pendientes(p)).length === 0,
        '1) BiciTaller: servicio sin red ⏳ (' + sinRed.join(', ') + ') → con red queda 1 vez por cfx_op ' + JSON.stringify(k));
    } catch (e) { ok(false, 'BiciTaller: ' + e.message.split('\n')[0]); await t.foto('g199e-bicitaller-error').catch(() => {}); } finally { await t.cerrar(); }
  }
  { // 🅿️ Estaciona
    const [repo, db, prep] = APPS.estaciona;
    execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
    const t = await abrir(repo, db); const p = t.page;
    try {
      const [url, email, sel, tab] = await prep(t);
      await entrar(p, t.base, url, email, 'clave123', sel, tab); await t.sinModales(p);
      const antes = await p.evaluate(() => Api.rpc('mis_patentes'));  // con red: queda la copia guardada
      await t.ctx.setOffline(true); await p.waitForTimeout(300);
      const r1 = await p.evaluate(() => Api.rpc('guardar_patente', { p_patente: 'ABCD12', p_alias: 'Auto rojo' }).then(() => 'hecho', (e) => (e.cola ? 'cola:' : 'error:') + e.message));
      const copia = await p.evaluate(() => Api.rpc('mis_patentes').then((x) => Array.isArray(x) ? 'lista' : 'otra', (e) => 'error:' + e.message));
      const r2 = await p.evaluate(() => Api.rpc('solicitar_arriendo', { p_id: '00000000-0000-4000-8000-000000000001', p_modalidad: 'hora', p_inicio: new Date(Date.now() + 864e5).toISOString(), p_cantidad: 1, p_nota: '' })
        .then(() => 'hecho', (e) => (e.cola ? 'cola:' : 'error:') + e.message));
      const sinRed = await pendientes(p), pil = await p.locator('#cfxCola').innerText().catch(() => '');
      await t.foto('g199e-estaciona-sin-red');
      ok(Array.isArray(antes) && /^cola:/.test(r1) && copia === 'lista' && /^cola:/.test(r2) && sinRed.length === 2 && sinRed.every((x) => /pendiente$/.test(x)) && /Sin conexión/.test(pil),
        '2a) Estaciona sin red: patente y arriendo quedan ⏳ (' + pil.replace(/\s+/g, ' ') + ') y mis patentes sale de la copia (' + [r1, copia, r2].join(' · ') + ')');
      await t.ctx.setOffline(false); await p.waitForTimeout(5000);
      await p.evaluate(() => CFX_COLA.enviar()); await p.waitForTimeout(800);
      const n = (await t.sim.su("select count(*)::int n from public.patentes where patente ilike 'ABCD12'").catch(async () => [{ n: -1 }]))[0].n;
      const fin = await pendientes(p);
      await t.foto('g199e-estaciona-rechazo');
      ok(n === 1, '2) Estaciona: con red la patente sube 1 vez (' + n + ')');
      ok(fin.length === 1 && /^solicitar_arriendo:error:.+/.test(fin[0]), '3) Estaciona 🟡: arriendo rechazado al volver queda ⚠️ con motivo (' + fin.join(', ') + ')');
    } catch (e) { ok(false, 'Estaciona: ' + e.message.split('\n')[0]); await t.foto('g199e-estaciona-error').catch(() => {}); } finally { await t.cerrar(); }
  }
  console.log(f ? '✗ ' + f + ' fallas' : '✓ g199e OK'); process.exit(f ? 1 : 0);
})();
