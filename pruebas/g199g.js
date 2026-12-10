// G199 parte 6 (antes g199a.js; renombrada en G201) · 📴 CIERRE: modo avión de las 6 apps de una vez (corre g199b en las 6 + g199c…f) y deja un resumen.
// Uso: node g199g.js   → una línea por prueba (✓/✗) y "✓ g199g OK" si todo pasó. Falla con lo viejo porque falla cualquiera de ellas.
const { spawnSync } = require('child_process');
const PRUEBAS = [
  ...['SaaS', 'Aplicaciones', 'Barberia', 'Emprendedor', 'Taller', 'Estacionamiento'].map((r) => ['g199b.js', r, 'núcleo cola.js en ' + r]),
  ['g199c.js', null, 'servidor cfx_op (6 bases)'],
  ['g199d.js', null, 'Billetera + Despega'],
  ['g199e.js', null, 'BiciTaller + Estaciona'],
  ['g199f.js', null, 'Barbería (reservas 🟡)'],
];
let f = 0;
for (const [js, arg, que] of PRUEBAS) {
  const r = spawnSync('node', [js].concat(arg ? [arg] : []), { cwd: __dirname, encoding: 'utf8', timeout: 600000 });
  const bien = r.status === 0;
  if (!bien) f++;
  console.log((bien ? '✓ ' : '✗ ') + js + (arg ? ' ' + arg : '') + ' · ' + que);
  if (!bien) console.log(((r.stdout || '') + (r.stderr || '')).split('\n').filter((l) => /✗|❌|Error/.test(l)).slice(0, 4).map((l) => '    ' + l).join('\n'));
}
console.log(f ? '✗ g199g: ' + f + ' fallas' : '✓ g199g OK'); process.exit(f ? 1 : 0);
