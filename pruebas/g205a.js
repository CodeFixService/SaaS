// G205 a · 🧮 Link para el contador al núcleo (sql/contador.sql + contador.js). Billetera pasa a usar el del núcleo SIN perder links.
// 3 verificaciones, todas FALLAN con el código viejo (no existe cfx_contador*):
//   1) en las 6 bases existen cfx_contador_ver / cfx_contador_link / cfx_contador_estado;
//   2) Billetera: un link VIEJO (negocios.contador_token) sigue abriendo por el núcleo y por contador_ver, con ventas, gastos y cobros;
//   3) Billetera: el dueño crea el link con contador_link → queda igual en negocios.contador_token y en cfx_contador; apagarlo lo cierra.
// Uso: node g205a.js
const { execSync } = require('child_process');
const PSQL = 'psql -h /var/tmp/pgb -p 54329 -U postgres -tA -v ON_ERROR_STOP=1 -q -d ';
let fallas = 0;
const ok = (c, m) => { if (!c) { fallas++; console.log('✗ ' + m); } else console.log('✓ ' + m); };
const base = (app) => { const db = 'g205a_' + app.toLowerCase(); execSync(__dirname + '/base.sh /home/user/' + app + ' ' + db, { stdio: 'ignore' }); return db; };
const Q = (db) => (s) => { try { return execSync(PSQL + db, { input: s, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim().split('\n').filter((l) => l && !/^(SET|BEGIN|ROLLBACK|COMMIT|INSERT.*|DO|set_config)$/.test(l)).pop() || ''; } catch (e) { return 'ERROR ' + String(e.stderr || e.message).split('\n')[0]; } };
const J = (t) => { try { return JSON.parse(t); } catch (x) { return {}; } };

// 1) Las 6 apps tienen el motor del núcleo
const faltan = [];
for (const app of ['SaaS', 'Aplicaciones', 'Barberia', 'Emprendedor', 'Taller', 'Estacionamiento']) {
  const q = Q(base(app));
  if (q(`select to_regprocedure('public.cfx_contador_ver(text,text)') is not null and to_regprocedure('public.cfx_contador_link(boolean)') is not null and to_regprocedure('public.cfx_contador_estado()') is not null`) !== 't') faltan.push(app);
}
ok(!faltan.length, '1) 🧮 motor del contador en el núcleo de las 6' + (faltan.length ? ' · faltan: ' + faltan.join(', ') : ''));

// Billetera
const q = Q('g205a_emprendedor');
const DU = 'a5a5a5a5-0000-4000-8000-000000000001', NG = 'b5b5b5b5-0000-4000-8000-000000000001', VIEJO = 'LinkViejoG94_abcdefghij12';
const mes = new Date().toISOString().slice(0, 7);
q(`set session_replication_role = replica;
   insert into auth.users (id) values ('${DU}') on conflict do nothing;
   insert into public.negocios (id, nombre, dueno, contador_token) values ('${NG}', 'Almacén G205', '${DU}', '${VIEJO}') on conflict do nothing;
   insert into public.miembros (negocio, usuario, rol) values ('${NG}', '${DU}', 'dueno') on conflict do nothing;
   insert into public.cfx_modulos_negocio (negocio, modulo, hasta, origen) values ('${NG}', 'contador', now() + interval '30 days', 'regalo');
   insert into public.caja (id, negocio, tipo, categoria, monto, medio, fecha) values (gen_random_uuid(), '${NG}', 'ingreso', 'Ventas', 15000, 'efectivo', now()), (gen_random_uuid(), '${NG}', 'gasto', 'Luz', 4000, 'efectivo', now());  -- Billetera: el id lo pone la app
   set session_replication_role = origin;`);
// La copia re-ejecutable del instalar.sql (como al ⬆️ Actualizar base con links ya mandados)
q(`insert into public.cfx_contador (negocio, token) select id, contador_token from public.negocios where contador_token ~ '^[A-Za-z0-9_=-]{20,40}$' on conflict do nothing`);

// 2) El link viejo sigue abriendo (núcleo y función vieja), con ventas, gastos y cobros
const N = J(q(`select public.cfx_contador_ver('${VIEJO}', '${mes}')`)), V = J(q(`select public.contador_ver('${VIEJO}', '${mes}')`));
const tot = (D, t) => (D.caja || []).filter((x) => x.tipo === t).reduce((a, x) => a + +x.total, 0);
ok(N.negocio === 'Almacén G205' && tot(N, 'ingreso') === 15000 && tot(N, 'gasto') === 4000 && (N.cobros || []).length === 3 && V.negocio === 'Almacén G205' && 'por_cobrar' in V,
  '2) 🔗 link viejo de Billetera abre por el núcleo (ingresos ' + tot(N, 'ingreso') + ', gastos ' + tot(N, 'gasto') + ', cobros ' + (N.cobros || []).length + ')');

// 3) Crear / apagar desde la app vieja queda igual en los dos lados
const COMO = `set local role authenticated; select set_config('request.jwt.claim.sub', '${DU}', true);`;
const off = q(`begin; ${COMO} select coalesce(public.contador_link(false), 'null'); commit;`);
const nuevo = q(`begin; ${COMO} select public.contador_link(true); commit;`);
const iguales = q(`select (select contador_token from public.negocios where id = '${NG}') = (select token from public.cfx_contador where negocio = '${NG}')`);
const viejoCerrado = /ERROR/.test(q(`select public.cfx_contador_ver('${VIEJO}', null)`));
ok(off === 'null' && /^[A-Za-z0-9_=-]{20,40}$/.test(nuevo) && iguales === 't' && viejoCerrado && !/ERROR/.test(q(`select public.cfx_contador_ver('${nuevo}', null)`)),
  '3) 🧮 dueño apaga y crea el link: negocios.contador_token = cfx_contador · el apagado ya no abre');

console.log(fallas ? '❌ ' + fallas + ' falla(s)' : '✅ g205a OK');
process.exit(fallas ? 1 : 0);
