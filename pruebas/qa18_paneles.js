// QA 1.8.4–1.8.5 · CM → Apps → 🧭 Panel de cada app y Control → Negocios: la barra universal 🔎 (núcleo CFX_FILTRO) reemplaza los buscadores y botones sueltos.
// Cada grupo ofrece TODAS sus categorías y filtra bien; se combinan con el texto. Uso: (bases como g34_panel2.js) node qa18_paneles.js
const fs = require('fs');
const { abrir } = require('./h');
const { crear } = require('./sim');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const ADM = 'juanjosuecastilloloyola@gmail.com';
const REPOS = { SaaS: '/home/user/SaaS', Aplicaciones: '/home/user/Aplicaciones', Barberia: '/home/user/Barberia', Emprendedor: '/home/user/Emprendedor', Taller: '/home/user/Taller', Estacionamiento: '/home/user/Estacionamiento', Contenido: '/home/user/Contenido' };
(async () => {
  const t = await abrir('/home/user/saas', 'g34_cm');
  const log = (m) => t.errores.push(m);
  const fun = () => (b) => (b && b.accion === 'ping' ? { ok: true, version: '9.9', servicio: true } : { ok: true });
  const apl = crear({ db: 'g34_apl', funciones: { enviar: fun() }, log });
  const bar = crear({ db: 'g34_bar', funciones: { enviar: fun() }, log });
  const tal = crear({ db: 'g34_tal', funciones: { servidor: fun() }, log });
  const est = crear({ db: 'g34_est', funciones: { enviar: fun() }, log });
  const emp = crear({ db: 'g34_emp', funciones: { enviar: fun() }, log });
  const p = t.page;
  try {
    p.on('response', (r) => { if (r.status() === 401) console.log('401', r.request().method(), r.url().replace(/\?.*/, '')); });
    await p.setViewportSize({ width: +(process.env.ANCHO || 390), height: 800 });
    await t.ctx.route(/raw\.githubusercontent\.com\/CodeFixService\//, (r) => {
      const u = new URL(r.request().url()), [, , repo, , ...ruta] = u.pathname.split('/'), fi = (REPOS[repo] || '') + '/' + ruta.join('/');
      return fs.existsSync(fi) ? r.fulfill({ status: 200, body: fs.readFileSync(fi) }) : r.fulfill({ status: 404, body: '' });
    });
    await apl.conectar(t.ctx, /https:\/\/gilsamacgappycibcqhq\.supabase\.co\//);
    await bar.conectar(t.ctx, /https:\/\/gxlabxuttnxvzkucckef\.supabase\.co\//);
    await tal.conectar(t.ctx, /https:\/\/iwvjthcmufirbnotgixi\.supabase\.co\//);
    await est.conectar(t.ctx, /https:\/\/wphxtspicejywwzlbuux\.supabase\.co\//);
    await emp.conectar(t.ctx, /https:\/\/zbgfvxsqajtixjzxoxeu\.supabase\.co\//);
    await t.sim.crearUsuario(ADM, 'admin123');
    // Despega: 3 negocios (uno Pro, uno suspendido) + clientes
    await apl.crearUsuario(ADM, 'admin123');
    const n1 = await apl.crearUsuario('ana@x.cl', 'clave123', { tipo: 'negocio', empresa: 'Tienda Ana' });
    const n2 = await apl.crearUsuario('beto@x.cl', 'clave123', { tipo: 'negocio', empresa: 'Bazar Beto' });
    const n3 = await apl.crearUsuario('caro@x.cl', 'clave123', { tipo: 'negocio', empresa: 'Café Caro' });
    await apl.su("update public.profiles set terms_at = now()");
    await apl.su("update public.profiles set plan = 'pro', pro_until = now() + interval '3 days', visto_at = now() where id = $1", [n1.id]);
    await apl.su("update public.profiles set pro_until = null, suspended = true where id = $1", [n2.id]);
    await apl.su("update public.profiles set pro_until = null, visto_at = now() - interval '20 days' where id = $1", [n3.id]);
    // Barbería: 2 barberías
    await bar.crearUsuario(ADM, 'admin123');
    for (const [em, nom, b] of [['due@x.cl', 'Ana', 'Barbería Ana'], ['due2@x.cl', 'Beto', 'Barbería Beto']]) {
      await bar.su("insert into public.user_invites (email, nombre, role, extra) values ($1, $2, 'owner', jsonb_build_object('barberia', $3::text))", [em, nom, b]);
      await bar.crearUsuario(em, 'clave123');
    }
    await bar.su("update public.profiles set premium_until = now() + interval '60 days' where email = 'due@x.cl'").catch(() => {});
    // BiciTaller: 2 talleres
    await tal.crearUsuario(ADM, 'admin123');
    await tal.crearUsuario('taller@x.cl', 'clave123', { rol: 'taller', taller_nombre: 'Bici Ana', nombre: 'Ana' });
    await tal.crearUsuario('taller2@x.cl', 'clave123', { rol: 'taller', taller_nombre: 'Bici Sur', nombre: 'Sur' });
    await tal.su("update public.talleres set premium_hasta = now() - interval '1 day', comuna = 'Ñuñoa' where nombre = 'Bici Sur'");
    await tal.su("update public.talleres set premium_hasta = now() + interval '60 days', comuna = 'Providencia' where nombre = 'Bici Ana'");
    // Estaciona y Billetera: un usuario / una billetera
    const ea = await est.crearUsuario(ADM, 'admin123'); await est.su('update public.perfiles set es_admin = true where id = $1', [ea.id]);
    const eu = await est.crearUsuario('eu@x.cl', 'clave123'); await est.su("update public.perfiles set acepto_terminos = now(), nombre = 'Pedro' where id = $1", [eu.id]);
    await emp.crearUsuario(ADM, 'admin123'); await emp.su('select privado.fijar_admin()');
    const nu = await emp.crearUsuario('dueno@x.cl', 'clave123');
    const cn = await emp.pool.connect(); await cn.query("select set_config('request.jwt.claim.sub', $1, false)", [nu.id]);
    await cn.query('select public.aceptar_terminos()'); await cn.query("select public.crear_negocio('Almacén Ana','almacen',true)"); cn.release();

    await p.goto(t.base + '/');
    await p.fill('input[type=email]', ADM); await p.fill('input[type=password]', 'admin123'); await p.press('input[type=password]', 'Enter');
    await p.waitForURL(/admin/); await p.waitForTimeout(800);
    await p.goto(t.base + '/admin/#apps'); await p.waitForTimeout(3000); await t.sinModales();
    const conectar = async (id) => { const c = p.locator('[data-app=' + id + ']'); await c.locator('[data-a=con]').click(); await p.waitForTimeout(400);
      await p.fill('dialog #ce', ADM); await p.fill('dialog #cp', 'admin123'); await p.click('dialog #cok'); await p.waitForTimeout(2500); await t.sinModales(); return c; };
    const hoja = async (k) => { await t.sinModales(); await p.evaluate(() => document.querySelectorAll('.cfx-hoja-m').forEach((x) => x.remove())); await p.click('.cfx-aj [data-k=' + k + ']'); await p.waitForTimeout(1800); };
    const volver = async () => { await t.sinModales(); await p.evaluate(() => document.querySelectorAll('.cfx-hoja-m').forEach((x) => x.remove())); await p.click('[data-v=apps]');  /* G193: el panel vive en Control; se vuelve con la pestaña Apps */ await p.waitForTimeout(800); };
    const panel = async (id) => { const c = await conectar(id); await c.locator('[data-a=panel]').click(); await p.waitForTimeout(1200); };
    const Z = '.cfx-hm-zona ';
    const abrirFx = async (sel) => { const b = p.locator(Z + sel + ' .cfx-fx-btn'); if ((await b.getAttribute('aria-expanded')) !== 'true') await b.click(); };
    const chips = (sel, k) => p.$$eval(Z + sel + ' .cfx-fx-chip[data-fx-k="g:' + k + '"]', (L) => L.map((x) => x.textContent));
    const elegir = async (sel, k, v) => { await p.click(Z + sel + ' .cfx-fx-chip[data-fx-k="' + k + '"][data-fx-v="' + v + '"]'); await p.waitForTimeout(900); };
    const cuantas = (sel) => p.locator(Z + sel).count();
    const buscar = async (sel, q) => { await p.fill(Z + sel + ' .cfx-fx-q', q); await p.waitForTimeout(900); };

    // 🛍️ Despega
    await panel('aplicaciones');
    await hoja('negocios'); await abrirFx('#ngFx');
    ok((await chips('#ngFx', 'plan')).join('|') === 'Todos|Pro|Pro por vencer (7 días)|Gratis', 'Despega negocios · Plan con todas: ' + (await chips('#ngFx', 'plan')).join(' · '));
    ok((await chips('#ngFx', 'cuenta')).length === 3 && (await chips('#ngFx', 'origen')).length === 3 && (await chips('#ngFx', 'cobro')).length === 4, 'Despega negocios · Cuenta, Origen y Cobro');
    ok(await cuantas('#ngL > .card') === 3, '3 negocios');
    await t.foto('qa18-cm-panel-despega');
    await elegir('#ngFx', 'g:plan', 'pro'); ok(await cuantas('#ngL > .card') === 1, 'Plan Pro = 1');
    await elegir('#ngFx', 'g:plan', 'vence'); ok(await cuantas('#ngL > .card') === 1, 'Pro por vencer = 1 (vence en 3 días)');
    await elegir('#ngFx', 'g:plan', 'free'); ok(await cuantas('#ngL > .card') === 2, 'Gratis = 2');
    await elegir('#ngFx', 'g:cuenta', 'susp'); ok(await cuantas('#ngL > .card') === 1, 'Gratis + Suspendida = 1 (combina)');
    await elegir('#ngFx', 'g:cuenta', ''); await buscar('#ngFx', 'caf'); ok(await cuantas('#ngL > .card') === 1 && /Café Caro/.test(await p.textContent(Z + '#ngL')), 'Gratis + buscar "caf" = Café Caro');
    ok(/1 de 3/.test(await p.textContent(Z + '#ngFx .cfx-fx-cuenta')), 'contador "1 de 3"');
    await buscar('#ngFx', ''); await elegir('#ngFx', 'g:plan', ''); await elegir('#ngFx', 'g:act', 'no'); ok(await cuantas('#ngL > .card') === 2, 'Sin actividad 7 días = 2');
    await elegir('#ngFx', 'o', 'az'); ok(/Bazar Beto/.test(await p.locator(Z + '#ngL > .card').first().textContent()), 'orden A–Z');
    await p.screenshot({ path: __dirname + '/capturas/qa18-cm-negocios.png' });
    await p.click(Z + '#ngFx .cfx-fx-lim'); await p.waitForTimeout(600); ok(await cuantas('#ngL > .card') === 3, 'Limpiar = 3');
    await hoja('clientes'); await abrirFx('#clFx');
    const neg = await chips('#clFx', 'neg'); ok(neg.length === 4 && neg.some((x) => /Bazar Beto/.test(x)), 'Despega clientes · Negocio ofrece los 3 negocios aunque no tengan clientes: ' + neg.join(' · '));
    ok((await chips('#clFx', 'rol')).join('|') === 'Todos|Clientes|Equipo', 'Tipo Clientes/Equipo');
    await hoja('actividad'); await abrirFx('#acFx');
    ok((await chips('#acFx', 'sem')).length === 4, 'Actividad · Activas/Tibias/Dormidas');
    await elegir('#acFx', 'g:sem', 'rojo'); ok(await cuantas('#acL > li:not(.empty)') === 2, 'Dormidas = 2 (Beto nunca entró, Caro hace 20 días)');
    await volver();

    // 💈 Barbería
    await panel('barberia');
    await hoja('barberias'); await abrirFx('#bbFx');
    ok((await chips('#bbFx', 'plan')).length === 4 && (await chips('#bbFx', 'act')).length === 3, 'Barbería · Plan y Actividad');
    ok(await cuantas('#bbL > .card') === 2, '2 barberías');
    await buscar('#bbFx', 'beto'); ok(await cuantas('#bbL > .card') === 1, 'buscar "beto" = 1');
    await buscar('#bbFx', '');
    await hoja('usuarios'); await abrirFx('#usFx');
    const bb = await chips('#usFx', 'bar'); ok(bb.length === 3, 'Usuarios · Barbería ofrece las 2 barberías: ' + bb.join(' · '));
    ok((await chips('#usFx', 'rol')).length === 5, 'Tipo: Clientes · Barberos y dueños · Dueños · Barberos');
    await t.foto('qa18-cm-panel-barberia');
    await elegir('#usFx', 'g:rol', 'equipo'); ok(await p.locator(Z + '#usL li').count() === 2, 'Barberos y dueños = 2 dueños');
    await elegir('#usFx', 'g:bar', 'Barbería Ana'); ok(await p.locator(Z + '#usL li').count() === 1, '+ Barbería Ana = 1 (combina)');
    await volver();

    // 🚲 BiciTaller
    await panel('bicitaller');
    await hoja('talleres'); await abrirFx('#taFx');
    const com = await chips('#taFx', 'comuna'); ok(com.includes('Ñuñoa') && com.includes('Providencia'), 'Talleres · Comuna sale de los datos: ' + com.join(' · '));
    await t.foto('qa18-cm-panel-taller');
    await elegir('#taFx', 'g:plan', 'free'); ok(await cuantas('#taL > .card') === 1 && /Bici Sur/.test(await p.textContent(Z + '#taL')), 'Gratis = Bici Sur');
    await elegir('#taFx', 'g:plan', ''); await elegir('#taFx', 'g:comuna', 'Providencia'); ok(await cuantas('#taL > .card') === 1 && /Bici Ana/.test(await p.textContent(Z + '#taL')), 'Comuna Providencia = Bici Ana');
    await hoja('clientes'); await abrirFx('#clFx');
    ok((await chips('#clFx', 'tal')).length === 3, 'Usuarios · Taller ofrece los 2 talleres');
    await volver();

    // 🅿️ Estaciona
    await panel('estaciona');
    await hoja('usuarios'); ok(await p.locator(Z + '#usFx .cfx-fx-q').count() === 1, 'Estaciona usuarios · barra');
    ok(await p.locator(Z + '[data-id]', { hasText: 'Pedro' }).count() === 1, 'Pedro listado');
    await buscar('#usFx', 'zzz'); await p.waitForTimeout(800); ok(await p.locator(Z + '[data-id]', { hasText: 'Pedro' }).count() === 0, 'buscar en el servidor "zzz" = 0');
    await buscar('#usFx', 'ped'); await p.waitForTimeout(800); ok(await p.locator(Z + '[data-id]', { hasText: 'Pedro' }).count() === 1, 'buscar "ped" = Pedro');
    await abrirFx('#usFx'); ok((await chips('#usFx', 'f')).length === 8, 'Mostrar: las 7 opciones del servidor');
    await t.foto('qa18-cm-panel-estaciona');
    await elegir('#usFx', 'g:f', 'verificados'); await p.waitForTimeout(800); ok(await p.locator(Z + '[data-id]', { hasText: 'Pedro' }).count() === 0, 'Verificados = 0');
    await hoja('denuncias'); await abrirFx('#deFx'); ok((await chips('#deFx', 'est')).join('|') === 'Abiertas|Resueltas|Descartadas', 'Denuncias · Estado (siempre uno)');
    await elegir('#deFx', 'g:est', 'resuelta'); await p.waitForTimeout(800); ok(/No hay denuncias aquí/.test(await p.textContent(Z + '#deL')), 'Resueltas pide al servidor');
    await hoja('estacionamientos'); ok(await p.locator(Z + '#esFx .cfx-fx-q').count() === 1, 'Estacionamientos · barra');
    await volver();

    // 👛 Billetera
    await panel('billetera');
    await hoja('negocios'); await p.waitForTimeout(800);
    ok(await p.locator(Z + '#ngL', { hasText: 'Almacén Ana' }).count() === 1, 'Billetera · Almacén Ana listada');
    await buscar('#ngFx', 'zzz'); await p.waitForTimeout(800); ok(await p.locator(Z + '#ngL', { hasText: 'Almacén Ana' }).count() === 0, 'buscar "zzz" (servidor) = 0');
    await buscar('#ngFx', ''); await p.waitForTimeout(800);
    await abrirFx('#ngFx'); ok((await chips('#ngFx', 'f')).length === 8, 'Mostrar: Todas + 7');
    await t.foto('qa18-cm-panel-billetera');
    await elegir('#ngFx', 'g:f', 'pro'); await p.waitForTimeout(800); ok(await p.locator(Z + '#ngL', { hasText: 'Almacén Ana' }).count() === 0, 'Pro = 0 (servidor)');
    await elegir('#ngFx', 'g:f', 'free'); await p.waitForTimeout(800); ok(await p.locator(Z + '#ngL', { hasText: 'Almacén Ana' }).count() === 1, 'Free = Almacén Ana (servidor)');
    await volver();

    // ⚙️ Control → Negocios (Despega)
    ok(await t.anchoOk(), 'sin scroll de lado');
    // El 401 de rpc/db_version de Barbería (versión de la base en Apps) ya pasaba con el código de antes: se ignora aquí.
    // G193: el panel ahora se muestra en Control, cuya caja de apps carga los íconos desde internet (sin red en el sandbox): se ignora.
    const errs = t.errores.filter((e) => !/404|db_version|status of 401|ERR_TUNNEL_CONNECTION_FAILED/.test(e));
    ok(!errs.length, 'sin errores en consola ' + errs.slice(0, 3).join(' | '));
  } catch (e) { console.error(e); f++; }
  await t.cerrar(); console.log(f ? '✗ ' + f + ' fallas' : '✓ QA 1.8 paneles ok'); process.exit(f ? 1 : 0);
})();
