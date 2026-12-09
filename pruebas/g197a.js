// G197 a · Diagnóstico: Billetera → Más → 🧩 Módulos con un módulo EN PRUEBA (como producción: cuentas_pagar prueba, venta apagada).
// Camino real: base bd 92 (antes de G196) → negocio + prueba → ⬆️ actualizar a bd 93 → abrir #modulos. Junta errores de consola y de pantalla.
// Uso: node g197a.js [v92.sql]
const { abrir } = require('./h'); const { APPS, entrar, execSync } = require('./apps6');
const fs = require('fs');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
(async () => {
  const [repo, db, prep] = APPS.billetera;
  const viejo = process.argv[2];
  if (viejo) { fs.copyFileSync(repo + '/supabase/instalar.sql', '/tmp/g197_nuevo.sql'); }
  execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
  const t = await abrir(repo, db); const p = t.page, su = t.sim.su;
  const errores = [];
  p.on('console', (m) => { if (m.type() === 'error' && !/ERR_TUNNEL|Failed to load resource/.test(m.text())) errores.push(m.text()); });
  p.on('pageerror', (e) => errores.push('pageerror: ' + e.message));
  p.on('response', async (r) => { if (/\/rest\/v1\/rpc\//.test(r.url()) && r.status() >= 400) errores.push('RPC ' + r.status() + ' ' + r.url().split('/rpc/')[1] + ' ' + (await r.text().catch(() => '')).slice(0, 300)); });
  try {
    const [url, email] = await prep(t);
    const neg = (await su("select id from public.negocios limit 1"))[0].id;
    // como producción: módulo en prueba 7 días (y uno vencido), venta apagada
    await su("select public.cfx_modulo_dar_derecho($1, 'cuentas_pagar', 7, 'prueba', 'prueba')", [neg]);
    await su("insert into public.cfx_modulos_negocio (negocio, modulo, origen, desde, hasta) values ($1, 'cierre_caja', 'prueba', now() - interval '20 days', now() - interval '13 days') on conflict do nothing", [neg]).catch((e) => console.log('· vencido:', e.message));
    // reaplicar el instalar.sql (lo que hace ⬆️ Actualizar base) con datos adentro
    const sql = fs.readFileSync('/tmp/instalar_' + db + '.sql', 'utf8');
    let up = null; try { await su(sql); } catch (e) { up = e.message; }
    ok(!up, '⬆️ actualizar base con un módulo en prueba ' + (up || 'sin error'));
    console.log('· tienda:', JSON.stringify(await su("select public.cfx_modulos_tienda() r from (select set_config('request.jwt.claim.sub', (select id::text from auth.users where email = $1), true)) x", [email]).then((r) => r[0].r).catch((e) => 'ERROR ' + e.message)).slice(0, 600));
    await entrar(p, t.base, url, email, 'clave123');
    await t.sinModales(p);
    await p.evaluate(() => { location.hash = 'modulos'; }); await p.waitForTimeout(3000);
    const txt = await p.locator('#vista, main, body').first().innerText();
    console.log('· pantalla:', txt.replace(/\s+/g, ' ').slice(0, 700));
    ok(!/error|no se pudo|⚠️/i.test(txt), 'Módulos sin mensaje de error en pantalla');
    ok(!errores.length, 'sin errores de consola/RPC: ' + errores.join(' | ').slice(0, 1500));
    await t.foto('g197a-modulos');
    for (const h of ['pagar', 'cierre', 'fijos', 'contador', 'avisovence', 'estudio', 'recurrentes', 'mas', 'caja', 'inicio']) {
      errores.length = 0; await p.evaluate((x) => { location.hash = x; }, h); await p.waitForTimeout(2500);
      const tx = (await p.locator('#vista').innerText().catch(() => '')).replace(/\s+/g, ' ');
      ok(!errores.length && !/error|no se pudo|⚠️/i.test(tx), '#' + h + ' ' + (errores.join(' | ') || '') + ' · ' + tx.slice(0, 160));
      await t.foto('g197a-' + h);
    }
  } catch (e) { ok(false, 'error: ' + e.message); }
  await t.cerrar(); process.exit(f ? 1 : 0);
})();
