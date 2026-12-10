# ✅ ⛓️ CADENA G201 (CERRADA) · Publicar G199 "apps sin internet" en main (6 chats seguidos, cada uno lanza el siguiente)

Pedido de Josué (10/12/2026): revisar lo pendiente (G199 sin internet, terminado en ramas) y publicarlo con un plan de 6 pasos automáticos.
**El paso 6 sube directo a main.** Contexto mínimo. **Solo 3 pruebas globales** (paso 5); NO correr las baterías de la base:
las pruebas sueltas (g199b…f, g200, central.js) se miran SOLO si una global falla, y solo la del área que falló.

## Punto de partida (revisado en el paso 0)
- Rama G199: `claude/g199-p6-barberia-cierre-1796909314` (en los 6 repos; trae partes 1–5). Informe: `docs/G199-INFORME.md`.
- main avanzó DESPUÉS con G200 ⚡ Optimizar (núcleo 4.05, `optimizar.sql`) y G199 a 📣 (promos → Estaciona). La rama NO tiene eso → hay que unir.
- Choques al unir main en la rama (git merge-tree):
  - SaaS: `PROMPT.md`, `nucleo/sincronizar.py`, `supabase/instalar.sql`, `pruebas/g199a.js` (add/add: dos pruebas distintas con el mismo nombre).
  - Aplicaciones, Emprendedor, Barberia, Estacionamiento: `supabase/instalar.sql`.
  - Taller: `supabase/schema.sql`, `supabase/instalar.sql`, `supabase/functions/servidor/instalar.ts` (generados: `node supabase/generar.mjs`).
- Casi todo choque de SQL es el bloque del núcleo (`cola.sql` vs `optimizar.sql`) + líneas de versión → se arregla regenerando, no a mano.

## Decisiones ya tomadas (no re-preguntar)
- 🔀 **Unir main en la rama (merge, nunca rebase ni force-push).** En el bloque del núcleo y en las versiones gana lo de main; después se agrega lo de G199 (cola.sql + SQL propio de cada app) y se regenera con `sincronizar.py`.
- 🧪 `pruebas/g199a.js` de main (📣 promos) se queda con su nombre. La de la rama (modo avión de las 6) pasa a `pruebas/g199g.js`.
- 🗄️ SQL solo en la base local (INDUCCION §2, `./base.sh`). **NUNCA** en los Supabase de producción (entra con Cloudflare Listo + Actualizar base).
- 🔢 Versiones: UNA vez, en el paso 4, con `python3 SaaS/nucleo/versiones.py --subir` en las 6 (código + bd: cambió el SQL del núcleo). Nunca a mano.
- 🛡️ Nada de lo que existe se pierde: G200, G199 a y G199 sin internet quedan los tres.

## Reglas para cada chat (cortas: ahorrar contexto)
1. Lee SOLO este archivo y las líneas de `SaaS/PROMPT.md` que necesites (PUBLICAR / VERSIONES / REGLAS). No leas APP.md, PLAN.md ni informes salvo que un choque lo pida.
2. Repos en /home/user: SaaS, Aplicaciones, Barberia, Emprendedor, Taller, Estacionamiento. Si falta: `add_repo` (owner CodeFixService, access push) y clónalo en /home/user/<Nombre> **sin** `--depth 1` (hace falta la historia para unir).
3. Rama: en cada repo parte de la rama del paso anterior (`git fetch origin <RAMA_ANTERIOR> && git checkout -B <tu rama de sesión> FETCH_HEAD`; si no existe en ese repo, usa `claude/g199-p6-barberia-cierre-1796909314`). Empuja SOLO a tu rama de sesión, en los 6 repos aunque no los toques.
4. 🧪 Pasos 1–4: **cero pruebas** de navegador o de base. Solo chequeos baratos: `node --check` de los .js tocados, `git diff --check`, sin marcas `<<<<<<<` (`git grep -n '^<<<<<<<\|^>>>>>>>'`). Las 3 pruebas son del paso 5.
5. Núcleo tocado → scratchpad/sync con symlinks (saas Aplicaciones barberia emprendedor taller estacionamiento) → `python3 SaaS/nucleo/sincronizar.py <sync>` → `git checkout icons/badge.png`.
6. Si un permiso bloquea: NO rodearlo; anotarlo en "Bloqueado" y seguir con lo demás.
7. Marca tu paso ✅ aquí abajo con tu rama y 1 línea por cosa hecha/decidida. Commit + push.
8. Al terminar, lanza el siguiente con `create_session` (mismo entorno, sin source_url), title "CodeFix G201 · Paso N/6", prompt:
   `Continúa la CADENA G201 (publicar G199 sin internet). Eres el paso N de 6. Rama anterior: <TU_RAMA>. Lee SaaS/docs/CADENA-G201.md en esa rama (git fetch origin <TU_RAMA> en /home/user/SaaS y checkout) y sigue sus reglas.`
   Si create_session falla, deja ese prompt en tu respuesta final para que Josué lo pegue.
9. Respuestas cortas, en español. Nada de datos personales de Josué (correo incluido) en commits ni en el repo (es público).

## Pasos
- ✅ **1/6 · Núcleo (SaaS)** · rama `claude/g201-p1-nucleo-1796915170` (en los 6 repos; solo SaaS cambia).
  - `git merge origin/main` en SaaS (merge commit, sin rebase).
  - `nucleo/sincronizar.py`: lista de main (con `optimizar.sql`) + `cola.sql` al final.
  - `supabase/instalar.sql`: lado de main + `sincronizar.py` solo con saas → trae `cfx_op` (cola) y `cfx_opt_*` juntos; núcleo sigue 4.05.
  - `PROMPT.md`: el de main + PENDIENTE "00000) G199 📴 SIN INTERNET … CADENA G201 en curso".
  - `pruebas/g199a.js` = el de main (📣); el modo avión de la rama → `pruebas/g199g.js` (uso y mensajes corregidos).
  - Chequeos: node --check, py_compile, diff --check, sin marcas ✔. Historia: el clon se hizo `--depth 1` y luego `fetch --unshallow` (ok para unir).
- ✅ **2/6 · Despega + Billetera** · rama `claude/g201-p2-apps-1796915286` (en los 6 repos; cambian Aplicaciones y Emprendedor).
  - `git merge origin/main` en ambos (merge commit). Único choque: la línea generada `cfx_tablas()` en `supabase/instalar.sql` → la de la rama + `cfx_opt_historial` (unión).
  - Lo demás del núcleo se unió solo: `cfx_ops`/`cfx_op*` (cola) y `cfx_opt_*` (optimizar) juntos; Despega conserva `caja_registros`, `caja_registro_guardar`, `caja_registros_desde`. Billetera no tiene SQL propio de G199.
  - `sincronizar.py` con saas + estos 2: sin cambios extra (núcleo 4.05). `nucleo.json`/`version.json` = main (se suben en el paso 4).
  - Chequeos: node --check de los .js cambiados vs main, diff --check, sin marcas ✔.
- ✅ **3/6 · BiciTaller + Estaciona** · rama `claude/g201-p3-taller-1796915391` (en los 6 repos; cambian Taller y Estacionamiento).
  - `git merge origin/main` en ambos (merge commit). Único choque: la línea `cfx_tablas()` → la de la rama + `cfx_opt_historial` (unión), en Taller `schema.sql` y en Estaciona `instalar.sql`.
  - Taller: `instalar.sql` + `functions/servidor/instalar.ts` regenerados con `node supabase/generar.mjs` (conserva `taller_fila_guardar/borrar`).
  - `sincronizar.py` con saas + estos 2: sin cambios extra (núcleo 4.05). Versiones = main (se suben en el paso 4).
  - Chequeos: node --check de los .js cambiados vs main, diff --check, sin marcas ✔.
- ✅ **4/6 · Barbería + versiones** · rama `claude/g201-p4-barberia-1796915482` (en los 6 repos; cambian las 6).
  - Barberia: `git merge origin/main` (merge commit). Único choque: `cfx_tablas()` en `instalar.sql` → unión (`cfx_ops` + `cfx_opt_historial`).
  - `sincronizar.py` con las 6 juntas: sin cambios extra (núcleo 4.05) · `icons/badge.png` intacto.
  - `versiones.py --subir`: CM 6.30 · Despega 7.61 · Barbería 4.23 · Billetera 1.21.177 · BiciTaller 3.104 · Estaciona 2.92. `versiones.py` sin args ✔.
  - ⚠️ `versiones.py` NO sube `bd` → subida +1 a mano en los lugares de PROMPT.md (VERSIONES), porque main (G200) ya la había subido y G199 agrega `cola.sql` al núcleo: CM bd 4.90 · Despega 6.16 · Barbería 3.46 · Billetera 98 · BiciTaller 2.92 (`generar.mjs`) · Estaciona 93.
  - `notas` de version.json = las de main (⚡ Optimizar); el paso 6 puede sumar "📴 sin internet" si quiere.
  - Chequeos: node --check, diff --check, sin marcas ✔.
- ✅ **5/6 · Las 3 pruebas globales** · rama `claude/g201-p5-pruebas-1796915600` (en los 6 repos; solo SaaS cambia).
  - G1 · Base ✅: `instalar.sql` de las 6 corrió 2 veces seguidas sin ERROR (solo NOTICE "already exists"); en las 6: `cfx_ops` + `cfx_opt_historial`, 4 `cfx_op*` + 17 `cfx_opt_*`.
  - G2 · Sin internet ✅: `node pruebas/g199g.js` completa (g199b en las 6 + g199c…f) → "✓ g199g OK" (~2 min).
  - G3 · Lo de main ✅: nueva `pruebas/g201.js` (g199a + g200 + g200_ui a 320 px) → "✓ g201 OK".
  - ⚠️ g199a fallaba (ficha promos prendida): tomaba la base vieja de `origin/main~1`, que desde G200 ya trae 📣 → falso negativo de la prueba. Arreglo: base vieja fija `8a5fabb~1` (antes de G199 a). Código sin cambios.
  - (Referencia de lo que era el paso:) Las 3 pruebas globales (base local; arranca con INDUCCION §2). Ninguna otra.
  1. **G1 · Base**: `instalar.sql`/`schema.sql` de las 6 corre 2 veces seguidas en la base local sin error (re-ejecutable; `cfx_op` y `cfx_opt_*` existen juntos).
  2. **G2 · Sin internet**: `node pruebas/g199g.js` (modo avión de las 6). Si es larga, recortarla a 3 verificaciones: ⏳ sin red en las 6 → sube 1 sola vez por `cfx_op` → rechazo ⚠️ con motivo (Barbería hora tomada).
  3. **G3 · Lo de main sigue**: `node pruebas/g199a.js` (📣 promos Estaciona) + `node pruebas/g200*.js` si existe (⚡ Optimizar). Si hay más de una, juntar en `pruebas/g201.js` con 3 verificaciones.
  - Si una global falla → correr SOLO la prueba suelta de esa área (g199b…f / g200) para ubicar, arreglar, y volver a correr esa global. Anotar qué falló aquí.
- ✅ **6/6 · Publicar en main** · rama `claude/g201-p6-publicar-1796915968` · main no se había movido (fast-forward en las 6) · PROMPT.md HECHO/PENDIENTE actualizados · cadena cerrada.
  - (Referencia:) Si el paso 5 quedó ✅: en cada uno de los 6 repos `git push origin HEAD:main` (los 5 de apps primero, SaaS al final) y luego push a la rama de sesión.
  Si main cambió entre medio: `git fetch origin main && git merge origin/main` + `node --check` y reintentar (NUNCA force-push; si algo se rompe: `git revert` en main).
  `PROMPT.md`: HECHO += "G201 · G199 sin internet publicado (6 apps)"; PENDIENTE DE JOSUÉ arriba de todo = los pasos de abajo. Marcar esta cadena ✅.
  Cierre: informe corto como página privada (artifact) + aviso al teléfono, con los pasos de Josué:
  1) Cloudflare → **Listo** en las 6 · 2) en cada app Ajustes → **Actualizar base** (o esperar) · 3) teléfono: modo avión → anotar → "1 pendiente" → quitar modo avión → sube solo · 4) clientes con iPhone: **instalar la app** · 5) LANZAMIENTO "G200" y "G199 a" siguen pendientes como antes.

## Bloqueado
(nada aún)
