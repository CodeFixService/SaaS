// G201 · G3 "lo de main sigue" tras unir G199 📴 sin internet: 3 verificaciones (📣 promos Estaciona · ⚡ Optimizar servidor · ⚡ Optimizar pantalla CM).
// Uso: node g201.js   (base local de INDUCCION §2). Falla si cualquiera de las 3 falla.
const { spawnSync, execSync } = require('child_process');
const PRUEBAS = [
  ['g199a.js', {}, '📣 promo destacada en Estaciona (llega apagada, solo la ve quien arrendó)'],
  ['g200.js', {}, '⚡ Optimizar: cfx_opt_* en las 6 bases (admin y socios inmunes)'],
  ['g200_ui.js', { ANCHO: '320' }, '⚡ Optimizar en el CM (pantalla real, 320 px)', () => execSync(__dirname + '/base.sh /home/user/SaaS p_g200ui', { stdio: 'ignore' })],
];
let f = 0;
for (const [js, env, que, antes] of PRUEBAS) {
  if (antes) antes();
  const r = spawnSync('node', [js], { cwd: __dirname, encoding: 'utf8', timeout: 600000, env: Object.assign({}, process.env, env) });
  const bien = r.status === 0;
  if (!bien) f++;
  console.log((bien ? '✓ ' : '✗ ') + js + ' · ' + que);
  if (!bien) console.log(((r.stdout || '') + (r.stderr || '')).split('\n').filter((l) => /✗|❌|FALLA|Error/.test(l)).slice(0, 4).map((l) => '    ' + l).join('\n'));
}
console.log(f ? '✗ g201: ' + f + ' fallas' : '✓ g201 OK'); process.exit(f ? 1 : 0);
