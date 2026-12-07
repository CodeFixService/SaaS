/* Centro de Mando · Panel de administración (admin = todo; socio = todo, pero cada cambio pide motivo y queda en el registro). */
(async function () {
  'use strict';
  const { $, esc, rpc, toast, modal, confirmar } = App;
  App.registrarSW();
  const yo = await App.requerir(['admin', 'socio']);
  try { sessionStorage.setItem('cm-abierto', '1'); } catch (e) { /* nada */ }
  const SUPER = yo.rol === 'admin';
  window.CM_SOCIO = !SUPER;  // G90: el socio no ve lo que el servidor le rechaza (Liberar, Ajustes, Planes, Textos, imágenes)
  let pub = await App.cargarPublica();
  const MB = (b) => b < 1048576 ? Math.round(b / 1024) + ' KB' : (b / 1048576).toFixed(1).replace('.', ',') + ' MB';
  const el = (v) => $('v-' + v);
  const err = (e) => toast(e.message || String(e));

  // El socio siempre explica por qué; el administrador puede omitirlo.
  function motivo(titulo) {
    return new Promise((ok) => {
      const d = modal('<h2>' + esc(titulo) + '</h2><label>' + (SUPER ? 'Motivo (opcional)' : 'Motivo (obligatorio)') + '<input id="mo" maxlength="200" placeholder="¿Por qué?"></label><div class="btns"><button class="ghost" data-cerrar type="button">Cancelar</button><button id="mok" type="button">Confirmar</button></div>');
      let res = null;
      d.querySelector('#mok').onclick = () => { const v = d.querySelector('#mo').value.trim(); if (!SUPER && v.length < 4) return toast('Escribe el motivo'); res = v; d.close(); };
      d.addEventListener('close', () => ok(res));
      d.querySelector('#mo').focus();
    });
  }
  const show = App.pestanas((v) => ({ resumen, usuarios, pagos: () => window.PagosCentral.render(el('pagos')), mensajes: () => window.MensajesCentral.render(el('mensajes')), control: () => window.ControlApps.render(el('control')), analitica: () => window.AnaliticaCM.render(el('analitica')), ajustes: () => ajustes(), apps: () => window.MisApps.render(el('apps')) }[v] || (() => {}))());
  // Ajustes en cuadrícula (núcleo): cada sección se abre dentro y "←" vuelve a las tarjetas.
  let AJ = null;
  const irAjuste = (k) => { show('ajustes'); AJ.abrir(k); };
  App.ponerIconos(); App.campana($('bCampana'));

  // G189 🔎 Buscador universal (núcleo buscar.js) arriba del Resumen: pestañas, ajustes, secciones y usuarios de las apps. Un solo nodo (no pierde lo escrito al refrescar).
  let BUS = null;
  function buscador() {
    if (!window.CFX_BUSCAR) return null;
    if (BUS) return BUS;
    BUS = document.createElement('div');
    CFX_BUSCAR.montar(BUS, {
      texto: 'Buscar usuarios, apps, ajustes…',
      preparar: () => { if (!AJ) try { ajustes(); } catch (e) { /* sigue sin ajustes */ } },
      atajos: [
        { t: 'Empresas', d: 'Resumen · 🧹 Limpiar', ico: 'tienda', accion: () => { show('resumen'); setTimeout(() => { const x = $('rEmp'); if (x) x.scrollIntoView({ behavior: 'smooth' }); }, 400); } },
        { t: 'Fallas reportadas', d: 'Mensajes · 🐞 Fallas', ico: 'bicho', extra: 'errores bugs', accion: () => show('mensajes') },
        { t: 'Chat de soporte', d: 'Mensajes', ico: 'chat', extra: 'soporte conversaciones', accion: () => show('mensajes') },
        { t: 'Liberar versión', d: 'Apps · 🚀 Liberar', ico: 'cohete', extra: 'actualizar base version', accion: () => show('apps') },
        { t: 'Venta de módulos', d: 'Apps · 🧩 Módulos de cada app', ico: 'apps', extra: 'precios packs campaña regalar', accion: () => show('apps') },
        { t: 'Pagos por revisar', d: 'Pagos', ico: 'pesos', extra: 'comprobantes cupones precios', accion: () => show('pagos') },
        { t: 'Notificaciones push', d: 'Control · 🔔', ico: 'campana', extra: 'claves', accion: () => show('control') },
        { t: 'Registro', d: 'Control · 📜', ico: 'documento', extra: 'log csv', accion: () => show('control') },
        { t: 'Correo', d: 'Control · ✉️', ico: 'correo', accion: () => show('control') },
        { t: 'Dominio', d: 'Control · 🌐', ico: 'mundo', accion: () => show('control') }
      ],
      fuentes: [{ k: 'usuarios', t: 'Usuarios', ico: 'usuario', min: 2, buscar: async (q) => ((await rpc('admin_usuarios', { p_buscar: q })) || []).slice(0, 30).map((u) => ({
        t: u.nombre || u.email, d: [u.email, u.rol].filter(Boolean).join(' · '), ico: 'usuario',
        accion: () => { show('usuarios'); setTimeout(() => { const i = $('uQ'); if (i) { i.value = u.email; i.dispatchEvent(new Event('input', { bubbles: true })); } else usuarios(u.email); }, 0); } })) }]
    });
    return BUS;
  }
  async function resumen() {
    el('resumen').innerHTML = '<p class="sub">Cargando…</p>';
    try {
      const r = await rpc('admin_resumen');
      el('resumen').innerHTML = '<div class="titulo-v"><h2>Resumen</h2><span class="sub">' + (SUPER ? 'Administrador' : 'Socio') + '</span></div><div class="stats">' +
        [['Usuarios', r.usuarios], ['Activos 7 d', r.activos7], ['Nuevos 7 d', r.nuevos7], ['Pro', r.pro], ['En prueba', r.prueba], ['Pagos por revisar', r.pagos_pendientes], ['Ingresos del mes', '$' + Number(r.ingresos_mes).toLocaleString('es-CL')], ['Socios', r.socios]].map((x) => '<div class="card"><b>' + x[1] + '</b><span>' + x[0] + '</span></div>').join('') + '</div>' +
        '<div id="rSrv"><p class="sub">Revisando servidores…</p></div>';
    } catch (e) { el('resumen').innerHTML = '<p class="err">' + esc(e.message) + '</p>'; }
    { const b = buscador(), t = el('resumen').querySelector('.titulo-v'); if (b) { if (t) t.after(b); else el('resumen').prepend(b); } }
    // Súper panel: lo que espera en las 7 apps (pagos, verificaciones y versiones por liberar), con un toque a cada sección.
    el('resumen').insertAdjacentHTML('beforeend', '<div class="card" id="r6"><h2>Las 7 apps</h2><p class="sub">Revisando…</p></div>');
    // G38 · 💰 Dinero (solo admin): ingresos por app/módulo, por vencer y morosos → WhatsApp de cobro.
    if (SUPER && window.DineroCM) { el('resumen').insertAdjacentHTML('beforeend', '<div class="card" id="rDin"><h2>💰 Dinero</h2><p class="sub">Revisando…</p></div>'); window.DineroCM.montar($('rDin')).catch((x) => { if ($('rDin')) $('rDin').innerHTML = '<h2>💰 Dinero</h2><p class="sub warn">' + esc(x.message) + '</p>'; }); }
    (async () => {
      const M = window.MisApps; await M.preparar();
      const con = M.APPS.filter((a) => (M.estado[a.id] || {}).conectado);
      // Servidores en carrusel (núcleo): el del Centro de Mando y el de cada app conectada.
      if ($('rSrv') && window.CFX_SERVIDORES) window.CFX_SERVIDORES.montar($('rSrv'), [{ nombre: 'Centro de Mando', cargar: () => rpc('cfx_servidor') }]
        .concat(con.filter((a) => a.id !== 'cm').map((a) => ({ nombre: a.nombre.split(' ·')[0], cargar: () => M.rpcDe(M.cliente(a), 'cfx_servidor') }))));
      let pagos = 0, verif = 0, msjs = 0, fallas = 0; const lib = [];
      await Promise.all(con.map(async (a) => {
        const c = M.cliente(a);
        try { pagos += (await M.rpcDe(c, 'cfx_pagos_lista', { p_estado: 'pendiente' })).length; } catch (x) { /* base sin actualizar */ }
        try { verif += (await M.rpcDe(c, 'cfx_verif_lista', { p_estado: 'pendiente' })).length; } catch (x) { /* nada */ }
        try { msjs += (await M.rpcDe(c, 'cfx_chat_bandeja')).reduce((n, x) => n + (+x.sin_leer || 0), 0); } catch (x) { /* nada */ }
        try { fallas += (await M.rpcDe(c, 'cfx_fallas_lista', { p_estado: 'nuevo' })).length; } catch (x) { /* base sin G55 aún */ }
        const e = M.estado[a.id]; if (e.pub && e.lib && App.versionMenor(e.lib, e.pub)) lib.push(a.nombre.split(' ·')[0]);
      }));
      const r6 = $('r6'); if (!r6) return;
      // Carrusel: tarjetas compactas que se deslizan (número arriba, texto abajo).
      r6.innerHTML = '<h2>Las 7 apps</h2><div class="car-apps">' +
        [['Pagos por revisar', pagos, 'pagos'], ['Mensajes sin leer', msjs, 'mensajes'], ['🐞 Fallas nuevas', fallas, 'mensajes'], ['Verificaciones', verif, 'control'], ['Por liberar', lib.length, 'apps'], ['Conectadas', con.length + '/' + M.APPS.length, 'apps']]
          .map((x) => '<button type="button" class="car-it' + (+String(x[1]).split('/')[0] && x[2] !== 'apps' ? ' hay' : '') + '" data-ir="' + x[2] + '"><b>' + x[1] + '</b><span>' + x[0] + '</span></button>').join('') + '</div>' +
        (lib.length ? '<p class="sub">Listas para liberar: ' + esc(lib.join(', ')) + '</p>' : '') +
        (con.length < M.APPS.length ? '<p class="sub">Conecta las demás en Apps para verlas aquí.</p>' : '');
      r6.onclick = (ev) => { const b = ev.target.closest('[data-ir]'); if (b) show(b.dataset.ir); };
    })();
    empresas();
    // Aviso cuando hay una versión nueva publicada que falta instalar o liberar.
    try {
      const e = await estadoVersion();
      if (e.pendiente) el('resumen').insertAdjacentHTML('afterbegin', '<button type="button" class="aviso-ver" id="bVer">🚀 Hay una versión nueva lista (v' + esc(e.pub.version) + ').<br><span class="sub">Pruébala en tu teléfono y libérala para todos.</span></button>');
      if ($('bVer')) $('bVer').onclick = () => irAjuste('version');
    } catch (x) { /* sin internet */ }
  }

  /* ---------- Empresas: una tarjeta por app con lo importante; al tocarla, el detalle con gráficos ---------- */
  async function empresas() {
    el('resumen').insertAdjacentHTML('beforeend', '<div id="rEmp"><h2>Empresas</h2><p class="sub">🧹 Limpiar abre la app como recién instalada para probarla. Lo demás está en Apps.</p><div class="emp-l"><p class="sub">Revisando…</p></div></div>');
    const M = window.MisApps;
    await M.preparar();
    const z = $('rEmp') && $('rEmp').querySelector('.emp-l'); if (!z) return;
    const L = M.APPS;
    z.innerHTML = L.map((a) => { const e = M.estado[a.id] || {};
      return '<div class="card emp" data-emp="' + a.id + '" role="button" tabindex="0"><div class="fila"><span class="app-ico">' + App.ico(a.ico, 22) + '</span><h3 class="grow" style="margin:0">' + esc(a.nombre.split(' ·')[0]) + '</h3>' +
        // G26/G42g · 🧹 Limpiar: la app publicada abre como recién instalada (sin caché, sin sesión, versión nueva). Es lo único aquí; Ver app, Panel y Respaldo están en Apps. El CM no (limpiarlo cerraría tu sesión aquí).
        (a.propia ? '' : '<a class="btn small" href="' + esc(M.urlLimpia(a)) + '" target="_blank" rel="noopener" data-ver data-limpia title="Borra caché y sesión de la app y la abre como recién instalada">🧹 Limpiar</a>') + '</div>' +
        (e.conectado && e.resumen ? M.kpis(e.resumen, 4) : '<p class="sub">' + (e.conectado ? 'Sin datos todavía.' : 'Conéctala en Apps para ver sus números.') + '</p>') + '</div>'; }).join('');
    z.onclick = (ev) => { if (ev.target.closest('[data-ver]')) return; const c = ev.target.closest('[data-emp]'); if (c) detalleEmpresa(L.find((a) => a.id === c.dataset.emp)); };
    z.onkeydown = (ev) => { if (ev.key === 'Enter') { const c = ev.target.closest('[data-emp]'); if (c) c.click(); } };
  }
  // Barras por mes (una sola serie por gráfico: sin leyenda, el título la nombra). Valor al pasar el dedo; el último mes rotulado.
  function barras(datos, k, plata) {
    const W = 300, H = 120, n = datos.length, max = Math.max(1, ...datos.map((d) => +d[k] || 0)), bw = Math.min(28, (W - 8) / n - 8);
    const fmt = (v) => (plata ? '$' : '') + Math.round(v).toLocaleString('es-CL');
    const mes = (m) => ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'][+m.slice(5, 7) - 1];
    return '<svg viewBox="0 0 ' + W + ' ' + (H + 34) + '" class="emp-g" role="img" aria-label="' + esc(datos.map((d) => mes(d.mes) + ' ' + fmt(d[k] || 0)).join(', ')) + '">' +
      '<line x1="0" x2="' + W + '" y1="' + (H + 10) + '" y2="' + (H + 10) + '" stroke="var(--line)" stroke-width="1"/>' +
      datos.map((d, i) => { const v = +d[k] || 0, h = Math.max(v ? 3 : 0, v / max * H), x = 4 + i * ((W - 8) / n) + ((W - 8) / n - bw) / 2, y = H + 10 - h, ult = i === n - 1;
        return '<g><title>' + mes(d.mes) + ': ' + fmt(v) + '</title><rect x="' + (x - 4) + '" y="0" width="' + (bw + 8) + '" height="' + (H + 30) + '" fill="transparent"/>' +
          (h ? '<path d="M' + x + ',' + (H + 10) + 'V' + (y + Math.min(4, h)) + 'q0,-' + Math.min(4, h) + ' ' + Math.min(4, h) + ',-' + Math.min(4, h) + 'H' + (x + bw - Math.min(4, h)) + 'q' + Math.min(4, h) + ',0 ' + Math.min(4, h) + ',' + Math.min(4, h) + 'V' + (H + 10) + 'z" fill="var(--brand)" opacity="' + (ult ? 1 : 0.55) + '"/>' : '') +
          (ult ? '<text x="' + (x + bw / 2) + '" y="' + Math.max(10, y - 5) + '" text-anchor="middle" font-size="11" font-weight="700" fill="var(--text)">' + fmt(v) + '</text>' : '') +
          '<text x="' + (x + bw / 2) + '" y="' + (H + 26) + '" text-anchor="middle" font-size="10.5" fill="var(--muted)">' + mes(d.mes) + '</text></g>'; }).join('') + '</svg>';
  }
  async function detalleEmpresa(a) {
    const M = window.MisApps, e = M.estado[a.id] || {};
    const d = modal('<div class="fila" style="align-items:center"><span class="app-ico">' + App.ico(a.ico, 22) + '</span><h2 class="grow" style="margin:0">' + esc(a.nombre.split(' ·')[0]) + '</h2><button type="button" class="small ghost" data-cerrar aria-label="Cerrar">✕</button></div>' +
      '<div id="empD"><p class="sub">Cargando…</p></div>' + (a.propia ? '<p class="sub">Ver app, Respaldo y limpieza: en Apps.</p>'
        : '<div class="btns"><a class="btn" href="' + esc(M.urlLimpia(a)) + '" target="_blank" rel="noopener" data-limpia>🧹 Limpiar</a></div><p class="sub">Ver app y Respaldo: en Apps · 🧭 Panel: en Control.</p>'));
    const z = d.querySelector('#empD');
    if (!e.conectado) { z.innerHTML = '<p class="sub">Conéctala en Apps para ver su detalle.</p>'; return; }
    let s = null; try { s = await M.rpcDe(M.cliente(a), 'cfx_series', { p_meses: 6 }); } catch (x) { /* base aún sin actualizar */ }
    // Base sin cfx_series todavía: los ingresos se calculan con los pagos aprobados (las cuentas nuevas llegan con la próxima base).
    if (!s) try {
      const pg = await M.rpcDe(M.cliente(a), 'cfx_pagos_lista', { p_estado: 'aprobado' }), h = new Date();
      s = Array.from({ length: 6 }, (_, i) => { const f = new Date(h.getFullYear(), h.getMonth() - 5 + i, 1); return { mes: f.getFullYear() + '-' + String(f.getMonth() + 1).padStart(2, '0'), cuentas: null, pagos: 0, ingresos: 0 }; });
      pg.forEach((g) => { const x = s.find((m) => String(g.creado).slice(0, 7) === m.mes); if (x) { x.pagos++; x.ingresos += +g.monto || 0; } });
    } catch (x) { s = null; }
    const cambio = (k) => { if (!s || s.length < 2) return ''; const a1 = +s[s.length - 1][k] || 0, a0 = +s[s.length - 2][k] || 0; if (!a0 && !a1) return '';
      const p = a0 ? Math.round((a1 - a0) / a0 * 100) : 100; return ' <span class="pill ' + (p >= 0 ? 'ok' : 'bad') + '">' + (p >= 0 ? '▲ ' : '▼ ') + Math.abs(p) + '% vs mes anterior</span>'; };
    z.innerHTML = M.kpis(e.resumen, 12) +
      (s && s.length ? (s[0].cuentas == null ? '' : '<h3 style="margin:14px 0 4px">Cuentas nuevas por mes' + cambio('cuentas') + '</h3>' + barras(s, 'cuentas')) +
        '<h3 style="margin:14px 0 4px">Ingresos por mes' + cambio('ingresos') + '</h3>' + barras(s, 'ingresos', true) +
        '<details style="margin-top:10px"><summary class="sub">Ver tabla</summary><table class="tabla" style="width:100%;font-size:13px"><tr><th>Mes</th><th>Cuentas</th><th>Pagos</th><th>Ingresos</th></tr>' +
        s.map((x) => '<tr><td>' + esc(x.mes) + '</td><td>' + (x.cuentas == null ? '—' : x.cuentas) + '</td><td>' + x.pagos + '</td><td>$' + Number(x.ingresos).toLocaleString('es-CL') + '</td></tr>').join('') + '</table></details>'
        : '<p class="sub">Los gráficos aparecen cuando la base de esta app se actualice (máximo 10 minutos).</p>');
  }

  /* ---------- Versiones: asistente de actualización en 4 pasos ----------
     1) base de datos, 2) función "servidor", 3) probar en tu teléfono, 4) liberar para todos.
     Nadie recibe cambios hasta el paso 4, y no se puede liberar si la base de datos o la función quedaron atrás. */
  const PROYECTO = new URL(BT_CONFIG.SUPABASE_URL).hostname.split('.')[0];
  async function estadoVersion() {
    const j = await (await fetch(App.ROOT + 'version.json?t=' + Date.now(), { cache: 'no-store' })).json();
    const pub = { version: String(j.version || ''), bd: String(j.bd || ''), funcion: String(j.funcion || ''), notas: String(j.notas || '') };
    pub_ = pub;
    const [bd, fn] = await Promise.all([rpc('db_version').catch(() => ''),
      App.sb.functions.invoke('servidor', { body: { accion: 'ping' } }).then((r) => (r.data && r.data.version ? String(r.data.version) : '')).catch(() => '')]);
    pub2 = await App.cargarPublica();
    const lib = (pub2.config || {}).version_liberada || '';
    const okBd = !!bd && !App.versionMenor(bd, pub.bd), okFn = !pub.funcion || (!!fn && !App.versionMenor(fn, pub.funcion));
    const okCel = !App.versionMenor(BT_CONFIG.VERSION, pub.version), liberada = !!lib && !App.versionMenor(lib, pub.version);
    return { pub, bd, fn, lib, okBd, okFn, okCel, liberada, pendiente: !liberada || !okBd };
  }
  let pub_ = null, pub2 = null;
  async function versiones(v) {
    v.innerHTML = '<div class="titulo-v"><h2>Actualizar la app</h2></div><p class="sub">Revisando…</p>';
    let e;
    try { e = await estadoVersion(); } catch (x) { v.innerHTML = '<p class="err">No se pudo leer la versión publicada. Revisa tu internet.</p>'; return; }
    const paso = (n, ok, tit, cuerpo) => '<div class="paso-act ' + (ok === true ? 'ok' : ok === false ? 'pend' : '') + '"><b>' + (ok === true ? '✓' : n) + '</b><div class="grow"><h3>' + tit + '</h3>' + (cuerpo || '') + '</div></div>';
    const k = (t, val, cls) => '<div class="card"><b class="' + (cls || '') + '">' + esc(val) + '</b><span>' + t + '</span></div>';
    const bloqueo = !e.okBd || !e.okFn;
    v.innerHTML = '<div class="titulo-v"><h2>Actualizar la app</h2></div>' +
      '<div class="stats">' + k('Publicada en GitHub', 'v' + e.pub.version) + k('Liberada para todos', e.lib ? 'v' + e.lib : '—', e.liberada ? 'ok' : 'warn') + k('Tu teléfono', 'v' + BT_CONFIG.VERSION, e.okCel ? 'ok' : 'warn') + k('Base de datos', e.bd ? 'v' + e.bd : '—', e.okBd ? 'ok' : 'bad') + '</div>' +
      '<div class="card">' +
      (e.liberada && !bloqueo ? '<p class="pill ok">✅ Todo al día. Cuando se publique una versión nueva, aquí verás los pasos.</p>' : '') +
      // La base se actualiza sola (cada 10 min, desde GitHub): aquí solo se ve su estado.
      paso(1, e.okBd, 'Base de datos' + (e.okBd ? ' al día (v' + esc(e.bd) + ')' : ': actualizándose sola a la v' + esc(e.pub.bd)),
        e.okBd ? '' : '<p class="sub">Se actualiza sola en máximo 10 minutos, sin borrar datos. Toca "Revisar de nuevo" en un rato.</p><div class="btns-s"><button type="button" class="small ghost" data-a="otra">🔄 Revisar de nuevo</button></div>') +
      (e.okFn ? '' : paso(2, e.pub.funcion ? e.okFn : null, 'Función "servidor"' + (e.okFn ? ' al día' + (e.fn ? ' (v' + esc(e.fn) + ')' : '') : e.fn ? ': tienes v' + esc(e.fn) + ', falta v' + esc(e.pub.funcion) : ': no responde'),
        (e.okFn ? '' : '<p class="sub">Copia el código y en Supabase → Edge Functions → servidor → Code: borra todo, pega y toca Deploy. Si no existe, créala con el nombre "servidor".</p>') +
        '<div class="btns-s"><button type="button" class="small' + (e.okFn ? ' ghost' : '') + '" data-a="fn">📋 Copiar código</button><a class="btn small ghost" target="_blank" rel="noopener" href="https://supabase.com/dashboard/project/' + PROYECTO + '/functions">↗ Abrir Edge Functions</a><button type="button" class="small ghost" data-a="otra">🩺 Probar de nuevo</button></div>')) +
      paso(3, e.okCel, e.okCel ? 'Tu teléfono ya tiene la v' + esc(BT_CONFIG.VERSION) : 'Pruébala en tu teléfono',
        '<p class="sub">Solo tu teléfono cambia. Revisa que todo funcione antes de liberarla.</p>' + (e.okCel ? '' : '<button type="button" class="small" data-a="cel">⬇️ Actualizar mi teléfono a la v' + esc(e.pub.version) + '</button>')) +
      paso(4, e.liberada, 'Liberar para todos',
        '<p class="sub">' + (bloqueo ? '🔒 Espera que la base termine de actualizarse: si liberas antes, la app de tus usuarios fallaría.' : 'Al liberar, la app de cada usuario se actualiza sola. Nadie recibe cambios hasta que tú lo apruebas.') + '</p>' +
        (SUPER ? '<button type="button" class="block" data-a="lib"' + (e.liberada || bloqueo ? ' disabled' : '') + '>' + (e.liberada ? '✓ La v' + esc(e.pub.version) + ' ya está liberada' : '🚀 Liberar v' + esc(e.pub.version) + ' para todos') + '</button>' : '<p class="sub">Solo el súper administrador puede liberar.</p>')) +
      '</div><div class="card"><button type="button" class="ghost" data-a="rep">🛠️ Reparar la app en este teléfono</button><p class="sub">Vuelve a descargar la app. No borra datos.</p></div>';
    v.onclick = async (ev) => {
      const b = ev.target.closest('[data-a]'); if (!b) return;
      const a = b.dataset.a;
      if (a === 'fn') copiarArchivo('supabase/functions/servidor/corto.ts', /^import /m, 'Código copiado. Pégalo en Edge Functions → servidor → Deploy');
      else if (a === 'otra') versiones(v);
      else if (a === 'cel') { b.disabled = true; b.textContent = 'Actualizando…'; App.actualizar(); }
      else if (a === 'rep') { if (await confirmar('Se vuelve a descargar la app en este teléfono. No se borra ningún dato.', 'Reparar')) App.repararApp(); }
      else if (a === 'lib') {
        if (!(await confirmar('¿Liberar la v' + e.pub.version + '? A todos les aparecerá "Hay una versión nueva" con el botón Actualizar.', 'Liberar'))) return;
        try { await rpc('admin_config_guardar', { p_clave: 'version_liberada', p_valor: e.pub.version, p_motivo: 'Liberar v' + e.pub.version }); toast('v' + e.pub.version + ' liberada para todos');
          rpc('cfx_avisar_version', { p_version: e.pub.version, p_notas: e.pub.notas || '', p_app: 'Centro de Mando' }).catch(() => {}); if (!e.okCel) App.actualizar(); else versiones(v); } catch (x) { err(x); }
      }
    };
  }
  async function copiarArchivo(ruta, prueba, aviso) {
    try {
      const t = await (await fetch(App.ROOT + ruta + '?t=' + Date.now(), { cache: 'no-store' })).text();
      if (!prueba.test(t)) throw new Error('No se pudo leer ' + ruta.split('/').pop());
      const limpio = t.split('\n').filter((x) => !x.startsWith('--') && !x.startsWith('//')).join('\n').trim();
      try { await navigator.clipboard.writeText(limpio); } catch (x) { const ta = document.createElement('textarea'); ta.value = limpio; document.body.appendChild(ta); ta.select(); document.execCommand('copy'); ta.remove(); }
      toast(aviso);
    } catch (x) { toast('No se pudo copiar: ' + x.message); }
  }

  async function usuarios(q) {
    const cont = el('usuarios');
    if (!cont.dataset.ok) { cont.dataset.ok = 1; cont.innerHTML = '<div class="titulo-v"><h2>Usuarios</h2><button class="small" id="uN" type="button">+ Cuenta</button></div><div id="uF"></div><div id="uL"></div>';
      // G196 CM #4 🔎: el mismo buscador con filtros del núcleo (CFX_FILTRO): el texto busca en la base; rol, plan, estado, fecha y orden filtran lo que llegó.
      if (window.CFX_FILTRO) {
        cont.q = q || '';
        cont.fx = CFX_FILTRO.montar($('uF'), { en: $('uL'), items: '.card', buscar: 'Buscar por nombre o correo', clave: 'cm-usuarios', fecha: true, orden: true,
          grupos: [{ k: 'rol', t: 'Rol' }, { k: 'plan', t: 'Plan', op: [['pro', 'Pro'], ['gratis', 'Gratis']] }, { k: 'estado', t: 'Estado', op: [['activo', 'Activa'], ['suspendido', 'Suspendida']] }],
          alCambiar: (e) => { if ((e.q || '') === cont.q) return; cont.q = e.q || ''; clearTimeout(cont.t); cont.t = setTimeout(() => usuarios(cont.q), 300); } });
        const i = $('uF').querySelector('.cfx-fx-q'); if (i) { i.id = 'uQ'; q = cont.q = i.value; }
      } else { $('uF').innerHTML = '<input id="uQ" type="search" placeholder="Buscar por nombre o correo" style="margin-bottom:14px">'; $('uQ').oninput = () => { clearTimeout(cont.t); cont.t = setTimeout(() => usuarios($('uQ').value), 300); }; } $('uN').onclick = nueva; }
    try {
      const L = await rpc('admin_usuarios', { p_buscar: q || '' });
      const pro = (u) => !!(u.premium_hasta && new Date(u.premium_hasta) > new Date());
      $('uL').innerHTML = L.map((u) => '<div class="card" data-cfx-rol="' + esc(u.rol) + '" data-cfx-plan="' + (pro(u) ? 'pro' : 'gratis') + '" data-cfx-estado="' + (u.suspendido ? 'suspendido' : 'activo') + '" data-cfx-fecha="' + esc(u.created_at || '') + '" data-cfx-nombre="' + esc(u.nombre || u.email) + '" data-cfx-buscar="' + esc(u.email) + '"><div class="fila"><span class="tit">' + esc(u.nombre || u.email) + '</span><span class="pill ' + (u.rol === 'admin' ? 'dark' : u.rol === 'socio' ? 'info' : '') + '">' + u.rol + '</span>' + (u.suspendido ? '<span class="pill bad">suspendido</span>' : '') + '</div>' +
        '<p class="sub">' + esc(u.email) + ' · ' + u.registros + ' registros · ' + (u.premium_hasta && new Date(u.premium_hasta) > new Date() ? 'Pro hasta ' + App.fCorta(u.premium_hasta.slice(0, 10)) : 'gratis') + ' · visto ' + (u.visto_at ? App.hace(u.visto_at) : 'nunca') + '</p>' +
        (u.rol === 'admin' || !SUPER ? '' : '<div class="btns-s"><button class="small ghost" data-a="clave" data-id="' + u.id + '" data-n="' + esc(u.email) + '" data-t="' + esc(u.telefono || '') + '">🔑 Clave</button><button class="small ghost" data-a="pro" data-id="' + u.id + '">Días Pro</button><button class="small ghost" data-a="susp" data-id="' + u.id + '" data-s="' + (u.suspendido ? 0 : 1) + '">' + (u.suspendido ? 'Reactivar' : 'Suspender') + '</button><button class="small ghost" data-a="rol" data-id="' + u.id + '" data-n="' + esc(u.email) + '" data-r="' + (u.rol === 'socio' ? 'usuario' : 'socio') + '">' + (u.rol === 'socio' ? 'Pasar a usuario' : '🤝 Pasar a socio') + '</button><button class="small ghost" data-a="del" data-id="' + u.id + '" data-n="' + esc(u.email) + '">Eliminar</button></div>') + '</div>').join('') || '<p class="empty">Sin resultados</p>';
      if (cont.fx) cont.fx.refrescar();
    } catch (e) { $('uL').innerHTML = '<p class="err">' + esc(e.message) + '</p>'; }
  }
  el('usuarios').onclick = async (e) => {
    const b = e.target.closest('[data-a]'); if (!b) return; const id = b.dataset.id;
    try {
      if (b.dataset.a === 'pro') {
        const d = modal('<h2>Días de Pro</h2><p class="sub">Positivo suma, negativo quita, 0 cancela.</p><input id="dp" type="number" value="30"><div class="btns"><button class="ghost" data-cerrar type="button">Cancelar</button><button id="dk" type="button">Siguiente</button></div>');
        d.querySelector('#dk').onclick = async () => { const n = +d.querySelector('#dp').value; d.close(); const m = await motivo('Días de Pro'); if (m === null) return; try { await rpc('admin_premium', { p_id: id, p_dias: n, p_motivo: m }); toast('Listo'); usuarios($('uQ').value); } catch (x) { err(x); } };
      } else if (b.dataset.a === 'susp') { const m = await motivo(b.dataset.s === '1' ? 'Suspender cuenta' : 'Reactivar cuenta'); if (m === null) return; await rpc('admin_suspender', { p_id: id, p_suspender: b.dataset.s === '1', p_motivo: m }); usuarios($('uQ').value); }
      else if (b.dataset.a === 'clave') await restablecer(id, b.dataset.n, b.dataset.t);
      else if (b.dataset.a === 'rol') { // G153: 🤝 Usuario ⇄ Socio (solo súper admin; al entrar va a admin/ o app/)
        const r = b.dataset.r, s = r === 'socio';
        if (!(await confirmar(b.dataset.n + (s ? ' pasa a socio: al entrar verá el panel de administración.' : ' vuelve a usuario: al entrar verá su app, sin el panel.'), s ? 'Pasar a socio' : 'Pasar a usuario'))) return;
        const m = await motivo(s ? 'Pasar a socio' : 'Pasar a usuario'); if (m === null) return;
        await rpc('admin_cambiar_rol', { p_id: id, p_rol: r, p_motivo: m }); toast('Listo'); usuarios($('uQ').value);
      }
      else if (b.dataset.a === 'del') { if (!(await confirmar('Eliminar a ' + b.dataset.n + ' y todos sus datos. No se puede deshacer.', 'Eliminar'))) return; const m = await motivo('Eliminar cuenta'); if (m === null) return; await App.borrarCuenta(id, m); toast('Eliminada'); usuarios($('uQ').value); }
    } catch (x) { err(x); }
  };
  // G90 · + Cuenta: primero la app. Centro de Mando = este formulario; las otras abren el ➕ Crear de su 🧭 panel (mismo flujo: WhatsApp + clave temporal).
  const CREAR = { aplicaciones: ['negocios', '#ngMas', '🏪 Negocio'], barberia: ['barberias', '#bbMas', '✅ Reservaki (dueño)'], billetera: ['negocios', '#ngMas', '👛 Billetera (negocio)'],
    bicitaller: ['talleres', '#taMas', '🚲 Taller (clientes: dentro de cada taller)'] };
  function nueva() {
    const M = window.MisApps;
    const L = M.APPS.filter((a) => a.id === 'cm' || CREAR[a.id]);
    const d = modal('<h2>+ Cuenta</h2><p class="sub">¿En qué app?</p><div class="lista-apps" style="display:grid;gap:8px">' + L.map((a) =>
      '<button type="button" class="ghost" data-nap="' + a.id + '" style="display:flex;gap:10px;align-items:center;text-align:left"><span class="app-ico">' + App.ico(a.ico, 20) + '</span><span class="grow"><b>' + esc(a.nombre.split(' ·')[0]) + '</b><br><span class="sub">' +
      esc(a.id === 'cm' ? '🏪 Negocio' + (SUPER ? ' o 🤝 Socio' : '') : CREAR[a.id][2]) + '</span></span></button>').join('') + '</div>' +
      '<p class="sub">🅿️ Estaciona: cada persona crea su cuenta sola (un solo tipo).</p><div class="btns"><button class="ghost" data-cerrar type="button">Cancelar</button></div>');
    d.onclick = (ev) => {
      const b = ev.target.closest('[data-nap]'); if (!b) return; d.close();
      if (b.dataset.nap === 'cm') return nuevaCM();
      const a = M.APPS.find((x) => x.id === b.dataset.nap), k = CREAR[a.id];
      M.abrirPanel(a, { seccion: k[0], boton: k[1] });  // G193: va a Control → 🧭 Panel
    };
  }
  // G87 C · 🔑 Cuenta creada por el admin: va por WhatsApp (+56 9 validado), clave temporal al azar y la persona crea la suya al entrar.
  function nuevaCM() {
    const d = modal('<h2>Nueva cuenta</h2><label>Tipo<select id="nr"><option value="usuario">🏪 Negocio</option>' + (SUPER ? '<option value="socio">🤝 Socio (demo y ventas)</option>' : '') + '</select></label>' +
      '<label>Nombre<input id="nn" autocomplete="off"></label><label>WhatsApp<input id="nw" type="tel" inputmode="tel" placeholder="+56 9 1234 5678" autocomplete="off"></label><label>Correo<input id="ne" type="email" autocomplete="off"></label>' +
      '<label>Clave temporal<input id="np" autocomplete="off" value="' + App.clave() + '"></label><p class="sub">Al entrar debe crear su propia clave.</p>' +
      '<p class="err" id="nE"></p><div class="btns"><button class="ghost" data-cerrar type="button">Cancelar</button><button id="nk" type="button">Crear</button></div>');
    const E = (t) => { d.querySelector('#nE').textContent = t; };
    d.querySelector('#nk').onclick = async (ev) => {
      const k = { email: d.querySelector('#ne').value.trim().toLowerCase(), nombre: d.querySelector('#nn').value.trim(), rol: d.querySelector('#nr').value, password: d.querySelector('#np').value.trim(), telefono: '' };
      const w = window.CFX_CL.tel(d.querySelector('#nw').value);
      if (!k.nombre) return E('Escribe el nombre');
      if (!w) return E('WhatsApp no válido: +56 9 y 8 números');
      if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(k.email)) return E('Correo no válido');
      if (k.password.length < 8) return E('La clave temporal debe tener al menos 8 caracteres');
      k.telefono = w; ev.target.disabled = true; E('');
      try {
        await App.crearCuenta(k); d.close(); toast('Cuenta creada'); usuarios();
        await rpc('cfx_clave_temporal_marcar', { p_email: k.email }).catch(() => {});
        acceso(App.mensajeAcceso({ nombre: k.nombre, email: k.email, password: k.password }), w);
      } catch (x) { ev.target.disabled = false; E(x.message); }
    };
  }
  // 🔑 Recuperar la clave (solo admin): temporal al azar → por WhatsApp; al entrar crea la suya.
  async function restablecer(id, email, tel) {
    if (!(await confirmar('🔑 ' + email + ': se le pone una clave temporal nueva (la de ahora deja de servir).', 'Crear clave temporal'))) return;
    const k = App.clave();
    const { data, error } = await App.sb.functions.invoke('servidor', { body: { accion: 'restablecer', id, password: k } });
    if (error || !data || !data.ok) return err(new Error((data && data.error) || 'Actualiza la función "servidor" (v3.4) en Supabase'));
    acceso('Hola\nTe dejamos una clave temporal para entrar a ' + 'Centro de Mando' + '.\n\nEntra aquí: ' + location.origin + '/\nCorreo: ' + email + '\nClave temporal: ' + k + '\n\nAl entrar te pedirá crear tu propia clave.', tel, '🔑 Clave temporal lista');
  }

  function acceso(m, tel, titulo) {
    const n = window.CFX_CL.tel(tel), wa = 'https://wa.me/' + (n || '') + '?text=' + encodeURIComponent(m);
    const d = modal('<h2>' + esc(titulo || '✅ Cuenta creada') + '</h2><p class="sub">Envíale este mensaje' + (n ? ' a ' + esc(window.CFX_CL.telVer(n)) : '') + ':</p><textarea rows="8" readonly>' + esc(m) + '</textarea><div class="btns"><button class="ghost" data-cerrar type="button">Cerrar</button><button class="ghost" id="nkC" type="button">📋 Copiar</button><a class="btn" id="nkW" target="_blank" rel="noopener" href="' + esc(wa) + '">💬 Enviar por WhatsApp</a></div>');
    d.querySelector('#nkC').onclick = async () => { try { await navigator.clipboard.writeText(m); } catch (x) { const t = d.querySelector('textarea'); t.select(); document.execCommand('copy'); } toast('Copiado'); };
  }
  // Precios, links y transferencia ya no van aquí: se editan una vez para las 7 apps en Pagos.
  const CFG = [['dias_prueba', 'Días de prueba Pro'], ['soporte_whatsapp', 'WhatsApp de soporte', 1], ['dias_comprobantes', 'Guardar comprobantes (días)'], ['limite_db_mb', 'Límite de base de datos (MB)'], ['auditoria_max', 'Máximo de filas del registro']];
  function ajustes() {
    const A = window.CFX_AYUDA;
    AJ = window.CFX_AJUSTES.montar(el('ajustes'), [
      // G158: igual que el ⚙️ Ajustes de las otras apps: secciones con título y, al final, Cuenta y ayuda (🐞 Reportar una falla también desde el CM).
      { k: 'version', ico: '🔄', t: 'Versión', d: 'Probar y liberar la app', abrir: versiones, grupo: 'Centro de Mando' },
      { k: 'generales', ico: '⚙️', t: 'Ajustes generales', d: 'Prueba Pro, soporte y límites', abrir: generales, grupo: 'Centro de Mando' },
      { k: 'cuenta', ico: '👤', t: 'Mi cuenta', d: 'Foto, nombre y clave', abrir: (z) => window.CFX_PERFIL.montar(z), grupo: 'Configuración' },
      A && A.reparar && { k: 'reparar', ico: '🛠️', t: 'Reparar la app', d: 'Si algo falla o no se actualiza', accion: A.reparar, grupo: 'Configuración' },
      A && A.falla && { k: 'falla', ico: '🐞', t: 'Reportar una falla', d: 'Llega a Mensajes → 🐞 Fallas', accion: A.falla, grupo: 'Cuenta y ayuda' },
      A && A.terminos && { k: 'terminos', ico: '📄', t: 'Términos y condiciones', accion: () => A.terminos(), grupo: 'Cuenta y ayuda' },
      A && A.privacidad && { k: 'privacidad', ico: '🔒', t: 'Política de privacidad', accion: () => A.privacidad(), grupo: 'Cuenta y ayuda' },
      A && A.salir && { k: 'salir', ico: '🚪', t: 'Cerrar sesión', rojo: true, accion: A.salir, grupo: 'Cuenta y ayuda' }
    ], { arriba: '<div class="titulo-v"><h2>Ajustes</h2></div><p class="sub">Precios, textos, cupones y avisos de las 7 apps están en Pagos y Control.</p>' });
  }
  function generales(z) {
    const c = pub.config || {};
    // G158: en bloques con título (igual que los ajustes de las otras apps) y Guardar a lo ancho.
    const campo = (f) => '<label>' + f[1] + '<input data-c="' + f[0] + '" data-t="' + (f[2] ? 's' : 'n') + '"' + (f[2] ? '' : ' inputmode="numeric"') + ' value="' + esc(c[f[0]] === undefined ? '' : c[f[0]]) + '"' + (SUPER ? '' : ' readonly') + '></label>';
    const bloque = (t, d, ks) => '<div class="card"><h3 style="margin:0 0 2px">' + t + '</h3><p class="sub" style="margin:0 0 10px">' + d + '</p>' + CFG.filter((f) => ks.includes(f[0])).map(campo).join('') + '</div>';
    z.innerHTML = bloque('⭐ Clientes', 'Prueba Pro y contacto de soporte', ['dias_prueba', 'soporte_whatsapp']) + bloque('🗄️ Límites', 'Cuánto se guarda en el servidor', ['dias_comprobantes', 'limite_db_mb', 'auditoria_max']) +
      (SUPER ? '<button type="button" id="cg" style="width:100%">Guardar ajustes</button>' : '<p class="sub">👀 Solo para mirar: los cambios los hace el administrador.</p>');
    if ($('cg')) $('cg').onclick = async () => {
      const m = await motivo('Cambiar ajustes'); if (m === null) return;
      try { for (const i of z.querySelectorAll('[data-c]')) { const nv = i.dataset.t === 'n' ? Number(i.value) : i.value; if (JSON.stringify(nv) !== JSON.stringify(c[i.dataset.c]) && !(i.value === '' && c[i.dataset.c] === undefined)) await rpc('admin_config_guardar', { p_clave: i.dataset.c, p_valor: nv, p_motivo: m }); } pub = await App.cargarPublica(); toast('Guardado'); } catch (x) { err(x); }
    };
  }
  function push(z) {
    const k = (pub.config || {}).vapid_publica;
    z.innerHTML = '<div class="card"><p class="muted">' + (k ? 'Claves creadas.' : 'Falta crear las claves.') + '</p>' + (SUPER ? '<button id="kG" type="button" class="' + (k ? 'ghost' : '') + '">' + (k ? 'Crear claves nuevas' : 'Crear claves') + '</button> ' : '') + '<button class="alt" id="kP" type="button">Probar servidor</button><p class="sub" id="kR"></p></div>';
    if ($('kG')) $('kG').onclick = async () => {
      if (k && !(await confirmar('Con claves nuevas todos deberán activar las notificaciones otra vez.', 'Continuar'))) return;
      try {
        const kp = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify']);
        const raw = new Uint8Array(await crypto.subtle.exportKey('raw', kp.publicKey)), jwk = await crypto.subtle.exportKey('jwk', kp.privateKey);
        const b64u = (u) => btoa(String.fromCharCode.apply(null, u)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
        await rpc('admin_push_claves', { p_publica: b64u(raw), p_privada: jwk.d }); pub = await App.cargarPublica(); toast('Claves creadas'); push(z);
      } catch (x) { err(x); }
    };
    $('kP').onclick = async () => { const { data, error } = await App.sb.functions.invoke('servidor', { body: { accion: 'ping' } }); $('kR').textContent = error ? 'No responde: despliega la función "servidor".' : data && data.servicio ? 'Funciona (v' + data.version + ').' : 'Responde, pero sin clave de servicio.'; };
  }

  let filas = [];
  async function registro(z) {
    z.innerHTML = '<p class="sub">Cargando…</p>';
    try {
      filas = await rpc('admin_auditoria', { p_limite: 5000 });
      z.innerHTML = '<div class="card"><p class="sub">' + filas.length + ' filas. Quién cambió o borró algo y por qué. Descárgalo y, si eres administrador, vacíalo para liberar espacio.</p><div class="btns-s"><button type="button" id="rD">Descargar CSV</button>' + (SUPER ? '<button type="button" class="ghost" id="rV">Vaciar lo descargado</button>' : '') + '</div></div>' +
        '<button type="button" class="aviso-ver" id="rApps">🧹 Respaldo y limpieza de las 7 apps<br><span class="sub">En Apps: descarga el Excel de cada una, borra lo que ya no sirve y revisa tablas sobrantes.</span></button>' +
        filas.slice(0, 100).map((f) => '<div class="card"><div class="fila"><span class="tit">' + esc(f.accion) + '</span><span class="sub">' + App.hace(f.created_at) + '</span></div><p class="sub">' + esc(f.quien_email || '') + ' (' + esc(f.rol || '') + ') · ' + esc(f.detalle || '') + (f.motivo ? '<br><b>Motivo:</b> ' + esc(f.motivo) : '') + '</p></div>').join('');
      $('rD').onclick = () => { const c = (s) => '"' + String(s == null ? '' : s).replace(/"/g, '""') + '"'; const csv = 'id,fecha,quien,rol,accion,detalle,motivo\n' + filas.map((f) => [f.id, f.created_at, f.quien_email, f.rol, f.accion, f.detalle, f.motivo].map(c).join(',')).join('\n'); const u = URL.createObjectURL(new Blob(['﻿' + csv], { type: 'text/csv' })); App.descargar(u, 'registro-' + App.hoy() + '.csv'); setTimeout(() => URL.revokeObjectURL(u), 4000); App.pendienteVaciar = true; toast('Descargado'); };
      $('rApps').onclick = () => show('apps');
      if ($('rV')) $('rV').onclick = async () => { if (!filas.length) return; if (!App.pendienteVaciar) return toast('Primero descarga el CSV'); if (!(await confirmar('Se borran ' + filas.length + ' filas del registro (ya descargadas).', 'Vaciar'))) return; try { await rpc('auditoria_vaciar', { p_hasta_id: filas[0].id }); App.pendienteVaciar = false; toast('Registro vaciado'); registro(z); } catch (x) { err(x); } };
    } catch (e) { z.innerHTML = '<p class="err">' + esc(e.message) + '</p>'; }
  }
  // G145 c: 🔔 y 📜 del CM viven en Control (un solo lugar); Control los monta con estas mismas funciones (no se pierde nada).
  window.CM_PUSH = push; window.CM_REGISTRO = registro;
  // Direcciones antiguas: #versiones abre Ajustes → Versión · #registro abre Control → 📜 Registro.
  const viejo = () => { const h = location.hash.slice(1); if (h === 'versiones') { irAjuste('version'); return true; } if (h === 'registro') { try { sessionStorage.setItem('cm-control-secc', 'registro'); } catch (e) { /* nada */ } show('control'); return true; } return false; };
  addEventListener('hashchange', viejo);
  if (!viejo()) show(location.hash.slice(1) || 'resumen');
})();
