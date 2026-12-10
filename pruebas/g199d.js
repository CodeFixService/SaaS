// G199 parte 4 · 📴 Piloto Billetera + Despega por CFX_COLA — modo avión real (context.setOffline) con las apps y la base local.
// 3 verificaciones clave (pedido de Josué). FALLA con lo viejo (Billetera: cola propia lc-cola sin op_id; Despega: ventas solo en el teléfono).
//  1) Billetera: la cola vieja se migra · sin red gasto + fiado quedan ⏳ (IndexedDB + indicador) · con red suben solos 1 vez por cfx_op.
//  2) Billetera: fiado sobre el límite → ⚠️ "Supera el límite" en Por subir → "Anotar igual" lo anota (nada se pierde en silencio).
//  3) Despega: venta en la Caja sin red → ⏳ → con red queda en caja_registros y OTRO teléfono de la cuenta la trae.
// Uso: node g199d.js
process.env.ANCHO = process.env.ANCHO || '320';
const { abrir } = require('./h'); const { APPS, entrar, execSync } = require('./apps6');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const pendientes = (p) => p.evaluate(async () => (window.CFX_COLA ? await CFX_COLA.pendientes() : []).map((o) => o.rpc + ':' + o.estado + (o.motivo ? ':' + o.motivo : '')));
(async () => {
  { // 💼 Billetera
    const [repo, db] = APPS.billetera;
    execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
    const t = await abrir(repo, db); const p = t.page;
    try {
      const u = await t.sim.crearUsuario('dueno@x.cl', 'clave123'); const c = await t.sim.pool.connect();
      await c.query("select set_config('request.jwt.claim.sub', $1, false)", [u.id]); await c.query('select public.aceptar_terminos()'); await c.query("select public.crear_negocio('Almacén Ana','almacen',true)");
      const rosa = (await c.query("select public.crear_cliente('Rosa', null, null, null, null, null, null, 0, false, true) r")).rows[0].r.id; c.release();
      await t.sim.su('update public.negocios set limite_general = 1000');  // límite de fiado $1.000
      await entrar(p, t.base, '/#ingresar', 'dueno@x.cl', 'clave123');
      const viejo = '11111111-2222-4333-8444-555555555555';  // pendiente de la versión anterior (lc-cola-<uid>)
      await p.evaluate(([uid, id]) => localStorage.setItem('lc-cola-' + uid, JSON.stringify([{ k: 'caja', id, tipo: 'gasto', monto: 700, categoria: 'Insumos', descripcion: 'cola vieja', medio: 'efectivo', fecha: new Date().toISOString() }])), [u.id, viejo]);
      await p.goto(t.base + '/app/#inicio'); await p.reload(); await p.waitForTimeout(4000); await t.sinModales(p);
      // Modo avión: gasto $2.500 y fiado $5.000 a Rosa
      await t.ctx.setOffline(true); await p.waitForTimeout(300);
      await p.evaluate(() => { location.hash = 'anotar/gasto'; }); await p.waitForTimeout(1500);
      for (const k of '2500') await p.click('.teclado button:text-is("' + k + '")');
      await p.click('.chips .chip >> nth=0'); await p.click('button.btn.primario.ancho:text-is("Guardar")'); await p.waitForTimeout(1200);
      await p.evaluate((id) => { location.hash = 'anotar/' + id + '/fiado'; }, rosa); await p.waitForTimeout(1500);
      for (const k of '5000') await p.click('.teclado button:text-is("' + k + '")');
      await p.click('button.btn.primario.ancho:text-is("Guardar")'); await p.waitForTimeout(1200);
      const sinRed = await pendientes(p), pil = await p.locator('#cfxCola').innerText().catch(() => '');
      const nada = (await t.sim.su('select count(*)::int n from public.caja where monto = 2500'))[0].n;
      await t.foto('g199d-billetera-sin-red');
      await t.ctx.setOffline(false); await p.waitForTimeout(5000);
      await p.evaluate(() => CFX_COLA.enviar()); await p.waitForTimeout(800);  // reenviar: no duplica
      const k = await t.sim.su("select monto, (select count(*)::int from public.cfx_ops o where o.op_id = c.id) op from public.caja c where monto in (700, 2500) and anulado_at is null order by monto");
      ok(sinRed.filter((x) => /pendiente$/.test(x)).length === 2 && /Sin conexión/.test(pil) && nada === 0 &&
        k.length === 2 && k.every((x) => x.op === 1) && await p.evaluate((uid) => localStorage.getItem('lc-cola-' + uid) === null, u.id),
        '1) Billetera: sin red gasto + fiado quedan ⏳ (' + pil.replace(/\s+/g, ' ') + ') y con red suben solos 1 vez por cfx_op, con la cola vieja migrada ' + JSON.stringify(k));
      const err = await pendientes(p);
      await p.evaluate(() => { location.hash = 'pendientes'; }); await p.waitForTimeout(800);
      const vio = /Supera el límite/.test(await p.locator('#vista .lista').innerText());
      await t.foto('g199d-billetera-limite');
      await p.click('#vista button:text-is("Anotar igual")'); await p.waitForTimeout(2500);
      const m = (await t.sim.su('select count(*)::int n from public.movimientos where monto = 5000 and cliente = $1', [rosa]))[0].n;
      ok(err.length === 1 && /registrar_movimiento:error:Supera el límite/.test(err[0]) && vio && m === 1 && (await pendientes(p)).length === 0,
        '2) Billetera: fiado sobre el límite → ⚠️ en Por subir → "Anotar igual" lo anota 1 vez (' + err.join(', ') + ')');
    } catch (e) { ok(false, 'Billetera: ' + e.message.split('\n')[0]); await t.foto('g199d-billetera-error').catch(() => {}); } finally { await t.cerrar(); }
  }
  { // 🚀 Despega: Caja
    const [repo, db, prep] = APPS.despega;
    execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
    const t = await abrir(repo, db); const p = t.page;
    try {
      const [url, email] = await prep(t);
      await entrar(p, t.base, url, email, 'clave123'); await p.goto(t.base + '/apps/caja/'); await p.waitForTimeout(3000); await t.sinModales(p);
      await t.ctx.setOffline(true); await p.waitForTimeout(300);
      await p.click('#prods .cj-btn'); await p.click('#bOtro'); await p.fill('#oNombre', 'Polera'); await p.fill('#oPrecio', '4321'); await p.click('#bOtroAgregar');
      await p.click('#bCobrar'); await p.waitForTimeout(1500); await t.sinModales(p);
      const sinRed = await pendientes(p);
      await t.ctx.setOffline(false); await p.waitForTimeout(4000);
      const r = await t.sim.su("select count(*)::int n from public.caja_registros where tipo = 'venta' and datos::text like '%4321%'");
      const b = await t.nuevo(); const p2 = b.page;  // 2.º teléfono de la misma cuenta
      await entrar(p2, t.base, url, email, 'clave123'); await p2.goto(t.base + '/apps/caja/'); await p2.waitForTimeout(3500);
      const enOtro = await p2.evaluate(() => Object.keys(localStorage).filter((x) => /^caja:.*:ventas$/.test(x)).some((x) => /4321/.test(localStorage.getItem(x))));
      ok(sinRed.some((x) => /^caja_registro_guardar:pendiente/.test(x)) && r[0].n === 1 && enOtro,
        '3) Despega: venta sin red queda ⏳ (' + sinRed.join(', ') + '), con red sube 1 vez a caja_registros (' + r[0].n + ') y el otro teléfono la trae (' + enOtro + ')');
    } catch (e) { ok(false, 'Despega: ' + e.message.split('\n')[0]); await t.foto('g199d-despega-error').catch(() => {}); } finally { await t.cerrar(); }
  }
  console.log(f ? '✗ ' + f + ' fallaron' : '✓ G199d todo bien'); process.exit(f ? 1 : 0);
})();
