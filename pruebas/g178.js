// G178 · ➕ En computador (≥ 900 px) el + del menú: Josué lo quiere COMO ESTABA (círculo del color de la app, + del color del ajuste)
//   pero limpio: sin sombra difuminada, anillo ni recuadro, también con color de barra elegido (ayuda.js) y Premium (dorado). Celular igual.
//   FALLA con 3.69 (sin círculo). Uso: node g178.js [cm despega …]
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
      for (const barra of [false, true]) for (const prem of [false, true]) for (const modo of ['nada', 'hover', 'foco']) {
        await p.evaluate(([x, y]) => { const r = document.documentElement; r.classList.toggle('cfx-premium', x); r.classList.toggle('cfx-col-barra', y); if (y) r.style.setProperty('--cfx-barra', '#ffffff'); }, [prem, barra]);
        await p.mouse.move(700, 400); await b.evaluate((x) => x.blur());
        if (modo === 'hover') await b.hover({ force: true }); if (modo === 'foco') { await p.keyboard.press('Tab'); await b.focus(); }
        await p.waitForTimeout(250);
        const r = await b.evaluate((x) => [x, ...x.querySelectorAll('*')].map((e, i) => { const s = getComputedStyle(e); const fondo = s.backgroundImage !== 'none' || !/rgba\(0, 0, 0, 0\)/.test(s.backgroundColor);
          return (i === 0 ? (fondo ? '' : 'SIN círculo ') + (s.borderRadius === '50%' ? '' : 'no redondo ') : (fondo ? 'fondo interno ' : '')) + (s.outlineStyle !== 'none' && parseFloat(s.outlineWidth) > 0 ? 'marco ' : '') + (s.boxShadow !== 'none' ? 'sombra ' : '') + (parseFloat(s.borderTopWidth) > 0 ? 'borde' : ''); }).filter(Boolean));
        ok(!r.length, nom + (barra ? ' barra-color' : '') + (prem ? ' Premium' : '') + ' · ' + modo + ': círculo de color sin sombra, marco ni borde' + (r.length ? ' → ' + r.join(' | ') : ''));
      }
      await p.setViewportSize({ width: 384, height: 800 }); await p.waitForTimeout(800);
      ok(await b.isVisible(), nom + ' · 384 px: el + del celular sigue');
      await p.evaluate(() => { const r = document.documentElement; r.classList.remove('cfx-premium', 'cfx-col-barra'); }); await p.waitForTimeout(200);
      const m = await b.evaluate((x) => { const s = getComputedStyle(x.firstElementChild); return [s.boxShadow !== 'none', s.width, !/rgba\(0, 0, 0, 0\)/.test(s.backgroundColor)]; });
      ok(m[0] && m[1] === '56px' && m[2], nom + ' · celular sin cambios (círculo 56 px con su sombra) → ' + m.join(','));
    } catch (e) { ok(false, nom + ': ' + e.message.split('\n')[0]); } finally { await t.cerrar(); }
  }
  console.log(f ? '✗ ' + f + ' fallas' : '✓ todo bien'); process.exit(f ? 1 : 0);
})();
