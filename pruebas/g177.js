// G177 · ➕ En computador (≥ 900 px) el + del menú lateral quedaba con un RECUADRO al tocarlo (outline cuadrado del foco) y al pasar
//   el mouse perdía el círculo. Josué: dejarlo SIN fondo ni margen → en PC el + va solo, del color de la app, sin círculo ni recuadro (libre y Premium).
//   FALLA con lo viejo. Uso: node g177.js [cm despega …]
const fs = require('fs');
const { abrir } = require('./h'); const { APPS, entrar, execSync } = require('./apps6');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
(async () => {
  const tema = fs.readFileSync('/home/user/saas/nucleo/tema.css', 'utf8');
  for (const r of ['aplicaciones/shared', 'barberia/shared', 'emprendedor/css', 'taller/shared', 'estacionamiento/css', 'saas/shared'])
    ok(fs.readFileSync('/home/user/' + r + '/tema.css', 'utf8') === tema, 'núcleo sincronizado en ' + r.split('/')[0]);
  const pedidas = process.argv.slice(2);
  for (const [nom, [repo, db, prep]] of Object.entries(APPS)) {
    if (pedidas.length && !pedidas.includes(nom)) continue;
    execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
    const t = await abrir(repo, db);
    try {
      const [url, email, sel, tab] = await prep(t); const p = t.page;
      await p.setViewportSize({ width: 1366, height: 800 });
      await entrar(p, t.base, url, email, 'clave123', sel, tab); await p.reload(); await p.waitForTimeout(2500); await t.sinModales(p);
      const b = p.locator('nav.cfx-barra > .cfx-mas').first();
      ok(await b.isVisible(), nom + ' · 1366 px: el + sigue en el menú');
      for (const prem of [false, true]) for (const modo of ['nada', 'hover', 'foco']) {
        await p.evaluate((x) => document.documentElement.classList.toggle('cfx-premium', x), prem);
        await p.mouse.move(700, 400); await b.evaluate((x) => x.blur());
        if (modo === 'hover') await b.hover({ force: true }); if (modo === 'foco') { await p.keyboard.press('Tab'); await b.focus(); }
        await p.waitForTimeout(250);
        const r = await b.evaluate((x) => [x, ...x.querySelectorAll('*')].map((e) => { const s = getComputedStyle(e); return (s.backgroundImage !== 'none' || !/rgba\(0, 0, 0, 0\)/.test(s.backgroundColor) ? 'fondo ' : '') + (s.outlineStyle !== 'none' && parseFloat(s.outlineWidth) > 0 ? 'marco ' : '') + (s.boxShadow !== 'none' ? 'sombra ' : '') + (parseFloat(s.borderTopWidth) > 0 ? 'borde' : ''); }).filter(Boolean));
        ok(!r.length, nom + (prem ? ' Premium' : '') + ' · ' + modo + ': + sin fondo, marco, sombra ni borde' + (r.length ? ' → ' + r.join(' | ') : ''));
      }
      await p.setViewportSize({ width: 384, height: 800 }); await p.waitForTimeout(800);
      ok(await b.isVisible(), nom + ' · 384 px: el + del celular sigue');
    } catch (e) { ok(false, nom + ': ' + e.message.split('\n')[0]); } finally { await t.cerrar(); }
  }
  console.log(f ? '✗ ' + f + ' fallas' : '✓ todo bien'); process.exit(f ? 1 : 0);
})();
