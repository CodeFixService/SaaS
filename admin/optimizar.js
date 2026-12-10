/* Centro de Mando · ⚡ Optimizar (G200): liberar espacio en las apps desde un solo lugar (CM → Control → ⚡ Optimizar).
   Núcleo SQL optimizar.sql: cfx_opt_ver (mira, no borra) → ventana con lo que se va a borrar → cfx_opt_hacer (borra) → registro chiquito.
   🛡️ El administrador y los socios son inmunes (lo asegura el servidor). Todas las apps a la vez o una sola; cuentas y "vaciar" solo de a una app.
   Usa las conexiones de Apps (MisApps). */
(function (global) {
  'use strict';
  const A = global.App, { esc, toast, modal } = A;
  const M = () => global.MisApps;
  const conectada = (a) => !!(M().estado[a.id] || {}).conectado;
  const nf = (x) => /Could not find|does not exist|PGRST202/i.test(x.message) ? 'Su base aún no tiene ⚡ Optimizar: se actualiza sola en máx. 10 minutos.' : x.message;
  const corto = (a) => a.nombre.split(' ·')[0];
  const num = (n) => Number(n || 0).toLocaleString('es-CL');
  const peso = (b) => { b = Number(b) || 0; return b < 1024 ? b + ' B' : b < 1048576 ? (b / 1024).toFixed(1) + ' KB' : b < 1073741824 ? (b / 1048576).toFixed(1) + ' MB' : (b / 1073741824).toFixed(2) + ' GB'; };
  const fecha = (t) => t ? new Date(t).toLocaleString('es-CL', { dateStyle: 'short', timeStyle: 'short' }) : '—';
  // Qué se puede optimizar (claves del servidor). dias: lo que se propone por defecto en "¿De cuándo?".
  const QUE = {
    avisos_version: { t: '🔄 Avisos de actualizaciones', d: '"Nueva versión" de la campanita de todas las cuentas.' },
    avisos_comprobantes: { t: '🧾 Avisos de comprobantes', d: 'Comprobante por revisar, aprobado o rechazado.' },
    avisos: { t: '🔔 Todos los avisos', d: 'Toda la campanita (pedidos, pagos, chat, versiones…).' },
    registros: { t: '📜 Registros de actividad', d: 'Registro de cambios, errores, cargas e intentos de clave.' },
    fotos: { t: '🖼️ Compactar fotos viejas', d: 'Quita las fotos guardadas dentro de la base; la orden, venta o reserva queda como registro liviano.', dias: 180 },
    usuario: { t: '👤 Borrar una cuenta', d: 'La cuenta y todo lo suyo.' },
    vaciar: { t: '☢️ Vaciar la app', d: 'Todas las cuentas y sus datos. Queda tu cuenta, la de tus socios y la configuración.' }
  };
  const CUANDO = [[0, 'Todo'], [7, 'Más de 7 días'], [30, 'Más de 30 días'], [90, 'Más de 3 meses'], [180, 'Más de 6 meses'], [365, 'Más de 1 año']];
  let raiz = null, ctx = null;
  const $ = (s) => raiz.querySelector(s);
  const rpcA = (a, fn, args) => M().rpcDe(M().cliente(a), fn, args);

  // Lista de tablas afectadas (plegable): { "public.notificaciones": 12, "⚠️ x": "error" }.
  function tablas(t) {
    const k = Object.keys(t || {}); if (!k.length) return '';
    return '<details><summary class="sub">Ver tablas (' + k.length + ')</summary>' + k.map((n) => '<div class="fila sub" style="gap:8px"><span class="grow" style="overflow-wrap:anywhere">' + esc(n) + '</span><b>' + esc(typeof t[n] === 'number' ? num(t[n]) : t[n]) + '</b></div>').join('') + '</details>';
  }
  // Fotos de Storage de las cuentas borradas (mismo camino que Apps → 🧹 Limpieza, G131 b): solo carpetas sin dueño que nada usa.
  async function fotosSinCuenta(a) {
    try {
      const c = M().cliente(a), lista = (await M().rpcDe(c, 'cfx_fotos_sin_cuenta')) || []; let n = 0;
      for (let i = 0; i < lista.length; i += 100) { const { data, error } = await c.storage.from('vitrina').remove(lista.slice(i, i + 100)); if (error) break; n += (data || []).length; }
      return n;
    } catch (x) { return 0; }
  }

  // ---------- 👀 mirar → ventana → 🗑️ hacer (una o varias apps) ----------
  async function flujo(que, apps, dias, email) {
    const q = QUE[que];
    const espera = modal('<h2>' + esc(q.t) + '</h2><p class="sub">👀 Revisando qué se borraría en ' + apps.length + ' app(s)… (todavía no se borra nada)</p>');
    const vistas = [];
    for (const a of apps) {
      try { vistas.push({ a, v: await rpcA(a, 'cfx_opt_ver', { p_que: que, p_dias: dias, p_email: email || '' }) }); }
      catch (x) { vistas.push({ a, err: nf(x) }); }
    }
    espera.close();
    const conAlgo = vistas.filter((x) => x.v && (+x.v.filas > 0 || +x.v.cuentas > 0));
    const tot = vistas.reduce((s, x) => s + (x.v ? +x.v.filas : 0), 0), totB = vistas.reduce((s, x) => s + (x.v ? +x.v.bytes : 0), 0);
    const grave = que === 'usuario' || que === 'vaciar', palabra = que === 'usuario' ? String(email || '').toLowerCase() : 'VACIAR';
    const d = modal('<div class="fila"><h2 class="grow" style="margin:0">' + esc(q.t) + '</h2><button class="small ghost" data-cerrar type="button">Cerrar</button></div>' +
      '<p class="sub">' + esc(q.d) + (dias ? ' · ' + esc(CUANDO.find((c) => c[0] === dias) ? CUANDO.find((c) => c[0] === dias)[1].toLowerCase() : 'más de ' + dias + ' días') : '') + '</p>' +
      vistas.map((x) => '<div style="padding:8px 0;border-top:1px solid var(--line)"><div class="fila" style="gap:8px"><b class="grow">' + esc(corto(x.a)) + '</b>' +
        (x.err ? '<span class="pill warn">' + esc(x.err) + '</span>' : '<span class="pill' + (+x.v.filas || +x.v.cuentas ? ' warn' : ' ok') + '">' + (+x.v.cuentas ? num(x.v.cuentas) + ' cuenta(s) · ' : '') + num(x.v.filas) + ' filas · ' + peso(x.v.bytes) + '</span>') + '</div>' +
        (x.v && x.v.inmunes ? '<div class="sub">🛡️ ' + x.v.inmunes + ' cuenta(s) inmune(s): no se tocan.</div>' : '') + (x.v ? tablas(x.v.tablas) : '') + '</div>').join('') +
      '<div class="card" style="margin-top:10px"><b>Total: ' + num(tot) + ' filas · ' + peso(totB) + '</b>' +
      (que === 'fotos' ? '<p class="sub">Las filas quedan (fecha, montos, nombres); solo se van las fotos. Va por partes hasta terminar.</p>' : '<p class="sub">No se puede deshacer. Queda una línea en 🗃️ Historial con lo que se borró.</p>') +
      (que === 'vaciar' ? '<p class="sub warn">⚠️ Antes se descarga el respaldo en Excel de esta app.</p>' : '') +
      (grave ? '<label>Para confirmar escribe <b>' + esc(palabra) + '</b><input data-conf autocomplete="off" autocapitalize="off" spellcheck="false"></label>' : '') + '</div>' +
      '<div class="btns"><button class="ghost" data-cerrar type="button">Cancelar</button><button type="button" class="danger" data-si' + (conAlgo.length ? '' : ' disabled') + '>' +
      A.ico('basura', 15) + ' ' + (conAlgo.length ? 'Borrar en ' + conAlgo.length + ' app(s)' : 'Nada que borrar') + '</button></div>');
    const si = d.querySelector('[data-si]'), conf = d.querySelector('[data-conf]');
    if (conf) { si.disabled = true; conf.oninput = () => { si.disabled = !conAlgo.length || (que === 'vaciar' ? conf.value.trim().toUpperCase() !== 'VACIAR' : conf.value.trim().toLowerCase() !== palabra); }; }
    si.onclick = async () => {
      const escrito = conf ? conf.value.trim() : '';
      si.disabled = true; si.textContent = '⏳ Borrando…';
      const res = [];
      for (const { a, v } of conAlgo) {
        try {
          if (que === 'vaciar' && !(await M().respaldar(a))) { res.push(corto(a) + ': sin respaldo no se vacía (no se borró nada)'); continue; }
          let r = await rpcA(a, 'cfx_opt_hacer', { p_que: que, p_dias: dias, p_email: email || '', p_confirmar: escrito, p_lote: 300 }), filas = +r.filas, bytes = +r.bytes, vueltas = 1;
          while (que === 'fotos' && +r.quedan > 0 && +r.filas > 0 && vueltas < 60) {  // por partes, para no pasar el tiempo límite del servidor
            si.textContent = '⏳ ' + corto(a) + ': quedan ' + num(r.quedan) + '…';
            r = await rpcA(a, 'cfx_opt_hacer', { p_que: que, p_dias: dias, p_email: '', p_confirmar: '', p_lote: 300 }); filas += +r.filas; bytes += +r.bytes; vueltas++;
          }
          const fotos = grave ? await fotosSinCuenta(a) : 0;
          res.push(corto(a) + ': ✅ ' + num(filas) + ' filas · ' + peso(bytes) + (grave && v.cuentas ? ' · ' + num(v.cuentas) + ' cuenta(s)' : '') + (fotos ? ' · ' + num(fotos) + ' fotos de Storage' : '') + (+r.quedan > 0 ? ' · quedan ' + num(r.quedan) + ' (vuelve a tocar)' : ''));
        } catch (x) { res.push(corto(a) + ': ❌ ' + nf(x)); }
      }
      d.close();
      modal('<h2>' + esc(q.t) + '</h2>' + res.map((t) => '<p class="sub" style="margin:6px 0">' + esc(t) + '</p>').join('') +
        '<p class="sub">El espacio se reutiliza al tiro; el número total de la base baja de a poco.</p><div class="btns"><button data-cerrar type="button">Listo</button></div>');
      medir(); historial();
    };
  }

  // ---------- 📏 peso de cada app ----------
  async function medir() {
    const el = $('#optPeso'); if (!el) return;
    const apps = M().APPS;
    // Nombre arriba (con % del plan y Conectar) y las cifras en su propia línea: a 320 px nada se parte letra a letra.
    el.innerHTML = apps.map((a) => '<div data-p="' + a.id + '" style="padding:6px 0;border-top:1px solid var(--line)"><div class="fila" style="gap:8px"><b class="grow" style="overflow-wrap:normal">' + esc(corto(a)) + '</b><span data-pct></span>' +
      (conectada(a) ? '' : '<button type="button" class="small ghost" data-con="' + a.id + '">Conectar</button>') + '</div><div class="sub" data-cifras>' + (conectada(a) ? 'Midiendo…' : '🔌 Sin conectar') + '</div></div>').join('');
    await Promise.all(apps.filter(conectada).map(async (a) => {
      const f = el.querySelector('[data-p="' + a.id + '"] [data-cifras]');
      try {
        const p = await rpcA(a, 'cfx_opt_peso');
        f.textContent = '🗄️ ' + peso(p.base) + ' · 🔔 ' + num(p.avisos) + ' avisos · 📜 ' + num(p.registros) + ' registros · 👤 ' + num(p.cuentas) + ' cuentas' + (+p.storage ? ' · 📦 ' + peso(p.storage) : '');
        el.querySelector('[data-p="' + a.id + '"] [data-pct]').innerHTML = '<span class="pill' + (+p.base > 300 * 1048576 ? ' warn' : ' ok') + '" title="Plan gratis: 500 MB">' + Math.round(+p.base * 100 / (500 * 1048576)) + '%</span>';
      } catch (x) { f.textContent = nf(x); }
    }));
  }

  // ---------- 🌙 automático ----------
  async function auto() {
    const el = $('#optAuto'), a = ctx.app();
    let c;
    try { c = await rpcA(a, 'cfx_opt_config_ver'); } catch (x) { el.innerHTML = '<p class="sub warn">' + esc(nf(x)) + '</p>'; return; }
    const campo = (k, t) => '<label>' + t + '<input type="number" min="0" max="3650" inputmode="numeric" data-k="' + k + '" value="' + esc(c[k] == null ? '' : c[k]) + '"></label>';
    el.innerHTML = '<label class="fila" style="gap:8px;align-items:center"><input type="checkbox" data-k="activo" style="width:auto"' + (c.activo ? ' checked' : '') + '> <b class="grow">🌙 Optimizar sola cada día</b></label>' +
      '<label>Hora (Chile)<select data-k="hora">' + Array.from({ length: 24 }, (_, h) => '<option value="' + h + '"' + (+c.hora === h ? ' selected' : '') + '>' + String(h).padStart(2, '0') + ':00</option>').join('') + '</select></label>' +
      campo('avisos_dias', '🔔 Avisos de más de (días)') + campo('registros_dias', '📜 Registros de más de (días)') + campo('fotos_dias', '🖼️ Compactar fotos de más de (días)') +
      '<p class="sub">0 = esa parte no se hace sola. Nunca borra cuentas. Última: ' + fecha(c.ultima) + (c.ultima_filas != null ? ' · ' + num(c.ultima_filas) + ' filas' : '') + '.</p>' +
      '<label class="fila" style="gap:8px;align-items:center"><input type="checkbox" data-todas style="width:auto"> <span class="grow">Guardar igual en todas las apps conectadas</span></label>' +
      '<button type="button" class="block" data-guardar>Guardar</button>';
    el.querySelector('[data-guardar]').onclick = async () => {
      const v = {}; el.querySelectorAll('[data-k]').forEach((i) => { v[i.dataset.k] = i.type === 'checkbox' ? i.checked : Number(i.value) || 0; });
      const apps = el.querySelector('[data-todas]').checked ? M().APPS.filter(conectada) : [a], res = [];
      for (const x of apps) { try { await rpcA(x, 'cfx_opt_config_guardar', { p: v }); res.push(corto(x) + ' ✅'); } catch (e) { res.push(corto(x) + ': ' + nf(e)); } }
      toast('🌙 ' + res.join(' · ')); auto();
    };
  }

  // ---------- 🗃️ historial (el registro chiquito) ----------
  async function historial() {
    const el = $('#optHist'); if (!el) return;
    const a = ctx.app();
    try {
      const h = await rpcA(a, 'cfx_opt_historial_ver', { p_n: 30 });
      el.innerHTML = h.length ? h.map((x) => '<div style="padding:6px 0;border-top:1px solid var(--line)"><div class="fila" style="gap:8px"><span class="grow"><b>' + esc((QUE[x.que.split(':')[0]] || { t: x.que }).t) + '</b>' +
        (x.que.includes(':') ? ' <span class="sub">' + esc(x.que.split(':').slice(1).join(':').trim()) + '</span>' : '') + '</span><span class="pill">' + num(x.filas) + ' · ' + peso(x.bytes) + '</span></div>' +
        '<div class="sub">' + fecha(x.cuando) + ' · ' + esc(x.quien || '') + (x.dias ? ' · más de ' + x.dias + ' días' : '') + '</div>' + tablas(x.detalle) + '</div>').join('')
        : '<p class="sub">Aún no se optimiza nada en ' + esc(corto(a)) + '.</p>';
    } catch (x) { el.innerHTML = '<p class="sub warn">' + esc(nf(x)) + '</p>'; }
  }

  const botones = (pre, claves) => claves.map((k) => '<button type="button" class="ghost" style="text-align:left" data-' + pre + '="' + k + '"><b>' + esc(QUE[k].t) + '</b><span class="sub" style="display:block;font-weight:400">' + esc(QUE[k].d) + '</span></button>').join('');
  const selCuando = (id, def) => '<label>¿De cuándo?<select id="' + id + '">' + CUANDO.map((c) => '<option value="' + c[0] + '"' + (c[0] === def ? ' selected' : '') + '>' + c[1] + '</option>').join('') + '</select></label>';
  const LIGERO = ['avisos_version', 'avisos_comprobantes', 'avisos', 'registros', 'fotos'];

  // ctx = { app: () => app elegida en Control }
  function render(el, c) {
    raiz = el; ctx = c;
    const a = ctx.app(), cm = a.id === 'cm';
    el.innerHTML = '<p class="sub">Libera espacio en la base de cada app. Primero ves qué se borraría y cuánto pesa; después confirmas. 🛡️ Tu cuenta de administrador y las de tus socios nunca se borran.</p>' +
      '<div class="card"><div class="fila"><h2 class="grow" style="margin:0">📏 Peso de cada app</h2><button type="button" class="small ghost" data-medir>↻ Medir</button></div><div id="optPeso"></div>' +
      '<p class="sub">% = cuánto usa del plan gratis de Supabase (500 MB).</p></div>' +
      '<div class="card"><h2>🧹 En todas las apps a la vez</h2><p class="sub">Solo en las apps conectadas (' + M().APPS.filter(conectada).length + ' de ' + M().APPS.length + ').</p>' + selCuando('optCuandoT', 0) +
      '<div class="grid" style="display:grid;gap:8px;margin-top:8px">' + botones('t', LIGERO) + '</div></div>' +
      '<div class="card"><h2>📱 Solo ' + esc(corto(a)) + '</h2><p class="sub">Cambia de app arriba.</p>' + selCuando('optCuandoA', 0) +
      '<div class="grid" style="display:grid;gap:8px;margin-top:8px">' + botones('a', LIGERO) + '</div>' +
      '<h3 style="margin-top:16px">⚠️ Cuentas</h3><label>Correo de la cuenta<input id="optMail" type="email" autocomplete="off" autocapitalize="off" spellcheck="false" placeholder="cliente@correo.cl"></label>' +
      '<div class="grid" style="display:grid;gap:8px;margin-top:8px">' + botones('a', cm ? ['usuario'] : ['usuario', 'vaciar']) + '</div>' +
      (cm ? '<p class="sub">☢️ Vaciar no está en el Centro de Mando (ahí vive tu administración).</p>' : '') + '</div>' +
      '<div class="card"><h2>🌙 Automático · ' + esc(corto(a)) + '</h2><div id="optAuto"><p class="sub">Cargando…</p></div></div>' +
      '<div class="card"><h2>🗃️ Historial · ' + esc(corto(a)) + '</h2><p class="sub">Lo que ya se optimizó: qué, cuándo, quién, cuántas filas y cuánto pesaban.</p><div id="optHist"><p class="sub">Cargando…</p></div></div>';
    el.onclick = (ev) => {
      const b = ev.target.closest('[data-t],[data-a],[data-medir],[data-con]'); if (!b) return;
      if (b.dataset.medir != null) return medir();
      if (b.dataset.con) { const x = M().APPS.find((y) => y.id === b.dataset.con); return M().conectar(x, () => render(raiz, ctx)); }
      const que = b.dataset.t || b.dataset.a, dias = Number($(b.dataset.t ? '#optCuandoT' : '#optCuandoA').value) || 0;
      // Fotos con "Todo" compactaría también lo de hoy: se pide al menos 30 días.
      if (que === 'fotos' && dias < 30) return toast('🖼️ Para las fotos elige al menos "Más de 30 días" (lo de hoy aún se usa).');
      if (que === 'usuario') {
        const email = $('#optMail').value.trim().toLowerCase();
        if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return toast('Escribe el correo de la cuenta');
        return flujo('usuario', [a], 0, email);
      }
      if (que === 'vaciar') return flujo('vaciar', [a], 0);
      const apps = b.dataset.t ? M().APPS.filter(conectada) : [a];
      if (!apps.length) return toast('Conecta al menos una app (📏 Peso → Conectar)');
      flujo(que, apps, dias);
    };
    medir(); auto(); historial();
  }
  global.CMOptimizar = { render, QUE };
})(window);
