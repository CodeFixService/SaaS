// G203 · Paso 6/6 · G3 Despega + G4 BiciTaller + G5 CM y ➕ (320 px, oscuro). Uso: node g203.js [G3|G4|G5]  (base local INDUCCION §2)
// G3 Despega: la barra de abajo no cambia de visibilidad en un scroll largo · texto de packs (+1/+3/+5) sin cortar · 🔎 una sola vez en Ajustes.
// G4 BiciTaller: Premium del cliente con precio $0 se activa gratis y la ventana se cierra.
// G5 CM: el aviso de razón social dice dónde ponerla · el ➕ del menú sigue el color de la app (también con Premium) en Despega y el CM.
process.env.ANCHO = process.env.ANCHO || '320';
const { execSync } = require('child_process');
const { abrir } = require('./h');
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
const solo = process.argv[2];
const base = (repo, db) => execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });

async function entrar(t, p, email, clave) {
  await p.goto(t.base + '/'); await p.waitForTimeout(1200);
  await p.fill('input[type=email]:visible', email); await p.fill('input[type=password]:visible', clave || 'clave123'); await p.press('input[type=password]:visible', 'Enter');
  await p.waitForTimeout(3000); await t.sinModales(p);
}

// ➕ del menú: color de fondo con Premium encendido, para 2 colores de la app distintos.
async function masSigueColor(p) {
  return p.evaluate(async () => {
    document.documentElement.classList.add('cfx-premium');
    const mas = document.querySelector('nav.cfx-barra > .cfx-mas'); if (!mas) return { error: 'sin ➕' };
    const fondo = () => { const e = innerWidth >= 900 ? mas : (mas.querySelector('.cfx-ico') || mas.firstElementChild || mas); const c = getComputedStyle(e); return c.backgroundImage !== 'none' ? c.backgroundImage : c.backgroundColor; };
    const r = [];
    for (const c of ['#e11d48', '#16a34a']) { window.CFX_PERFIL.pintarColor(c); await new Promise((s) => setTimeout(s, 300)); r.push(fondo()); }
    return { rojo: r[0], verde: r[1] };
  });
}
const masOk = (m) => !!m && !m.error && m.rojo !== m.verde && /225, 29, 72/.test(m.rojo) && /22, 163, 74/.test(m.verde) && !/247, 215, 116/.test(m.rojo + m.verde);

async function g3() {
  base('/home/user/Aplicaciones', 'p_g203a');
  const t = await abrir('/home/user/Aplicaciones', 'p_g203a');
  const p = t.page; await p.emulateMedia({ colorScheme: 'dark' });
  try {
    const u = await t.sim.crearUsuario('tienda@x.cl', 'clave123', { tipo: 'negocio', empresa: 'Tienda Ana' });
    await t.sim.su("insert into public.user_invites (email, nombre, role, negocio_id) values ('cli@x.cl','Pepe','client',$1)", [u.id]);
    await t.sim.crearUsuario('cli@x.cl', 'clave123');
    await t.sim.su('update public.profiles set terms_at = now()');
    await entrar(t, p, 'tienda@x.cl');
    // 1) #24 La barra de abajo queda fija: en un scroll largo (bajando y subiendo de a poco) nunca se esconde.
    const bar = await p.evaluate(async () => {
      const n = document.querySelector('nav.cfx-barra'); if (!n) return { error: 'sin barra' };
      const s = document.createElement('div'); s.style.height = '4000px'; document.body.appendChild(s);
      const vis = () => !n.classList.contains('cfx-escondida') && n.getBoundingClientRect().bottom <= innerHeight + 2 && getComputedStyle(n).visibility !== 'hidden';
      const est = []; const paso = async (dy) => { scrollBy(0, dy); await new Promise((r) => setTimeout(r, 120)); est.push(vis()); };
      for (let i = 0; i < 25; i++) await paso(120);
      for (let i = 0; i < 6; i++) { await paso(-40); await paso(60); }
      s.remove(); scrollTo(0, 0);
      return { pasos: est.length, cambios: est.filter((v, i) => i && v !== est[i - 1]).length, siempre: est.every(Boolean) };
    });
    ok(!bar.error && bar.siempre && bar.cambios === 0, 'G3 · la barra de abajo no cambia de visibilidad en un scroll largo ' + JSON.stringify(bar));
    // 2) #27 Texto de packs (+1 Para partir / +3 Más elegido / +5 Equipo grande) sin cortar a 320 px.
    const pk = await p.evaluate(async () => {
      if (!window.CFX_EQUIPOS) return { error: 'sin CFX_EQUIPOS' };
      const el = document.createElement('div'); el.id = 'g203eq'; el.style.cssText = 'padding:12px'; (document.querySelector('main') || document.body).prepend(el);
      const D = { venta: true, max: 20, base: 2, tope: 2, abiertos: 1, precio: 1990, lista: 2490, anual_meses: 10, extra: 0 };
      await window.CFX_EQUIPOS.tienda(el, { rpc: async () => D }).cargar(); await new Promise((r) => setTimeout(r, 300));
      const bs = Array.from(el.querySelectorAll('.cfx-eqt-chips button'));
      return { n: bs.length, txt: bs.map((b) => b.innerText.replace(/\s+/g, ' ').trim()),
        corte: bs.filter((b) => b.scrollWidth > b.clientWidth + 1 || Array.from(b.querySelectorAll('small')).some((s) => s.scrollWidth > s.clientWidth + 1 || s.getBoundingClientRect().right > b.getBoundingClientRect().right + 1)).length,
        // una palabra cortada en 2 renglones = su rango tiene más de 1 caja
        palabraRota: bs.some((b) => { const s = b.querySelector('small'); if (!s) return false; const w = document.createTreeWalker(s, NodeFilter.SHOW_TEXT); let nd;
          while ((nd = w.nextNode())) { const re = /\S+/g; let m; while ((m = re.exec(nd.data))) { const r = document.createRange(); r.setStart(nd, m.index); r.setEnd(nd, m.index + m[0].length); if (new Set(Array.from(r.getClientRects()).map((x) => Math.round(x.top))).size > 1) return true; } } return false; }) };
    });
    ok(!pk.error && pk.n === 3 && pk.corte === 0 && !pk.palabraRota && pk.txt.some((x) => /Para partir/.test(x)), 'G3 · texto de packs sin cortar (scrollWidth ≤ clientWidth) ' + JSON.stringify(pk));
    await t.foto('g203-packs');
    // ➕ (para G5): el + del menú de Despega sigue el color elegido aun con Premium.
    const md = await masSigueColor(p);
    ok(masOk(md), 'G5 · Despega: el ➕ usa el color de la app (cambiar el color cambia el ➕) ' + JSON.stringify(md));
    await p.evaluate(() => document.getElementById('g203eq') && document.getElementById('g203eq').remove());
    // 3) #25 🔎 una sola vez en Ajustes (negocio y cliente), arriba; al abrir una opción no aparece otra.
    const cuentaBus = (q) => q.evaluate(() => { const v = Array.from(document.querySelectorAll('input')).filter((i) => i.offsetParent && /buscar/i.test(i.placeholder || ''));
      const cab = document.querySelector('.cfx-mm-cab'); return { n: v.length, ph: v.map((i) => i.placeholder), arriba: !!(v[0] && cab && (v[0].compareDocumentPosition(cab) & Node.DOCUMENT_POSITION_FOLLOWING)) }; });
    await p.goto(t.base + '/#cuenta'); await p.waitForTimeout(2500); await t.sinModales();
    const b1 = await cuentaBus(p);
    const op = p.locator('.cfx-aj > [data-k]:visible').first();
    if (await op.count()) { await op.click().catch(() => {}); await p.waitForTimeout(1200); }
    const b2 = await p.evaluate(() => Array.from(document.querySelectorAll('.cfx-hoja-m input, dialog[open] input')).filter((i) => i.offsetParent && /buscar/i.test(i.placeholder || '')).length);
    ok(b1.n === 1 && b1.arriba && b2 === 0, 'G3 · 🔎 aparece 1 sola vez en Ajustes del negocio, arriba (y no dentro de cada opción) ' + JSON.stringify({ b1, enOpcion: b2 }));
    await t.foto('g203-buscar-negocio');
    const { page: q } = await t.nuevo(); await q.emulateMedia({ colorScheme: 'dark' });
    await entrar(t, q, 'cli@x.cl');
    await q.goto(t.base + '/#cuenta'); await q.waitForTimeout(2500); await t.sinModales(q);
    const c1 = await cuentaBus(q);
    ok(c1.n === 1 && c1.arriba, 'G3 · 🔎 aparece 1 sola vez en Ajustes del cliente, arriba ' + JSON.stringify(c1));
    ok(await t.anchoOk(q), 'G3 · ajustes del cliente sin scroll de lado a 320 px');
    await t.foto('g203-buscar-cliente', q);
  } catch (e) { ok(false, 'G3 · ' + e.message.split('\n')[0]); await t.foto('g203-g3-error').catch(() => {}); }
  const err = t.errores.filter((e) => !/favicon|net::|Failed to load resource/.test(e));
  if (err.length) console.log('   errores consola G3:', err.slice(0, 5).join(' | '));
  await t.cerrar();
}

async function g4() {
  base('/home/user/Taller', 'p_g203t');
  const t = await abrir('/home/user/Taller', 'p_g203t');
  try {
    await t.sim.crearUsuario('taller@x.cl', 'clave123', { rol: 'taller', taller_nombre: 'Bici Ana', nombre: 'Ana' });
    const tid = (await t.sim.su('select id from talleres'))[0].id;
    await t.sim.su("insert into public.invitaciones (email, nombre, rol, taller_id) values ('cli@x.cl','Pepe','cliente',$1)", [tid]);
    await t.sim.crearUsuario('cli@x.cl', 'clave123');
    // Promoción: Premium del cliente a $0.
    await t.sim.su("update public.cfx_config set valor = jsonb_set(jsonb_set(valor, '{cliente}', coalesce(valor->'cliente', '{}'::jsonb)), '{cliente}', coalesce(valor->'cliente', '{}'::jsonb) || '{\"mensual\":0,\"anual\":0}') where clave = 'pagos'");
    const q = t.page; await q.emulateMedia({ colorScheme: 'dark' });
    await entrar(t, q, 'cli@x.cl');
    await q.goto(t.base + '/cliente/#plan'); await q.waitForTimeout(2500); await t.sinModales(q);
    await q.click('[data-v=plan]').catch(() => {}); await q.waitForTimeout(1500);
    const boton = await q.locator('#pPagar').innerText().catch(() => '');
    await q.click('#pPagar').catch(() => {}); await q.waitForTimeout(2500);
    const dlg = q.locator('dialog.cfx-pago[open]');
    const antes = (await dlg.count()) ? await dlg.innerText() : '';
    await q.click('dialog.cfx-pago[open] [data-gratis]').catch(() => {}); await q.waitForTimeout(2500);
    const despues = (await dlg.count()) ? await dlg.innerText() : '';
    await t.foto('g203-premium-gratis', q);
    await q.click('dialog.cfx-pago[open] [data-x]').catch(() => {}); await q.waitForTimeout(3500);
    const cerrada = (await q.locator('dialog.cfx-pago[open]').count()) === 0;
    ok(/gratis/i.test(antes) && /Eres Premium hasta/.test(despues) && cerrada,
      'G4 · Premium del cliente a $0 se activa gratis y la ventana se cierra ' + JSON.stringify({ boton: boton.slice(0, 45), antes: antes.slice(0, 60), despues: despues.slice(0, 50), cerrada }));
  } catch (e) { ok(false, 'G4 · ' + e.message.split('\n')[0]); }
  const err = t.errores.filter((e) => !/favicon|net::|Failed to load resource/.test(e));
  if (err.length) console.log('   errores consola G4:', err.slice(0, 5).join(' | '));
  await t.cerrar();
}

async function g5() {
  base('/home/user/SaaS', 'p_g203c');
  const t = await abrir('/home/user/SaaS', 'p_g203c');
  const p = t.page; await p.emulateMedia({ colorScheme: 'dark' });
  try {
    const adm = (await t.sim.su('select public.admin_email() e'))[0].e;  // el correo del admin sale de la base (no se escribe aquí)
    await t.sim.crearUsuario(adm, 'admin123');
    await entrar(t, p, adm, 'admin123');
    await p.waitForURL(/admin/).catch(() => {}); await p.waitForTimeout(800); await t.sinModales();
    await p.click('[data-v=pagos]').catch(() => {}); await p.waitForTimeout(3000);
    const av = await p.locator('[data-cfx-empresa-falta]').innerText().catch(() => '');
    await p.click('#empIr').catch(() => {}); await p.waitForTimeout(900);
    const foco = await p.evaluate(() => document.activeElement && document.activeElement.id);
    ok(/Dónde:.*Pagos.*Datos de tu empresa/s.test(av) && foco === 'emp_razon', 'G5 · CM: el aviso de razón social nombra dónde ponerla y ✏️ lleva al campo ' + JSON.stringify({ aviso: av.slice(0, 110), foco }));
    await t.foto('g203-cm-razon');
    const mc = await masSigueColor(p);
    ok(masOk(mc), 'G5 · CM: el ➕ usa el color de la app (cambiar el color cambia el ➕) ' + JSON.stringify(mc));
  } catch (e) { ok(false, 'G5 · ' + e.message.split('\n')[0]); }
  const err = t.errores.filter((e) => !/favicon|net::|Failed to load resource/.test(e));
  if (err.length) console.log('   errores consola G5:', err.slice(0, 5).join(' | '));
  await t.cerrar();
}

(async () => {
  if (!solo || solo === 'G3') await g3();
  if (!solo || solo === 'G4') await g4();
  if (!solo || solo === 'G5') await g5();
  console.log(f ? '✗ g203: ' + f + ' fallas' : '✓ g203 OK'); process.exit(f ? 1 : 0);
})();
