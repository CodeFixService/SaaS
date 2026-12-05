// G187 · 🔎 Buscador universal del núcleo (buscar.js) en el INICIO de las 6 apps: pantallas, opciones del Más y datos propios.
//   FALLA con lo viejo (no hay barra). Uso: ANCHO=384 node g187.js [cm despega barberia billetera bicitaller estaciona]
const { abrir } = require('./h'); const { APPS, entrar, execSync } = require('./apps6');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const SOLO = process.argv.slice(2);
const toca = (k) => !SOLO.length || SOLO.includes(k);
// Escribe en la barra visible y devuelve los resultados (grupo + título).
async function buscar(p, q, campo) {
  const i = campo || '.cfx-bus-q:visible';
  await p.evaluate(() => document.querySelectorAll('.cfx-tour').forEach((e) => e.remove()));
  await p.click(i); await p.fill(i, ''); await p.type(i, q, { delay: 20 }); await p.waitForTimeout(1500);
  return p.evaluate(() => { const R = [...document.querySelectorAll('.cfx-bus-res:not([hidden])')].pop(); if (!R) return []; let g = '';
    return [...R.children].map((x) => { if (x.classList.contains('cfx-bus-g')) { g = x.textContent; return null; } return x.classList.contains('cfx-bus-it') ? g + ' › ' + x.querySelector('b').textContent : null; }).filter(Boolean); });
}
const tiene = (L, g, t) => L.some((x) => x.startsWith(g + ' › ') && x.includes(t));
const elegir = async (p, t) => { await p.click('.cfx-bus-res:not([hidden]) .cfx-bus-it:has-text("' + t + '")'); await p.waitForTimeout(1500); };
const hoja = (p) => p.evaluate(() => { const h = [...document.querySelectorAll('.cfx-hoja-m')].pop(); return h ? h.textContent.slice(0, 80) : ''; });

(async () => {
  // ---------- 🛸 Centro de Mando (admin → Resumen) ----------
  if (toca('cm')) {
    execSync(__dirname + '/base.sh /home/user/saas p_g187cm', { stdio: 'ignore' });
    const t = await abrir('/home/user/saas', 'p_g187cm'); const p = t.page;
    try {
      const A = 'juanjosuecastilloloyola@gmail.com';
      await t.sim.crearUsuario(A, 'admin123'); await t.sim.crearUsuario('maria@x.cl', 'clave123'); await t.sim.su("update public.profiles set nombre = 'María Pérez' where email = 'maria@x.cl'").catch(() => {});
      await t.sim.su('update public.profiles set terms_at = now()').catch(() => {});
      await p.goto(t.base + '/'); await p.fill('input[type=email]', A); await p.fill('input[type=password]', 'admin123'); await p.press('input[type=password]', 'Enter');
      await p.waitForURL(/admin/); await p.waitForTimeout(3000); await t.sinModales();
      ok(await p.locator('#v-resumen .cfx-bus .cfx-bus-q').isVisible(), 'CM: Resumen → barra 🔎 arriba');
      let L = await buscar(p, 'ajustes gen');
      ok(tiene(L, 'Ir a', 'Ajustes generales'), 'CM: "ajustes gen" → Ajustes generales (' + L.slice(0, 3).join(' | ') + ')');
      await elegir(p, 'Ajustes generales');
      ok(/Ajustes generales/.test(await hoja(p)), 'CM: tocarlo abre Ajustes generales');
      await t.sinModales(); await p.goto(t.base + '/admin/#resumen'); await p.waitForTimeout(2500);
      L = await buscar(p, 'maria');
      ok(tiene(L, 'Usuarios', 'maria'), 'CM: "maria" → Usuarios › maria (' + L.join(' | ') + ')');
      await elegir(p, 'maria@x.cl');
      ok(await p.locator('#v-usuarios').isVisible() && (await p.inputValue('#uQ')) === 'maria@x.cl', 'CM: tocarla abre Usuarios filtrado por su correo');
      await p.goto(t.base + '/admin/#resumen'); await p.waitForTimeout(2500);
      L = await buscar(p, 'pagos');
      ok(tiene(L, 'Ir a', 'Pagos'), 'CM: "pagos" → la pestaña Pagos');
      await t.sinModales(); await p.goto(t.base + '/admin/#resumen'); await p.waitForTimeout(2000); await buscar(p, 'con'); await t.foto('g187-cm');
    } catch (e) { ok(false, 'CM: ' + e.message); } finally { await t.cerrar(); }
  }
  // ---------- 🚀 Despega ----------
  if (toca('despega')) {
    execSync(__dirname + '/base.sh /home/user/Aplicaciones p_g187apl', { stdio: 'ignore' });
    const t = await abrir('/home/user/Aplicaciones', 'p_g187apl'); const p = t.page;
    try {
      const u = await t.sim.crearUsuario('tienda@x.cl', 'clave123', { tipo: 'negocio', empresa: 'Tienda Ana' });
      await t.sim.su("update public.profiles set terms_at = now(), tour_visto = true").catch(() => t.sim.su('update public.profiles set terms_at = now()'));
      await t.sim.su("select set_config('request.jwt.claim.sub', $1, false), public.catalog_upsert('polera', 'Polera azul', 10000, null, 'Ropa')", [u.id]).catch(async () => {
        await t.sim.su("select public.catalog_upsert('polera', 'Polera azul', 10000, null, 'Ropa') from (select set_config('request.jwt.claim.sub', $1, true)) x", [u.id]); });
      await entrar(p, t.base, '/', 'tienda@x.cl', 'clave123'); await t.sinModales(p); await p.waitForTimeout(1500);
      ok(await p.locator('#v-home #busUni .cfx-bus-q').isVisible(), 'Despega: Inicio → barra 🔎');
      let L = await buscar(p, 'polera');
      ok(tiene(L, 'Productos', 'Polera azul'), 'Despega: "polera" → Productos › Polera azul (' + L.join(' | ') + ')');
      L = await buscar(p, 'despacho');
      ok(L.some((x) => /Despacho/i.test(x)), 'Despega: "despacho" → opción del Más (' + L.slice(0, 3).join(' | ') + ')');
      await elegir(p, 'Despacho');
      ok(/Despacho/i.test(await hoja(p)), 'Despega: tocarla abre su hoja');
      await p.goto(t.base + '/'); await p.reload(); await p.waitForTimeout(3000); await t.sinModales(p); await buscar(p, 'po'); await t.foto('g187-despega');
    } catch (e) { ok(false, 'Despega: ' + e.message); } finally { await t.cerrar(); }
  }
  // ---------- 💈 Barbería ----------
  if (toca('barberia')) {
    const [repo, , prep] = APPS.barberia;
    execSync(__dirname + '/base.sh ' + repo + ' p_g187bar', { stdio: 'ignore' });
    const t = await abrir(repo, 'p_g187bar'); const p = t.page;
    try {
      const [url, email] = await prep(t);
      const b = (await t.sim.su('select id from public.barberias limit 1'))[0].id;
      await t.sim.su('insert into public.servicios (barberia_id, nombre, precio, duracion, categoria) values ($1, $2, 8000, 30, $3)', [b, 'Corte degradé', 'Cortes']);
      await t.sim.crearUsuario('lucho@x.cl', 'clave123', { rol: 'cliente', barberia: (await t.sim.su('select codigo from public.barberias limit 1'))[0].codigo, nombre: 'Lucho Rojas', telefono: '+56922223333' }).catch(() => {});
      await entrar(p, t.base, url, email, 'clave123'); await p.goto(t.base + '/equipo/'); await p.waitForTimeout(3000); await t.sinModales(p);
      ok(await p.locator('#v-hoy .cfx-bus .cfx-bus-q').isVisible(), 'Barbería: Inicio → barra 🔎');
      let L = await buscar(p, 'horario');
      ok(tiene(L, 'Ir a', 'Horario'), 'Barbería: "horario" → opción del Más sin haberlo abierto (' + L.slice(0, 3).join(' | ') + ')');
      await elegir(p, 'Horario');
      ok(/Horario/.test(await hoja(p)), 'Barbería: tocarla abre Horario');
      await t.sinModales(p); await p.goto(t.base + '/equipo/#hoy'); await p.reload(); await p.waitForTimeout(3000); await t.sinModales(p);
      L = await buscar(p, 'degrad');
      ok(tiene(L, 'Servicios', 'Corte degradé'), 'Barbería: "degrad" → Servicios › Corte degradé');
      L = await buscar(p, 'lucho');
      ok(tiene(L, 'Clientes', 'Lucho'), 'Barbería: "lucho" → Clientes › Lucho Rojas (' + L.join(' | ') + ')');
      if (tiene(L, 'Clientes', 'Lucho')) { await elegir(p, 'Lucho'); ok(/Lucho/.test(await p.evaluate(() => document.body.innerText)), 'Barbería: tocarlo abre su ficha'); }
      await t.sinModales(p); L = await buscar(p, 'agenda');
      ok(tiene(L, 'Ir a', 'Agenda'), 'Barbería: "agenda" → pestaña Agenda');
      await t.sinModales(p); await buscar(p, 'co'); await t.foto('g187-barberia');
    } catch (e) { ok(false, 'Barbería: ' + e.message); } finally { await t.cerrar(); }
  }
  // ---------- 💰 Billetera ----------
  if (toca('billetera')) {
    const [repo, , prep] = APPS.billetera;
    execSync(__dirname + '/base.sh ' + repo + ' p_g187emp', { stdio: 'ignore' });
    const t = await abrir(repo, 'p_g187emp'); const p = t.page;
    try {
      const [url, email] = await prep(t);
      const uid = (await t.sim.su("select id from auth.users where email = 'dueno@x.cl'"))[0].id;
      const c = await t.sim.pool.connect(); await c.query("select set_config('request.jwt.claim.sub', $1, false)", [uid]);
      await c.query("select public.guardar_producto(null, 'Bebida 3L', 2500, null, 20)").catch(() => {});
      const n = (await c.query('select negocio from public.clientes limit 0').catch(() => null)); void n; c.release();
      await entrar(p, t.base, url, email, 'clave123'); await p.goto(t.base + '/app/#inicio'); await p.waitForTimeout(3000); await t.sinModales(p);
      ok(await p.locator('.cfx-bus .cfx-bus-q').first().isVisible(), 'Billetera: Inicio → barra 🔎');
      let L = await buscar(p, 'cierre');
      ok(tiene(L, 'Ir a', 'Cierre de caja'), 'Billetera: "cierre" → Cierre de caja');
      L = await buscar(p, 'bebida');
      ok(tiene(L, 'Productos', 'Bebida'), 'Billetera: "bebida" → Productos › Bebida 3L (' + L.join(' | ') + ')');
      L = await buscar(p, 'reportes');
      await elegir(p, 'Reportes');
      ok(/#reportes/.test(p.url()), 'Billetera: "reportes" → abre Reportes');
      await p.goto(t.base + '/app/#inicio'); await p.waitForTimeout(2000); await buscar(p, 'ca'); await t.foto('g187-billetera');
    } catch (e) { ok(false, 'Billetera: ' + e.message); } finally { await t.cerrar(); }
  }
  // ---------- 🚲 BiciTaller ----------
  if (toca('bicitaller')) {
    execSync(__dirname + '/base.sh /home/user/taller p_g187tal', { stdio: 'ignore' });
    const t = await abrir('/home/user/taller', 'p_g187tal'); const p = t.page;
    try {
      await t.sim.crearUsuario('taller@x.cl', 'clave123', { rol: 'taller', taller_nombre: 'Bici Ana', nombre: 'Ana' });
      await t.sim.su('update public.perfiles set terminos_at = now()').catch(() => {});
      await p.goto(t.base + '/'); await p.waitForTimeout(1500);
      await p.fill('input[type=email]:visible', 'taller@x.cl'); await p.fill('input[type=password]:visible', 'clave123'); await p.press('input[type=password]:visible', 'Enter');
      await p.waitForTimeout(3500); await t.sinModales(p);
      ok(await p.locator('#busUni .cfx-bus-q').isVisible(), 'BiciTaller: Hoy → barra 🔎 arriba');
      // una orden con bici
      await p.click('#hOrden'); await p.waitForTimeout(1500);
      await p.fill('#oN', 'Lu Soto'); await p.fill('#oT', '+56911112222'); await p.fill('#oB', 'Trek Marlin'); await p.click('#oOk'); await p.waitForTimeout(2500);
      await p.goto(t.base + '/taller/#hoy'); await p.reload(); await p.waitForTimeout(3000); await t.sinModales(p);
      let L = await buscar(p, 'marlin');
      ok(tiene(L, 'Órdenes y reservas', 'Trek Marlin'), 'BiciTaller: "marlin" → la orden de la bici (' + L.join(' | ') + ')');
      if (tiene(L, 'Órdenes y reservas', 'Marlin')) { await elegir(p, 'Marlin'); ok(await p.locator('#v-detalle').isVisible(), 'BiciTaller: tocarla abre la orden'); }
      await p.goto(t.base + '/taller/#hoy'); await p.reload(); await p.waitForTimeout(3000); await t.sinModales(p);
      L = await buscar(p, 'horario');
      ok(L.some((x) => /Horario/.test(x)), 'BiciTaller: "horario" → opción del Más (' + L.slice(0, 3).join(' | ') + ')');
      L = await buscar(p, 'lu soto');
      ok(tiene(L, 'Clientes', 'Lu Soto'), 'BiciTaller: "lu soto" → Clientes');
      await buscar(p, 'tre'); await t.foto('g187-bicitaller');
    } catch (e) { ok(false, 'BiciTaller: ' + e.message); } finally { await t.cerrar(); }
  }
  // ---------- 🅿️ Estaciona (la barra del mapa) ----------
  if (toca('estaciona')) {
    const [repo, , prep] = APPS.estaciona;
    execSync(__dirname + '/base.sh ' + repo + ' p_g187est', { stdio: 'ignore' });
    const t = await abrir(repo, 'p_g187est'); const p = t.page;
    try {
      const [url, email, sel, tab] = await prep(t);
      await entrar(p, t.base, url, email, 'clave123', sel, tab); await p.goto(t.base + '/#/'); await p.waitForTimeout(2500); await t.sinModales(p);
      ok(await p.locator('#mapaVista .cfx-bus-enganche').count() === 1, 'Estaciona: la barra del mapa es el buscador universal');
      const mo = await p.evaluate(() => { const m = document.getElementById('modal'); return m && !m.hidden ? m.innerText.slice(0, 120) : ''; });
      if (mo) await p.click('#modal .modal-x');  // el aviso de 🔔 Avisos que abre la entrada
      let L = await buscar(p, 'patentes', '#qBuscar');
      ok(tiene(L, 'Ir a', 'Mis patentes'), 'Estaciona: "patentes" → Mis patentes (' + L.slice(0, 3).join(' | ') + ')');
      await elegir(p, 'Mis patentes');
      ok(/patentes/i.test(await hoja(p)), 'Estaciona: tocarla abre Mis patentes');
      await t.sinModales(p); await p.goto(t.base + '/#/'); await p.waitForTimeout(1500); await buscar(p, 'mis', '#qBuscar'); await t.foto('g187-estaciona');
    } catch (e) { ok(false, 'Estaciona: ' + e.message); } finally { await t.cerrar(); }
  }
  console.log(f ? '✗ ' + f + ' fallaron' : '✓ todo bien'); process.exit(f ? 1 : 0);
})();
