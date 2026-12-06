// G81 · a) CM → Apps → 🧩: cards con espacio + campaña con botones de un toque (✅ Todos, meses, 15/30/60/90 días)
//       b) íconos por contexto: "📣 Compartir" ya no sale con parlante · c) (aparte) · d) 🔑 keys de módulos/packs en lote, 1 uso.
// FALLA con el código viejo (dialog .card margin 0, sin .cfx-chips, sin columna item ni cfx_key_dar).
// Uso: ANCHO=320 node g81.js
const { abrir } = require('./h');
const { execSync } = require('child_process');
(async () => {
  let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
  execSync(__dirname + '/base.sh /home/user/saas p_g81', { stdio: 'ignore' });
  const t = await abrir('/home/user/saas', 'p_g81'); const p = t.page, su = t.sim.su;
  const como = async (email, expr) => (await su("select " + expr + " as r from (select set_config('request.jwt.claim.sub', (select id::text from auth.users where email = $1), true)) x", [email]))[0].r;
  try {
    await t.sim.crearUsuario('juanjosuecastilloloyola@gmail.com', 'admin123'); await t.sim.crearUsuario('tienda@x.cl', 'clave123');
    await su("select public.cfx_modulos_fichas(array['chat', 'cupones'])");  // G195: fichas en el registro
    await su("update public.cfx_config set valor = valor || '{\"activo\": true, \"precio\": 1490}' where clave = 'modulos_venta'");
    await p.goto(t.base + '/'); await p.fill('input[type=email]', 'juanjosuecastilloloyola@gmail.com'); await p.fill('input[type=password]', 'admin123'); await p.press('input[type=password]', 'Enter');
    await p.waitForURL(/admin/); await p.waitForTimeout(800); await t.sinModales();
    // ---- a) cards y campaña ----
    await p.goto(t.base + '/admin/#apps'); await p.waitForTimeout(5000); await t.sinModales();
    await p.click('[data-app=cm] [data-a=rec]'); await p.waitForTimeout(2500);
    // G195: la campaña pasó a CM → Control → 🧩 Módulos → 📢 Ofertas (cards con espacio, módulos en cajón, fecha)
    await p.click('[data-app=cm] [data-a=mod]'); await p.waitForTimeout(2500);
    await p.click('#ctlCuerpo [data-t=ofertas]'); await p.waitForTimeout(600); await p.click('#oNueva'); await p.waitForTimeout(500);
    const a0 = await p.evaluate(() => ({ card: !!document.querySelector('#mCuerpo .card'), cajon: !!document.querySelector('#oIt .cj'), fecha: /^\d{4}-\d{2}-\d{2}$/.test(document.querySelector('#oHas').value), ancho: document.documentElement.scrollWidth <= innerWidth + 1 }));
    ok(a0.card && a0.cajon && a0.fecha && a0.ancho, 'a) 📢 Oferta: tarjeta, módulos en cajón y fecha sugerida (320 px) ' + JSON.stringify(a0));
    await t.foto('g81_campana');
    // ---- b) íconos por contexto ----
    const ic = await p.evaluate(() => { const el = document.createElement('div'); el.innerHTML = '<button>📣 Compartir</button><button>📣 Oferta</button><button>✅ Notificaciones</button><span><i>📣</i> <b>Compartir</b></span>';
      document.body.appendChild(el); window.CodeFixIconos.procesar(el); return [...el.querySelectorAll('svg')].map((s) => s.querySelector('circle[cx="18"][cy="5"]') ? 'compartir' : s.innerHTML.slice(0, 12)); });
    ok(ic[0] === 'compartir' && ic[1] !== 'compartir' && ic[2] !== 'compartir' && ic[3] === 'compartir', 'b) 📣 Compartir → ícono compartir (Oferta y ✅ quedan) ' + JSON.stringify(ic));
    // ---- d) keys de módulos en lote ----
    await p.goto(t.base + '/admin/#control'); await p.waitForTimeout(4000); await t.sinModales();
    await p.click('[data-s=keys]'); await p.waitForTimeout(1500);
    const op = await p.evaluate(() => [...document.querySelectorAll('#kI option')].map((o) => o.value));
    ok(op[0] === '' && op.includes('chat') && op.includes('cupones'), 'd) Qué activa: Premium + módulos + packs ' + JSON.stringify(op));
    await p.click('#kI'); await p.waitForTimeout(400);
    const c2 = await p.evaluate(() => { const g = document.querySelector('dialog.cfx-el[open]'); return g && [g.querySelector('.cfx-el-cab b').textContent, [...g.querySelectorAll('.cfx-el-op')].map((b) => b.textContent)]; });
    ok(c2 && /Qué activa/.test(c2[0]) && c2[1].some((x) => /Chat/.test(x)), 'c) 📋 lista propia (hoja) en "Qué activa" ' + JSON.stringify(c2 && c2[0]));
    await t.foto('g81_lista');
    await p.locator('dialog.cfx-el .cfx-el-op', { hasText: 'Chat' }).click(); await p.waitForTimeout(400);
    ok(await p.evaluate(() => document.querySelector('#kI').value === 'chat' && document.querySelector('#kR').disabled && document.querySelector('#kR').value === 'negocio' && getComputedStyle(document.querySelector('#kRl')).display !== 'none'), 'c) elegir en la hoja pone el valor y avisa (change)'); await p.click('[data-grupo=kN] [data-v="5"]'); await p.click('[data-grupo=kD] [data-v="90"]');
    ok(await p.evaluate(() => document.querySelector('#kR').disabled && document.querySelector('#kR').value === 'negocio' && getComputedStyle(document.querySelector('#kRl')).display !== 'none'), 'd) módulo: "Para" visible y fijo en Negocio (no se oculta)');
    await p.click('#kG'); await p.waitForTimeout(1200);
    const txt = await p.locator('#kOut pre').innerText(), cods = txt.match(/CFX-[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}/g) || [];
    const cop = await p.locator('#kCop').innerText();
    ok(cods.length === 5 && /90 días/.test(txt) && /Tengo una key/.test(txt) && /Copiar todas \(5\)/.test(cop), 'd) lote de 5 con 📋 Copiar todas ' + JSON.stringify(txt.slice(0, 60)));
    await t.foto('g81_keys');
    const db = await su("select count(*)::int n, min(item) i, min(dias) d from cfx_keys where item = 'chat'");
    ok(db[0].n === 5 && db[0].d === 90, 'd) 5 keys de chat x 90 días en la base');
    // Canje: negocio
    const r1 = await como('tienda@x.cl', "public.cfx_key_canjear('" + cods[0] + "')");
    const m1 = await su("select round(extract(epoch from hasta - now()) / 86400) d, origen from cfx_modulos_negocio where modulo = 'chat'");
    ok(r1.item === 'chat' && m1.length === 1 && m1[0].d >= 89 && m1[0].d <= 90, 'd) canjear: chat activo 90 días ' + JSON.stringify([r1, m1]));
    const r2 = await como('tienda@x.cl', "public.cfx_key_canjear('" + cods[0] + "')");
    ok(r2.error && /ya usada/.test(r2.error), 'd) 1 solo uso');
    const r3 = await como('tienda@x.cl', "public.cfx_key_canjear('" + cods[1] + "')");
    const sin = (await su("select usada_por is null u from cfx_keys where ultimos = '" + cods[1].slice(-4) + "'"))[0].u;
    ok(r3.error && /Ya tienes/.test(r3.error) && sin, 'd) módulo ya activo: no gasta la key ' + JSON.stringify(r3));
    let e1 = ''; try { await como('tienda@x.cl', "public.cfx_keys_crear(1, 'negocio', 30, '', 'chat')"); } catch (x) { e1 = x.message; }
    ok(/Solo|admin|permiso|autoriz/i.test(e1), 'd) un negocio no puede crear keys ' + e1.slice(0, 40));
    let e2 = ''; try { await como('juanjosuecastilloloyola@gmail.com', "public.cfx_keys_crear(1, 'cliente', 30, '', 'chat')"); } catch (x) { e2 = x.message; }
    ok(/no válido/.test(e2), 'd) key de módulo para cliente: no');
    // Premium sigue igual
    const pr = await como('juanjosuecastilloloyola@gmail.com', "public.cfx_keys_crear(1, 'negocio', 30)");
    const r4 = await como('tienda@x.cl', "public.cfx_key_canjear('" + pr[0] + "')");
    ok(r4.nombre === 'Premium' && r4.dias === 30 && r4.hasta, 'd) key Premium sigue funcionando ' + JSON.stringify(r4));
  } catch (x) { f++; console.log('✗ ERROR', x.message); await t.foto('g81_error').catch(() => {}); }
  await t.cerrar();
  console.log(f ? 'FALLAS: ' + f : 'TODO OK'); process.exit(f ? 1 : 0);
})();
