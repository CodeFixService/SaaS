// G186 b · 🗄️ Listas en CAJÓN (parte 2): Barbería (Agendar una hora: servicios varios · Anotar corte: uno) · BiciTaller (Recibir bici:
//   accesorios con casillas + partes en un cajón con resumen) · Billetera (productos de Venta en cajón + 🧮 Calcular). FALLA con lo viejo.
// Uso: ANCHO=384 node g186b.js
const { abrir } = require('./h'); const { APPS, entrar, execSync } = require('./apps6');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
(async () => {
  // ---------- Barbería ----------
  {
    const [repo, db, prep] = APPS.barberia;
    execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
    const t = await abrir(repo, db); const p = t.page;
    try {
      const [url, email] = await prep(t);
      const b = (await t.sim.su('select id from public.barberias limit 1'))[0].id;
      await t.sim.su('delete from public.servicios where barberia_id = $1', [b]);
      for (const [n, pr, du, c] of [['Corte clásico', 8000, 30, 'Cortes'], ['Corte degradé', 10000, 40, 'Cortes'], ['Barba', 5000, 20, 'Barba'], ['Perfilado', 3000, 15, 'Barba'], ['Tinte', 15000, 60, 'Color']])
        await t.sim.su('insert into public.servicios (barberia_id, nombre, precio, duracion, categoria) values ($1,$2,$3,$4,$5)', [b, n, pr, du, c]);
      await entrar(p, t.base, url, email, 'clave123'); await p.goto(t.base + '/equipo/'); await p.waitForTimeout(3000); await t.sinModales(p);
      await p.evaluate(() => { const x = document.getElementById('bHoraHoy') || document.getElementById('cNueva'); x.click(); }); await p.waitForTimeout(1200);
      ok(await p.locator('.sheet [data-servs] .cj').count() === 1 && await p.locator('.sheet .chip[data-s]').count() === 0, 'Barbería: Agendar → servicios en un cajón (sin botones hacia abajo)');
      ok(!(await p.locator('.sheet [data-servs] .cj-pan').isVisible()), 'Barbería: el cajón parte cerrado');
      await p.click('.sheet [data-servs] .cj-btn'); await p.click('.sheet [data-cj-cat="Cortes"]'); await p.click('.sheet [data-cj-cat="Barba"]');
      await p.click('.sheet .cj-op:has-text("Corte clásico")'); await p.click('.sheet .cj-op:has-text("Barba")');
      ok(await p.inputValue('.sheet [data-min]') !== '' && +await p.inputValue('.sheet [data-min]') >= 50, 'Barbería: elegir 2 servicios calcula la duración (' + await p.inputValue('.sheet [data-min]') + ' min)');
      ok((await p.locator('.sheet [data-servs] .cj-btn small').innerText()).includes('Corte clásico'), 'Barbería: el botón cerrado resume lo elegido');
      await t.foto('g186b-barberia');
    } catch (e) { ok(false, 'Barbería: ' + e.message); } finally { await t.cerrar(); }
  }
  // ---------- BiciTaller ----------
  {
    execSync(__dirname + '/base.sh /home/user/taller p_g186b', { stdio: 'ignore' });
    const t = await abrir('/home/user/taller', 'p_g186b'); const p = t.page;
    try {
      await t.sim.crearUsuario('taller@x.cl', 'clave123', { rol: 'taller', taller_nombre: 'Bici Ana', nombre: 'Ana' });
      await t.sim.su('update public.perfiles set terminos_at = now()').catch(() => {});
      await p.goto(t.base + '/'); await p.waitForTimeout(1500);
      await p.fill('input[type=email]:visible', 'taller@x.cl'); await p.fill('input[type=password]:visible', 'clave123'); await p.press('input[type=password]:visible', 'Enter');
      await p.waitForTimeout(3500); await t.sinModales(p);
      await p.click('#hOrden'); await p.waitForSelector('#oIng .cfxi', { timeout: 8000 });
      ok(await p.locator('#oIng [data-acc-cj] .cj').count() === 1 && !(await p.locator('#oIng [data-acc-cj] .cj-pan').isVisible()), 'BiciTaller: accesorios en un cajón cerrado');
      ok(await p.locator('#oIng [data-zonas] .cj').count() === 1 && !(await p.locator('#oIng [data-z="Marco"]').isVisible()), 'BiciTaller: las partes de la bici en un cajón cerrado');
      await p.click('#oIng [data-acc-cj] .cj-btn'); await p.click('#oIng [data-cj-id="Luces"]'); await p.click('#oIng [data-cj-id="Bombín"]');
      await p.click('#oIng [data-zonas] .cj-btn'); await p.click('#oIng [data-z="Marco"]'); await p.click('#oIng [data-z="Frenos"]'); await p.click('#oIng [data-z="Frenos"]');
      ok(/1 bien · 1 revisar/.test(await p.locator('#oIng [data-zonas] .cj-btn small').innerText()), 'BiciTaller: el cajón de partes resume "1 bien · 1 revisar"');
      await p.fill('#oN', 'Lu'); await p.fill('#oT', '+56911112222'); await p.fill('#oB', 'Trek Marlin');
      await p.click('#oOk'); await p.waitForTimeout(2500);
      const r = (await t.sim.su('select ingreso from public.reservas order by created_at desc limit 1'))[0];
      ok(r && JSON.stringify(r.ingreso.accesorios) === '["Luces","Bombín"]' && r.ingreso.estado.Marco === 'ok' && r.ingreso.estado.Frenos === 'rev', 'BiciTaller: se guarda lo marcado en los cajones (' + JSON.stringify(r && r.ingreso.accesorios) + ')');
    } catch (e) { ok(false, 'BiciTaller: ' + e.message); } finally { await t.cerrar(); }
  }
  // ---------- Billetera ----------
  {
    execSync(__dirname + '/base.sh /home/user/emprendedor p_g186c', { stdio: 'ignore' });
    const t = await abrir('/home/user/emprendedor', 'p_g186c'); const p = t.page;
    try {
      const u = await t.sim.crearUsuario('dueno@x.cl', 'clave123'); const c = await t.sim.pool.connect();
      await c.query("select set_config('request.jwt.claim.sub', $1, false)", [u.id]); await c.query('select public.aceptar_terminos()');
      await c.query("select public.crear_negocio('Almacén Ana','almacen',true)");
      for (const [n, pr] of [['Bebida', 1500], ['Pan', 200], ['Leche', 1100], ['Arroz', 1300], ['Café', 3000], ['Té', 2000]]) await c.query('select public.guardar_producto(null, $1, $2, null, 20)', [n, pr]);
      c.release();
      await p.goto(t.base + '/#ingresar'); await p.waitForTimeout(1200);
      await p.fill('input[type=email]:visible', 'dueno@x.cl'); await p.fill('input[type=password]:visible', 'clave123'); await p.press('input[type=password]:visible', 'Enter'); await p.waitForTimeout(2500);
      await p.goto(t.base + '/app/#anotar/ingreso'); await p.reload(); await p.waitForTimeout(2500); await t.sinModales(p);
      ok(await p.locator('.cj').count() === 1 && await p.locator('.rapidos .chip', { hasText: 'Bebida' }).count() === 0, 'Billetera: Venta → productos en un cajón (no botones hacia abajo)');
      await p.click('.cj-btn'); await p.click('[data-cj-id]:has-text("Bebida")'); await p.click('[data-cj-id]:has-text("Bebida")');
      // G193: venta universal (CFX_VENTA): línea con 2 y total; la 🧮 flotante suma "Monto calculado".
      ok(/Bebida/.test(await p.locator('.cfx-vt-lis').innerText()) && /3\.000/.test(await p.locator('.cfx-vt-tot').innerText()), 'Billetera: tocar 2 veces = 2 × Bebida = $3.000');
      await p.click('[data-cj-listo]');
      await p.click('.cfx-calc-f');
      for (const k of ['C', '1', '0', '0', '0', '+', '2', '0', '%', '=']) await p.click('.cfx-calc-k [data-k="' + k + '"]');
      await p.click('[data-usar]'); await p.waitForTimeout(200);
      ok(/Monto calculado/.test(await p.locator('.cfx-vt-lis').innerText()) && /4\.200/.test(await p.locator('.cfx-vt-tot').innerText()), 'Billetera: 🧮 1000 + 20% → Usar → +$1.200 (total $4.200)');
      await t.foto('g186b-billetera');
    } catch (e) { ok(false, 'Billetera: ' + e.message); } finally { await t.cerrar(); }
  }
  console.log(f ? '✗ ' + f + ' fallaron' : '✓ todo bien'); process.exit(f ? 1 : 0);
})();
