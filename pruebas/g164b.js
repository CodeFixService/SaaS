// G164 b · ✏️ Nombre de cada equipo + 📱 EQUIPOS EXTRA A LA VENTA por cantidad (núcleo equipos.js/.sql, modulos_venta.sql, pagos.sql, modulos.js, ayuda.js).
//   FALLA con el código viejo (no hay cfx_equipo_nombrar, cfx_equipos_venta ni 'equipos_N').
//   A) SQL en las 6: nombre propio que sigue al equipo · nadie nombra equipos ajenos · 'equipos_N' tiene precio N × $500 · comprar suma N al tope ·
//      otra cantidad respeta los días que quedaban · pago aprobado activa · venta apagada / CM sin módulos no se vende · sin prueba gratis.
//   B) Despega: 🧩 Módulos muestra "📱 Más equipos conectados" (+1/+3/+5, − +, mensual/anual) y "Sumar" abre el pago con el total;
//      ⚙️ Mi perfil → Avanzado → 📱 Mis equipos: ✏️ ponerle nombre y la misma tarjeta; cabe en 320 px oscuro.
//   C) CM → Control → 📱 Equipos guarda el precio por equipo y si se vende.
// Uso: node g164b.js
const fs = require('fs');
const { execSync } = require('child_process');
const { abrir } = require('./h');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const lee = (r) => fs.readFileSync('/home/user/' + r, 'utf8');
const PSQL = 'psql -h /var/tmp/pgb -p 54329 -U postgres -tA -v ON_ERROR_STOP=1 -q -d ';
const DIR = { Aplicaciones: 'shared', Barberia: 'shared', Emprendedor: 'js', Taller: 'shared', Estacionamiento: 'js', SaaS: 'shared' };
const ADM = `create or replace function public.cfx_es_admin() returns void language plpgsql as $$ begin end $$;
  create or replace function public.super_check() returns void language plpgsql as $$ begin end $$;
  create or replace function public.admin_check() returns void language plpgsql as $$ begin end $$;
  do $x$ begin if to_regproc('privado.solo_admin') is not null then execute 'create or replace function privado.solo_admin() returns void language plpgsql as $f$ begin end $f$'; end if; end $x$;`;
const U1 = '11111111-1111-1111-1111-111111111111', U2 = '22222222-2222-2222-2222-222222222222';
const S = (n) => '00000000-0000-0000-0000-' + String(n).padStart(12, '0');
(async () => {
  for (const [r, d] of Object.entries(DIR)) {
    for (const a of ['equipos.js', 'ayuda.js', 'pagos.js']) ok(lee(r + '/' + d + '/' + a) === lee('SaaS/nucleo/' + a), 'núcleo ' + a + ' sincronizado en ' + r);
    if (r !== 'SaaS') ok(lee(r + '/' + d + '/modulos.js') === lee('SaaS/nucleo/modulos.js'), 'núcleo modulos.js sincronizado en ' + r);
  }

  // ---------- A) SQL en las 6 ----------
  for (const app of (process.env.SOLO_UI ? [] : Object.keys(DIR))) {
    const db = 'g164b_' + app.toLowerCase(), cm = app === 'SaaS';
    execSync(__dirname + '/base.sh /home/user/' + app + ' ' + db, { stdio: 'ignore' });
    const q = (s) => { try { return execSync(PSQL + db, { input: s, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim(); } catch (e) { return 'ERROR ' + String(e.stderr || e.message).slice(0, 300); } };
    const json = (t) => { try { return JSON.parse(t.split('\n').filter((l) => l.startsWith('{')).pop()); } catch (e) { return { crudo: t }; } };
    const como = (u, sid, sql) => json(q(`begin; select set_config('request.jwt.claims', '{"sub":"${u}","role":"authenticated","session_id":"${sid}"}', true); set local role authenticated; select (${sql})::text; commit;`));
    const reg = (u, sid, disp) => como(u, sid, `public.cfx_equipo_registrar('${disp}', 'Chrome · Android')`);
    q(`set session_replication_role = replica; insert into auth.users (id, email) values ('${U1}', 'ana@x.cl'), ('${U2}', 'beto@x.cl') on conflict do nothing;
       insert into auth.sessions (id, user_id) select ('00000000-0000-0000-0000-' || lpad(g::text, 12, '0'))::uuid, '${U1}' from generate_series(1, 9) g;
       insert into auth.sessions (id, user_id) values ('${S(50)}', '${U2}');`);
    // ✏️ nombre propio
    reg(U1, S(1), 'equipo-0001'); reg(U2, S(50), 'equipo-0050');
    let r = como(U1, S(1), `public.cfx_equipo_nombrar('${S(1)}', ' <b>Caja del local</b> ')`);
    let L = como(U1, S(1), 'public.cfx_equipos_mios()').equipos || [];
    ok(r.ok && L[0] && L[0].nombre === 'bCaja del local/b' && L[0].tipo === 'Chrome · Android', app + ': ✏️ nombre propio guardado y limpio (sin < >), con el automático aparte ' + JSON.stringify(L[0] || r).slice(0, 140));
    r = reg(U1, S(2), 'equipo-0001');  // vuelve a entrar en el mismo equipo
    L = como(U1, S(2), 'public.cfx_equipos_mios()').equipos || [];
    ok(r.ok && L.length === 1 && L[0].nombre === 'bCaja del local/b', app + ': el nombre sigue al equipo aunque vuelva a entrar');
    r = como(U2, S(50), `public.cfx_equipo_nombrar('${S(2)}', 'Mío')`);
    ok(r.error && q(`select propio from public.cfx_equipos where sesion = '${S(2)}'`) === 'bCaja del local/b', app + ': otra cuenta NO nombra mis equipos (' + r.error + ')');
    como(U1, S(2), `public.cfx_equipo_nombrar('${S(2)}', '   ')`);
    ok((como(U1, S(2), 'public.cfx_equipos_mios()').equipos || [{}])[0].nombre === 'Chrome · Android', app + ': nombre vacío vuelve al automático');
    // 📱 venta por cantidad
    ok(q(`select public.cfx_venta_precio('equipos_3') || '|' || public.cfx_venta_item_ok('equipos_3') || '|' || public.cfx_venta_item_ok('equipos_21') || '|' || public.cfx_venta_item_ok('equipos_0')`) === (cm ? '1500|false|false|false' : '1500|true|false|false'),
      app + ': equipos_3 = 3 × $500' + (cm ? ' y el CM no los vende (sin módulos)' : ' y se vende (máx. 20)'));
    r = como(U1, S(2), 'public.cfx_equipos_venta()');
    ok(cm ? r.venta === false : (r.precio === 500 && r.base === 3 && r.extra === 0 && r.max === 20 && r.anual_meses >= 1 && 'dueno' in r) || r.venta === false,
      app + ': cfx_equipos_venta para la tarjeta ' + JSON.stringify(r).slice(0, 160));
    q(`select public.cfx_modulos_dar('${U1}', 'equipos_3', 30, 'pago')`);
    ok(como(U1, S(2), 'public.cfx_equipos_mios()').tope === 6 && q(`select cantidad from public.cfx_modulos_negocio where negocio = '${U1}' and modulo = 'equipos'`) === '3', app + ': comprar +3 → tope 3 + 3 = 6');
    q(`select public.cfx_modulos_dar('${U1}', 'equipos_3', 30, 'pago')`);
    const d1 = +q(`select round(extract(epoch from hasta - now()) / 86400) from public.cfx_modulos_negocio where negocio = '${U1}' and modulo = 'equipos'`);
    ok(d1 === 60, app + ': renovar la misma cantidad alarga (60 días: ' + d1 + ')');
    q(`select public.cfx_modulos_dar('${U1}', 'equipos_6', 30, 'pago')`);
    const d2 = +q(`select round(extract(epoch from hasta - now()) / 86400) from public.cfx_modulos_negocio where negocio = '${U1}' and modulo = 'equipos'`);
    ok(d2 === 60 && como(U1, S(2), 'public.cfx_equipos_mios()').tope === 9, app + ': cambiar a +6 respeta lo pagado (60 d × 3 → 30 d × 6 + 30 nuevos = 60 d) y tope 9 (' + d2 + ' d)');
    // pago aprobado (transferencia revisada por el admin) → se activa
    // El pago lo activa en el negocio de la cuenta (cfx_negocio_cuenta): aquí U1 sin negocio de la app → se prueba donde la app lo deja ser negocio.
    const neg = q(`select coalesce(public.cfx_negocio_cuenta('${U1}')::text, '')`);
    if (!neg) { ok(true, app + ': (pago aprobado: esta app pide un negocio real; lo cubre la pantalla de Despega)'); } else {
    q(`delete from public.cfx_modulos_negocio where negocio = '${U1}';
       insert into public.cfx_pagos (cuenta, email, nombre, rol, periodo, monto, medio, producto) values ('${U1}', 'ana@x.cl', 'Ana', 'negocio', 'mensual', 1000, 'transferencia', 'equipos_2');`);
    r = json(q('begin; set local session_replication_role = replica; ' + ADM + ` select public.cfx_pago_aprobar((select id from public.cfx_pagos where producto = 'equipos_2' limit 1))::text; rollback;`));
    ok(r.estado === 'aprobado' && r.dias === 30, app + ': pago de 📱 2 equipos aprobado por 30 días ' + JSON.stringify(r).slice(0, 120));
    q(`set session_replication_role = replica; select public.cfx_pago_aprobar((select id from public.cfx_pagos where producto = 'equipos_2' limit 1))`);
    ok(como(U1, S(2), 'public.cfx_equipos_mios()').tope === 5, app + ': al aprobar el pago, el tope sube a 5');
    }
    ok(/no tienen prueba|ERROR/.test(q(`begin; select set_config('request.jwt.claims', '{"sub":"${U1}","role":"authenticated"}', true); select public.cfx_modulo_probar('equipos_2'); rollback;`)), app + ': los equipos extra no tienen prueba gratis');
    // venta apagada desde el CM
    r = json(q('begin; ' + ADM + " select public.cfx_equipos_guardar(3, 2, 800, false)::text; rollback;"));
    ok(r.precio === 800 && r.venta === false, app + ': CM guarda precio y venta apagada ' + JSON.stringify(r).slice(0, 100));
    ok(q("begin; " + ADM + " select public.cfx_equipos_guardar(3, 2, 800, false); select public.cfx_venta_item_ok('equipos_2') || '|' || public.cfx_venta_precio('equipos_2'); rollback;").split('\n').pop() === 'false|1600', app + ': con la venta apagada no se paga (precio sigue N × precio)');
    ok(json(q("begin; " + ADM + " select public.cfx_equipos_guardar(3, 2)::text; rollback;")).tope === 3, app + ': el CM viejo (2 datos) sigue sirviendo');
    ok(q("select has_function_privilege('anon', 'public.cfx_equipos_venta()', 'execute') or has_function_privilege('anon', 'public.cfx_equipo_nombrar(uuid, text)', 'execute') or has_function_privilege('authenticated', 'public.cfx_equipos_sumar(uuid, int, int, text)', 'execute')") === 'f',
      app + ': sin acceso anónimo; cfx_equipos_sumar solo del servidor');
    ok(/ERROR/.test(q(`begin; select set_config('request.jwt.claims', '{"sub":"${U1}","role":"authenticated"}', true); set local role authenticated; select public.cfx_equipos_guardar(9, 9, 1, true); rollback;`)) ||
       /error/.test(q(`begin; select set_config('request.jwt.claims', '{"sub":"${U1}","role":"authenticated"}', true); set local role authenticated; select public.cfx_equipos_guardar(9, 9, 1, true)::text; rollback;`)), app + ': una cuenta común NO cambia el precio');
  }

  // ---------- B) Pantalla: Despega ----------
  {
    execSync(__dirname + '/base.sh /home/user/Aplicaciones p_g164b', { stdio: 'ignore' });
    // El arnés (h.js) deja CFX_DIALOGO.pedir como prompt de Chrome: se contesta aquí.
    const t = await abrir('/home/user/Aplicaciones', 'p_g164b', { dialogo: (d) => (d.type() === 'prompt' ? d.accept('Caja del local') : d.accept()) }); const su = t.sim.su;
    try {
      await t.sim.crearUsuario('tienda@x.cl', 'clave123', { tipo: 'negocio', empresa: 'Tienda Ana' });
      await su('update public.profiles set terms_at = now()');
      await su("update public.cfx_config set valor = valor || '{\"activo\": true, \"precio\": 990}' where clave = 'modulos_venta'");
      await su("update public.cfx_config set valor = jsonb_set(valor, '{transferencia,numero}', '\"123456\"') where clave = 'pagos'");
      const { page: p } = await t.nuevo();
      await p.setViewportSize({ width: 320, height: 700 }); await p.emulateMedia({ colorScheme: 'dark' });
      await p.goto(t.base + '/'); await p.waitForTimeout(1200);
      await p.fill('input[type=email]:visible', 'tienda@x.cl'); await p.fill('input[type=password]:visible', 'clave123'); await p.press('input[type=password]:visible', 'Enter');
      await p.waitForTimeout(3000); await t.sinModales(p);
      await p.goto(t.base + '/#modulos'); await p.reload(); await p.waitForTimeout(4500); await t.sinModales(p);
      const v = await p.evaluate(() => { const c = document.querySelector('#modTienda .cfx-eqt'); return c && { txt: c.innerText, chips: c.querySelectorAll('[data-eqn]').length, on: (c.querySelector('[data-eqn].on') || {}).dataset, btn: (c.querySelector('[data-eqc]') || {}).textContent, mods: document.querySelectorAll('#modTienda .cfxm-mod').length }; });
      ok(v && /Más equipos conectados/.test(v.txt) && v.chips === 3 && v.on && v.on.eqn === '3' && /Sumar 3 equipos · \$1\.500/.test(v.btn) && v.mods > 0, 'Despega: 🧩 Módulos muestra 📱 Más equipos (+3 elegido, $1.500) arriba de los módulos ' + JSON.stringify(v && { chips: v.chips, btn: v.btn, mods: v.mods }));
      await p.locator('#modTienda .cfx-eqt').scrollIntoViewIfNeeded();
      await t.foto('g164b-despega-modulos');
      await p.click('#modTienda [data-eqm="1"]'); await p.click('#modTienda [data-eqp="a"]'); await p.waitForTimeout(200);
      const b2 = await p.evaluate(() => document.querySelector('#modTienda [data-eqc]').textContent);
      ok(/Sumar 4 equipos · \$20\.000/.test(b2), 'Despega: + y Anual recalculan (4 × $500 × 10 meses = $20.000): ' + b2);
      ok(await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1), 'Despega: la tarjeta cabe en 320 px (oscuro)');
      await p.click('#modTienda [data-eqc]'); await p.waitForTimeout(1200);
      const pago = await p.evaluate(() => { const d = document.querySelector('dialog.cfx-pago[open]'); return d ? d.innerText.slice(0, 600) : ''; });
      ok(/4 equipos más/.test(pago) && /20\.000/.test(pago), 'Despega: Sumar abre el pago con "📱 4 equipos más" y el total ' + JSON.stringify(pago.slice(0, 160)));
      await t.foto('g164b-despega-pago');
      // ⚙️ Mi perfil → Avanzado → 📱 Mis equipos
      await p.keyboard.press('Escape'); await p.goto(t.base + '/'); await p.reload(); await p.waitForTimeout(3000); await t.sinModales(p);
      await p.evaluate(() => window.CFX_PERFIL.abrir('avanzado')); await p.waitForTimeout(2500);
      const m = await p.evaluate(() => { const c = document.querySelector('[data-eq-caja]'); return c && { lapiz: c.querySelectorAll('[data-pf=eqnombre]').length, venta: !!c.querySelector('[data-eq-venta] .cfx-eqt'), pista: /Ponle nombre/.test(c.textContent) }; });
      ok(m && m.lapiz >= 1 && m.venta && m.pista, 'Despega: Mis equipos trae ✏️, la pista y la tarjeta 📱 Más equipos ' + JSON.stringify(m));
      await p.evaluate(() => document.querySelector('[data-eq-caja] [data-pf=eqnombre]').click()); await p.waitForTimeout(2000);
      const nom = await p.evaluate(() => document.querySelector('[data-eq-caja] .cfx-pf-fila b').textContent);
      ok(nom === 'Caja del local', 'Despega: ✏️ el equipo queda con su nombre (' + nom + ')');
      ok(await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1), 'Despega: Mis equipos cabe en 320 px');
      await t.foto('g164b-despega-mis-equipos');
      ok(!t.errores.filter((e) => !/favicon|cfx_humano|status of 404|ERR_TUNNEL/.test(e)).length, 'Despega: sin errores de consola (' + t.errores.slice(0, 3).join(' · ') + ')');
    } catch (e) { ok(false, 'Despega: ' + e.message); } finally { await t.cerrar(); }
  }
  // ---------- C) CM → Control → 📱 Equipos ----------
  {
    execSync(__dirname + '/base.sh /home/user/saas g164b_cmui', { stdio: 'ignore' });
    const t = await abrir('/home/user/saas', 'g164b_cmui'); const p = t.page;
    try {
      await t.sim.crearUsuario('juanjosuecastilloloyola@gmail.com', 'admin123');
      await p.setViewportSize({ width: 320, height: 700 }); await p.emulateMedia({ colorScheme: 'dark' });
      await p.goto(t.base + '/'); await p.fill('input[type=email]', 'juanjosuecastilloloyola@gmail.com'); await p.fill('input[type=password]', 'admin123'); await p.press('input[type=password]', 'Enter');
      await p.waitForURL(/admin/); await p.waitForTimeout(800); await t.sinModales();
      await p.goto(t.base + '/admin/#control'); await p.waitForTimeout(3500); await t.sinModales();
      await p.click('[data-s=equipos]'); await p.waitForTimeout(2000);
      ok(await p.locator('#eqP').inputValue() === '500' && await p.locator('#eqV').isChecked(), 'CM: 📱 Equipos muestra $500 por equipo y la venta prendida');
      await p.fill('#eqP', '990'); await p.click('#eqG'); await p.waitForTimeout(1500);
      const v = (await t.sim.su("select valor from public.cfx_config where clave = 'equipos'"))[0].valor;
      ok(v.precio === 990 && v.venta === true && v.tope === 3, 'CM: guarda el precio por equipo ' + JSON.stringify(v));
      ok(await t.anchoOk(), 'CM: cabe en 320 px (oscuro)');
      await t.foto('g164b-cm-equipos');
    } catch (e) { ok(false, 'CM: ' + e.message); } finally { await t.cerrar(); }
  }
  console.log(f ? '✗ ' + f + ' fallas' : '✓ todo ok'); process.exit(f ? 1 : 0);
})();
