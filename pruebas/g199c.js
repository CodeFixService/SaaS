// G199 parte 3 · 📴 Servidor de la bandeja (nucleo/sql/cola.sql): cfx_op(p_op_id, p_rpc, p_args) en las 6 bases.
// El mismo op_id llega 2 veces (señal cortada, 2 pestañas) → se hace UNA vez y devuelve el mismo resultado · falla (raise) o {error}
// → no queda marcado y el reintento vuelve a probar · otro usuario no ve el resultado ajeno · sin sesión / RPC inexistente → rechazo ·
// arreglos, jsonb, setof y void como PostgREST · Billetera real: crear_cliente 2 veces con el mismo op_id = 1 cliente.
// FALLA con el código viejo (no existe cfx_op). Uso: node g199c.js   (solo base local)
const { execSync } = require('child_process');
const { crear } = require('./sim');
let fallas = 0;
const ok = (c, m) => { if (!c) { fallas++; console.log('FALLA: ' + m); } else console.log('ok', m); };
const uuid = () => require('crypto').randomUUID();
const err = async (pr) => { try { await pr; return null; } catch (e) { return e; } };

const PRUEBA = `
create table if not exists public.g199c_t (id serial primary key, uid uuid, monto int, tags text[], extra jsonb);
create or replace function public.g199c_anotar(p_monto int, p_tags text[] default null, p_extra jsonb default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if p_monto < 0 then raise exception 'Monto inválido'; end if;
  if p_monto = 0 then return jsonb_build_object('error', 'Monto en cero'); end if;
  insert into public.g199c_t (uid, monto, tags, extra) values (auth.uid(), p_monto, p_tags, p_extra) returning id into n;
  return jsonb_build_object('ok', true, 'n', n, 'tags', to_jsonb(p_tags), 'extra', p_extra);
end $$;
create or replace function public.g199c_lista() returns setof int language sql security definer as $$ select monto from public.g199c_t order by id $$;
create or replace function public.g199c_nada(p_x int) returns void language sql security definer as $$ insert into public.g199c_t (monto) values (p_x) $$;
grant execute on function public.g199c_anotar(int, text[], jsonb), public.g199c_lista(), public.g199c_nada(int) to authenticated;`;

(async () => {
  for (const app of ['SaaS', 'Aplicaciones', 'Barberia', 'Emprendedor', 'Taller', 'Estacionamiento']) {
    const db = 'g199c_' + app.toLowerCase();
    execSync(__dirname + '/base.sh /home/user/' + app + ' ' + db, { stdio: 'ignore' });
    const sim = crear({ db });
    const { su, rpc } = sim;
    try {
      const hay = (await su("select to_regprocedure('public.cfx_op(uuid,text,jsonb)') is not null as f, to_regclass('public.cfx_ops') is not null as t"))[0];
      ok(hay.f && hay.t, app + ': base tiene cfx_op y cfx_ops');
      if (!hay.f) continue;
      await su(PRUEBA);
      // usuarios sin disparar el registro de la app (INDUCCION §4: session_replication_role = replica)
      const cx = await sim.pool.connect();
      await cx.query('set session_replication_role = replica');
      const a = (await cx.query("insert into auth.users (email) values ('a199@x.cl') returning id")).rows[0];
      const b = (await cx.query("insert into auth.users (email) values ('b199@x.cl') returning id")).rows[0];
      await cx.query('set session_replication_role = origin'); cx.release();
      const A = { sub: a.id, email: 'a199@x.cl' }, B = { sub: b.id, email: 'b199@x.cl' };
      const filas = async () => +(await su('select count(*) n from public.g199c_t'))[0].n;

      // 1) Mismo op_id 2 veces → 1 vez, mismo resultado
      const op = uuid();
      const args = { p_monto: 1500, p_tags: ['café', 'pan'], p_extra: { mesa: 3 } };
      const r1 = await rpc('public', 'cfx_op', { p_op_id: op, p_rpc: 'g199c_anotar', p_args: args }, A);
      const r2 = await rpc('public', 'cfx_op', { p_op_id: op, p_rpc: 'g199c_anotar', p_args: args }, A);
      ok(r1 && r1.ok && JSON.stringify(r1) === JSON.stringify(r2), app + ': repetido devuelve el mismo resultado ' + JSON.stringify(r2));
      ok(await filas() === 1, app + ': repetido NO duplica (1 fila)');
      ok(JSON.stringify(r1.tags) === '["café","pan"]' && r1.extra && r1.extra.mesa === 3, app + ': arreglos y jsonb llegan como con PostgREST');
      // 2) Otro op_id → otra fila
      await rpc('public', 'cfx_op', { p_op_id: uuid(), p_rpc: 'g199c_anotar', p_args: { p_monto: 2000 } }, A);
      ok(await filas() === 2, app + ': op_id nuevo sí se anota');
      // 3) raise → no queda marcado; al reintentar (ya válido) se hace
      const op3 = uuid();
      const e3 = await err(rpc('public', 'cfx_op', { p_op_id: op3, p_rpc: 'g199c_anotar', p_args: { p_monto: -1 } }, A));
      ok(e3 && /Monto inválido/.test(e3.message) && +(await su('select count(*) n from public.cfx_ops where op_id = $1', [op3]))[0].n === 0, app + ': falla (raise) → el error llega igual y el op_id queda libre');
      // 4) {error} → no queda marcado
      const op4 = uuid();
      const r4 = await rpc('public', 'cfx_op', { p_op_id: op4, p_rpc: 'g199c_anotar', p_args: { p_monto: 0 } }, A);
      ok(r4 && r4.error === 'Monto en cero' && +(await su('select count(*) n from public.cfx_ops where op_id = $1', [op4]))[0].n === 0, app + ': {error} → llega igual y se puede reintentar');
      // 5) Otro usuario con el mismo op_id → no ve el resultado ajeno ni anota
      const r5 = await rpc('public', 'cfx_op', { p_op_id: op, p_rpc: 'g199c_anotar', p_args: args }, B);
      ok(r5 && r5.error && !r5.ok && await filas() === 2, app + ': otro usuario no ve el resultado ajeno');
      // 6) setof y void como PostgREST
      const r6 = await rpc('public', 'cfx_op', { p_op_id: uuid(), p_rpc: 'g199c_lista', p_args: {} }, A);
      ok(JSON.stringify(r6) === '[1500,2000]', app + ': setof → arreglo ' + JSON.stringify(r6));
      const r7 = await rpc('public', 'cfx_op', { p_op_id: uuid(), p_rpc: 'g199c_nada', p_args: { p_x: 7 } }, A);
      ok(r7 === null && await filas() === 3, app + ': void → null');
      // 7) Rechazos: sin sesión, RPC inexistente, nombre raro, la tabla no se lee directo
      const e8 = await err(rpc('public', 'cfx_op', { p_op_id: uuid(), p_rpc: 'g199c_anotar', p_args: { p_monto: 1 } }, null));
      ok(e8 && /permission|permiso/i.test(e8.message), app + ': sin sesión (anon) → no puede');
      const e9 = await err(rpc('public', 'cfx_op', { p_op_id: uuid(), p_rpc: 'no_existe_199', p_args: {} }, A));
      ok(e9 && /no existe/.test(e9.message), app + ': RPC inexistente → error claro');
      const e10 = await err(rpc('public', 'cfx_op', { p_op_id: uuid(), p_rpc: 'x; drop table g199c_t', p_args: {} }, A));
      ok(e10 && await filas() === 3, app + ': nombre raro → rechazado');
      const e11 = await err((async () => { const c = await sim.pool.connect(); try { await c.query('begin; set local role authenticated'); await c.query('select * from public.cfx_ops'); } finally { await c.query('rollback'); c.release(); } })());
      ok(e11 && /permission/.test(e11.message), app + ': cfx_ops no se lee directo');
      // 8) Re-ejecutar la base no rompe ni borra lo anotado
      execSync('psql -h /var/tmp/pgb -p 54329 -U postgres -q -d ' + db + ' -f /tmp/instalar_' + db + '.sql > /dev/null 2>&1 || true');
      await su(PRUEBA);  // el CM borra funciones sueltas al re-instalar
      const r12 = await rpc('public', 'cfx_op', { p_op_id: op, p_rpc: 'g199c_anotar', p_args: args }, A);
      ok(JSON.stringify(r12) === JSON.stringify(r1), app + ': re-ejecutar instalar.sql mantiene los op_id hechos');

      // 9) Billetera real: crear_cliente 2 veces con el mismo op_id = 1 cliente
      if (app === 'Emprendedor') {
        const c = await sim.pool.connect();
        const u = await sim.crearUsuario('dueno199@x.cl', 'clave123');
        await c.query("select set_config('request.jwt.claim.sub', $1, false)", [u.id]); await c.query('select public.aceptar_terminos()');
        await c.query("select public.crear_negocio('Almacén Ana','almacen',true)"); c.release();
        const U = { sub: u.id, email: 'dueno199@x.cl' }, opc = uuid();
        const cli = { p_nombre: 'Juan Pérez', p_apodo: '', p_telefono: '+56912345678', p_rut: null, p_nota: null, p_limite: null, p_pin: '1234', p_saldo_inicial: 9000, p_forzar: true, p_autorizado: true };
        const c1 = await rpc('public', 'cfx_op', { p_op_id: opc, p_rpc: 'crear_cliente', p_args: cli }, U);
        const c2 = await rpc('public', 'cfx_op', { p_op_id: opc, p_rpc: 'crear_cliente', p_args: cli }, U);
        const n = (await su("select count(*) n, max(saldo) s from public.clientes where nombre = 'Juan Pérez'"))[0];
        ok(c1 && c1.ok && c1.id === c2.id && +n.n === 1, 'Billetera: crear_cliente repetido = 1 cliente (' + n.n + ', saldo ' + n.s + ')');
        const d = await rpc('public', 'crear_cliente', cli, U);
        ok(d && d.ok && d.id !== c1.id, 'Billetera: llamar directo (app vieja) sigue igual');
      }
    } finally { await sim.cerrar(); }
  }
  console.log(fallas ? 'FALLAS: ' + fallas : 'TODO OK');
  process.exit(fallas ? 1 : 0);
})().catch((e) => { console.log('FALLA:', e.message); process.exit(1); });
