// G185 d · ⚡ mide la rueda de colores con CPU 4× más lenta (celular). Antes: abrir 873 ms, arrastrar 262 ms/paso, brillo 257 ms/paso. Ahora: ~450 · ~70 · ~6.
// Uso: ./base.sh /home/user/taller p_bench && ANCHO=360 node g185d_rapidez.js
// Mide la rueda: abrir, arrastrar y brillo (CPU 4x más lenta, como un celular).
const { abrir } = require('/home/user/SaaS/pruebas/h');
(async () => {
  const t = await abrir('/home/user/taller', 'p_bench'); const p = t.page, su = t.sim.su;
  try {
    await t.sim.crearUsuario('taller@x.cl', 'clave123', { rol: 'taller', taller_nombre: 'Bici Ana', nombre: 'Ana' });
    await su('update public.perfiles set terminos_at = now()').catch(() => {});
    await p.goto(t.base + '/'); await p.waitForTimeout(1200);
    await p.fill('input[type=email]:visible', 'taller@x.cl'); await p.fill('input[type=password]:visible', 'clave123'); await p.press('input[type=password]:visible', 'Enter');
    await p.waitForTimeout(4500); await t.sinModales();
    await p.evaluate(() => window.CFX_PERFIL.abrir('estilo')); await p.waitForTimeout(1200);
    const cdp = await p.context().newCDPSession(p); await cdp.send('Emulation.setCPUThrottlingRate', { rate: 4 });
    const frame = () => p.evaluate(() => new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r))));
    let t0 = Date.now(); await p.click('.cfx-hoja-m [data-pe-rueda]'); await p.waitForSelector('dialog.cfx-rd canvas'); await frame(); console.log('abrir rueda:', Date.now() - t0, 'ms');
    const b = await p.locator('dialog.cfx-rd .cfx-rd-w').boundingBox(), cx = b.x + b.width / 2, cy = b.y + b.height / 2, R = b.width / 2 - 8;
    await cdp.send('Profiler.enable'); await cdp.send('Profiler.start');
    await p.mouse.move(cx, cy); await p.mouse.down();
    t0 = Date.now(); for (let i = 0; i < 30; i++) { const a = i / 30 * 6.28; await p.mouse.move(cx + Math.cos(a) * R, cy + Math.sin(a) * R); } await frame(); await p.mouse.up();
    const { profile } = await cdp.send('Profiler.stop'); const self = {}; const dt = profile.timeDeltas; const byId = {}; profile.nodes.forEach((n) => { byId[n.id] = n; });
    profile.samples.forEach((id, i) => { const n = byId[id], k = n.callFrame.functionName + ' ' + n.callFrame.url.split('/').pop() + ':' + n.callFrame.lineNumber; self[k] = (self[k] || 0) + (dt[i] || 0); });
    const par = {}; profile.nodes.forEach((n) => (n.children || []).forEach((c) => { par[c] = n; }));
    const gp = {}; profile.samples.forEach((id, i) => { const n = byId[id]; if (n.callFrame.functionName !== 'getPropertyValue') return; let a = par[id], ch = []; for (let k = 0; a && k < 3; k++, a = par[a.id]) ch.push(a.callFrame.functionName + ':' + a.callFrame.lineNumber); const key = ch.join(' < '); gp[key] = (gp[key] || 0) + (dt[i] || 0); });
    console.log(Object.entries(gp).sort((a, b) => b[1] - a[1]).slice(0, 6).map(([k, v]) => (v / 1000).toFixed(0) + 'ms ' + k).join('\n'));
    console.log(Object.entries(self).sort((a, b) => b[1] - a[1]).slice(0, 15).map(([k, v]) => (v / 1000).toFixed(0) + 'ms ' + k).join('\n'));
    console.log('arrastrar 30 pasos:', Date.now() - t0, 'ms →', ((Date.now() - t0) / 30).toFixed(1), 'ms c/u');
    t0 = Date.now(); for (let i = 0; i < 10; i++) await p.evaluate((v) => { const r = document.querySelector('.cfx-rd-v'); r.value = v; r.dispatchEvent(new Event('input')); }, 90 - i * 5); await frame();
    console.log('brillo 10 pasos:', Date.now() - t0, 'ms →', ((Date.now() - t0) / 10).toFixed(1), 'ms c/u');
    t0 = Date.now(); await p.click('dialog.cfx-rd .cfx-rd-si'); await p.waitForSelector('dialog.cfx-rd', { state: 'detached' }); await frame(); console.log('usar color:', Date.now() - t0, 'ms');
    t0 = Date.now(); await p.click('.cfx-hoja-m [data-pe-tema=oceano]'); await frame(); console.log('tema:', Date.now() - t0, 'ms');
    t0 = Date.now(); await p.click('.cfx-hoja-m .cfx-pf-cols [data-c="#dc2626"]'); await frame(); console.log('color de lista:', Date.now() - t0, 'ms');
  } finally { await t.cerrar(); }
})();
