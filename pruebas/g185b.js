// G185 c · 🆓 colores gratis para todos (cuentas FREE: sin ⭐ y la base guarda cualquier color).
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
      if (n === 'estaciona') { await p.evaluate(() => { location.hash = '#/'; }); await p.waitForTimeout(1500); await t.sinModales(p); }
      await p.evaluate(() => window.CFX_PERFIL.abrir('estilo')); await p.waitForTimeout(1000);
      for (let i = 0; i < 3 && await p.locator('text=No tienes avisos >> visible=true').count(); i++) { await p.keyboard.press('Escape'); await p.waitForTimeout(600); if (!(await p.locator('.cfx-hoja-m [data-pe-rueda] >> visible=true').count())) { await p.evaluate(() => window.CFX_PERFIL.abrir('estilo')); await p.waitForTimeout(1000); } }
      for (let i = 0; i < 6; i++) { const x = p.locator('button:has-text("Saltar") >> visible=true'); if (!(await x.count())) break; await x.first().click().catch(() => {}); await p.waitForTimeout(400); }
      if (await p.locator('#modal:not([hidden]) .modal-x').count()) { await p.click('#modal .modal-x'); await p.waitForTimeout(500); }  // Estaciona: Avisos abierto
      const rb = p.locator('[data-pe-rueda] >> visible=true');
      const lock = await p.locator('[data-pe-rueda] i >> visible=true').count();
      ok(!lock && !(await p.locator('.cfx-pf-cols .cfx-pf-lock >> visible=true').count()), n + ': 🆓 colores y rueda sin ⭐ (gratis, cuenta FREE)');
      ok(await rb.count() === 1, n + ': 🎡 botón Rueda de colores en Color de la app');
      if (await rb.count()) {
        await rb.first().scrollIntoViewIfNeeded().catch(() => {}); await p.screenshot({ path: __dirname + '/capturas/g185b-' + n + '-antes.png' }); await rb.first().click({ timeout: 8000 }); await p.waitForTimeout(600);
        await p.fill('dialog.cfx-rd .cfx-rd-hex', '#123456'); await p.click('dialog.cfx-rd .cfx-rd-si'); await p.waitForTimeout(2000);
        const b = await p.evaluate(() => getComputedStyle(document.documentElement).getPropertyValue('--brand').trim().toLowerCase());
        ok(b === '#123456', n + ': 🎨 la app queda con el color de la rueda (' + b + ')');
        const Q = { cm: null, despega: "select color from public.profiles where email = 'tienda@x.cl'", barberia: "select color from public.profiles where email = 'dueno@x.cl'",
          billetera: 'select color from public.negocios', bicitaller: 'select color from public.talleres', estaciona: "select color from public.perfiles where email = 'b@x.cl'" }[n];
        if (Q) { const c = ((await t.sim.su(Q))[0] || {}).color; ok(c === '#123456', n + ': 💾 la base guardó el color de la rueda (' + c + ')'); }
        await p.screenshot({ path: __dirname + '/capturas/g185b-' + n + '.png' });
      }
      await ctx.close();
    } catch (e) { ok(false, n + ': ' + e.message.split('\n').slice(0, 12).join(' / ')); }
    await t.cerrar();
  }
  console.log(f ? 'FALLAS: ' + f : 'TODO OK'); process.exit(f ? 1 : 0);
})();
