// G192 b 🧮 Calculadora flotante en las apps reales: Despega (Caja → Vender; "Usar" agrega el monto a la venta; se va en Reporte)
// y Billetera (Venta o ingreso; "Usar" escribe el monto; se va al salir de la pantalla). FALLA con lo viejo. Uso: ANCHO=384 node g192b.js
const { abrir } = require('./h'); const { APPS, entrar, execSync } = require('./apps6');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const B = '.cfx-calc-f';
async function calcular(p, teclas) { await p.click(B); await p.waitForTimeout(250); for (const k of teclas) await p.click('dialog[open] [data-k="' + k + '"]'); await p.click('dialog[open] [data-usar]'); await p.waitForTimeout(400); }
(async () => {
  {
    const [repo, db, prep] = APPS.despega;
    execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
    const t = await abrir(repo, db); const p = t.page;
    try {
      const [url, email] = await prep(t);
      await entrar(p, t.base, url, email, 'clave123'); await p.goto(t.base + '/apps/caja/'); await p.waitForTimeout(3000); await t.sinModales(p);
      ok(await p.isVisible(B), 'Despega: botón flotante en Caja → Vender');
      await calcular(p, ['C', '2', '5', '0', '0', '*', '2']);
      ok(/5\.000/.test(await p.locator('#ticketTotal').innerText()) && /Monto calculado/.test(await p.locator('#ticket').innerText()), 'Despega: "Usar" agrega $5.000 a la venta (' + await p.locator('#ticketTotal').innerText() + ')');
      await t.foto('g192b-despega');
      await p.click('nav.tabs button[data-v="reporte"]'); await p.waitForTimeout(500);
      ok(!(await p.isVisible(B)), 'Despega: en Reporte no aparece');
      await p.click('nav.tabs button[data-v="vender"]'); await p.waitForTimeout(500);
      ok(await p.isVisible(B), 'Despega: vuelve en Vender');
    } catch (e) { ok(false, 'Despega: ' + e.message); } finally { await t.cerrar(); }
  }
  {
    const [repo, db, prep] = APPS.billetera;
    execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
    const t = await abrir(repo, db); const p = t.page;
    try {
      const [url, email] = await prep(t);
      await entrar(p, t.base, url, email, 'clave123');
      await p.goto(t.base + '/app/#anotar/ingreso'); await p.reload(); await p.waitForTimeout(2500); await t.sinModales(p);
      ok(await p.isVisible(B), 'Billetera: botón flotante en Venta o ingreso');
      await calcular(p, ['C', '1', '0', '0', '0', '+', '2', '0', '%']);
      ok(/1\.200/.test(await p.locator('.cfx-vt-tot').innerText()) && /Monto calculado/.test(await p.locator('.cfx-vt-lis').innerText()), 'Billetera: 1000 + 20% → Usar → $1.200 en la venta');  // G193: venta universal
      await t.foto('g192b-billetera');
      await p.evaluate(() => { location.hash = 'caja'; }); await p.waitForTimeout(1200);
      ok(await p.locator(B).count() === 0, 'Billetera: al salir de la venta desaparece');
      await p.evaluate(() => { location.hash = 'anotar/gasto'; }); await p.waitForTimeout(1500);
      ok(await p.locator(B).count() === 0, 'Billetera: en Gasto no aparece');
    } catch (e) { ok(false, 'Billetera: ' + e.message); } finally { await t.cerrar(); }
  }
  console.log(f ? '✗ ' + f + ' fallaron' : '✓ G192 b todo bien'); process.exit(f ? 1 : 0);
})();
