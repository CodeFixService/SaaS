// G198 e · CADENA parte 5: 💵 Caja universal (Billetera #20: "después de cerrar no deja abrir, queda siempre en Cerrar caja").
// Núcleo: sql/caja.sql (cfx_caja_turnos + cfx_caja_estado/abrir/cerrar/reabrir) + cierre.js (CFX_CIERRE). Apps: Billetera, Despega, BiciTaller, Estaciona, Barbería.
// FALLA con lo viejo (no hay cfx_caja_*, ni CFX_CIERRE, ni 🔓 Abrir caja). Uso: node g198e.js
const fs = require('fs');
const { abrir } = require('./h'); const { APPS, entrar, execSync } = require('./apps6');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const comoDe = (su) => async (email, expr, args) => (await su("select " + expr + " as r from (select set_config('request.jwt.claim.sub', (select id::text from auth.users where email = $1), true)) x", [email].concat(args || [])))[0].r;
(async () => {
  // ---------- estático: el módulo vive en el núcleo y llega a las 5 apps ----------
  const H = '/home/user/';
  ok(fs.existsSync(H + 'SaaS/nucleo/cierre.js') && /window\.CFX_CIERRE = \{ montar \}/.test(fs.readFileSync(H + 'SaaS/nucleo/cierre.js', 'utf8')), 'núcleo: cierre.js (CFX_CIERRE) existe');
  ok(/'caja\.sql'/.test(fs.readFileSync(H + 'SaaS/nucleo/sincronizar.py', 'utf8')), 'núcleo: sql/caja.sql va en el SQL común de las 6');
  for (const [r, d] of [['Emprendedor', 'js'], ['Aplicaciones', 'shared'], ['Taller', 'shared'], ['Estacionamiento', 'js'], ['Barberia', 'shared']]) {
    ok(fs.existsSync(H + r + '/' + d + '/cierre.js') && fs.readFileSync(H + r + '/sw.js', 'utf8').includes("'" + d + "/cierre.js'"), r + ': cierre.js copiado y en el sw.js (sin internet)');
  }
  ok(/CFX_CIERRE\.montar/.test(fs.readFileSync(H + 'Aplicaciones/apps/caja/app.js', 'utf8')), 'Despega: Caja → Reporte → 💵 abrir y cerrar (efectivo de las ventas del teléfono)');
  ok(/CFX_CIERRE\.montar/.test(fs.readFileSync(H + 'Taller/taller/taller.js', 'utf8')), 'BiciTaller: Más → 💵 Caja → abrir y cerrar');
  ok(/CFX_CIERRE\.montar/.test(fs.readFileSync(H + 'Estacionamiento/js/app.js', 'utf8')), 'Estaciona: Más → 💵 Caja: abrir y cerrar');
  ok(/CFX_CIERRE\.montar/.test(fs.readFileSync(H + 'Barberia/equipo/equipo.js', 'utf8')), 'Barbería: 💵 Caja (dueño) → abrir y cerrar');

  // ---------- Billetera: SQL (lo de antes se migra, abrir → cerrar → abrir otra vez) + pantalla ----------
  {
    const [repo, db, prep] = APPS.billetera;
    execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
    const t = await abrir(repo, db); const p = t.page, su = t.sim.su, como = comoDe(su);
    try {
      const [url, email] = await prep(t);
      await su("update public.cfx_modulos_registro set prendido = true where clave = 'cierre_caja'");
      await su("update public.negocios set plan = 'pro', plan_hasta = now() + interval '30 days' where id = (select negocio from public.miembros where usuario = (select id from auth.users where email = $1))", [email]).catch(() => {});
      const n = (await su("select negocio from public.miembros where usuario = (select id from auth.users where email = $1)", [email]))[0].negocio;
      // cierre de AYER hecho con la versión vieja (por día) → aparece en la caja nueva (nada se pierde)
      await su("insert into public.cierres_caja (negocio, dia, inicial, esperado, contado, diferencia, nota, creado) values ($1, (now() at time zone 'America/Santiago')::date - 1, 1000, 6000, 6000, 0, 'de antes', now() - interval '1 day')", [n]);
      const leg = await su("select count(*)::int c from public.cfx_caja_turnos where negocio = $1 and legado like 'cierre:%'", [n]).catch(() => [{ c: 0 }]);
      ok(leg[0].c === 1, 'Billetera: el cierre por día de antes se copia a la caja nueva (historial)');
      let e = await como(email, 'public.cfx_caja_estado()').catch((x) => ({ error: x.message }));
      ok(e && e.puede === true && e.abierta === null && e.historial && e.historial.length === 1 && e.sugerido === 6000, 'Billetera: caja cerrada, sugiere partir con lo que quedó ($6.000) y muestra el cierre de antes');
      // venta en efectivo ANTES de abrir (olvidó abrir): igual cuenta (desde las 00:00 de hoy)
      await como(email, "public.registrar_caja(gen_random_uuid(), 'ingreso', 5000, 'Ventas', 'pan', 'efectivo', now(), true)").catch((x) => ok(false, 'registrar_caja: ' + x.message));
      await como(email, "public.registrar_caja(gen_random_uuid(), 'ingreso', 2000, 'Ventas', 'pan', 'transferencia', now(), true)").catch(() => {});
      let a = await como(email, 'public.cfx_caja_abrir(10000)').catch((x) => ({ ok: false, error: x.message }));
      ok(a.ok === true && a.turno && a.turno.inicial === 10000, '🔓 Abrir caja con $10.000');
      a = await como(email, 'public.cfx_caja_abrir(500)').catch((x) => ({ ok: false }));
      ok(a.ok === true && a.ya === true && a.turno.inicial === 10000, 'no se abren dos cajas (la segunda devuelve la abierta)');
      e = await como(email, 'public.cfx_caja_estado()');
      ok(e.abierta && e.abierta.esperado === 15000 && e.abierta.mov.ventas === 5000 && e.abierta.mov.otros === 2000 && e.auto === true,
        'abierta: debería haber $15.000 (10.000 + 5.000 en efectivo; la transferencia va aparte) — calculado en la base');
      let c = await como(email, 'public.cfx_caja_cerrar(14000, 4000, $2)', ['faltó cambio']).catch((x) => ({ ok: false, error: x.message }));
      ok(c.ok === true && c.turno.diferencia === -1000 && c.turno.esperado === 15000, '🔒 Cerrar contando $14.000 → faltan $1.000');
      e = await como(email, 'public.cfx_caja_estado()');
      ok(e.abierta === null && e.ultima && e.ultima.diferencia === -1000 && e.sugerido === 10000, 'después de cerrar: queda CERRADA (no "Cerrar caja" otra vez) y sugiere partir con $10.000');
      c = await como(email, 'public.cfx_caja_cerrar(1)').catch((x) => ({ ok: false }));
      ok(c.ok === false, 'cerrar una caja ya cerrada → lo dice (no duplica)');
      const cv = await como(email, "public.cierre_ver((now() at time zone 'America/Santiago')::date)").catch((x) => ({ error: x.message }));
      ok(cv.cierre && cv.cierre.contado === 14000 && cv.historial.length === 2, 'Reportes de Billetera: el día queda 🔒 con el cierre nuevo (y el de ayer en el historial)');
      // ---------- pantalla (#cierre) a 320 px: cerrar → aparece 🔓 Abrir caja → abrir ----------
      await p.setViewportSize({ width: 320, height: 700 });
      await entrar(p, t.base, url, email, 'clave123'); await p.waitForTimeout(2500); await t.sinModales(p);
      await p.evaluate(() => { location.hash = '#cierre'; }); await p.waitForTimeout(2500);
      ok(await p.locator('[data-cj="cerrada"] >> visible=true').count() === 1 && await p.locator('[data-cj="abrir"] >> visible=true').count() === 1, 'pantalla: caja cerrada con botón 🔓 Abrir caja');
      await t.foto('g198e-cerrada');
      await p.fill('#cjIni', '3000'); await p.locator('[data-cj="abrir"]').click(); await p.waitForTimeout(2500);
      ok(await p.locator('[data-cj="abierta"] >> visible=true').count() === 1 && await p.locator('[data-cj="cerrar"] >> visible=true').count() === 1, 'tocar 🔓 Abrir → caja abierta con 🔒 Cerrar caja');
      await p.fill('#cjCont', '3000'); await p.waitForTimeout(300);
      ok(/cuadra/i.test(await p.locator('#cjDif').innerText()), 'al contar $3.000 dice "Cuadra perfecto" al tiro');
      await t.foto('g198e-abierta');
      await p.locator('[data-cj="cerrar"]').click(); await p.waitForTimeout(2500);
      ok(await p.locator('[data-cj="abrir"] >> visible=true').count() === 1, '#20 después de 🔒 Cerrar caja vuelve 🔓 Abrir caja (antes quedaba siempre en "Cerrar caja")');
      ok(await p.locator('[data-cj="reabrir"] >> visible=true').count() === 1, '↩️ "Me equivoqué: reabrir la última" disponible');
      const ancho = await p.evaluate(() => document.documentElement.scrollWidth);
      ok(ancho <= 320, '320 px sin barra de lado (' + ancho + ')');
      await p.emulateMedia({ colorScheme: 'dark' }); await p.waitForTimeout(300); await t.foto('g198e-oscuro');
    } finally { await t.cerrar(); }
  }

  // ---------- BiciTaller: el gancho suma la Caja del taller; el módulo llega APAGADO (G195) ----------
  {
    const [repo, db, prep] = APPS.bicitaller;
    execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
    const t = await abrir(repo, db); const su = t.sim.su, como = comoDe(su);
    try {
      const [, email] = await prep(t);
      const tid = (await su("select taller_id from public.perfiles where id = (select id from auth.users where email = $1)", [email]))[0].taller_id;
      // base que ya existía (registro migrado): la ficha nueva entra como en producción
      await su("delete from public.cfx_modulos_registro where clave = 'cierre_caja'");
      await su("select public.cfx_modulos_fichas(array['cierre_caja'])");
      const reg = await su("select prendido from public.cfx_modulos_registro where clave = 'cierre_caja'");
      ok(reg.length === 1 && reg[0].prendido === false, 'BiciTaller: ficha 💵 Caja en el registro G195, llega APAGADA');
      let e = await como(email, 'public.cfx_caja_estado()').catch((x) => ({ error: x.message }));
      ok(e.puede === false, 'apagado → la pantalla ofrece el módulo (no abre caja)');
      await su("update public.cfx_modulos_registro set prendido = true where clave = 'cierre_caja'");
      await su("insert into public.caja (taller_id, fecha, medio, total, nombre) values ($1, current_date, 'efectivo', 8000, 'Cámara'), ($1, current_date, 'tarjeta', 3000, 'Luz')", [tid]);
      await como(email, 'public.cfx_caja_abrir(2000)');
      e = await como(email, 'public.cfx_caja_estado()');
      ok(e.abierta && e.abierta.esperado === 10000 && e.abierta.mov.otros === 3000, 'BiciTaller: debería haber $10.000 (2.000 + 8.000 en efectivo; tarjeta aparte)');
      const c = await como(email, 'public.cfx_caja_cerrar(10000)');
      ok(c.ok && c.turno.diferencia === 0, 'BiciTaller: cierra cuadrando');
    } finally { await t.cerrar(); }
  }

  // ---------- Despega: sin gancho, el efectivo lo da la Caja del teléfono ----------
  {
    const [repo, db, prep] = APPS.despega;
    execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
    const t = await abrir(repo, db); const su = t.sim.su, como = comoDe(su);
    try {
      const [, email] = await prep(t);
      await su("update public.cfx_modulos_registro set prendido = true where clave = 'cierre_caja'");
      await como(email, 'public.cfx_caja_abrir(0)');
      const c = await como(email, "public.cfx_caja_cerrar(2900, 0, '', $2::jsonb)", [JSON.stringify({ fuente: 'app', ventas: 3000, otros: 1000 })]).catch((x) => ({ error: x.message }));
      ok(c.ok && c.turno.esperado === 3000 && c.turno.diferencia === -100 && c.turno.mov.fuente === 'app', 'Despega: cierra con el efectivo de las ventas del teléfono (faltan $100)');
    } finally { await t.cerrar(); }
  }
  console.log(f ? '\n✗ ' + f + ' fallas' : '\n✓ todo OK'); process.exit(f ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
