// G190 b 🧾 N° de boleta SII por pago (núcleo 3.96). Uso: node g190b.js   (FALLA con el código viejo: no hay columna boleta ni cfx_pago_boleta)
// 1) En las 6 bases: solo admin anota la boleta, solo de pagos aprobados, solo números; cfx_pago_estado la devuelve en 'comprobantes'.
// 2) Pantalla del cliente (pagos.js): 🧾 Mis comprobantes → comprobante con "Boleta electrónica SII N° …".
// 3) CM (admin/pagos.js): datos para la boleta (monto con neto/IVA, fecha, correo).
const { execSync } = require('child_process');
const { chromium } = require('playwright');
const PSQL = 'psql -h /var/tmp/pgb -p 54329 -U postgres -tA -v ON_ERROR_STOP=1 -q -d ';
let fallas = 0;
const ok = (c, m) => { if (!c) { fallas++; console.log('FALLA: ' + m); } else console.log('ok', m); };
const ID = '33333333-3333-3333-3333-333333333333', CTA = '44444444-4444-4444-4444-444444444444';
const LIBRE = `create or replace function public.cfx_es_admin() returns void language plpgsql as $$ begin end $$;
  create or replace function public.super_check() returns void language plpgsql as $$ begin end $$;
  create or replace function public.admin_check() returns void language plpgsql as $$ begin end $$;
  do $x$ begin if to_regproc('privado.solo_admin') is not null then execute 'create or replace function privado.solo_admin() returns void language plpgsql as $f$ begin end $f$'; end if; end $x$;`;
(async () => {
  for (const app of ['SaaS', 'Aplicaciones', 'Barberia', 'Emprendedor', 'Taller', 'Estacionamiento']) {
    const db = 'g190b_' + app.toLowerCase();
    execSync(__dirname + '/base.sh /home/user/' + app + ' ' + db, { stdio: 'ignore' });
    const q = (s) => { try { return execSync(PSQL + db, { input: s, stdio: ['pipe', 'pipe', 'pipe'] }).toString().trim(); } catch (e) { return 'ERROR ' + String(e.stderr || '').split('\n')[0]; } };
    q(`insert into public.cfx_pagos (id, cuenta, email, nombre, rol, periodo, monto, medio, estado, resuelto) values ('${ID}', '${CTA}', 'cli@ejemplo.cl', 'Cliente', 'negocio', 'mensual', 4900, 'transferencia', 'pendiente', null);`);
    // Sin ser admin: se niega (el chequeo de admin de cada app corre primero).
    ok(/^ERROR/.test(q(`select public.cfx_pago_boleta('${ID}', '123');`)), app + ': sin ser admin no se puede anotar');
    ok(/aprobado/.test(q(`begin; ${LIBRE} select public.cfx_pago_boleta('${ID}', '123'); rollback;`)), app + ': pago pendiente → no deja');
    q(`update public.cfx_pagos set estado = 'aprobado', resuelto = now() where id = '${ID}';`);
    ok(/solo números/.test(q(`begin; ${LIBRE} select public.cfx_pago_boleta('${ID}', '12a'); rollback;`)), app + ': letras → no deja');
    const r = q(`begin; ${LIBRE} select public.cfx_pago_boleta('${ID}', ' 1.234 '); commit;`);
    ok(/1234/.test(r) && q(`select boleta from public.cfx_pagos where id = '${ID}'`) === '1234', app + ': admin anota N° 1234 (limpia puntos y espacios) ' + r.slice(-40));
    ok(/^ERROR/.test(q(`update public.cfx_pagos set boleta = 'x1' where id = '${ID}';`)), app + ': la columna solo acepta números');
    const lista = q(`begin; ${LIBRE} select public.cfx_pagos_lista('todos')::text; rollback;`);
    ok(/"boleta": "1234"/.test(lista), app + ': CM → Pagos trae la boleta');
    // El cliente la ve: cfx_pago_estado como esa cuenta (cfx_yo de cada app lee auth.uid(); se reemplaza en una transacción que se deshace).
    const est = q(`begin; create or replace function public.cfx_yo() returns jsonb language sql as $$ select jsonb_build_object('id', '${CTA}', 'email', 'cli@ejemplo.cl', 'rol', 'negocio', 'creado', now() - interval '1 year') $$;
      select public.cfx_pago_estado()::text; rollback;`);
    ok(/"comprobantes": \[\{[^\]]*"boleta": "1234"/.test(est), app + ': el cliente ve su comprobante con la boleta');
    ok(q(`begin; ${LIBRE} select coalesce(public.cfx_pago_boleta('${ID}', ''), 'nulo'); commit;`).endsWith('nulo') && q(`select coalesce(boleta, 'nulo') from public.cfx_pagos where id = '${ID}'`) === 'nulo', app + ': vacío borra la boleta');
    execSync(PSQL.replace('-tA -v ON_ERROR_STOP=1 -q -d ', '-q -d ') + 'postgres', { input: `drop database if exists ${db} with (force);`, stdio: 'ignore' });
  }
  // Pantalla del cliente
  const b = await chromium.launch(); const p = await b.newPage();
  await p.setContent('<!doctype html><html><head></head><body></body></html>');
  for (const s of ['seguro.js', 'iconos.js', 'ui.js', 'empresa.js', 'pagos.js']) await p.addScriptTag({ path: '/home/user/Barberia/shared/' + s });
  await p.evaluate(() => { window.CFX_COMPROBANTE = { abrir: (c) => { window.__comp = c; } }; });
  await p.evaluate(() => window.CFX_PAGOS.abrir({ rpc: async (f) => f === 'cfx_pago_estado' ? { config: { negocio: { mensual: 4900, anual: 49900 }, cliente: {}, link: 'https://x', transferencia: {} }, yo: { id: 'a', rol: 'negocio', email: 'cli@ejemplo.cl' },
    pagado: true, comprobantes: [{ id: '33333333-x', periodo: 'mensual', monto: 4900, medio: 'transferencia', resuelto: '2026-12-01T12:00:00Z', email: 'cli@ejemplo.cl', boleta: '1234' }] } : null }));
  await p.waitForTimeout(500);
  const t = await p.evaluate(() => document.body.innerText);
  ok(/Mis comprobantes \(1\)/.test(t), 'cliente: ve 🧾 Mis comprobantes');
  await p.evaluate(() => { const d = document.querySelector('.cp-comps'); if (d) d.open = true; });
  await p.click('[data-compi="0"]').catch(() => {});
  const c = await p.evaluate(() => window.__comp || null);
  ok(c && c.boleta && c.boleta.folio === '1234' && c.total === 4900, 'cliente: el comprobante lleva la boleta N° 1234 ' + JSON.stringify(c && c.boleta));
  // CM: datos para la boleta
  const cm = require('fs').readFileSync('/home/user/SaaS/admin/pagos.js', 'utf8');
  ok(/data-bcop/.test(cm) && /cfx_pago_boleta/.test(cm) && /Copiar datos para la boleta/.test(cm), 'CM: campo N° boleta + 📋 Copiar datos para la boleta');
  await b.close();
  console.log(fallas ? '✗ G190b: ' + fallas + ' falla(s)' : '✓ G190b: boleta SII por pago OK en las 6');
  process.exit(fallas ? 1 : 0);
})();
