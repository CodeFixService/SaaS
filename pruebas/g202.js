// G202 · Paso 6/6 · G3 Despega + G4 BiciTaller + G5 Estaciona (320 px, oscuro). Uso: node g202.js [G3|G4|G5]  (base local INDUCCION §2)
// G3 Despega: colores listos de la rueda circulares (ancho = alto) · Editar producto abre ESE producto en ventana emergente · 🔎 buscar en Ajustes del cliente.
// G4 BiciTaller: la 4ª foto de un estado se rechaza · Premium del cliente no queda pegado (abre la ventana de pago y se puede cerrar).
// G5 Estaciona: deslizar dentro del mapa no cambia de pestaña.
process.env.ANCHO = process.env.ANCHO || '320';
const { execSync } = require('child_process');
const { abrir } = require('./h');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const solo = process.argv[2];
const base = (repo, db) => execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });

async function entrar(t, p, email, sel) {
  await p.goto(t.base + '/'); await p.waitForTimeout(1200);
  if (sel) { await p.click(sel).catch(() => {}); await p.waitForTimeout(300); }
  await p.fill('input[type=email]:visible', email); await p.fill('input[type=password]:visible', 'clave123'); await p.press('input[type=password]:visible', 'Enter');
  await p.waitForTimeout(3000); await t.sinModales(p);
}

async function g3() {
  base('/home/user/Aplicaciones', 'p_g202a');
  const t = await abrir('/home/user/Aplicaciones', 'p_g202a');
  const p = t.page; await p.emulateMedia({ colorScheme: 'dark' });
  try {
    const u = await t.sim.crearUsuario('tienda@x.cl', 'clave123', { tipo: 'negocio', empresa: 'Tienda Ana' });
    await t.sim.su("insert into public.user_invites (email, nombre, role, negocio_id) values ('cli@x.cl','Pepe','client',$1)", [u.id]);
    await t.sim.crearUsuario('cli@x.cl', 'clave123');
    await t.sim.su('update public.profiles set terms_at = now()');
    await entrar(t, p, 'tienda@x.cl');
    // 1) Colores listos de la rueda: círculos parejos (el padding de los botones de Despega los estiraba).
    await p.evaluate(() => { const i = document.createElement('input'); i.type = 'color'; i.id = 'g202col'; i.value = '#7c3aed'; document.body.prepend(i); });
    await p.evaluate(() => document.getElementById('g202col').click()); await p.waitForTimeout(1500);
    const rd = await p.evaluate(() => Array.from(document.querySelectorAll('.cfx-rd-rec button')).filter((b) => b.offsetParent).map((b) => { const r = b.getBoundingClientRect(); return [Math.round(r.width), Math.round(r.height)]; }));
    ok(rd.length > 0 && rd.every(([w, h]) => w === h && w > 20), 'G3 · colores listos circulares (ancho = alto) ' + JSON.stringify(rd.slice(0, 3)) + ' n=' + rd.length);
    await t.foto('g202-colores');
    // 2) Editar producto: abre ESE producto en ventana emergente y la lista no se mueve.
    await p.keyboard.press('Escape'); await p.goto(t.base + '/apps/caja/'); await p.waitForTimeout(2500);
    const ns = await p.evaluate((id) => (Object.keys(localStorage).find((k) => /^caja:[^:]+:/.test(k)) || ('caja:' + id + ':')).split(':').slice(0, 2).join(':'), u.id);
    await p.evaluate((ns) => localStorage.setItem(ns + ':productos', JSON.stringify(Array.from({ length: 12 }, (_, i) => ({ id: 'p' + i, nombre: 'Producto ' + i, precio: 1000 + i, stock: 5, categoria: '' })))), ns);
    await p.goto(t.base + '/apps/caja/'); await p.waitForTimeout(2500); await t.sinModales();
    await p.click('#subtabs [data-v=productos]').catch(() => {}); await p.waitForTimeout(800);
    const caj = await p.locator('#listaProds [data-a=grupo]').count();
    if (caj) { await p.locator('#listaProds [data-a=grupo]').first().click(); await p.waitForTimeout(500); }  // #24: la categoría es un cajón cerrado
    const bot = p.locator('[data-a=edit][data-id=p9]');
    await bot.scrollIntoViewIfNeeded().catch(() => {}); await p.waitForTimeout(300);
    const y0 = await p.evaluate(() => scrollY);
    await bot.click().catch((e) => console.log('   (clic editar: ' + e.message.split('\n')[0] + ')')); await p.waitForTimeout(800);
    const ed = await p.evaluate(() => { const fm = document.getElementById('prodForm'); const r = fm.getBoundingClientRect();
      const anc = []; for (let e = fm.parentElement; e; e = e.parentElement) { const c = getComputedStyle(e); if (c.transform !== 'none' || c.filter !== 'none' || c.contain !== 'none' || c.willChange !== 'auto' || c.backdropFilter !== 'none') anc.push(e.tagName + '#' + e.id + '.' + e.className + ' t=' + c.transform + ' f=' + c.filter + ' c=' + c.contain + ' w=' + c.willChange); }
      return { top: Math.round(r.top), h: Math.round(r.height), anc, modal: fm.classList.contains('prod-modal'), pos: getComputedStyle(fm).position, nombre: document.getElementById('p-nombre').value, tit: document.getElementById('formTitulo').textContent, visible: r.top >= 0 && r.top < innerHeight, y: scrollY }; });
    ok(ed.modal && ed.pos === 'fixed' && ed.visible && ed.nombre === 'Producto 9' && /Editar/.test(ed.tit) && Math.abs(ed.y - y0) < 40,
      'G3 · Editar abre el producto existente en ventana emergente, sin volver al inicio ' + JSON.stringify(Object.assign({ y0 }, ed)));
    await t.foto('g202-editar');
    // 3) Cliente: barra 🔎 buscar visible en Ajustes (/#cuenta).
    const { page: q } = await t.nuevo(); await q.emulateMedia({ colorScheme: 'dark' });
    await entrar(t, q, 'cli@x.cl');
    await q.goto(t.base + '/#cuenta'); await q.waitForTimeout(2500); await t.sinModales(q);
    const bus = await q.evaluate(() => { const b = Array.from(document.querySelectorAll('.cfx-aj-sec .cfx-fx')).find((x) => x.offsetParent); if (!b) return null; const i = b.querySelector('input'); return { input: !!i, ph: i && i.placeholder }; });
    ok(!!bus && bus.input, 'G3 · 🔎 buscar visible en Ajustes del cliente ' + JSON.stringify(bus));
    ok(await t.anchoOk(q), 'G3 · ajustes del cliente sin scroll de lado a 320 px');
    await t.foto('g202-buscar', q);
  } catch (e) { ok(false, 'G3 · ' + e.message.split('\n')[0]); await t.foto('g202-g3-error').catch(() => {}); }
  const err = t.errores.filter((e) => !/favicon|net::|Failed to load resource/.test(e));
  if (err.length) console.log('   errores consola G3:', err.slice(0, 5).join(' | '));
  await t.cerrar();
}

async function g4() {
  base('/home/user/Taller', 'p_g202t');
  const t = await abrir('/home/user/Taller', 'p_g202t');
  try {
    // 1) 4ª foto de un mismo estado → rechazada (máx. 3).
    const u = await t.sim.crearUsuario('taller@x.cl', 'clave123', { rol: 'taller', taller_nombre: 'Bici Ana', nombre: 'Ana' });
    const tid = (await t.sim.su('select id from talleres'))[0].id;
    await t.sim.su("insert into public.invitaciones (email, nombre, rol, taller_id) values ('cli@x.cl','Pepe','cliente',$1)", [tid]);
    await t.sim.crearUsuario('cli@x.cl', 'clave123');
    const PSQL = 'psql -h /var/tmp/pgb -p 54329 -U postgres -tA -q -d p_g202t';
    const cols = execSync(PSQL, { input: "select string_agg(column_name||':'||is_nullable||':'||coalesce(column_default,'-'), ' ') from information_schema.columns where table_schema='public' and table_name='reservas' and is_nullable='NO' and column_default is null" }).toString().trim();
    const rid = execSync(PSQL, { input: "set session_replication_role = replica; insert into public.reservas (taller_id, estado, fecha, hora, hora_fin, nombre) values ('" + tid + "', 'confirmada', current_date, '10:00', '11:00', 'Pepe') returning id;" }).toString().trim().split('\n').pop();
    const img = 'data:image/png;base64,iVBORw0KGgo=';
    const sube = () => { try { execSync(PSQL + ' -v ON_ERROR_STOP=1', { input: "begin; select set_config('request.jwt.claim.sub', '" + u.id + "', true); select jsonb_array_length(public.taller_foto_subir('" + rid + "', 'antes', '" + img + "')); commit;", stdio: ['pipe', 'pipe', 'pipe'] }); return 'ok'; } catch (e) { return String(e.stderr || e.message); } };
    const r = [sube(), sube(), sube(), sube()];
    ok(r.slice(0, 3).every((x) => x === 'ok') && /Máximo 3 fotos/.test(r[3]), 'G4 · 3 fotos de llegada entran y la 4ª se rechaza ' + JSON.stringify(r.map((x) => x === 'ok' ? 'ok' : x.split('\n')[0].slice(0, 70))) + (r[0] === 'ok' ? '' : ' (reservas NOT NULL: ' + cols + ')'));
    // 2) Premium del cliente: abre la ventana de pago (no queda en "Cargando…") y se puede cerrar.
    const q = t.page; await q.emulateMedia({ colorScheme: 'dark' });
    await entrar(t, q, 'cli@x.cl');
    await q.goto(t.base + '/cliente/#plan'); await q.waitForTimeout(2500); await t.sinModales(q);
    await q.click('[data-v=plan]').catch(() => {}); await q.waitForTimeout(1500);
    const plan = await q.locator('#planBody').innerText().catch(() => '');
    await q.click('#pPagar').catch(() => {}); await q.waitForTimeout(3000);
    const dlg = q.locator('dialog.cfx-pago[open]');
    const txt = (await dlg.count()) ? await dlg.innerText() : '';
    await q.keyboard.press('Escape'); await q.waitForTimeout(600);
    const cerrada = (await q.locator('dialog.cfx-pago[open]').count()) === 0;
    ok(!/Cargando planes/.test(plan) && /Hazte Premium|Renovar/.test(plan) && txt.length > 20 && !/^\s*Cargando…?\s*$/.test(txt) && cerrada,
      'G4 · Premium del cliente: planes cargados, ventana de pago con contenido y se cierra ' + JSON.stringify({ plan: plan.slice(0, 40), pago: txt.slice(0, 60), cerrada }));
    await t.foto('g202-premium', q);
  } catch (e) { ok(false, 'G4 · ' + e.message.split('\n')[0]); }
  const err = t.errores.filter((e) => !/favicon|net::|Failed to load resource/.test(e));
  if (err.length) console.log('   errores consola G4:', err.slice(0, 5).join(' | '));
  await t.cerrar();
}

async function g5() {
  base('/home/user/Estacionamiento', 'p_g202e');
  const t = await abrir('/home/user/Estacionamiento', 'p_g202e', { tactil: true });
  const p = t.page;
  try {
    await t.sim.crearUsuario('c@x.cl', 'clave123');
    await t.sim.su("update public.perfiles set acepto_terminos = now(), verificado = true, nombre = split_part(email, '@', 1)");
    await p.emulateMedia({ colorScheme: 'dark' });
    await p.goto(t.base + '/#/avisos'); await p.waitForTimeout(1500);
    await p.click('button[data-t=in]').catch(() => {}); await p.waitForTimeout(300);
    await p.fill('#lEmail', 'c@x.cl').catch(() => {}); await p.fill('#lClave', 'clave123').catch(() => {}); await p.press('#lClave', 'Enter').catch(() => {});
    await p.waitForTimeout(2500); await t.sinModales();
    await p.goto(t.base + '/#/'); await p.waitForTimeout(2500); await t.sinModales();
    const sinModal = () => p.evaluate(() => { const m = document.getElementById('modal'); if (m && !m.hidden) { const x = m.querySelector('.modal-x'); if (x) x.click(); m.hidden = true; } });
    await sinModal(); await p.waitForTimeout(300);
    const cdp = await t.ctx.newCDPSession(p);
    const desliza = async (x1, y, x2) => {
      await cdp.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ x: x1, y }] });
      for (let i = 1; i <= 8; i++) await cdp.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: [{ x: x1 + (x2 - x1) * i / 8, y }] });
      await cdp.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] }); await p.waitForTimeout(700);
    };
    const m = await p.evaluate(() => { const e = document.querySelector('#mapa'); const r = e.getBoundingClientRect(); const y = Math.round(r.top + r.height * 0.6);
      const bajo = document.elementFromPoint(160, y); return { y, leaflet: e.classList.contains('leaflet-container'), bajo: bajo && bajo.closest('.leaflet-container') ? 'mapa' : (bajo ? bajo.tagName + '.' + bajo.className : '-') }; });
    const h0 = await p.evaluate(() => location.hash);
    await desliza(280, m.y, 40); await desliza(40, m.y, 280);
    const h1 = await p.evaluate(() => location.hash);
    ok(m.leaflet && m.bajo === 'mapa' && (h0 === '' || h0 === '#/') && h1 === h0, 'G5 · deslizar dentro del mapa no cambia de pestaña ' + JSON.stringify({ m, h0, h1 }));
    await t.foto('g202-mapa');
  } catch (e) { ok(false, 'G5 · ' + e.message.split('\n')[0]); }
  const err = t.errores.filter((e) => !/favicon|net::|Failed to load resource/.test(e));
  if (err.length) console.log('   errores consola G5:', err.slice(0, 5).join(' | '));
  await t.cerrar();
}

(async () => {
  if (!solo || solo === 'G3') await g3();
  if (!solo || solo === 'G4') await g4();
  if (!solo || solo === 'G5') await g5();
  console.log(f ? '✗ g202: ' + f + ' fallas' : '✓ g202 OK'); process.exit(f ? 1 : 0);
})();
