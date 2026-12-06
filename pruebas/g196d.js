// G196 d · BiciTaller #7 🗄️ la orden de trabajo agrega servicios/repuestos desde el cajón del núcleo (sin la lista larga), ✏️ Otro y
// 📦 Nuevo producto (queda en Repuestos con su stock y entra a la orden); #12 🎟️ puntos (cada $5.000 cobrados = 1 punto, premios configurables,
// canje desde la orden con candado); #15 🎨 rueda de colores con colores listos y filtros (núcleo, las 6 apps).
// FALLA con lo viejo (no existen taller_puntos*, #dCj, Nuevo producto ni los colores listos). Uso: ANCHO=320 node g196d.js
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
    // ---------- #12 SQL ----------
    const reg = (await su("select nombre from public.cfx_modulos_registro where clave = 'puntos'"))[0];
    ok(reg && /Puntos y premios/.test(reg.nombre), '#12 ficha "🎟️ Puntos y premios" en el registro del CM');
    await su("update public.cfx_modulos_registro set prendido = false where clave = 'puntos'");
    ok((await C(email, 'public.taller_puntos($2)', ['911112222'])).bloqueado === true, '#12 módulo 🎟️ apagado → bloqueado');
    await su("update public.cfx_modulos_registro set prendido = true where clave in ('puntos', 'stock')");
    const orden = async (total) => {
      const id = await C(email, 'public.taller_ingreso_nueva($2)', [JSON.stringify({ nombre: 'Lucía Rojas', telefono: '+56 9 1111 2222', bici: 'Trek', ingreso: {} })]);
      await su("update public.reservas set total = $2, items = jsonb_build_array(jsonb_build_object('nombre', 'Mantención', 'cant', 1, 'precio', $2::int)), estado = 'lista' where id = $1", [id, total]);
      return id;
    };
    const o1 = await orden(18000), o2 = await orden(14500);
    let x = await C(email, 'public.taller_puntos($2)', ['911112222']);
    ok(x.saldo === 0 && x.cfg.cada === 5000 && x.cfg.premios.length === 4 && /transmisi/i.test(x.cfg.premios[0].t), '#12 sin cobrar no suma; 4 premios de ejemplo (' + x.cfg.premios.map((k) => k.t + ' ' + k.pts).join(' / ') + ')');
    await C(email, "public.taller_caja_cobrar($2, 'efectivo')", [o1]); await C(email, "public.taller_caja_cobrar($2, 'tarjeta')", [o2]);
    x = await C(email, 'public.taller_puntos($2)', ['+56911112222']);
    ok(x.gastado === 32500 && x.ganados === 6 && x.saldo === 6 && x.falta === 2500, '#12 cobrado $32.500 → 6 puntos, le faltan $2.500 (' + JSON.stringify([x.gastado, x.ganados, x.saldo, x.falta]) + ')');
    x = await C(email, 'public.taller_puntos_canjear($2, 0, null)', ['911112222']);
    ok(x.saldo === 1 && x.usados === 5 && x.premio && x.pts === 5, '#12 canjear premio de 5 → queda 1');
    ok(/faltan 4/i.test(await falla(() => C(email, 'public.taller_puntos_canjear($2, 0, null)', ['911112222'])) || ''), '🛡️ #12 sin puntos suficientes → "Le faltan 4 puntos"');
    ok(/ya no existe/.test(await falla(() => C(email, 'public.taller_puntos_canjear($2, 9, null)', ['911112222'])) || ''), '🛡️ #12 premio que no existe → error');
    await su("insert into auth.users (id, email) values (gen_random_uuid(), 'otro@x.cl') on conflict do nothing").catch(() => {});
    ok(/Sin acceso|permission/i.test(await falla(() => C('nadie@x.cl', 'public.taller_puntos($2)', ['911112222'])) || ''), '🔒 #12 fuera del taller: sin acceso');
    ok(/entre \$500/.test(await falla(() => C(email, 'public.taller_puntos_cfg($2)', [JSON.stringify({ cada: 10, premios: [] })])) || ''), '🛡️ #12 "cada" fuera de rango → error');
    const k1 = (await su("select id from public.caja where reserva_id = $1", [o2]))[0].id;
    await C(email, 'public.taller_caja_anular($2)', [k1]);
    x = await C(email, 'public.taller_puntos($2)', ['911112222']);
    ok(x.ganados === 3 && x.saldo === 0, '#12 cobro anulado → sus puntos se restan solos (ganados ' + x.ganados + ', saldo ' + x.saldo + ')');
    await C(email, "public.taller_caja_cobrar($2, 'tarjeta')", [o2]);
    // cliente con cuenta: ve sus puntos (para su app)
    await t.sim.crearUsuario('lucia@x.cl', 'clave123', { rol: 'cliente', taller: tid, nombre: 'Lucía' });
    await su("update public.perfiles set telefono = '+56911112222' where id = (select id from auth.users where email = 'lucia@x.cl')");
    const cp = await C('lucia@x.cl', 'public.cliente_puntos()');
    ok(cp.length === 1 && cp[0].saldo === 1 && cp[0].taller === 'Bici Ana', '#12 el cliente con cuenta ve sus puntos (' + JSON.stringify(cp.map((k) => [k.taller, k.saldo])) + ')');
    const o3 = await C(email, 'public.taller_ingreso_nueva($2)', [JSON.stringify({ nombre: 'Lucía Rojas', telefono: '+56 9 1111 2222', bici: 'Trek', ingreso: {} })]);
    await su("update public.reservas set total = 25000, estado = 'lista' where id = $1", [o3]); await C(email, "public.taller_caja_cobrar($2, 'efectivo')", [o3]);
    await su("update public.reservas set estado = 'recibida' where id = $1", [o3]);  // la vuelve a traer (para abrirla en pantalla)
    const o4 = await C(email, 'public.taller_ingreso_nueva($2)', [JSON.stringify({ nombre: 'Lucía Rojas', telefono: '+56 9 1111 2222', bici: 'Trek', ingreso: {} })]);

    // ---------- Pantallas ----------
    for (const tema of ['dark', 'light']) {
      await p.emulateMedia({ colorScheme: tema });
      if (tema === 'dark') await entrar(p, t.base, url, email, 'clave123'); else { await p.goto(t.base + '/taller/'); await p.waitForTimeout(2500); }
      await t.sinModales(p);
      await p.evaluate((id) => { location.hash = 'hoy'; }, o4); await p.waitForTimeout(300);
      // abre la orden por la lista de Órdenes (Más → 🧾)
      await p.goto(t.base + '/taller/#mas/ordenes'); await p.reload(); await p.waitForTimeout(2500);
      await p.locator('[data-oid="' + (tema === 'dark' ? o4 : o3) + '"]').click(); await p.waitForTimeout(2000);
      ok(await p.locator('#dCj .cj-btn').isVisible() && !(await p.locator('#dAddS').count()), '#7 ' + tema + ': la orden trae el cajón (sin la lista larga de antes)');
      await p.click('#dCj .cj-btn'); await p.waitForTimeout(300);
      const cats = await p.locator('#dCj [data-cj-cat]').allTextContents();
      ok(cats.some((c) => /Servicios/.test(c)) && cats.some((c) => /fábrica/.test(c)), '#7 categorías plegables: ' + cats.map((c) => c.replace(/\s+/g, ' ').trim()).join(' / '));
      await p.locator('#dCj [data-cj-cat]', { hasText: 'Servicios' }).click(); await p.waitForTimeout(200);
      const op = p.locator('#dCj [data-cj-id^="s:"]').first(); const nomS = (await op.locator('b').textContent()).trim();
      await op.click(); await p.waitForTimeout(150); await op.click(); await p.waitForTimeout(250);
      let its = await p.evaluate(() => [...document.querySelectorAll('#dItems .it')].map((d) => [d.querySelector('[data-k=nombre]').value, d.querySelector('[data-k=cant]').value]));
      ok(its.length === 1 && its[0][0] === nomS && its[0][1] === '2' && (await op.locator('.cj-mas').textContent()) === '2', '#7 tocar 2 veces "' + nomS + '" = 1 ítem × 2 (y el cajón muestra 2)');
      if (tema === 'dark') {
        await p.click('#dCj [data-cj-nuevo]'); await p.waitForTimeout(500);
        await p.fill('#pnN', 'Cámara 29 presta'); await p.fill('#pnP', '6990'); await p.fill('#pnS', '4'); await p.fill('#pnC', '2');
        await t.foto('g196d-nuevo-' + tema);
        await p.click('#pnOk'); await p.waitForTimeout(1500);
        const rp = await su("select stock, precio from public.repuestos where nombre = 'Cámara 29 presta'");
        its = await p.evaluate(() => [...document.querySelectorAll('#dItems .it')].map((d) => [d.querySelector('[data-k=nombre]').value, d.querySelector('[data-k=cant]').value, d.querySelector('[data-k=precio]').value]));
        ok(rp.length === 1 && rp[0].stock === 4 && rp[0].precio === 6990 && its.some((i) => i[0] === 'Cámara 29 presta' && i[1] === '2' && i[2] === '6990'), '#7 📦 Nuevo producto: queda en Repuestos (stock 4) y entra a la orden × 2');
        await p.click('#dCj [data-cj-otro]'); await p.waitForTimeout(300);
        ok(await p.evaluate(() => document.activeElement && document.activeElement.dataset.k === 'nombre' && document.activeElement.value === ''), '#7 ✏️ Otro → fila nueva para escribir');
        await p.click('#dGuardar'); await p.waitForTimeout(1200);
        // entregar: el stock baja solo
        await su("update public.reservas set estado = 'lista' where id = $1", [o4]);
        await C(email, "public.taller_estado($2, 'completada')", [o4]);
        ok((await su("select stock from public.repuestos where nombre = 'Cámara 29 presta'"))[0].stock === 2, '#7 al entregar, el stock del producto nuevo baja solo (4 → 2)');
      }
      const fuera = await p.evaluate(() => [...document.querySelectorAll('#v-detalle *')].filter((x) => x.getClientRects().length && x.getBoundingClientRect().right > innerWidth + 1 && !(x.parentElement && /auto|scroll/.test(getComputedStyle(x.parentElement).overflowX))).length);
      ok(fuera === 0, '#7 ' + tema + ' nada se sale a ' + (await p.evaluate(() => innerWidth)) + ' px');
      await t.foto('g196d-orden-' + tema);
      // #12 desde la orden o3 (recibida): 🎟️ Puntos → canjear
      if (tema === 'light') {
        await p.click('#dPts'); await p.waitForTimeout(1200);
        const sal = (await p.textContent('.bt-pts b')).trim();
        ok(sal === '6', '#12 🎟️ Puntos de Lucía en la orden: ' + sal);
        await t.foto('g196d-puntos');
        await p.locator('[data-cj="0"]').click(); await p.waitForTimeout(400); await p.click('[data-si]'); await p.waitForTimeout(1500);
        ok((await p.textContent('.bt-pts b')).trim() === '1', '#12 canjeado → queda 1');
        const tr = await su('select items from public.reservas where id = $1', [o3]);
        ok(JSON.stringify(tr[0].items).includes('🎁 Premio'), '#12 el premio queda anotado en la orden');
        await t.sinModales(p);
        // Más → 🎟️ Puntos y premios
        await p.goto(t.base + '/taller/#mas/puntos'); await p.reload(); await p.waitForTimeout(2500);
        ok(await p.locator('#ptC').isVisible() && (await p.locator('[data-pi]').count()) === 4, '#12 Más → 🎟️ Puntos y premios con 4 premios');
        await p.fill('#ptC', '10000'); await p.locator('[data-pi="1"] [data-pk=t]').fill('Lavado gratis'); await p.locator('[data-pi="1"] [data-pk=pts]').fill('3');
        await p.click('#ptMas'); await p.waitForTimeout(200);
        await p.locator('[data-pi="4"] [data-pk=t]').fill('Cadena nueva'); await p.locator('[data-pi="4"] [data-pk=pts]').fill('30');
        await p.click('#ptOk'); await p.waitForTimeout(1200);
        const cfg = (await su('select puntos from public.talleres where id = $1', [tid]))[0].puntos;
        ok(cfg.cada === 10000 && cfg.premios.length === 5 && cfg.premios[1].t === 'Lavado gratis' && cfg.premios[4].pts === 30, '#12 ✏️ premios y "cada" guardados (' + cfg.premios.map((k) => k.t).join(' / ') + ')');
        await t.foto('g196d-premios');
      }
      // #15 🎨 rueda: colores listos con filtros
      await p.evaluate(() => { window.__r = CFX_RUEDA.abrir({ color: '#16a34a', titulo: 'Color de la app' }); }); await p.waitForTimeout(600);
      const n1 = await p.locator('.cfx-rd-lis button').count(), fs = await p.locator('[data-rd-f]').allTextContents();
      ok(n1 >= 16 && fs.join('|') === 'Vivos|Pastel|Oscuros|Neutros|Tierra', '#15 ' + tema + ': colores listos (' + n1 + ') con filtros ' + fs.join('/'));
      await p.click('[data-rd-f="pastel"]'); await p.waitForTimeout(200);
      const c1 = await p.locator('.cfx-rd-lis button').first().getAttribute('data-rd-c');
      await p.locator('.cfx-rd-lis button').first().click(); await p.waitForTimeout(200);
      ok(c1 === '#fca5a5' && (await p.inputValue('.cfx-rd-hex')).toLowerCase() === c1, '#15 filtro Pastel → un toque pone el color y su código (' + c1 + ')');
      const fr = await p.evaluate(() => [...document.querySelectorAll('dialog.cfx-rd *')].filter((x) => x.getClientRects().length && x.getBoundingClientRect().right > innerWidth + 1 && !(x.parentElement && /auto|scroll/.test(getComputedStyle(x.parentElement).overflowX))).length);
      ok(fr === 0, '#15 ' + tema + ' la rueda no se sale');
      await t.foto('g196d-rueda-' + tema);
      await p.click('.cfx-rd-no'); await p.waitForTimeout(300);
    }
    const err = t.errores.filter((e) => !/ERR_TUNNEL|ERR_NAME|Failed to load resource|ERR_CONNECTION/.test(e)); ok(!err.length, 'sin errores de JS (' + err.slice(0, 2).join(' | ') + ')');
  } catch (e) { ok(false, 'excepción: ' + e.message); }
  await t.cerrar();
  console.log(f ? '❌ ' + f + ' fallas' : '✅ todo OK'); process.exit(f ? 1 : 0);
})();
