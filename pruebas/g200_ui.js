// G200 · ⚡ Optimizar en el Centro de Mando (pantalla real, base local del CM): CM → Control → ⚡ Optimizar.
// 👀 ver antes de borrar → ventana con filas/peso/tablas → 🗑️ borrar · cuenta con el correo escrito · 🛡️ el admin no se borra · 320 px sin desborde.
// FALLA con el código viejo (no existe la pestaña ⚡ Optimizar). Uso: ./base.sh /home/user/SaaS p_g200ui && ANCHO=320 node g200_ui.js
const { abrir } = require('./h');
let fallas = 0;
const ok = (c, m) => { if (!c) { fallas++; console.log('✗ ' + m); } else console.log('✓ ' + m); };
(async () => {
  const t = await abrir('/home/user/SaaS', 'p_g200ui');
  const p = t.page, su = t.sim.su;
  try {
    await t.sim.crearUsuario('juanjosuecastilloloyola@gmail.com', 'admin123');
    const ana = await t.sim.crearUsuario('ana@x.cl', 'clave123'), beto = await t.sim.crearUsuario('beto@x.cl', 'clave123');
    const idDe = async (e) => (await su(`select id::text i from auth.users where email = '${e}'`))[0].i;
    const [a, b] = [await idDe('ana@x.cl'), await idDe('beto@x.cl')];
    await su(`select public.cfx_avisar(u, '🔄 Nueva versión', 'v9.9') from unnest(array['${a}', '${b}']::uuid[]) u`);
    await su(`select public.cfx_avisar('${a}', '🧾 Comprobante por revisar', 'x')`);
    const n = async (w) => (await su(`select count(*)::int n from notificaciones where ${w}`))[0].n;
    ok(await n(`titulo like '%Nueva versión%'`) === 2, 'datos: 2 avisos de versión');
    await p.goto(t.base + '/'); await p.fill('input[type=email]', 'juanjosuecastilloloyola@gmail.com'); await p.fill('input[type=password]', 'admin123'); await p.press('input[type=password]', 'Enter');
    await p.waitForURL(/admin/); await p.waitForTimeout(800); await t.sinModales();
    await p.goto(t.base + '/admin/#control'); await p.waitForTimeout(4000); await t.sinModales();
    await p.click('[data-s=optimizar]'); await p.waitForTimeout(2500);
    const txt = await p.locator('#ctlCuerpo').innerText();
    ok(/Peso de cada app/.test(txt) && /todas las apps a la vez/.test(txt) && /Automático/.test(txt) && /Historial/.test(txt), 'pestaña ⚡ Optimizar con Peso, Todas, Solo esta app, Automático e Historial');
    const pesoTxt = await p.locator('#optPeso').innerText();
    ok(/MB · .*avisos · .*cuentas/s.test(pesoTxt), '📏 mide el peso del CM');
    ok(/no está en el Centro de Mando/.test(txt) && await p.locator('[data-a=vaciar]').count() === 0, '☢️ el CM no ofrece Vaciar');
    ok(await t.anchoOk(), 'sin desborde (' + (process.env.ANCHO || 360) + ' px)');
    await t.foto('g200-optimizar');
    // 🔄 avisos de actualizaciones, solo esta app: ventana → Borrar
    await p.click('[data-a=avisos_version]'); await p.waitForTimeout(1500);
    const v = await p.locator('dialog').last().innerText();
    ok(/2 filas/.test(v) && /inmune/.test(v), '👀 la ventana muestra 2 filas y las cuentas inmunes');
    ok(await n(`titulo like '%Nueva versión%'`) === 2, '👀 mirar no borra');
    await t.foto('g200-ventana');
    await p.locator('dialog [data-si]').last().click(); await p.waitForTimeout(1800);
    const resTxt = await p.locator('dialog').last().innerText();
    ok(/Centro de Mando: .*2 filas/s.test(resTxt), '🗑️ resultado: 2 filas borradas');
    ok(await n(`titulo like '%Nueva versión%'`) === 0 && await n(`titulo like '%Comprobante%'`) === 1, '🗑️ se fueron los de versión; el del comprobante queda');
    await p.locator('dialog [data-cerrar]').last().click(); await p.waitForTimeout(1200);
    ok(/Avisos de actualizaciones/.test(await p.locator('#optHist').innerText()), '🗃️ el historial lo anota');
    // 🖼️ fotos con "Todo" no se deja (lo de hoy aún se usa)
    await p.click('[data-a=fotos]'); await p.waitForTimeout(400);
    ok(await p.locator('dialog').count() === 0, '🖼️ fotos pide al menos 30 días');
    // 👤 cuenta: el admin es inmune; Ana se borra escribiendo su correo
    await p.fill('#optMail', 'juanjosuecastilloloyola@gmail.com'); await p.click('[data-a=usuario]'); await p.waitForTimeout(1500);
    ok(/inmune/.test(await p.locator('dialog').last().innerText()) && await p.locator('dialog [data-si]').last().isDisabled(), '🛡️ la cuenta del admin no se puede borrar');
    await p.locator('dialog [data-cerrar]').last().click(); await p.waitForTimeout(300);
    await p.fill('#optMail', 'ana@x.cl'); await p.click('[data-a=usuario]'); await p.waitForTimeout(1500);
    const si = p.locator('dialog [data-si]').last();
    ok(await si.isDisabled(), '👤 sin escribir el correo el botón está apagado');
    await p.locator('dialog [data-conf]').last().fill('ana@x.cl'); await p.waitForTimeout(200);
    ok(!(await si.isDisabled()), '👤 con el correo escrito se prende');
    await si.click(); await p.waitForTimeout(2000);
    ok((await su(`select count(*)::int n from auth.users where email = 'ana@x.cl'`))[0].n === 0 && await n(`para = '${a}'`) === 0, '👤 Ana y sus avisos se borraron');
    ok((await su(`select count(*)::int n from auth.users where email in ('beto@x.cl', 'juanjosuecastilloloyola@gmail.com')`))[0].n === 2, '🛡️ Beto y el admin siguen');
    await p.locator('dialog [data-cerrar]').last().click(); await p.waitForTimeout(800);
    // 🌙 automático: guardar
    await p.check('#optAuto [data-k=activo]'); await p.selectOption('#optAuto [data-k=hora]', '5'); await p.fill('#optAuto [data-k=avisos_dias]', '15');
    await p.click('#optAuto [data-guardar]'); await p.waitForTimeout(1500);
    const c = (await su(`select valor from cfx_config where clave = 'optimizar'`))[0].valor;
    ok(c.activo === true && c.hora === 5 && c.avisos_dias === 15, '🌙 guarda prendido a las 05:00 y avisos de más de 15 días');
    await t.foto('g200-final');
    void ana; void beto;
  } catch (e) { fallas++; console.log('✗ ' + e.message); await t.foto('g200-error'); }
  const err = t.errores.filter((x) => !/raw\.githubusercontent|Failed to load resource|ERR_|db_version|inmune/.test(x));  // inmune = rechazo esperado del servidor
  ok(!err.length, 'sin errores en consola' + (err.length ? ': ' + err.join(' | ') : ''));
  await t.cerrar();
  console.log(fallas ? '❌ ' + fallas + ' fallas' : '✅ G200 UI OK');
  process.exit(fallas ? 1 : 0);
})();
