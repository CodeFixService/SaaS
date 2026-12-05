// G190 🏢 Datos de la empresa + IVA + renovación automática en los términos (núcleo 3.95). Uso: node g190.js
// Revisa: 1) las 3 páginas legales sin correo personal y con data-cfx-empresa lleno; 2) términos v3 del núcleo dicen IVA incluido
// y explican la renovación automática (antes decían "No hay cobros automáticos"); 3) con CFX_EMPRESA lleno salen razón social y RUT.
const { chromium } = require('playwright');
const R = '/home/user/';
const PAG = ['Aplicaciones/apps/legal/index.html', 'Barberia/legal.html', 'Emprendedor/legal/index.html'];
(async () => {
  const b = await chromium.launch(); const p = await b.newPage(); const malos = [];
  for (const f of PAG) {
    await p.goto('file://' + R + f); await p.waitForTimeout(300);
    const t = await p.evaluate(() => document.body.innerText);
    if (/juanjosue|@gmail/i.test(t)) malos.push(f + ': aún muestra un correo personal');
    const e = await p.evaluate(() => [...document.querySelectorAll('[data-cfx-empresa]')].map((x) => x.textContent));
    if (!e.length || e.some((x) => x !== 'CodeFix (Chile)')) malos.push(f + ': data-cfx-empresa ' + JSON.stringify(e));
    if (!/IVA incluido/.test(t) || !/renovación automática/.test(t)) malos.push(f + ': falta IVA o renovación automática');
  }
  async function terminos(empresa) {
    await p.goto('about:blank');
    await p.setContent('<!doctype html><html><head></head><body></body></html>');
    if (empresa) await p.evaluate((e) => { window.CFX_EMPRESA = Object.freeze(Object.assign({}, e, { lista: () => true, texto: () => e.razon + ', RUT ' + e.rut + ', con domicilio en ' + e.domicilio + ' (correo: ' + e.correo + ')' })); }, empresa);
    for (const s of ['seguro.js', 'iconos.js', 'ui.js', 'empresa.js', 'ayuda.js']) await p.addScriptTag({ path: R + 'Barberia/shared/' + s }).catch((err) => malos.push(s + ': ' + err.message.slice(0, 80)));
    await p.waitForTimeout(300);
    return p.evaluate(() => { window.CFX_LEGAL.terminos('barberia'); const a = document.body.innerText; window.CFX_LEGAL.privacidad('barberia'); return [window.CFX_LEGAL.version, a, document.body.innerText]; });
  }
  let [v, t, pr] = await terminos(null);
  if (v !== 3) malos.push('CFX_LEGAL.version = ' + v);
  if (/No hay cobros automáticos/.test(t)) malos.push('términos aún dicen "No hay cobros automáticos"');
  if (!/IVA incluido/.test(t) || !/renovación automática/.test(t) || !/quitarla/.test(t)) malos.push('términos sin IVA/renovación');
  if (!/aplicación de CodeFix \(Chile\)/.test(t) || /boleta electrónica\. /.test(t.split('Retracto')[0].split('Planes y pagos')[1] || '')) malos.push('sin empresa: texto 1 o boleta mal');
  [v, t, pr] = await terminos({ razon: 'CodeFix SpA', rut: '77.123.456-7', giro: 'Software', domicilio: 'Calle 1, Maipú', correo: 'hola@codefix.cl' });
  if (!/CodeFix SpA, RUT 77\.123\.456-7/.test(t) || !/hola@codefix\.cl/.test(t)) malos.push('con empresa: términos no muestran razón social/RUT/correo');
  if (!/emitimos boleta electrónica/.test(t)) malos.push('con empresa: falta línea de boleta');
  if (!/CodeFix SpA, RUT 77\.123\.456-7.*es responsable/.test(pr)) malos.push('con empresa: privacidad sin responsable');
  await b.close();
  console.log(malos.length ? '✗ G190\n- ' + malos.join('\n- ') : '✓ G190: empresa, IVA y renovación automática OK');
  process.exit(malos.length ? 1 : 0);
})();
