// G205 b · 🧮 Link para el contador: ganchos cfx_contador_app en Despega, Barbería, BiciTaller y Estaciona + ficha 'contador' (APAGADO).
// 3 verificaciones, todas FALLAN con el código viejo (esas 4 apps no tenían gancho ni ficha):
//   1) en las 4 bases existe cfx_contador_app y la ficha 'contador' queda AL FINAL de la lista G195 y APAGADA;
//   2) Barbería: el link muestra servicios + propinas y abonos del mes, SIN el nombre del cliente;
//   3) Despega (caja_registros), BiciTaller (caja) y Estaciona (arriendos): el link muestra sus ventas/gastos del mes.
// Uso: node g205b.js
const { execSync } = require('child_process');
const PSQL = 'psql -h /var/tmp/pgb -p 54329 -U postgres -tA -v ON_ERROR_STOP=1 -q -d ';
let fallas = 0;
const ok = (c, m) => { if (!c) { fallas++; console.log('✗ ' + m); } else console.log('✓ ' + m); };
const base = (app) => { const db = 'g205b_' + app.toLowerCase(); execSync(__dirname + '/base.sh /home/user/' + app + ' ' + db, { stdio: 'ignore' }); require('./fichas')(db, '/home/user/' + app, ['contador']); return db; };  // como producción (G195 ya migrado)
const Q = (db) => (s) => { try { return execSync(PSQL + db, { input: s, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim().split('\n').filter((l) => l && !/^(SET|BEGIN|ROLLBACK|COMMIT|INSERT.*|DO|set_config)$/.test(l)).pop() || ''; } catch (e) { return 'ERROR ' + String(e.stderr || e.message).split('\n')[0]; } };
const J = (t) => { try { return JSON.parse(t); } catch (x) { return {}; } };
const mes = new Date().toISOString().slice(0, 7);
const tot = (D, t) => (D.caja || []).filter((x) => x.tipo === t).reduce((a, x) => a + +x.total, 0);
// Da el módulo 'contador' al negocio y le crea un link; devuelve lo que ve el contador.
const verLink = (q, ng, tk) => J(q(`update public.cfx_modulos_registro set prendido = true where clave = 'contador';  -- Josué la prende en el CM
  insert into public.cfx_modulos_negocio (negocio, modulo, hasta, origen) values ('${ng}', 'contador', now() + interval '30 days', 'regalo');
  insert into public.cfx_contador (negocio, token) values ('${ng}', '${tk}') on conflict do nothing;
  select public.cfx_contador_ver('${tk}', '${mes}');`));
const DB = {};

// 1) Gancho + ficha al final y apagada en las 4
const faltan = [];
for (const app of ['Aplicaciones', 'Barberia', 'Taller', 'Estacionamiento']) {
  const q = Q(DB[app] = base(app));
  const r = q(`select to_regprocedure('public.cfx_contador_app(uuid,date)') is not null
    and (select orden from public.cfx_modulos_registro where clave = 'contador') > (select orden from public.cfx_modulos_registro where clave = 'cierre_caja')  -- G205 c: ya no es la última (después vienen ⭐ y más)
    and not (select prendido from public.cfx_modulos_registro where clave = 'contador')`);
  if (r !== 't') faltan.push(app);
}
ok(!faltan.length, '1) 🧮 gancho + ficha contador (al final, APAGADA) en Despega, Barbería, BiciTaller y Estaciona' + (faltan.length ? ' · faltan: ' + faltan.join(', ') : ''));

// 2) Barbería: servicios + propinas + abonos, sin nombres de clientes
{
  const q = Q(DB.Barberia), DU = 'c5c5c5c5-0000-4000-8000-000000000001', BA = 'd5d5d5d5-0000-4000-8000-000000000001';
  q(`set session_replication_role = replica;
     insert into auth.users (id) values ('${DU}') on conflict do nothing;
     insert into public.profiles (id, email, nombre, role) values ('${DU}', 'dueno@g205.cl', 'Dueño', 'owner') on conflict do nothing;
     insert into public.barberias (id, owner_id, codigo, nombre) values ('${BA}', '${DU}', 'g205b', 'Barbería G205') on conflict do nothing;
     insert into public.caja (barberia_id, barbero_id, servicio, monto, medio, cliente_nombre, propina, abono, fecha)
       values ('${BA}', '${DU}', 'Corte', 10000, 'efectivo', 'Cliente Secreto', 1000, 2000, now()), ('${BA}', '${DU}', 'Barba', 6000, 'transferencia', 'Cliente Secreto', 0, 0, now());
     set session_replication_role = origin;`);
  const D = verLink(q, DU, 'BarbG205b_abcdefghijkl12'), txt = JSON.stringify(D);
  const ab = (D.cobros || []).find((x) => /Abonos/.test(x.t)) || {};
  ok(D.negocio === 'Barbería G205' && tot(D, 'ingreso') === 17000 && (D.caja || []).some((x) => x.categoria === 'Propinas') && +ab.v === 2000 && !/Secreto/.test(txt) && (D.filas || []).length === 3,
    '2) 💈 Barbería: ingresos ' + tot(D, 'ingreso') + ' (con propinas), abonos ' + ab.v + ', sin nombres de clientes');
}

// 3) Despega, BiciTaller y Estaciona: sus datos del mes llegan al contador
{
  const malos = [];
  let q = Q(DB.Aplicaciones); const DA = 'e5e5e5e5-0000-4000-8000-000000000001';
  q(`set session_replication_role = replica;
     insert into auth.users (id) values ('${DA}') on conflict do nothing;
     insert into public.profiles (id, email, empresa) values ('${DA}', 'tienda@g205.cl', 'Tienda G205') on conflict do nothing;
     insert into public.caja_registros (uid, tipo, id, datos) values
       ('${DA}', 'venta', 'v1', jsonb_build_object('id', 'v1', 't', (extract(epoch from now()) * 1000)::bigint, 'medio', 'efectivo', 'items', '[{"nombre":"Pan","precio":1500,"cant":2}]'::jsonb)),
       ('${DA}', 'gasto', 'g1', jsonb_build_object('id', 'g1', 'concepto', 'Luz', 'monto', 4000, 'fecha', to_char(now() at time zone 'America/Santiago', 'YYYY-MM-DD'))),
       ('${DA}', 'venta', 'v2', jsonb_build_object('id', 'v2', 't', (extract(epoch from now()) * 1000)::bigint, 'items', '[{"precio":999,"cant":1}]'::jsonb)) on conflict do nothing;
     update public.caja_registros set borrado = true where uid = '${DA}' and id = 'v2';
     set session_replication_role = origin;`);
  let D = verLink(q, DA, 'DespG205b_abcdefghijkl12');
  if (!(D.negocio === 'Tienda G205' && tot(D, 'ingreso') === 3000 && tot(D, 'gasto') === 4000)) malos.push('Despega ' + tot(D, 'ingreso') + '/' + tot(D, 'gasto'));

  q = Q(DB.Taller); const DT = 'f5f5f5f5-0000-4000-8000-000000000001';
  q(`set session_replication_role = replica;
     insert into public.talleres (id, owner_id, nombre, slug) values ('${DT}', '${DT}', 'Bicis G205', 'bicis-g205') on conflict do nothing;
     insert into public.caja (taller_id, fecha, medio, total, nombre, boleta) values ('${DT}', (now() at time zone 'America/Santiago')::date, 'tarjeta', 8000, 'Cliente Secreto', '12');
     set session_replication_role = origin;`);
  D = verLink(q, DT, 'BiciG205b_abcdefghijkl12');
  if (!(D.negocio === 'Bicis G205' && tot(D, 'ingreso') === 8000 && !/Secreto/.test(JSON.stringify(D)))) malos.push('BiciTaller ' + tot(D, 'ingreso'));

  q = Q(DB.Estacionamiento); const DE = 'a6a6a6a6-0000-4000-8000-000000000001', AR = 'a6a6a6a6-0000-4000-8000-000000000002', ES = 'a6a6a6a6-0000-4000-8000-000000000003';
  q(`set session_replication_role = replica;
     insert into auth.users (id) values ('${DE}'), ('${AR}') on conflict do nothing;
     insert into public.perfiles (id, nombre) values ('${DE}', 'Lugares G205'), ('${AR}', 'Arrendatario') on conflict do nothing;
     insert into public.estacionamientos (id, dueno, titulo, direccion, lat, lng) values ('${ES}', '${DE}', 'Lugar techado', 'Calle 1', -33.4, -70.6) on conflict do nothing;
     insert into public.arriendos (estacionamiento, dueno, arrendatario, modalidad, estado, inicio, total, pago_estado) values
       ('${ES}', '${DE}', '${AR}', 'dia', 'aceptado', now(), 5000, 'pagado'), ('${ES}', '${DE}', '${AR}', 'hora', 'rechazado', now(), 900, 'sin_pago');
     set session_replication_role = origin;`);
  D = verLink(q, DE, 'EstaG205b_abcdefghijkl12');
  if (!(D.negocio === 'Lugares G205' && tot(D, 'ingreso') === 5000)) malos.push('Estaciona ' + tot(D, 'ingreso'));
  ok(!malos.length, '3) 🧮 Despega, BiciTaller y Estaciona: ventas/gastos del mes llegan al link' + (malos.length ? ' · mal: ' + malos.join(', ') : ''));
}

console.log(fallas ? '❌ ' + fallas + ' falla(s)' : '✅ g205b OK');
process.exit(fallas ? 1 : 0);
