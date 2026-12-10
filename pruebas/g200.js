// G200 · ⚡ Optimizar (núcleo optimizar.sql): ver antes de borrar, borrar avisos (versión / comprobantes / todos), registros, compactar fotos
// viejas dentro de la base, borrar una cuenta y vaciar la app. 🛡️ El admin (quien llama) y los socios son INMUNES; una cuenta normal y un socio no pueden.
// FALLA con el código viejo (no existen cfx_opt_*). Uso: node g200.js [SaaS Aplicaciones …]
const { execSync } = require('child_process');
const PSQL = 'psql -h /var/tmp/pgb -p 54329 -U postgres -tA -v ON_ERROR_STOP=1 -q -d ';
let fallas = 0;
const ok = (c, m) => { if (!c) { fallas++; console.log('✗ ' + m); } else console.log('✓ ' + m); };
const ADM = '11111111-1111-4111-8111-111111111111', SOC = '22222222-2222-4222-8222-222222222222',
  U1 = '33333333-3333-4333-8333-333333333333', U2 = '44444444-4444-4444-8444-444444444444';
// Sin sesión real: el chequeo de admin de cada app queda abierto para quien la prueba "como admin" (igual que g131b.js).
const ADMIN = `create or replace function public.cfx_es_admin() returns void language plpgsql as $$ begin end $$;
  create or replace function public.super_check() returns void language plpgsql as $$ begin end $$;
  create or replace function public.admin_check() returns void language plpgsql as $$ begin end $$;
  do $x$ begin if to_regproc('privado.solo_admin') is not null then execute 'create or replace function privado.solo_admin() returns void language plpgsql as $f$ begin end $f$'; end if; end $x$;`;
const COMO = (sub) => `set local role authenticated; select set_config('request.jwt.claim.sub', '${sub}', true);`;
const pedidas = process.argv.slice(2);
for (const app of ['SaaS', 'Aplicaciones', 'Barberia', 'Emprendedor', 'Taller', 'Estacionamiento']) {
  if (pedidas.length && !pedidas.includes(app)) continue;
  const db = 'g200_' + app.toLowerCase();
  execSync(__dirname + '/base.sh /home/user/' + app + ' ' + db, { stdio: 'ignore' });
  const q = (s) => { try { return execSync(PSQL + db, { input: s, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim().split('\n').filter((l) => l && !/^(SET|BEGIN|ROLLBACK|COMMIT|CREATE|DO)$/.test(l)).pop() || ''; } catch (e) { return 'ERROR ' + String(e.stderr || e.message).split('\n')[0]; } };
  const como = (u, s, admin = true) => q(`begin; ${admin ? ADMIN : ''} ${COMO(u)} ${s}; commit;`);
  const avisos = () => q(`select sum(n) from (select (xpath('/row/c/text()', query_to_xml('select count(*) c from ' || tabla, false, true, '')))[1]::text::int n from public.cfx_opt_avisos_tablas()) k`);
  const J = (t) => { try { return JSON.parse(t); } catch (x) { return {}; } };
  // ---------- datos: admin, socio y 2 cuentas; avisos de versión, de comprobante y otros; registros; fotos viejas y nuevas ----------
  q(`set session_replication_role = replica;
     insert into auth.users (id, email) values ('${ADM}', 'admin-g200@x.cl'), ('${SOC}', 'socio-g200@x.cl'), ('${U1}', 'u1-g200@x.cl'), ('${U2}', 'u2-g200@x.cl') on conflict do nothing;
     insert into public.cfx_socios (email) values ('socio-g200@x.cl') on conflict do nothing;
     select public.cfx_avisar(u, '🔄 Nueva versión', 'v9.9. Se actualiza sola al abrirla.') from unnest(array['${U1}', '${U2}']::uuid[]) u;
     select public.cfx_avisar('${U1}', '❌ Tu comprobante fue rechazado', 'Revisa el comprobante e inténtalo de nuevo.');
     select public.cfx_avisar('${U2}', '📦 Tu pedido va en camino', 'Llega mañana');
     insert into public.cfx_registro (quien, accion, detalle) values ('x', 'prueba', 'g200'), ('x', 'prueba', 'g200 vieja');
     create table public.z_g200 (id int primary key, user_id uuid, creado timestamptz not null, foto text, foto2 text not null default '', fotos jsonb, extra json);
     insert into public.z_g200 values
       (1, '${U1}', now() - interval '400 days', 'data:image/png;base64,AAAA', 'data:image/jpeg;base64,BBBB', '["data:image/png;base64,CCCC", "https://x.cl/a.webp"]', '{"a": "data:image/png;base64,DDDD", "b": 1}'),
       (2, '${U2}', now(), 'data:image/png;base64,EEEE', '', '["data:image/png;base64,FFFF"]', null),
       (3, '${ADM}', now() - interval '400 days', 'texto', '', '[]', null);
     set session_replication_role = origin;`);
  const totalAvisos = +avisos();
  ok(totalAvisos === 4, app + ': datos de prueba listos (4 avisos) · ' + totalAvisos);
  // ---------- 🔒 permisos ----------
  ok(/^ERROR/.test(como(U1, `select public.cfx_opt_ver('avisos')`, false)), app + ': 🔒 una cuenta normal no puede ver ni optimizar');
  ok(/Solo el administrador/.test(como(SOC, `select public.cfx_opt_ver('avisos')`)), app + ': 🔒 un socio tampoco (solo el administrador)');
  ok(/^ERROR/.test(q(`begin; ${COMO(U1)} select public.cfx_opt_correr('vaciar', 0, '', true); rollback;`)), app + ': 🔒 el motor interno no se puede llamar desde la app');
  // ---------- 👀 vista previa: solo lee ----------
  const v = J(como(ADM, `select public.cfx_opt_ver('avisos_version')`));
  ok(v.filas === 2 && v.inmunes >= 2 && v.base > 0, app + ': 👀 ver avisos de versión = 2 (inmunes ' + v.inmunes + ')');
  ok(+avisos() === 4, app + ': 👀 ver no borra nada');
  // ---------- 🗑️ avisos ----------
  ok(J(como(ADM, `select public.cfx_opt_hacer('avisos_version')`)).filas === 2 && +avisos() === 2, app + ': 🔄 borra los 2 avisos de nueva versión y nada más');
  ok(J(como(ADM, `select public.cfx_opt_hacer('avisos_comprobantes')`)).filas === 1 && +avisos() === 1, app + ': 🧾 borra el aviso del comprobante; queda el del pedido');
  ok(J(como(ADM, `select public.cfx_opt_hacer('avisos', 30)`)).filas === 0 && +avisos() === 1, app + ': ⏳ "más de 30 días" respeta la fecha (el aviso es de hoy)');
  // ---------- 📜 registros ----------
  const rv = J(como(ADM, `select public.cfx_opt_ver('registros')`));
  ok(rv.filas >= 2 && Object.keys(rv.tablas || {}).some((t) => /cfx_registro/.test(t)), app + ': 📜 ver registros (' + rv.filas + ')');
  como(ADM, `select public.cfx_opt_hacer('registros')`);
  ok(q(`select count(*) from public.cfx_registro where accion = 'prueba'`) === '0' && q(`select count(*) from public.cfx_registro where accion = 'optimizar'`) === '1', app + ': 📜 borra los registros y deja 1 línea chiquita de lo que se hizo');
  // ---------- 🖼️ compactar fotos de más de 180 días ----------
  const fv = J(como(ADM, `select public.cfx_opt_ver('fotos', 180)`));
  ok(fv.filas === 1 && fv.bytes > 0, app + ': 🖼️ ver fotos viejas = 1 fila (la de hoy no) · ' + fv.bytes + ' bytes');
  const fh = J(como(ADM, `select public.cfx_opt_hacer('fotos', 180)`));
  ok(fh.filas === 1 && fh.quedan === 0, app + ': 🖼️ compacta 1 fila y no queda nada pendiente');
  const f1 = q(`select row(foto is null, foto2, fotos::text, extra::text)::text from public.z_g200 where id = 1`);
  ok(f1 === `(t,"","[""https://x.cl/a.webp""]","{""a"": null, ""b"": 1}")`, app + ': 🖼️ la fila vieja queda liviana: sin fotos, con el link y el resto de datos · ' + f1);
  ok(q(`select foto from public.z_g200 where id = 2`).startsWith('data:image') && q(`select foto from public.z_g200 where id = 3`) === 'texto', app + ': 🖼️ la fila nueva y los textos normales no se tocan');
  // ---------- 👤 borrar una cuenta ----------
  ok(/correo de la cuenta/.test(como(ADM, `select public.cfx_opt_hacer('usuario', 0, 'u1-g200@x.cl', 'otro')`)), app + ': 👤 sin escribir el correo no borra');
  ok(/inmune/.test(como(ADM, `select public.cfx_opt_ver('usuario', 0, 'admin-g200@x.cl')`)) && /inmune/.test(como(ADM, `select public.cfx_opt_hacer('usuario', 0, 'socio-g200@x.cl', 'socio-g200@x.cl')`)), app + ': 🛡️ el admin y el socio son inmunes');
  const uv = J(como(ADM, `select public.cfx_opt_ver('usuario', 0, 'u1-g200@x.cl')`));
  ok(uv.filas >= 1 && uv.cuentas === 1 && q(`select count(*) from auth.users where id = '${U1}'`) === '1', app + ': 👤 ver la cuenta muestra lo suyo sin borrar (' + uv.filas + ' filas)');
  como(ADM, `select public.cfx_opt_hacer('usuario', 0, 'U1-g200@x.cl', 'u1-g200@x.cl')`);
  ok(q(`select count(*) from auth.users where id = '${U1}'`) === '0' && q(`select count(*) from public.z_g200 where user_id = '${U1}'`) === '0', app + ': 👤 borra la cuenta y todo lo suyo');
  ok(q(`select count(*) from auth.users where id = '${U2}'`) === '1' && q(`select count(*) from public.z_g200`) === '2', app + ': 👤 las demás cuentas y sus datos quedan');
  // ---------- ☢️ vaciar la app ----------
  ok(/VACIAR/.test(como(ADM, `select public.cfx_opt_hacer('vaciar', 0, '', 'si')`)), app + ': ☢️ sin escribir VACIAR no borra');
  const vv = J(como(ADM, `select public.cfx_opt_ver('vaciar')`));
  if (app !== 'SaaS') ok(vv.cuentas === 1 && q(`select count(*) from auth.users`) === '3', app + ': ☢️ ver: 1 cuenta por borrar, nada borrado aún');
  else ok(/no se vac/.test(como(ADM, `select public.cfx_opt_ver('vaciar')`)), app + ': ☢️ el Centro de Mando ni siquiera ofrece vaciar');
  if (app === 'SaaS') {  // el Centro de Mando no se vacía (servidor); se deja igual por otro camino para seguir
    ok(/no se vac/.test(como(ADM, `select public.cfx_opt_hacer('vaciar', 0, '', 'vaciar')`)) && q(`select count(*) from auth.users`) === '3', app + ': ☢️ el Centro de Mando NO se vacía (lo bloquea el servidor)');
    como(ADM, `select public.cfx_opt_hacer('usuario', 0, 'u2-g200@x.cl', 'u2-g200@x.cl')`); como(ADM, `select public.cfx_opt_hacer('avisos')`); como(ADM, `select public.cfx_opt_hacer('vaciar', 0, '', 'x')`);
    q(`insert into public.cfx_opt_historial (que) values ('vaciar')`);
  } else como(ADM, `select public.cfx_opt_hacer('vaciar', 0, '', 'vaciar')`);
  ok(q(`select string_agg(email, ',' order by email) from auth.users`) === 'admin-g200@x.cl,socio-g200@x.cl', app + ': ☢️ quedan solo el admin y el socio');
  ok(q(`select string_agg(id::text, ',') from public.z_g200`) === '3' && +avisos() === 0, app + ': ☢️ los datos del admin quedan; los de las demás cuentas y los avisos se van');
  ok(q(`select count(*) from public.cfx_config where clave = 'optimizar'`) === '1', app + ': ☢️ la configuración queda');
  // ---------- 🗃️ historial chiquito ----------
  const h = J(como(ADM, `select public.cfx_opt_historial_ver(50)`));
  ok(Array.isArray(h) && h.length >= 6 && h.some((x) => x.que === 'usuario: u1-g200@x.cl') && h.some((x) => x.que === 'vaciar'), app + ': 🗃️ el historial guarda cada operación (' + h.length + ')');
  // ---------- 🌙 automático (a la hora elegida, 1 vez al día, nunca cuentas) ----------
  const hora = q(`select extract(hour from now() at time zone 'America/Santiago')::int`);
  q(`set session_replication_role = replica; select public.cfx_avisar('${ADM}', 'Viejo', 'x'); set session_replication_role = origin;
     do $d$ declare r record; begin for r in select * from public.cfx_opt_avisos_tablas() loop execute format('update %s set %I = now() - interval ''5 days''', r.tabla, r.fecha); end loop; end $d$;`);
  ok(J(como(ADM, `select public.cfx_opt_config_guardar('{"activo": true, "hora": ${(+hora + 1) % 24}, "avisos_dias": 1, "registros_dias": 0, "fotos_dias": 0}')`)).activo === true, app + ': 🌙 guarda la configuración');
  ok(q(`select public.cfx_opt_auto()`) === '0', app + ': 🌙 fuera de la hora elegida no hace nada');
  como(ADM, `select public.cfx_opt_config_guardar('{"activo": true, "hora": ${hora}, "avisos_dias": 1, "registros_dias": 0, "fotos_dias": 0}')`);
  ok(q(`select public.cfx_opt_auto()`) === '1' && +avisos() === 0, app + ': 🌙 a la hora elegida borra el aviso de más de 1 día');
  ok(q(`select public.cfx_opt_auto()`) === '0', app + ': 🌙 solo 1 vez al día');
  ok(q(`select count(*) from cron.job where jobname = 'cfx-optimizar'`) === '1' || /does not exist/.test(q(`select 1 from cron.job`)), app + ': 🌙 tarea programada cada hora');
  const p = J(como(ADM, `select public.cfx_opt_peso()`));
  ok(p.base > 0 && Array.isArray(p.tablas) && p.cuentas === 2 && p.inmunes === 2, app + ': 📏 peso de la app (base, tablas, cuentas 2, inmunes 2)');
}
console.log(fallas ? '❌ ' + fallas + ' fallas' : '✅ G200 OK');
process.exit(fallas ? 1 : 0);
