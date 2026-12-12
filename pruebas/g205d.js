// G205 d · 🎁 Gift cards al núcleo (une Despega G96 + Barbería G53) → BiciTaller con gancho y ficha 'giftcards' (APAGADO).
// 3 verificaciones, todas FALLAN con el código viejo (no había cfx_giftcards, ni ficha en BiciTaller, y las tarjetas vivían en la tabla de cada app):
//   1) en las 6 bases existe el motor (cfx_giftcard_crear / _canjear / _lista / _valida) y en BiciTaller la ficha 'giftcards' llega APAGADA después de 🧮;
//   2) Barbería: una tarjeta vieja (bar_giftcards) pasa al núcleo al re-instalar y se canjea con la función vieja; vender una nueva entra a la caja;
//   3) Despega: tarjeta vieja (giftcards) pasa al núcleo, el carrito la ve (giftcard_saldo) y si el pedido se cancela el saldo vuelve (trigger).
// Uso: node g205d.js
const { execSync } = require('child_process');
const PSQL = 'psql -h /var/tmp/pgb -p 54329 -U postgres -tA -v ON_ERROR_STOP=1 -q -d ';
let fallas = 0;
const ok = (c, m) => { if (!c) { fallas++; console.log('✗ ' + m); } else console.log('✓ ' + m); };
const base = (app) => { const db = 'g205d_' + app.toLowerCase(); execSync(__dirname + '/base.sh /home/user/' + app + ' ' + db, { stdio: 'ignore' }); if (app === 'Taller') require('./fichas')(db, '/home/user/' + app, ['giftcards']); return db; };  // como producción (G195 ya migrado)
const reinstalar = (db) => execSync(PSQL + db + ' -f /tmp/instalar_' + db + '.sql', { stdio: 'ignore' });
const Q = (db) => (s) => { try { return execSync(PSQL + db, { input: s, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim().split('\n').filter((l) => l && !/^(SET|BEGIN|ROLLBACK|COMMIT|INSERT.*|UPDATE.*|DO|set_config)$/.test(l)).pop() || ''; } catch (e) { return 'ERROR ' + String(e.stderr || e.message).split('\n')[0]; } };
const J = (t) => { try { return JSON.parse(t); } catch (x) { return {}; } };
const dar = (ng, ...mods) => mods.map((m) => `update public.cfx_modulos_registro set prendido = true where clave = '${m}';
  insert into public.cfx_modulos_negocio (negocio, modulo, hasta, origen) values ('${ng}', '${m}', now() + interval '30 days', 'regalo') on conflict do nothing;`).join('\n');
const como = (u) => `select set_config('request.jwt.claims', '{"sub":"${u}","role":"authenticated"}', false);`;
const DB = {};

// 1) Motor en las 6 + ficha en BiciTaller (apagada, después de contador)
{
  const faltan = [];
  for (const app of ['SaaS', 'Aplicaciones', 'Barberia', 'Emprendedor', 'Taller', 'Estacionamiento']) {
    const q = Q(DB[app] = base(app));
    let r = q(`select to_regclass('public.cfx_giftcards') is not null and to_regprocedure('public.cfx_giftcard_crear(int,text,text,text)') is not null
      and to_regprocedure('public.cfx_giftcard_canjear(text,int)') is not null and to_regprocedure('public.cfx_giftcard_lista()') is not null
      and to_regprocedure('public.cfx_giftcard_valida(uuid,text)') is not null`);
    if (app === 'Taller' && r === 't') r = q(`select not (select prendido from public.cfx_modulos_registro where clave = 'giftcards')
      and (select orden from public.cfx_modulos_registro where clave = 'giftcards') > (select orden from public.cfx_modulos_registro where clave = 'contador')`);
    if (r !== 't') faltan.push(app + (r && r !== 'f' ? ' (' + r + ')' : ''));
  }
  ok(!faltan.length, '1) 🎁 motor cfx_giftcards en las 6 + ficha giftcards APAGADA en BiciTaller' + (faltan.length ? ' · faltan: ' + faltan.join(', ') : ''));
}

// 2) Barbería: tarjeta vieja → núcleo; canje con la función vieja; venta nueva → caja
{
  const malos = [], db = DB.Barberia, q = Q(db);
  const DU = 'c7c7c7c7-0000-4000-8000-000000000001', BA = 'd7d7d7d7-0000-4000-8000-000000000001';
  q(`set session_replication_role = replica;
     insert into auth.users (id) values ('${DU}') on conflict do nothing;
     insert into public.barberias (id, owner_id, codigo, nombre) values ('${BA}', '${DU}', 'g205d', 'Barbería G205d') on conflict do nothing;
     insert into public.profiles (id, email, nombre, role, barberia_id) values ('${DU}', 'dueno@g205d.cl', 'Dueño', 'owner', '${BA}') on conflict do nothing;
     insert into public.bar_giftcards (barberia_id, codigo, monto, saldo, vence) values ('${BA}', 'GCBAR1', 20000, 20000, current_date + 60) on conflict do nothing;
     set session_replication_role = origin;
     ${dar(DU, 'giftcards')}`);
  try { reinstalar(db); } catch (e) { malos.push('re-instalar falló'); }
  let r = q(`select saldo from public.cfx_giftcards where codigo = 'GCBAR1' and negocio = '${BA}'`);
  if (r !== '20000') malos.push('la vieja no pasó al núcleo ("' + r + '")');
  r = J(q(`${como(DU)} select public.giftcard_canjear('gc-bar1', 5000)`));
  if (r.saldo !== 15000) malos.push('canje viejo → ' + JSON.stringify(r));
  const n = J(q(`${como(DU)} select public.giftcard_crear(30000, 'Ana', 'Beto', 'efectivo')`));
  r = q(`select count(*) from public.caja where barberia_id = '${BA}' and servicio = '🎁 Gift card ${n.codigo || '?'}' and monto = 30000`);
  if (!n.codigo || r !== '1') malos.push('venta → caja ' + JSON.stringify(n) + ' / ' + r);
  ok(!malos.length, '2) 💈 Barbería: vieja al núcleo, canje y venta a la caja' + (malos.length ? ' · mal: ' + malos.join(', ') : ''));
}

// 3) Despega: vieja → núcleo; el carrito la ve; pedido cancelado devuelve el saldo
{
  const malos = [], db = DB.Aplicaciones, q = Q(db);
  const DA = 'e7e7e7e7-0000-4000-8000-000000000001', CL = 'e7e7e7e7-0000-4000-8000-000000000002';
  q(`set session_replication_role = replica;
     insert into auth.users (id, email) values ('${DA}', 'tienda@g205d.cl'), ('${CL}', 'cliente@g205d.cl') on conflict do nothing;
     insert into public.profiles (id, email, empresa) values ('${DA}', 'tienda@g205d.cl', 'Tienda G205d') on conflict do nothing;
     insert into public.profiles (id, email, empresa, role, negocio_id) values ('${CL}', 'cliente@g205d.cl', '', 'client', '${DA}') on conflict do nothing;  -- empresa es not null
     insert into public.giftcards (negocio_id, codigo, monto, saldo, vence) values ('${DA}', 'GCDESP01', 20000, 12000, current_date + 60) on conflict do nothing;
     set session_replication_role = origin;
     insert into public.cfx_config (clave, valor) values ('modulos_venta', '{"activo": true}') on conflict (clave) do update set valor = public.cfx_config.valor || '{"activo": true}';  -- tienda de módulos prendida (si no: solo Pro)
     ${dar(DA, 'giftcards')}`);
  try { reinstalar(db); } catch (e) { malos.push('re-instalar falló'); }
  let r = J(q(`${como(CL)} select public.giftcard_saldo('${DA}', 'GCDESP01')`));
  if (r.saldo !== 12000) malos.push('carrito ve ' + JSON.stringify(r));
  r = q(`set session_replication_role = replica;
     insert into public.pedidos (negocio_id, cliente_id, lineas, subtotal, total, entrega, estado, token, gift_codigo, gift_monto)
       values ('${DA}', '${CL}', '[]', 5000, 0, 'retiro', 'recibido', 'g205dPedido1abcdefghijkl', 'GCDESP01', 5000);
     update public.cfx_giftcards set saldo = saldo - 5000 where codigo = 'GCDESP01';
     set session_replication_role = origin;
     update public.pedidos set estado = 'cancelado' where token = 'g205dPedido1abcdefghijkl';
     select saldo from public.cfx_giftcards where codigo = 'GCDESP01'`);
  if (r !== '12000') malos.push('cancelado no devolvió ("' + r + '")');
  ok(!malos.length, '3) 🛍️ Despega: vieja al núcleo, saldo en el carrito y devolución al cancelar' + (malos.length ? ' · mal: ' + malos.join(', ') : ''));
}

console.log(fallas ? '❌ ' + fallas + ' falla(s)' : '✅ g205d OK');
process.exit(fallas ? 1 : 0);
