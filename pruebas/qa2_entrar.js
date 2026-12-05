// QA Paso 2 · Entrar / Inicio: ingreso, vacío, clave mala, olvidé, registro, términos, 1ª pantalla, recargar, salir y atrás, por cuenta.
// Uso: ANCHOS=360,820,1440 [TEMAS=light,dark] [ROLES=publico,negocio] node qa2_entrar.js <despega|barberia|taller|estaciona|libreta|cm>  → capturas/paso2/<app>/ e informe capturas/paso2-<app>.txt
const P = __dirname + '/';
const { abrir } = require(P + 'h');
const { revisar } = require(P + 'auditoria');
const fs = require('fs');
const { execSync } = require('child_process');
const ADM = 'juanjosuecastilloloyola@gmail.com';
const espera = (p, ms) => p.waitForTimeout(ms);

// ---- cosas cortadas (igual que celular.js) ----
const cortes = (p, donde) => p.evaluate((donde) => {
  const out = [], W = innerWidth;
  const nom = (e) => (e.getAttribute('aria-label') || e.textContent || e.value || e.tagName).trim().replace(/\s+/g, ' ').slice(0, 30);
  const enScroll = (e) => { for (let x = e.parentElement; x && x !== document.body; x = x.parentElement) { const s = getComputedStyle(x); if (/auto|scroll|hidden|clip/.test(s.overflowX) && x.getBoundingClientRect().right <= W + 1) return true; } return false; };
  const vis = (e) => { if (e.closest('details:not([open]) > :not(summary), [hidden], .cfx-oc, [aria-hidden=true]')) return false; const r = e.getBoundingClientRect(), s = getComputedStyle(e); return r.width > 2 && r.height > 2 && s.visibility !== 'hidden' && +s.opacity > 0.05 && r.bottom > 0 && r.top < innerHeight * 3; };
  document.querySelectorAll('button, a, input, select, textarea, label, img, h1, h2, h3, p, .chip, .pill, .card, table').forEach((e) => {
    if (!vis(e) || enScroll(e) || getComputedStyle(e).position === 'fixed' && e.getBoundingClientRect().left < -50) return;
    const r = e.getBoundingClientRect();
    if (r.right > W + 1 || r.left < -1) out.push(['grave', 'cortado por el borde (' + Math.round(r.left) + '→' + Math.round(r.right) + '): "' + nom(e) + '"']);
  });
  document.querySelectorAll('button, .btn, .chip, .pill, .tab, nav.cfx-barra a, nav.cfx-barra button').forEach((e) => {
    if (!vis(e) || !e.textContent.trim()) return;
    const s = getComputedStyle(e);
    if (e.scrollWidth > e.clientWidth + 2 && /hidden|clip/.test(s.overflowX + s.overflow)) out.push(['medio', 'texto cortado en botón: "' + nom(e) + '"']);
  });
  return out.map((x) => [x[0], donde + ': ' + x[1]]);
}, donde);

// ---- extras del paso 2: emojis sueltos visibles, campos sin etiqueta, botones chicos, contraste del texto de error, palabras partidas ----
const extras = (p, donde) => p.evaluate((donde) => {
  const out = [];
  const vis = (e) => { const r = e.getBoundingClientRect(), s = getComputedStyle(e); return r.width > 2 && r.height > 2 && s.visibility !== 'hidden' && s.display !== 'none' && +s.opacity > 0.05 && r.bottom > 0 && r.top < innerHeight * 2 && !e.closest('[hidden],.hidden,.oculto'); };
  // emojis en texto visible (no en <option>, ni textarea/input)
  const em = new Set(); const w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
  for (let n; (n = w.nextNode());) { const pa = n.parentElement; if (!pa || pa.closest('script,style,option,textarea,svg,.cfx-ayuda-txt,[aria-hidden=true]')) continue; const m = n.textContent.match(/\p{Extended_Pictographic}/gu); if (m && vis(pa)) m.forEach((x) => em.add(x)); }
  if (em.size) out.push(['bajo', 'emoji suelto en pantalla: ' + [...em].slice(0, 12).join(' ')]);
  // botones/links tocables chicos (< 40 px de alto) — solo los que tienen texto y no están en párrafos
  const chicos = [...document.querySelectorAll('button, a.btn, .btn')].filter((e) => vis(e) && e.getBoundingClientRect().height < 36 && e.textContent.trim() && !e.closest('p, .cfx-cab, nav.cfx-barra, header'));
  if (chicos.length) out.push(['bajo', 'botón bajo 36 px: ' + chicos.slice(0, 4).map((e) => '"' + e.textContent.trim().replace(/\s+/g, ' ').slice(0, 20) + '" ' + Math.round(e.getBoundingClientRect().height) + 'px').join(', ')]);
  // campos sin etiqueta
  const sin = [...document.querySelectorAll('input:not([type=hidden]):not([type=checkbox]):not([type=radio]), select, textarea')].filter((i) => vis(i) && !i.labels?.length && !i.getAttribute('aria-label') && !i.getAttribute('aria-labelledby') && !i.placeholder);
  if (sin.length) out.push(['medio', 'campo sin etiqueta: ' + sin.slice(0, 3).map((i) => i.id || i.name || i.type).join(', ')]);
  // palabra partida (una palabra que ocupa varias líneas en un título/botón)
  document.querySelectorAll('h1, h2, h3, button, .btn, b, strong').forEach((e) => { if (!vis(e)) return; const t = e.textContent.trim(); if (!t || t.length > 40 || /\s/.test(t)) return; const r = document.createRange(); r.selectNodeContents(e); if (r.getClientRects().length > 1 && e.getBoundingClientRect().width < 120) out.push(['medio', 'palabra partida: "' + t.slice(0, 20) + '"']); });
  // ancho del contenido principal en PC (formulario de ingreso demasiado ancho o angosto)
  return out.map((x) => [x[0], donde + ': ' + x[1]]);
}, donde);

// ---- estado de la pantalla: diálogos abiertos, recorrido, títulos ----
const estado = (p) => p.evaluate(() => {
  const vis = (e) => { const r = e.getBoundingClientRect(), s = getComputedStyle(e); return r.width > 2 && r.height > 2 && s.visibility !== 'hidden' && s.display !== 'none' && +s.opacity > 0.05; };
  const txt = (e) => (e.innerText || e.textContent || '').trim().replace(/\s+/g, ' ').slice(0, 140);
  const dlg = [...document.querySelectorAll('dialog[open], .cfx-hoja-m, .cfx-hoja, .modal:not([hidden]), [role=dialog]')].filter(vis).map(txt).filter(Boolean);
  const tour = [...document.querySelectorAll('[class*=tour], [id*=tour], [class*=Tour]')].filter(vis).map(txt).filter(Boolean);
  const h = [...document.querySelectorAll('h1, h2')].filter(vis).slice(0, 6).map(txt);
  const toast = [...document.querySelectorAll('.toast, #toast, .cfx-toast, [role=status]')].filter(vis).map(txt).filter(Boolean);
  const err = [...document.querySelectorAll('.err, .error, [class*=err]')].filter(vis).map(txt).filter(Boolean);
  return { url: location.pathname + location.search + location.hash, dlg: [...new Set(dlg)].slice(0, 3), tour: [...new Set(tour)].slice(0, 2), h, toast, err };
});

// Cierra lo que tapa (recorrido incluido) y devuelve qué cerró.
async function despejar(t, p) {
  for (let i = 0; i < 4; i++) {
    const hizo = await p.evaluate(() => {
      const vis = (e) => { const r = e.getBoundingClientRect(), s = getComputedStyle(e); return r.width > 2 && r.height > 2 && s.visibility !== 'hidden' && s.display !== 'none'; };
      const b = [...document.querySelectorAll('[class*=tour] button, [id*=tour] button, dialog[open] button, .cfx-hoja-m button, .modal:not([hidden]) button')].filter(vis)
        .find((x) => /saltar|omitir|cerrar|entendido|listo|ahora no|más tarde|despu[eé]s|no,? gracias|^✕$|^×$/i.test((x.textContent || x.getAttribute('aria-label') || '').trim()) || x.matches('[aria-label*=errar], .cerrar, .x, .modal-x'));
      if (b) { b.click(); return (b.textContent || b.getAttribute('aria-label') || '').trim().slice(0, 30); }
      return '';
    }).catch(() => '');
    if (!hizo) break; await espera(p, 400);
  }
  await t.sinModales(p).catch(() => {});
}

// Busca "Cerrar sesión / Salir": a la vista, o abriendo Más / cuenta / avatar. Devuelve cómo llegó.
async function salir(p, app) {
  const buscar = () => p.evaluate(() => {
    const vis = (e) => { const r = e.getBoundingClientRect(), s = getComputedStyle(e); return r.width > 2 && r.height > 2 && s.visibility !== 'hidden' && s.display !== 'none'; };
    const b = [...document.querySelectorAll('button, a, [role=button], li, .fila, .item')].filter(vis).reverse().find((x) => /^(🚪\s*)?(cerrar sesi[oó]n|salir|cerrar la sesi[oó]n)$/i.test((x.textContent || '').trim().replace(/\s+/g, ' ')));
    if (b) { b.scrollIntoView({ block: 'center' }); b.click(); return (b.textContent || '').trim(); }
    return '';
  });
  const pasos = [];
  let r = await buscar(); if (r) return { pasos: ['a la vista'], r };
  for (const sel of app.menus || []) {
    const ok = await p.evaluate((s) => { const e = document.querySelector(s); if (!e) return false; e.scrollIntoView({ block: 'center' }); e.click(); return true; }, sel).catch(() => false);
    if (!ok) continue; pasos.push(sel); await espera(p, 1200);
    await p.evaluate(() => { const sc = document.scrollingElement; sc.scrollTop = sc.scrollHeight; document.querySelectorAll('.cfx-hm-zona, .modal-caja, dialog[open] *').forEach((x) => { x.scrollTop = x.scrollHeight; }); });
    await espera(p, 300);
    r = await buscar(); if (r) return { pasos, r };
  }
  return { pasos, r: '' };
}

const APPS = {
  despega: {
    repo: '/home/user/aplicaciones', db: 'p_qa2_apl', entrada: '/',
    email: '#lEmail', pass: '#lPass',
    olvide: '#lOlvide', registro: null,
    publicas: ['/n/', '/apps/legal/'],
    menus: ['nav.cfx-barra .cfx-menu', 'nav.cfx-barra > :last-child', '.cfx-cab [data-cfx-cuenta], .cfx-cab .cfx-av, .cfx-cab button:last-child', 'a[href="#cuenta"]'],
    async cuentas(t) {
      const su = t.sim.su;
      await t.sim.crearUsuario(ADM, 'admin123');
      const u = await t.sim.crearUsuario('tienda@x.cl', 'clave123', { tipo: 'negocio', empresa: 'Tienda Ana de Ropa Hecha a Mano' });
      await su("update public.profiles set slug = 'ana', telefono = '56912345678', rubro = 'Ropa' where id = $1", [u.id]).catch(() => {});
      await su("insert into public.user_invites (email, nombre, role, negocio_id) values ('eq@x.cl','Vale Vendedora','equipo',$1)", [u.id]);
      await t.sim.crearUsuario('eq@x.cl', 'clave123');
      await su("insert into public.user_invites (email, nombre, role, negocio_id) values ('cli@x.cl','Pepe Cliente con Nombre Largo','client',$1)", [u.id]);
      await t.sim.crearUsuario('cli@x.cl', 'clave123');
      await su("update public.profiles set terms_at = now()");
      await su("insert into public.user_invites (email, nombre, role) values ('nuevo@x.cl','Negocio Recién Creado','user')");
      await t.sim.crearUsuario('nuevo@x.cl', 'clave123');
      await su("insert into public.user_invites (email, nombre, role, negocio_id) values ('temp@x.cl','Cliente Clave Temporal','client',$1)", [u.id]);
      await t.sim.crearUsuario('temp@x.cl', 'temp123');
      await su("update public.profiles set terms_at = now() where email = 'temp@x.cl'");
      await su("insert into public.cfx_clave_temporal (email) values ('temp@x.cl') on conflict do nothing").catch((e) => console.log('temp', e.message));
      return [
        { rol: 'negocio', email: 'tienda@x.cl', pass: 'clave123' },
        { rol: 'equipo', email: 'eq@x.cl', pass: 'clave123' },
        { rol: 'cliente', email: 'cli@x.cl', pass: 'clave123' },
        { rol: 'admin', email: ADM, pass: 'admin123' },
        { rol: 'nuevo-sin-terminos', email: 'nuevo@x.cl', pass: 'clave123' },
        { rol: 'clave-temporal', email: 'temp@x.cl', pass: 'temp123' },
      ];
    },
  },
  barberia: {
    repo: '/home/user/barberia', db: 'p_qa2_bar', entrada: '/',
    email: '#email', pass: '#clave', olvide: '#bOlvido',
    publicas: ['/registro/', '/legal.html', '/b/?b=hermanos', '/?b=hermanos&entrar=1'],
    menus: ['nav.cfx-barra .cfx-menu', 'nav.cfx-barra > :last-child', '.cfx-cab button:last-child', 'a[href="#perfil"]'],
    async cuentas(t) {
      const su = t.sim.su;
      await t.sim.crearUsuario(ADM, 'admin123');
      const inv = (por, email, nombre, rol, tel, bar) => su('select public.preparar_invitacion((select id from public.profiles where email = $1), $2, $3, $4, $5, $6)', [por, email, nombre, rol, tel, bar]);
      await inv(ADM, 'dueno@x.cl', 'Rodrigo Andrés Valenzuela Fuentealba', 'owner', '+56911111111', 'Barbería Los Hermanos del Sur');
      await t.sim.crearUsuario('dueno@x.cl', 'clave123');
      await inv('dueno@x.cl', 'barbero@x.cl', 'Maximiliano Ignacio Contreras', 'barber', '+56922222222', null);
      await t.sim.crearUsuario('barbero@x.cl', 'clave123');
      await inv('dueno@x.cl', 'cli@x.cl', 'Pepe Cliente con Nombre Largo', 'client', '+56933333333', null);
      await t.sim.crearUsuario('cli@x.cl', 'clave123');
      await inv('dueno@x.cl', 'temp@x.cl', 'Cliente Clave Temporal', 'client', '+56944444444', null);
      await t.sim.crearUsuario('temp@x.cl', 'temp123');
      await su("update public.profiles set clave_temporal = false where email <> 'temp@x.cl'").catch((e) => console.log('ct', e.message));
      await su("update public.profiles set clave_temporal = true where email = 'temp@x.cl'").catch(() => {});
      await su("insert into public.cfx_clave_temporal (email) values ('temp@x.cl') on conflict do nothing").catch((e) => console.log('temp', e.message));
      await su("update public.barberias set codigo = 'hermanos', direccion = 'Av. Libertador Bernardo O''Higgins 1234, Santiago', whatsapp = '+56911111111' where owner_id = (select id from public.profiles where email = 'dueno@x.cl')");
      const [b] = await su("select id from public.barberias where codigo = 'hermanos'");
      for (const [n, pr, d] of [['Corte con barba y perfilado de cejas premium', 18990, 60], ['Corte', 10000, 30], ['Barba', 8000, 20]])
        await su('insert into public.servicios (barberia_id, nombre, precio, duracion) values ($1, $2, $3, $4)', [b.id, n, pr, d]).catch(() => {});
      await su("insert into public.avisos (para, tipo, titulo, cuerpo) select id, 'aviso', 'Tu hora de mañana quedó confirmada con Maximiliano', 'Te esperamos en Av. Libertador' from public.profiles where email in ('dueno@x.cl', 'cli@x.cl')").catch(() => {});
      return [
        { rol: 'negocio', email: 'dueno@x.cl', pass: 'clave123' },
        { rol: 'barbero', email: 'barbero@x.cl', pass: 'clave123' },
        { rol: 'cliente', email: 'cli@x.cl', pass: 'clave123' },
        { rol: 'admin', email: ADM, pass: 'admin123' },
        { rol: 'clave-temporal', email: 'temp@x.cl', pass: 'temp123' },
      ];
    },
  },
  taller: {
    repo: '/home/user/taller', db: 'p_qa2_tal', entrada: '/',
    email: '#eEmail', pass: '#ePass', olvide: '#aOlvide',
    publicas: ['/n/#taller', '/d/'],
    menus: ['nav.cfx-barra .cfx-menu', 'nav.cfx-barra > :last-child', '[data-v=mas]', '.cfx-cab button:last-child'],
    async cuentas(t) {
      const su = t.sim.su;
      await t.sim.crearUsuario(ADM, 'admin123');
      await t.sim.crearUsuario('taller@x.cl', 'clave123', { rol: 'taller', taller_nombre: 'Bicicletería Los Andes Ruta Larga', nombre: 'Ana' });
      const [ta] = await su("select id from public.talleres where nombre like 'Bicicletería%'");
      await su("insert into public.invitaciones (email, rol, nombre, taller_id) values ('meca@x.cl','equipo','Mecánico Juan',$1)", [ta.id]);
      await t.sim.crearUsuario('meca@x.cl', 'clave123');
      await su("update public.perfiles set puesto = 'mecanico' where email = 'meca@x.cl'").catch(() => {});
      await su("insert into public.invitaciones (email, rol, nombre, taller_id) values ('cli@x.cl','cliente','Pepe Ciclista con Nombre Largo',$1)", [ta.id]);
      await t.sim.crearUsuario('cli@x.cl', 'clave123');
      await su("insert into public.invitaciones (email, rol, nombre, taller_id) values ('temp@x.cl','cliente','Cliente Clave Temporal',$1)", [ta.id]);
      await t.sim.crearUsuario('temp@x.cl', 'temp123');
      await su("insert into public.cfx_clave_temporal (email) values ('temp@x.cl') on conflict do nothing").catch((e) => console.log('temp', e.message));
      await su('update public.perfiles set terminos_at = now()').catch(() => {});
      return [
        { rol: 'negocio', email: 'taller@x.cl', pass: 'clave123' },
        { rol: 'equipo-mecanico', email: 'meca@x.cl', pass: 'clave123' },
        { rol: 'cliente', email: 'cli@x.cl', pass: 'clave123' },
        { rol: 'admin', email: ADM, pass: 'admin123' },
        { rol: 'clave-temporal', email: 'temp@x.cl', pass: 'temp123' },
      ];
    },
  },
  estaciona: {
    repo: '/home/user/estacionamiento', db: 'p_qa2_est', entrada: '/',
    abrirLogin: async (p) => { await p.click('#btnEntrar').catch(() => {}); await espera(p, 600); await p.click('button[data-t=in]').catch(() => {}); await espera(p, 300); },
    email: '#lEmail', pass: '#lClave',
    registro: async (p) => { await p.click('#btnEntrar').catch(() => {}); await espera(p, 600); await p.click('button[data-t=up]').catch(() => {}); await espera(p, 500); },
    olvideFn: async (p) => { await p.click('#btnEntrar').catch(() => {}); await espera(p, 600); const l = p.locator('#modal a, #modal button', { hasText: /olvid/i }).first(); if (await l.count()) { await l.click(); await espera(p, 600); return true; } return false; },
    publicas: ['/#/mas', '/#/reservas', '/#/publicar'],
    menus: ['a[href="#/mas"]', 'a[href="#/mas/cuenta"]', '#miniAv'],
    async cuentas(t) {
      const su = t.sim.su;
      await t.sim.crearUsuario(ADM, 'admin123');
      const b = await t.sim.crearUsuario('b@x.cl', 'clave123');
      await su("update public.perfiles set acepto_terminos = now(), verificado = true, nombre = 'Beto Dueño de Estacionamientos' where id = $1", [b.id]);
      await su("update public.perfiles set acepto_terminos = now() where email = $1", [ADM]).catch(() => {});
      await su("insert into public.estacionamientos (dueno, titulo, direccion, comuna, lat, lng, lat_pub, lng_pub, precio_hora, precio_dia, estado) values ($1,'Estacionamiento techado Ñuñoa','Calle 1','Ñuñoa',-33.45,-70.6,-33.45,-70.6,1000,8000,'disponible')", [b.id]).catch((e) => console.log('est', e.message));
      await t.sim.crearUsuario('nuevo@x.cl', 'clave123');
      const tm = await t.sim.crearUsuario('temp@x.cl', 'temp123');
      await su("update public.perfiles set acepto_terminos = now() where id = $1", [tm.id]);
      await su("insert into public.cfx_clave_temporal (email) values ('temp@x.cl') on conflict do nothing").catch((e) => console.log('temp', e.message));
      return [
        { rol: 'usuario', email: 'b@x.cl', pass: 'clave123' },
        { rol: 'admin', email: ADM, pass: 'admin123' },
        { rol: 'nuevo-sin-terminos', email: 'nuevo@x.cl', pass: 'clave123' },
        { rol: 'clave-temporal', email: 'temp@x.cl', pass: 'temp123' },
      ];
    },
  },
  libreta: {
    repo: '/home/user/emprendedor', db: 'p_qa2_emp', entrada: '/#ingresar',
    email: 'input[type=email]:visible', pass: 'input[type=password]:visible',
    olvideFn: async (p) => { const l = p.locator('a:visible, button:visible', { hasText: /olvid/i }).first(); if (await l.count()) { await l.click(); await espera(p, 800); return true; } return false; },
    registro: async (p) => { await p.goto(p.url().split('#')[0] + '#crear'); await espera(p, 1200); },
    portada: true,
    publicas: ['/legal/', '/c/'],
    menus: ['nav.cfx-barra .cfx-menu', 'nav.cfx-barra > :last-child', 'a[href="#mas"]', '[data-ir=mas]', '.cfx-cab button:last-child'],
    async cuentas(t) {
      const su = t.sim.su;
      await t.sim.crearUsuario(ADM, 'admin123');
      const u = await t.sim.crearUsuario('dueno@x.cl', 'clave123'); const cn = await t.sim.pool.connect();
      await cn.query("select set_config('request.jwt.claim.sub', $1, false)", [u.id]); await cn.query('select public.aceptar_terminos()'); await cn.query("select public.crear_negocio('Almacén Doña Ana del Barrio','almacen',true)"); cn.release();
      const [ng] = await su('select id from public.negocios where dueno = $1', [u.id]);
      await su("insert into public.clientes (negocio, nombre, nombre_norm, telefono, saldo, prox_venc, atrasado, estado, link_codigo, ultimo_mov) values ($1,'Pepe Cliente con Nombre Largo','pepe',null,5000,current_date - 2,true,'activo','abc123def456', now())", [ng.id]).catch((e) => console.log('cli', e.message));
      await t.sim.crearUsuario('nuevo@x.cl', 'clave123');
      const tm = await t.sim.crearUsuario('temp@x.cl', 'temp123');
      const c2 = await t.sim.pool.connect(); await c2.query("select set_config('request.jwt.claim.sub', $1, false)", [tm.id]); await c2.query('select public.aceptar_terminos()'); await c2.query("select public.crear_negocio('Feria Temporal','feria',true)").catch(() => {}); c2.release();
      await su("insert into public.cfx_clave_temporal (email) values ('temp@x.cl') on conflict do nothing").catch((e) => console.log('temp', e.message));
      const ca = await t.sim.pool.connect(); const [ad] = await su('select id from auth.users where email = $1', [ADM]); await ca.query("select set_config('request.jwt.claim.sub', $1, false)", [ad.id]); await ca.query('select public.aceptar_terminos()').catch(() => {}); ca.release();
      return [
        { rol: 'negocio', email: 'dueno@x.cl', pass: 'clave123' },
        { rol: 'admin', email: ADM, pass: 'admin123' },
        { rol: 'nuevo-sin-negocio', email: 'nuevo@x.cl', pass: 'clave123' },
        { rol: 'clave-temporal', email: 'temp@x.cl', pass: 'temp123' },
      ];
    },
  },
  cm: {
    repo: '/home/user/saas', db: 'p_qa2_cm', entrada: '/',
    email: '#eEmail', pass: '#ePass', olvide: '#aOlvide', registroSel: '#tR',
    publicas: [],
    menus: ['nav.cfx-barra .cfx-menu', 'nav.cfx-barra > :last-child', 'a[href="#mas"]', '#bMas', '.cfx-cab button:last-child', 'a[href="#ajustes"]'],
    async cuentas(t) {
      const su = t.sim.su;
      await t.sim.crearUsuario(ADM, 'admin123');
      await t.sim.crearUsuario('socio@x.cl', 'clave123');
      await t.sim.crearUsuario('temp@x.cl', 'temp123');
      await su("insert into public.cfx_clave_temporal (email) values ('temp@x.cl') on conflict do nothing").catch((e) => console.log('temp', e.message));
      return [
        { rol: 'usuario', email: 'socio@x.cl', pass: 'clave123' },
        { rol: 'admin', email: ADM, pass: 'admin123' },
        { rol: 'clave-temporal', email: 'temp@x.cl', pass: 'temp123' },
      ];
    },
  },
};

async function irLogin(t, p, A) {
  await p.goto(t.base + A.entrada); await espera(p, 1800);
  if (A.abrirLogin) await A.abrirLogin(p);
}
async function login(t, p, A, c) {
  await irLogin(t, p, A);
  await p.fill(A.email, c.email); await p.fill(A.pass, c.pass); await p.press(A.pass, 'Enter');
  await espera(p, 4500);
}

(async () => {
  const nombre = process.argv[2]; const A = APPS[nombre]; if (!A) throw new Error('app?');
  const ANCHOS = (process.env.ANCHOS || '360,820,1440').split(',').map(Number), TEMAS = (process.env.TEMAS || 'light,dark').split(',');
  const SOLO = process.env.ROLES ? process.env.ROLES.split(',') : null;
  execSync(P + 'base.sh ' + A.repo + ' ' + A.db, { stdio: 'ignore' });
  const t = await abrir(A.repo, A.db, { conHola: true, conAvisos: true, dialogosApp: true });
  const dir = P + 'capturas/paso2/' + nombre; fs.mkdirSync(dir, { recursive: true });
  const inf = []; const log = (s) => { inf.push(s); console.log(s); };
  try {
    await t.sim.su("update public.cfx_config set valor = jsonb_build_object('tope',20,'extra',2) where clave='equipos'").catch(() => {});
    const cuentas = await A.cuentas(t);
    // Términos v2 (núcleo legal) aceptados en todas menos las cuentas "nuevo": así se ve el ingreso normal.
    await t.sim.su("insert into public.cfx_legal (cuenta, version) select id, 2 from auth.users where email not like 'nuevo@%' on conflict do nothing").catch((e) => console.log('legal', e.message));
    for (const ancho of ANCHOS) for (const tema of TEMAS) {
      process.env.ANCHO = String(ancho);
      const pre = ancho + '-' + tema + '-';
      const nuevaPag = async () => { const r = await t.nuevo(); await r.page.emulateMedia({ colorScheme: tema }); return r; };
      const mirar = async (p, donde, full) => {
        const h = [...await revisar(p, donde).catch(() => []), ...await cortes(p, donde).catch(() => []), ...await extras(p, donde).catch(() => [])];
        if (!(await t.anchoOk(p))) h.push(['grave', donde + ': se sale del ancho']);
        await p.evaluate(() => scrollTo(0, 0)).catch(() => {});
        await p.screenshot({ path: dir + '/' + pre + donde.replace(/[^\w-]+/g, '_').slice(0, 60) + '.png', fullPage: !!full }).catch(() => {});
        return h;
      };
      // ---------- público ----------
      if (!SOLO || SOLO.includes('publico')) {
        const { ctx, page: p } = await nuevaPag(); const H = []; const e0 = t.errores.length;
        try {
          await p.goto(t.base + A.entrada); await espera(p, 2000);
          if (A.portada) { H.push(...await mirar(p, 'pub-portada', true)); }
          await irLogin(t, p, A); H.push(...await mirar(p, 'pub-ingreso'));
          log(nombre + ' ' + pre + 'publico · ingreso: ' + JSON.stringify(await estado(p)));
          // enviar vacío
          await p.click(A.pass).catch(() => {}); await p.press(A.pass, 'Enter').catch(() => {}); await espera(p, 600);
          const val = await p.evaluate((s) => { const e = document.querySelector(s.replace(':visible', '')); return e ? e.validationMessage : ''; }, A.email).catch(() => '');
          log('   vacío → ' + (val || '(sin aviso)'));
          // clave mala
          await p.fill(A.email, 'tienda@x.cl').catch(() => {}); await p.fill(A.pass, 'malamala').catch(() => {}); await p.press(A.pass, 'Enter').catch(() => {}); await espera(p, 2500);
          const em = await estado(p); log('   clave mala → err=' + JSON.stringify(em.err) + ' toast=' + JSON.stringify(em.toast) + ' dlg=' + JSON.stringify(em.dlg));
          H.push(...await mirar(p, 'pub-clave-mala'));
          // correo que no existe
          await irLogin(t, p, A); await p.fill(A.email, 'noexiste@x.cl').catch(() => {}); await p.fill(A.pass, 'malamala').catch(() => {}); await p.press(A.pass, 'Enter').catch(() => {}); await espera(p, 2500);
          const en = await estado(p); log('   correo no existe → err=' + JSON.stringify(en.err) + ' toast=' + JSON.stringify(en.toast));
          // olvidé
          await irLogin(t, p, A);
          let ok = false;
          if (A.olvide) { ok = await p.click(A.olvide, { timeout: 3000 }).then(() => true).catch(() => false); await espera(p, 900); }
          else if (A.olvideFn) ok = await A.olvideFn(p);
          if (ok) {
            H.push(...await mirar(p, 'pub-olvide'));
            const eo = await estado(p); log('   olvidé → ' + JSON.stringify({ h: eo.h, url: eo.url, dlg: eo.dlg }) + ' paginas=' + ctx.pages().length);
            // enviar con correo inexistente
            const campo = await p.$('#oEmail:visible, ' + A.email);
            if (campo) { await campo.fill('noexiste@x.cl').catch(() => {}); const b = p.locator('#bOlvide:visible, #lBtn:visible, button:visible', { hasText: /enviar|recuperar/i }).first(); if (await b.count()) { await b.click().catch(() => {}); await espera(p, 1500); const r = await estado(p); log('   olvidé enviar → toast=' + JSON.stringify(r.toast) + ' err=' + JSON.stringify(r.err) + ' otp=' + JSON.stringify(t.sim.ultimoAuth.otp || null)); } }
          } else log('   olvidé → (no encontrado)');
          // registro
          if (A.registroSel || A.registro) {
            await irLogin(t, p, A);
            if (A.registroSel) await p.click(A.registroSel).catch(() => {}); else await A.registro(p);
            await espera(p, 800); H.push(...await mirar(p, 'pub-registro'));
            log('   registro → ' + JSON.stringify(await estado(p)));
          }
          for (const pg of A.publicas) { await p.goto(t.base + pg); await espera(p, 2200); H.push(...await mirar(p, 'pub' + pg, /legal|registro|\/n\//.test(pg))); log('   ' + pg + ' → ' + JSON.stringify((await estado(p)).h)); }
        } catch (e) { H.push(['grave', 'FALLA público ' + e.message.split('\n')[0]]); }
        const err = t.errores.slice(e0).filter((e) => !/TUNNEL|ERR_NAME|ERR_INTERNET|ERR_CONNECTION/.test(e));
        log(nombre + ' ' + pre + 'publico · hallazgos: ' + JSON.stringify([...new Set(H.map((h) => h[0] + ' · ' + h[1]))]) + (err.length ? ' · ERRORES ' + JSON.stringify([...new Set(err)].slice(0, 6)) : ''));
        await ctx.close();
      }
      // ---------- cada cuenta ----------
      for (const c of cuentas) {
        if (SOLO && !SOLO.includes(c.rol)) continue;
        const { ctx, page: p } = await nuevaPag(); const H = []; const e0 = t.errores.length;
        try {
          const t0 = Date.now();
          await login(t, p, A, c);
          const s1 = await estado(p);
          await p.screenshot({ path: dir + '/' + pre + c.rol + '-1-al-entrar.png' });
          log(nombre + ' ' + pre + c.rol + ' · al entrar (' + (Date.now() - t0) + ' ms): ' + JSON.stringify(s1));
          await despejar(t, p); await espera(p, 800);
          H.push(...await mirar(p, c.rol + '-2-inicio', true));
          const s2 = await estado(p); log('   inicio: ' + JSON.stringify({ url: s2.url, h: s2.h, dlg: s2.dlg, tour: s2.tour }));
          // recargar: ¿vuelve a mostrar recorrido/avisos?
          if (!p.url().startsWith(t.base)) throw new Error('salió de la app a ' + p.url().slice(0, 80));
          await p.reload(); await espera(p, 3500); const s3 = await estado(p);
          log('   recargar: ' + JSON.stringify({ url: s3.url, dlg: s3.dlg, tour: s3.tour }));
          await despejar(t, p);
          const sx = await salir(p, A); await espera(p, 900);
          if (sx.r) { const cf = await p.evaluate(() => { const b = [...document.querySelectorAll('dialog[open] button, .cfx-hoja-m button, .modal:not([hidden]) button, [role=dialog] button')].find((x) => /cerrar sesi|^salir$|^s[ií]/i.test(x.textContent.trim())); if (b) { b.click(); return b.textContent.trim(); } return ''; }).catch(() => ''); if (cf) sx.confirmar = cf; }
          await espera(p, 2500);
          const s4 = await estado(p);
          await p.screenshot({ path: dir + '/' + pre + c.rol + '-3-salir.png' });
          log('   salir: ' + JSON.stringify(sx) + ' → ' + JSON.stringify({ url: s4.url, h: s4.h, dlg: s4.dlg }));
          // tras salir, volver atrás no debe mostrar datos
          if (sx.r) { await p.goBack().catch(() => {}); await espera(p, 2000); const s5 = await estado(p); log('   atrás tras salir: ' + JSON.stringify({ url: s5.url, h: s5.h })); }
        } catch (e) { H.push(['grave', 'FALLA ' + e.message.split('\n')[0]]); await p.screenshot({ path: dir + '/' + pre + c.rol + '-error.png' }).catch(() => {}); }
        const err = t.errores.slice(e0).filter((e) => !/TUNNEL|ERR_NAME|ERR_INTERNET|ERR_CONNECTION/.test(e));
        log(nombre + ' ' + pre + c.rol + ' · hallazgos: ' + JSON.stringify([...new Set(H.map((h) => h[0] + ' · ' + h[1]))]) + (err.length ? ' · ERRORES ' + JSON.stringify([...new Set(err)].slice(0, 6)) : ''));
        await ctx.close();
      }
    }
  } finally {
    fs.writeFileSync(P + 'capturas/paso2-' + nombre + '.txt', inf.join('\n') + '\n');
    await t.cerrar();
  }
})();
