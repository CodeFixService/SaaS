// G198 d · CADENA parte 4: 🧩 módulos y precios. BiciTaller #12 ↩️ (un módulo apagado no se dejaba prender: la hoja solo decía "MÓDULO" + Cerrar
// y "probar" salía en silencio) + CM #6 (planes claros: todos parten Free, módulos gratis por ahora, 💎 pack con todo = ⭐ Premium gratis, qué usa y qué paga).
// FALLA con lo viejo (no hay cfx_pack_premium, ni botón en la hoja, ni aviso "aún no está prendido", ni "Cómo funciona"). Uso: node g198d.js
const fs = require('fs');
const { abrir } = require('./h'); const { APPS, entrar, execSync } = require('./apps6');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
(async () => {
  // ---------- estático: CM → 🧩 Módulos con prender/apagar de un toque y "Trae Premium" en packs ----------
  const cm = fs.readFileSync('/home/user/SaaS/admin/modulos.js', 'utf8');
  ok(/data-on="/.test(cm) && /prendido: !x\.prendido/.test(cm), '#12 CM → 🧩 Módulos: 🟢 Prender / Apagar de un toque en cada ficha');
  ok(/data-pprem=/.test(cm), '#6 CM → 💲 Precios: cada pack con "⭐ Trae Premium gratis"');

  const [repo, db, prep] = APPS.bicitaller;
  execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
  const t = await abrir(repo, db); const p = t.page, su = t.sim.su;
  try {
    const [url, email] = await prep(t);
    const tid = (await su("select taller_id from public.perfiles where id = (select id from auth.users where email = $1)", [email]))[0].taller_id;
    const n = (await su('select owner_id from public.talleres where id = $1', [tid]))[0].owner_id;
    // ---------- SQL #6: 💎 pack con todo pagado → ⭐ Premium los mismos días; regalo no ----------
    const pp = await su("select public.cfx_pack_premium('completo') a, public.cfx_pack_premium('basico') b").catch(() => [{}]);
    ok(pp[0].a === true && pp[0].b === false, '#6 💎 el pack con todos los módulos trae Premium (los otros no, salvo que el CM lo marque)');
    await su("select public.cfx_modulos_dar($1, 'completo', 15, 'regalo')", [n]);
    let ph = (await su('select premium_hasta from public.talleres where id = $1', [tid]))[0].premium_hasta;
    ok(!ph || new Date(ph) < new Date(), '#6 pack REGALADO: no da Premium (solo el pagado)');
    await su("select public.cfx_modulos_dar($1, 'completo', 30, 'pago')", [n]);
    ph = (await su('select premium_hasta from public.talleres where id = $1', [tid]))[0].premium_hasta;
    const dias = ph ? Math.round((new Date(ph) - Date.now()) / 864e5) : 0;
    ok(dias === 30, '#6 pack Completo PAGADO 30 días → ⭐ Premium hasta ' + dias + ' días');
    await su("select public.cfx_modulos_dar($1, 'basico', 30, 'pago')", [n]);
    const ph2 = (await su('select premium_hasta from public.talleres where id = $1', [tid]))[0].premium_hasta;
    ok(String(ph2) === String(ph), '#6 otro pack pagado no toca Premium');
    await su('update public.talleres set premium_hasta = null where id = $1', [tid]);
    await su('delete from public.cfx_modulos_negocio where negocio = $1', [n]);

    // ---------- UI #12: Puntos apagado en el CM → la hoja lo dice y tiene botón ----------
    await su("update public.cfx_modulos_registro set prendido = false where clave = 'puntos'");
    await p.setViewportSize({ width: 320, height: 680 });
    await entrar(p, t.base, url, email, 'clave123'); await p.waitForTimeout(2500); await t.sinModales(p);
    await p.evaluate(() => { location.hash = '#mas'; }); await p.waitForTimeout(1200);
    await p.locator('text=Puntos y premios >> visible=true').first().click(); await p.waitForTimeout(2000);
    const btn = p.locator('[data-ofrecer="puntos"] >> visible=true');
    ok(await btn.count() === 1, '#12 hoja 🎟️ Puntos (módulo apagado, venta apagada): botón "🧩 Ver el módulo" (antes solo Cerrar)');
    if (await btn.count()) {
      await btn.first().click(); await p.waitForTimeout(1500);
      const dl = p.locator('dialog[data-cfx-no-prendido="puntos"]');
      ok(await dl.count() === 1 && /aún no está prendido/i.test(await dl.innerText()), '#12 tocarlo dice "Este módulo aún no está prendido" (antes no pasaba nada)');
      await t.foto('g198d-no-prendido');
    }
    await t.sinModales(p);
    // prendido en el CM → la hoja ya trae la configuración de puntos
    await su("update public.cfx_modulos_registro set prendido = true where clave = 'puntos'");
    await p.reload(); await p.waitForTimeout(2500); await t.sinModales(p);
    await p.evaluate(() => { location.hash = '#mas'; }); await p.waitForTimeout(1200);
    await p.locator('text=Puntos y premios >> visible=true').first().click(); await p.waitForTimeout(2000);
    ok(await p.locator('#ptC').isVisible().catch(() => false), '#12 prendido en el CM → Más → 🎟️ Puntos ya se usa (cada cuánto 1 punto + premios)');
    await t.sinModales(p);

    // ---------- UI #6: Mi plan con venta apagada (módulos gratis por ahora) ----------
    const plan = async () => { await p.reload(); await p.waitForTimeout(2500); await p.evaluate(() => document.querySelectorAll('dialog[open]').forEach((d) => d.close()));
      await p.evaluate(() => { location.hash = '#mas'; }); await p.waitForTimeout(1200); await p.locator('text="Plan" >> visible=true').first().click(); await p.waitForTimeout(3500); };
    await plan();
    const txt = (await p.evaluate(() => (document.querySelector('.cfxp') || {}).innerText || '')).replace(/\s+/g, ' ');
    ok(/Cómo funciona/.test(txt) && /Todos parten en/.test(txt) && /por ahora son gratis/.test(txt), '#6 Mi plan: ℹ️ Cómo funciona (todos parten Free · Premium · módulos gratis por ahora)');
    ok(/pack con todos los módulos trae/i.test(txt), '#6 Mi plan: 💎 el pack con todos los módulos trae Premium gratis');
    ok(/Módulos: \d+ en tu app, gratis por ahora/.test(txt), '#6 Tu plan: qué usa ("Módulos: N en tu app, gratis por ahora")');
    ok(/Por ahora todos los módulos son gratis/.test(txt) && !/\$0\b/.test(txt), '#6 🧩 Módulos con venta apagada: lista "En tu app" y sin precios $0');
    const fuera = await p.evaluate(() => [...document.querySelectorAll('.cfxp *')].filter((x) => x.getClientRects().length && x.getBoundingClientRect().right > innerWidth + 1).length);
    ok(fuera === 0, '#6 a 320 px nada se sale (' + fuera + ')');
    await t.foto('g198d-plan-gratis');
    await t.sinModales(p);

    // ---------- UI #6: venta prendida → qué paga + pack con Premium ----------
    await su("update public.cfx_config set valor = valor || '{\"activo\": true}' where clave = 'modulos_venta'");
    await su("select public.cfx_modulos_dar($1, 'stock', 30, 'pago')", [n]);
    await p.reload(); await p.waitForTimeout(2500); await t.sinModales(p);
    await plan();
    const tx2 = (await p.evaluate(() => (document.querySelector('.cfxp') || {}).innerText || '')).replace(/\s+/g, ' ');
    ok(/Módulos: \d+ en uso \(1 pagado/.test(tx2), '#6 Tu plan con venta prendida: "Módulos: N en uso (1 pagado …)"');
    ok(/Incluye Premium gratis/.test(tx2), '#6 tienda: el pack Completo dice "⭐ Incluye Premium gratis"');
    ok(/pagas solo los que usas/.test(tx2), '#6 Cómo funciona con venta prendida: "pagas solo los que usas"');
    await t.foto('g198d-plan-venta');
  } catch (e) { ok(false, 'error: ' + (e && e.message)); }
  await t.cerrar();
  console.log(f ? '✗ ' + f + ' fallas' : '✓ todo OK'); process.exit(f ? 1 : 0);
})();
