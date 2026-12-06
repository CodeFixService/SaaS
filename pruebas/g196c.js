// G196 c · BiciTaller #8 🚲 bicis guardadas del cliente (al volver se eligen con un toque en el ingreso y desde 👥 Clientes),
// #11 ⏰ recordatorio PROPIO por cliente (desde la entrega, cada N meses, M veces; editable; push solo con cuenta; vuelve a contar en cada entrega),
// #14 🔑 código de 5 dígitos por orden: lo ve SOLO el cliente (/r/), cualquiera del equipo lo comprueba (5 errores → espera).
// FALLA con lo viejo (no existen taller_cliente_bicis, recordatorios_cliente, codigo_retiro ni las pantallas). Uso: ANCHO=320 node g196c.js
const { abrir } = require('./h'); const { APPS, entrar, execSync } = require('./apps6');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const falla = async (fn) => { try { await fn(); return null; } catch (e) { return e.message || String(e); } };
(async () => {
  const [repo, db, prep] = APPS.bicitaller;
  execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
  const t = await abrir(repo, db); const p = t.page, su = t.sim.su;
  const C = async (email, expr, args) => (await su("select " + expr + " as r from (select set_config('request.jwt.claim.sub', (select id::text from auth.users where email = $1), true)) x", [email].concat(args || [])))[0].r;
  try {
    const [url, email] = await prep(t);
    const tid = (await su("select taller_id from public.perfiles where id = (select id from auth.users where email = $1)", [email]))[0].taller_id;
    // ---------- #8 SQL ----------
    const ing = (bici, ficha, serie) => JSON.stringify({ nombre: 'Lucía Rojas', telefono: '+56 9 1111 2222', email: 'lu@x.cl', bici, ingreso: { ficha: Object.assign({ bici }, ficha), serie } });
    const o1 = await C(email, 'public.taller_ingreso_nueva($2)', [ing('Trek Marlin 5', { aro: '29', color: 'Negro', tipo: 'MTB' }, 'WTU123')]);
    await C(email, 'public.taller_ingreso_nueva($2)', [ing('Oxford Mercury', { color: 'Rojo' }, '')]);
    await C(email, 'public.taller_ingreso_nueva($2)', [ing('Trek Marlin 5', { aro: '29', color: 'Negro', tipo: 'MTB' }, 'WTU123')]);
    await su("insert into public.pasaportes (taller_id, bici, color, dueno, telefono, tel_norm) values ($1, 'Specialized Rockhopper', 'Verde', 'Lucía', '+56911112222', public.tel_norm('+56911112222'))", [tid]);
    await C(email, 'public.taller_ingreso_nueva($2)', [JSON.stringify({ nombre: 'Pedro Soto', telefono: '+56933334444', bici: 'Bianchi', ingreso: {} })]);
    let x = await C(email, 'public.taller_cliente_bicis($2)', ['911112222']);
    ok(x.length === 1 && x[0].nombre === 'Lucía Rojas' && x[0].email === 'lu@x.cl', '#8 por WhatsApp sale el cliente (' + x.length + ')');
    const bs = (x[0] || {}).bicis || [];
    ok(bs.length === 3 && bs.some((b) => b.modelo === 'Trek Marlin 5' && b.ficha.aro === '29' && b.serie === 'WTU123') && bs.some((b) => b.modelo === 'Specialized Rockhopper'),
      '#8 sus 3 bicis guardadas, sin repetir (órdenes + pasaporte, con ficha y serie): ' + bs.map((b) => b.modelo).join(' / '));
    x = await C(email, 'public.taller_cliente_bicis($2)', ['luc']);
    ok(x.length === 1 && x[0].tel_norm === '56911112222', '#8 también por nombre (3+ letras)');
    ok(JSON.stringify(await C(email, 'public.taller_cliente_bicis($2)', ['12'])) === '[]' && JSON.stringify(await C(email, 'public.taller_cliente_bicis($2)', ['%'])) === '[]', '🔒 #8 con 1-2 letras o % no lista a todos');
    ok(/Sin acceso|permission/i.test(await falla(() => C('nadie@x.cl', 'public.taller_cliente_bicis($2)', ['911112222'])) || ''), '🔒 #8 fuera del taller: sin acceso');
    // ---------- #14 SQL ----------
    const cod = (await su('select codigo_retiro from public.reservas where id = $1', [o1]))[0].codigo_retiro;
    ok(/^\d{5}$/.test(cod), '#14 la orden nueva trae código de 5 dígitos (' + cod + ')');
    const res = await C(email, 'public.taller_reservas(current_date, current_date, null, $2)', [o1]);
    ok(res[0] && res[0].tiene_codigo === true && !JSON.stringify(res).includes('"' + cod + '"') && res[0].codigo_retiro === undefined, '🔒 #14 el equipo NO recibe el código (solo tiene_codigo)');
    const tok = (await su('select token from public.reservas where id = $1', [o1]))[0].token;
    ok((await su('select public.reserva_ver($1) as r', [tok]))[0].r.codigo_retiro === cod, '#14 el cliente lo ve en su link');
    const malo = cod === '00000' ? '11111' : '00000';
    x = await C(email, 'public.taller_retiro_verificar($2, $3)', [o1, malo]);
    ok(x.ok === false && x.quedan === 4, '#14 código malo → no coincide (quedan ' + x.quedan + ')');
    for (let i = 0; i < 4; i++) await C(email, 'public.taller_retiro_verificar($2, $3)', [o1, malo]);
    x = await C(email, 'public.taller_retiro_verificar($2, $3)', [o1, cod]);
    ok(x.ok === false && x.espera > 0, '🛡️ #14 5 errores → espera ' + x.espera + ' min (ni con el bueno)');
    await su("update public.reservas set retiro_fallo_at = now() - interval '11 minutes' where id = $1", [o1]);
    x = await C(email, 'public.taller_retiro_verificar($2, $3)', [o1, cod]);
    ok(x.ok === true && (await su('select retiro_ok_at from public.reservas where id = $1', [o1]))[0].retiro_ok_at, '#14 pasado el rato, el código bueno → ✅ comprobado');
    // ---------- #11 SQL ----------
    const hoy = (await su("select current_date::text as d"))[0].d;
    x = await C(email, 'public.taller_recordatorio_guardar($2)', [JSON.stringify({ telefono: '+56911112222', nombre: 'Lucía Rojas', desde: '2025-01-15', cada: 6, veces: 5, nota: 'Ajuste de cambios' })]);
    const esperado = []; for (let k = 1; k <= 5; k++) { const d = new Date(Date.UTC(2025, k * 6, 15)).toISOString().slice(0, 10); esperado.push(d); }
    const pasadas = esperado.filter((d) => d < hoy).length;
    ok(x.existe && x.cada === 6 && x.veces === 5 && x.hechos === pasadas && x.proxima === esperado[pasadas], '#11 desde 15/01/2025 cada 6 meses × 5: las pasadas cuentan (' + x.hechos + '), próxima ' + x.proxima);
    ok(/entre 1 y 24/.test(await falla(() => C(email, 'public.taller_recordatorio_guardar($2)', [JSON.stringify({ telefono: '+56911112222', desde: hoy, cada: 40, veces: 1 })])) || ''), '🛡️ #11 meses fuera de rango → error');
    await C(email, 'public.taller_recordatorio_guardar($2)', [JSON.stringify({ telefono: '+56911112222', nombre: 'Lucía Rojas', desde: hoy, cada: 1, veces: 3, nota: 'Ajuste de cambios' })]);
    // entrega: vuelve a contar desde hoy
    await su("update public.recordatorios_cliente set desde = '2020-01-01', hechos = 2 where tel_norm = '56911112222'");
    await C(email, "public.taller_estado($2, 'completada')", [o1]);
    x = (await su("select desde::text, hechos from public.recordatorios_cliente where tel_norm = '56911112222'"))[0];
    ok(x.desde === hoy && x.hechos === 0, '#11 al entregar otra orden vuelve a contar desde la entrega (' + x.desde + ', ' + x.hechos + ')');
    // le toca (forzado): sale en Recordatorios como propio; el de la regla general NO se duplica
    await su("update public.recordatorios_cliente set desde = current_date - interval '1 month' where tel_norm = '56911112222'");
    await su("update public.reservas set proxima_mantencion = current_date - 1 where id = $1", [o1]);
    let rec = await C(email, 'public.taller_recordatorios()');
    const lu = rec.lista.filter((c) => c.nombre === 'Lucía Rojas');
    ok(lu.length === 1 && lu[0].regla === true && lu[0].nota === 'Ajuste de cambios' && rec.programados.length === 1, '#11 Recordatorios: Lucía sale 1 vez, por su regla propia (' + lu.length + ')');
    // push solo con cuenta
    await t.sim.crearUsuario('lucia@x.cl', 'clave123', { rol: 'cliente', taller: tid, nombre: 'Lucía' });
    await su("update public.reservas set cliente_id = (select id from auth.users where email = 'lucia@x.cl') where tel_norm = '56911112222'");
    await su('select public.tareas_periodicas()');
    x = (await su("select hechos from public.recordatorios_cliente where tel_norm = '56911112222'"))[0];
    const av = await su("select titulo from public.notificaciones where usuario_id = (select id from auth.users where email = 'lucia@x.cl') and titulo like '%Ajuste de cambios%'").catch(async () => su("select * from public.notificaciones where titulo like '%Ajuste de cambios%'"));
    ok(x.hechos === 1 && av.length === 1, '#11 con cuenta: le llega el aviso solo ("🔧 Ajuste de cambios") y cuenta 1 vez (' + x.hechos + ', avisos ' + av.length + ')');
    await su('select public.tareas_periodicas()');
    ok((await su("select hechos from public.recordatorios_cliente where tel_norm = '56911112222'"))[0].hechos === 1, '#11 no se repite hasta la siguiente fecha');

    // ---------- Pantallas ----------
    await su("update public.recordatorios_cliente set desde = current_date - interval '1 month', hechos = 0 where tel_norm = '56911112222'");
    for (const tema of ['dark', 'light']) {
      await p.emulateMedia({ colorScheme: tema });
      if (tema === 'dark') await entrar(p, t.base, url, email, 'clave123'); else { await p.goto(t.base + '/taller/'); await p.waitForTimeout(2500); }
      await t.sinModales(p);
      // #8 Recibir bici: escribe el WhatsApp → salen sus bicis → toca una
      await p.evaluate(() => document.getElementById('hOrden').click()); await p.waitForTimeout(600);
      await p.fill('#oT', '9 1111 2222'); await p.waitForTimeout(1500);
      const chips = await p.locator('#oSus [data-bi]').allTextContents();
      ok(chips.some((c) => c.includes('Trek Marlin 5')) && chips.some((c) => c.includes('Specialized')), '#8 ' + tema + ': al escribir el WhatsApp salen sus bicis (' + chips.length + ')');
      await p.locator('#oSus [data-bi]', { hasText: 'Trek Marlin 5' }).first().click(); await p.waitForTimeout(500);
      const v = await p.evaluate(() => ({ n: document.getElementById('oN').value, b: document.getElementById('oB').value, e: document.getElementById('oE').value,
        aro: (document.querySelector('#oIng input[data-f=aro]') || {}).value, serie: (document.querySelector('#oIng [data-serie]') || {}).value,
        fuera: [...document.querySelectorAll('dialog[open] *')].filter((x) => x.getClientRects().length && x.getBoundingClientRect().right > innerWidth + 1 && !(x.parentElement && /auto|scroll/.test(getComputedStyle(x.parentElement).overflowX))).length }));
      ok(v.n === 'Lucía Rojas' && v.b === 'Trek Marlin 5' && v.e === 'lu@x.cl' && v.aro === '29' && v.serie === 'WTU123', '#8 un toque rellena cliente, bici y ficha (' + JSON.stringify(v) + ')');
      ok(v.fuera === 0, '#8 ' + tema + ' nada se sale a ' + (await p.evaluate(() => innerWidth)) + ' px');
      await t.foto('g196c-ingreso-' + tema);
      if (tema === 'light') {
        await p.click('#oOk'); await p.waitForTimeout(2000);
        ok(await p.locator('#dRet').isVisible(), '#14 la orden nueva muestra 🔑 Código de retiro');
        await p.fill('#dCod', '1'); await p.click('#dCodOk'); await p.waitForTimeout(300);
        ok(/5 dígitos/.test(await p.textContent('#dCodR')), '#14 pide 5 dígitos');
        const nid = (await su("select id, codigo_retiro from public.reservas order by created_at desc limit 1"))[0];
        await p.fill('#dCod', nid.codigo_retiro); await p.click('#dCodOk'); await p.waitForTimeout(900);
        ok(/Coincide/.test(await p.textContent('#dCodR')), '#14 código correcto → ✅ Coincide');
        await t.foto('g196c-codigo');
        await p.click('#dRecC'); await p.waitForTimeout(900);
        ok(await p.locator('#rcC').inputValue() === '1' && await p.locator('#rcV').inputValue() === '3' && (await p.locator('#rcL li').count()) === 3, '#11 desde la orden: ⏰ Recordatorio con lo guardado y sus 3 fechas');
        await p.fill('#rcV', '5'); await p.waitForTimeout(200);
        ok((await p.locator('#rcL li').count()) === 5, '#11 al cambiar las veces se ven las fechas al tiro');
        await p.click('#rcOk'); await p.waitForTimeout(900);
        ok((await su("select veces from public.recordatorios_cliente where tel_norm = '56911112222'"))[0].veces === 5, '#11 ✏️ editado y guardado (5 veces)');
        // /r/ del cliente
        const p2 = (await t.nuevo()).page; await p2.emulateMedia({ colorScheme: 'dark' });
        const tk = (await su("select token, codigo_retiro from public.reservas where id = $1", [nid.id]))[0];
        await p2.goto(t.base + '/r/?t=' + tk.token); await p2.waitForTimeout(2000);
        ok((await p2.textContent('#codRet')) === tk.codigo_retiro && await p2.locator('#cRet').isVisible(), '#14 el cliente ve su código en el link');
        await t.foto('g196c-r', p2);
      }
    }
    // #8 Clientes → 🚲
    await p.goto(t.base + '/taller/#clientes'); await p.waitForTimeout(800);
    await p.evaluate(() => document.querySelector('[data-v="clientes"]').click()); await p.waitForTimeout(1500);
    await p.locator('#cLista [data-bicis]').first().click(); await p.waitForTimeout(1200);
    const lis = await p.locator('#cbL li').count();
    ok(lis === 3, '#8 👥 Clientes → 🚲 muestra sus bicis (' + lis + ')');
    await t.foto('g196c-clientes');
    await p.locator('#cbL [data-cb]').nth(1).click(); await p.waitForTimeout(800);
    ok((await p.inputValue('#oN')) === 'Lucía Rojas' && (await p.inputValue('#oB')) !== '', '#8 ＋ Recibir abre el ingreso relleno');
    await t.sinModales(p);
    // #11 Recordatorios
    await p.goto(t.base + '/taller/#mas/recordar'); await p.waitForTimeout(2500);
    const txt = await p.evaluate(() => (document.querySelector('#rcProg') || {}).textContent || '');
    ok(/Lucía Rojas/.test(txt) && /cada 1 mes/.test(txt) && /de 5/.test(txt), '#11 🔔 Recordatorios → ⏰ Programados por cliente (' + txt.slice(0, 80) + ')');
    await t.foto('g196c-recordatorios');
    const err = t.errores.filter((e) => !/ERR_TUNNEL|ERR_NAME|Failed to load resource|ERR_CONNECTION/.test(e)); ok(!err.length, 'sin errores de JS (' + err.slice(0, 2).join(' | ') + ')');
  } catch (e) { ok(false, 'excepción: ' + e.message); }
  await t.cerrar();
  console.log(f ? '❌ ' + f + ' fallas' : '✅ todo OK'); process.exit(f ? 1 : 0);
})();
