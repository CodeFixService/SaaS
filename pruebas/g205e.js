// G205 e · 🏷️ Cupones del negocio → Barbería (motor del núcleo fidelidad.sql + pantalla nucleo/cupones.js = CFX_CUPONES).
// 3 verificaciones, todas FALLAN con el código viejo (Barbería no tenía ficha 'cupones', ni ganchos cfx_fid_*, ni reserva_cupon, ni pantalla):
//   1) Barbería: ficha 'cupones' APAGADA después de 🧮 contador, ganchos cfx_fid_dueno/_activo/_cliente y reserva_cupon(text,text);
//   2) Barbería: el dueño crea VERANO10 (20 %) con el módulo, el cliente lo pone a su reserva (por token) → total 10000 → 8000, 1 uso, no se repite;
//   3) pantallas: equipo.js abre CFX_CUPONES.panel, b.js y cliente.js llaman reserva_cupon, ayuda.js carga cupones.js.
// Uso: node g205e.js
const { execSync } = require('child_process');
const fs = require('fs');
const PSQL = 'psql -h /var/tmp/pgb -p 54329 -U postgres -tA -v ON_ERROR_STOP=1 -q -d ';
let fallas = 0;
const ok = (c, m) => { if (!c) { fallas++; console.log('✗ ' + m); } else console.log('✓ ' + m); };
const Q = (db) => (s) => { try { return execSync(PSQL + db, { input: s, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim().split('\n').filter((l) => l && !/^(SET|BEGIN|ROLLBACK|COMMIT|INSERT.*|UPDATE.*|DO|set_config)$/.test(l)).pop() || ''; } catch (e) { return 'ERROR ' + String(e.stderr || e.message).split('\n')[0]; } };
const J = (t) => { try { return JSON.parse(t); } catch (x) { return {}; } };
const como = (u) => `select set_config('request.jwt.claims', '{"sub":"${u}","role":"authenticated"}', false);`;
const db = 'g205e_barberia';
execSync(__dirname + '/base.sh /home/user/Barberia ' + db, { stdio: 'ignore' }); require('./fichas')(db, '/home/user/Barberia', ['cupones']);  // como producción (G195 ya migrado)
const q = Q(db);

// 1) Ficha + ganchos + función
{
  const r = q(`select not (select prendido from public.cfx_modulos_registro where clave = 'cupones')
    and (select orden from public.cfx_modulos_registro where clave = 'cupones') > (select orden from public.cfx_modulos_registro where clave = 'contador')
    and to_regprocedure('public.cfx_fid_dueno(uuid)') is not null and to_regprocedure('public.cfx_fid_activo(uuid,text)') is not null
    and to_regprocedure('public.cfx_fid_cliente(uuid,uuid)') is not null and to_regprocedure('public.reserva_cupon(text,text)') is not null`);
  ok(r === 't', '1) 💈 Barbería: ficha cupones APAGADA + ganchos + reserva_cupon (' + r + ')');
}

// 2) Flujo: dueño crea el cupón, cliente lo usa en su reserva
{
  const malos = [];
  const DU = 'c8c8c8c8-0000-4000-8000-000000000001', BR = 'c8c8c8c8-0000-4000-8000-000000000002', BA = 'd8d8d8d8-0000-4000-8000-000000000001';
  q(`set session_replication_role = replica;
     insert into auth.users (id) values ('${DU}'), ('${BR}') on conflict do nothing;
     insert into public.barberias (id, owner_id, codigo, nombre) values ('${BA}', '${DU}', 'g205e', 'Barbería G205e') on conflict do nothing;
     insert into public.profiles (id, email, nombre, role, barberia_id) values ('${DU}', 'dueno@g205e.cl', 'Dueño', 'owner', '${BA}'), ('${BR}', 'b@g205e.cl', 'Barbero', 'barber', '${BA}') on conflict do nothing;
     insert into public.reservas (barberia_id, barbero_id, cliente_nombre, inicio, fin, total, estado, token)
       values ('${BA}', '${BR}', 'Ana', now() + interval '2 days', now() + interval '2 days 30 min', 10000, 'agendada', 'tokg205e') on conflict do nothing;
     set session_replication_role = origin;`);
  let r = q(`select public.reserva_cupon('tokg205e', 'VERANO10')`);
  if (!/no válido/.test(r)) malos.push('sin módulo debió decir "no válido" (' + r + ')');
  q(`update public.cfx_modulos_registro set prendido = true where clave = 'cupones';
     insert into public.cfx_modulos_negocio (negocio, modulo, hasta, origen) values ('${DU}', 'cupones', now() + interval '30 days', 'regalo') on conflict do nothing;`);
  r = q(`${como(DU)} select public.cfx_desc_guardar('verano-10', 20, null)`);
  if (/ERROR/.test(r)) malos.push('crear cupón: ' + r);
  r = J(q(`select public.reserva_cupon('tokg205e', 'verano10')`));
  if (r.total !== 8000 || r.pct !== 20) malos.push('aplicar → ' + JSON.stringify(r));
  r = q(`select (select usos from public.cfx_descuentos where codigo = 'VERANO10') || '|' || (select total || cupon from public.reservas where token = 'tokg205e')`);
  if (r !== '1|8000VERANO10') malos.push('usos/reserva "' + r + '"');
  if (!/ya tiene/.test(q(`select public.reserva_cupon('tokg205e', 'verano10')`))) malos.push('se pudo aplicar 2 veces');
  ok(!malos.length, '2) 🏷️ cupón del dueño rebaja la reserva del cliente una vez' + (malos.length ? ' · mal: ' + malos.join(', ') : ''));
}

// 3) Pantallas
{
  const lee = (f) => { try { return fs.readFileSync('/home/user/Barberia/' + f, 'utf8'); } catch (e) { return ''; } };
  const malos = [];
  if (!/CFX_CUPONES\.panel\(/.test(lee('equipo/equipo.js'))) malos.push('equipo.js');
  if (!/reserva_cupon/.test(lee('b/b.js'))) malos.push('b.js');
  if (!/reserva_cupon/.test(lee('cliente/cliente.js'))) malos.push('cliente.js');
  if (!/cupones\.js/.test(lee('shared/ayuda.js')) || !lee('shared/cupones.js')) malos.push('ayuda.js/cupones.js');
  ok(!malos.length, '3) 📱 pantallas de cupones en Barbería' + (malos.length ? ' · faltan: ' + malos.join(', ') : ''));
}
process.exit(fallas ? 1 : 0);
