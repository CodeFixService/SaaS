// G175 · 🐞 Billetera #17: "Cobros de deudas" (pagos de Me deben) sumaban arriba en Caja pero NO salían en la lista de Movimientos → no cuadraba.
// FALLA con lo viejo (la lista no muestra el cobro). Uso: node g175.js
const { abrir } = require('./h');
const { execSync } = require('child_process');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
(async () => {
  execSync(__dirname + '/base.sh /home/user/emprendedor p_g175', { stdio: 'ignore' });
  const t = await abrir('/home/user/emprendedor', 'p_g175'); const p = t.page, su = t.sim.su;
  try {
    const u = await t.sim.crearUsuario('dueno@x.cl', 'clave123'); const c = await t.sim.pool.connect();
    await c.query("select set_config('request.jwt.claim.sub', $1, false)", [u.id]); await c.query('select public.aceptar_terminos()');
    const neg = (await c.query("select public.crear_negocio('Almacén Ana','almacen',true) ->> 'id' as id")).rows[0].id;
    await c.query("select public.crear_cliente('Mario', '', '+56912345678', null, null, null, '1234', 900000, true, true)");
    c.release();
    const cli = (await su("select id from public.clientes where negocio = $1", [neg]))[0].id;
    await su("insert into public.movimientos (id, negocio, cliente, tipo, signo, monto, medio) values (gen_random_uuid(), $1, $2, 'cargo', 1, 120000, null), (gen_random_uuid(), $1, $2, 'abono', -1, 40000, 'efectivo'), (gen_random_uuid(), $1, $2, 'abono', -1, 7000, 'efectivo')", [neg, cli]);
    await su("update public.movimientos set anulado_at = now(), motivo_anulacion = 'prueba' where negocio = $1 and monto = 7000", [neg]);
    await su("insert into public.caja (id, negocio, tipo, monto, categoria, medio) values (gen_random_uuid(), $1, 'ingreso', 1000, 'Ventas', 'efectivo')", [neg]);
    await p.goto(t.base + '/#ingresar'); await p.waitForTimeout(1200);
    await p.fill('input[type=email]:visible', 'dueno@x.cl'); await p.fill('input[type=password]:visible', 'clave123'); await p.press('input[type=password]:visible', 'Enter'); await p.waitForTimeout(2500);
    await p.goto(t.base + '/app/#caja'); await p.reload(); await p.waitForTimeout(2500); await t.sinModales(p);
    const txt = await p.locator('main, body').first().innerText();
    ok(/Cobro · Mario/.test(txt) && /\+\$?40\.000/.test(txt), 'el cobro de Mario (+40.000) sale en Movimientos');
    ok(!/7\.000/.test(txt), 'el cobro anulado (7.000) NO sale ni suma');
    ok(/Balance del mes[\s\S]*41\.000/.test(txt), 'balance 41.000 = venta 1.000 + cobro 40.000 (cuadra con la lista)');
    ok(await p.locator('a.item[href="#cliente/' + cli + '"]').count() === 1, 'tocar el cobro abre la ficha de Mario');
    await t.foto('g175-caja'); ok(await t.anchoOk(p), 'ancho ok');
  } catch (e) { ok(false, e.message); } finally { await t.cerrar(); }
  console.log(f ? '✗ ' + f + ' fallas' : '✓ todo bien'); process.exit(f ? 1 : 0);
})();
