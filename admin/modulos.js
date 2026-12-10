/* Centro de Mando · G195 🧩 MÓDULOS COMERCIALES de cada app (vive en Control → 🧩 Módulos; REGLA G193: un solo lugar).
   ModulosCM.render(caja, { rpc, nombre }) · núcleo modulos.sql / modulos_venta.sql / modulos_extras.sql (cfx_modulos_cm y compañía).
   Pestañas: 🧩 Fichas (filtros + ficha de cada módulo) · 💲 Precios (general, Premium, packs, cantidad, retención, referidos…) · 📢 Ofertas ·
   🏷️ Cupones · 🏪 Por negocio (derechos con origen y fecha, regalar/alargar/quitar, historial) · 🎁 Lote · 📊 Métricas · 🔀 Prender venta. */
(function (global) {
  'use strict';
  const A = global.App, { esc, toast, modal, confirmar } = A;
  const $ = (n) => '$' + Math.round(Number(n) || 0).toLocaleString('es-CL');
  const dma = (f) => { if (!f) return ''; if (/^infinity$/i.test(f)) return 'para siempre'; const d = new Date(/^\d{4}-\d{2}-\d{2}$/.test(f) ? f + 'T12:00' : f); return d.toLocaleDateString('es-CL'); };
  const hoy = (n) => new Date(Date.now() - new Date().getTimezoneOffset() * 60000 + (n || 0) * 864e5).toISOString().slice(0, 10);
  const ORIG = { pago: '✅ pago', prueba: '🎁 prueba', regalo: '🎁 regalo', campana: '📢 oferta', cupon: '🏷️ cupón', transicion: '🔀 bienvenida', referido: '🤝 referido' };
  const SEG = [['todos', 'Todos'], ['free', 'Free'], ['premium', 'Premium'], ['nuevos', 'Nuevos'], ['elegidos', 'Elegidos (correos)']];
  const TABS = [['fichas', '🧩 Fichas'], ['precios', '💲 Precios'], ['ofertas', '📢 Ofertas'], ['cupones', '🏷️ Cupones'], ['negocio', '🏪 Por negocio'], ['lote', '🎁 Lote'], ['metricas', '📊 Métricas'], ['venta', '🔀 Venta']];
  let tab = 'fichas', filtro = 'todas';

  function render(el, o) {
    const rpc = o.rpc, nf = o.nf || ((x) => x.message);
    let D = null;
    const items = () => (D.fichas || []).map((f) => ({ id: f.clave, t: f.nombre, cat: 'Módulos' }))
      .concat(Object.entries((D.config || {}).packs || {}).map(([k, p]) => ({ id: k, t: p.nombre, cat: 'Packs' })));
    const nomItem = (k) => (items().find((x) => x.id === k) || {}).t || k;
    const cajon = (cont, sel, titulo) => global.CFX_CAJON ? global.CFX_CAJON.montar(cont, { titulo: titulo || 'Módulos y packs', ico: 'apps', items: items(), multi: true, elegidos: sel || [] })
      : (cont.innerHTML = '<p class="sub">Falta el cajón del núcleo.</p>', { elegidos: () => [] });
    async function cargar() {
      el.innerHTML = '<p class="sub">Cargando…</p>';
      try { D = await rpc('cfx_modulos_cm'); } catch (x) { el.innerHTML = '<p class="sub warn">' + esc(nf(x)) + '</p>'; return; }
      if (!(D.fichas || []).length) { el.innerHTML = '<p class="sub">' + esc(o.nombre || 'Esta app') + ' no tiene módulos (el CM y Cerebro no venden módulos).</p>'; return; }
      pintar();
    }
    function pintar() {
      const cfg = D.config || {};
      el.innerHTML = '<div class="card"><div class="fila" style="gap:8px;align-items:center"><span class="grow"><b>💰 Venta de módulos: ' + (D.on ? '🟢 prendida' : '⚪ apagada') + '</b><br><span class="sub">' +
        (D.on ? 'Cada negocio (Free o Premium) paga los suyos. Premium: −' + (cfg.descuento_premium ?? 20) + '% y sus módulos ⭐ incluidos.' : 'Apagada: todos usan lo prendido, como antes (interruptor de seguridad).') +
        '</span></span>' + (D.on ? '<button type="button" class="small ghost" id="mVOff">Apagar</button>' : '<button type="button" class="small" data-t="venta">🔀 Prender</button>') + '</div>' +
        (D.registro ? '' : '<p class="sub warn">Esta base aún no tiene el registro de módulos: se actualiza sola en máx. 10 minutos.</p>') + '</div>' +
        '<div class="chips" style="margin:6px 0">' + TABS.map(([k, t]) => '<button type="button" class="chip' + (k === tab ? ' on' : '') + '" data-t="' + k + '">' + t + '</button>').join('') + '</div><div id="mCuerpo"></div>';
      const c = el.querySelector('#mCuerpo');
      ({ fichas, precios, ofertas, cupones, negocio, lote, metricas, venta })[tab](c);
    }
    el.onclick = async (ev) => {
      const t = ev.target.closest('[data-t]'); if (t && el.contains(t) && !t.closest('#mCuerpo')) { tab = t.dataset.t; pintar(); return; }
      if (ev.target.id === 'mVOff') {
        if (!(await confirmar('¿Apagar la venta de módulos? Todos vuelven a usar lo prendido gratis (los derechos quedan guardados).', 'Apagar'))) return;
        try { await rpc('cfx_venta_guardar', { p: { activo: false } }); toast('Venta apagada'); cargar(); } catch (x) { toast(nf(x)); }
      }
    };

    // ---------- 🧩 Fichas ----------
    function fichas(c) {
      const F = [['todas', 'Todas'], ['on', 'Prendidas'], ['off', 'Apagadas'], ['premium', '⭐ Premium'], ['gratis', '🎁 Gratis'], ['nuevo', '✨ Nuevas']];
      const ok = (f) => filtro === 'todas' || (filtro === 'on' && f.prendido) || (filtro === 'off' && !f.prendido) || (filtro === 'premium' && f.premium) || (filtro === 'gratis' && f.gratis) || (filtro === 'nuevo' && f.nuevo);
      const L = (D.fichas || []).filter(ok);
      c.innerHTML = '<div class="chips">' + F.map(([k, t]) => '<button type="button" class="chip' + (k === filtro ? ' on' : '') + '" data-f="' + k + '">' + t + '</button>').join('') + '</div>' +
        '<input id="mBus" placeholder="Buscar módulo…" style="margin:6px 0">' +
        (L.length ? L.map((f) => { const or = f.origenes || {}, tot = Object.values(or).reduce((a, b) => a + b, 0);
          return '<div class="card" data-ficha="' + esc(f.clave) + '" data-txt="' + esc((f.nombre + ' ' + f.clave).toLowerCase()) + '" style="cursor:pointer"><div class="fila" style="gap:8px"><span class="grow" style="min-width:0"><b>' + esc(f.nombre) + '</b>' +
            (f.prendido ? '' : ' <span class="pill">apagado</span>') + (f.premium ? ' <span class="pill info">⭐ Premium</span>' : '') + (f.gratis ? ' <span class="pill ok">🎁 gratis</span>' : '') + (f.nuevo ? ' <span class="pill">✨ nuevo</span>' : '') +
            (f.lanzamiento ? ' <span class="pill">🚀</span>' : '') + (f.precio_prox ? ' <span class="pill">📅 ' + $(f.precio_prox) + ' el ' + dma(f.precio_desde) + '</span>' : '') +
            '<br><span class="sub">' + (f.precio ? $(f.lista) + '/mes' : $(f.lista) + '/mes (general)') + ' · ' + tot + ' activo(s)' + (tot ? ': ' + Object.entries(or).map(([k, n]) => (ORIG[k] || k) + ' ' + n).join(' · ') : '') + '</span>' +
            (f.nota ? '<br><span class="sub">🔜 ' + esc(f.nota) + '</span>' : '') + '</span>' +
            // G198 #12: prender/apagar de UN toque (antes: abrir la ficha → casilla → Guardar; quedaba escondido)
            '<button type="button" class="small' + (f.prendido ? ' ghost' : '') + '" data-on="' + esc(f.clave) + '" style="flex:none;align-self:center">' + (f.prendido ? 'Apagar' : '🟢 Prender') + '</button><span>›</span></div></div>'; }).join('') : '<p class="empty">Sin módulos con ese filtro.</p>');
      c.querySelector('#mBus').oninput = (e) => { const q = e.target.value.trim().toLowerCase(); c.querySelectorAll('[data-ficha]').forEach((x) => { x.hidden = q && !x.dataset.txt.includes(q); }); };
      c.onclick = async (ev) => {
        const on = ev.target.closest('[data-on]');
        if (on) {
          const x = D.fichas.find((y) => y.clave === on.dataset.on); if (!x) return;
          if (x.prendido && !(await confirmar('¿Apagar ' + x.nombre + '? Deja de verse y venderse en ' + (o.nombre || 'la app') + '. Los datos y los derechos quedan guardados.', 'Apagar'))) return;
          on.disabled = true;
          try { D = await rpc('cfx_modulo_ficha_guardar', { p_clave: x.clave, p: { prendido: !x.prendido } }); toast((x.prendido ? '⚪ Apagado: ' : '🟢 Prendido: ') + x.nombre); fichas(c); }
          catch (er) { on.disabled = false; toast(nf(er)); }
          return;
        }
        const f = ev.target.closest('[data-f]'); if (f) { filtro = f.dataset.f; fichas(c); return; }
        const k = ev.target.closest('[data-ficha]'); if (k) ficha(D.fichas.find((x) => x.clave === k.dataset.ficha));
      };
    }
    function ficha(f) {
      const la = f.lanzamiento || {}, chk = (id, v, t) => '<label class="fila" style="gap:8px;align-items:center;margin:6px 0"><input type="checkbox" id="' + id + '"' + (v ? ' checked' : '') + ' style="width:auto"><span class="grow">' + t + '</span></label>';
      const d = modal('<h2>' + esc(f.nombre) + '</h2><p class="sub">' + esc(f.detalle) + '</p>' +
        chk('fOn', f.prendido, '<b>Prendido</b> (apagado: no se ve ni se vende; los datos quedan)') +
        '<div class="stats" style="grid-template-columns:repeat(2,minmax(0,1fr))"><label>Precio al mes<input id="fPr" inputmode="numeric" placeholder="' + $(D.config.precio || 990) + ' (general)" value="' + (f.precio || '') + '"></label>' +
        '<label>Días de prueba<input id="fPd" inputmode="numeric" placeholder="' + (D.config.prueba_dias ?? 7) + ' (general)" value="' + (f.prueba_dias ?? '') + '"></label></div>' +
        chk('fPrem', f.premium, '⭐ Incluido en Premium') + chk('fPack', f.en_packs, '📦 Entra en el pack "Completo"') + chk('fRec', f.recomendado, '💡 Recomendado para todos') +
        chk('fGr', f.gratis_todos, '🎁 Gratis para todos') + '<label>…hasta el (vacío = sin fecha)<input id="fGrH" type="date" value="' + (f.gratis_hasta ? new Date(new Date(f.gratis_hasta) - 864e5).toISOString().slice(0, 10) : '') + '"></label>' +
        '<label>Rubros recomendados (separados por coma)<input id="fRub" value="' + esc((f.rubros || []).join(', ')) + '"></label>' +
        '<h3>🚀 Precio de lanzamiento</h3><div class="stats" style="grid-template-columns:repeat(3,minmax(0,1fr))"><label>Precio<input id="fLp" inputmode="numeric" value="' + (la.precio || '') + '"></label>' +
        '<label>Hasta<input id="fLh" type="date" value="' + esc(la.hasta || '') + '"></label><label>N primeros<input id="fLn" inputmode="numeric" value="' + (la.primeros || '') + '"></label></div>' +
        '<h3>📅 Precio programado</h3><p class="sub">Avisa ' + (D.config.aviso_precio_dias || 7) + ' días antes a quien paga a mano. Con 🔁 renovación automática conservan su precio.</p>' +
        '<div class="stats" style="grid-template-columns:repeat(2,minmax(0,1fr))"><label>Precio nuevo<input id="fPp" inputmode="numeric" value="' + (f.precio_prox || '') + '"></label><label>Desde<input id="fPf" type="date" min="' + hoy(1) + '" value="' + esc(f.precio_desde || '') + '"></label></div>' +
        '<p class="err" id="fErr"></p><div class="btns"><button class="ghost" data-cerrar type="button">Cerrar</button><button type="button" id="fOk">💾 Guardar</button></div>');
      const v = (id) => d.querySelector('#' + id).value.trim(), n = (id) => v(id) === '' ? null : Math.round(Number(v(id)));
      d.querySelector('#fOk').onclick = async () => {
        const p = { prendido: d.querySelector('#fOn').checked, precio: n('fPr'), prueba_dias: n('fPd'), premium: d.querySelector('#fPrem').checked, en_packs: d.querySelector('#fPack').checked,
          recomendado: d.querySelector('#fRec').checked, gratis_todos: d.querySelector('#fGr').checked, gratis_hasta: v('fGrH') || null,
          rubros: v('fRub').split(',').map((x) => x.trim()).filter(Boolean),
          lanzamiento: n('fLp') ? { precio: n('fLp'), hasta: v('fLh') || '', primeros: v('fLn') || '' } : null,
          precio_prox: n('fPp'), precio_desde: v('fPf') || null };
        try { D = await rpc('cfx_modulo_ficha_guardar', { p_clave: f.clave, p }); d.close(); toast('💾 ' + f.nombre + ' guardado'); pintar(); }
        catch (x) { d.querySelector('#fErr').textContent = nf(x); }
      };
    }

    // ---------- 💲 Precios ----------
    function precios(c) {
      const g = D.config || {}, packs = g.packs || {}, num = (id, t, val) => '<label>' + t + '<input id="' + id + '" inputmode="numeric" value="' + esc(String(val ?? '')) + '"></label>';
      c.innerHTML = '<div class="card"><h3>General</h3><div class="stats" style="grid-template-columns:repeat(2,minmax(0,1fr))">' +
        num('pP', 'Precio general al mes', g.precio ?? 990) + num('pD', 'Premium paga −%', g.descuento_premium ?? 20) + num('pT', 'Días de prueba', g.prueba_dias ?? 7) + num('pA', 'El anual cobra (meses)', g.anual_meses ?? 10) + '</div>' +
        '<label>🧺 Descuento por cantidad (ej.: 2:10, 3:15 = 2 módulos −10 %, 3 o más −15 %)<input id="pC" value="' + esc((g.cantidad || []).map((x) => x.n + ':' + x.pct).join(', ')) + '"></label>' +
        '<div class="stats" style="grid-template-columns:repeat(2,minmax(0,1fr))">' + num('pR', '💔 Oferta para quedarse (meses, 0 = no)', g.retener_meses ?? 0) + num('pF', '🤝 Referidos: días de regalo (0 = no)', g.referido_dias ?? 30) +
        num('pG', '💳 Días de gracia si falla el cobro', g.gracia_dias ?? 3) + num('pV', '📅 Avisar cambio de precio (días antes)', g.aviso_precio_dias ?? 7) + '</div></div>' +
        '<div class="card"><h3>📦 Packs</h3>' + Object.entries(packs).map(([k, p]) => '<div class="fila" style="gap:8px;align-items:center;margin:6px 0"><span class="grow"><b>' + esc(p.nombre) + '</b><br><span class="sub">' +
          (p.modulos === '*' ? 'Todos (los que entran en packs)' : (p.modulos || []).length + ' módulos') + '</span>' +
          // G198 #6 💎 pagado trae ⭐ Premium gratis los mismos días (de fábrica: el pack con todos)
          '<br><label class="fila" style="gap:6px;align-items:center;margin:2px 0"><input type="checkbox" data-pprem="' + esc(k) + '" style="width:auto"' + ((p.premium ?? p.modulos === '*') ? ' checked' : '') + '><span class="sub">⭐ Trae Premium gratis</span></label></span>' +
          '<input data-pack="' + esc(k) + '" inputmode="numeric" style="width:92px" aria-label="Precio de ' + esc(p.nombre) + '" value="' + esc(String(p.precio || '')) + '"></div>').join('') + '</div>' +
        '<p class="err" id="pErr"></p><div class="btns"><button type="button" id="pOk">💾 Guardar precios</button></div>';
      c.querySelector('#pOk').onclick = async () => {
        const v = (id) => c.querySelector('#' + id).value.trim(), n = (id) => v(id) === '' ? null : Math.round(Number(v(id)));
        const cantidad = v('pC') ? v('pC').split(',').map((x) => x.split(':').map((y) => Math.round(Number(y)))).filter((x) => x.length === 2 && x[0] && x[1]).map(([a, b]) => ({ n: a, pct: b })) : [];
        const pk = JSON.parse(JSON.stringify(packs)); c.querySelectorAll('[data-pack]').forEach((x) => { pk[x.dataset.pack].precio = Math.round(Number(x.value) || 0); });
        c.querySelectorAll('[data-pprem]').forEach((x) => { pk[x.dataset.pprem].premium = x.checked; });
        const p = { precio: n('pP'), descuento_premium: n('pD'), prueba_dias: n('pT'), anual_meses: n('pA'), cantidad, retener_meses: n('pR'), referido_dias: n('pF'), gracia_dias: n('pG'), aviso_precio_dias: n('pV'), packs: pk };
        try { await rpc('cfx_venta_guardar', { p }); toast('💾 Precios guardados'); cargar(); } catch (x) { c.querySelector('#pErr').textContent = nf(x); }
      };
    }

    // ---------- 📢 Ofertas / 🏷️ Cupones (mismo formulario) ----------
    function formulario(c, cupon, x) {
      x = x || {};
      c.innerHTML = '<div class="card"><h3>' + (cupon ? '🏷️ Cupón de módulos' : '📢 Oferta con fecha') + '</h3>' +
        (cupon ? '<label>Código<input id="oCod" maxlength="20" style="text-transform:uppercase" value="' + esc(x.codigo || '') + '"' + (x.codigo ? ' readonly' : '') + '></label>' : '<label>Nombre (lo ve el negocio)<input id="oNom" maxlength="60" value="' + esc(x.nombre || '') + '"></label>') +
        '<div class="stats" style="grid-template-columns:repeat(2,minmax(0,1fr))"><label>Tipo<select id="oTipo"><option value="pct">% de descuento</option><option value="meses"' + (x.tipo === 'meses' ? ' selected' : '') + '>Meses gratis</option></select></label>' +
        '<label>Valor<input id="oVal" inputmode="numeric" value="' + (x.valor || '') + '"></label>' +
        (cupon ? '' : '<label>Desde<input id="oDes" type="date" value="' + esc(x.desde || hoy()) + '"></label>') +
        '<label>' + (cupon ? 'Vence (vacío = no vence)' : 'Hasta') + '<input id="oHas" type="date" min="' + hoy() + '" value="' + esc(x.hasta || (cupon ? '' : hoy(30))) + '"></label>' +
        (cupon ? '<label>Usos máximos (vacío = sin tope)<input id="oUso" inputmode="numeric" value="' + (x.usos_max || '') + '"></label>' : '') + '</div>' +
        '<label>Para<select id="oSeg">' + SEG.map(([k, t]) => '<option value="' + k + '"' + (k === (x.segmento || 'todos') ? ' selected' : '') + '>' + t + '</option>').join('') + '</select></label>' +
        '<label id="oNdL">Nuevos = con menos de (días)<input id="oNd" inputmode="numeric" value="' + (x.nuevos_dias || 30) + '"></label>' +
        '<label id="oEmL">Correos de los negocios elegidos (uno por línea)<textarea id="oEm" rows="3"></textarea></label>' +
        '<p class="sub">Módulos o packs (nada elegido = todos):</p><div id="oIt"></div>' + (cupon ? '<p class="sub">1 vez por negocio.</p>' : '') +
        '<p class="err" id="oErr"></p><div class="btns"><button class="ghost" type="button" id="oVolver">Volver</button><button type="button" id="oOk">💾 Guardar</button></div></div>';
      const cj = cajon(c.querySelector('#oIt'), x.items || []);
      const seg = () => { const s = c.querySelector('#oSeg').value; c.querySelector('#oNdL').hidden = s !== 'nuevos'; c.querySelector('#oEmL').hidden = s !== 'elegidos'; };
      c.querySelector('#oSeg').onchange = seg; seg();
      c.querySelector('#oVolver').onclick = () => (cupon ? cupones : ofertas)(c);
      c.querySelector('#oOk').onclick = async () => {
        const v = (id) => (c.querySelector('#' + id) || {}).value || '';
        const p = { tipo: v('oTipo'), valor: v('oVal').trim(), hasta: v('oHas'), segmento: v('oSeg'), nuevos_dias: v('oNd').trim(), items: cj.elegidos(),
          emails: v('oEm').split(/[\s,;]+/).filter((e) => e.includes('@')) };
        if (cupon) Object.assign(p, { codigo: v('oCod').trim().toUpperCase(), usos_max: v('oUso').trim() }); else Object.assign(p, { id: x.id || '', nombre: v('oNom'), desde: v('oDes') });
        try { D = await rpc(cupon ? 'cfx_modulo_cupon_guardar' : 'cfx_modulo_oferta_guardar', { p }); toast('💾 Guardado'); (cupon ? cupones : ofertas)(c); }
        catch (e) { c.querySelector('#oErr').textContent = nf(e); }
      };
    }
    const quienes = (x) => (SEG.find((s) => s[0] === x.segmento) || [0, x.segmento])[1] + (x.segmento === 'nuevos' ? ' (< ' + (x.nuevos_dias || 30) + ' días)' : x.segmento === 'elegidos' ? ' (' + (x.negocios || []).length + ')' : '');
    const queItems = (x) => (x.items && x.items.length ? x.items.map(nomItem).join(', ') : 'todos los módulos');
    function ofertas(c) {
      const L = D.ofertas || [];
      c.innerHTML = '<p class="sub">−% al precio (se ve tachado en la tienda) o meses gratis (el negocio toca 🎁 Activar gratis). Al terminar la fecha, lo regalado se apaga y se cobra el precio vigente.</p>' +
        (D.campana_on ? '<p class="sub">🎁 Hay una campaña antigua (G74 b) activa: sigue funcionando hasta su fecha.</p>' : '') +
        '<div class="btns"><button type="button" id="oNueva">+ Oferta nueva</button></div>' +
        (L.length ? L.map((x) => '<div class="card"><div class="fila"><span class="grow"><b>' + esc(x.nombre) + '</b> ' + (x.vigente ? '<span class="pill ok">activa</span>' : '<span class="pill">' + (x.activo ? 'programada / terminada' : 'terminada') + '</span>') +
          '<br><span class="sub">' + (x.tipo === 'pct' ? '−' + x.valor + '%' : x.valor + ' mes(es) gratis') + ' · ' + dma(x.desde) + ' → ' + dma(x.hasta) + ' · ' + esc(quienes(x)) + ' · ' + esc(queItems(x)) + '</span></span></div>' +
          '<div class="btns-s"><button type="button" class="small ghost" data-oe="' + x.id + '">Editar</button>' + (x.activo ? '<button type="button" class="small ghost" data-of="' + x.id + '">⏹️ Terminar</button>' : '') + '</div></div>').join('') : '<p class="empty">Sin ofertas.</p>');
      c.onclick = async (ev) => {
        if (ev.target.id === 'oNueva') return formulario(c, false);
        const e = ev.target.closest('[data-oe]'); if (e) return formulario(c, false, L.find((x) => String(x.id) === e.dataset.oe));
        const f = ev.target.closest('[data-of]');
        if (f && await confirmar('¿Terminar esta oferta hoy? Quien ya la activó sigue hasta su fecha.', 'Terminar')) { try { D = await rpc('cfx_modulo_oferta_fin', { p_id: +f.dataset.of }); ofertas(c); } catch (x) { toast(nf(x)); } }
      };
    }
    function cupones(c) {
      const L = D.cupones || [];
      c.innerHTML = '<p class="sub">% de descuento (se pega al pagar) o meses gratis (se activa en 🧩 Módulos → 🏷️ Tengo un cupón). 1 vez por negocio.</p><div class="btns"><button type="button" id="cNuevo">+ Cupón nuevo</button></div>' +
        (L.length ? L.map((x) => '<div class="card"><div class="fila"><span class="grow"><b>' + esc(x.codigo) + '</b> ' + (x.activo ? '' : '<span class="pill">apagado</span>') +
          '<br><span class="sub">' + (x.tipo === 'pct' ? '−' + x.valor + '%' : x.valor + ' mes(es) gratis') + ' · ' + x.usos + (x.usos_max ? '/' + x.usos_max : '') + ' usos' + (x.hasta ? ' · vence ' + dma(x.hasta) : '') +
          ' · ' + esc(quienes(x)) + ' · ' + esc(queItems(x)) + '</span></span></div><div class="btns-s"><button type="button" class="small ghost" data-ce="' + esc(x.codigo) + '">Editar</button>' +
          '<button type="button" class="small ghost" data-cx="' + esc(x.codigo) + '">' + (x.activo ? 'Apagar' : 'Prender') + '</button></div></div>').join('') : '<p class="empty">Sin cupones.</p>');
      c.onclick = async (ev) => {
        if (ev.target.id === 'cNuevo') return formulario(c, true);
        const e = ev.target.closest('[data-ce]'); if (e) return formulario(c, true, L.find((x) => x.codigo === e.dataset.ce));
        const x0 = ev.target.closest('[data-cx]'); if (!x0) return;
        const x = L.find((y) => y.codigo === x0.dataset.cx);
        try { D = await rpc('cfx_modulo_cupon_guardar', { p: Object.assign({}, x, { activo: !x.activo, hasta: x.hasta || '', usos_max: x.usos_max || '', nuevos_dias: x.nuevos_dias || '' }) }); cupones(c); } catch (er) { toast(nf(er)); }
      };
    }

    // ---------- 🏪 Por negocio ----------
    function negocio(c, q) {
      c.innerHTML = '<div class="card"><label>Correo del negocio (o parte)<input id="nB" type="search" value="' + esc(q || '') + '" placeholder="tienda@correo.cl"></label><div class="btns"><button type="button" id="nOk">Buscar</button></div></div><div id="nR"></div>';
      const buscar = async () => {
        const r = c.querySelector('#nR'); r.innerHTML = '<p class="sub">Buscando…</p>';
        let L; try { L = await rpc('cfx_modulo_negocio_admin', { p_buscar: c.querySelector('#nB').value }); } catch (x) { r.innerHTML = '<p class="sub warn">' + esc(nf(x)) + '</p>'; return; }
        r.innerHTML = L.length ? L.map((n) => '<div class="card"><h3 style="margin-top:0">' + esc(n.email) + (n.premium ? ' <span class="pill info">⭐ Premium</span>' : '') + '</h3>' +
          (n.derechos.length ? n.derechos.map((d) => '<div class="fila" style="gap:6px;border-top:1px solid var(--line);padding:6px 0"><span class="grow" style="min-width:0"><b>' + esc(d.nombre) + '</b> ' + (d.vigente ? '' : '<span class="pill">venció</span>') +
            '<br><span class="sub">' + (ORIG[d.origen] || d.origen) + ' · ' + (/^infinity$/i.test(d.hasta) ? 'para siempre' : 'hasta ' + dma(d.hasta)) + (d.renovacion ? ' · 🔁' + (d.congelado ? ' ' + $(d.congelado) : '') : '') + (d.nota ? ' · ' + esc(d.nota) : '') + '</span></span>' +
            '<button type="button" class="small ghost" data-dq="' + esc(n.negocio) + '|' + esc(d.modulo) + '">Quitar</button></div>').join('') : '<p class="sub">Sin módulos.</p>') +
          '<div class="btns-s"><button type="button" class="small" data-dr="' + esc(n.negocio) + '" data-em="' + esc(n.email) + '">🎁 Regalar / alargar</button></div>' +
          '<details><summary>📜 Historial (' + n.historial.length + ')</summary>' + n.historial.map((h) => '<p class="sub">' + dma(h.creado) + ' · ' + esc(nomItem(h.modulo)) + ' · ' + esc(h.accion) + ' ' + (ORIG[h.origen] || h.origen || '') +
            (h.hasta ? ' → ' + dma(h.hasta) : '') + ' · ' + esc(h.quien || '') + (h.motivo ? ' · ' + esc(h.motivo) : '') + '</p>').join('') + '</details></div>').join('') : '<p class="empty">No hay negocios con ese correo.</p>';
      };
      c.querySelector('#nOk').onclick = buscar; c.querySelector('#nB').onkeydown = (e) => { if (e.key === 'Enter') buscar(); };
      if (q) buscar();
      c.onclick = async (ev) => {
        const qb = ev.target.closest('[data-dq]');
        if (qb) {
          const [n, k] = qb.dataset.dq.split('|');
          if (!(await confirmar('¿Quitar ' + nomItem(k) + '? Se apaga al tiro (los datos quedan).', 'Quitar'))) return;
          try { await rpc('cfx_modulo_derecho_admin', { p_negocio: n, p_item: k, p_dias: 0, p_nota: 'quitado en el CM' }); toast('Quitado'); buscar(); } catch (x) { toast(nf(x)); }
          return;
        }
        const rb = ev.target.closest('[data-dr]'); if (!rb) return;
        const d = modal('<h2>🎁 Regalar a ' + esc(rb.dataset.em) + '</h2><div id="rIt"></div><label>Días (vacío = para siempre)<input id="rD" inputmode="numeric" value="30"></label>' +
          '<label>Por qué (queda en el historial)<input id="rN" maxlength="120" placeholder="Ej.: compensación por falla"></label><p class="err" id="rE"></p><div class="btns"><button class="ghost" data-cerrar type="button">Cancelar</button><button type="button" id="rOk">🎁 Regalar</button></div>');
        const cj = cajon(d.querySelector('#rIt'), [], 'Qué regalar');
        d.querySelector('#rOk').onclick = async () => {
          const its = cj.elegidos(), dias = d.querySelector('#rD').value.trim();
          if (!its.length) { d.querySelector('#rE').textContent = 'Elige al menos un módulo o pack'; return; }
          if (!dias && !(await confirmar('¿Regalar PARA SIEMPRE?', 'Sí, para siempre'))) return;
          try { for (const it of its) await rpc('cfx_modulo_derecho_admin', { p_negocio: rb.dataset.dr, p_item: it, p_dias: dias ? Math.round(Number(dias)) : null, p_nota: d.querySelector('#rN').value }); d.close(); toast('🎁 Listo'); buscar(); }
          catch (x) { d.querySelector('#rE').textContent = nf(x); }
        };
      };
    }

    // ---------- 🎁 Lote ----------
    function lote(c) {
      c.innerHTML = '<div class="card"><h3 style="margin-top:0">🎁 Regalar en lote</h3><div id="lIt"></div><label>A quién<select id="lSeg">' + SEG.map(([k, t]) => '<option value="' + k + '">' + t + '</option>').join('') + '</select></label>' +
        '<label id="lNdL" hidden>Nuevos = con menos de (días)<input id="lNd" inputmode="numeric" value="30"></label><label id="lEmL" hidden>Correos (uno por línea)<textarea id="lEm" rows="3"></textarea></label>' +
        '<label>Días (vacío = para siempre)<input id="lD" inputmode="numeric" value="30"></label><label>Por qué (lo ve en el historial)<input id="lN" maxlength="120"></label>' +
        '<p class="err" id="lE"></p><div class="btns"><button type="button" id="lOk">🎁 Regalar</button></div></div>';
      const cj = cajon(c.querySelector('#lIt'), [], 'Qué regalar');
      c.querySelector('#lSeg').onchange = (e) => { c.querySelector('#lNdL').hidden = e.target.value !== 'nuevos'; c.querySelector('#lEmL').hidden = e.target.value !== 'elegidos'; };
      c.querySelector('#lOk').onclick = async () => {
        const seg = c.querySelector('#lSeg').value, dias = c.querySelector('#lD').value.trim();
        const p = { items: cj.elegidos(), segmento: seg === 'elegidos' ? 'todos' : seg, nuevos_dias: c.querySelector('#lNd').value, dias: dias || null, nota: c.querySelector('#lN').value,
          emails: seg === 'elegidos' ? c.querySelector('#lEm').value.split(/[\s,;]+/).filter((e) => e.includes('@')) : [] };
        if (!(await confirmar('¿Regalar ' + (dias ? dias + ' días' : 'PARA SIEMPRE') + ' a ' + (seg === 'elegidos' ? p.emails.length + ' correo(s)' : 'los negocios ' + SEG.find((s) => s[0] === seg)[1].toLowerCase()) + '?', 'Regalar'))) return;
        try { const r = await rpc('cfx_modulos_lote', { p }); toast('🎁 Regalado a ' + r.negocios + ' negocio(s)'); cargar(); } catch (x) { c.querySelector('#lE').textContent = nf(x); }
      };
    }

    // ---------- 📊 Métricas ----------
    async function metricas(c) {
      c.innerHTML = '<p class="sub">Cargando…</p>';
      let M; try { M = await rpc('cfx_modulos_metricas'); } catch (x) { c.innerHTML = '<p class="sub warn">' + esc(nf(x)) + '</p>'; return; }
      c.innerHTML = '<div class="card"><b>Ingresos de módulos ' + esc(M.mes) + ': ' + $(M.ingresos_mes) + '</b>' + (M.packs.length ? '<br><span class="sub">Packs: ' + M.packs.map((p) => esc(nomItem(p.clave)) + ' ' + $(p.ingresos_mes)).join(' · ') + '</span>' : '') + '</div>' +
        M.modulos.map((m, i) => '<div class="card"><div class="fila"><span class="grow"><b>' + (i < 3 && m.pagando ? ['🥇', '🥈', '🥉'][i] + ' ' : '') + esc(m.nombre) + '</b><br><span class="sub">' + m.activos + ' activos' +
          (Object.keys(m.origenes).length ? ': ' + Object.entries(m.origenes).map(([k, n]) => (ORIG[k] || k) + ' ' + n).join(' · ') : '') + '</span><br><span class="sub">💰 ' + $(m.ingresos_mes) + ' este mes · 🎁→✅ ' +
          (m.pruebas ? Math.round(m.convertidos * 100 / m.pruebas) + '% (' + m.convertidos + '/' + m.pruebas + ')' : '—') + ' · 💔 ' + m.bajas + ' bajas (30 días)</span></span></div></div>').join('') +
        ((D.bajas || []).length ? '<div class="card"><h3 style="margin-top:0">💔 Últimos motivos de baja</h3>' + D.bajas.map((b) => '<p class="sub">' + dma(b.creado) + ' · ' + esc(nomItem(b.item)) + ' · ' + esc(b.motivo) + (b.se_quedo ? ' · 🎁 se quedó' : '') + '</p>').join('') + '</div>' : '');
    }

    // ---------- 🔀 Prender venta (transición) ----------
    async function venta(c) {
      const g = D.config || {};
      if (D.on) { c.innerHTML = '<div class="card"><p>🟢 La venta ya está prendida' + (g.transicion ? ' desde el ' + dma(g.transicion.fecha) + ' (' + g.transicion.negocios + ' negocio(s) recibieron ' + g.transicion.meses + ' mes(es) de regalo)' : '') + '.</p></div>'; return; }
      c.innerHTML = '<div class="card"><h3 style="margin-top:0">🔀 Prender la venta de módulos</h3><p class="sub">A cada negocio le regalamos los módulos que USA durante unos meses (con aviso en su app). Después elige cuáles pagar; si no, se apagan y sus datos quedan.</p>' +
        '<label>Meses de regalo (0 = nada)<input id="vM" inputmode="numeric" value="' + (g.transicion_meses ?? 3) + '"></label><div class="btns"><button type="button" id="vVer">👀 Vista previa</button></div><div id="vR"></div></div>';
      const ver = async () => {
        const r = c.querySelector('#vR'), m = Math.round(Number(c.querySelector('#vM').value) || 0);
        let P; try { P = await rpc('cfx_modulos_transicion', { p_confirmar: false, p_meses: m }); } catch (x) { r.innerHTML = '<p class="sub warn">' + esc(nf(x)) + '</p>'; return; }
        r.innerHTML = '<p><b>' + P.negocios + '</b> de ' + P.total + ' negocio(s) reciben 🎁 ' + P.meses + ' mes(es) en ' + P.derechos + ' módulo(s):</p><p class="sub">' +
          Object.entries(P.modulos).sort((a, b) => b[1] - a[1]).map(([k, n]) => esc(nomItem(k)) + ' ' + n).join(' · ') + '</p><div class="btns"><button type="button" id="vOk">✅ Confirmar y prender</button></div>';
        r.querySelector('#vOk').onclick = async () => {
          if (!(await confirmar('¿Prender la venta? Se regalan ' + P.meses + ' mes(es) a ' + P.negocios + ' negocio(s) y les llega el aviso.', 'Prender'))) return;
          try { const x = await rpc('cfx_modulos_transicion', { p_confirmar: true, p_meses: P.meses }); toast('🟢 Venta prendida · ' + x.negocios + ' negocio(s) con regalo'); tab = 'fichas'; cargar(); } catch (x) { toast(nf(x)); }
        };
      };
      c.querySelector('#vVer').onclick = ver;
    }
    cargar();
  }
  global.ModulosCM = { render };
})(window);
