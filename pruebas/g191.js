// G191 · 💰 Billetera: 📆 Caja por día (para quien trabaja por jornadas, p. ej. ferias). Ver un día, anotar en ese día y cerrarlo.
// FALLA con el código viejo (sin #cjModo, #cjDias ni #caja/AAAA-MM-DD). Uso: node g191.js   (ANCHO=320 opcional)
const { abrir } = require('./h');
const { execSync } = require('child_process');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
(async () => {
  execSync(__dirname + '/base.sh /home/user/emprendedor p_g191', { stdio: 'ignore' });
  const t = await abrir('/home/user/emprendedor', 'p_g191'); const p = t.page, su = t.sim.su;
  try {
    const u = await t.sim.crearUsuario('feria@x.cl', 'clave123'); const c = await t.sim.pool.connect();
    await c.query("select set_config('request.jwt.claim.sub', $1, false)", [u.id]); await c.query('select public.aceptar_terminos()');
    const neg = (await c.query("select public.crear_negocio('Puesto feria','almacen',true) ->> 'id' as id")).rows[0].id;
    c.release();
    const hoy = (await su("select (now() at time zone 'America/Santiago')::date::text d"))[0].d;
    const ayer = (await su("select ((now() at time zone 'America/Santiago')::date - 1)::text d"))[0].d;
    // Ayer (día de feria): vendió 30.000 en efectivo y gastó 5.000. Hoy: 12.000 por transferencia.
    await su(`insert into public.caja (id, negocio, tipo, monto, categoria, medio, fecha) values
      (gen_random_uuid(), $1, 'ingreso', 30000, 'Ventas', 'efectivo', ($2::date + time '11:00') at time zone 'America/Santiago'),
      (gen_random_uuid(), $1, 'gasto', 5000, 'Mercadería', 'efectivo', ($2::date + time '09:00') at time zone 'America/Santiago'),
      (gen_random_uuid(), $1, 'ingreso', 12000, 'Ventas', 'transferencia', now())`, [neg, ayer]);
    await p.goto(t.base + '/#ingresar'); await p.waitForTimeout(1200);
    await p.fill('input[type=email]:visible', 'feria@x.cl'); await p.fill('input[type=password]:visible', 'clave123'); await p.press('input[type=password]:visible', 'Enter'); await p.waitForTimeout(2500);

    // 1) Mes: chips Mes/Día y lista día por día (si ayer fue el mes pasado, se mira el mes de ayer)
    await p.goto(t.base + '/app/#caja/' + ayer.slice(0, 7)); await p.reload(); await p.waitForTimeout(2000); await t.sinModales(p);
    ok(await p.locator('#cjModo .chip').count() === 2, '📅/📆 chips para elegir por mes o por día');
    const dAyer = p.locator('#cjDias [data-dia="' + ayer + '"]');
    ok(await dAyer.count() === 1 && /25\.000/.test(await dAyer.innerText()), '📆 lista día por día: ayer balance 25.000');
    await t.foto('g191-mes');

    // 2) Ver el día de ayer: balance, entradas por medio y botón para cerrarlo
    await dAyer.click(); await p.waitForTimeout(1500);
    ok(p.url().endsWith('#caja/' + ayer), 'tocar el día abre #caja/' + ayer);
    const bal = await p.locator('#cjDiaBal').innerText();
    ok(/25\.000/.test(bal) && /30\.000/.test(bal) && /5\.000/.test(bal), 'balance del día 25.000 (entró 30.000 · salió 5.000)');
    ok(!/12\.000/.test(await p.locator('#cjDiaMovs').innerText()), 'lo de hoy no se mezcla con ayer');
    ok(await p.locator('#cjDiaMovs .item').count() === 2, '2 movimientos de ese día');
    ok(await p.locator('#cjCerrar').count() === 0, 'G198 #20: un día pasado ya no se cierra (la caja se abre y cierra por turno, hoy)');

    // 3) Anotar en ese día: el formulario llega con la fecha y vuelve al día
    await p.click('a.btn.verde'); await p.waitForTimeout(1200);
    ok(await p.inputValue('#cjFecha') === ayer, '＋ Ingreso desde el día trae la fecha de ese día');
    for (const k of ['8', '0', '0', '0']) await p.click('.teclado button[aria-label="' + k + '"]');
    await p.click('.chip:has-text("Ventas")'); await p.click('button.btn.primario:has-text("Guardar")'); await p.waitForTimeout(1800);
    ok(p.url().endsWith('#caja/' + ayer), 'al guardar vuelve al día');
    ok(/33\.000/.test(await p.locator('#cjDiaBal').innerText()), 'balance del día sube a 33.000');
    const fx = (await su("select ((fecha at time zone 'America/Santiago')::date)::text d from public.caja where negocio = $1 and monto = 8000", [neg]))[0];
    ok(fx && fx.d === ayer, '💾 servidor guarda el ingreso con fecha de ayer');

    // 4) Cerrar el día (cierre de caja de esa fecha) y verlo cerrado
    // G198 #20: desde HOY → 💵 Abrir o cerrar caja (caja universal) → cerrar → el día de hoy se ve 🔒
    await p.evaluate((d) => { location.hash = '#caja/' + d; }, hoy); await p.waitForTimeout(1500);
    await p.click('#cjCerrar'); await p.waitForTimeout(2000);
    ok(p.url().endsWith('#cierre') && await p.locator('[data-cj="cerrada"]').count() === 1, 'el botón abre la caja (cerrada, con 🔓 Abrir)');
    ok(await p.locator('#ccVerDia').count() === 1, '📆 desde la caja se puede volver a ver el día');
    await p.fill('#cjIni', '0'); await p.click('[data-cj="abrir"]'); await p.waitForTimeout(2000);
    const esp = (await p.locator('#cjEsp').innerText()).replace(/\D/g, '');
    await p.fill('#cjCont', esp); await p.click('[data-cj="cerrar"]'); await p.waitForTimeout(1500);
    const ci = (await su('select diferencia from public.cfx_caja_turnos where negocio = $1 and cerrada is not null', [neg]))[0];
    ok(ci && ci.diferencia === 0, '🔒 caja cerrada en el servidor y cuadra');
    await p.click('#ccVerDia'); await p.waitForTimeout(1500);
    ok(await p.locator('#cjCerrado').count() === 1 && await p.locator('#cjCerrar').count() === 0, 'el día se ve 🔒 cerrado');
    await t.foto('g191-dia'); ok(await t.anchoOk(p), 'ancho ok');

    // 5) Recuerda el modo: con "Por día" elegido, la Caja abre en hoy
    await p.click('#cjModo .chip:has-text("Por día")'); await p.waitForTimeout(800);
    await p.goto(t.base + '/app/#caja'); await p.waitForTimeout(1500);
    ok(await p.locator('#cjDiaBal').count() === 1 && /12\.000/.test(await p.locator('#cjDiaBal').innerText()), 'Caja recuerda "por día" y abre hoy (12.000)');
    ok(/Hoy/.test(await p.locator('h2').first().innerText()), 'título "Hoy"');
    await p.click('#cjModo .chip:has-text("Por mes")'); await p.waitForTimeout(1200);
    await p.goto(t.base + '/app/#inicio'); await p.waitForTimeout(800); await p.goto(t.base + '/app/#caja'); await p.waitForTimeout(1500);
    ok(await p.locator('#cjDiaBal').count() === 0 && /Balance del mes/.test(await p.locator('.kpi.hero').innerText()), 'volver a "por mes" también se recuerda');
    // mes de hoy: el día con la caja cerrada lleva 🔒 (G198 #20: se cerró hoy)
    await p.goto(t.base + '/app/#caja/' + hoy.slice(0, 7)); await p.waitForTimeout(1500);
    ok(await p.locator('#cjDias [data-dia="' + hoy + '"] .tag[title="Día cerrado"]').count() === 1, 'en el mes, el día cerrado lleva 🔒');
    const err = t.errores.filter((e) => !/favicon|ERR_|turnstile/i.test(e));
    ok(!err.length, 'sin errores de consola ' + err.slice(0, 3).join(' | '));
  } catch (e) { console.log('✗ ERROR', e.message); f++; }
  await t.cerrar(); console.log(f ? '❌ ' + f + ' fallas' : '✅ G191 OK'); process.exit(f ? 1 : 0);
})();
