// G193 🛒 Venta universal (núcleo CFX_VENTA, modelo Caja de Despega) en todas las apps.
// Barbería: Caja → 🛒 Nueva venta (2 cortes + Otro, propina, transferencia) → 3 filas en la caja · Billetera: Venta o ingreso (producto x2 + Otro) → 2 ingresos
// · Despega: tocar el precio de una línea abre la 🧮 y lo cambia. FALLA con lo viejo (no existe CFX_VENTA ni .cfx-vt). Uso: ANCHO=320 node g193.js
const { abrir } = require('./h'); const { APPS, entrar, execSync } = require('./apps6');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const calc = async (p, teclas) => { await p.waitForTimeout(250); for (const k of teclas) await p.click('dialog[open] [data-k="' + k + '"]'); await p.click('dialog[open] [data-usar]'); await p.waitForTimeout(300); };
(async () => {
  { // 💈 Barbería
    const [repo, db, prep] = APPS.barberia;
    execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
    const t = await abrir(repo, db); const p = t.page;
    try {
      const [url, email] = await prep(t);
      await t.sim.su("insert into public.servicios (barberia_id, nombre, precio, duracion, categoria) select id, x.n, x.p, 30, x.c from public.barberias, (values ('Corte', 8000, 'Cortes'), ('Barba', 5000, 'Barba'), ('Corte niño', 6000, 'Cortes')) x(n, p, c)");
      await entrar(p, t.base, url, email, 'clave123'); await t.sinModales(p);
      await p.goto(t.base + '/equipo/#caja'); await p.waitForTimeout(3500); await t.sinModales(p);
      ok(/Nueva venta/.test(await p.locator('#bAnotar').innerText()), 'Barbería: Caja → "🛒 Nueva venta"');
      await p.click('#bAnotar'); await p.waitForTimeout(1500);
      const V = '.cfx-hoja-m.cfx-hm-sub .cfx-vt';
      ok(await p.locator(V).count() === 1, 'Barbería: abre la venta universal');
      await p.click(V + ' .cj-btn'); await p.click(V + ' [data-cj-cat="Cortes"]'); await p.click(V + ' [data-cj-id^="s:"]:has-text("Corte") >> nth=0'); await p.click(V + ' [data-cj-id^="s:"]:has-text("Corte") >> nth=0');
      await p.click(V + ' [data-vt-otro]'); await p.fill(V + ' [data-vt-on]', 'Cera'); await p.fill(V + ' [data-vt-op]', '3000'); await p.click(V + ' [data-vt-oa]');
      ok((await p.locator(V + ' .cfx-vt-tot').innerText()).replace(/\D/g, '') === '19000', 'Barbería: 2 cortes $8.000 + Cera $3.000 = $19.000');
      await p.click(V + ' details.cfx-vt-mas summary'); await p.fill(V + ' [data-vt-pr]', '1000');
      await p.click(V + ' [data-vt-m="transferencia"]');
      ok(await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1), 'Barbería: sin scroll horizontal');
      await t.foto('g193-barberia');
      await p.click(V + ' [data-vt-ok]'); await p.waitForTimeout(2500);
      const k = await t.sim.su('select servicio, monto, propina, medio from public.caja order by servicio');
      ok(k.length === 3 && k.filter((x) => x.servicio === 'Corte' && x.monto === 8000).length === 2 && k.some((x) => x.servicio === 'Cera' && x.monto === 3000) &&
        k.reduce((a, x) => a + x.propina, 0) === 1000 && k.every((x) => x.medio === 'transferencia'), 'Barbería: 3 filas en la caja (2 cortes + Cera), propina $1.000, transferencia (' + JSON.stringify(k) + ')');
      ok(await p.locator(V + ' .cfx-vt-l').count() === 0, 'Barbería: la venta queda vacía para la siguiente');
    } catch (e) { ok(false, 'Barbería: ' + e.message.split('\n')[0]); await t.foto('g193-barberia-error').catch(() => {}); } finally { await t.cerrar(); }
  }
  { // 💰 Billetera
    const [repo, db, prep] = APPS.billetera;
    execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
    const t = await abrir(repo, db); const p = t.page;
    try {
      const [url, email] = await prep(t);
      await t.sim.su("insert into public.productos (negocio, nombre, precio, stock) select id, 'Pan amasado', 1500, 10 from public.negocios");
      await entrar(p, t.base, url, email, 'clave123');
      await p.goto(t.base + '/app/#anotar/ingreso'); await p.reload(); await p.waitForTimeout(3000); await t.sinModales(p);
      const V = '.cfx-vt';
      ok(await p.locator(V).count() === 1, 'Billetera: Venta o ingreso usa la venta universal');
      await p.click(V + ' .cj-btn'); await p.click(V + ' .cj-op:has-text("Pan amasado")'); await p.click(V + ' .cj-op:has-text("Pan amasado")');
      await p.click(V + ' [data-vt-otro]'); await p.fill(V + ' [data-vt-on]', 'Bebida'); await p.fill(V + ' [data-vt-op]', '1200'); await p.click(V + ' [data-vt-oa]');
      ok((await p.locator(V + ' .cfx-vt-tot').innerText()).replace(/\D/g, '') === '4200', 'Billetera: 2 × Pan $1.500 + Bebida $1.200 = $4.200');
      await p.fill(V + ' [data-vt-r]', '5000');
      ok(/Vuelto: \$800/.test(await p.locator(V + ' .cfx-vt-vu').innerText()), 'Billetera: recibido $5.000 → vuelto $800');
      ok(await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1), 'Billetera: sin scroll horizontal');
      await t.foto('g193-billetera');
      await p.click(V + ' [data-vt-ok]'); await p.waitForTimeout(3000);
      const k = await t.sim.su("select monto, categoria, descripcion, producto from public.caja where tipo = 'ingreso' and anulado_at is null order by monto");
      const st = (await t.sim.su("select stock from public.productos where nombre = 'Pan amasado'"))[0].stock;
      ok(k.length === 2 && k[0].monto === 1200 && k[1].monto === 3000 && !!k[1].producto && st === 8, 'Billetera: 2 ingresos ($1.200 y $3.000 con producto), stock 10 → ' + st + ' (' + JSON.stringify(k) + ')');
      ok(/caja/.test(await p.evaluate(() => location.hash)), 'Billetera: vuelve a la Caja');
    } catch (e) { ok(false, 'Billetera: ' + e.message.split('\n')[0]); await t.foto('g193-billetera-error').catch(() => {}); } finally { await t.cerrar(); }
  }
  { // 🚀 Despega: precio de la línea con la 🧮
    const [repo, db, prep] = APPS.despega;
    execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
    const t = await abrir(repo, db); const p = t.page;
    try {
      const [url, email] = await prep(t);
      await entrar(p, t.base, url, email, 'clave123'); await p.goto(t.base + '/apps/caja/'); await p.waitForTimeout(3000); await t.sinModales(p);
      await p.click('#prods .cj-btn'); await p.click('#bOtro'); await p.fill('#oNombre', 'Polera'); await p.fill('#oPrecio', '5000'); await p.click('#bOtroAgregar');
      await p.click('#ticket [data-pu="0"]'); await calc(p, ['C', '4', '5', '0', '0']);
      await p.click('#ticket [data-cn="0"]'); await calc(p, ['C', '3']);
      ok((await p.locator('#ticketTotal').innerText()).replace(/\D/g, '') === '13500', 'Despega: precio → $4.500 y cantidad → 3 con la 🧮 = $13.500');
      await t.foto('g193-despega');
    } catch (e) { ok(false, 'Despega: ' + e.message.split('\n')[0]); } finally { await t.cerrar(); }
  }
  console.log(f ? '✗ ' + f + ' fallaron' : '✓ G193 todo bien'); process.exit(f ? 1 : 0);
})();
