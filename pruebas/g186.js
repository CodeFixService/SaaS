// G186 · 🗄️ Listas en un CAJÓN (núcleo CFX_CAJON) + 🧮 calculadora (CFX_CALC). Parte 1: núcleo + Caja de Despega.
//   La Caja ya no muestra todos los productos hacia abajo: un cajón cerrado con categorías plegables y buscador;
//   tocar suma a la venta (número al lado), el cuadro de cobro queda justo debajo, 🧮 al lado de "Recibido". FALLA con el código viejo.
// Uso: ANCHO=384 node g186.js
const { abrir } = require('./h'); const { entrar, execSync } = require('./apps6');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const comoDe = (su) => async (email, expr, args) => (await su("select " + expr + " as r from (select set_config('request.jwt.claim.sub', (select id::text from auth.users where email = $1), true)) x", [email].concat(args || []))).rows;
(async () => {
  execSync(__dirname + '/base.sh /home/user/Aplicaciones p_g186', { stdio: 'ignore' });
  const t = await abrir('/home/user/Aplicaciones', 'p_g186'); const su = t.sim.su, como = comoDe(su);
  try {
    const u = await t.sim.crearUsuario('tienda@x.cl', 'clave123', { tipo: 'negocio', empresa: 'Tienda Ana' });
    await su("update public.profiles set terms_at = now(), tour_visto = true").catch(() => su('update public.profiles set terms_at = now()'));
    await su("update public.profiles set slug = 'ana' where id = $1", [u.id]);
    const L = [['diag', 'Diagnóstico', 5000, 'Servicio'], ['corte', 'Corte', 8000, 'Servicio'], ['polera', 'Polera', 10000, 'Ropa'], ['gorro', 'Gorro', 6000, 'Ropa'],
      ['taza', 'Taza', 3000, 'Hogar'], ['vaso', 'Vaso', 2000, 'Hogar'], ['plato', 'Plato', 4000, 'Hogar'], ['olla', 'Olla', 15000, 'Hogar']];
    for (const x of L) await como('tienda@x.cl', 'public.catalog_upsert($2, $3, $4, null, $5)', x);
    const p = t.page;
    await entrar(p, t.base, '/', 'tienda@x.cl', 'clave123'); await t.sinModales(p);
    await p.goto(t.base + '/apps/caja/'); await p.waitForTimeout(4000); await t.sinModales(p);
    ok(await p.locator('#prods .cj').count() === 1, '1) Caja → los productos están en UN cajón');
    ok(!(await p.locator('#prods .cj-pan').isVisible()), '1) el cajón parte cerrado (no ocupa la pantalla)');
    ok(await p.locator('#prods .prod').count() === 0, '1) ya no hay grilla de productos hacia abajo');
    const yTicket = await p.evaluate(() => document.querySelector('.ticketCard').getBoundingClientRect().top);
    ok(yTicket < 420, '1) el cuadro de cobro queda arriba, cerca del cajón (y=' + Math.round(yTicket) + ')');
    await p.click('#prods .cj-btn'); await p.waitForTimeout(200);
    ok(await p.locator('[data-cj-cat]').count() === 3, '2) adentro: 3 categorías (Hogar, Ropa, Servicio)');
    await p.click('[data-cj-cat="Servicio"]');
    await p.click('[data-cj-id="diag"]'); await p.click('[data-cj-id="diag"]'); await p.click('[data-cj-id="corte"]');
    ok(/Diagnóstico/.test(await p.locator('#ticket').innerText()) && /Corte/.test(await p.locator('#ticket').innerText()), '2) tocar suma a la venta (varios)');
    ok((await p.locator('[data-cj-id="diag"] .cj-mas').innerText()).trim() === '2', '2) al lado se ve cuántos van (2)');
    ok((await p.locator('#ticketTotal').innerText()).replace(/\D/g, '') === '18000', '2) total $18.000');
    await p.fill('#prods .cj-bus input', 'olla'); await p.waitForTimeout(150);
    ok(await p.locator('#prods [data-cj-id]').count() === 1, '3) 🔎 buscar dentro del cajón (más de 6)');
    await p.click('#prods [data-cj-listo]');
    ok(!(await p.locator('#prods .cj-pan').isVisible()), '3) Listo cierra el cajón');
    ok(await p.locator('#rowRecibido .cfx-calc-b').count() === 1, '4) 🧮 al lado de "Recibido"');
    await p.click('#rowRecibido .cfx-calc-b');
    for (const k of ['1', '0', '0', '0', '0', '*', '2', '=']) await p.click('.cfx-calc-k [data-k="' + k + '"]');
    await p.click('[data-usar]'); await p.waitForTimeout(150);
    ok(await p.inputValue('#recibido') === '20000' && /2\.000/.test(await p.locator('#vuelto').innerText()), '4) 🧮 Usar → Recibido 20000 y vuelto $2.000');
    ok(await p.evaluate(() => [CFX_CALC.calcular('100+10%'), CFX_CALC.calcular('12.5*4-3'), CFX_CALC.calcular('10/4')].join()) === '110,47,2.5', '4) cuentas: 100+10% = 110, 12,5×4−3 = 47, 10÷4 = 2,5');
    await p.click('#prods .cj-btn'); await p.click('#bOtro'); await p.waitForTimeout(200);
    ok(await p.locator('#otroForm').isVisible() && await p.locator('#otroForm .cfx-calc-b').count() === 1, '5) "Otro" sigue funcionando (con 🧮 en el precio)');
    await p.screenshot({ path: __dirname + '/capturas/g186-caja.png' });
  } catch (e) { ok(false, 'Despega: ' + e.message); } finally { await t.cerrar(); }
  console.log(f ? '✗ ' + f + ' fallaron' : '✓ todo bien'); process.exit(f ? 1 : 0);
})();
