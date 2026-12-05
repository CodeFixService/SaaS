// QA 1.8.25–1.8.27 · Estaciona: barra universal (filtro.js) en Reservas, Mis publicados y Admin (usuarios y lugares).
// Cada categoría filtra lo esperado (conteo hecho a mano) y se combinan grupos + texto. Uso: node qa18_est.js  (crea la base p_qa18_est)
const { abrir } = require('./h'); const { execSync } = require('child_process');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const DB = 'p_qa18_est';
const espera = (p, ms) => p.waitForTimeout(ms);
async function entrar(t, p, email, pass) {
  await p.goto(t.base + '/#/avisos'); await espera(p, 1500); await p.click('button[data-t=in]').catch(() => {}); await espera(p, 300);
  await p.fill('#lEmail', email); await p.fill('#lClave', pass || 'clave123'); await p.press('#lClave', 'Enter');
  await espera(p, 3500); await t.sinModales(p);
}
async function chip(p, fx, grupo, texto) {
  return p.evaluate(async ([fx, grupo, texto]) => {
    const n = document.querySelector(fx); if (!n) return 'sin barra ' + fx; const b = n.querySelector('.cfx-fx-btn'); if (b && b.getAttribute('aria-expanded') !== 'true') b.click();
    const g = [...n.querySelectorAll('.cfx-fx-g')].find((x) => x.querySelector('.cfx-fx-gt').textContent.trim().toLowerCase() === grupo.toLowerCase());
    if (!g) return 'sin grupo ' + grupo;
    const se = (z) => z.replace(/^[^\p{L}\p{N}]+/u, '').trim(); const c = [...g.querySelectorAll('.cfx-fx-chip')].find((x) => x.textContent.trim() === texto || se(x.textContent.trim()) === texto); if (!c) return 'sin chip ' + texto + ' (' + [...g.querySelectorAll('.cfx-fx-chip')].map((x) => x.textContent.trim()).join('/') + ')';
    c.click(); await new Promise((r) => setTimeout(r, 300)); return 'ok';
  }, [fx, grupo, texto]);
}
const visibles = (p, sel) => p.evaluate((s) => [...document.querySelectorAll(s)].filter((x) => !x.classList.contains('cfx-fx-no') && x.getClientRects().length).length, sel);
const texto = (p, fx, q) => p.evaluate(async ([fx, q]) => { const i = document.querySelector(fx + ' input.cfx-fx-q'); if (!i) return; i.value = q; i.dispatchEvent(new Event('input', { bubbles: true })); await new Promise((r) => setTimeout(r, 400)); }, [fx, q]);
const limpiar = (p, fx) => p.evaluate(async (fx) => { const l = document.querySelector(fx + ' .cfx-fx-lim'); if (l && !l.hidden) l.click(); await new Promise((r) => setTimeout(r, 300)); }, fx);
const chips = (p, fx, grupo) => p.evaluate(([fx, grupo]) => { const g = [...document.querySelectorAll(fx + ' .cfx-fx-g')].find((x) => x.querySelector('.cfx-fx-gt').textContent.trim().toLowerCase() === grupo.toLowerCase());
  return g ? [...g.querySelectorAll('.cfx-fx-chip')].map((x) => x.textContent.trim()) : []; }, [fx, grupo]);
async function probar(p, fx, sel, casos, nombre, esperaMs) {
  for (const [pasos, esperado, q] of casos) {
    await limpiar(p, fx); if (esperaMs) await espera(p, esperaMs);
    let r = 'ok';
    for (const [g, c] of pasos) { r = await chip(p, fx, g, c); if (r !== 'ok') break; if (esperaMs) await espera(p, esperaMs); }
    if (q) await texto(p, fx, q);
    const n = r === 'ok' ? await visibles(p, sel) : r;
    ok(n === esperado, nombre + ': ' + pasos.map((x) => x.join('=')).join(' + ') + (q ? ' + "' + q + '"' : '') + ' → ' + n + ' (esperado ' + esperado + ')');
    if (q) await texto(p, fx, '');
  }
  await limpiar(p, fx); if (esperaMs) await espera(p, esperaMs);
}

const ir = async (p, h) => { await p.evaluate((h) => { location.hash = h; }, h); await espera(p, 2200); };
const bandeja = (p) => p.evaluate(() => (location.hash.split('/')[2] || ''));
(async () => {
  execSync(__dirname + '/base.sh /home/user/estacionamiento ' + DB, { stdio: 'ignore' });
  const t = await abrir('/home/user/estacionamiento', DB);
  const p = t.page; const su = t.sim.su; p.on('pageerror', (e) => console.log('PAGEERR', e.stack.split('\n').slice(0, 4).join(' | ')));
  try {
    const b = await t.sim.crearUsuario('b@x.cl', 'clave123'); const c = await t.sim.crearUsuario('c@x.cl', 'clave123');
    await su("update public.perfiles set acepto_terminos = now(), verificado = true, nombre = 'Beto' where id = $1", [b.id]);
    await su("update public.perfiles set acepto_terminos = now(), verificado = true, nombre = 'Ceci' where id = $1", [c.id]);
    const E = async (du, ti, co, est) => (await su("insert into public.estacionamientos (dueno, titulo, direccion, comuna, lat, lng, lat_pub, lng_pub, precio_hora, precio_dia, estado) values ($1,$2,'Calle 1',$3,-33.45,-70.6,-33.45,-70.6,1000,8000,$4) returning id", [du, ti, co, est]))[0].id;
    const L = [];
    for (const [ti, co, est] of [['Lugar Uno', 'Ñuñoa', 'disponible'], ['Lugar Dos', 'Ñuñoa', 'disponible'], ['Lugar Tres', 'Ñuñoa', 'pausado'], ['Lugar Cuatro', 'Providencia', 'disponible'], ['Lugar Cinco', 'Providencia', 'ocupado'], ['Lugar Seis', 'Providencia', 'disponible']]) L.push(await E(b.id, ti, co, est));
    const LC = await E(c.id, 'Casa Ceci', 'Macul', 'disponible');
    const A = (lug, du, ar, mod, est, pago, dias, tot) => su("insert into public.arriendos (estacionamiento, dueno, arrendatario, modalidad, estado, pago_estado, cantidad, total, inicio, fin) values ($1,$2,$3,$4,$5,$6,1,$7, now() + ($8 || ' days')::interval, now() + ($8 || ' days')::interval + interval '1 day')",
      [lug, du, ar, mod, est, pago, tot, String(dias)]);
    // Beto dueño: revisar 2 · próximas 2 · pagando 1 · devolver 1 (cancelado) · historial: finalizado, cancelado, rechazado. Beto arrienda en Casa Ceci: 1 aceptado.
    await A(L[0], b.id, c.id, 'hora', 'en_revision', 'en_revision', 1, 3000); await A(L[1], b.id, c.id, 'dia', 'pendiente', 'pendiente', 2, 8000);
    await A(L[0], b.id, c.id, 'dia', 'aceptado', 'pagado', 3, 8000); await A(L[3], b.id, c.id, 'mes', 'aceptado', 'pagado', 5, 90000);
    await A(L[1], b.id, c.id, 'hora', 'por_pagar', 'pendiente', 1, 2000);
    await A(L[0], b.id, c.id, 'hora', 'finalizado', 'pagado', -5, 4000); await A(L[3], b.id, c.id, 'dia', 'cancelado', 'devolver', -2, 8000); await A(L[5], b.id, c.id, 'hora', 'rechazado', 'sin_pago', -1, 1000);
    await A(LC, c.id, b.id, 'dia', 'aceptado', 'pagado', 4, 7000);
    for (const [ancho, alto] of process.env.SOLO ? [[360, 780]] : [[360, 780], [820, 1180], [1440, 900]]) {
      await p.setViewportSize({ width: ancho, height: alto });
      if (ancho === 360) await entrar(t, p, 'b@x.cl'); else { await p.reload(); await espera(p, 3000); await t.sinModales(p); }
      await ir(p, '#/reservas/revisar'); await t.sinModales(p);
      ok(await visibles(p, '[data-ar]') === 2, ancho + ' reservas · Por revisar: 2 → ' + await visibles(p, '[data-ar]'));
      if (ancho === 360) {
        const est = await chips(p, '#fxRs', 'Estado'); ok(est.length === 9, 'reservas · Estado ofrece los 8 (+ Todos) → ' + est.join('/'));
        const pg = await chips(p, '#fxRs', 'Pago'); ok(pg.length === 6, 'reservas · Pago ofrece los 5 (+ Todos)');
        const lu = await chips(p, '#fxRs', 'Lugar'); ok(lu.length >= 5, 'reservas · Lugar ofrece los lugares → ' + lu.join('/'));
        await probar(p, '#fxRs', '[data-ar]', [[[['Estado', 'En revisión']], 1], [[['Estado', 'Pendiente']], 1], [[['Modalidad', 'Por día']], 1], [[], 1, 'uno']], 'reservas (Por revisar)');
        await chip(p, '#fxRs', 'Estado', 'Finalizada'); await espera(p, 2200);
        ok(await bandeja(p) === 'historial' && await visibles(p, '[data-ar]') === 1, 'reservas · Estado=Finalizada abre Historial (1) → ' + await bandeja(p));
        await probar(p, '#fxRs', '[data-ar]', [[[['Estado', 'Cancelada']], 1], [[['Estado', 'Rechazada']], 1], [[['Pago', 'Por devolver']], 1], [[['Lugar', 'Lugar Uno']], 1], [[['Lugar', 'Lugar Cuatro'], ['Modalidad', 'Por día']], 1]], 'reservas (Historial)', 400);
        await chip(p, '#fxRs', 'Estado', 'Confirmada'); await espera(p, 2200);
        ok(await bandeja(p) === 'proximas' && await visibles(p, '[data-ar]') === 3, 'reservas · Estado=Confirmada abre Próximas (3) → ' + await bandeja(p) + ' ' + await visibles(p, '[data-ar]'));
        await probar(p, '#fxRs', '[data-ar]', [[[['Rol', 'Soy dueño']], 2], [[['Rol', 'Arriendo']], 1], [[['Modalidad', 'Mensual']], 1]], 'reservas (Próximas)', 400);
        await chip(p, '#fxRs', 'Estado', 'Confirmada'); await espera(p, 400); await ir(p, '#/reservas/revisar');
        ok(await visibles(p, '[data-ar]') === 2, 'reservas: al cambiar de bandeja a mano se suelta el estado (2 por revisar)');
        await chip(p, '#fxRs', 'Orden', 'Mayor monto'); await ir(p, '#/reservas/proximas');
        const m1 = await p.evaluate(() => document.querySelector('[data-ar]').getAttribute('data-cfx-monto')); ok(m1 === '90000', 'reservas · Mayor monto primero $90.000 → ' + m1); await limpiar(p, '#fxRs');
      }
      await t.foto('qa18_est_reservas_' + ancho);
      await ir(p, '#/mis/publicados'); await t.sinModales(p);
      ok(await visibles(p, '[data-pub]') === 6, ancho + ' publicados: 6');
      if (ancho === 360) {
        await probar(p, '#fxPub', '[data-pub]', [[[['Estado', 'Disponible']], 4], [[['Estado', 'Pausado']], 1], [[['Estado', 'Ocupado']], 1], [[['Comuna', 'Ñuñoa']], 3], [[['Comuna', 'Providencia'], ['Estado', 'Disponible']], 2], [[], 1, 'seis']], 'publicados');
      }
      await t.foto('qa18_est_publicados_' + ancho);
      await ir(p, '#/chat'); await t.sinModales(p);
      ok(await p.evaluate(() => !document.querySelector('#fxCh') || document.querySelector('#fxCh').hidden), ancho + ' chat: sin barra con menos de 6');
    }
    // Admin (socio del núcleo)
    const s = await t.sim.crearUsuario('socio@x.cl', 'clave123'); await su("update public.perfiles set acepto_terminos = now(), nombre = 'Sofía', es_admin = true where id = $1", [s.id]).catch((e) => console.log('adm', e.message));
    await su("insert into public.cfx_socios (email) values ('socio@x.cl')").catch((e) => console.log('socio', e.message));
    const a = await t.nuevo(); const pa = a.page; pa.on('pageerror', (e) => console.log('PAGEERR(adm)', e.stack.split('\n').slice(0, 4).join(' | '))); await pa.setViewportSize({ width: 360, height: 780 });
    await entrar(t, pa, 'socio@x.cl'); await ir(pa, '#/admin/estacionamientos'); await t.sinModales(pa);
    console.log('admin url', pa.url());
    const nl = await visibles(pa, '#eL [data-id]'); ok(nl === 7, 'admin lugares: 7 → ' + nl);
    await probar(pa, '#eFx', '#eL [data-id]', [[[['Estado', 'Disponible']], 5], [[['Comuna', 'Macul']], 1], [[['Comuna', 'Providencia'], ['Estado', 'Ocupado']], 1]], 'admin lugares');
    await texto(pa, '#eFx', 'ceci'); await espera(pa, 1500); ok(await visibles(pa, '#eL [data-id]') === 1, 'admin lugares: buscar "ceci" en el servidor → ' + await visibles(pa, '#eL [data-id]')); await texto(pa, '#eFx', ''); await espera(pa, 1500);
    await t.foto('qa18_est_admin_lugares_360', pa);
    await ir(pa, '#/admin/usuarios'); await t.sinModales(pa);
    const nu = await visibles(pa, '#uL [data-id]'); ok(nu >= 3, 'admin usuarios: ' + nu);
    await chip(pa, '#uFx', 'Cuenta', 'Verificados'); await espera(pa, 1500); const nv = await visibles(pa, '#uL [data-id]');
    const ev = (await su('select count(*)::int n from public.perfiles where verificado'))[0].n; ok(nv === ev, 'admin usuarios · Verificados (servidor) → ' + nv + ' (esperado ' + ev + ')');
    await limpiar(pa, '#uFx'); await espera(pa, 1200); await texto(pa, '#uFx', 'beto'); await espera(pa, 1500); ok(await visibles(pa, '#uL [data-id]') === 1, 'admin usuarios: buscar "beto" → 1');
    await t.foto('qa18_est_admin_usuarios_360', pa);
  } catch (e) { console.log('ERROR', e.stack); f++; await t.foto('qa18_est_error'); }
  // Previo, fuera de 1.8: navAdmin (js/app.js) lee .i de un botón del menú que barra.js ya cambió.
  const err = t.errores.filter((x) => !/401|db_version|favicon|ERR_TUNNEL|reading 'innerHTML'/.test(x));
  ok(!err.length, 'sin errores de consola' + (err.length ? ': ' + err.slice(0, 6).join(' | ') : ''));
  await t.cerrar(); console.log(f ? f + ' FALLAS' : 'TODO OK'); process.exit(f ? 1 : 0);
})();
