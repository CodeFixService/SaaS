// G176 · 🐞 BiciTaller #4: puesto del equipo. 🔧 Mecánico: solo Hoy/Agenda/Reservas (sin Clientes, Caja ni Cobrar); la base lo bloquea (taller_oficina).
// 🧾 Recepción (o los de antes, puesto null) sigue igual. El dueño cambia el puesto en Más → 👥 Equipo.
// FALLA con lo viejo (no existen perfiles.puesto ni taller_equipo_puesto; el mecánico veía todo).
// Uso: ./base.sh /home/user/taller p_g176 && ANCHO=384 node g176.js
const { abrir } = require('./h');
(async () => {
  const t = await abrir('/home/user/taller', 'p_g176');
  const p = t.page, su = t.sim.su;
  let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
  const como = async (email, expr, args) => (await su("select " + expr + " as r from (select set_config('request.jwt.claim.sub', (select id::text from auth.users where email = $1), true)) x", [email].concat(args || [])))[0].r;
  const err = async (email, expr) => { try { await como(email, expr); return ''; } catch (e) { return e.message; } };
  const entrar = async (email) => {
    await p.goto(t.base + '/'); await p.waitForTimeout(1200);
    await p.fill('input[type=email]:visible', email); await p.fill('input[type=password]:visible', 'clave123'); await p.press('input[type=password]:visible', 'Enter');
    await p.waitForTimeout(4500); await t.sinModales();
    const ley = p.locator('dialog.cfx-ayuda[open] [data-acepto]'); if (await ley.count()) { await p.check('dialog.cfx-ayuda[open] [data-ok]'); await ley.click(); await p.waitForTimeout(1500); }
    await t.sinModales();
  };
  try {
    await t.sim.crearUsuario('taller@x.cl', 'clave123', { rol: 'taller', taller_nombre: 'Bici Ana', nombre: 'Ana' });
    const tid = (await su('select id from public.talleres'))[0].id;
    for (const [e, n] of [['mec@x.cl', 'Mario'], ['rec@x.cl', 'Rita']]) {
      await t.sim.crearUsuario(e, 'clave123', { rol: 'cliente', taller: tid, nombre: n });
      await su("update public.perfiles set rol = 'equipo', taller_id = $1, nombre = $2 where email = $3", [tid, n, e]);
    }
    await su("update public.talleres set premium_hasta = now() + interval '30 days'");
    await su('update public.perfiles set terminos_at = now()').catch(() => {});
    const mec = (await su("select id from public.perfiles where email = 'mec@x.cl'"))[0].id;

    // 🗄️ Base: solo el dueño fija el puesto; el mecánico queda sin caja/clientes/estadísticas
    ok(/dueño/.test(await err('rec@x.cl', "public.taller_equipo_puesto('" + mec + "', 'mecanico')")), 'recepción NO puede cambiar puestos');
    await como('taller@x.cl', "public.taller_equipo_puesto($2, 'mecanico')", [mec]);
    ok((await su('select puesto from public.perfiles where id = $1', [mec]))[0].puesto === 'mecanico', 'el dueño deja a Mario como 🔧 mecánico');
    ok(/no válido/.test(await err('taller@x.cl', "public.taller_equipo_puesto('" + mec + "', 'jefe')")), 'puesto inventado rechazado');
    ok((await como('mec@x.cl', 'public.taller_clientes()::text')) == null || (await como('mec@x.cl', 'public.taller_clientes()::text')) === '[]', 'mecánico: taller_clientes no entrega datos');
    for (const fn of ["public.taller_caja(null)", "public.taller_estadisticas()", "public.taller_caja_vender('[]', 'efectivo', '')"])
      ok(/Sin acceso/.test(await err('mec@x.cl', fn)), 'mecánico bloqueado en la base: ' + fn);
    ok(!(await err('rec@x.cl', 'public.taller_caja(null)')), 'recepción (puesto null, como antes) sigue viendo la caja');
    ok(!(await err('taller@x.cl', 'public.taller_clientes()')), 'el dueño sigue viendo clientes');
    ok((await como('mec@x.cl', "public.taller_panel()->>'puesto'")) === 'mecanico', 'el panel le dice a la app que es mecánico');

    // 📱 Pantalla del mecánico
    await entrar('mec@x.cl');
    const v = await p.evaluate(() => ({
      cli: !document.querySelector('nav.tabs [data-v=clientes]').classList.contains('hidden'),
      tabs: [...document.querySelectorAll('nav.tabs [data-v]')].filter((b) => !b.classList.contains('hidden')).map((b) => b.dataset.v).join(','),
      caja: !document.querySelector('#mSeg [data-m=caja]').classList.contains('hidden'),
      cajaHoy: [...document.querySelectorAll('#cAcc [data-m=caja]')].some((b) => !b.classList.contains('hidden'))
    }));
    ok(v.tabs === 'hoy,agenda,reservas,mas', '🔧 mecánico: pestañas Hoy/Agenda/Reservas (+ Más con su cuenta) (' + v.tabs + ')');
    ok(!v.caja && !v.cajaHoy, 'mecánico sin 💵 Caja (ni en Más ni en Hoy)');
    await p.goto(t.base + '/taller/#clientes'); await p.waitForTimeout(2500);
    ok(await p.evaluate(() => !document.querySelector('#v-clientes').classList.contains('active') || document.querySelector('#v-clientes').hidden), '#clientes escrito a mano no abre Clientes');
    await t.foto('g176_mecanico');

    // 👑 Dueño: ve el puesto y lo cambia
    await p.evaluate(() => localStorage.clear()); await p.context().clearCookies();
    await entrar('taller@x.cl');
    await p.goto(t.base + '/taller/#mas/equipo'); await p.waitForTimeout(3000); await t.sinModales();
    const sel = p.locator('select[data-pu="' + mec + '"]');
    ok(await sel.count() === 1 && (await sel.inputValue()) === 'mecanico', '👥 Equipo muestra el puesto de Mario (🔧 Mecánico)');
    ok(await p.locator('#qP').count() === 1, 'al crear una persona se elige el puesto');
    await t.foto('g176_equipo');
    await sel.selectOption('recepcion'); await p.waitForTimeout(2000);
    ok((await su('select puesto from public.perfiles where id = $1', [mec]))[0].puesto === 'recepcion', 'el dueño lo pasa a 🧾 Recepción desde la pantalla');
    ok(!(await err('mec@x.cl', 'public.taller_clientes()')), 'como recepción, Mario vuelve a ver clientes');
  } catch (e) { console.log('✗ ERROR', e.message); f++; }
  await t.cerrar();
  console.log(f ? '❌ ' + f + ' fallas' : '✅ todo bien'); process.exit(f ? 1 : 0);
})();
