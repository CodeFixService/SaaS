// G175 b · 📦 Billetera #14+#12: productos con costo y stock; en Caja (venta/gasto) se eligen con cantidad, la venta descuenta stock,
// la compra lo suma, anular lo devuelve y Caja muestra la ganancia. FALLA con lo viejo (sin costo/stock ni productos en Caja). + #15 🔁 cuenta por pagar mensual.
const { abrir } = require('./h');
const { execSync } = require('child_process');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
(async () => {
  execSync(__dirname + '/base.sh /home/user/emprendedor p_g175b', { stdio: 'ignore' });
  const t = await abrir('/home/user/emprendedor', 'p_g175b'); const p = t.page, su = t.sim.su;
  try {
    const u = await t.sim.crearUsuario('dueno@x.cl', 'clave123'); const c = await t.sim.pool.connect();
    await c.query("select set_config('request.jwt.claim.sub', $1, false)", [u.id]); await c.query('select public.aceptar_terminos()');
    const neg = (await c.query("select public.crear_negocio('Almacén Ana','almacen',true) ->> 'id' as id")).rows[0].id;
    await c.query("select public.guardar_producto(null, 'Bebida', 1500, 900, 10)");
    const pr = (await c.query("select * from public.productos where negocio = $1", [neg])).rows[0];
    ok(pr.costo === 900 && pr.stock === 10, 'producto guarda costo 900 y stock 10');
    await c.query("select public.guardar_producto($1, 'Bebida', 1600)", [pr.id]); // app vieja (3 datos)
    const pr2 = (await c.query("select * from public.productos where id = $1", [pr.id])).rows[0];
    ok(pr2.precio === 1600 && pr2.costo === 900 && pr2.stock === 10, 'app vieja (sin costo/stock) NO los borra');
    let mal = false; try { await c.query("select public.guardar_producto($1, 'Bebida', 1600, -5, 10)", [pr.id]); } catch (e) { mal = true; }
    ok(mal, '🔒 costo negativo rechazado en el servidor');
    c.release();
    await p.goto(t.base + '/#ingresar'); await p.waitForTimeout(1200);
    await p.fill('input[type=email]:visible', 'dueno@x.cl'); await p.fill('input[type=password]:visible', 'clave123'); await p.press('input[type=password]:visible', 'Enter'); await p.waitForTimeout(2500);
    await p.goto(t.base + '/app/#anotar/ingreso'); await p.reload(); await p.waitForTimeout(2500); await t.sinModales(p);
    await p.click('.cj-btn');  // G186: los productos van en el cajón del núcleo
    const chip = p.locator('[data-cj-id]', { hasText: 'Bebida' }).first();
    ok(await chip.count() === 1, '#12 el producto aparece al anotar una venta');
    await chip.click(); await chip.click(); await p.waitForTimeout(300);
    // G193: Venta o ingreso = venta universal (CFX_VENTA): la línea muestra 2 y el total $3.200.
    ok(/Bebida/.test(await p.locator('.cfx-vt-lis').innerText()) && (await p.locator('.cfx-vt-c').first().innerText()) === '2' && /3\.200/.test(await p.locator('.cfx-vt-tot').innerText()), 'tocar 2 veces = 2 × Bebida = $3.200');
    await t.foto('g175b-venta'); ok(await t.anchoOk(p), 'ancho ok');
    await p.click('.cfx-vt [data-vt-ok]'); await p.waitForTimeout(2000);
    const k = (await su("select * from public.caja where negocio = $1", [neg]))[0];
    ok(k && k.producto === pr.id && k.cantidad === 2 && k.costo_total === 1800 && k.categoria === 'Ventas', 'venta guarda producto, cantidad 2 y costo 1.800');
    ok((await su("select stock from public.productos where id = $1", [pr.id]))[0].stock === 8, 'stock baja de 10 a 8');
    await p.goto(t.base + '/app/#caja'); await p.reload(); await p.waitForTimeout(2500); await t.sinModales(p);
    ok(/1\.400/.test(await p.locator('#cjMargen').innerText().catch(() => '')), 'Caja muestra ganancia 1.400 (3.200 − 1.800)');
    await su("select public.anular_caja($1, 'prueba anular') from (select set_config('request.jwt.claim.sub', $2, true)) x", [k.id, u.id]);
    ok((await su("select stock from public.productos where id = $1", [pr.id]))[0].stock === 10, 'anular devuelve el stock a 10');
    await p.goto(t.base + '/app/#anotar/gasto'); await p.reload(); await p.waitForTimeout(2500); await t.sinModales(p);
    await p.click('.cj-btn'); const cg = p.locator('[data-cj-id]', { hasText: 'Bebida' }).first(); ok(/900/.test(await cg.innerText()), 'en gasto el producto sale a su costo ($900)');
    await cg.click(); await p.locator('button', { hasText: /^Guardar$/ }).click(); await p.waitForTimeout(2000);
    ok((await su("select stock from public.productos where id = $1", [pr.id]))[0].stock === 11, 'compra (gasto) suma 1 al stock');
    await p.goto(t.base + '/app/#productos'); await p.reload(); await p.waitForTimeout(2000); await t.sinModales(p);
    const tx = await p.locator('body').innerText(); ok(/costo \$?900/.test(tx) && /Stock: 11/.test(tx), 'Productos muestra costo, ganancia y stock');
    await t.foto('g175b-productos');
    // #15 🔁 cuenta por pagar mensual
    await p.goto(t.base + '/app/#pagar'); await p.reload(); await p.waitForTimeout(1800); await t.sinModales(p);
    await p.click('#cpNuevo'); await p.waitForTimeout(600);
    await p.fill('#cpProv', 'Arriendo local'); await p.fill('#cpMonto', '300000'); await p.fill('#cpVence', '2026-01-05');
    await p.check('#cpMensual'); await p.click('.dialogo button:has-text("Guardar")'); await p.waitForTimeout(1500);
    ok(/mensual/.test(await p.locator('main').innerText()), '#15 la cuenta muestra 🔁 mensual');
    await p.click('.lista button:has-text("Pagar")'); await p.waitForTimeout(600); await p.click('.dialogo button:has-text("Transferencia")'); await p.waitForTimeout(1500);
    const cps = await su("select vence::text v, estado, mensual from public.cuentas_pagar where negocio = $1 order by vence", [neg]);
    ok(cps.length === 2 && cps[1].v === '2026-02-05' && cps[1].estado === 'pendiente' && cps[1].mensual, '#15 al pagar se crea la del mes siguiente (05-02) ' + JSON.stringify(cps));
  } catch (e) { ok(false, e.message); } finally { await t.cerrar(); }
  console.log(f ? '✗ ' + f + ' fallas' : '✓ todo bien'); process.exit(f ? 1 : 0);
})();
