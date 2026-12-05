// QA 1.8.2 · CM → Mensajes → 🐞 Fallas: el filtro Estado ofrece TODOS los estados (no solo los cargados), "Por revisar" (Nuevo + Lista) por defecto,
// y elegir Revisada / No es falla / Todas trae las respondidas. App ofrece todas las apps. Uso: ANCHO=384 node qa18_cm.js
const { abrir } = require('./h'); const { execSync } = require('child_process');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const login = async (p, base, em, pw) => { await p.goto(base + '/'); await p.waitForTimeout(800); await p.fill('input[type=email]:visible', em); await p.fill('input[type=password]:visible', pw); await p.press('input[type=password]:visible', 'Enter'); await p.waitForTimeout(3000); };
(async () => {
  execSync(__dirname + '/base.sh /home/user/saas p_qa18', { stdio: 'ignore' });
  const t = await abrir('/home/user/saas', 'p_qa18', { dialogosApp: true }); const p = t.page;
  try {
    await p.setViewportSize({ width: +(process.env.ANCHO || 384), height: 760 });
    const em = (await t.sim.su('select public.admin_email() e'))[0].e;
    await t.sim.crearUsuario(em, 'admin123'); const u = await t.sim.crearUsuario('cf@x.cl', 'clave123');
    const ins = (id, nom, txt, est, dias) => t.sim.su("insert into public.cfx_fallas (id, cuenta, email, nombre, rol, texto, estado, creado) values ($1, $2, 'cf@x.cl', $3, 'negocio', $4, $5, now() - ($6 || ' days')::interval)", [id, u.id, nom, txt, est, String(dias)]);
    await ins(1, 'Ana', 'falla nueva uno', 'nuevo', 0); await ins(2, 'Beto', 'falla nueva dos', 'nuevo', 3);
    await ins(3, 'Caro', 'arreglada por claude', 'listo', 1); await ins(4, 'Dani', 'en eso estoy', 'revisando', 2);
    await ins(5, 'Eli', 'ya revisada ok', 'real', 10); await ins(6, 'Fran', 'no era falla', 'no', 40);
    await login(p, t.base, em, 'admin123');
    await p.goto(t.base + '/admin/#mensajes'); await p.waitForTimeout(800); await p.reload(); await p.waitForTimeout(3000); await t.sinModales();
    const vis = () => p.locator('[data-l-fallas] [data-f]:visible').count();
    const chip = (k, v) => p.locator('[data-fx-fallas] .cfx-fx-chip[data-fx-k="' + k + '"][data-fx-v="' + v + '"]');
    const elegir = async (k, v) => { await chip(k, v).click(); await p.waitForTimeout(2500); };
    await t.foto('qa18-cm-fallas');
    ok(await vis() === 3, 'por defecto "Por revisar": 2 nuevas + 1 lista (sin la que está en Revisando): ' + await vis());
    await p.click('[data-fx-fallas] .cfx-fx-btn');
    const est = await p.$$eval('[data-fx-fallas] .cfx-fx-chip[data-fx-k="g:estado"]', (L) => L.map((x) => x.textContent));
    ok(est.join('|') === 'Todas|Por revisar|Nuevo|Revisando|Lista para revisar|Revisada|No es falla', 'Estado ofrece todos: ' + est.join(' · '));
    const apps = await p.locator('[data-fx-fallas] .cfx-fx-chip[data-fx-k="g:app"]').count();
    ok(apps >= 7, 'App ofrece todas las apps (+Todos): ' + apps);
    ok((await p.locator('[data-fx-fallas] .cfx-fx-n').isHidden()), 'lo de por defecto no cuenta como filtro puesto');
    await elegir('g:estado', 'revisando'); ok(await vis() === 1, 'Revisando = 1');
    await elegir('g:estado', 'real'); ok(await vis() === 1 && /ya revisada/.test(await p.locator('[data-l-fallas] [data-f]:visible').first().textContent()), 'Revisada trae la respondida (antes no se cargaba)');
    await elegir('g:estado', 'no'); ok(await vis() === 1, 'No es falla = 1');
    await elegir('g:estado', ''); ok(await vis() === 6, 'Todas = 6');
    await elegir('f', '7'); ok(await vis() === 4, 'Todas + 7 días = 4 (combina): ' + await vis());
    await p.fill('[data-fx-fallas] .cfx-fx-q', 'nueva'); await p.waitForTimeout(400); ok(await vis() === 2, 'y buscar "nueva" = 2');
    await p.fill('[data-fx-fallas] .cfx-fx-q', ''); await p.waitForTimeout(300);
    await elegir('g:estado', 'nuevo'); ok(await vis() === 2, 'Nuevo + 7 días = 2');
    await p.screenshot({ path: __dirname + '/capturas/qa18-cm-fallas.png' });
    await p.click('[data-fx-fallas] .cfx-fx-lim'); await p.waitForTimeout(2500);
    ok(await vis() === 3, 'Limpiar vuelve a "Por revisar"');
    ok(!(await p.locator('[data-todas]').count()), 'sin el botón "Ver también las respondidas" (lo hace el filtro)');
    ok(await t.anchoOk(), 'sin scroll de lado');
    ok(!t.errores.filter((e) => !/404/.test(e)).length, 'sin errores en consola ' + t.errores.join(' | '));
  } catch (e) { console.error(e); f++; }
  await t.cerrar(); console.log(f ? '✗ ' + f + ' fallas' : '✓ QA 1.8 CM ok'); process.exit(f ? 1 : 0);
})();
