// G196 e · BiciTaller #1 🔔 la campana abre la MISMA ventana de avisos del núcleo que las otras apps (tocar uno va a su pantalla),
// #2 cliente: sin el ❓ rojo arriba; pestaña 💬 Mensajes (chat con el taller + avisos al teléfono + registrar bici + compartir); Premium y 🎟️ puntos → 👤 Cuenta,
// #5 Mi cuenta del taller con las filas del núcleo (.cfx-lista/.cfx-fila) como las otras apps,
// CM #4 🔎 CFX_FILTRO en los buscadores sueltos (CM Usuarios, Despega tienda/catálogo, Barbería chat, Billetera elegir cliente).
// FALLA con lo viejo. Uso: ANCHO=320 node g196e.js
const fs = require('fs');
const { abrir } = require('./h'); const { APPS, entrar, execSync } = require('./apps6');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
(async () => {
  // ---------- CM #4 (código): cada buscador suelto pasa por CFX_FILTRO ----------
  const lee = (p) => fs.readFileSync(p, 'utf8');
  ok(/CFX_FILTRO\.montar\(\$\('uF'\)/.test(lee('/home/user/saas/admin/admin.js')), 'CM #4 CM → Usuarios con el buscador y filtros del núcleo');
  ok(/CFX_FILTRO\.montar\(n, \{ buscar: 'Buscar producto…', clave: 'tienda-productos'/.test(lee('/home/user/Aplicaciones/t/index.html')), 'CM #4 Despega tienda pública');
  ok(/clave: 'catalogo-productos'/.test(lee('/home/user/Aplicaciones/apps/catalogo/index.html')), 'CM #4 Despega catálogo');
  ok(/CFX_FILTRO\.montar\(h\.q\('\[data-fx\]'\)/.test(lee('/home/user/barberia/shared/chat.js')), 'CM #4 Barbería ✏️ Nuevo mensaje');
  ok(/fx = CFX_FILTRO\.montar\(barra/.test(lee('/home/user/emprendedor/js/app.js')), 'CM #4 Billetera ¿A quién le fías?');

  const [repo, db, prep] = APPS.bicitaller;
  execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
  const t = await abrir(repo, db); const p = t.page, su = t.sim.su;
  try {
    const [url, email] = await prep(t);
    const tid = (await su("select taller_id from public.perfiles where id = (select id from auth.users where email = $1)", [email]))[0].taller_id;
    await su("update public.talleres set telefono = '+56922223333' where id = $1", [tid]);
    // ---------- #5 Mi cuenta del taller ----------
    await entrar(p, t.base, url, email, 'clave123');
    await p.goto(t.base + '/taller/#mas/cuenta'); await p.waitForTimeout(2500);
    const filas = await p.locator('#uLista .cfx-fila').count();
    ok(filas >= 4 && await p.locator('#uLista .cfx-fila-rojo').count() === 1, '#5 Mi cuenta = filas del núcleo (' + filas + ', 🚪 en rojo)');
    ok(await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth), '#5 nada se sale a ' + (await p.evaluate(() => innerWidth)) + ' px');
    await t.foto('g196e-cuenta');
    // ---------- #1 y #2: cliente ----------
    await t.sim.crearUsuario('lucia@x.cl', 'clave123', { rol: 'cliente', taller: tid, nombre: 'Lucía' });
    await su("update public.perfiles set terminos_at = now()").catch(() => {});
    const uid = (await su("select id from auth.users where email = 'lucia@x.cl'"))[0].id;
    await su("insert into public.notificaciones (para, titulo, cuerpo, url) values ($1, '🚲 Tu bici está lista', 'Pasa a buscarla', 'cliente/#historial'), ($1, 'Hola', 'Texto sin destino', '')", [uid]);
    const { ctx: c, page: p2 } = await t.nuevo(); await p2.emulateMedia({ colorScheme: 'dark' });
    await entrar(p2, t.base, '/', 'lucia@x.cl', 'clave123');
    await p2.goto(t.base + '/cliente/'); await p2.waitForTimeout(3000);
    ok(!(await p2.locator('#ayuda').count()) && !(await p2.locator('header [aria-label="Mensajes"]').count()), '#2 sin el ❓ rojo junto a la campana');
    const tabs = await p2.$$eval('nav.tabs [data-v]', (b) => b.map((x) => x.dataset.v));
    ok(tabs.includes('mensajes') && !tabs.includes('plan'), '#2 pestañas: ' + tabs.join(' · '));
    await p2.evaluate(() => document.querySelector('nav.tabs [data-v="mensajes"]').click()); await p2.waitForTimeout(800);
    ok(await p2.locator('#mChat').isVisible() && await p2.locator('#mBici').isVisible() && await p2.locator('#mCompartir').isVisible() && await p2.locator('#mWsp').isVisible(),
      '#2 💬 Mensajes: escribir al taller, WhatsApp, registrar bici y compartir');
    ok(await p2.evaluate(() => document.documentElement.scrollWidth <= innerWidth), '#2 oscuro: nada se sale');
    await t.foto('g196e-mensajes', p2);
    await p2.click('#mBici'); await p2.waitForTimeout(500);
    ok(await p2.locator('#nbB').isVisible(), '#2 ➕ Registrar mi bici abre el formulario');
    await t.sinModales(p2); await p2.waitForTimeout(300);
    // Cuenta: Premium y puntos
    await p2.evaluate(() => document.querySelector('nav.tabs [data-v="cuenta"]').click()); await p2.waitForTimeout(800);
    const txt = await p2.textContent('#v-cuenta');
    ok(/Premium/.test(txt) && /puntos/i.test(txt), '#2 👤 Cuenta trae Premium y 🎟️ Mis puntos y premios');
    // #1 campana → ventana del núcleo
    await p2.evaluate(() => document.querySelector('[data-cfx-campana]').click()); await p2.waitForTimeout(1200);
    const n = await p2.locator('.cfx-av-f').count();
    ok(n === 2, '#1 🔔 la campana abre la ventana de avisos del núcleo (' + n + ' avisos)');
    await p2.locator('.cfx-av-f', { hasText: 'Hola' }).click(); await p2.waitForTimeout(600);
    ok(/Texto sin destino/.test(await p2.textContent('body')) && await p2.locator('.cfx-av-txt').isVisible(), '#1 aviso sin destino → se lee completo en la hoja');
    await p2.goto(t.base + '/cliente/'); await p2.waitForTimeout(2500);
    await p2.evaluate(() => document.querySelector('[data-cfx-campana]').click()); await p2.waitForTimeout(1200);
    await p2.locator('.cfx-av-f', { hasText: 'Tu bici está lista' }).click(); await p2.waitForTimeout(2000);
    ok(/#historial$/.test(p2.url()) && await p2.locator('#v-historial').isVisible(), '#1 tocar "Tu bici está lista" lleva a su pantalla (' + p2.url().replace(t.base, '') + ')');
    ok((await su("select count(*)::int as n from public.notificaciones where para = $1 and leida", [uid]))[0].n === 2, '#1 los tocados quedan leídos');
    await c.close();
  } catch (e) { ok(false, 'error: ' + e.message); } finally { await t.cerrar(); }
  console.log(f ? '✗ ' + f + ' fallas' : '✓ todo bien');
  process.exit(f ? 1 : 0);
})();
