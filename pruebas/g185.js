// G185 · 🎨 BiciTaller: el dueño ve y cambia el COLOR DE LA APP en 🎨 Personalizar (antes no salía), con una RUEDA DE COLORES propia
//   (núcleo: CFX_RUEDA, ya no el selector de Google) y degradado abajo. Con fondo propio o tema (Alto contraste) se apaga el brillo verde del fondo.
//   Toda caja <input type=color> (Perfil del taller) abre la rueda propia.
// FALLA con lo viejo (no hay CFX_RUEDA ni [data-pe-rueda]; el fondo queda con radial-gradient del color de la app).
// Uso: ./base.sh /home/user/taller p_g185 && ANCHO=360 node g185.js
const { abrir } = require('./h');
(async () => {
  const t = await abrir('/home/user/taller', 'p_g185');
  const p = t.page, su = t.sim.su;
  let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
  try {
    await t.sim.crearUsuario('taller@x.cl', 'clave123', { rol: 'taller', taller_nombre: 'Bici Ana', nombre: 'Ana' });
    await su('update public.perfiles set terminos_at = now()').catch(() => {});
    await p.goto(t.base + '/'); await p.waitForTimeout(1200);
    await p.fill('input[type=email]:visible', 'taller@x.cl'); await p.fill('input[type=password]:visible', 'clave123'); await p.press('input[type=password]:visible', 'Enter');
    await p.waitForTimeout(4500); await t.sinModales();
    const ley = p.locator('dialog.cfx-ayuda[open] [data-acepto]'); if (await ley.count()) { await p.check('dialog.cfx-ayuda[open] [data-ok]'); await ley.click(); await p.waitForTimeout(1500); }
    await t.sinModales();
    const H = '.cfx-hoja-m';
    await p.evaluate(() => window.CFX_PERFIL.abrir('estilo')); await p.waitForTimeout(900);
    ok(await p.locator(H + ' .cfx-pf-cols [data-c]').count() >= 10, '🎨 el dueño ve "Color de la app" con sus colores');
    ok(await p.locator(H + ' [data-pe-rueda]').count() === 1 && await p.locator(H + ' .cfx-pf-libre input[type=color]').count() === 0, '🎡 botón Rueda de colores (sin el selector de Google)');
    // Color de la lista → se guarda en el taller
    await p.click(H + ' .cfx-pf-cols [data-c="#2563eb"]'); await p.waitForTimeout(1500);
    ok((await su('select color from public.talleres'))[0].color === '#2563eb', '💾 color de la lista guardado en el taller');
    ok(await p.evaluate(() => getComputedStyle(document.documentElement).getPropertyValue('--brand').trim()) === '#2563eb', '🎨 la app se pinta con el color nuevo');
    // Rueda: tocar el borde derecho (rojo puro), con degradado
    await p.click(H + ' [data-pe-rueda]'); await p.waitForTimeout(500);
    ok(await p.locator('dialog.cfx-rd canvas').count() === 1, '🎡 se abre la rueda propia');
    await t.foto('g185-rueda');
    const b = await p.locator('dialog.cfx-rd .cfx-rd-w').boundingBox();
    await p.mouse.click(b.x + b.width - 3, b.y + b.height / 2); await p.waitForTimeout(200);
    const hx = await p.inputValue('dialog.cfx-rd .cfx-rd-hex');
    ok((([r, g, b]) => r > 200 && g < 30 && b < 30)([1, 3, 5].map((i) => parseInt(hx.slice(i, i + 2), 16))), '🔴 borde derecho de la rueda = rojo (' + hx + ')');
    await p.fill('dialog.cfx-rd .cfx-rd-hex', '#e11d48'); await p.waitForTimeout(150);
    await p.click('dialog.cfx-rd [data-rd-d="1"]'); await p.waitForTimeout(150);
    await p.fill('dialog.cfx-rd .cfx-rd-hex', '#7c3aed'); await p.waitForTimeout(150);
    await t.foto('g185-degradado');
    await p.click('dialog.cfx-rd .cfx-rd-si'); await p.waitForTimeout(1800);
    ok((await su('select color from public.talleres'))[0].color === '#e11d48', '💾 color de la rueda guardado en el taller (#e11d48)');
    ok(await p.evaluate(() => document.documentElement.classList.contains('cfx-col-deg') && getComputedStyle(document.documentElement).getPropertyValue('--cfx-marca2').trim() !== ''), '🌈 degradado prendido');
    // Alto contraste: sin brillo verde de fondo
    await p.click(H + ' [data-pe-tema=contraste]'); await p.waitForTimeout(500);
    ok(await p.evaluate(() => getComputedStyle(document.body).backgroundImage === 'none' && getComputedStyle(document.body).backgroundColor === 'rgb(255, 255, 255)'), '⬜ Alto contraste: fondo blanco limpio (sin brillo de color)');
    await p.click(H + ' [data-pe-tema=fabrica]'); await p.waitForTimeout(500);
    ok(await p.evaluate(() => getComputedStyle(document.body).backgroundImage !== 'none'), '↩️ De fábrica: vuelve el brillo suave');
    // Perfil del taller: la caja de color abre la rueda propia
    await t.sinModales(); await p.goto(t.base + '/taller/#mas/perfil'); await p.reload(); await p.waitForTimeout(3500); await t.sinModales();
    for (let i = 0; i < 3 && !(await p.locator('#pColor').count()); i++) { await p.goto(t.base + '/taller/#mas/perfil'); await p.reload(); await p.waitForTimeout(4000); await t.sinModales(); }
    await p.waitForTimeout(1500);
    // Espera a que el Perfil del taller quede quieto (la app termina de cargar y puede redibujar Más).
    let bx = null, quieto = 0;
    for (let k = 0; k < 40 && quieto < 4; k++) {
      const hay = await p.evaluate(() => document.querySelectorAll('#pColor').length);
      if (!hay) { quieto = 0; await p.evaluate(() => { const b = [...document.querySelectorAll('[data-m="perfil"]')].pop(); if (b) b.click(); else location.hash = 'mas/perfil'; }); } else quieto++;
      await p.waitForTimeout(500);
    }
    await p.evaluate(() => [...document.querySelectorAll('#pColor')].pop().scrollIntoView({ block: 'center' }));
    await p.waitForTimeout(500); await t.foto('g185-perfil');
    bx = await p.evaluate(() => { const r = [...document.querySelectorAll('#pColor')].pop().getBoundingClientRect(); return { x: r.x + r.width / 2, y: r.y + r.height / 2 }; });
    await p.mouse.click(bx.x, bx.y); await p.waitForTimeout(500);
    ok(await p.locator('dialog.cfx-rd').count() === 1, '🏪 Perfil del taller: la caja de color abre la rueda propia');
    await p.fill('dialog.cfx-rd .cfx-rd-hex', '#0891b2'); await p.click('dialog.cfx-rd .cfx-rd-si'); await p.waitForTimeout(300);
    ok(await p.evaluate(() => [...document.querySelectorAll('#pColor')].pop().value) === '#0891b2', '🏪 el color elegido queda en la caja (#0891b2)');
    ok(await t.anchoOk(p), '📱 la pantalla no se sale del ancho');
    ok(!t.errores.filter((e) => !/favicon|ERR_|Failed to load/.test(e)).length, 'sin errores: ' + t.errores.slice(0, 3).join(' | '));
  } catch (e) { console.log('✗ ' + e.message); f++; } finally { await t.cerrar(); }
  console.log(f ? '❌ ' + f + ' fallas' : '✅ TODO OK'); process.exit(f ? 1 : 0);
})();
