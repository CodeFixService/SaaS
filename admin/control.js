/* Centro de Mando · Control de las 7 apps desde un solo lugar (funciones comunes cfx_* del núcleo).
   Eliges la app arriba y manejas: aviso a todos, planes (interruptores sí/no y límites), textos, keys de Premium,
   cupones, verificaciones de identidad y el registro de lo que se hizo. Usa las conexiones de Apps (MisApps). */
(function (global) {
  'use strict';
  const A = global.App, { esc, toast, modal, confirmar } = A;
  const M = () => global.MisApps;
  let raiz = null, actual = 'cm', seccion = 'negocios', pend = null;
  const SECC = [['panel', '🧭 Panel'], ['modulos', '🧩 Módulos'], ['negocios', '🏪 Negocios'], ['avisar', '📣 Avisar'], ['anuncios', '📢 Anuncios'], ['planes', '🧩 Planes'], ['textos', '✏️ Textos'], ['keys', '🔑 Keys'], ['pruebas', '🎁 Pruebas'], ['cupones', '🏷️ Cupones'], ['verif', '🪪 Verificaciones'], ['humano', '🤖 Humano'], ['equipos', '📱 Equipos'], ['dominio', '🌐 Dominio'], ['push', '🔔 Notificaciones'], ['correo', '✉️ Correo'], ['ml', '🛒 Mercado Libre'], ['referidos', '🎁 Referidos'], ['socios', '🤝 Socios'], ['datos', '🔒 Datos'], ['seguridad', '🛡️ Seguridad'], ['salud', '🩺 Salud'], ['optimizar', '⚡ Optimizar'], ['registro', '📜 Registro']];
  // Nombres legibles de las claves de los planes (las demás se muestran tal cual).
  const NOMBRE = { productos: 'Productos', clientes: 'Clientes', fichas: 'Diseños publicados', equipo: 'Equipo', pedidos_mes: 'Pedidos al mes', respuestas: 'Respuestas rápidas',
    contactos: 'Contactos', favoritos: 'Favoritos', mensajes_seguidos: 'Mensajes seguidos', barberos: 'Barberos', servicios: 'Servicios', ofertas: 'Ofertas',
    prueba_dias: 'Días de prueba', activas: 'Horas activas a la vez', dias: 'Días para reservar', mensajes: 'Mensajes seguidos', estadisticas: 'Estadísticas',
    recordatorios: 'Recordatorios', caja_reportes: 'Reportes de caja', colores: 'Colores', ofertas_vip: 'Ofertas VIP', sellos: 'Sellos', horario_barbero: 'Horario por barbero',
    vista_todos: 'Ver agenda de todos', reservas_mes: 'Reservas al mes', promos: 'Promociones', clientes_cuenta: 'Clientes con cuenta', fotos: 'Fotos', historial: 'Historial (visitas)',
    anticipacion_extra: 'Días extra para reservar', publicar: 'Estacionamientos publicados', arrendar: 'Arriendos a la vez', destacado: 'Pin destacado', alertas: 'Alertas de zona',
    color_libre: 'Color libre', qr_color: 'QR con color', espacios: 'Espacios', items: 'Registros', insights: 'Consejos', descanso: 'Avisos de descanso',
    movimientos: 'Fiados y abonos al mes', cuotas: 'Ventas en cuotas', comprobantes: 'Comprobantes al mes', historial_meses: 'Historial (meses)', ayudantes: 'Ayudantes', caja: 'Ingresos y gastos al mes', categorias: 'Categorías' };
  const nom = (k) => NOMBRE[k] || k.replace(/_/g, ' ').replace(/^./, (c) => c.toUpperCase());
  const app = () => M().APPS.find((a) => a.id === actual);
  const c = () => M().cliente(app());
  const conectada = (a) => !!(M().estado[a.id] || {}).conectado;
  const rpc = (fn, args) => M().rpcDe(c(), fn, args);
  const nf = (x) => /Could not find|does not exist|PGRST202/i.test(x.message) ? 'La base de esta app aún no tiene esta función: se actualiza sola en máx. 10 minutos.' : x.message;
  const caja = () => raiz.querySelector('#ctlCuerpo');

  async function avisar() {
    caja().innerHTML = '<div class="card"><h2>Aviso a todos</h2><p class="sub">Les llega a la campanita y como notificación.</p>' +
      '<label>A quién<select id="avD"><option value="todos">Todos</option><option value="negocios">Negocios (cuentas principales)</option><option value="clientes">Clientes</option><option value="premium">Solo Premium</option><option value="gratis">Solo gratis</option><option value="ofertas">Publicidad: solo quienes aceptaron ofertas</option></select></label>' +
      '<label>Título<input id="avT" maxlength="80"></label><label>Mensaje<textarea id="avC" maxlength="240" rows="3"></textarea></label>' +
      '<label class="fila" style="gap:8px"><input type="checkbox" id="avTodas" style="width:auto" checked> Enviar en las 7 apps (a todas las cuentas)</label><button type="button" class="block" id="avG">Enviar</button><div id="avR"></div></div>';
    raiz.querySelector('#avG').onclick = async () => {
      const apps = raiz.querySelector('#avTodas').checked ? M().APPS.filter(conectada) : [app()], res = [];
      if (!(await confirmar('Se envía a ' + raiz.querySelector('#avD').selectedOptions[0].text.toLowerCase() + ' en ' + apps.length + ' app(s).', 'Enviar'))) return;
      for (const a of apps) {
        try { res.push(a.nombre + ': ' + await M().rpcDe(M().cliente(a), 'cfx_aviso_masivo', { p_destino: raiz.querySelector('#avD').value, p_titulo: raiz.querySelector('#avT').value, p_cuerpo: raiz.querySelector('#avC').value }) + ' personas'); }
        catch (x) { res.push(a.nombre + ': ' + nf(x)); }
      }
      raiz.querySelector('#avR').innerHTML = res.map((t) => '<p class="sub">' + esc(t) + '</p>').join('');
    };
  }

  // G90: el socio (demo/vendedor) solo mira Planes y Textos: el servidor le rechaza cambiarlos, así que no se le muestran los controles.
  const SOCIO = () => !!global.CM_SOCIO;
  const soloVer = '<p class="sub">👀 Solo para mirar: los cambios los hace el administrador.</p>';
  async function planes() {
    let L;
    try { L = await rpc('cfx_planes'); } catch (x) { caja().innerHTML = '<p class="sub warn">' + esc(nf(x)) + '</p>'; return; }
    const grupos = [...new Set(L.map((x) => x.grupo))];
    const celda = (x, k) => typeof x[k] === 'boolean' ? '<input type="checkbox" data-k="' + k + '"' + (x[k] ? ' checked' : '') + ' style="width:auto">'
      : '<input type="number" data-k="' + k + '" value="' + esc(x[k] == null ? '' : x[k]) + '" style="width:100%;padding-left:6px;padding-right:6px;text-align:center">';
    // G42i: nombre a la izquierda (baja por palabra, nunca partido) y 2 columnas angostas centradas.
    const col = 'style="flex:0 0 68px;text-align:center"';
    caja().innerHTML = (SOCIO() ? soloVer : '<p class="sub">Interruptores (sí/no) y límites de cada plan. Se guarda al cambiar. Las apps los aplican al instante.</p>') +
      grupos.map((g) => '<div class="card"><h2>' + (g === 'negocio' ? 'Negocio' : 'Cliente') + '</h2><div class="fila sub" style="font-weight:700;gap:8px"><span class="grow">Función</span><span ' + col + '>Gratis</span><span ' + col + '>Premium</span></div>' +
        L.filter((x) => x.grupo === g).map((x) => '<div class="fila" data-g="' + esc(x.grupo) + '" data-c="' + esc(x.clave) + '" style="padding:4px 0;border-top:1px solid var(--line);gap:8px"><span class="grow" style="overflow-wrap:normal;hyphens:auto" lang="es">' + esc(nom(x.clave)) + '</span>' +
          '<span ' + col + '>' + celda(x, 'free') + '</span><span ' + col + '>' + celda(x, 'premium') + '</span></div>').join('') + '</div>').join('');
    if (SOCIO()) { caja().querySelectorAll('[data-k]').forEach((i) => { i.disabled = true; }); caja().onchange = null; return; }
    caja().onchange = async (ev) => {
      const f = ev.target.closest('[data-c]'); if (!f) return;
      const v = (k) => { const i = f.querySelector('[data-k="' + k + '"]'); return i.type === 'checkbox' ? i.checked : Number(i.value || 0); };
      try { await rpc('cfx_plan_guardar', { p_grupo: f.dataset.g, p_clave: f.dataset.c, p_free: v('free'), p_premium: v('premium') }); toast('Guardado: ' + nom(f.dataset.c)); }
      catch (x) { toast(nf(x)); }
    };
  }

  async function textos() {
    let L;
    try { L = await rpc('cfx_textos'); } catch (x) { caja().innerHTML = '<p class="sub warn">' + esc(nf(x)) + '</p>'; return; }
    caja().innerHTML = L.length ? L.map((t) => '<div class="card"><label>' + esc(t.nombre || nom(t.clave)) + '<textarea data-t="' + esc(t.clave) + '" rows="' + Math.min(6, Math.max(2, Math.ceil(String(t.valor).length / 40))) + '">' + esc(t.valor) + '</textarea></label>' +
      (SOCIO() ? '' : '<button type="button" class="small" data-g="' + esc(t.clave) + '">Guardar</button>') + '</div>').join('') : '<p class="empty">Esta app no tiene textos editables.</p>';
    if (SOCIO()) { caja().insertAdjacentHTML('afterbegin', soloVer); caja().querySelectorAll('[data-t]').forEach((i) => { i.readOnly = true; }); caja().onclick = null; return; }
    caja().onclick = async (ev) => {
      const b = ev.target.closest('[data-g]'); if (!b) return;
      try { await rpc('cfx_texto_guardar', { p_clave: b.dataset.g, p_valor: caja().querySelector('[data-t="' + b.dataset.g + '"]').value }); toast('Texto guardado'); } catch (x) { toast(nf(x)); }
    };
  }

  // ---------- G20 · 🏪 Negocios: cuentas de la app elegida arriba, Premium 1 mes / 3 meses / 1 año o quitarlo, y key para esa cuenta ----------
  let negRol = 'negocio', negQ = '';
  const fecha = (f) => !f ? '' : /infinity/.test(f) ? 'sin vencimiento' : new Date(f).toLocaleDateString('es-CL');
  async function negocios() {
    // QA 1.8 🔎 barra: el texto y Tipo (negocios/clientes) se piden al servidor; Plan, Cuenta, fecha y orden filtran lo que llegó.
    caja().innerHTML = '<div class="card"><div id="ngFx"></div><div id="ngL"><p class="sub">Cargando…</p></div></div>';
    let t = 0, T = null, fx = null;
    const pinta = () => {
      const el = raiz.querySelector('#ngL'); if (!el || !T) return;
      const L = fx ? fx.filtrar(T, { texto: (n) => (n.nombre || '') + ' ' + n.email, nombre: (n) => n.nombre || n.email, fecha: (n) => n.creado, rol: () => negRol,
        plan: (n) => (n.premium_hasta ? 'premium' : 'gratis'), cuenta: (n) => (n.suspendido ? 'susp' : 'ok') }) : T;
      el.innerHTML = '<p class="sub">' + L.length + (T.length >= 300 ? '+ (afina la búsqueda)' : '') + ' cuenta(s)</p>' + (L.map((n, i) => '<div class="ng-f" style="padding:10px 0;border-top:1px solid var(--line)">' +
        '<b style="display:block;overflow-wrap:break-word">' + esc(n.nombre || n.email) + '</b><span class="sub" style="display:block;overflow-wrap:break-word">' + App.correo(n.email) + ' · desde ' + fecha(n.creado) + (n.suspendido ? ' · ⛔ suspendida' : '') + '</span>' +
        '<span class="sub" style="display:block">' + (n.premium_hasta ? '⭐ Premium hasta ' + fecha(n.premium_hasta) : 'Gratis') + '</span>' +
        '<div style="display:flex;flex-wrap:wrap;gap:6px;margin-top:6px"><button type="button" class="small" data-p="30" data-i="' + i + '">+1 mes</button><button type="button" class="small" data-p="90" data-i="' + i + '">+3 meses</button>' +
        '<button type="button" class="small" data-p="365" data-i="' + i + '">+1 año</button>' + (n.premium_hasta ? '<button type="button" class="small ghost" data-p="0" data-i="' + i + '">Quitar</button>' : '') +
        '<button type="button" class="small ghost" data-k="' + i + '">🔑 Key</button></div></div>').join('') || '<p class="empty">' + (T.length ? 'Ninguna cuenta coincide' : 'Sin cuentas') + '</p>');
      el.onclick = async (ev) => {
        const b = ev.target.closest('[data-p], [data-k]'); if (!b) return;
        const n = L[+(b.dataset.i ?? b.dataset.k)]; if (!n) return;
        let r;
        if (b.dataset.k !== undefined) {
          const d = modal('<h2>🔑 Key para ' + esc(n.nombre || n.email) + '</h2><p class="sub">Pega una key creada en 🔑 Keys (para ' + esc(negRol) + '). Se activa al tiro en esa cuenta.</p>' +
            '<label>Key<input id="ngK" maxlength="20" placeholder="CFX-XXXX-XXXX-XXXX" autocomplete="off" data-sin-voz></label><button type="button" class="block" id="ngKG">Activar</button><p class="err" id="ngKE"></p>');
          d.querySelector('#ngKG').onclick = async () => {
            try { r = await rpc('cfx_key_aplicar', { p_cuenta: n.id, p_rol: negRol, p_email: n.email, p_codigo: d.querySelector('#ngK').value }); }
            catch (x) { d.querySelector('#ngKE').textContent = nf(x); return; }
            if (r && r.error) { d.querySelector('#ngKE').textContent = r.error; return; }
            d.close ? d.close() : d.remove(); toast('🔑 ' + (r.nombre || 'Premium') + ' hasta ' + fecha(r.hasta)); lista();
          };
          return;
        }
        const dias = +b.dataset.p;
        if (!(await confirmar(dias ? 'Suma ' + b.textContent.replace('+', '') + ' de Premium a ' + (n.nombre || n.email) + '.' : 'Quita el Premium de ' + (n.nombre || n.email) + ' (queda en Gratis, sin borrar datos).', dias ? 'Dar Premium' : 'Quitar'))) return;
        try { r = await rpc('cfx_premium_cuenta', { p_cuenta: n.id, p_rol: negRol, p_dias: dias }); } catch (x) { toast(nf(x)); return; }
        if (r && r.error) { toast(r.error); return; }
        toast(dias ? '⭐ Premium hasta ' + fecha(r.hasta) : 'Premium quitado'); lista();
      };
    };
    const lista = async () => {
      const el = raiz.querySelector('#ngL'); let L;
      try { L = await rpc('cfx_negocios', { p_q: negQ, p_rol: negRol }); } catch (x) { el.innerHTML = '<p class="sub warn">' + esc(nf(x)) + '</p>'; return; }
      if (L && L.error) { el.innerHTML = '<p class="sub warn">' + esc(L.error) + '</p>'; return; }
      T = L; pinta();
    };
    if (global.CFX_FILTRO) {
      fx = CFX_FILTRO.montar(raiz.querySelector('#ngFx'), { buscar: 'Correo o nombre', clave: 'cm-ctl-neg', grupos: [{ k: 'rol', t: 'Tipo', sinTodos: true, op: [['negocio', 'Negocios'], ['cliente', 'Clientes']] },
        { k: 'plan', t: 'Plan', op: [['premium', 'Premium'], ['gratis', 'Gratis']] }, { k: 'cuenta', t: 'Cuenta', op: [['ok', 'Activa'], ['susp', 'Suspendida']] }],
        inicial: { g: { rol: 'negocio' } }, fecha: true, orden: true, vacio: 'Ninguna cuenta coincide',
        alCambiar: (e) => { const nr = e.g.rol || 'negocio', nq = e.q.trim(); if (T && nr === negRol && nq === negQ) return pinta(); const de = nr !== negRol || !T ? 0 : 350; negRol = nr; negQ = nq; clearTimeout(t); t = setTimeout(lista, de); } });
    } else lista();
  }

  async function keys() {
    let L = [], V = null;
    try { L = await rpc('cfx_keys_lista'); } catch (x) { caja().innerHTML = '<p class="sub warn">' + esc(nf(x)) + '</p>'; return; }
    try { V = await rpc('cfx_venta_admin'); } catch (x) { V = null; }  // G81 d: catálogo de módulos y packs (si la base ya lo tiene)
    // G81 d · Qué activa la key: Premium (negocio o cliente) o un módulo/pack (solo negocios). 1 uso cada una, en lote.
    const items = [['', '⭐ Premium']].concat(V ? Object.entries((V.config && V.config.packs) || {}).map(([k, p]) => [k, '📦 Pack ' + p.nombre])
      .concat((V.catalogo || []).map((x) => [x.clave, x.nombre])) : []);
    const nomItem = (k) => ((items.find((x) => x[0] === (k || '')) || [])[1]) || k;
    const chips = (id, vals, on, f) => '<div class="cfx-chips" data-grupo="' + id + '">' + vals.map((v) => '<button type="button" class="cfx-chip' + (v === on ? ' on' : '') + '" data-v="' + v + '">' + f(v) + '</button>').join('') + '</div>';
    caja().innerHTML = '<div class="card"><h2>Crear keys</h2><p class="sub">Cada key sirve 1 vez: activa Premium o un módulo/pack en el negocio que la canjea. Crea varias de una vez y cópialas todas. Solo se ven completas al crearlas.</p>' +
      '<label>Qué activa<select id="kI">' + items.map(([k, n]) => '<option value="' + esc(k) + '">' + esc(n) + '</option>').join('') + '</select></label>' +
      '<p class="sub" style="margin:10px 0 4px"><b>Cuántas</b></p><input type="hidden" id="kN" value="5">' + chips('kN', [1, 5, 10, 20], 5, (v) => v) +
      '<p class="sub" style="margin:10px 0 4px"><b>Días que da cada una</b></p><input type="hidden" id="kD" value="30">' + chips('kD', [30, 90, 180, 365], 30, (v) => v === 365 ? '1 año' : v + ' días') +
      '<label id="kRl">Para<select id="kR"><option value="negocio">Negocio</option><option value="cliente">Cliente</option></select></label><label>Nota<input id="kT" maxlength="120" placeholder="Ej: regalo feria"></label>' +
      '<button type="button" class="block" id="kG">🔑 Crear keys</button><div id="kOut"></div></div>' +
      '<div class="card"><h2>Keys</h2>' + (L.map((k) => '<div class="fila" style="padding:4px 0;border-top:1px solid var(--line)"><span class="grow">…' + esc(k.ultimos) + ' · ' + esc(nomItem(k.item)) + (k.item ? '' : ' ' + esc(k.rol)) + ' · ' + k.dias + ' días' + (k.nota ? ' · ' + esc(k.nota) : '') +
        '<br><span class="sub">' + (k.revocada ? 'revocada' : k.usada_por ? 'usada por ' + esc(k.usada_email || '') + ' ' + A.hace(k.usada_at) : 'sin usar') + '</span></span>' +
        (!k.usada_por && !k.revocada ? '<button type="button" class="small ghost" data-rev="' + k.id + '">Revocar</button>' : '') + '</div>').join('') || '<p class="empty">Sin keys</p>') + '</div>';
    const kI = raiz.querySelector('#kI'), kRl = raiz.querySelector('#kRl');
    const kR = raiz.querySelector('#kR'), kRn = document.createElement('span'); kRn.className = 'sub'; kRl.appendChild(kRn);
    // Nada se oculta: con un módulo/pack "Para" queda visible fijo en Negocio y dice por qué.
    kI.onchange = () => { kR.disabled = !!kI.value; if (kI.value) kR.value = 'negocio'; kRn.textContent = kI.value ? 'Los módulos son solo para negocios.' : ''; };
    raiz.querySelectorAll('.cfx-chips[data-grupo]').forEach((g) => { g.onclick = (ev) => {
      const ch = ev.target.closest('.cfx-chip'); if (!ch) return;
      raiz.querySelector('#' + g.dataset.grupo).value = ch.dataset.v; g.querySelectorAll('.cfx-chip').forEach((x) => x.classList.toggle('on', x === ch));
    }; });
    raiz.querySelector('#kG').onclick = async (ev) => {
      ev.target.disabled = true;
      try {
        const it = kI.value, n = +raiz.querySelector('#kN').value, dias = +raiz.querySelector('#kD').value;
        const l = await rpc('cfx_keys_crear', Object.assign({ p_n: n, p_rol: it ? 'negocio' : raiz.querySelector('#kR').value, p_dias: dias, p_nota: raiz.querySelector('#kT').value }, it ? { p_item: it } : {}));
        const txt = (it ? nomItem(it) : 'Premium ' + raiz.querySelector('#kR').value) + ' · ' + dias + ' días (1 uso cada una):\n' + l.join('\n') + '\n\nCanjéala en la app: ' + (it ? 'Más → 🧩 Módulos → 🔑 Tengo una key' : 'Premium → 🔑 Tengo una key') + '.';
        raiz.querySelector('#kOut').innerHTML = '<pre style="white-space:pre-wrap;user-select:all">' + esc(txt) + '</pre><button type="button" class="block" id="kCop">📋 Copiar todas (' + l.length + ')</button>';
        raiz.querySelector('#kCop').onclick = () => navigator.clipboard.writeText(txt).then(() => toast('Copiadas'));
      } catch (x) { toast(nf(x)); }
      ev.target.disabled = false;
    };
    caja().onclick = async (ev) => {
      const b = ev.target.closest('[data-rev]'); if (!b) return;
      if (!(await confirmar('La key deja de servir.', 'Revocar'))) return;
      try { await rpc('cfx_key_revocar', { p_id: b.dataset.rev }); keys(); } catch (x) { toast(nf(x)); }
    };
  }

  async function cupones() {
    let L = [];
    try { L = await rpc('cfx_cupones_lista'); } catch (x) { caja().innerHTML = '<p class="sub warn">' + esc(nf(x)) + '</p>'; return; }
    caja().innerHTML = '<div class="card"><h2>Cupón de descuento</h2><p class="sub">Descuenta el precio del plan al pagar Premium (no aplica a "otro monto").</p>' +
      '<div class="grid2"><label>Código<input id="cC" maxlength="20" placeholder="FERIA20" autocapitalize="characters"></label><label>% descuento<input id="cP" type="number" value="20" min="1" max="100"></label>' +
      '<label>Usos máximos<input id="cU" type="number" placeholder="sin límite"></label><label>Vence<input id="cV" type="date"></label></div>' +
      '<label class="fila" style="gap:8px"><input type="checkbox" id="cTodas" style="width:auto" checked> Guardar en las 7 apps</label><button type="button" class="block" id="cG">Guardar cupón</button><div id="cR"></div></div>' +
      '<div class="card"><h2>Cupones de ' + esc(app().nombre) + '</h2>' + (L.map((x) => '<div class="fila" style="padding:4px 0;border-top:1px solid var(--line)"><span class="grow"><b>' + esc(x.codigo) + '</b> · ' + x.pct + '%' +
        '<br><span class="sub">' + x.usos + (x.usos_max ? ' de ' + x.usos_max : '') + ' usos' + (x.vence ? ' · vence ' + A.fCorta(x.vence) : '') + (x.activo ? '' : ' · pausado') + '</span></span>' +
        '<button type="button" class="small ghost" data-b="' + esc(x.codigo) + '">Borrar</button></div>').join('') || '<p class="empty">Sin cupones</p>') + '</div>';
    raiz.querySelector('#cG').onclick = async () => {
      const apps = raiz.querySelector('#cTodas').checked ? M().APPS.filter(conectada) : [app()], res = [];
      const args = { p_codigo: raiz.querySelector('#cC').value.trim().toUpperCase(), p_pct: +raiz.querySelector('#cP').value, p_usos_max: raiz.querySelector('#cU').value ? +raiz.querySelector('#cU').value : null,
        p_vence: raiz.querySelector('#cV').value || null, p_activo: true };
      for (const a of apps) { try { await M().rpcDe(M().cliente(a), 'cfx_cupon_guardar', args); res.push(a.nombre + ': ✓'); } catch (x) { res.push(a.nombre + ': ' + nf(x)); } }
      toast('Cupón guardado'); cupones().then(() => { raiz.querySelector('#cR').innerHTML = res.map((t) => '<p class="sub">' + esc(t) + '</p>').join(''); });
    };
    caja().onclick = async (ev) => {
      const b = ev.target.closest('[data-b]'); if (!b) return;
      if (!(await confirmar('Borrar el cupón ' + b.dataset.b + ' en ' + app().nombre + '.', 'Borrar'))) return;
      try { await rpc('cfx_cupon_borrar', { p_codigo: b.dataset.b }); cupones(); } catch (x) { toast(nf(x)); }
    };
  }

  async function verif() {
    let L = [];
    try { L = await rpc('cfx_verif_lista', { p_estado: 'pendiente' }); } catch (x) { caja().innerHTML = '<p class="sub warn">' + esc(nf(x)) + '</p>'; return; }
    caja().innerHTML = '<p class="sub">Personas que enviaron su RUT, cédula y selfie. Las fotos se borran al aprobar o rechazar.' + (actual === 'estaciona' ? ' (Las verificaciones antiguas de Estaciona siguen en su propio panel.)' : '') + '</p>' +
      (L.map((v, i) => '<div class="card"><div class="fila"><span class="tit grow">' + esc(v.nombre || v.email) + '</span><span class="pill warn">pendiente</span></div><p class="sub">' + esc(v.email) + ' · RUT ' + esc(v.rut) + (v.documento ? ' · Doc ' + esc(v.documento) : '') + ' · ' + A.hace(v.creado) + '</p>' +
        '<div class="btns-s"><button type="button" class="small ghost" data-f="' + i + '">Ver fotos</button><a class="btn small ghost" target="_blank" rel="noopener" href="https://portal.sidiv.registrocivil.cl/usuarios-portal/pages/DocumentRequestStatus.xhtml">Vigencia (Registro Civil)</a>' +
        '<button type="button" class="small" data-ok="' + i + '">Aprobar</button><button type="button" class="small ghost" data-no="' + i + '">Rechazar</button></div></div>').join('') || '<p class="empty">No hay verificaciones por revisar 🎉</p>');
    caja().onclick = async (ev) => {
      const b = ev.target.closest('[data-f],[data-ok],[data-no]'); if (!b) return;
      const v = L[+(b.dataset.f || b.dataset.ok || b.dataset.no)];
      try {
        if (b.dataset.f) { const f = await rpc('cfx_verif_fotos', { p_cuenta: v.cuenta }); modal('<h2>' + esc(v.nombre || v.email) + '</h2>' + ['frente', 'reverso', 'selfie'].map((k) => f[k] ? '<p class="sub">' + k + '</p><img alt="' + k + '" src="' + f[k] + '" style="max-width:100%;border-radius:10px">' : '').join('') + '<div class="btns"><button class="ghost" data-cerrar>Cerrar</button></div>'); }
        else if (b.dataset.ok) { if (!(await confirmar('Aprobar la identidad de ' + (v.nombre || v.email) + '.', 'Aprobar'))) return; await rpc('cfx_verif_resolver', { p_cuenta: v.cuenta, p_aprobar: true }); toast('Aprobada'); verif(); }
        else {
          const d = modal('<h2>Rechazar</h2><label>Motivo<input id="vm" maxlength="200" value="Las fotos no se leen bien"></label><div class="btns"><button class="ghost" data-cerrar>Cancelar</button><button id="vk">Rechazar</button></div>');
          d.querySelector('#vk').onclick = async () => { try { await rpc('cfx_verif_resolver', { p_cuenta: v.cuenta, p_aprobar: false, p_motivo: d.querySelector('#vm').value }); d.close(); toast('Rechazada'); verif(); } catch (x) { toast(nf(x)); } };
        }
      } catch (x) { toast(nf(x)); }
    };
  }

  async function humano() {
    let h = {};
    try { h = await rpc('cfx_humano') || {}; } catch (x) { caja().innerHTML = '<p class="sub warn">' + esc(nf(x)) + '</p>'; return; }
    caja().innerHTML = '<div class="card"><h2>Verificación humana</h2><p class="sub">Con Cloudflare Turnstile, antes de entrar o crear una cuenta aparece "Confirma que no eres un robot". Evita cuentas falsas y ataques.</p>' +
      '<ol class="sub"><li>En Cloudflare → Turnstile crea un sitio con los dominios de tus apps y copia la <b>site key</b> y la <b>secret key</b>.</li>' +
      '<li>Pega la site key aquí y guárdala en las 7 apps.</li><li>En cada Supabase: Authentication → Attack Protection → CAPTCHA → Turnstile, pega la secret key y guarda.</li></ol>' +
      '<p class="sub">Primero el paso 2 y después el 3 (si no, nadie puede entrar). Para apagarlo: deja vacío y guarda, y apágalo en Supabase.</p>' +
      '<label>Site key<input id="huK" value="' + esc(h.site_key || '') + '" placeholder="0x4AAAAAAA…"></label>' +
      '<label>Secret key (compras sin cuenta) <input id="huS" type="password" autocomplete="off" placeholder="' + (h.invitados ? '•••• guardada · vacío = no cambiar' : 'Opcional: 0x4AAAAAAA…') + '"></label>' +
      '<p class="sub">Con la secret key, las compras sin cuenta de la tienda también piden la verificación y la base la revisa con Cloudflare (no sale de la base). ' +
      (h.invitados ? '✅ Activa en esta app. <label class="fila" style="gap:8px;display:inline-flex"><input type="checkbox" id="huQ" style="width:auto"> Quitarla</label>' : 'Sin secret key: las compras sin cuenta no la piden.') + '</p>' +
      '<label class="fila" style="gap:8px"><input type="checkbox" id="huTodas" style="width:auto" checked> Guardar en las 7 apps</label><button type="button" class="block" id="huG">Guardar</button><div id="huR"></div></div>';
    raiz.querySelector('#huG').onclick = async () => {
      const apps = raiz.querySelector('#huTodas').checked ? M().APPS.filter(conectada) : [app()], res = [];
      const q = raiz.querySelector('#huQ'), sec = q && q.checked ? '' : (raiz.querySelector('#huS').value.trim() || null);
      for (const a of apps) { try { await M().rpcDe(M().cliente(a), 'cfx_humano_guardar', { p_site_key: raiz.querySelector('#huK').value.trim(), p_secreto: sec }); res.push(a.nombre + ': ✓'); } catch (x) { res.push(a.nombre + ': ' + nf(x)); } }
      raiz.querySelector('#huS').value = '';
      raiz.querySelector('#huR').innerHTML = res.map((t) => '<p class="sub">' + esc(t) + '</p>').join('');
    };
  }

  // G164 📱 Equipos por cuenta: tope por app (por defecto 3) + equipos extra (se suman a una cuenta por correo, como módulo 'equipos').
  //   El servidor de cada app lee el tope (núcleo sql/equipos.sql): el que pasa del tope elige cuál cerrar. El administrador no tiene tope.
  async function equipos() {
    let e = {};
    try { e = await rpc('cfx_equipos_conf_admin') || {}; } catch (x) { caja().innerHTML = '<p class="sub warn">' + esc(nf(x)) + ' · Falta correr el SQL de esta app (G164).</p>'; return; }
    caja().innerHTML = '<div class="card"><h2>📱 Equipos por cuenta</h2><p class="sub">Cuántos celulares o computadores pueden usar la misma cuenta a la vez en <b>' + esc(app().nombre) +
      '</b>. Si alguien entra en uno más, la app le pide elegir cuál cerrar. Evita cuentas compartidas.</p>' +
      '<p class="sub">Ahora: ' + esc(e.abiertos || 0) + ' equipos abiertos en ' + esc(e.cuentas || 0) + ' cuentas · ' + esc(e.extras || 0) + ' negocios con equipos extra' + (e.vendidos ? ' (' + esc(e.vendidos) + ' equipos pagados)' : '') + '.</p>' +
      '<label>Tope por cuenta<input id="eqT" type="number" inputmode="numeric" min="1" max="20" value="' + esc(e.tope || 3) + '"></label>' +
      '<label>➕ Equipos extra (lo que suma el extra que das por correo)<input id="eqX" type="number" inputmode="numeric" min="0" max="20" value="' + esc(e.extra == null ? 2 : e.extra) + '"></label>' +
      // G164 b: 📱 venta de equipos extra por cantidad (🧩 Módulos y Mis equipos de cada app). Premium paga el mismo % menos que en módulos.
      '<label>💲 Precio por equipo extra al mes<input id="eqP" type="number" inputmode="numeric" min="0" max="1000000" step="10" value="' + esc(e.precio == null ? 500 : e.precio) + '"></label>' +
      '<label class="fila" style="gap:8px"><input type="checkbox" id="eqV" style="width:auto"' + (e.venta === false ? '' : ' checked') + '> Vender equipos extra en la app (🧩 Módulos y Mis equipos)</label>' +
      '<label class="fila" style="gap:8px"><input type="checkbox" id="eqTodas" style="width:auto"> Guardar en todas las apps</label><button type="button" class="block" id="eqG">Guardar</button><div id="eqR"></div></div>' +
      '<div class="card"><h2>➕ Dar equipos extra</h2><p class="sub">A una cuenta de ' + esc(app().nombre) + ' (su negocio entero). 0 días = quitarlos.</p>' +
      '<label>Correo de la cuenta<input id="eqC" type="email" autocomplete="off" placeholder="cliente@correo.cl"></label>' +
      '<label>Días<input id="eqD" type="number" inputmode="numeric" min="0" max="3660" value="30"></label><button type="button" class="block" id="eqDar">Dar extra</button></div>';
    raiz.querySelector('#eqG').onclick = async () => {
      const t = +raiz.querySelector('#eqT').value, x = +raiz.querySelector('#eqX').value, pr = Math.round(+raiz.querySelector('#eqP').value), ve = raiz.querySelector('#eqV').checked, res = [];
      const apps = raiz.querySelector('#eqTodas').checked ? M().APPS.filter(conectada) : [app()];
      for (const a of apps) { try { const r = await M().rpcDe(M().cliente(a), 'cfx_equipos_guardar', { p_tope: t, p_extra: x, p_precio: pr, p_venta: ve }); res.push(a.nombre + ': ' + (r && r.error ? r.error : '✓')); } catch (y) { res.push(a.nombre + ': ' + nf(y)); } }
      raiz.querySelector('#eqR').innerHTML = res.map((z) => '<p class="sub">' + esc(z) + '</p>').join('');
    };
    raiz.querySelector('#eqDar').onclick = async () => {
      try { const r = await rpc('cfx_equipos_dar', { p_email: raiz.querySelector('#eqC').value.trim(), p_dias: +raiz.querySelector('#eqD').value });
        if (r && r.error) return toast(r.error); toast(+raiz.querySelector('#eqD').value ? '➕ Equipos extra activos' : 'Equipos extra quitados'); equipos(); } catch (y) { toast(nf(y)); }
    };
  }

  // 🌐 G33 · Dominio de CodeFix: 1 token de Cloudflare → la función "servidor" arma todo (dominio.ts) y aquí se ve el checklist ⏳/✅.
  // Cada app guarda su dirección (cfx_sitio): links, QR y correos usan el dominio cuando está ✅; vacío = workers.dev como hoy.
  const cmApp = () => M().APPS.find((a) => a.id === 'cm');
  const rpcCM = (fn, args) => M().rpcDe(M().cliente(cmApp()), fn, args);
  const despega = () => M().APPS.find((a) => a.id === 'aplicaciones');
  const marca = (ok) => ok ? '✅' : '⏳';
  async function armarDominio(dom) {
    let tiendas = [];
    if (conectada(despega())) { try { tiendas = ((await M().rpcDe(M().cliente(despega()), 'cfx_dominio')).tiendas || []).map((t) => t.dominio); } catch (x) { /* Despega sin la función: sin tiendas */ } }
    const { data, error } = await A.sb.functions.invoke('servidor', { body: { accion: 'dominio', dominio: dom, tiendas } });
    if (error || !data) throw new Error('La función "servidor" no responde: actualízala (CM → Apps → Centro de Mando).');
    if (!data.ok) throw new Error(data.error || 'No se pudo');
    // Cada app recibe su dirección (✅ solo si Cloudflare ya la sirve).
    const res = [];
    for (const a of M().APPS.filter(conectada)) {
      const x = (data.apps || {})[a.id]; if (!x) continue;
      try { await M().rpcDe(M().cliente(a), 'cfx_sitio_guardar', { p_dominio: data.dominio, p_url: x.url, p_activo: !!x.ok }); }
      catch (e) { res.push(a.nombre.split(' ·')[0]); }
    }
    if (data.cname && conectada(despega()) && (data.pasos || []).some((q) => q.k === 'saas' && q.ok)) { try { await M().rpcDe(M().cliente(despega()), 'cfx_dominio_guardar', { p_cname: data.cname }); } catch (e) { /* se reintenta al volver */ } }
    try { const c0 = (data.apps || {}).cm || {}; localStorage.setItem('cfx:sitio', JSON.stringify({ dominio: data.dominio, url: c0.url || '', activo: !!c0.ok })); } catch (e) { /* nada */ }
    data.sinFuncion = res;
    return data;
  }
  async function dominio() {
    let s = {}, hay = false;
    try { [s, hay] = await Promise.all([rpcCM('cfx_sitio'), rpcCM('cfx_cf_token_hay')]); } catch (x) { caja().innerHTML = '<p class="sub warn">' + esc(nf(x)) + '</p>'; return; }
    const dom = s.dominio || '';
    caja().innerHTML = '<div class="card" id="dbCaja"><h2>🌐 Dominio de CodeFix</h2><p class="sub">Tus apps en tu dominio: despega.<i>tudominio</i>, cm., barberia.… Compra el .cl en nic.cl y escríbelo aquí.</p>' +
      '<label>Dominio<input id="dbD" inputmode="url" maxlength="80" placeholder="codefix.cl" value="' + esc(dom) + '"></label>' +
      (hay ? '<p class="sub">🔑 Token de Cloudflare guardado. <a href="#" id="dbTC">Cambiar</a></p>' : '') +
      '<div id="dbTok"' + (hay ? ' hidden' : '') + '><details class="sub"><summary><b>Cómo sacar el token (1 vez)</b></summary><ol class="sub">' +
        '<li>Cloudflare → arriba a la derecha 👤 → <b>My Profile</b> → <b>API Tokens</b> → <b>Create Token</b>.</li>' +
        '<li>Plantilla <b>Edit Cloudflare Workers</b> → <b>Use template</b>.</li>' +
        '<li><b>+ Add more</b> y agrega: Zone · <b>Zone</b> · Edit · Zone · <b>DNS</b> · Edit · Zone · <b>SSL and Certificates</b> · Edit.</li>' +
        '<li>Zone Resources: <b>All zones</b>. Continue → Create Token → <b>Copy</b>.</li></ol></details>' +
        '<label>Token de Cloudflare<input id="dbT" autocomplete="off" maxlength="80" data-sin-voz placeholder="pega aquí el token"></label></div>' +
      '<button type="button" class="block" id="dbG">' + (dom ? '🔄 Revisar y armar' : 'Guardar y armar') + '</button><div id="dbR"></div></div><div id="dbNeg"></div>';
    const $ = (q) => raiz.querySelector(q);
    if ($('#dbTC')) $('#dbTC').onclick = (e) => { e.preventDefault(); $('#dbTok').hidden = false; };
    const ir = async () => {
      const d = $('#dbD').value.trim(), tk = $('#dbT').value.trim(), r = $('#dbR');
      if (!d) { toast('Escribe tu dominio, ej: codefix.cl'); return; }
      r.innerHTML = '<p class="sub">Armando en Cloudflare… (puede tardar 20 s)</p>'; $('#dbG').disabled = true;
      try {
        if (tk) {
          await rpcCM('cfx_cf_token_guardar', { p_token: tk }); $('#dbT').value = '';
          // G145 a: copia a Despega para que cada tienda conecte su dominio sola (función enviar).
          if (conectada(despega())) { try { await M().rpcDe(M().cliente(despega()), 'admin_set_secret', { p_name: 'cf_token', p_value: tk }); } catch (e) { toast('Despega: ' + nf(e)); } }
        }
        pintarDominio(await armarDominio(d));
      } catch (x) { r.innerHTML = '<p class="sub warn">' + esc(nf(x)) + '</p>'; }
      $('#dbG').disabled = false;
    };
    $('#dbG').onclick = ir;
    await negociosDominio(dom);
    if (dom && hay) ir();
  }
  function pintarDominio(d) {
    const r = raiz.querySelector('#dbR'), P = d.pasos || [], A2 = d.apps || {};
    const nom2 = { aplicaciones: 'Despega Pyme', cm: 'Centro de Mando', barberia: 'Reservaki', billetera: 'Billetera', bicitaller: 'BiciTaller', estaciona: 'Estaciona' };
    const ayuda = {
      token: '<p class="sub">Revisa que el token tenga los permisos de "Cómo sacar el token" y pégalo de nuevo.</p>',
      ns: '<div class="card"><p class="sub"><b>nic.cl</b> → Mis dominios → <b>' + esc(d.dominio) + '</b> → Servidores DNS → borra los que hay y pega estos 2 → Guardar:</p>' +
        (d.ns || []).map((n) => '<div class="fila"><code class="grow">' + esc(n) + '</code><button type="button" class="alt" data-cop="' + esc(n) + '">📋 Copiar</button></div>').join('') +
        '<p class="sub">Después vuelve aquí y toca 🔄 Revisar y armar.</p></div>',
      saas: '<p class="sub">Cloudflare → ' + esc(d.dominio) + ' → SSL/TLS → <b>Custom Hostnames</b> → <b>Enable Cloudflare for SaaS</b> (gratis hasta 100) → vuelve y toca 🔄.</p>'
    };
    r.innerHTML = '<h3>Checklist</h3>' + P.map((q) => '<div class="fila" data-paso="' + esc(q.k) + '"><span>' + marca(q.ok) + '</span><span class="grow">' + esc(q.t) + '</span></div>' + (!q.ok && ayuda[q.ayuda] ? ayuda[q.ayuda] : '')).join('') +
      (Object.keys(A2).length ? '<h3>Direcciones</h3>' + Object.keys(A2).map((k) => '<div class="fila"><span>' + marca(A2[k].ok) + '</span><span class="grow"><b>' + esc(nom2[k] || k) + '</b><br><span class="sub">' + esc(A2[k].url) + '</span></span></div>').join('') : '') +
      ((d.sinFuncion || []).length ? '<p class="sub warn">Sin guardar en: ' + esc(d.sinFuncion.join(', ')) + ' (su base se actualiza sola en máx. 10 min; toca 🔄 después).</p>' : '') +
      (P.length && P.every((q) => q.ok) ? '<p class="ok"><b>✅ Listo.</b> Falta 1 cosa en Supabase de cada app: Authentication → URL Configuration → Redirect URLs → Add URL → <code>https://*.' + esc(d.dominio) + '/**</code></p>' : '');
    r.querySelectorAll('[data-cop]').forEach((b) => { b.onclick = () => navigator.clipboard.writeText(b.dataset.cop).then(() => toast('Copiado: ' + b.dataset.cop)); });
    if (d.tiendas) pintarTiendas(d.tiendas);
  }
  // 🌐 Dominio de los negocios (G29 · Cloudflare for SaaS). Con el dominio de CodeFix ✅ el CNAME y los Custom Hostnames se arman solos.
  // G145 a: el dominio de cada tienda lo conecta la tienda en SU app (Despega → Ajustes → 🌐 Mi dominio → función enviar → Cloudflare).
  // Aquí solo: el token de CodeFix copiado a Despega + la lista para mirar (contraíble). Nada por tienda se configura en el CM.
  async function negociosDominio(dom) {
    const z = raiz.querySelector('#dbNeg'), dp = despega();
    if (!dp || !conectada(dp)) { z.innerHTML = '<p class="sub">Dominio de las tiendas: conéctate a Despega Pyme (Apps).</p>'; return; }
    let d, tok = null;
    try { [d, tok] = await Promise.all([M().rpcDe(M().cliente(dp), 'cfx_dominio'), M().rpcDe(M().cliente(dp), 'admin_secret_status').then((r) => !!(r || {}).cf_token).catch(() => null)]); }
    catch (x) { z.innerHTML = '<p class="sub warn">' + esc(nf(x)) + '</p>'; return; }
    const T = d.tiendas || [];
    z.innerHTML = '<div class="card"><h2>🏪 Dominio de las tiendas</h2><p class="sub">Cada tienda conecta <b>su</b> dominio en su app (Despega → Ajustes → 🌐 Mi dominio): copia el dato, lo pega en nic.cl y se activa solo. No tienes que hacer nada.</p>' +
      (tok === false ? '<p class="sub warn">⚠️ Despega aún no tiene el token de Cloudflare: pégalo arriba (Cambiar) y toca 🔄 para que las tiendas se conecten solas.</p>' : '') +
      (dom ? '' : '<details class="sub"><summary>Avanzado: destino del CNAME</summary><label>Destino del CNAME<input id="doC" inputmode="url" maxlength="80" placeholder="tiendas.codefix.cl" value="' + esc(d.cname || '') + '"></label><button type="button" class="block" id="doG">Guardar</button></details>') +
      '<details class="sub" id="doT"><summary>Ver tiendas con dominio (' + T.length + ')</summary>' + (T.length ? T.map((t) => '<div class="fila" data-host="www.' + esc(t.dominio) + '"><span class="grow"><b>www.' + esc(t.dominio) + '</b><br><span class="sub">tienda ' + esc(t.slug || '—') + '</span></span>' +
        (t.activo ? '<span class="pill ok">con módulo</span>' : '<span class="pill warn">sin módulo</span>') + '</div>').join('') : '<p class="empty">Ninguna tienda ha puesto su dominio todavía.</p>') + '</details></div>';
    if (z.querySelector('#doG')) z.querySelector('#doG').onclick = async () => { try { await M().rpcDe(M().cliente(dp), 'cfx_dominio_guardar', { p_cname: z.querySelector('#doC').value.trim() }); toast('Destino guardado en Despega Pyme'); negociosDominio(dom); } catch (x) { toast(nf(x)); } };
  }
  function pintarTiendas(L) {
    L.forEach((t) => {
      const f = raiz.querySelector('#doT [data-host="' + CSS.escape(t.host) + '"]'); if (!f) return;
      let e = f.querySelector('.cf'); if (!e) { e = document.createElement('span'); e.className = 'sub cf'; f.querySelector('.grow').appendChild(e); }
      e.textContent = ' · ' + marca(t.ok) + ' ' + t.estado;
    });
  }

  // 🛡️ Seguridad (A7): qué puede hacer alguien sin cuenta en esta app y cómo están sus buckets.
  async function seguridad() {
    let s;
    try { s = await rpc('cfx_seguridad'); } catch (x) { caja().innerHTML = '<p class="sub warn">' + esc(nf(x)) + '</p>'; return; }
    const ok = (b) => (b ? '✅' : '⚠️'), lista = (l) => (l.length ? l.map(esc).join(', ') : 'ninguna');
    const bk = (s.buckets || []).map((b) => '<li>' + ok(!b.publico || (b.mb && b.tipos)) + ' <b>' + esc(b.id) + '</b> · ' + (b.publico ? 'público (se ve con su dirección)' : 'privado') +
      ' · ' + (b.mb ? 'hasta ' + b.mb + ' MB' : 'sin límite de tamaño') + ' · ' + (b.tipos ? esc(b.tipos.join(', ')) : 'cualquier tipo') + (b.anon_lista ? ' · ⚠️ sin cuenta se puede listar' : '') + '</li>').join('');
    const h = s.humano || {};
    caja().innerHTML = '<div class="card"><h2>Seguridad de la app</h2>' +
      '<p>' + ok(!s.sin_rls.length) + ' Tablas sin reglas (RLS): ' + lista(s.sin_rls) + '</p>' +
      '<p>' + ok(!s.anon_escribe.length) + ' Sin cuenta pueden escribir en: ' + lista(s.anon_escribe) + '</p>' +
      '<p>' + ok(h.activo) + ' Verificación humana: ' + (h.activo ? 'activa al entrar' + (h.invitados ? ' y en compras sin cuenta' : '') : 'apagada (🤖 Humano)') + '</p>' +
      '<h3>Archivos (buckets)</h3><ul class="sub">' + (bk || '<li>Esta app no guarda archivos.</li>') + '</ul>' +
      '<details><summary class="sub">Lo que se ve sin cuenta: ' + s.anon_lee.length + ' tablas públicas y ' + s.funciones_anon.length + ' funciones</summary>' +
      '<p class="sub">Tablas: ' + lista(s.anon_lee) + '</p><p class="sub">Funciones: ' + lista(s.funciones_anon) + '</p>' +
      '<p class="sub">Son las de la vitrina, reservas y pedidos sin cuenta. Las de administrador ya no se pueden llamar sin cuenta.</p></details></div>';
  }

  // 🩺 Salud (G8): último ping anti-pausa y respaldo (GitHub Actions) y los errores que tuvo la app en los teléfonos.
  // ⚡ Carga real (B13): cuánto demora en abrir cada página en los teléfonos, últimos 7 días (carga.js → cfx_carga_anotar).
  function carga(L) {
    if (!L) return '<div class="card"><h2>⚡ Carga</h2><p class="sub">Actualiza la base de esta app (⚡ Actualizar base) para medir cuánto demora en abrir.</p></div>';
    const seg = (ms) => (ms / 1000).toLocaleString('es-CL', { maximumFractionDigits: 1 }) + ' s', ico = (ms) => (ms <= 2500 ? '✅' : ms <= 4000 ? '🟡' : '🔴');
    const n = L.reduce((a, x) => a + x.veces, 0), prom = n ? Math.round(L.reduce((a, x) => a + x.ms * x.veces, 0) / n) : 0;
    return '<div class="card"><h2>⚡ Carga (últimos 7 días)</h2>' + (!n ? '<p class="empty">Aún sin mediciones: se anotan solas cuando alguien abre la app.</p>' :
      '<p>' + ico(prom) + ' Abre en <b>' + seg(prom) + '</b> en promedio · ' + n + ' aperturas</p>' +
      L.map((x) => '<div class="fila" style="padding:6px 0;border-top:1px solid var(--line);gap:8px"><span class="grow" style="overflow-wrap:anywhere">' + ico(x.lcp || x.ms) + ' ' + esc(x.pagina) + '</span>' +
        '<span class="sub">' + seg(x.ms) + (x.lcp ? ' · se ve en ' + seg(x.lcp) : '') + ' · ' + x.veces + 'x' + (x.lentas ? ' · ' + Math.round(x.lentas * 100 / x.veces) + '% lentas' : '') +
        ' · ' + Math.round(x.cache * 100 / x.veces) + '% guardada</span></div>').join('') +
      '<p class="sub">✅ menos de 2,5 s · 🟡 hasta 4 s · 🔴 más. "Guardada" = abrió desde la copia del teléfono (más rápido).</p>') + '</div>';
  }

  async function salud() {
    let s;
    try { s = await rpc('cfx_salud'); } catch (x) { caja().innerHTML = '<p class="sub warn">' + esc(nf(x)) + '</p>'; return; }
    const dias = (t) => (t ? (Date.now() - new Date(t)) / 864e5 : 99), r = s.respaldo || null;
    caja().innerHTML = '<div class="card"><h2>Salud de ' + esc(app().nombre) + '</h2>' +
      '<p>' + (dias(s.ping) < 3 ? '✅' : '⚠️') + ' Ping anti-pausa: ' + (s.ping ? A.hace(s.ping) : 'nunca (revisa GitHub → SaaS → Actions → Salud)') + '</p>' +
      '<p>' + (r && dias(r.cuando) < 2 ? '✅' : '⚠️') + ' Respaldo: ' + (r ? A.hace(r.cuando) + ' · ' + esc(r.mb) + ' MB' : 'nunca (falta su secreto en GitHub → SaaS → Settings → Secrets)') + '</p>' +
      '<p>' + (s.analisis && dias(s.analisis.cuando) < 2 ? '✅' : '⚠️') + ' Análisis nocturno: ' + (s.analisis ? A.hace(s.analisis.cuando) + ' · ' + esc(s.analisis.negocios) + ' negocios' : 'nunca (GitHub → SaaS → Actions → Análisis nocturno)') + '</p>' +
      '<p>' + (s.errores_24h ? '⚠️ ' + s.errores_24h : '✅ 0') + ' errores en las últimas 24 h</p></div>' + carga(s.carga) +
      '<div class="card"><div class="fila"><h2 class="grow">Errores</h2>' + (s.errores.length ? '<button type="button" class="small" data-er="todos">Borrar todos</button>' : '') + '</div>' +
      (s.errores.map((e) => '<div style="padding:6px 0;border-top:1px solid var(--line)"><div class="fila"><b class="grow">' + esc(e.mensaje) + '</b><button type="button" class="small ghost" data-er="' + e.id + '">Borrar</button></div>' +
        '<div class="sub">' + (e.veces === 1 ? '1 vez' : e.veces + ' veces') + ' · ' + A.hace(e.ultimo) + ' · ' + esc(e.pagina) + (e.version ? ' · v' + esc(e.version) : '') + ' · ' + esc(e.navegador) + (e.con_cuenta ? ' · con cuenta' : '') + '</div>' +
        '<details><summary class="sub">Dónde</summary><pre class="sub" style="white-space:pre-wrap;font-size:11px">' + esc(e.donde) + '</pre></details></div>').join('') || '<p class="empty">Sin errores 🎉</p>') + '</div>';
    caja().onclick = async (ev) => {
      const b = ev.target.closest('[data-er]'); if (!b) return;
      if (b.dataset.er === 'todos' && !(await confirmar('Se borran todos los errores anotados de esta app.', 'Borrar'))) return;
      try { await rpc('cfx_errores_borrar', { p_id: b.dataset.er === 'todos' ? null : Number(b.dataset.er) }); toast('Borrado'); salud(); } catch (x) { toast(nf(x)); }
    };
  }

  async function registro() {
    // G145 c: el registro del CM (CSV, vaciar, motivo) vive aquí; antes estaba repetido en Ajustes.
    if (actual === 'cm' && window.CM_REGISTRO) {
      caja().innerHTML = '<div id="rgCfx"></div><div id="rgCm"></div>';
      setTimeout(() => window.CFX_AJUSTES && window.CFX_AJUSTES.registro(caja().querySelector('#rgCfx'), rpc, { lista: true }), 0);
      return window.CM_REGISTRO(caja().querySelector('#rgCm'));
    }
    let L = [];
    try { L = await rpc('cfx_registro_lista', { p_limite: 200 }); } catch (x) { caja().innerHTML = '<p class="sub warn">' + esc(nf(x)) + '</p>'; return; }
    setTimeout(() => window.CFX_AJUSTES && window.CFX_AJUSTES.registro(caja(), rpc, { recargar: registro }), 0);
    caja().innerHTML = '<div class="card"><h2>Lo que se hizo en ' + esc(app().nombre) + '</h2>' + (L.map((r) => '<div style="padding:4px 0;border-top:1px solid var(--line)"><b>' + esc(r.accion) + '</b> <span class="sub">' + esc(r.quien) + ' · ' + A.hace(r.creado) + '</span><div class="sub">' + esc(r.detalle) + '</div></div>').join('') || '<p class="empty">Sin registros</p>') + '</div>';
    let P = []; try { P = await rpc('admin_auditoria'); } catch (x) { P = []; }
    // Hay apps cuyo registro del panel ES el común (Despega): no repetir lo que ya está arriba.
    const ya = new Set(L.map((r) => r.accion + '|' + Math.round(new Date(r.creado) / 1000)));
    P = (Array.isArray(P) ? P : []).filter((r) => !ya.has(r.accion + '|' + Math.round(new Date(r.created_at || r.at || r.creado) / 1000)));
    if (!P.length) return;
    const det = (d) => d == null ? '' : typeof d === 'string' ? d : JSON.stringify(d).slice(0, 160);
    caja().insertAdjacentHTML('beforeend', '<div class="card"><h2>En el 🧭 Panel de ' + esc(app().nombre.split(' ·')[0]) + '</h2>' + P.slice(0, 200).map((r) => '<div style="padding:4px 0;border-top:1px solid var(--line)"><b>' + esc(r.accion + (r.negocio ? ' · ' + r.negocio : '')) + '</b>' +
      ((r.rol || r.quien_rol) === 'socio' ? ' <span class="pill">socio</span>' : '') + ' <span class="sub">' + esc(r.quien || r.quien_nombre || '') + ' · ' + A.hace(r.created_at || r.at || r.creado) + '</span>' + (det(r.detalle) ? '<div class="sub">' + esc(det(r.detalle)) + '</div>' : '') + '</div>').join('') + '</div>');
  }

  // 🔔 Notificaciones: revisa en cada app si tiene las claves push y, si faltan, las crea desde aquí (una sola vez por app).
  const b64u = (u) => btoa(String.fromCharCode.apply(null, new Uint8Array(u))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  const PUSH = {
    cm: { leer: (c) => M().rpcDe(c, 'config_publica').then((r) => (r.config || {}).vapid_publica), crear: (c, pu, pr) => M().rpcDe(c, 'admin_push_claves', { p_publica: pu, p_privada: pr }) },
    billetera: { leer: (c) => M().rpcDe(c, 'config_publica').then((r) => r.vapid_public),
      crear: async (c, pu, pr) => { await M().rpcDe(c, 'admin_set_secret', { p_nombre: 'vapid_private', p_valor: pr }); await M().rpcDe(c, 'admin_set_secret', { p_nombre: 'vapid_public', p_valor: pu }); } },
    aplicaciones: { leer: (c) => M().rpcDe(c, 'public_config').then((r) => r.vapid_public),
      crear: async (c, pu, pr) => { await M().rpcDe(c, 'admin_set_secret', { p_name: 'vapid_private', p_value: pr }); await M().rpcDe(c, 'admin_set_secret', { p_name: 'vapid_public', p_value: pu }); } },
    barberia: { leer: (c) => M().rpcDe(c, 'config_publica').then((r) => r.vapid_public),
      crear: async (c, pu, pr) => { await M().rpcDe(c, 'admin_secreto', { p_name: 'vapid_private', p_value: pr }); await M().rpcDe(c, 'admin_secreto', { p_name: 'vapid_public', p_value: pu }); } },
    bicitaller: { leer: (c) => M().rpcDe(c, 'config_publica').then((r) => (r.config || {}).vapid_publica), crear: (c, pu, pr) => M().rpcDe(c, 'admin_push_claves', { p_publica: pu, p_privada: pr }) },
    contenido: { leer: (c) => M().rpcDe(c, 'config_publica').then((r) => (r.config || {}).vapid_publica), crear: (c, pu, pr) => M().rpcDe(c, 'admin_push_claves', { p_publica: pu, p_privada: pr }) },
    estaciona: { leer: (c) => M().rpcDe(c, 'ajustes_publicos').then((r) => r.vapid_public), crear: (c, pu, pr) => M().rpcDe(c, 'admin_guardar_ajustes', { p: { vapid_public: pu, vapid_private: pr } }) }
  };
  async function push() {
    const L = M().APPS.filter((a) => PUSH[a.id]);
    caja().innerHTML = '<div class="card"><h2>🔔 Notificaciones de las apps</h2><p class="sub">Cada app necesita sus claves push una sola vez. Si a alguien le sale "el administrador aún no activa las notificaciones", es porque a esa app le faltan: créalas aquí.</p><div id="puL"><p class="sub">Revisando…</p></div></div>' +
      (window.CM_PUSH ? '<details class="card" id="puCm"><summary><b>🛸 Centro de Mando: claves nuevas y 🧪 probar servidor</b></summary><div></div></details>' : '');
    { const d = caja().querySelector('#puCm'); if (d) d.addEventListener('toggle', () => { if (d.open && !d.dataset.ok) { d.dataset.ok = 1; window.CM_PUSH(d.querySelector('div')); } }); }
    const filas = await Promise.all(L.map(async (a) => {
      if (!conectada(a)) return [a, null, 'sin conectar'];
      try { return [a, !!(await PUSH[a.id].leer(M().cliente(a))), '']; } catch (x) { return [a, null, nf(x)]; }
    }));
    const el = raiz.querySelector('#puL'); if (!el) return;
    el.innerHTML = filas.map(([a, ok, err]) => '<div class="fila" style="padding:8px 0;border-top:1px solid var(--line);gap:8px"><span class="tit" style="flex:1">' + esc(a.nombre.split(' ·')[0]) + '</span>' +
      (ok === true ? '<span class="pill ok">✅ Listas</span>' : ok === false ? '<button type="button" class="small" data-pu="' + a.id + '">Crear claves</button>' : '<span class="sub">' + esc(err) + '</span>') + '</div>').join('');
    el.onclick = async (ev) => {
      const b = ev.target.closest('[data-pu]'); if (!b) return;
      const a = M().APPS.find((x) => x.id === b.dataset.pu);
      b.disabled = true; b.textContent = 'Creando…';
      try {
        const kp = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify']);
        const pu = b64u(await crypto.subtle.exportKey('raw', kp.publicKey)), pr = (await crypto.subtle.exportKey('jwk', kp.privateKey)).d;
        await PUSH[a.id].crear(M().cliente(a), pu, pr);
        toast('🔔 Claves creadas en ' + a.nombre.split(' ·')[0]); push();
      } catch (x) { b.disabled = false; b.textContent = 'Crear claves'; toast(nf(x)); }
    };
  }

  // G101 🛒 Mercado Libre: la app de desarrollador de Josué (una sola, para todas las tiendas de Despega). Cada tienda conecta SU cuenta (OAuth).
  async function ml() {
    const a = M().APPS.find((x) => x.id === 'aplicaciones');
    if (!a || !conectada(a)) { caja().innerHTML = '<div class="card"><p class="sub">Conéctate primero a Despega (arriba).</p></div>'; return; }
    const url = M().urlLimpia(a).split('?')[0];
    caja().innerHTML = '<div class="card"><h2>🛒 Mercado Libre · app de CodeFix</h2><p class="sub">Esto es de CodeFix, se hace <b>1 sola vez</b>: la "app de desarrollador" que Mercado Libre pide para que <b>cada tienda conecte SU cuenta en su app</b> (Despega → Ajustes → 🛒 Mercado Libre). Aquí nunca se configura una tienda.</p>' +
      '<p class="sub">1) Entra a <b>developers.mercadolibre.cl</b> → Mis aplicaciones → Crear aplicación.<br>2) En "URI de redirect" pega: <b class="una">' + esc(url) + '</b><br>3) Permisos: lectura y escritura (offline_access, read, write).<br>4) Copia aquí el App ID y la Clave secreta.</p>' +
      '<label>App ID<input id="mlI" inputmode="numeric" autocomplete="off" maxlength="25"></label>' +
      '<label>Clave secreta<input id="mlS" autocomplete="off" maxlength="80" data-sin-voz placeholder="(déjala vacía para no cambiarla)"></label>' +
      '<label>URI de redirect<input id="mlU" autocomplete="off" maxlength="200" value="' + esc(url) + '"></label>' +
      '<button type="button" class="block" id="mlOk">Guardar en Despega</button><p class="sub" id="mlE">Revisando…</p></div>';
    const c = M().cliente(a), q = (s) => caja().querySelector(s);
    const pintar = (r) => { q('#mlE').textContent = r.id && r.secreto ? '✅ Listo · ' + r.cuentas + ' tiendas conectadas · ' + r.vinculos + ' publicaciones unidas' : '⚠️ Falta ' + (r.id ? 'la Clave secreta' : 'el App ID'); if (r.id) q('#mlI').value = r.id; if (r.volver) q('#mlU').value = r.volver; };
    try { pintar(await M().rpcDe(c, 'ml_app_estado')); } catch (x) { q('#mlE').textContent = nf(x); }
    q('#mlOk').onclick = async () => {
      try { pintar(await M().rpcDe(c, 'ml_app_guardar', { p_id: q('#mlI').value.trim(), p_secreto: q('#mlS').value.trim(), p_volver: q('#mlU').value.trim() })); q('#mlS').value = ''; toast('🛒 Guardado en Despega'); }
      catch (x) { toast(nf(x)); }
    };
  }

  // G42f ✉️ Correo: UN solo Gmail de Josué para los correos de CodeFix (cuentas y avisos) de todas las apps.
  // Los correos de cada negocio a SUS clientes salen con el Gmail del propio negocio (en su app), nunca con este.
  const CORREO = {
    aplicaciones: { leer: (c) => M().rpcDe(c, 'admin_secret_status').then((r) => !!(r.gmail_user && r.gmail_app_password)),
      guardar: async (c, u, k, n) => { await M().rpcDe(c, 'admin_set_secret', { p_name: 'gmail_user', p_value: u }); await M().rpcDe(c, 'admin_set_secret', { p_name: 'gmail_app_password', p_value: k }); await M().rpcDe(c, 'admin_set_secret', { p_name: 'mail_from_name', p_value: n }); } }
  };
  const refDe = (a) => { try { const u = (M().cliente(a) || {}).supabaseUrl || ''; const m = /^https:\/\/([a-z0-9]+)\.supabase\.co/.exec(u); return m ? m[1] : ''; } catch (e) { return ''; } };
  async function correo() {
    const L = M().APPS.filter((a) => a.id !== 'contenido');
    caja().innerHTML = '<div class="card"><h2>✉️ Correo de CodeFix</h2><p class="sub">Un solo Gmail tuyo para todas las apps: correos de cuenta (entrar, cambiar clave) y avisos de CodeFix. Lo que cada negocio manda a SUS clientes sale con el Gmail del negocio (lo pone en su app).</p>' +
      '<label>Tu Gmail<input id="coU" type="email" autocomplete="off" maxlength="120" placeholder="tucorreo@gmail.com"></label>' +
      '<label>Contraseña de aplicación (16 letras)<input id="coP" autocomplete="off" maxlength="40" data-sin-voz></label>' +
      '<label>Nombre del remitente<input id="coN" maxlength="60" value="CodeFix"></label>' +
      '<button type="button" class="block" id="coOk">Guardar en todas las apps</button><p class="sub">La contraseña se crea en Google → Seguridad → Contraseñas de aplicaciones. No se puede volver a leer.</p></div>' +
      '<div class="card"><h2>Estado por app</h2><div id="coL"><p class="sub">Revisando…</p></div></div>' +
      '<div class="card"><h2>🔐 Correos de cuenta (Supabase)</h2><p class="sub">Supabase manda los correos de entrar y cambiar clave. En cada app, una vez: Authentication → Emails → SMTP Settings → Enable custom SMTP → host <b>smtp.gmail.com</b>, puerto <b>465</b>, usuario = tu Gmail, clave = la contraseña de aplicación → Save.</p><div id="coS"></div></div>';
    caja().querySelector('#coS').innerHTML = L.map((a) => { const r = refDe(a); return r ? '<a class="btn small ghost" style="margin:4px 4px 0 0" target="_blank" rel="noopener" href="https://supabase.com/dashboard/project/' + esc(r) + '/auth/smtp">' + esc(a.nombre.split(' ·')[0]) + ' ↗</a>' : ''; }).join('');
    const pintar = async () => {
      const filas = await Promise.all(L.map(async (a) => {
        if (!CORREO[a.id]) return [a, 'Solo correos de cuenta: Supabase (abajo)'];
        if (!conectada(a)) return [a, 'sin conectar'];
        try { return [a, (await CORREO[a.id].leer(M().cliente(a))) ? '✅ Listo' : '⚠️ Falta']; } catch (x) { return [a, nf(x)]; }
      }));
      const el = raiz.querySelector('#coL'); if (!el) return;
      el.innerHTML = filas.map(([a, t]) => '<div style="padding:8px 0;border-top:1px solid var(--line)"><b class="una" style="display:block">' + esc(a.nombre.split(' ·')[0]) + '</b><span class="sub">' + esc(t) + '</span></div>').join('');
    };
    pintar();
    caja().querySelector('#coOk').onclick = async () => {
      const u = caja().querySelector('#coU').value.trim(), k = caja().querySelector('#coP').value.replace(/\s/g, ''), n = caja().querySelector('#coN').value.trim() || 'CodeFix';
      if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(u)) { toast('Escribe tu Gmail'); return; }
      if (k.length !== 16) { toast('La contraseña de aplicación tiene 16 letras'); return; }
      const res = [];
      for (const a of L.filter((x) => CORREO[x.id])) {
        if (!conectada(a)) { res.push(a.nombre.split(' ·')[0] + ': sin conectar'); continue; }
        try { await CORREO[a.id].guardar(M().cliente(a), u, k, n); res.push(a.nombre.split(' ·')[0] + ': ✓'); } catch (x) { res.push(a.nombre.split(' ·')[0] + ': ' + nf(x)); }
      }
      caja().querySelector('#coP').value = '';
      toast('✉️ ' + res.join(' · ')); pintar();
    };
  }

  // 🔒 Datos personales (Ley 21.719): solicitudes de derechos con su plazo, brechas de seguridad, consentimientos y registro de tratamiento.
  const TIPO_D = { acceso: '📄 Acceso', rectificacion: '✏️ Rectificación', supresion: '🗑️ Supresión (borrar)', oposicion: '✋ Oposición', portabilidad: '📥 Portabilidad', bloqueo: '⏸️ Bloqueo' };
  const RAT = [['Cuentas', 'nombre, correo, teléfono, foto', 'dar el servicio', 'contrato', 'mientras exista la cuenta'],
    ['Pagos y Premium', 'comprobantes, montos, fechas', 'cobrar y llevar la contabilidad', 'contrato y ley tributaria', 'comprobante: hasta revisarlo; pago: plazo legal'],
    ['Avisos y chat', 'mensajes, suscripción push', 'avisar y dar soporte', 'contrato', 'avisos 30 días; chat 1 año'],
    ['Seguridad', 'intentos, registro de cambios, verificación humana', 'evitar fraudes', 'interés legítimo', 'registro: hasta que lo borres'],
    ['Identidad (si se pide)', 'RUT, cédula, selfie', 'verificar a la persona', 'consentimiento expreso', 'fotos: se borran al revisar'],
    ['Ofertas', 'cuenta y preferencias', 'publicidad', 'consentimiento (se retira cuando quieras)', 'hasta que lo retire']];
  async function datos() {
    let r, L, B;
    try { [r, L, B] = await Promise.all([rpc('cfx_privacidad_resumen'), rpc('cfx_derechos_lista', { p_todas: false }), rpc('cfx_brechas_lista')]); }
    catch (x) { caja().innerHTML = '<p class="sub warn">' + esc(nf(x)) + '</p>'; return; }
    const cons = (k) => (r.consent || []).find((x) => x.tipo === k) || { si: 0, no: 0 };
    caja().innerHTML = '<p class="sub">Ley 21.719 (vigente desde el 1-dic-2026): responder cada solicitud dentro de 30 días (prorrogable una vez) y avisar las brechas a la Agencia y a los afectados sin demora.</p>' +
      '<div class="card"><div class="fila"><span class="grow">Solicitudes en curso</span><b>' + r.pendientes + '</b></div><div class="fila"><span class="grow">Vencen en menos de 5 días</span><b' + (r.vencen ? ' class="warn"' : '') + '>' + r.vencen + '</b></div>' +
      '<div class="fila"><span class="grow">Brechas abiertas</span><b' + (r.brechas ? ' class="warn"' : '') + '>' + r.brechas + '</b></div>' +
      '<div class="fila"><span class="grow">Aceptan ofertas de CodeFix</span><b>' + cons('ofertas').si + '</b></div><div class="fila"><span class="grow">No quieren ofertas de negocios</span><b>' + cons('negocios').no + '</b></div></div>' +
      '<div class="card"><h2>Solicitudes</h2>' + (L.map((d, i) => '<div style="padding:6px 0;border-top:1px solid var(--line)"><div class="fila"><b class="grow">' + esc(TIPO_D[d.tipo] || d.tipo) + '</b><span class="pill ' + (d.dias < 5 ? 'warn' : 'ok') + '">' + (d.dias < 0 ? 'vencida' : d.dias + ' días') + '</span></div>' +
        '<p class="sub">' + esc(d.email) + ' · ' + A.hace(d.creado) + (d.estado === 'prorrogada' ? ' · prorrogada' : '') + '</p>' + (d.detalle ? '<p>' + esc(d.detalle) + '</p>' : '') +
        (d.tipo === 'supresion' ? '<p class="sub">Borra la cuenta en el panel de la app (menos lo que la ley obliga a guardar) y después responde aquí.</p>' : '') +
        '<div class="btns-s"><button type="button" class="small" data-dr="responder" data-i="' + i + '">Responder</button>' + (d.estado === 'pendiente' ? '<button type="button" class="small ghost" data-dr="prorrogar" data-i="' + i + '">Prorrogar 30 días</button>' : '') +
        '<button type="button" class="small ghost" data-dr="rechazar" data-i="' + i + '">No acoger</button></div></div>').join('') || '<p class="empty">Sin solicitudes en curso 🎉</p>') + '</div>' +
      '<div class="card"><div class="fila"><h2 class="grow">Brechas de seguridad</h2><button type="button" class="small" data-br="nueva">＋ Registrar</button></div>' +
      (B.map((b, i) => '<div style="padding:6px 0;border-top:1px solid var(--line)"><div class="fila"><b class="grow">#' + b.id + ' · ' + esc(b.descripcion) + '</b><span class="pill ' + (b.cerrada ? 'ok' : 'warn') + '">' + (b.cerrada ? 'cerrada' : 'riesgo ' + esc(b.riesgo)) + '</span></div>' +
        '<p class="sub">Detectada ' + A.hace(b.detectada) + ' · ' + b.afectados + ' afectados' + (b.datos ? ' · ' + esc(b.datos) : '') + '</p>' + (b.medidas ? '<p class="sub">Medidas: ' + esc(b.medidas) + '</p>' : '') +
        '<p class="sub">Agencia: ' + (b.agencia ? '✓ ' + A.hace(b.agencia) : '⏳ falta avisar') + ' · Afectados: ' + (b.titulares ? '✓ ' + b.avisados + ' avisados' : '⏳ falta avisar') + '</p>' +
        (b.cerrada ? '' : '<div class="btns-s"><button type="button" class="small ghost" data-br="editar" data-i="' + i + '">Editar</button>' + (b.agencia ? '' : '<button type="button" class="small" data-br="agencia" data-i="' + i + '">Ya avisé a la Agencia</button>') +
          '<button type="button" class="small" data-br="avisar" data-i="' + i + '">Avisar a los afectados</button><button type="button" class="small ghost" data-br="cerrar" data-i="' + i + '">Cerrar</button></div>') + '</div>').join('') || '<p class="empty">Sin brechas registradas.</p>') + '</div>' +
      '<details class="card"><summary><b>Registro de actividades de tratamiento</b></summary><p class="sub">Qué datos trata ' + esc(app().nombre.split(' ·')[0]) + ', para qué, con qué base y cuánto tiempo. Encargados: Supabase (base de datos) y Cloudflare (publicación); servidores fuera de Chile.</p>' +
        RAT.map((x) => '<div style="padding:4px 0;border-top:1px solid var(--line)"><b>' + esc(x[0]) + '</b><div class="sub">' + esc(x[1]) + ' · ' + esc(x[2]) + ' · base: ' + esc(x[3]) + ' · ' + esc(x[4]) + '</div></div>').join('') + '</details>';
    const brecha = (b) => {
      b = b || {};
      const d = modal('<h2>' + (b.id ? 'Brecha #' + b.id : 'Registrar brecha') + '</h2><label>Qué pasó<textarea id="brD" rows="3" maxlength="1000">' + esc(b.descripcion || '') + '</textarea></label>' +
        '<label>Qué datos se vieron afectados<input id="brT" maxlength="500" value="' + esc(b.datos || '') + '" placeholder="correos, teléfonos…"></label><label>Cuántas personas (aprox.)<input id="brN" type="number" min="0" value="' + (b.afectados || 0) + '"></label>' +
        '<label>Riesgo<select id="brR">' + ['bajo', 'medio', 'alto'].map((x) => '<option' + ((b.riesgo || 'medio') === x ? ' selected' : '') + '>' + x + '</option>').join('') + '</select></label>' +
        '<label>Medidas tomadas<textarea id="brM" rows="2" maxlength="1000">' + esc(b.medidas || '') + '</textarea></label><div class="btns"><button class="ghost" data-cerrar>Cancelar</button><button id="brG">Guardar</button></div>');
      d.querySelector('#brG').onclick = async () => {
        try { await rpc('cfx_brecha_guardar', { p: { id: b.id || '', descripcion: d.querySelector('#brD').value, datos: d.querySelector('#brT').value, afectados: d.querySelector('#brN').value, riesgo: d.querySelector('#brR').value, medidas: d.querySelector('#brM').value } }); d.close(); toast('Guardado'); datos(); }
        catch (x) { toast(nf(x)); }
      };
    };
    caja().onclick = async (ev) => {
      const b = ev.target.closest('[data-dr],[data-br]'); if (!b) return;
      try {
        if (b.dataset.dr) {
          const s = L[+b.dataset.i], ac = b.dataset.dr;
          const d = modal('<h2>' + (ac === 'responder' ? 'Responder' : ac === 'prorrogar' ? 'Prorrogar 30 días' : 'No acoger') + '</h2><p class="sub">' + esc(TIPO_D[s.tipo] + ' · ' + s.email) + '. Le llega como aviso.</p>' +
            '<label>' + (ac === 'responder' ? 'Respuesta' : 'Motivo') + '<textarea id="drT" rows="3" maxlength="800"></textarea></label><div class="btns"><button class="ghost" data-cerrar>Cancelar</button><button id="drG">Enviar</button></div>');
          d.querySelector('#drG').onclick = async () => { try { await rpc('cfx_derecho_responder', { p_id: s.id, p_accion: ac, p_respuesta: d.querySelector('#drT').value }); d.close(); toast('Listo'); datos(); } catch (x) { toast(nf(x)); } };
          return;
        }
        const x = B[+b.dataset.i];
        if (b.dataset.br === 'nueva') return brecha();
        if (b.dataset.br === 'editar') return brecha(x);
        if (b.dataset.br === 'agencia' || b.dataset.br === 'cerrar') {
          if (!(await confirmar(b.dataset.br === 'agencia' ? 'Marca que ya informaste la brecha #' + x.id + ' a la Agencia de Protección de Datos Personales.' : '¿Cerrar la brecha #' + x.id + '?', 'Confirmar'))) return;
          await rpc('cfx_brecha_marcar', { p_id: x.id, p_que: b.dataset.br }); toast('Listo'); return datos();
        }
        const d = modal('<h2>Avisar a los afectados</h2><label>A quién<select id="baD"><option value="todos">Todos</option><option value="negocios">Negocios</option><option value="clientes">Clientes</option></select></label>' +
          '<label>Título<input id="baT" maxlength="80" value="⚠️ Aviso de seguridad"></label><label>Mensaje<textarea id="baC" rows="4" maxlength="240">Detectamos un problema de seguridad que pudo afectar ' + esc(x.datos || 'tus datos') + '. Ya lo corregimos. Te recomendamos cambiar tu clave. Dudas: chat de soporte.</textarea></label>' +
          '<div class="btns"><button class="ghost" data-cerrar>Cancelar</button><button id="baG">Enviar</button></div>');
        d.querySelector('#baG').onclick = async () => { try { const n = await rpc('cfx_brecha_avisar', { p_id: x.id, p_destino: d.querySelector('#baD').value, p_titulo: d.querySelector('#baT').value, p_cuerpo: d.querySelector('#baC').value }); d.close(); toast('Avisados: ' + n); datos(); } catch (e) { toast(nf(e)); } };
      } catch (e) { toast(nf(e)); }
    };
  }

  // G93 📢 Anuncios: campañas del CM que se publican en las apps (admin/anuncios.js).
  const anuncios = () => global.AnunciosCM.render(caja());
  // G193 · 🧭 Panel de la app DENTRO de Control (un solo lugar: Apps → 🧭 Panel trae aquí, no abre otra pantalla).
  function panel() {
    const a = app();
    if (!global.PanelApps || !global.PanelApps.tiene(a.id)) { caja().innerHTML = '<p class="sub">' + esc(a.nombre.split(' ·')[0]) + ' no tiene panel propio: todo lo suyo está en las otras secciones de Control.</p>'; return; }
    const o = pend; pend = null;
    global.PanelApps.abrir(a, M().cliente(a), caja(), null, Object.assign({ dentro: true }, o || {}));
  }
  // G195 🧩 Módulos comerciales de la app (admin/modulos.js): fichas, precios, ofertas, cupones, derechos por negocio, lote, métricas y prender venta.
  function modulos() {
    if (!global.ModulosCM) { caja().innerHTML = '<p class="sub warn">Falta admin/modulos.js: recarga el Centro de Mando.</p>'; return; }
    global.ModulosCM.render(caja(), { rpc, nf, nombre: app().nombre.split(' ·')[0] });
  }
  const F = { panel, modulos, negocios, avisar, anuncios, planes, textos, keys, pruebas, cupones, verif, humano, equipos, dominio, push, correo, ml, referidos, socios, datos, seguridad, salud, optimizar, registro };
  // G200 ⚡ Optimizar: pantalla propia (admin/optimizar.js); usa la app elegida arriba para lo de "Solo esta app".
  function optimizar() { global.CMOptimizar.render(caja(), { app }); }
  // Referidos: quién invitó a quién (con qué cuenta), ranking, premio automático y premio a mano (días + sticker).
  const STICKERS = ['🏆 ¡Eres un crack invitando!', '🚀 ¡Vas volando! Gracias por recomendarnos', '💪 ¡Sigue así, vas muy bien!', '🌟 ¡Gracias por correr la voz!'];
  // G95 🎁 Pruebas gratis: quién probó qué y cuándo (una vez por correo; la lista no se borra al eliminar la cuenta).
  async function pruebas() {
    let r;
    try { r = await rpc('cfx_pruebas_admin'); } catch (x) { caja().innerHTML = '<p class="sub warn">' + esc(nf(x)) + '</p>'; return; }
    const nomItem = (k) => k === 'pro' ? '⭐ Premium' : k === 'pack' ? '📦 Pack' : '🧩 ' + nom(k);
    const items = Object.entries(r.items || {}).sort((a, b) => b[1] - a[1]), U = r.ultimas || [];
    caja().innerHTML = '<div class="card"><h3 style="margin-top:0">🎁 Pruebas gratis usadas</h3>' +
      '<p class="sub">Cada correo prueba Premium y cada módulo una sola vez. Si borra su cuenta y vuelve con el mismo correo, ya no ve el botón. Los días se cambian en Apps → 🧩 Módulos → Días de prueba (0 = sin prueba).</p>' +
      (items.length ? '<div class="chips">' + items.map(([k, n]) => '<span class="pill info">' + esc(nomItem(k)) + ' · ' + n + '</span>').join('') + '</div>' : '') +
      '<p class="sub">Total: ' + (+r.total || 0) + '</p></div>' +
      (U.length ? '<div class="card">' + U.map((f) => '<div class="fila"><span class="grow"><b>' + esc(f.email || '(cuenta borrada)') + '</b><br><span class="sub">' + esc(nomItem(f.item)) + ' · ' +
        new Date(f.creado).toLocaleDateString('es-CL') + '</span></span></div>').join('') + '</div>' : '<p class="empty">Nadie ha usado una prueba gratis todavía.</p>');
  }

  async function referidos() {
    let r;
    try { r = await rpc('cfx_ref_lista'); } catch (x) { caja().innerHTML = '<p class="sub warn">' + esc(nf(x)) + '</p>'; return; }
    const F2 = r.filas || [], rk = {};
    F2.forEach((f) => { const k = f.invito; rk[k] = rk[k] || { id: k, email: f.invito_email || '—', n: 0, pagaron: 0, dias: 0 }; rk[k].n++; if (f.pago) rk[k].pagaron++; rk[k].dias += f.dias_dados || 0; });
    const R = Object.values(rk).sort((a, b) => b.n - a.n || b.pagaron - a.pagaron);
    caja().innerHTML = '<div class="card"><h3 style="margin-top:0">Premio automático</h3><p class="sub">Cuando un invitado paga su primer Premium, quien lo invitó recibe estos días (0 = apagado).' +
        ((r.config || {}).propio ? ' 🤝 Un solo lugar: vale también para la invitación propia de ' + esc(app().nombre.split(' ·')[0]) + ' (antes se cambiaba en su 🧭 Panel).' : '') + '</p>' +
        '<div class="fila"><input id="rfDias" type="number" inputmode="numeric" min="0" max="365" style="max-width:110px" value="' + ((r.config || {}).dias_auto || 0) + '"><button type="button" class="small" id="rfGuardar">Guardar</button></div>' +
        (r.modulo_dias != null ? '<p class="sub">🧩 Aparte, al primer pago de un módulo ambos ganan ' + (+r.modulo_dias || 0) + ' días de ese módulo: se cambia en 🧩 Módulos → 💲 Precios.</p>' : '') + '</div>' +
      '<h3>Ranking de embajadores</h3>' + (R.length ? R.map((x, i) => '<div class="card"><div class="fila"><span class="tit grow">' + (i < 3 ? ['🥇', '🥈', '🥉'][i] + ' ' : '') + esc(x.email) + '</span><span class="pill info">' + x.n + ' invitado' + (x.n > 1 ? 's' : '') + '</span></div>' +
          '<p class="sub">' + x.pagaron + ' ya pagaron · ' + x.dias + ' días regalados</p><div class="btns-s"><button type="button" class="small" data-premio="' + esc(x.id) + '" data-em="' + esc(x.email) + '">🎁 Dar días o sticker</button></div></div>').join('')
        : '<p class="empty">Aún nadie se registró con un código.</p>') +
      (F2.length ? '<h3>Registros con código</h3><div class="card">' + F2.map((f) => '<div class="fila"><span class="grow"><b>' + esc(f.nombre || f.email) + '</b> <span class="sub">' + esc(f.email) + '</span><br><span class="sub">invitado por ' + esc(f.invito_email || '—') + ' · código ' + esc(f.codigo) + ' · ' + A.hace(f.creado) + '</span></span>' +
        (f.pago ? '<span class="pill ok">pagó</span>' : '<span class="pill">gratis</span>') + '</div>').join('') + '</div>' : '');
    caja().querySelector('#rfGuardar').onclick = async () => { try { await rpc('cfx_ref_config_guardar', { p_dias_auto: +caja().querySelector('#rfDias').value || 0 }); toast('Guardado en ' + app().nombre.split(' ·')[0]); } catch (x) { toast(nf(x)); } };
    caja().onclick = (ev) => {
      const b = ev.target.closest('[data-premio]'); if (!b) return;
      const d = modal('<h2>🎁 Premiar a ' + esc(b.dataset.em) + '</h2><label>Días de Premium de regalo (0 = solo el sticker)<input id="rpD" type="number" inputmode="numeric" min="0" max="365" value="15"></label>' +
        '<label>Sticker o mensaje</label><div class="chips" id="rpS">' + STICKERS.map((t, i) => '<button type="button" class="chip' + (i ? '' : ' on') + '" data-t="' + esc(t) + '">' + esc(t) + '</button>').join('') + '</div>' +
        '<input id="rpM" maxlength="90" value="' + esc(STICKERS[0]) + '"><div class="btns"><button class="ghost" data-cerrar type="button">Cancelar</button><button id="rpOk" type="button">Enviar</button></div>');
      d.querySelector('#rpS').onclick = (e) => { const t = e.target.closest('[data-t]'); if (!t) return; d.querySelectorAll('#rpS .chip').forEach((x) => x.classList.toggle('on', x === t)); d.querySelector('#rpM').value = t.dataset.t; };
      d.querySelector('#rpOk').onclick = async () => {
        try { const x = await rpc('cfx_ref_premiar', { p_cuenta: b.dataset.premio, p_dias: +d.querySelector('#rpD').value || 0, p_mensaje: d.querySelector('#rpM').value }); d.close(); toast(x.dias ? 'Listo: ' + x.dias + ' días + sticker enviados' : 'Sticker enviado'); referidos(); }
        catch (er) { toast(nf(er)); }
      };
    };
  }

  // Socios comunes (Billetera, Órbita y Estaciona): administran igual que tú, pero solo tú agregas o quitas socios.
  const CON_SOCIOS = ['billetera', 'aplicaciones', 'estaciona'];
  async function socios() {
    if (!CON_SOCIOS.includes(actual)) { caja().innerHTML = '<p class="sub">' + esc(app().nombre.split(' ·')[0]) + ' maneja sus socios en su propio panel (Ajustes → Socios).</p>'; return; }
    let L;
    try { L = await rpc('cfx_socios_lista'); } catch (x) { caja().innerHTML = '<p class="sub warn">' + esc(nf(x)) + '</p>'; return; }
    caja().innerHTML = '<p class="sub">El socio entra a ' + esc(app().nombre.split(' ·')[0]) + ' con su correo y administra igual que tú (se le ve SOCIO). No puede agregar ni quitar socios. Lo que hace queda en el Registro.</p>' +
      '<div class="card"><label>Correo del socio<input id="soE" type="email" maxlength="120" placeholder="socio@correo.cl"></label><label>Nombre (opcional)<input id="soN" maxlength="60"></label><button type="button" id="soOk">Agregar socio</button></div>' +
      (L.length ? L.map((x) => '<div class="card"><div class="fila"><span class="tit grow">' + esc(x.nombre || x.email) + '</span>' + (x.tiene_cuenta ? '<span class="pill ok">con cuenta</span>' : '<span class="pill warn">aún sin cuenta</span>') + '</div>' +
        '<p class="sub">' + esc(x.email) + ' · desde ' + A.hace(x.creado) + '</p><div class="btns-s"><button type="button" class="small ghost" data-quitar="' + esc(x.email) + '">Quitar</button></div></div>').join('') : '<p class="empty">Sin socios todavía.</p>');
    caja().querySelector('#soOk').onclick = async () => {
      const e = caja().querySelector('#soE').value.trim(); if (!/^\S+@\S+\.\S+$/.test(e)) { toast('Escribe un correo válido'); return; }
      try { await rpc('cfx_socio_guardar', { p_email: e, p_nombre: caja().querySelector('#soN').value, p_si: true }); toast('Socio agregado: que cree su cuenta con ese correo (o entre si ya la tiene)'); socios(); } catch (x) { toast(nf(x)); }
    };
    caja().onclick = async (ev) => {
      const b = ev.target.closest('[data-quitar]'); if (!b) return;
      if (!(await confirmar('¿Quitar a ' + b.dataset.quitar + ' como socio?', 'Quitar'))) return;
      try { await rpc('cfx_socio_guardar', { p_email: b.dataset.quitar, p_si: false }); toast('Quitado'); socios(); } catch (x) { toast(nf(x)); }
    };
  }

  async function render(el) {
    raiz = el;
    if (SOCIO() && /^(planes|textos|optimizar)$/.test(seccion)) seccion = 'negocios';
    try { const s0 = sessionStorage.getItem('cm-control-secc'); if (s0) { sessionStorage.removeItem('cm-control-secc'); if (F[s0]) seccion = s0; } } catch (x) { /* nada */ }  // G85: desde Pagos → 🏷️ Cupones
    el.innerHTML = '<div class="titulo-v"><h2>Control</h2><span class="sub">Las 7 apps</span></div><p class="sub">Cargando…</p>';
    await M().preparar();
    const a = app();
    el.innerHTML = '<div class="titulo-v"><h2>Control</h2><span class="sub">Las 7 apps</span></div>' +
      '<div id="ctlApps"></div>' +  // G85: caja de apps (antes, 7 botones que bajaban de línea)
      '<div class="chips" data-cfx-pestanas>' + SECC.filter((s) => !(SOCIO() && /^(planes|textos|optimizar)$/.test(s[0]))).map((s) => '<button type="button" class="chip' + (s[0] === seccion ? ' on' : '') + '" data-s="' + s[0] + '">' + s[1] + '</button>').join('') + '</div><div id="ctlCuerpo"></div>';
    await M().cajaApps(el.querySelector('#ctlApps'), actual, (id) => { actual = id; render(el); }, { sub: (x) => conectada(x) ? '' : '🔌 Sin conectar' });
    el.querySelectorAll('[data-s]').forEach((b) => { b.onclick = () => { seccion = b.dataset.s; render(el); }; });
    if (!conectada(a)) {
      caja().innerHTML = '<div class="card"><p>Conéctate a ' + esc(a.nombre) + ' con tu cuenta de administrador de esa app (queda guardada en este teléfono).</p><button type="button" id="ctlCon">Conectar</button></div>';
      raiz.querySelector('#ctlCon').onclick = () => M().conectar(a, () => render(el));
      return;
    }
    caja().onclick = null; caja().onchange = null;
    F[seccion]();
  }
  // G193 · Ir a Control con una app y sección ya elegidas (Apps → 🧭 Panel, Usuarios → + Cuenta). o = { seccion, boton } del panel.
  function ir(id, secc, o) {
    actual = id; seccion = secc || 'panel'; pend = o || null;
    const b = document.querySelector('[data-v="control"]'); if (b) b.click(); else if (raiz) render(raiz); else location.hash = '#control';
  }
  global.ControlApps = { render, ir };
})(window);
