// G196 a · Billetera #15 ↩️ + #18: casillas (checkbox/radio) tamaño normal en toda la app (antes heredaban width:100% + min-height:48px → cuadrado gigante).
// #19: el saldo del mes anterior pasa solo como saldo inicial del mes (resumen_caja.saldo_inicial + #cjSaldo). FALLA con lo viejo.
const { abrir } = require('./h');
const { execSync } = require('child_process');
const fs = require('fs');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
(async () => {
  // Red de seguridad del núcleo en las 6 (tema.css sincronizado).
  for (const x of ['SaaS/shared', 'Aplicaciones/shared', 'Barberia/shared', 'Emprendedor/css', 'Taller/shared', 'Estacionamiento/css'])
    ok(/G196[^\n]*\n\s*input\[type=checkbox\], input\[type=radio\] \{ min-height: 0; padding: 0; \}/.test(fs.readFileSync('/home/user/' + x + '/tema.css', 'utf8')), 'núcleo tema.css con casillas normales en ' + x);
  execSync(__dirname + '/base.sh /home/user/emprendedor p_g196a', { stdio: 'ignore' });
  const t = await abrir('/home/user/emprendedor', 'p_g196a'); const p = t.page, su = t.sim.su;
  try {
    const u = await t.sim.crearUsuario('dueno@x.cl', 'clave123'); const c = await t.sim.pool.connect();
    await c.query("select set_config('request.jwt.claim.sub', $1, false)", [u.id]); await c.query('select public.aceptar_terminos()');
    const neg = (await c.query("select public.crear_negocio('Almacén Ana','almacen',true) ->> 'id' as id")).rows[0].id;
    // Mes anterior: entró 50.000, salió 20.000 (+ uno anulado que no cuenta) → saldo inicial de este mes = 30.000.
    const ant = "date_trunc('month', now() at time zone 'America/Santiago') - interval '10 days'";
    await su(`insert into public.caja (id, negocio, tipo, monto, categoria, fecha) values (gen_random_uuid(), $1, 'ingreso', 50000, 'Ventas', (${ant}) at time zone 'America/Santiago'),
      (gen_random_uuid(), $1, 'gasto', 20000, 'Insumos', (${ant}) at time zone 'America/Santiago')`, [neg]);
    await su(`insert into public.caja (id, negocio, tipo, monto, categoria, fecha, anulado_at) values (gen_random_uuid(), $1, 'ingreso', 9999, 'Ventas', (${ant}) at time zone 'America/Santiago', now())`, [neg]);
    await su("insert into public.caja (id, negocio, tipo, monto, categoria) values (gen_random_uuid(), $1, 'ingreso', 5000, 'Ventas')", [neg]);
    const rc = (await c.query('select public.resumen_caja(null) r')).rows[0].r;
    ok(rc.saldo_inicial === 30000, '#19 resumen_caja.saldo_inicial = 30.000 (mes anterior, sin anulados): ' + rc.saldo_inicial);
    const m2 = (await c.query("select public.resumen_caja((date_trunc('month', now()) + interval '1 month')::date) r")).rows[0].r;
    ok(m2.saldo_inicial === 35000, '#19 el mes siguiente arrastra 35.000 solo (sin crear nada): ' + m2.saldo_inicial);
    c.release();
    await p.goto(t.base + '/#ingresar'); await p.waitForTimeout(1200);
    await p.fill('input[type=email]:visible', 'dueno@x.cl'); await p.fill('input[type=password]:visible', 'clave123'); await p.press('input[type=password]:visible', 'Enter'); await p.waitForTimeout(2500);
    await p.goto(t.base + '/app/#caja'); await p.reload(); await p.waitForTimeout(2500); await t.sinModales(p);
    const sal = await p.locator('#cjSaldo').innerText().catch(() => '');
    ok(/Partiste con \$?30\.000/.test(sal) && /Llevas \$?35\.000/.test(sal), '#19 Caja muestra "Partiste con $30.000 … Llevas $35.000": ' + sal);
    await t.foto('g196a-caja'); ok(await t.anchoOk(p), 'ancho ok (caja)');
    // #15/#18: la casilla 🔁 Recordar cada mes y todas las casillas visibles ≤ 26 px.
    await p.goto(t.base + '/app/#pagar'); await p.reload(); await p.waitForTimeout(1800); await t.sinModales(p);
    await p.click('#cpNuevo'); await p.waitForTimeout(600);
    const b = await p.locator('#cpMensual').boundingBox();
    ok(b && b.width <= 26 && b.height <= 26, '#15 casilla Recordar cada mes chica: ' + JSON.stringify(b && { w: b.width, h: b.height }));
    await t.foto('g196a-pagar');
    const grandes = [];
    for (const r of ['#mas', '#ajustes', '#clientes', '#productos', '#nuevo-cliente']) {
      await p.goto(t.base + '/app/' + r); await p.reload(); await p.waitForTimeout(1500); await t.sinModales(p);
      grandes.push(...await p.$$eval('input[type=checkbox], input[type=radio]', (xs, r) => xs.filter((x) => x.offsetParent && (x.getBoundingClientRect().width > 26 || x.getBoundingClientRect().height > 26) && getComputedStyle(x).opacity !== '0')
        .map((x) => r + ' ' + (x.id || x.name) + ' ' + Math.round(x.getBoundingClientRect().width) + 'x' + Math.round(x.getBoundingClientRect().height)), r));
    }
    ok(!grandes.length, '#18 ninguna casilla grande en Más/Ajustes/Clientes/Productos: ' + grandes.join(', '));
  } catch (e) { ok(false, e.message); } finally { await t.cerrar(); }
  console.log(f ? '✗ ' + f + ' fallas' : '✓ todo bien'); process.exit(f ? 1 : 0);
})();
