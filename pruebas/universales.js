// 🧪 Las 5 pruebas universales (G205) · se corren en TODO cierre de bloque.
// Uso: node universales.js [U1..U5] [gNNN.js…]     (sin U → las 5; los gNNN.js son lo nuevo de U5)
//   U1 🧾 Código: en los 6 repos, node --check de todo .js/.mjs cambiado vs origin/main (.ts con strip-types), git diff --check,
//      sin marcas <<<<<<<, y versiones.py sin diferencias (+ BiciTaller: instalar.sql = generar.mjs).
//   U2 🗄️ Base: el instalar.sql de las 6 corre 2 veces seguidas en base local sin ERROR y existen las funciones del núcleo.
//   U3 🚪 Arranque: las 6 abren a 320 px en oscuro sin errores de consola ni de página, con el ingreso visible.
//   U4 🔑 Entrar y recorrer: ingreso en las 6 (apps6.js) y tocar cada pestaña de la barra de abajo: cero errores, ninguna pantalla vacía.
//   U5 🆕 Lo nuevo: corre los gNNN.js pedidos (máx. 3 verificaciones cada uno).
// Si una falla → correr solo la prueba de esa área, arreglar, repetir esa universal.
const { execSync, spawnSync } = require('child_process');
const fs = require('fs');
const path = require('path');
const H = '/home/user';
const REPOS = ['SaaS', 'Aplicaciones', 'Barberia', 'Emprendedor', 'Taller', 'Estacionamiento'];
// Funciones del núcleo que deben existir en las 6 bases (sumar aquí las de cada módulo nuevo del núcleo).
const FUNCIONES = ['cfx_modulo_de', 'cfx_contador_ver', 'cfx_contador_link', 'cfx_contador_estado', 'cfx_resenas_link', 'cfx_resenas_guardar',
  'cfx_giftcard_crear', 'cfx_giftcard_canjear', 'cfx_giftcard_lista', 'cfx_calificar'];
const PSQL = 'psql -h ' + (process.env.PGHOST || '/var/tmp/pgb') + ' -p ' + (process.env.PGPORT || '54329') + ' -U postgres -v ON_ERROR_STOP=1 -q ';
const args = process.argv.slice(2);
const pedidas = args.filter((a) => /^U[1-5]$/i.test(a)).map((a) => a.toUpperCase());
const nuevas = args.filter((a) => /\.js$/.test(a));
const correr = (u) => !pedidas.length || pedidas.includes(u);
const resumen = {};
let fallas = 0;
const ok = (u, c, m) => { console.log((c ? '  ✓ ' : '  ✗ ') + m); if (!c) { fallas++; resumen[u] = (resumen[u] || 0) + 1; } };
const sh = (cmd, cwd) => { const r = spawnSync('bash', ['-c', cmd], { cwd, encoding: 'utf8', maxBuffer: 1 << 28 }); return { ok: r.status === 0, out: (r.stdout || '') + (r.stderr || '') }; };

function U1() {
  console.log('U1 🧾 Código');
  for (const repo of REPOS) {
    const d = path.join(H, repo);
    const base = sh('git rev-parse --verify -q origin/main', d).ok ? 'origin/main' : 'HEAD';
    const cambiados = sh(`(git diff --name-only --diff-filter=d ${base}; git ls-files --others --exclude-standard) | sort -u`, d).out.split('\n').filter(Boolean)
      .filter((f) => fs.existsSync(path.join(d, f)) && !/node_modules\//.test(f));
    const malos = [];
    for (const f of cambiados) {
      let r = null;
      if (/\.(js|mjs|cjs)$/.test(f)) r = sh(`node --check ${JSON.stringify(f)}`, d);
      else if (/\.ts$/.test(f)) r = sh(`node --experimental-strip-types --check ${JSON.stringify(f)}`, d);
      if (r && !r.ok) malos.push(f + ': ' + r.out.split('\n').find((l) => /Error/.test(l)));
    }
    const espacios = sh(`git diff --check ${base}`, d);
    const marcas = cambiados.filter((f) => /^(<<<<<<<|>>>>>>>) /m.test(fs.readFileSync(path.join(d, f), 'latin1')));
    ok('U1', !malos.length && espacios.ok && !marcas.length, repo + ': ' + cambiados.length + ' archivos cambiados vs ' + base
      + (malos.length ? ' · sintaxis: ' + malos.join(' | ') : '') + (espacios.ok ? '' : ' · git diff --check: ' + espacios.out.split('\n')[0])
      + (marcas.length ? ' · marcas <<<<<<< en ' + marcas.join(', ') : ''));
  }
  const v = sh('python3 SaaS/nucleo/versiones.py', H);
  ok('U1', v.ok && !/✗|distint|no calza/i.test(v.out), 'versiones.py: ' + v.out.trim().split('\n').pop());
  // BiciTaller: el instalar.sql debe ser el que genera schema.sql (si no, ⬆️ Actualizar base sube lo viejo)
  const t = path.join(H, 'Taller');
  const antes = sh('git status --porcelain supabase', t).out;
  sh('node supabase/generar.mjs', t);
  const despues = sh('git status --porcelain supabase', t).out;
  ok('U1', antes === despues, 'BiciTaller: instalar.sql al día con schema.sql (generar.mjs no cambia nada)');
}

function U2() {
  console.log('U2 🗄️ Base (instalar.sql 2 veces)');
  for (const repo of REPOS) {
    const db = 'u2_' + repo.toLowerCase();
    const sql = path.join(__dirname, 'u2_' + db + '.sql');
    fs.writeFileSync(sql, fs.readFileSync(path.join(H, repo, 'supabase/instalar.sql'), 'utf8')
      .replace(/create extension if not exists (http|pg_cron|pg_net)[^;]*;/gi, 'create schema if not exists extensions;'));
    sh(`${PSQL} -d postgres -c "drop database if exists ${db} with (force)" -c "create database ${db}"`);
    sh(`${PSQL} -d ${db} -f ${__dirname}/stub.sql`);
    const errs = [];
    for (const vez of [1, 2]) {
      const r = sh(`${PSQL} -d ${db} -f ${sql} 2>&1 | grep -E 'ERROR' | head -3`);
      if (r.out.trim()) errs.push(vez + 'ª vez: ' + r.out.trim().split('\n')[0]);
    }
    fs.unlinkSync(sql);
    const faltan = sh(`${PSQL} -tA -d ${db} -c "select string_agg(f, ', ') from unnest(array['${FUNCIONES.join("','")}']) f where not exists (select 1 from pg_proc where proname = f)"`).out.trim();
    ok('U2', !errs.length && !faltan, repo + ': 2 corridas ' + (errs.length ? '✗ ' + errs.join(' | ') : 'sin ERROR') + (faltan ? ' · faltan funciones: ' + faltan : ''));
  }
}

// Errores que no son de la app (recursos de afuera bloqueados en la prueba)
// Lo de la primera vez (tour, aviso de notificaciones de Estaciona) no es parte del recorrido: se cierra antes de tocar.
const sinBienvenida = async (t, p) => { await t.sinModales(p);
  await p.evaluate(() => { document.querySelectorAll('.cfx-tour').forEach((x) => x.remove()); const m = document.querySelector('#modal:not([hidden]) .modal-x'); if (m) m.click(); }).catch(() => {}); };
const ruido = (e) => /fonts\.g|cdn\.jsdelivr|unpkg|turnstile|challenges\.cloudflare|openstreetmap|tile|net::ERR_|favicon|Failed to load resource: net::/i.test(e);

async function U3() {
  console.log('U3 🚪 Arranque (320 px, oscuro)');
  const { abrir } = require('./h');
  const { APPS } = require('./apps6');
  for (const [n, [repo, , prep]] of Object.entries(APPS)) {
    const db = 'u3_' + n;
    execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
    process.env.ANCHO = '320';
    const t = await abrir(repo, db);
    try {
      const [url, , sel, tab] = await prep(t);
      const { ctx, page: p } = await t.nuevo();
      await p.emulateMedia({ colorScheme: 'dark' });
      t.errores.length = 0;
      await p.goto(t.base + url); await p.waitForTimeout(2000);
      if (tab) { await p.click(tab).catch(() => {}); await p.waitForTimeout(400); }
      const ingreso = await p.locator(sel ? sel[1] : 'input[type=password]:visible').first().isVisible().catch(() => false);
      const ancho = await t.anchoOk(p);
      const errs = t.errores.filter((e) => !ruido(e));
      await p.screenshot({ path: path.join(__dirname, 'capturas', 'u3-' + n + '.png') });
      ok('U3', ingreso && ancho && !errs.length, n + ': ingreso ' + (ingreso ? 'visible' : 'NO visible') + (ancho ? '' : ' · se sale del ancho') + (errs.length ? ' · errores: ' + errs.slice(0, 3).join(' | ') : ''));
      await ctx.close();
    } catch (e) { ok('U3', false, n + ': ' + e.message.split('\n')[0]); }
    await t.cerrar();
  }
}

async function U4() {
  console.log('U4 🔑 Entrar y recorrer la barra de abajo');
  const { abrir } = require('./h');
  const { APPS, entrar } = require('./apps6');
  for (const [n, [repo, , prep]] of Object.entries(APPS)) {
    const db = 'u4_' + n;
    execSync(__dirname + '/base.sh ' + repo + ' ' + db, { stdio: 'ignore' });
    process.env.ANCHO = '360';
    const t = await abrir(repo, db);
    try {
      const [url, email, sel, tab] = await prep(t);
      const { ctx, page: p } = await t.nuevo();
      t.errores.length = 0;
      await entrar(p, t.base, url, email, 'clave123', sel, tab); await sinBienvenida(t, p);
      const barra = 'nav.cfx-barra > a, nav.cfx-barra > button';
      const total = await p.locator(barra).count();
      const vistas = [], vacias = [];
      for (let i = 0; i < total; i++) {
        const b = p.locator(barra).nth(i);
        if (!(await b.isVisible().catch(() => false))) continue;
        const nombre = ((await b.innerText().catch(() => '')) || (await b.getAttribute('aria-label')) || '#' + i).replace(/\s+/g, ' ').trim();
        await b.click({ timeout: 4000 }).catch((e) => t.errores.push('[click ' + nombre + '] ' + e.message.split('\n')[0]));
        await p.waitForTimeout(1500);
        // Pantalla con contenido: texto visible fuera de la barra (o una hoja abierta, como el Más)
        const texto = await p.evaluate(() => {
          const nav = document.querySelector('nav.cfx-barra'); let s = 0;
          const w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
          while (w.nextNode()) { const el = w.currentNode.parentElement; if (!el || (nav && nav.contains(el)) || !el.offsetParent && getComputedStyle(el).position !== 'fixed') continue; s += w.currentNode.textContent.trim().length; }
          return s;
        });
        vistas.push(nombre); if (texto < 20) vacias.push(nombre);
        await sinBienvenida(t, p);
      }
      const errs = t.errores.filter((e) => !ruido(e));
      ok('U4', vistas.length >= 3 && !vacias.length && !errs.length, n + ': ' + vistas.length + ' pestañas (' + vistas.join(' · ') + ')'
        + (vacias.length ? ' · vacías: ' + vacias.join(', ') : '') + (errs.length ? ' · errores: ' + [...new Set(errs)].slice(0, 4).join(' | ') : ''));
      await ctx.close();
    } catch (e) { ok('U4', false, n + ': ' + e.message.split('\n')[0]); }
    await t.cerrar();
  }
}

function U5() {
  console.log('U5 🆕 Lo nuevo' + (nuevas.length ? '' : ' (sin gNNN.js: nada que correr)'));
  for (const f of nuevas) {
    const r = sh('node ' + JSON.stringify(path.resolve(__dirname, f)), __dirname);
    r.out.trim().split('\n').filter((l) => /^[✓✗]/.test(l)).forEach((l) => console.log('     ' + l));
    ok('U5', r.ok, f + (r.ok ? '' : ': ' + r.out.trim().split('\n').pop()));
  }
}

(async () => {
  if (correr('U1')) U1();
  if (correr('U2')) U2();
  if (correr('U3')) await U3();
  if (correr('U4')) await U4();
  if (correr('U5')) U5();
  console.log(fallas ? '❌ ' + fallas + ' falla(s) · ' + Object.entries(resumen).map(([u, k]) => u + ': ' + k).join(', ') : '✅ universales OK');
  process.exit(fallas ? 1 : 0);
})();
