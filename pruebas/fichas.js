// G205 · Base de prueba "como producción": en una base NUEVA la 1.ª instalación migra el registro G195 y prende TODAS las fichas
// (prendido = not migrado). En producción la base ya está migrada y un módulo nuevo llega APAGADO. Esto borra las fichas pedidas y
// vuelve a correr la lista cfx_modulos_fichas(...) del instalar.sql de la app (como al ⬆️ Actualizar base) → quedan como en producción.
// Uso: require('./fichas')(db, '/home/user/<Repo>', ['contador', …])
const { execSync } = require('child_process');
const fs = require('fs');
module.exports = (db, repo, claves) => {
  const lista = fs.readFileSync(repo + '/supabase/instalar.sql', 'utf8').split('\n').filter((l) => /perform public\.cfx_modulos_fichas\(/.test(l)).join('\n');
  execSync('psql -h /var/tmp/pgb -p 54329 -U postgres -tA -v ON_ERROR_STOP=1 -q -d ' + db, {
    input: `delete from public.cfx_modulos_registro where clave = any(array[${claves.map((k) => `'${k}'`).join(',')}]);\n${lista}\n`, stdio: ['pipe', 'ignore', 'pipe'] });
};
