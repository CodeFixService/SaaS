// G177 · ➕ En computador (≥ 900 px) ya no va el + redondo del menú lateral en ninguna app (se veía como un recuadro, sobre todo en Premium).
//   El "Nuevo" que arma el núcleo (data-k="+") se oculta; si el + es un botón propio de la app (plus: 'agendar'…) queda como fila con su nombre.
//   En celular el + sigue igual. Además revisa en PC que ningún botón del menú ni de la pantalla tenga el texto cortado/corrido.
//   FALLA con lo viejo (el + se veía arriba del menú). Uso: node g177.js [cm despega …]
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
      for (const prem of [false, true]) {
        await p.evaluate((x) => document.documentElement.classList.toggle('cfx-premium', x), prem);
        const r = await p.evaluate(() => {
          const nav = document.querySelector('nav.cfx-barra'); if (!nav) return null;
          const vis = (e) => { const b = e.getBoundingClientRect(); return b.width > 2 && b.height > 2 && getComputedStyle(e).display !== 'none'; };
          const mas = [...nav.querySelectorAll(':scope > .cfx-mas')].filter(vis);
          const redondo = mas.filter((b) => b.dataset.k === '+' || parseFloat(getComputedStyle(b).borderTopLeftRadius) > 20 || getComputedStyle(b).backgroundImage !== 'none');
          const sinNombre = mas.filter((b) => !/\w/.test(getComputedStyle(b, '::after').content.replace(/^none$/, '')));
          const cortados = [...document.querySelectorAll('nav.cfx-barra > a, nav.cfx-barra > button, button, .btn, .chip, .tab')].filter((e) => vis(e) && e.textContent.trim() && e.closest('[hidden]') == null)
            .filter((e) => { const s = getComputedStyle(e); return e.scrollWidth > e.clientWidth + 2 && /hidden|clip/.test(s.overflowX + s.overflow); })
            .map((e) => (e.getAttribute('aria-label') || e.textContent).trim().replace(/\s+/g, ' ').slice(0, 30));
          return { redondo: redondo.length, sinNombre: sinNombre.length, filas: mas.map((b) => b.getAttribute('aria-label')), cortados };
        });
        ok(r && r.redondo === 0, nom + (prem ? ' (Premium)' : '') + ' · 1366 px: sin + redondo en el menú' + (r && r.filas.length ? ' (queda como fila: ' + r.filas.join(', ') + ')' : ''));
        ok(r && r.sinNombre === 0, nom + ' · 1366 px: la fila que reemplaza al + tiene nombre');
        if (!prem) ok(r && !r.cortados.length, nom + ' · 1366 px: botones sin texto cortado' + (r && r.cortados.length ? ' → ' + r.cortados.join(' | ') : ''));
      }
      await t.foto('g177_' + nom);
      await p.setViewportSize({ width: 384, height: 800 }); await p.waitForTimeout(800);
      ok(await p.evaluate(() => { const b = document.querySelector('nav.cfx-barra > .cfx-mas'); return !b || getComputedStyle(b).display !== 'none'; }), nom + ' · 384 px: el + del celular sigue');
    } catch (e) { ok(false, nom + ': ' + e.message.split('\n')[0]); } finally { await t.cerrar(); }
  }
  console.log(f ? '✗ ' + f + ' fallas' : '✓ todo bien'); process.exit(f ? 1 : 0);
})();
