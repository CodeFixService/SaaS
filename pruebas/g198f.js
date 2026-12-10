// G198 f · CADENA parte 6: 🤝 CM #7 referidos en UN solo lugar + 🗺️ Estaciona #1 mapa rápido tipo Google Maps.
// FALLA con lo viejo (maplibre cargado al abrir la app, estilo positron, sin caché de teselas; días de referido en 2 lugares
// que no se hablan; BiciTaller con 2 invitaciones distintas). Uso: node g198f.js
const fs = require('fs');
const { abrir } = require('./h'); const { APPS, execSync } = require('./apps6');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const L = (p) => fs.readFileSync('/home/user/' + p, 'utf8');
(async () => {
  // ---------- 🗺️ Estaciona #1: mapa ----------
  const idx = L('Estacionamiento/index.html'), mapa = L('Estacionamiento/js/mapa.js'), sw = L('Estacionamiento/sw.js'), cfg = L('Estacionamiento/js/config.js');
  ok(!/<script src="vendor\/maplibre-gl\.js">/.test(idx), 'Estaciona: el motor del mapa (800 KB) ya no frena la apertura de la app');
  ok(/function cargarMotor\(\)/.test(mapa) && /Promise\.all\(\[cargarMotor\(\), estiloLimpio\(\)\]\)/.test(mapa), 'Estaciona: motor y estilo se piden juntos, solo al abrir un mapa');
  ok(/est:estilo2:/.test(mapa) && /localStorage\.setItem\(k/.test(mapa), 'Estaciona: el estilo queda guardado en el teléfono (abre al tiro la próxima vez)');
  ok(/styles\/liberty/.test(cfg) && /ESTILO_OSCURO/.test(cfg), 'Estaciona: colores tipo Google Maps (OpenFreeMap liberty, gratis) + versión oscura');
  ok(/'est-teselas'/.test(sw) && /openfreemap/.test(sw) && /> 1500/.test(sw), 'Estaciona: el service worker guarda las teselas (máx. 1500)');
  ok(/k !== 'est-teselas'/.test(L('Estacionamiento/js/app.js')), 'Estaciona: "Actualizar" no borra las teselas guardadas');
  ok(/preconnect" href="https:\/\/tiles\.openfreemap\.org"/.test(idx), 'Estaciona: conexión al mapa preparada desde el inicio');

  // ---------- 🤝 CM #7: referidos en un solo lugar ----------
  ok(!/\['dias_referido'/.test(L('SaaS/admin/panel-barberia.js')) && !/'dias_referido'/.test(L('SaaS/admin/panel-bicitaller.js')) && !/'dias_referido'/.test(L('SaaS/admin/panel-billetera.js')),
    'CM: los 🧭 Panel de Barbería, BiciTaller y Billetera ya no repiten "días por invitar"');
  ok(/propio/.test(L('SaaS/admin/control.js')) && /modulo_dias/.test(L('SaaS/admin/control.js')), 'CM: Control → 🎁 Referidos dice que es el único lugar y dónde están los días de módulo');
  ok(!/refDias/.test(L('Emprendedor/js/admin.js')) && !/\['dias_referido'/.test(L('Barberia/admin/admin.js')) && !/'dias_referido'/.test(L('Taller/admin/admin.js')), 'Apps: el panel de socios tampoco lo repite');
  ok(/window\.CFX_INVITAR/.test(L('SaaS/nucleo/ayuda.js')) && /window\.CFX_INVITAR = /.test(L('Taller/taller/taller.js')), 'BiciTaller: "Invita y gana" abre SU invitación (un solo código)');
  for (const [r, a] of [['Barberia', 'supabase/instalar.sql'], ['Emprendedor', 'supabase/instalar.sql'], ['Taller', 'supabase/schema.sql']]) ok(/function public\.cfx_ref_dias_app\(/.test(L(r + '/' + a)), r + ': gancho cfx_ref_dias_app');

  // SQL (base BiciTaller): guardar en Control → Referidos cambia el número que usa la invitación del taller, y se lee de vuelta.
  const [repo, db, prep] = APPS.bicitaller;
  execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
  const t = await abrir(repo, db); const su = t.sim.su;
  try {
    await prep(t);
    // Una cuenta admin aparte: se copia el perfil del taller (el registro libre exige link) y se marca admin.
    const adm = { id: (await su("select id from auth.users where email = 'taller@x.cl'"))[0].id };
    await su("update public.perfiles set rol = 'admin' where id = $1", [adm.id]);
    await su("update auth.users set email = public.admin_email(), email_confirmed_at = now() where id = $1", [adm.id]);  // is_admin() exige el correo admin
    const como = async (q, a) => { const c = await t.sim.pool.connect(); try { await c.query("select set_config('request.jwt.claim.sub', $1, false)", [adm.id]); return (await c.query('select ' + q + ' as r', a || [])).rows[0].r; } finally { await c.query("select set_config('request.jwt.claim.sub', '', false)"); c.release(); } };
    let err = '';
    try { await como('public.cfx_ref_config_guardar(12)'); } catch (e) { err = e.message; }
    ok(!err, 'BiciTaller: el admin guarda 12 días en Control → Referidos' + (err ? ' (' + err + ')' : ''));
    const cfgv = (await su("select public.cfg_int('dias_referido') v"))[0].v;
    ok(+cfgv === 12, 'BiciTaller: la invitación propia del taller usa esos 12 días (antes quedaba en 30) → ' + cfgv);
    await su("update public.config set valor = to_jsonb(20) where clave = 'dias_referido'");
    const lista = await como('public.cfx_ref_lista()').catch((e) => ({ error: e.message }));
    ok(lista && lista.config && +lista.config.dias_auto === 20 && lista.config.propio === true, 'BiciTaller: Control → Referidos muestra el número que manda (20) → ' + JSON.stringify(lista && lista.config));
  } finally { await t.cerrar(); }
  console.log(f ? '\n✗ ' + f + ' fallas' : '\n✓ todo OK'); process.exit(f ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
