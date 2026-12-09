// G197 🛠️ Carrusel de servidores del CM y tarea cfx-modulos. Uso: node g197.js   (FALLA con el código viejo)
// 1) cfx_servidor: con un historial de tareas enorme (cron.job_run_details nunca se limpiaba) ya no recorre todo: responde
//    rápido y trae la última ejecución de cada tarea (antes: "No respondió · canceling statement due to statement timeout").
// 2) cfx_modulos_avisar: un módulo de una cuenta BORRADA ya no hace caer la tarea (Billetera: notificaciones_usuario_fkey);
//    las demás cuentas sí reciben su aviso.
const { execSync } = require('child_process');
const PSQL = 'psql -h /var/tmp/pgb -p 54329 -U postgres -tA -v ON_ERROR_STOP=1 -q -d ';
let fallas = 0;
const ok = (c, m) => { if (!c) { fallas++; console.log('FALLA: ' + m); } else console.log('ok', m); };
const BORRADA = '6d5ce138-d4fd-44bd-8ffd-000000000001';
const LIBRE = `create or replace function public.cfx_es_admin() returns void language plpgsql as $$ begin end $$;
  create or replace function public.super_check() returns void language plpgsql as $$ begin end $$;
  create or replace function public.admin_check() returns void language plpgsql as $$ begin end $$;
  do $x$ begin if to_regproc('privado.solo_admin') is not null then execute 'create or replace function privado.solo_admin() returns void language plpgsql as $f$ begin end $f$'; end if; end $x$;`;
// pg_cron de mentira: 2 tareas de cada minuto con 2.000.000 ejecuciones, 1 diaria y 1 que nunca corrió.
const CRON = `create schema if not exists cron;
  create table if not exists cron.job (jobid bigserial primary key, jobname text unique, schedule text, command text, active boolean default true);
  create table if not exists cron.job_run_details (runid bigserial primary key, jobid bigint, status text, return_message text, start_time timestamptz, end_time timestamptz);
  create unique index if not exists job_run_details_runid on cron.job_run_details (runid);  -- como pg_cron real (runid es la llave)
  insert into cron.job (jobname, schedule) values ('cfx-mp', '* * * * *'), ('cfx-push', '* * * * *'), ('cfx-modulos', '17 13 * * *'), ('cfx-pausada', '0 3 * * *') on conflict (jobname) do nothing;
  insert into cron.job_run_details (jobid, status, return_message, end_time)
    select (select jobid from cron.job where jobname = case when i % 2 = 0 then 'cfx-mp' else 'cfx-push' end), 'succeeded', '1 row', now() - make_interval(secs => (2000000 - i) * 30)
    from generate_series(1, 2000000) i;
  insert into cron.job_run_details (jobid, status, return_message, end_time) select jobid, 'failed', 'ERROR viejo', now() - interval '5 hours' from cron.job where jobname = 'cfx-modulos';`;
for (const app of ['SaaS', 'Aplicaciones', 'Barberia', 'Emprendedor', 'Taller', 'Estacionamiento']) {
  const db = 'g197_' + app.toLowerCase();
  execSync(__dirname + '/base.sh /home/user/' + app + ' ' + db, { stdio: 'ignore' });
  const q = (s) => { try { return execSync(PSQL + db, { input: s, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim(); } catch (e) { return 'ERROR ' + String(e.stderr || '').split('\n')[0]; } };
  q(CRON);
  // 1) Con un límite de 300 ms (en Supabase son 8 s, pero allá hay millones de filas más y la base es más lenta) ya responde.
  const t0 = Date.now();
  const r = q(`begin; ${LIBRE} set local statement_timeout = '300ms'; select public.cfx_servidor()::text; rollback;`);
  ok(!/^ERROR/.test(r), app + ': cfx_servidor responde con historial enorme (' + (Date.now() - t0) + ' ms) ' + (/^ERROR/.test(r) ? r.slice(0, 120) : ''));
  ok(/"nombre": "cfx-mp"[^}]*"ok": true/.test(r) || /"ok": true[^}]*"nombre": "cfx-mp"/.test(r), app + ': trae la última ejecución de cfx-mp');
  ok(/ERROR viejo/.test(r), app + ': la tarea diaria también trae su última ejecución');
  // 2) Módulo por vencer de una cuenta que ya no existe.
  q(`insert into public.cfx_modulos_negocio (negocio, modulo, hasta, origen) values ('${BORRADA}', 'stock', now() + interval '2 days', 'pago') on conflict do nothing;`);
  const a = q(`select public.cfx_modulos_avisar();`);
  ok(!/^ERROR/.test(a), app + ': cfx_modulos_avisar no se cae con una cuenta borrada ' + (/^ERROR/.test(a) ? a.slice(0, 140) : ''));
  ok(q(`select count(*) from public.cfx_modulos_negocio where negocio = '${BORRADA}' and avisado is not null`) === '1', app + ': queda marcado (no reintenta cada día)');
  execSync(PSQL + 'postgres', { input: `drop database if exists ${db} with (force);`, stdio: 'ignore' });
}
console.log(fallas ? '✗ ' + fallas + ' fallas' : '✓ G197 OK');
process.exit(fallas ? 1 : 0);
