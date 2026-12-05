// G185 b · 🎡 Rueda de colores en el "Color de la app" de las 6 apps (antes Billetera, CM y el cliente de BiciTaller tenían libre:false y no salía).
//   Billetera: la base solo aceptaba la lista (guardar_perfil → privado.colores()); ahora cualquier #rrggbb (bd 90).
// FALLA con lo viejo. Uso: node g185b.js [app…]   (cm despega barberia billetera bicitaller estaciona; reusa el ingreso de g66.js)
const { abrir } = require('./h');
const { execSync } = require('child_process');
const fs = require('fs');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const src = fs.readFileSync(__dirname + '/g66.js', 'utf8');
const { entrar, APPS } = new Function('abrir', src.slice(src.indexOf('const entrar ='), src.indexOf('(async () =>')) + 'return { entrar, APPS };')(abrir);
(async () => {
  const pedidas = process.argv.slice(2);
  for (const [n, [repo, db0, prep]] of Object.entries(APPS)) {
    if (pedidas.length && !pedidas.includes(n)) continue;
    const db = db0.replace('g66', 'g185b');
    execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
    const t = await abrir(repo, db);
    try {
      const [url, email, sel, tab] = await prep(t);
      process.env.ANCHO = '360';
      const { ctx, page: p } = await t.nuevo();
      await entrar(p, t.base, url, email, 'clave123', sel, tab); await t.sinModales(p);
      await p.evaluate(() => window.CFX_PERFIL.abrir('estilo')); await p.waitForTimeout(1000);
      for (let i = 0; i < 6; i++) { const x = p.locator('button:has-text("Saltar") >> visible=true'); if (!(await x.count())) break; await x.first().click().catch(() => {}); await p.waitForTimeout(400); }
      const rb = p.locator('[data-pe-rueda] >> visible=true');
      const lock = await p.locator('[data-pe-rueda] i >> visible=true').count();
      if (lock) { ok(true, n + ': ⭐ la rueda es Premium en esta app (como el color libre de antes)'); await ctx.close(); await t.cerrar(); continue; }
      ok(await rb.count() === 1, n + ': 🎡 botón Rueda de colores en Color de la app');
      if (await rb.count()) {
        await rb.first().scrollIntoViewIfNeeded().catch(() => {}); await rb.first().click(); await p.waitForTimeout(600);
        await p.fill('dialog.cfx-rd .cfx-rd-hex', '#123456'); await p.click('dialog.cfx-rd .cfx-rd-si'); await p.waitForTimeout(2000);
        const b = await p.evaluate(() => getComputedStyle(document.documentElement).getPropertyValue('--brand').trim().toLowerCase());
        ok(b === '#123456', n + ': 🎨 la app queda con el color de la rueda (' + b + ')');
        ok(!(await p.locator('text=/Color inválido|⚠️/ >> visible=true').count()), n + ': sin aviso de error al guardar');
        if (n === 'billetera') ok((await t.sim.su('select color from public.negocios'))[0].color === '#123456', 'billetera: 💾 guardado en la base');
        await p.screenshot({ path: __dirname + '/capturas/g185b-' + n + '.png' });
      }
      await ctx.close();
    } catch (e) { ok(false, n + ': ' + e.message.split('\n')[0]); }
    await t.cerrar();
  }
  console.log(f ? 'FALLAS: ' + f : 'TODO OK'); process.exit(f ? 1 : 0);
})();
