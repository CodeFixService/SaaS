// G196 f · Parte 6/6: CM #1 🎬 Estudio: subir el MISMO export cada mes suma lo nuevo y actualiza lo repetido (no duplica),
// 📅 Mes a mes + ⬇️ Bajar reporte + 🧹 Limpiar historial · CM #2 ✅ Checklist: 📝 detalle opcional por paso → 🧾 Crear pedido con lo marcado ·
// Billetera #13 🧮 calculadora del núcleo con 🧰 Más cálculos (promedio, %, margen, IVA…) y 🏷️ Mis productos; Billetera la abre desde Más.
// FALLA con lo viejo (no existen HERR / productos / cl-detb / porMes). Uso: node g196f.js
const { chromium } = require('playwright');
const fs = require('fs');
const { abrir } = require('./h');
const { execSync } = require('child_process');
const R = '/home/user/';
let f = 0; const ok = (c, m) => { console.log((c ? '✓ ' : '✗ ') + m); if (!c) f++; };
(async () => {
  // ---------- 0) estático: sincronizado y usado ----------
  for (const r of ['Aplicaciones/shared/ui.js', 'Emprendedor/js/ui.js', 'Barberia/shared/ui.js', 'Taller/shared/ui.js', 'Estacionamiento/js/ui.js']) ok(fs.readFileSync(R + r, 'utf8').includes("['prom', 'Promedio'"), r + ': 🧰 Más cálculos sincronizado');
  const bil = fs.readFileSync(R + 'Emprendedor/js/app.js', 'utf8');
  ok(/k: 'calculadora'[^\n]*CFX_CALC\.abrir/.test(bil) && /CFX_CALC\.productos = \(\) =>/.test(bil), 'Billetera: 🧮 Calculadora en Más + sus productos registrados');

  const b = await chromium.launch();
  // ---------- 1) Billetera #13: calculadora ----------
  {
    const p = await b.newPage({ viewport: { width: 320, height: 760 }, colorScheme: 'dark' });
    await p.route('http://prueba.local/', (r) => r.fulfill({ contentType: 'text/html', body: '<!doctype html><html><head></head><body></body></html>' }));
    await p.goto('http://prueba.local/');
    await p.addScriptTag({ path: R + 'SaaS/nucleo/iconos.js' }).catch(() => {});
    await p.addScriptTag({ path: R + 'SaaS/nucleo/ui.js' });
    await p.evaluate(() => { CFX_CALC.productos = () => [{ nombre: 'Pan amasado', precio: 1500 }, { nombre: 'Bebida', precio: 1200 }, { nombre: 'Gratis', precio: 0 }]; window.R = null; CFX_CALC.abrir({ titulo: 'Calc', alUsar: (n) => { window.R = n; } }); });
    await p.waitForTimeout(300);
    const D = 'dialog[open]';
    ok(await p.locator(D + ' summary', { hasText: 'Más cálculos' }).count() === 1, '🧰 Más cálculos en la calculadora');
    ok(await p.locator(D + ' summary', { hasText: 'Mis productos (2)' }).count() === 1, '🏷️ Mis productos (sin los de precio 0)');
    await p.click(D + ' summary:has-text("Mis productos")'); await p.click(D + ' [data-prod="0"]'); await p.click(D + ' [data-prod="1"]'); await p.click(D + ' [data-prod="0"]');
    ok(/4\.200/.test(await p.locator(D + ' .cfx-calc-pan').innerText()), 'tocar productos los suma (1.500 + 1.200 + 1.500 = 4.200)');
    await p.click(D + ' summary:has-text("Más cálculos")'); await p.click(D + ' [data-herr="prom"]');
    await p.fill(D + ' [data-hc="l"]', '10 20 30 40');
    ok(/Promedio\s*25/.test(await p.locator(D + ' .cfx-calc-rs').innerText()), 'promedio 10 20 30 40 = 25 (escribir no dispara las teclas)');
    ok(/4\.200/.test(await p.locator(D + ' .cfx-calc-pan').innerText()), 'escribir en la herramienta no cambia la calculadora');
    await p.click(D + ' [data-herr-usar]');
    ok(/=\s*25$/.test((await p.locator(D + ' .cfx-calc-pan').innerText()).trim()), '"Pasar a la calculadora" deja el 25');
    await p.click(D + ' [data-herr="margen"]');
    await p.fill(D + ' [data-hc="c"]', '6000'); await p.fill(D + ' [data-hc="a"]', '10000');
    ok(/Ganas\s*4\.000[\s\S]*Margen 40%[\s\S]*recargo 66,67%/.test(await p.locator(D + ' .cfx-calc-rs').innerText()), 'margen: costo 6.000 / venta 10.000 → gana 4.000, 40 %, recargo 66,67 %');
    await p.click(D + ' [data-herr="iva"]'); await p.fill(D + ' [data-hc="a"]', '10000');
    ok(/11\.900[\s\S]*neto 8\.403,36/.test(await p.locator(D + ' .cfx-calc-rs').innerText()), 'IVA 19 %: 10.000 → 11.900 y neto 8.403,36');
    await p.click(D + ' [data-herr="div"]'); await p.fill(D + ' [data-hc="a"]', '30000'); await p.fill(D + ' [data-hc="n"]', '0');
    ok(await p.locator(D + ' [data-herr-usar]').isDisabled(), 'dividir entre 0 → no deja pasar nada');
    await p.fill(D + ' [data-hc="n"]', '4'); await p.click(D + ' [data-herr-usar]'); await p.click(D + ' [data-usar]');
    ok(await p.evaluate(() => window.R) === 7500, '"Usar" entrega 7.500 (30.000 entre 4)');
    await p.evaluate(() => CFX_CALC.abrir({ titulo: 'x' })); await p.waitForTimeout(200); await p.click(D + ' summary:has-text("Más cálculos")'); await p.click(D + ' [data-herr="var"]');
    const an = await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth && [...document.querySelectorAll('dialog[open] .cfx-calc-fm input, dialog[open] .cfx-calc-ch button')].every((e) => e.getBoundingClientRect().right <= innerWidth + 1));
    ok(an, '320 px oscuro: nada se sale');
    await p.screenshot({ path: require('os').tmpdir() + '/g196f-calc.png' });
    await p.close();
  }
  // ---------- 2) CM #1: Estudio (núcleo) con rpc en memoria ----------
  {
    const p = await b.newPage({ viewport: { width: 320, height: 760 }, colorScheme: 'dark', acceptDownloads: true });
    await p.route('http://prueba.local/', (r) => r.fulfill({ contentType: 'text/html', body: '<!doctype html><html><head></head><body><div id="z"></div></body></html>' }));
    await p.goto('http://prueba.local/');
    for (const s of ['iconos.js', 'ui.js', 'est-motor.js', 'est-importador.js', 'est-links.js', 'estudio.js']) await p.addScriptTag({ path: R + 'SaaS/nucleo/' + s }).catch(() => {});
    await p.evaluate(() => {
      let n = 0; window.DB = [{ id: 'c1', tipo: 'conf', titulo: 'Estudio', datos: { obj: 'vender' } }, { id: 'b1', tipo: 'base', titulo: 'x', datos: { tema: 'T', cat: 'error' } }, { id: 'i1', tipo: 'idea', estado: 'abierto', titulo: 'Por grabar', datos: { red: 'tiktok' } }];
      const rpc = async (fn, a) => {
        if (fn === 'cfx_estudio_mio') return { puede: true, lista: JSON.parse(JSON.stringify(DB)) };
        if (fn === 'cfx_estudio_guardar') return a.p.map((r) => { const k = r.id ? DB.findIndex((x) => x.id === r.id) : -1; const fila = Object.assign({}, k >= 0 ? DB[k] : { id: 'n' + (++n) }, r); if (k >= 0) DB[k] = fila; else DB.push(fila); return JSON.parse(JSON.stringify(fila)); });
        if (fn === 'cfx_estudio_borrar') { window.DB = DB.filter((x) => !a.p_ids.includes(x.id)); return a.p_ids.length; }
      };
      CFX_ESTUDIO.montar(document.getElementById('z'), { rpc, app: 'despega' });
    });
    await p.waitForTimeout(800);
    await p.click('[data-v="bi"]'); await p.waitForTimeout(200);
    await p.click('summary:has-text("Avanzado")');
    const csv1 = 'fecha de publicacion,red,formato,descripcion,visualizaciones,guardados,compartidos,comentarios,seguidores nuevos,clientes generados\n2026-10-05 19:00,instagram,reel,Video uno,1000,5,2,1,3,1\n2026-11-03 19:00,tiktok,reel,Video dos,2000,8,4,2,5,0\n';
    const subir = async (txt) => { const [fc] = await Promise.all([p.waitForEvent('filechooser'), p.click('[data-e="subirHist"]')]); await fc.setFiles({ name: 'export.csv', mimeType: 'text/csv', buffer: Buffer.from(txt) }); await p.waitForTimeout(700); };
    await subir(csv1);
    const pub = () => p.evaluate(() => DB.filter((x) => x.tipo === 'idea' && x.estado === 'publicada').map((x) => x.titulo + ':' + x.datos.m.vistas).sort().join(','));
    ok(await pub() === 'Video dos:2000,Video uno:1000', 'subir historial: 2 publicaciones');
    // el mes siguiente: mismo archivo con los números al día + una nueva → actualiza 2, suma 1, no duplica
    await p.click('summary:has-text("Avanzado")').catch(() => {});
    await subir(csv1.replace('Video uno,1000', 'Video uno,1500') + '2026-12-02 19:00,instagram,carrusel,Video tres,800,1,1,0,2,2\n');
    ok(await pub() === 'Video dos:2000,Video tres:800,Video uno:1500', 'subir el MISMO archivo + 1 nueva → 3 (actualiza, no duplica): ' + await pub());
    const mes = await p.locator('#cfxEstMes').innerText().catch(() => '');
    ok(/2026-12[\s\S]*2026-11[\s\S]*2026-10/.test(mes) && /1\.500/.test(mes), '📅 Mes a mes (más nuevo arriba, con sus vistas)');
    const [dl] = await Promise.all([p.waitForEvent('download'), p.click('[data-e="reporte"]')]);
    const rep = fs.readFileSync(await dl.path(), 'utf8').replace(/["\uFEFF]/g, '');
    ok(/^mes,publicaciones,vistas/.test(rep) && /2026-11,1,2000/.test(rep) && /Video tres/.test(rep), '⬇️ Bajar reporte (resumen por mes + cada publicación)');
    ok(await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth), '320 px: Qué funciona no se sale');
    await p.screenshot({ path: require('os').tmpdir() + '/g196f-estudio.png', fullPage: true });
    await p.click('[data-e="limpiarHist"]'); await p.waitForTimeout(300);
    ok(await p.locator('dialog[open]').count() === 1 && !(await p.evaluate(() => window.__alert)), '🧹 pide confirmar con CFX_DIALOGO (nunca confirm de Chrome)');
    await p.click('dialog[open] [data-si]').catch(async () => { await p.click('dialog[open] button:has-text("Limpiar")'); }); await p.waitForTimeout(500);
    const queda = await p.evaluate(() => DB.map((x) => x.id + ':' + (x.estado || '')).join(','));
    ok(!/publicada/.test(queda) && /c1/.test(queda) && /b1/.test(queda) && /i1/.test(queda), '🧹 limpia SOLO el historial (base, objetivo e ideas por publicar quedan): ' + queda);
    await p.close();
  }
  await b.close();

  // ---------- 3) CM #2: checklist → detalle → crear pedido (base real) ----------
  execSync(__dirname + '/base.sh /home/user/saas p_g196f', { stdio: 'ignore' });
  const t = await abrir('/home/user/saas', 'p_g196f'); const p = t.page, su = t.sim.su;
  try {
    const u = await t.sim.crearUsuario('ana@x.cl', 'clave123');
    await p.emulateMedia({ colorScheme: 'dark' });
    await p.goto(t.base + '/'); await p.fill('input[type=email]', 'ana@x.cl'); await p.fill('input[type=password]', 'clave123'); await p.press('input[type=password]', 'Enter');
    await p.waitForURL(/app/); await p.waitForTimeout(1500);
    await p.goto(t.base + '/app/#tablero'); await p.waitForTimeout(1500); await t.sinModales(p);
    await p.click('[data-tv=check]'); await p.waitForTimeout(1000);
    await p.click('[data-a=nueva]'); await p.waitForTimeout(500);
    await p.fill('#clT', 'Cumpleaños Sofía'); await p.fill('#clP', 'Mantel\nGlobos largos\nVelas número'); await p.click('#clOk'); await p.waitForTimeout(1200);
    ok(await p.locator('dialog[open] [data-a=pedido]').count() === 0, 'sin marcar nada no aparece 🧾 Crear pedido');
    ok(await p.locator('dialog[open] .cl-detb').count() === 3, '📝 detalle opcional en cada paso');
    await p.click('dialog[open] [data-det="1"]'); await p.waitForTimeout(500);
    await p.fill('#cdC', 'Rosado'); await p.fill('#cdN', '20'); await p.fill('#cdP', '500'); await p.fill('#cdD', 'con helio'); await p.click('#cdOk'); await p.waitForTimeout(1000);
    const it = (await su("select datos from public.items where owner = $1 and tipo = 'checklist'", [u.id]))[0];
    ok(it && JSON.stringify(it.datos.det['Globos largos']) === '{"cant":"20","nota":"con helio","color":"Rosado","precio":500}' || (it && it.datos.det['Globos largos'].precio === 500 && it.datos.det['Globos largos'].color === 'Rosado'), '📝 detalle guardado en la checklist');
    ok(/Rosado · x20 · \$500 · con helio/.test(await p.locator('dialog[open] .cl-pasos').innerText()), 'el detalle se ve bajo el paso');
    await p.click('dialog[open] input[data-k="0"]'); await p.waitForTimeout(700); await p.click('dialog[open] input[data-k="1"]'); await p.waitForTimeout(900);
    ok(/Crear pedido \(2\)/.test(await p.locator('dialog[open] [data-a=pedido]').innerText()), '🧾 Crear pedido (2) con lo marcado');
    ok(await t.anchoOk(p), '320 px: ficha con detalle no se sale');
    await t.foto('g196f-checklist');
    await p.click('dialog[open] [data-a=pedido]'); await p.waitForTimeout(900);
    const txt = await p.locator('dialog[open] #pItems').innerText();
    ok(/Mantel/.test(txt) && /Globos largos/.test(txt) && /Rosado/.test(txt) && !/Velas/.test(txt), 'el pedido nuevo trae lo marcado con su detalle');
    await p.fill('#pQ', 'Sofía'); await p.click('#pOk'); await p.waitForTimeout(1500);
    const ped = (await su("select titulo, datos from public.items where owner = $1 and tipo = 'pedido'", [u.id]))[0];
    ok(ped && ped.datos.items.length === 2 && ped.datos.items[1].precio === 500 && ped.datos.items[0].verificar === true && /Cumpleaños Sofía/.test(ped.datos.nota || ''), '🧾 pedido guardado (Globos $500; Mantel "por verificar"; nota de la checklist)');
  } catch (e) { ok(false, 'error: ' + e.message); }
  await t.cerrar();
  console.log(f ? '\n' + f + ' ✗' : '\nTODO OK'); process.exit(f ? 1 : 0);
})();
