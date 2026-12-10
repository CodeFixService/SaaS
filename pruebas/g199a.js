// G199 a · 📣 Promo destacada (núcleo anuncios.sql) llega a 🅿️ Estaciona: ficha 'promos' en el registro (APAGADA al llegar),
// gancho cfx_promo_negocios_app (clientes del dueño = quienes le arrendaron, aceptado o finalizado) y la promo sale en cfx_anuncios_ver
// solo a ellos. FALLA con el código viejo (sin ficha ni gancho). Uso: node g199a.js
const { execSync } = require('child_process');
const PSQL = 'psql -h /var/tmp/pgb -p 54329 -U postgres -tA -v ON_ERROR_STOP=1 -q -d ';
let fallas = 0;
const ok = (c, m) => { if (!c) { fallas++; console.log('FALLA: ' + m); } else console.log('ok', m); };
const db = 'g199a';
// Base como la de hoy (código de main) y encima la nueva (así llega a las bases reales: se actualizan solas).
execSync('rm -rf /tmp/g199a_viejo && mkdir -p /tmp/g199a_viejo/supabase && git -C /home/user/Estacionamiento show origin/main:supabase/instalar.sql > /tmp/g199a_viejo/supabase/instalar.sql');
execSync(__dirname + '/base.sh /tmp/g199a_viejo ' + db, { stdio: 'ignore' });
const nueva = () => execSync("sed -E 's/create extension if not exists (http|pg_cron|pg_net)[^;]*;/create schema if not exists extensions;/I' /home/user/Estacionamiento/supabase/instalar.sql > /tmp/instalar_" + db + '.sql && ' + PSQL + db + ' -f /tmp/instalar_' + db + '.sql', { stdio: 'ignore' });
nueva();
const q = (s) => { try { return execSync(PSQL + db, { input: s, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim(); } catch (e) { return 'ERROR ' + String(e.stderr || e.message).slice(0, 300); } };
const O = '11111111-1111-1111-1111-111111111111', R = '22222222-2222-2222-2222-222222222222', S = '33333333-3333-3333-3333-333333333333', E = '44444444-4444-4444-4444-444444444444';
const como = (u, sql) => q(`begin; select set_config('request.jwt.claim.sub', '${u}', true); select set_config('request.jwt.claims', '{"sub":"${u}","role":"authenticated"}', true); ${sql}; rollback;`).split('\n').pop();

// 1) La ficha 'promos' quedó en el registro, apagada (módulo nuevo después de la migración) y al final.
const ficha = q(`select prendido::text || '|' || (orden = (select max(orden) from public.cfx_modulos_registro))::text from public.cfx_modulos_registro where clave = 'promos'`);
ok(ficha === 'false|true', 'ficha promos registrada, APAGADA y al final (' + ficha + ')');
ok(q(`select 'promos' = any(public.cfx_modulos_de_app())`) === 't', 'promos está en los módulos de la app');

// 2) Datos: dueño O (Premium), arrendatario R (aceptado), S sin arriendo, y R también con un arriendo rechazado con E.
q(`set session_replication_role = replica;
  insert into auth.users (id, email) values ('${O}', 'o@x.cl'), ('${R}', 'r@x.cl'), ('${S}', 's@x.cl'), ('${E}', 'e@x.cl') on conflict do nothing;
  insert into public.perfiles (id, email, nombre, premium_hasta) values ('${O}', 'o@x.cl', 'Estacionamiento Olga', now() + interval '30 days'),
    ('${R}', 'r@x.cl', 'Rodrigo', null), ('${S}', 's@x.cl', 'Sara', null), ('${E}', 'e@x.cl', 'Eva', now() + interval '30 days') on conflict (id) do nothing;
  insert into public.estacionamientos (id, dueno, titulo, direccion, lat, lng) values
    ('aaaaaaaa-0000-0000-0000-000000000001', '${O}', 'Lugar O', 'Calle 1', -33.4, -70.6),
    ('aaaaaaaa-0000-0000-0000-000000000002', '${E}', 'Lugar E', 'Calle 2', -33.4, -70.6);
  insert into public.arriendos (estacionamiento, dueno, arrendatario, modalidad, estado) values
    ('aaaaaaaa-0000-0000-0000-000000000001', '${O}', '${R}', 'mes', 'aceptado'),
    ('aaaaaaaa-0000-0000-0000-000000000002', '${E}', '${R}', 'dia', 'rechazado');
  insert into public.cfx_anuncios (id, campana, titulo, texto, negocio, activo) values (gen_random_uuid(), gen_random_uuid(), 'Mes a mitad de precio', 'Solo diciembre', '${O}', true),
    (gen_random_uuid(), gen_random_uuid(), 'Promo de Eva', '', '${E}', true);`);

const neg = JSON.parse(q(`select public.cfx_promo_negocios('${R}')::text`) || '[]');
ok(neg.length === 1 && neg[0].n === O && neg[0].nombre === 'Estacionamiento Olga', 'R es cliente solo de O (el rechazado no cuenta) ' + JSON.stringify(neg));
ok(q(`select public.cfx_promo_negocios('${S}')::text`) === '[]', 'S (sin arriendos) no es cliente de nadie');
ok(q(`select public.cfx_promo_negocios('${O}')::text`) === '[]', 'O no es cliente de sí mismo');

// 3) R ve la promo de O (Premium, con la venta de módulos apagada) y no la de Eva; S no ve ninguna.
const verR = como(R, 'select public.cfx_anuncios_ver()::text');
ok(/Mes a mitad de precio/.test(verR) && !/Promo de Eva/.test(verR), 'R ve la promo de O y no la de Eva');
ok(!/Mes a mitad de precio/.test(como(S, 'select public.cfx_anuncios_ver()::text')), 'S no ve la promo de O');
// 4) El dueño puede editar sus promos desde Más → 📣 (cfx_promos_mias.puede = true siendo Premium).
ok(/"puede": true/.test(como(O, 'select public.cfx_promos_mias()::text')), 'O (Premium) puede publicar promos');
// 5) La pantalla existe en Más.
const app = require('fs').readFileSync('/home/user/Estacionamiento/js/app.js', 'utf8');
ok(/k: 'promoapp'[^\n]*CFX_ANUNCIOS\.promos/.test(app), 'Más → 📣 Promo destacada abre el editor del núcleo');
// 6) Re-ejecutar la base no rompe ni duplica.
try { nueva(); ok(q(`select count(*) from public.cfx_modulos_registro where clave = 'promos'`) === '1', 're-ejecutar la base: 1 sola ficha'); } catch (x) { ok(false, 're-ejecutar la base'); }

console.log(fallas ? 'FALLAS: ' + fallas : 'TODO OK');
process.exit(fallas ? 1 : 0);
