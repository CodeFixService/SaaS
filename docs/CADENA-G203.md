# ⛓️ CADENA G203 · Fallas nuevas del túnel (6 chats seguidos, cada uno lanza el siguiente)

Pedido de Josué (11/12/2026): revisar las fallas nuevas y arreglarlas en 6 pasos automáticos. **El paso 6 sube directo a main.**
Contexto mínimo. **5 pruebas globales en el paso 6** y nada más. Las pruebas sueltas de la base se corren solo si una global falla, y solo la de esa área.

## Fallas (leídas con `node tunel/fallas.mjs` el 11/12 03:20)
Foto: `SALIDA=<scratchpad> node SaaS/tunel/fallas.mjs foto <app> <id>` (app: saas, Aplicaciones, taller). **Mírala antes de arreglar** (3 son ↩️ "sigue fallando": el arreglo de G202 no bastó).
- Despega #24 ↩️: el **menú/botón de abajo sigue parpadeando**; tras cierto scroll hacia abajo no queda fijo. Debe quedar fijo (sin ocultar/mostrar con el scroll, o con histéresis real). Ver qué hizo G202 2/6 (`git show 7f0c4c0 --stat` en Aplicaciones/SaaS) y por qué no bastó.
- Despega #25 ↩️ (cliente /#cuenta y negocio Ajustes): la barra 🔎 Buscar **aparece debajo en cada opción** del menú de ajustes (botón ➕ y los 3 puntos). Debe salir **una sola vez, arriba** de la lista de ajustes, no repetida dentro de cada opción/ventana.
- Despega #27 (negocio, Ajustes): el texto con la **cantidad de cupos/"quiero" de los packs** se ve **cortado** → que envuelva/quepa en 320 px.
- BiciTaller #22 ↩️ (cliente /cliente/): si el **precio de la cuenta de cliente es 0** (promoción), comprar Premium se pega; con 1 funciona. Precio 0 → activar directo sin pasar por el pago (o el camino gratis que ya exista), con mensaje claro.
- CM #8 (admin /admin/): el aviso "falta razón social" no dice **dónde** ponerla (hoy va en `shared/empresa.js` / `nucleo/empresa.js`, código). Que el aviso diga exactamente dónde y, si es simple, que se pueda **escribir desde el CM** (Ajustes/Pagos) guardado en la base, usando `empresa.js` como respaldo.
- CM #9 (admin): el **botón grande ➕ del menú de abajo** en ReservaAki cambia de color según el color elegido de la app. Hacer lo mismo **en las 6 apps** (usar `var(--cfx-*)` del tema; ReservaAki como base). Si el menú es del núcleo → núcleo + sincronizar.

## Decisiones ya tomadas (no volver a preguntar)
- 🧪 **Pasos 1–5: cero pruebas** de navegador o de base. Solo chequeos baratos: `node --check` de los .js tocados, `git diff --check`, sin marcas `<<<<<<<`.
- 🧪 **Paso 6: 5 pruebas globales** (abajo) y ninguna más. Si una falla → solo la prueba suelta de esa área, arreglar, repetir esa global.
- 🗄️ SQL solo en la base local (INDUCCION §2, `./base.sh`). **NUNCA** en los Supabase de producción.
- 🔢 Versiones: UNA vez, en el paso 5, con `python3 SaaS/nucleo/versiones.py --subir <apps tocadas>` (+ `bd` solo si cambió SQL, según VERSIONES de PROMPT.md). Nunca a mano.
- 🔧 Túnel: marcar `listo` SOLO en el paso 6, después de publicar.
- 🧩 Respetar REGLAS de PROMPT.md (CFX_FILTRO para buscar, colores var(--cfx-*), 320 px y oscuro, núcleo → sincronizar.py).

## Reglas para cada chat (cortas: ahorrar contexto)
1. Lee SOLO este archivo y las líneas de `SaaS/PROMPT.md` que necesites (REGLAS / VERSIONES / PUBLICAR). No leas APP.md, PLAN.md ni informes salvo que la falla lo pida. Busca con grep, no leas archivos enteros.
2. Repos en /home/user: SaaS, Aplicaciones, Barberia, Emprendedor, Taller, Estacionamiento. Si falta: `add_repo` (owner CodeFixService, access push) y clónalo en /home/user/<Nombre> (`--depth 30` basta).
3. Rama: en cada repo parte de la rama del paso anterior (`git fetch origin <RAMA_ANTERIOR> && git checkout -B <tu rama de sesión> FETCH_HEAD`; si no existe en ese repo, parte de `origin/main`). Empuja SOLO a tu rama de sesión, **en los 6 repos aunque no los toques** (así el siguiente siempre encuentra la rama).
4. Núcleo tocado → scratchpad/sync con symlinks (saas Aplicaciones barberia emprendedor taller estacionamiento) → `python3 SaaS/nucleo/sincronizar.py <sync>` → `git checkout icons/badge.png`.
5. Si un permiso bloquea o una falla no se entiende sin preguntar: NO rodearlo; anotarlo en "Bloqueado" y seguir con lo demás.
6. Marca tu paso ✅ aquí abajo con tu rama y 1 línea por falla (qué archivo/qué cambió). Commit + push.
7. Al terminar, lanza el siguiente con `create_session` (mismo entorno, sin source_url), title "CodeFix G203 · Paso N/6", prompt:
   `Continúa la CADENA G203 (fallas nuevas del túnel). Eres el paso N de 6. Rama anterior: <TU_RAMA>. Lee SaaS/docs/CADENA-G203.md en esa rama (git fetch origin <TU_RAMA> en /home/user/SaaS y checkout) y sigue sus reglas.`
   Si create_session falla, deja ese prompt en tu respuesta final para que Josué lo pegue.
8. Respuestas cortas, en español. Nada de datos personales de Josué (correo incluido) en commits ni en el repo (es público).

## Pasos
- ✅ **1/6 · Despega: barra fija + texto de packs** · rama `claude/g203-paso1-despega` (en los 6 repos)
  - #24: `Aplicaciones/shared/config.js` → `window.CFX_BARRA_FIJA = true` (el núcleo `barra.js` ya lo respeta: la barra de abajo de Despega ya no se esconde/aparece con el scroll → no parpadea). Núcleo sin cambio de conducta en las otras apps.
  - #27: núcleo `equipos.js` (chips +1/+3/+5 "Para partir/Más elegido/Equipo grande"): botón en columna (número arriba, texto abajo), padding 6px 4px, sin cortar palabras → cabe en 320 px. Sincronizado a las 6 (núcleo 4.05).
- ✅ **2/6 · Despega: buscar una sola vez** · rama `claude/g203-paso2-buscar` (en los 6 repos)
  - #25: núcleo `ayuda.js` (menú en páginas de CFX_MENU): la barra 🔎 va UNA vez arriba de las pestañas (Tu tienda/Tu plan/Ajustes), ya no dentro de cada página ni bajo el menú. Opción nueva `buscar: nodo` (mueve ese buscador ahí) o solo `buscarEn` → barra CFX_BUSCAR propia "Buscar en ajustes…". `Aplicaciones/index.html`: cliente → su buscador universal `#busUni` sube arriba del menú; negocio (Ajustes) → barra propia. Sincronizado a las 6 (núcleo 4.05, sin subir versiones: paso 5).
- ✅ **3/6 · BiciTaller: Premium a $0** · rama `claude/g203-paso3-bici` (en los 6 repos)
  - #22: causa → con precio cliente 0 `planes()` quedaba vacío y `pintar()` se caía en `plan.k` (hoja pegada). Núcleo `pagos.js`: cliente con precio $0 → pantalla "🎁 Premium gratis por promoción" + botón **Activar Premium gratis** (rpc nueva, al Continuar recarga); sin precio y no cliente → mensaje claro "aún no tiene precio". **SQL nuevo** núcleo `sql/pagos.sql` → `cfx_premium_gratis()` (solo cliente, solo si mensual y anual < 1, 30 días con `cfx_dar_premium`, no suma si ya tiene > 5 días; re-ejecutable). `Taller/cliente/index.html`: el botón dice "🎁 Activar Premium gratis (promoción)" si el precio es 0. Sincronizado a las 6 (SQL en las 6 instalar.sql + Taller schema.sql/generar) → **paso 5: subir `bd` en las 6** (cambió SQL).
- ✅ **4/6 · CM: razón social** · rama `claude/g203-paso4-cm` (en los 6 repos)
  - #8: `admin/pagos.js` → aviso nuevo "**Dónde:** aquí mismo, Pagos → 🏢 Datos de tu empresa" + botón ✏️ que baja y enfoca; tarjeta nueva **🏢 Datos de tu empresa** (razón social, RUT, giro, domicilio, correo) → **Guardar en las 7 apps** (`cfx_empresa_guardar` en cada app conectada; el aviso se va al tener razón+RUT). **SQL nuevo** núcleo `sql/pagos.sql` → `cfx_empresa()` (pública) y `cfx_empresa_guardar(p)` (solo admin, valida RUT/correo; cfx_config 'empresa'; re-ejecutable). Núcleo `empresa.js`: la base manda y el archivo es respaldo (`usar(b)`, `respaldo()`, caché `cfx:empresa`); `ayuda.js` la trae al iniciar. Sincronizado a las 6 → **paso 5: subir `bd` en las 6** (cambió SQL otra vez).
- ✅ **5/6 · ➕ del color de la app en las 6 + versiones** · rama `claude/g203-paso5-mas` (en los 6 repos)
  - #9: causa → con Premium el núcleo `premium.js` pintaba el ➕ **dorado fijo** (celular y PC), por eso no seguía el color elegido; en ReservaAki se veía con el color de la app. Núcleo `premium.js`: fuera las reglas doradas del ➕ (queda `var(--brand)` de `tema.css` + degradado `--cfx-marca2` si hay; Premium se nota en la cinta dorada de arriba). `ayuda.js` `pintarCols`: el `--cfx-mas-ink` (color del +) se calcula sobre el color de la app también con Premium. Sincronizado a las 6.
  - Versiones (versiones.py --subir, las 6): CM 6.32 · Despega 7.64 · Reservaki 4.25 · Billetera 1.21.179 · BiciTaller 3.106 · Estaciona 2.94.
  - `bd` (SQL cambió en 3 y 4), a mano con Edit puntual: CM 4.91 · Despega 6.17 · Reservaki 3.47 · Billetera 99 · BiciTaller 2.94 (+ generar.mjs; version.json traía 2.92 atrasado) · Estaciona 94 (`config.js BD: 28` es el mínimo, sin tocar).
- ⬜ **6/6 · 5 pruebas globales + main + túnel** (base local; INDUCCION §2). Ninguna otra prueba.
  1. **G1 · Sintaxis**: `node --check` de todos los .js cambiados vs main en los 6 repos + `versiones.py` sin args OK.
  2. **G2 · Base**: el SQL de las apps que cambiaron SQL corre 2 veces seguidas sin ERROR (si ninguna cambió SQL: solo Taller `schema.sql`).
  3. **G3 · Despega**: `pruebas/g203.js` (Playwright, 320 px oscuro): la barra de abajo no cambia de visibilidad en un scroll largo · texto de packs sin cortar (scrollWidth ≤ clientWidth) · 🔎 aparece 1 sola vez en Ajustes.
  4. **G4 · BiciTaller**: misma g203.js: Premium del cliente con precio 0 se activa y la ventana se cierra.
  5. **G5 · CM + ➕**: misma g203.js: el aviso de razón social nombra dónde ponerla · el ➕ del menú usa el color de la app (cambiar el color cambia el ➕) en 2 apps.
  Si todo ✅: en cada repo `git push origin HEAD:main` (las 5 apps primero, SaaS al final; si main se movió: `git fetch origin main && git merge origin/main`, `node --check`, reintentar; NUNCA force-push; si algo se rompe: `git revert`).
  Luego: túnel `listo` para cada falla arreglada · `PROMPT.md`: HECHO += "G203 · fallas túnel (Despega #24 #25 #27, BiciTaller #22, CM #8 #9)" y PENDIENTE DE JOSUÉ arriba = Cloudflare Listo en las apps tocadas (+ Actualizar base si hubo SQL) + revisar en el CM las fallas 🔧 y cerrarlas · marcar esta cadena ✅.
  Cierre: informe corto como página privada (artifact) + aviso al teléfono con los pasos de Josué.

## Bloqueado
(nada aún)
