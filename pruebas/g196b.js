// G196 b · Despega #18: en computador (≥ 900 px, menú AL LADO) la ventana de Mensajes quedaba en 320 px (se restaba el alto del menú lateral) → cortada.
// #19 (núcleo modulos.js, las 6): packs ordenados según el ancho REAL de la ventana (antes 3 columnas apretadas dentro de la hoja de PC),
// chips en una línea, precio sin cortarse y pack con muchos módulos (Completo) con 6 a la vista + "+N más".
// #14 🏷️ código (SKU) correlativo de los productos físicos (los ya creados reciben uno; servicios no), editable, en Caja y vitrina.
// #15 carga masiva: la planilla trae un ejemplo de SERVICIO y columna Código. FALLA con lo viejo.
const { abrir } = require('./h'); const { APPS, entrar, execSync } = require('./apps6');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const M = (k, n) => ({ clave: k, nombre: n, detalle: 'x', precio: 990, lista: 990, vende: true });
const NOMBRES = ['Chat', 'Calificaciones', 'Cupones', 'Tarjeta de sellos', 'Recordar carrito', 'Para vender más', 'Vender en vivo', 'Giftcards', 'Reservas', 'Estadísticas', 'Envíos'];
const DATOS = {
  activo: true, dueno: true, premium: false, descuento: 0, anual_meses: 10, prueba_dias: 7,
  modulos: NOMBRES.map((n, i) => M('m' + i, n)),
  packs: [
    { clave: 'p1', nombre: 'Básico', detalle: 'Para que vuelvan a comprarte', precio: 1393, lista: 1990, suelto: 2970, modulos: ['m1', 'm2', 'm3'] },
    { clave: 'p2', nombre: 'Normal', detalle: 'Vende más todos los días', precio: 2093, lista: 2990, suelto: 7920, destacado: true, modulos: ['m0', 'm1', 'm2', 'm3', 'm4', 'm6'] },
    { clave: 'p3', nombre: 'Completo', detalle: 'Todos los módulos, también los nuevos', precio: 2793, lista: 3990, suelto: 20790, modulos: NOMBRES.map((n, i) => 'm' + i) },
  ],
};
(async () => {
  const [repo, db, prep] = APPS.despega;
  execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
  const t = await abrir(repo, db); const p = t.page;
  try {
    const [url, email] = await prep(t);
    await p.setViewportSize({ width: 1707, height: 748 });
    await entrar(p, t.base, url, email, 'clave123');
    // #18 Mensajes en PC
    await p.goto(t.base + '/apps/mensajes/'); await p.waitForTimeout(2500); await t.sinModales(p);
    const r = await p.evaluate(() => { const w = document.getElementById('wrap'), b = w.getBoundingClientRect(); return { h: b.height, bottom: b.bottom, nav: !!document.querySelector('nav.tabs.abajo') }; });
    ok(r.h > 560 && r.bottom <= 748 + 1, '#18 Mensajes en PC usa el alto de la pantalla (alto ' + Math.round(r.h) + ', abajo ' + Math.round(r.bottom) + ', menú ' + r.nav + ')');
    await t.foto('g196b-mensajes-pc');
    for (const [w, h] of [[360, 740], [320, 640]]) {
      await p.setViewportSize({ width: w, height: h }); await p.reload(); await p.waitForTimeout(2200); await t.sinModales(p);
      const m = await p.evaluate(() => { const w = document.getElementById('wrap').getBoundingClientRect(), n = document.querySelector('nav.tabs.abajo'); return { bottom: w.bottom, navTop: n ? n.getBoundingClientRect().top : innerHeight }; });
      ok(m.bottom <= m.navTop + 1, '#18 en celular ' + w + ' px el chat sigue terminando sobre el menú (' + Math.round(m.bottom) + ' ≤ ' + Math.round(m.navTop) + ')');
    }
    // #19 Packs dentro de una ventana de 560 px en pantalla de PC
    await p.setViewportSize({ width: 1707, height: 748 });
    for (const tema of ['light', 'dark']) {
      await p.emulateMedia({ colorScheme: tema }); await p.goto(t.base + '/'); await p.waitForTimeout(1800); await t.sinModales(p);
      const x = await p.evaluate(async (D) => {
        if (!window.CFX_MODULOS_TIENDA) return { error: 'sin CFX_MODULOS_TIENDA' };
        const z = document.createElement('div'); z.style.cssText = 'width:520px;padding:12px;position:fixed;left:40px;top:10px;z-index:99999;background:var(--bg,#fff);max-height:none';
        document.body.appendChild(z); await CFX_MODULOS_TIENDA.montar(z, { rpc: async () => JSON.parse(JSON.stringify(D)) }).cargar();
        const caja = (e) => e.getBoundingClientRect(), packs = [...z.querySelectorAll('.cfxm-pack')];
        const out = {
          anchos: packs.map((e) => Math.round(caja(e).width)),
          chipAlto: Math.max(...[...z.querySelectorAll('.cfxm-pack .cfxm-chips span')].filter((e) => e.getClientRects().length).map((e) => caja(e).height)),
          precioAlto: Math.max(...packs.map((e) => caja(e.querySelector('.cfxm-precio')).height)),
          completoVis: [...packs[2].querySelectorAll('.cfxm-chips span')].filter((e) => e.checkVisibility()).length,
          mas: (packs[2].querySelector('.cfxm-mas summary') || {}).textContent || '',
          fuera: [...z.querySelectorAll('*')].filter((e) => e.getClientRects().length && caja(e).right > caja(z).right + 1).length,
        };
        const d = packs[2].querySelector('.cfxm-mas'); if (d) { d.open = true; out.abiertos = [...packs[2].querySelectorAll('.cfxm-chips span')].filter((e) => e.checkVisibility()).length; await new Promise((r) => setTimeout(r, 50)); out.alto = Math.round(caja(packs[2]).height); }
        if (!window.G196FOTO) { window.G196FOTO = 1; d && (d.open = false); return Object.assign(out, { z: true }); }
        z.remove(); return out;
      }, DATOS);
      if (x.z) { await t.foto('g196b-packs-pc'); await p.evaluate(() => document.querySelectorAll('body > div[style*="520px"]').forEach((e) => e.remove())); }
      if (x.error) { ok(false, x.error); continue; }
      ok(x.anchos.every((a) => a >= 240), '#19 ' + tema + ': cada pack con ancho cómodo en la ventana (' + x.anchos.join('/') + ')');
      ok(x.chipAlto <= 30, '#19 ' + tema + ': chips en una línea (alto ' + Math.round(x.chipAlto) + ')');
      ok(x.precioAlto < 40, '#19 ' + tema + ': precio en una línea (alto ' + Math.round(x.precioAlto) + ')');
      ok(x.completoVis === 6 && /\+5 más/.test(x.mas) && x.abiertos === 11, '#19 ' + tema + ': Completo 6 a la vista + "+5 más" que muestra los 11 (' + x.completoVis + ', "' + x.mas.trim() + '", ' + x.abiertos + ')');
      ok(!x.fuera, '#19 ' + tema + ': nada se sale de la ventana (' + x.fuera + ')');
    }
    // ---------- #14 SQL ----------
    const fs = require('fs'), sql = fs.readFileSync(repo + '/supabase/instalar.sql', 'utf8');
    const uid = (await t.sim.su("select id from public.profiles where email = 'tienda@x.cl'"))[0].id;
    const c = await t.sim.pool.connect(); await c.query("select set_config('request.jwt.claim.sub', $1, false)", [uid]);
    const q = (x, a) => c.query(x, a);
    // Base vieja: productos creados ANTES (sin código) → al correr el bloque G196 reciben 00001, 00002 por orden de creación; el servicio no.
    await t.sim.su('alter table public.catalog_items disable trigger catalog_vz_codigo').catch(() => {});
    await q("select public.catalog_upsert('k1', 'Polera roja', 9990, null, 'Ropa')"); await q("select public.set_stock('k1', 5)");
    await t.sim.su("update public.catalog_items set created_at = now() - interval '2 days' where client_key = 'k1'");
    await q("select public.catalog_upsert('k2', 'Jeans clásico', 19990, null, 'Ropa')"); await q("select public.set_stock('k2', 0)");
    await q("select public.catalog_upsert('k3', 'Diagnóstico', 5000, null, 'Servicio')");
    await t.sim.su("update public.catalog_items set codigo = null").catch(() => {});
    await t.sim.su('alter table public.catalog_items enable trigger catalog_vz_codigo').catch(() => {});
    const blq = (sql.match(/-- ---------- G196 #14[\s\S]*?(?=-- ---------- G195)/) || [''])[0];
    ok(!!blq, '#14 bloque G196 en instalar.sql');
    if (blq) { await t.sim.su(blq); await t.sim.su(blq); }  // re-ejecutable
    const cods = async () => Object.fromEntries((await t.sim.su('select client_key, codigo, tipo from public.catalog_items order by client_key')).map((r) => [r.client_key, r.codigo + '/' + r.tipo]));
    let m = await cods();
    ok(m.k1 === '00001/producto' && m.k2 === '00002/producto' && /^null\/servicio$/.test(m.k3), '#14 los ya creados reciben código correlativo; el servicio no: ' + JSON.stringify(m));
    await q("select public.catalog_upsert('k4', 'Gorro lana', 4990, null, 'Ropa')"); await q("select public.set_stock('k4', 3)");
    m = await cods(); ok(m.k4 === '00003/producto', '#14 producto nuevo con stock → siguiente correlativo: ' + m.k4);
    ok((await q("select public.catalogo_codigo('k4', 'GOR-01') r")).rows[0].r === 'GOR-01', '#14 el dueño cambia el código');
    let err = ''; try { await q("select public.catalogo_codigo('k1', 'GOR-01')"); } catch (e) { err = e.message; }
    ok(/ya lo tiene otro/.test(err), '#14 código repetido en la misma tienda → aviso claro: ' + err);
    err = ''; try { await q("select public.catalogo_codigo('k1', 'con espacio')"); } catch (e) { err = e.message; }
    ok(/sin espacios/.test(err), '#14 código con espacios se rechaza en el servidor');
    ok((await q("select public.catalogo_codigo('k4', '') r")).rows[0].r === '00003', '#14 vacío = vuelve a uno automático (siguiente libre)');
    const slug = (await t.sim.su('select slug from public.profiles where id = $1', [uid]))[0].slug;
    await c.query("select set_config('request.jwt.claim.sub', '', false)");
    const pub = (await q('select public.catalogo_codigos(null, $1) r', [slug])).rows[0].r;
    ok(pub.k1 === '00001' && !pub.k3, '#14 la vitrina pública ve los códigos: ' + JSON.stringify(pub));
    c.release();
    // ---------- #14 / #15 Caja ----------
    await p.setViewportSize({ width: 360, height: 740 }); await p.emulateMedia({ colorScheme: 'dark' });
    await p.goto(t.base + '/apps/caja/#productos'); await p.waitForTimeout(3500); await t.sinModales(p);
    await p.evaluate(() => { const b = document.querySelector('nav.tabs button[data-v="productos"]'); if (b) b.click(); }); await p.waitForTimeout(800);
    const lista = await p.locator('#listaProds').innerText().catch(() => '');
    ok(/Cód\. 00001/.test(lista) && /Cód\. 00002/.test(lista) && !/Diagnóstico[^\n]*\n[^\n]*Cód\./.test(lista), '#14 Caja → Productos muestra el código (no en el servicio)');
    ok(await p.locator('#p-codigo').isVisible(), '#14 campo Código en el formulario');
    await p.fill('#fxProd input[type=search], #fxProd input', '00002').catch(() => {}); await p.waitForTimeout(500);
    const fil = await p.locator('#listaProds').innerText().catch(() => '');
    ok(/Jeans/.test(fil) && !/Polera/.test(fil), '#14 buscar por código encuentra el producto');
    await t.foto('g196b-caja-codigos'); ok(await t.anchoOk(p), 'ancho ok (caja 360)');
    await p.locator('#impPlanD summary').click(); await p.waitForTimeout(1200);
    const pl = await p.locator('#impPlanD').evaluate((e) => e.querySelector('summary').textContent + ' ' + (e.querySelector('pre') || {}).textContent).catch(() => '');
    ok(/servicios/i.test(pl) && /Código/.test(pl) && /Asesoría de ejemplo[^\n]*servicio/.test(pl), '#15 planilla: productos y servicios + ejemplo de servicio + columna Código');
    const ejs = await p.evaluate(() => [...document.querySelectorAll('#impPlanilla a[download], #impPlanilla button')].map((b) => b.textContent).join(' | '));
    console.log('   planilla:', ejs.slice(0, 160));
    // ---------- #14 vitrina ----------
    await p.goto(t.base + '/t/?s=' + slug); await p.waitForTimeout(3000); await t.sinModales(p);
    const vit = await p.locator('#grid').innerText().catch(() => '');
    ok(/Cód\. 00001/.test(vit), '#14 la vitrina muestra el código');
    const agot = await p.$$eval('#grid .item', (xs) => xs.map((x) => (x.querySelector('a[href*="mensajes"]') || {}).href || '').filter((h) => /llegar/.test(decodeURIComponent(h))).map(decodeURIComponent));
    ok(agot.length === 1 && /cód\. 00002/.test(agot[0]), '#14 agotado → "¿Cuándo llega?" con el código: ' + agot.join(' '));
    await t.foto('g196b-vitrina');
  } catch (e) { ok(false, e.message); } finally { await t.cerrar(); }
  console.log(f ? '✗ ' + f + ' fallas' : '✓ todo bien'); process.exit(f ? 1 : 0);
})();
