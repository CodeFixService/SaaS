/* G38 · 💰 Dinero (CM → Resumen, solo admin): ingresos del mes por app y por Premium/🧩 módulo, pruebas por vencer y morosos
   con 1 toque a WhatsApp para cobrar. Lee núcleo cfx_dinero() de cada app conectada (solo lectura). */
(function (global) {
  'use strict';
  const A = global.App, { esc, modal, toast } = A;
  const $$ = (n) => '$' + Math.round(+n || 0).toLocaleString('es-CL');
  const dia = (f) => { try { return new Date(f).toLocaleDateString('es-CL', { day: '2-digit', month: '2-digit' }); } catch (x) { return ''; } };
  const nombreApp = (a) => a.nombre.split(' ·')[0];
  const prod = (k) => k === 'premium' ? '⭐ Premium' : '🧩 ' + k;
  let D = {}; // id app → cfx_dinero()

  function wa(tel, texto) {
    const n = global.CFX_CL && global.CFX_CL.tel ? global.CFX_CL.tel(tel || '') : '';
    return 'https://wa.me/' + (n || '') + '?text=' + encodeURIComponent(texto);
  }
  function msjCobro(a, x) {
    return 'Hola ' + (x.nombre || '') + ' 👋\nTu ' + (x.producto ? 'módulo ' + x.producto : 'Premium') + ' de ' + nombreApp(a) + ' venció el ' + dia(x.vencio) +
      '.\nPara seguir usándolo, renueva aquí: ' + a.web + '\n(Premium → Pagar). Si ya pagaste, avísame y lo reviso al tiro 🙌';
  }
  function msjVence(a, x) {
    return 'Hola ' + (x.nombre || '') + ' 👋\nTu ' + (x.pago ? 'Premium' : 'prueba Premium') + ' de ' + nombreApp(a) + ' termina el ' + dia(x.hasta) +
      '.\nPara no perder lo avanzado, actívalo aquí: ' + a.web + '\n(Premium → Pagar). ¿Te ayudo con algo?';
  }

  function lista(titulo, filas, vacio) {
    const d = modal('<div class="fila" style="align-items:center"><h2 class="grow" style="margin:0">' + esc(titulo) + '</h2><button type="button" class="small ghost" data-cerrar aria-label="Cerrar">✕</button></div>' +
      (filas.length ? filas.join('') : '<p class="empty">' + esc(vacio) + '</p>'));
    d.addEventListener('click', (ev) => { const b = ev.target.closest('[data-wa]'); if (b && !b.dataset.tel) toast('Sin WhatsApp guardado: elige el contacto en WhatsApp'); });
    return d;
  }
  function fila(a, x, linea, texto, boton) {
    return '<div class="card"><div class="fila"><span class="tit grow">' + esc(x.nombre || x.email || '') + '</span><span class="pill">' + esc(nombreApp(a)) + '</span></div>' +
      '<p class="sub">' + linea + (x.tel ? ' · ' + esc(global.CFX_CL && global.CFX_CL.telVer ? global.CFX_CL.telVer(global.CFX_CL.tel(x.tel) || x.tel) : x.tel) : ' · sin WhatsApp') + '</p>' +
      '<div class="btns-s"><a class="btn small" data-wa data-tel="' + esc(x.tel || '') + '" target="_blank" rel="noopener" href="' + esc(wa(x.tel, texto)) + '">' + boton + '</a></div></div>';
  }
  function morosos(M) {
    const f = [];
    M.APPS.forEach((a) => ((D[a.id] || {}).morosos || []).forEach((x) =>
      f.push(fila(a, x, esc(prod(x.producto || 'premium')) + ' · venció ' + dia(x.vencio) + ' · último pago ' + $$(x.monto), msjCobro(a, x), '💬 Cobrar por WhatsApp'))));
    lista('🔴 Morosos', f, 'Nadie con pago vencido 🎉');
  }
  function vencen(M) {
    const f = [];
    M.APPS.forEach((a) => ((D[a.id] || {}).vencen || []).forEach((x) =>
      f.push(fila(a, x, (x.pago ? '⭐ Renovación' : '🎁 Prueba') + ' · termina ' + dia(x.hasta), msjVence(a, x), '💬 Avisar por WhatsApp'))));
    lista('⏳ Vencen en 7 días', f, 'Nada vence esta semana');
  }
  function detalle(a) {
    const r = D[a.id] || {}, md = r.medios || {};
    const nm = { mp: '⚡ Mercado Pago', link: '🔗 Link', transferencia: '🏦 Transferencia', tarjeta: '💳 Tarjeta' };
    modal('<div class="fila" style="align-items:center"><h2 class="grow" style="margin:0">💰 ' + esc(nombreApp(a)) + '</h2><button type="button" class="small ghost" data-cerrar aria-label="Cerrar">✕</button></div>' +
      '<p class="sub">Este mes ' + $$(r.mes && r.mes.monto) + ' (' + ((r.mes && r.mes.n) || 0) + ' pagos) · mes anterior ' + $$(r.anterior && r.anterior.monto) + ' · ⭐ ' + (r.premium || 0) + ' con Premium' +
      (r.desde ? ' · contando desde ' + dia(r.desde) : '') + '</p>' +
      '<h3 style="margin:12px 0 4px">Por Premium y módulo</h3>' +
      ((r.por || []).length ? '<table class="tabla" style="width:100%;font-size:13px"><tr><th>Qué</th><th>Pagos</th><th>Monto</th></tr>' +
        r.por.map((x) => '<tr><td>' + esc(prod(x.producto)) + '</td><td>' + x.n + '</td><td>' + $$(x.monto) + '</td></tr>').join('') + '</table>' : '<p class="empty">Sin pagos este mes</p>') +
      (Object.keys(md).length ? '<h3 style="margin:12px 0 4px">Por medio</h3><p class="sub">' + Object.keys(md).map((k) => esc(nm[k] || k) + ' ' + $$(md[k])).join(' · ') + '</p>' : ''));
  }

  /* G190 4/6 🧾 F29: lo cobrado por CodeFix en un mes (pagos APROBADOS de las apps, por fecha de aprobación), con neto e IVA
     (precios con IVA incluido: neto = total / 1,19) y cuántos tienen o no N° de boleta SII. 📥 Excel con CFX_RESPALDO. */
  function f29(pagos, mes) {   // mes = 'AAAA-MM'
    const L = (pagos || []).filter((g) => g && g.estado === 'aprobado' && String(g.resuelto || g.creado || '').slice(0, 7) === mes);
    const total = L.reduce((n, g) => n + (Math.round(+g.monto) || 0), 0), neto = Math.round(total / 1.19);
    const con = L.filter((g) => g.boleta).length;
    return { mes, n: L.length, total, neto, iva: total - neto, con, sin: L.length - con, pagos: L };
  }
  const mesDe = (d) => d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0');
  const mesVer = (m) => { try { const [a, b] = m.split('-'); return new Date(+a, +b - 1, 1).toLocaleDateString('es-CL', { month: 'long', year: 'numeric' }); } catch (x) { return m; } };
  let P = null; // pagos aprobados de todas las apps (se cargan al abrir el F29)
  async function pagosTodos(M, con) {
    const out = [];
    await Promise.all(con.map(async (a) => {
      try { (await M.rpcDe(M.cliente(a), 'cfx_pagos_lista', { p_estado: 'aprobado' })).forEach((g) => out.push(Object.assign({}, g, { app: nombreApp(a) }))); } catch (x) { /* app sin pagos nuevos */ }
      if (a.id === 'billetera') try {   // Billetera: conexiones extra (tabla aparte, sin N° de boleta)
        (await M.rpcDe(M.cliente(a), 'admin_pagos')).filter((s) => s.tipo === 'conexiones' && s.estado === 'aprobada').forEach((s) =>
          out.push({ id: s.id, estado: 'aprobado', monto: s.monto, resuelto: s.resuelto || s.creado, creado: s.creado, nombre: s.negocio_nombre, email: '', periodo: 'conexiones', medio: 'transferencia', app: nombreApp(a) }));
      } catch (x) { /* sin conexiones extra */ }
    }));
    return out;
  }
  function f29Html(r) {
    return '<p class="sub" style="margin:4px 0">' + esc(mesVer(r.mes)) + ' · ' + r.n + ' pago(s)</p>' +
      '<table class="tabla" style="width:100%;font-size:13px"><tr><td>Total cobrado (IVA incluido)</td><td><b>' + $$(r.total) + '</b></td></tr>' +
      '<tr><td>Neto (total ÷ 1,19)</td><td>' + $$(r.neto) + '</td></tr><tr><td>IVA (total − neto)</td><td><b>' + $$(r.iva) + '</b></td></tr>' +
      '<tr><td>🧾 Con N° de boleta</td><td>' + r.con + '</td></tr><tr><td>Sin N° de boleta</td><td>' + (r.sin ? '<span class="pill warn">' + r.sin + '</span>' : '0') + '</td></tr></table>' +
      (r.sin ? '<p class="sub warn">Emite la boleta de los que faltan (CM → Pagos → Todos → 📋 Copiar datos) antes de declarar.</p>' : '');
  }
  async function f29Abrir(M, con) {
    const hoy = new Date(), meses = [mesDe(hoy), mesDe(new Date(hoy.getFullYear(), hoy.getMonth() - 1, 1))];
    let mes = meses[1];   // el F29 se declara el mes siguiente: parte mostrando el mes anterior
    const d = modal('<div class="fila" style="align-items:center"><h2 class="grow" style="margin:0">🧾 Resumen para el F29</h2><button type="button" class="small ghost" data-cerrar aria-label="Cerrar">✕</button></div>' +
      '<div class="seg chips">' + meses.map((m) => '<button type="button" class="chip' + (m === mes ? ' on' : '') + '" data-m="' + m + '">' + esc(mesVer(m)) + '</button>').join('') + '</div>' +
      '<div id="f29R"><p class="sub">Revisando las apps…</p></div><div class="btns-s"><button type="button" class="small" data-f29x>📥 Excel</button></div>' +
      '<p class="sub">Pagos aprobados a CodeFix en las apps conectadas (por fecha de aprobación). Se declara en sii.cl → Impuestos mensuales → Declarar IVA (F29).</p>');
    d.addEventListener('click', (ev) => {
      const b = ev.target.closest('[data-m]');
      if (b) { mes = b.dataset.m; d.querySelectorAll('[data-m]').forEach((x) => x.classList.toggle('on', x === b)); return pintar(); }
      if (!ev.target.closest('[data-f29x]')) return;
      if (!P) return toast('Espera: aún revisando las apps');
      if (!global.CFX_RESPALDO) return toast('Falta el módulo de respaldo');
      const r = f29(P, mes), neto = (g) => Math.round((+g.monto || 0) / 1.19);
      try {
        global.CFX_RESPALDO.excel('f29-codefix-' + mes, {
          Resumen: [{ Mes: mes, Pagos: r.n, 'Total (IVA incluido)': r.total, Neto: r.neto, IVA: r.iva, 'Con boleta': r.con, 'Sin boleta': r.sin }],
          Pagos: r.pagos.map((g) => ({ Fecha: String(g.resuelto || g.creado || '').slice(0, 10), App: g.app, Cliente: g.nombre || '', Correo: g.email || '',
            Detalle: g.producto ? 'Módulo ' + g.producto : g.periodo === 'conexiones' ? 'Conexiones extra' : 'Premium ' + (g.periodo || ''),
            Total: Math.round(+g.monto) || 0, Neto: neto(g), IVA: (Math.round(+g.monto) || 0) - neto(g), 'N° boleta': g.boleta || '' }))
        });
        toast('📥 Excel del F29 descargado');
      } catch (x) { toast('⚠️ ' + x.message); }
    });
    const pintar = () => { const z = d.querySelector('#f29R'); if (z && P) z.innerHTML = f29Html(f29(P, mes)); };
    if (!P) P = await pagosTodos(M, con);
    pintar();
  }

  async function montar(z) {
    const M = global.MisApps; await M.preparar();
    const con = M.APPS.filter((a) => (M.estado[a.id] || {}).conectado);
    D = {}; P = null;
    await Promise.all(con.map(async (a) => { try { D[a.id] = await M.rpcDe(M.cliente(a), 'cfx_dinero'); } catch (x) { D[a.id] = { error: x.message }; } }));
    if (!z.isConnected) return;
    const ok = con.filter((a) => D[a.id] && !D[a.id].error);
    const sum = (k) => ok.reduce((n, a) => n + (+((D[a.id][k] || {}).monto) || 0), 0);
    const cuenta = (k) => ok.reduce((n, a) => n + ((D[a.id][k] || []).length), 0);
    const mes = sum('mes'), ant = sum('anterior'), p = ant ? Math.round((mes - ant) / ant * 100) : (mes ? 100 : 0);
    const nMor = cuenta('morosos'), nVen = cuenta('vencen'), faltan = con.length - ok.length;
    z.innerHTML = '<h2>💰 Dinero</h2><p class="sub">Este mes <b>' + $$(mes) + '</b>' + (mes || ant ? ' <span class="pill ' + (p >= 0 ? 'ok' : 'bad') + '">' + (p >= 0 ? '▲ ' : '▼ ') + Math.abs(p) + '% vs mes anterior</span>' : '') + '</p>' +
      '<div class="car-apps">' + ok.map((a) => '<button type="button" class="car-it" data-din="' + a.id + '"><b>' + $$((D[a.id].mes || {}).monto) + '</b><span>' + esc(nombreApp(a)) + '</span></button>').join('') + '</div>' +
      '<div class="btns-s"><button type="button" class="small' + (nMor ? '' : ' ghost') + '" data-mor>🔴 Morosos (' + nMor + ')</button><button type="button" class="small ghost" data-ven>⏳ Vencen en 7 días (' + nVen + ')</button><button type="button" class="small ghost" data-f29>🧾 F29 del mes</button></div>' +
      (faltan ? '<p class="sub">' + faltan + ' app(s) sin 💰 todavía: CM → Apps → ⬆️ Actualizar base.</p>' : '');
    z.onclick = (ev) => {
      const b = ev.target.closest('[data-din],[data-mor],[data-ven],[data-f29]'); if (!b) return;
      if ('f29' in b.dataset) return f29Abrir(M, con);
      if (b.dataset.din) detalle(M.APPS.find((a) => a.id === b.dataset.din)); else if ('mor' in b.dataset) morosos(M); else vencen(M);
    };
  }
  global.DineroCM = { montar, f29 };
})(window);
