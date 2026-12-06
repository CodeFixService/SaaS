// G193 · 🧭 Panel de cada app = UN solo lugar: vive en CM → Control (sección 🧭 Panel, con la app elegida arriba).
// Apps → 🧭 Panel ya NO abre otra pantalla: lleva a Control con esa app y el panel abierto. Usuarios → + Cuenta igual.
// FALLA con lo viejo (el panel se abría dentro de Apps con "← Apps"). Uso: ./base.sh /home/user/saas g34_cm && ./base.sh /home/user/Aplicaciones g34_apl && node g193.js
const fs = require('fs');
const { abrir } = require('./h');
const { crear } = require('./sim');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const ADM = 'juanjosuecastilloloyola@gmail.com';
const REPOS = { SaaS: '/home/user/SaaS', Aplicaciones: '/home/user/Aplicaciones' };
(async () => {
  const t = await abrir('/home/user/saas', 'g34_cm');
  const ap = crear({ db: 'g34_apl', funciones: { enviar: () => ({ ok: true }) }, log: (m) => t.errores.push(m) });
  const p = t.page;
  try {
    await t.ctx.route(/raw\.githubusercontent\.com\/CodeFixService\//, (r) => {
      const u = new URL(r.request().url()), [, , repo, , ...ruta] = u.pathname.split('/'), fi = (REPOS[repo] || '') + '/' + ruta.join('/');
      return fs.existsSync(fi) ? r.fulfill({ status: 200, body: fs.readFileSync(fi) }) : r.fulfill({ status: 404, body: '' });
    });
    await ap.conectar(t.ctx, /https:\/\/gilsamacgappycibcqhq\.supabase\.co\//);
    await t.sim.crearUsuario(ADM, 'admin123').catch(() => {});
    await ap.crearUsuario(ADM, 'admin123').catch(() => {});
    await ap.su("update public.profiles set terms_at = now()");
    await p.goto(t.base + '/');
    await p.fill('input[type=email]', ADM); await p.fill('input[type=password]', 'admin123'); await p.press('input[type=password]', 'Enter');
    await p.waitForURL(/admin/); await p.waitForTimeout(800);
    await p.goto(t.base + '/admin/#apps'); await p.waitForTimeout(3000); await t.sinModales();
    const card = p.locator('[data-app=aplicaciones]');
    await card.locator('[data-a=con]').click(); await p.waitForTimeout(400);
    await p.fill('dialog #ce', ADM); await p.fill('dialog #cp', 'admin123'); await p.click('dialog #cok'); await p.waitForTimeout(2500);
    ok(await card.locator('[data-a=panel]').count() === 1, 'Apps: sigue el botón 🧭 Panel (acceso directo)');
    await card.locator('[data-a=panel]').click(); await p.waitForTimeout(2500);
    ok(await p.locator('#pnVolver').count() === 0, 'no abre otra pantalla (sin "← Apps")');
    ok(await p.locator('#ctlCuerpo').isVisible(), 'quedó en CM → Control');
    ok(await p.locator('#ctlCuerpo .cfx-aj [data-k=reglas]').count() === 1, 'el panel de Despega está dentro de Control');
    ok(/Panel/.test(await p.locator('[data-s].on').textContent()), 'pestaña 🧭 Panel marcada en Control');
    ok(/Despega/.test(await p.locator('#ctlApps').textContent()), 'Despega elegida en la caja de apps de Control');
    await t.foto('g193_control_panel');
    // Otra sección de Control y volver al panel: misma app
    await p.click('[data-s=socios]'); await p.waitForTimeout(1200);
    await p.click('[data-s=panel]'); await p.waitForTimeout(1500);
    ok(await p.locator('#ctlCuerpo .cfx-aj [data-k=negocios]').count() === 1, 'Control → 🧭 Panel se abre también desde las pestañas');
    // Usuarios → + Cuenta → Despega → Control → Panel → Negocios con ➕ tocado
    await p.goto(t.base + '/admin/#usuarios'); await p.reload(); await p.waitForTimeout(2500); await t.sinModales();
    const mas = p.locator('#uN');
    if (await mas.count()) {
      await mas.click(); await p.waitForTimeout(500);
      await p.click('[data-nap=aplicaciones]'); await p.waitForTimeout(3500);
      ok(await p.locator('.cfx-hm-zona').count() >= 1 && await p.locator('#ngMas').count() >= 1, '…con Negocios abierto y ➕ tocado');
      ok(await p.locator('#ctlCuerpo').isVisible() && await p.locator('#pnVolver').count() === 0, '+ Cuenta de Despega también lleva a Control → 🧭 Panel');
    } else ok(false, 'botón + Cuenta');
    ok(!t.errores.filter((e) => !/favicon|404|net::/.test(e)).length, 'sin errores: ' + t.errores.slice(0, 3).join(' | '));
  } catch (e) { ok(false, e.message); }
  await t.cerrar(); await ap.cerrar?.();
  console.log(f ? '✗ ' + f + ' fallas' : '✓ G193 ok'); process.exit(f ? 1 : 0);
})();
