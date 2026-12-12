// G205 c · ⭐ Reseñas en Google al núcleo (une Barbería G53 + BiciTaller G74c) → Despega con ficha 'resenas' (APAGADO).
// 3 verificaciones, todas FALLAN con el código viejo (no había cfx_resenas ni ficha en Despega, y cfx_calificar no daba el link):
//   1) en las 6 bases existe el motor (cfx_resenas_link / _guardar / _estado) y en Despega la ficha 'resenas' llega APAGADA después de 🧮;
//   2) Barbería y BiciTaller: el link viejo (google_resenas) se sigue viendo por el núcleo, y guardarlo con la función vieja lo copia al núcleo;
//   3) Despega: el cliente que califica su pedido con 5 ★ recibe el link de Google (cfx_calificar → google); con 3 ★ no.
// Uso: node g205c.js
const { execSync } = require('child_process');
const PSQL = 'psql -h /var/tmp/pgb -p 54329 -U postgres -tA -v ON_ERROR_STOP=1 -q -d ';
let fallas = 0;
const ok = (c, m) => { if (!c) { fallas++; console.log('✗ ' + m); } else console.log('✓ ' + m); };
const base = (app) => { const db = 'g205c_' + app.toLowerCase(); execSync(__dirname + '/base.sh /home/user/' + app + ' ' + db, { stdio: 'ignore' }); if (app === 'Aplicaciones') require('./fichas')(db, '/home/user/' + app, ['resenas']); return db; };  // como producción (G195 ya migrado)
const Q = (db) => (s) => { try { return execSync(PSQL + db, { input: s, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim().split('\n').filter((l) => l && !/^(SET|BEGIN|ROLLBACK|COMMIT|INSERT.*|UPDATE.*|DO|set_config)$/.test(l)).pop() || ''; } catch (e) { return 'ERROR ' + String(e.stderr || e.message).split('\n')[0]; } };
const J = (t) => { try { return JSON.parse(t); } catch (x) { return {}; } };
// Prende la ficha y le da el módulo al negocio (como en el CM).
const dar = (ng, ...mods) => mods.map((m) => `update public.cfx_modulos_registro set prendido = true where clave = '${m}';
  insert into public.cfx_modulos_negocio (negocio, modulo, hasta, origen) values ('${ng}', '${m}', now() + interval '30 days', 'regalo') on conflict do nothing;`).join('\n');
const G = 'https://g.page/r/g205c/review';
const DB = {};

// 1) Motor en las 6 + ficha en Despega (apagada, después de contador)
{
  const faltan = [];
  for (const app of ['SaaS', 'Aplicaciones', 'Barberia', 'Emprendedor', 'Taller', 'Estacionamiento']) {
    const q = Q(DB[app] = base(app));
    let r = q(`select to_regprocedure('public.cfx_resenas_link(uuid)') is not null and to_regprocedure('public.cfx_resenas_guardar(text)') is not null
      and to_regprocedure('public.cfx_resenas_estado()') is not null and to_regclass('public.cfx_resenas') is not null`);
    if (app === 'Aplicaciones' && r === 't') r = q(`select not (select prendido from public.cfx_modulos_registro where clave = 'resenas')
      and (select orden from public.cfx_modulos_registro where clave = 'resenas') > (select orden from public.cfx_modulos_registro where clave = 'contador')`);
    if (r !== 't') faltan.push(app + (r && r !== 'f' ? ' (' + r + ')' : ''));
  }
  ok(!faltan.length, '1) ⭐ motor cfx_resenas en las 6 + ficha resenas APAGADA en Despega' + (faltan.length ? ' · faltan: ' + faltan.join(', ') : ''));
}

// 2) Barbería y BiciTaller: el link viejo se ve por el núcleo; la función vieja de guardar copia al núcleo
{
  const malos = [];
  let q = Q(DB.Barberia); const DU = 'c6c6c6c6-0000-4000-8000-000000000001', BA = 'd6d6d6d6-0000-4000-8000-000000000001';
  q(`set session_replication_role = replica;
     insert into auth.users (id) values ('${DU}') on conflict do nothing;
     insert into public.profiles (id, email, nombre, role) values ('${DU}', 'dueno@g205c.cl', 'Dueño', 'owner') on conflict do nothing;
     insert into public.barberias (id, owner_id, codigo, nombre, google_resenas) values ('${BA}', '${DU}', 'g205c', 'Barbería G205c', '${G}') on conflict do nothing;
     set session_replication_role = origin;
     ${dar(DU, 'resenas')}`);
  let r = q(`select public.cfx_resenas_link('${DU}')`);
  if (r !== G) malos.push('Barbería ve "' + r + '"');

  q = Q(DB.Taller); const DT = 'f6f6f6f6-0000-4000-8000-000000000001';
  q(`set session_replication_role = replica;
     insert into auth.users (id) values ('${DT}') on conflict do nothing;
     insert into public.talleres (id, owner_id, nombre, slug, google_resenas) values ('${DT}', '${DT}', 'Bicis G205c', 'bicis-g205c', '${G}') on conflict do nothing;
     insert into public.perfiles (id, email, rol, taller_id) values ('${DT}', 'taller@g205c.cl', 'taller', '${DT}') on conflict do nothing;
     set session_replication_role = origin;
     ${dar(DT, 'resenas')}`);
  r = q(`select public.cfx_resenas_link('${DT}')`);
  if (r !== G) malos.push('BiciTaller ve "' + r + '"');
  // Guardar con la función vieja (como el dueño, desde la app) → queda en el núcleo.
  r = q(`select set_config('request.jwt.claims', '{"sub":"${DT}","role":"authenticated"}', false);
    select public.taller_google_guardar('${G}2');
    select link from public.cfx_resenas where negocio = '${DT}'`);
  if (r !== G + '2') malos.push('taller_google_guardar no copió al núcleo ("' + r + '")');
  ok(!malos.length, '2) 💈🚲 links viejos de Barbería y BiciTaller se ven por el núcleo y se copian al guardar' + (malos.length ? ' · mal: ' + malos.join(', ') : ''));
}

// 3) Despega: calificar 5 ★ → link de Google; 3 ★ → nada
{
  const q = Q(DB.Aplicaciones), DA = 'e6e6e6e6-0000-4000-8000-000000000001', CL = 'e6e6e6e6-0000-4000-8000-000000000002';
  const tk = (n) => 'g205cPedido' + n + 'abcdefghijkl'.slice(0, 13 - String(n).length);  // 24 caracteres
  q(`set session_replication_role = replica;
     insert into auth.users (id) values ('${DA}'), ('${CL}') on conflict do nothing;
     insert into public.profiles (id, email, empresa) values ('${DA}', 'tienda@g205c.cl', 'Tienda G205c'), ('${CL}', 'cliente@g205c.cl', '') on conflict do nothing;  -- empresa es not null
     insert into public.pedidos (negocio_id, cliente_id, lineas, subtotal, total, entrega, estado, token) values
       ('${DA}', '${CL}', '[]', 1000, 1000, 'retiro', 'entregado', '${tk(1)}'), ('${DA}', '${CL}', '[]', 1000, 1000, 'retiro', 'entregado', '${tk(2)}');
     insert into public.cfx_resenas (negocio, link) values ('${DA}', '${G}') on conflict (negocio) do update set link = excluded.link;
     set session_replication_role = origin;
     ${dar(DA, 'calificaciones', 'resenas')}`);
  const c5 = J(q(`select public.cfx_calificar('${tk(1)}', 5)`)), c3 = J(q(`select public.cfx_calificar('${tk(2)}', 3)`));
  ok(c5.ok === true && c5.google === G && c3.ok === true && !c3.google, '3) 🛍️ Despega: 5 ★ → link de Google, 3 ★ → nada · ' + JSON.stringify(c5) + ' ' + JSON.stringify(c3));
}

console.log(fallas ? '❌ ' + fallas + ' falla(s)' : '✅ g205c OK');
process.exit(fallas ? 1 : 0);
