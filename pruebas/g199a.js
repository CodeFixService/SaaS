// G199 a · 📣 Promo destacada en 🅿️ Estaciona. 3 verificaciones (regla de Josué 10/12). FALLA con el código viejo. Uso: node g199a.js
const { execSync } = require('child_process');
const PSQL = 'psql -h /var/tmp/pgb -p 54329 -U postgres -tA -v ON_ERROR_STOP=1 -q -d ';
const db = 'g199a';
let fallas = 0;
const ok = (c, m) => { if (!c) { fallas++; console.log('FALLA: ' + m); } else console.log('ok', m); };
const q = (s) => { try { return execSync(PSQL + db, { input: s, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim(); } catch (e) { return 'ERROR'; } };
// Base como la de antes de G199 a (8a5fabb~1, fijo: main~1 se movió con G200) y encima la nueva: así llega a las bases reales.
execSync('rm -rf /tmp/g199a_viejo && mkdir -p /tmp/g199a_viejo/supabase && git -C /home/user/Estacionamiento show 8a5fabb~1:supabase/instalar.sql > /tmp/g199a_viejo/supabase/instalar.sql');
execSync(__dirname + '/base.sh /tmp/g199a_viejo ' + db, { stdio: 'ignore' });
const nueva = () => execSync("sed -E 's/create extension if not exists (http|pg_cron|pg_net)[^;]*;/create schema if not exists extensions;/I' /home/user/Estacionamiento/supabase/instalar.sql > /tmp/instalar_" + db + '.sql && ' + PSQL + db + ' -f /tmp/instalar_' + db + '.sql', { stdio: 'ignore' });
nueva();
const O = '11111111-1111-1111-1111-111111111111', R = '22222222-2222-2222-2222-222222222222', S = '33333333-3333-3333-3333-333333333333';
q(`set session_replication_role = replica;
  insert into auth.users (id, email) values ('${O}', 'o@x.cl'), ('${R}', 'r@x.cl'), ('${S}', 's@x.cl') on conflict do nothing;
  insert into public.perfiles (id, email, nombre, premium_hasta) values ('${O}', 'o@x.cl', 'Olga', now() + interval '30 days'), ('${R}', 'r@x.cl', 'Rodrigo', null), ('${S}', 's@x.cl', 'Sara', null) on conflict (id) do nothing;
  insert into public.estacionamientos (id, dueno, titulo, direccion, lat, lng) values ('aaaaaaaa-0000-0000-0000-000000000001', '${O}', 'Lugar O', 'Calle 1', -33.4, -70.6);
  insert into public.arriendos (estacionamiento, dueno, arrendatario, modalidad, estado) values ('aaaaaaaa-0000-0000-0000-000000000001', '${O}', '${R}', 'mes', 'aceptado');
  insert into public.cfx_anuncios (id, campana, titulo, negocio, activo) values (gen_random_uuid(), gen_random_uuid(), 'Mes a mitad de precio', '${O}', true);`);
const ver = (u) => q(`begin; select set_config('request.jwt.claim.sub', '${u}', true); select public.cfx_anuncios_ver()::text; rollback;`);

// 1) Funciona: quien arrendó ve la promo; quien no arrendó, no.
ok(/Mes a mitad de precio/.test(ver(R)) && !/Mes a mitad de precio/.test(ver(S)), 'la promo la ve solo quien le arrendó');
// 2) Regla G195: la ficha llega APAGADA y la pantalla está en Más.
const app = require('fs').readFileSync('/home/user/Estacionamiento/js/app.js', 'utf8');
ok(q(`select prendido from public.cfx_modulos_registro where clave = 'promos'`) === 'f' && /k: 'promoapp'/.test(app), 'ficha promos apagada + Más → 📣');
// 3) No se rompe: re-ejecutar la base deja 1 sola ficha.
let r = true; try { nueva(); } catch (e) { r = false; }
ok(r && q(`select count(*) from public.cfx_modulos_registro where clave = 'promos'`) === '1', 're-ejecutar la base sin errores');

console.log(fallas ? 'FALLAS: ' + fallas : 'TODO OK');
process.exit(fallas ? 1 : 0);
