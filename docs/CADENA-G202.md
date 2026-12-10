# ⛓️ CADENA G202 · Fallas nuevas del túnel (6 chats seguidos, cada uno lanza el siguiente)

Pedido de Josué (10/12/2026): revisar las fallas nuevas y arreglarlas en 6 pasos automáticos. **El paso 6 sube directo a main.**
Contexto mínimo. **Pocas pruebas: 5 globales en el paso 6** y nada más; las pruebas sueltas de la base solo si una global falla, y solo la de esa área.

## Fallas (leídas con `node tunel/fallas.mjs` el 10/12 23:15)
Foto de cada una: `SALIDA=<scratchpad> node SaaS/tunel/fallas.mjs foto <app> <id>` (app: Aplicaciones, taller, estacionamiento).
- Despega #20 ↩️ (sigue fallando): colores listos de la rueda salen **ovalados** en Despega; en las otras apps salen bien → círculos parejos en las 6 (núcleo 4.02 lo intentó).
- Despega #24: en Ajustes el botón **bajar** parpadea y se borra altiro · productos/servicios/stock/lámpara de productos en **cajón** (contraíble) · **editar en ventana emergente** sin tirar al inicio de la lista.
- Despega #25 (cliente, /#cuenta): la **barra buscar** no aparece en los ajustes.
- Despega #26 (Ajustes): **no deja copiar ni editar**; manda a crear uno nuevo en vez de editar.
- BiciTaller #20: ícono **sin vectorizar** · el **cajón de apps** al llegar al final se queda pegado (scroll debe seguir/soltar, `overscroll-behavior: contain`).
- BiciTaller #21: fotos de la orden: **máx. 2-3 por estado**, copia en el teléfono, se borran 7 días después de cerrar la orden; queda solo un resumen.
- BiciTaller #22 (cliente, /cliente/): comprar **Premium** como cliente → la ventana queda pegada, no carga.
- Estaciona #3 (cliente): al **deslizar en el mapa** cambia de pestaña del menú → en el mapa, deslizar no cambia pestaña (solo botón).
- Estaciona #4 (cliente): **GPS corrido** (marca en la avenida, no donde está) → usar `enableHighAccuracy`, `watchPosition` unos segundos y quedarse con la de mejor `accuracy`; mostrar círculo de precisión.

## Decisiones ya tomadas (no re-preguntar)
- 🧪 **Pasos 1–5: cero pruebas** de navegador o de base. Solo chequeos baratos: `node --check` de los .js tocados, `git diff --check`, sin marcas `<<<<<<<`.
- 🧪 **Paso 6: 5 pruebas globales** (abajo) y ninguna más. Si una falla → solo la prueba suelta de esa área, arreglar, repetir esa global.
- 🗄️ SQL solo en la base local (INDUCCION §2, `./base.sh`). **NUNCA** en los Supabase de producción.
- 🔢 Versiones: UNA vez, en el paso 5, con `python3 SaaS/nucleo/versiones.py --subir <apps tocadas>` (+ `bd` solo si cambió SQL, según VERSIONES de PROMPT.md). Nunca a mano.
- 🔧 Túnel: marcar `listo` SOLO en el paso 6, después de publicar (`node SaaS/tunel/fallas.mjs listo <app> <id> "qué se arregló (versión)"`).
- 🧩 Respetar REGLAS de PROMPT.md (CFX_FILTRO para buscar, colores var(--cfx-*), 320 px y oscuro, núcleo → sincronizar.py).

## Reglas para cada chat (cortas: ahorrar contexto)
1. Lee SOLO este archivo y las líneas de `SaaS/PROMPT.md` que necesites (REGLAS / VERSIONES / PUBLICAR). No leas APP.md, PLAN.md ni informes salvo que la falla lo pida. Busca con grep, no leas archivos enteros.
2. Repos en /home/user: SaaS, Aplicaciones, Barberia, Emprendedor, Taller, Estacionamiento. Si falta: `add_repo` (owner CodeFixService, access push) y clónalo en /home/user/<Nombre> (`--depth 30` basta).
3. Rama: en cada repo parte de la rama del paso anterior (`git fetch origin <RAMA_ANTERIOR> && git checkout -B <tu rama de sesión> FETCH_HEAD`; si no existe en ese repo, parte de `origin/main`). Empuja SOLO a tu rama de sesión, **en los 6 repos aunque no los toques** (así el siguiente siempre encuentra la rama).
4. Núcleo tocado → scratchpad/sync con symlinks (saas Aplicaciones barberia emprendedor taller estacionamiento) → `python3 SaaS/nucleo/sincronizar.py <sync>` → `git checkout icons/badge.png`.
5. Si un permiso bloquea o una falla no se entiende sin preguntar: NO rodearlo; anotarlo en "Bloqueado" y seguir con lo demás.
6. Marca tu paso ✅ aquí abajo con tu rama y 1 línea por falla (qué archivo/qué cambió). Commit + push.
7. Al terminar, lanza el siguiente con `create_session` (mismo entorno, sin source_url), title "CodeFix G202 · Paso N/6", prompt:
   `Continúa la CADENA G202 (fallas nuevas del túnel). Eres el paso N de 6. Rama anterior: <TU_RAMA>. Lee SaaS/docs/CADENA-G202.md en esa rama (git fetch origin <TU_RAMA> en /home/user/SaaS y checkout) y sigue sus reglas.`
   Si create_session falla, deja ese prompt en tu respuesta final para que Josué lo pegue.
8. Respuestas cortas, en español. Nada de datos personales de Josué (correo incluido) en commits ni en el repo (es público).

## Pasos
- ✅ **1/6 · Despega: colores + buscar** (rama `claude/g202-paso1-despega`)
  - #20: núcleo `ayuda.js` `.cfx-rd-rec button` → 40×40 border-box con `padding:0/margin:0/max-*/flex:0 0 40px !important` (el padding global de botones de Despega lo estiraba). Sincronizado a las 6.
  - #25: núcleo `ajustes()` nueva opción `buscarEn: ['Configuración']` (CFX_MENU.montar → perfil → ajustes) monta CFX_FILTRO arriba de esa sección; Despega `index.html` la activa solo para el cliente.
  - Original: · Despega #20 (si la causa es del núcleo, arreglarla en el núcleo y sincronizar a las 6) + #25 (buscar con CFX_FILTRO en Ajustes del cliente).
- ✅ **2/6 · Despega: Ajustes de productos** (rama `claude/g202-paso2-despega`)
  - #24 bajar: núcleo `barra.js` → al mostrar la barra a mano (asa / deslizar) se ignora el scroll 0,9 s y se toma la posición nueva (el cambio de alto la volvía a esconder: parpadeo). Sincronizado a las 6. (Supuesto: "botón bajar" = menú de abajo/asa; si era la pestañita ⌄ de arriba, revisar en el paso 6 con la foto.)
  - #24 cajones/editar: Despega `apps/caja` Productos → "Cargar muchos", "Inventario" y la nueva tarjeta "Productos y servicios" se pliegan tocando el título (se recuerda); categorías de la lista son cajones (con >6 productos, sin buscar/ordenar); Editar abre `#prodForm` como ventana emergente (`abrirEdicion/cerrarEdicion`), la lista no se mueve.
  - #26: Despega `apps/fichas` Galería → Editar abre ESE diseño con aviso "Editando «…»" + botón "Guardar cambios" (reemplaza); Copiar crea la copia altiro en la Galería ("… (copia)") en vez de abrir el editor como nuevo.
  - Original: · #24 (botón bajar estable, cajones contraíbles, editar en ventana emergente sin volver al inicio) + #26 (copiar y editar abren el existente, no uno nuevo).
- ✅ **3/6 · BiciTaller: ícono, cajón, Premium** (rama `claude/g202-paso3-taller`)
  - #20 ícono: núcleo `ingreso.js` → "🎒 Trae" usa ícono SVG `bolsa` y los estados de "Cómo llega" (⬜✅🔧⚠️) pasan a SVG (`ESTADOS[i][2..3]`). La foto era el formulario de ingreso, no el cajón de apps.
  - #20 cajón: núcleo `ui.js` `.cj-cuerpo` → `overscroll-behavior-y:auto` (antes `contain`: justo eso lo dejaba pegado al final; Josué pide que al terminar la lista siga bajando la página). Sincronizado a las 6.
  - #22: núcleo `pagos.js` `abrir()` → botón Cerrar desde "Cargando…", atrás/Esc cierra mientras carga, tope 15 s con error claro + Reintentar. Taller `cliente/index.html` → Plan muestra "Cargando planes…", tope 12 s, "Hazte Premium" sube arriba. (Causa exacta no reproducida sin navegador: revisar en G4.)
  - Original: · #20 (ícono en SVG; cajón de apps con `overscroll-behavior: contain` y que no quede pegado; si el cajón es del núcleo → núcleo + sincronizar) + #22 (ventana Premium del cliente: ver por qué queda pegada; si depende de pago externo, que muestre error claro y se pueda cerrar).
- ✅ **4/6 · BiciTaller: fotos de la orden** (rama `claude/g202-paso4-taller`) · **cambió SQL** (Taller → paso 5: subir también `bd`)
  - #21 máx.: `schema.sql` `taller_foto_subir` → 3 por tipo (llegada/entrega/daño; antes 4/2/12) y no deja subir en órdenes cerradas hace >7 días. `taller.js`: ingreso `fotos: 3`, botones hasta 3, texto nuevo.
  - #21 copia: `taller.js` `copiaFoto()` descarga cada foto subida (llegada, entrega, daño, ingreso) al teléfono; casilla "📲 Guardar copia en mi teléfono" (se recuerda, `tl_foto_copia`).
  - #21 borrar + resumen: nueva columna `reservas.fotos_resumen`; `limpiar('fotos'|'todo'|'auto')` (corre a las 4 AM vía `tareas_periodicas`) guarda el conteo y borra las fotos de órdenes cerradas hace >7 días. Las fotos de orden están en la base (base64), no en Storage: se borran con DELETE, sin API de Storage. Resumen visible en la orden del taller y en `/r/` del cliente. `generar.mjs` corrido (instalar.sql/ts).
  - Original: · #21 (máx. 3 fotos por estado; copia local en el teléfono; borrar fotos de Storage 7 días tras cerrar la orden con la API de Storage, dejando resumen).
- ✅ **5/6 · Estaciona: mapa + GPS + versiones** (rama `claude/g202-paso5-estaciona`)
  - #3: núcleo `barra.js` → el gesto de cambiar pestaña ignora toques dentro de `.leaflet-container`, `.maplibregl-map` y `.cfx-mapa` (los mosaicos son `<img>`/divs, no `canvas`: por eso pasaba). Sincronizado a las 6.
  - #4: Estaciona `js/mapa.js` nueva `Mapa.ubicarPreciso()` (enableHighAccuracy, `watchPosition` hasta 8 s o ±15 m, se queda con la mejor `accuracy`, maximumAge 0); "Cerca de mí" muestra círculo de precisión azul y avisa si queda >60 m. `js/app.js` botón 📍 del formulario de publicar usa lo mismo.
  - Versiones (versiones.py --subir las 6): Despega 7.62 · CM 6.31 · Barbería 4.24 · Billetera 1.21.178 · BiciTaller 3.105 (+ bd 2.93: schema.sql l.15 + config.js + generar.mjs) · Estaciona 2.93.
  - Original: · #3 (deslizar dentro del mapa no cambia de pestaña) + #4 (GPS preciso). Luego **versiones UNA vez** en todas las apps tocadas en 1–5.
- ✅ **6/6 · 5 pruebas globales + main + túnel** (rama `claude/g202-paso6-main`, todo en main)
  - G1 ✅ `node --check` de los .js cambiados en los 6 repos (41) + `versiones.py` al día. G2 ✅ Taller `instalar.sql` + `schema.sql` 2 veces sin ERROR (`fotos_resumen` creada).
  - G3 ✅ `pruebas/g202.js`: rueda 40×40 (18 círculos) · Editar abre «Producto 9» en ventana · 🔎 en Ajustes del cliente. **Arreglo nuevo**: la ventana de Editar salía fuera de pantalla (la vista `.view` tiene `transform` → `position:fixed` relativo a ella); `apps/caja` agrega `.view.con-modal { transform:none }` mientras está abierta → Despega 7.63.
  - G4 ✅ 3 fotos de llegada entran, la 4ª «Máximo 3 fotos» · Premium del cliente abre la ventana de pago con contenido y Esc la cierra.
  - G5 ✅ deslizar en el mapa deja `#/` (con el `barra.js` viejo cambiaba a `#/reservas`: la prueba distingue).
  - main: 5 apps y SaaS sin force-push · túnel: las 9 fallas en 🔧 listo · PROMPT.md HECHO/PENDIENTE al día.
  - Original: **6/6 · 5 pruebas globales + main + túnel** (base local; INDUCCION §2). Ninguna otra prueba.
  1. **G1 · Sintaxis**: `node --check` de todos los .js cambiados vs main en los 6 repos + `versiones.py` sin args OK.
  2. **G2 · Base**: el SQL de las apps que cambiaron SQL corre 2 veces seguidas sin ERROR (si ninguna cambió SQL: solo Taller `schema.sql`).
  3. **G3 · Despega**: `pruebas/g202.js` (Playwright, 320 px oscuro) con 3 verificaciones: colores circulares (ancho = alto) · editar producto abre el existente en ventana · buscar visible en Ajustes del cliente.
  4. **G4 · BiciTaller**: misma g202.js: la 4ª foto en un estado se rechaza + Premium del cliente no queda pegado.
  5. **G5 · Estaciona**: misma g202.js: deslizar en el mapa no cambia de pestaña.
  Si todo ✅: en cada repo `git push origin HEAD:main` (las 5 apps primero, SaaS al final; si main se movió: `git fetch origin main && git merge origin/main`, `node --check`, reintentar; NUNCA force-push; si algo se rompe: `git revert`).
  Luego: túnel `listo` para cada falla arreglada · `PROMPT.md`: HECHO += "G202 · fallas túnel (Despega #20 #24 #25 #26, BiciTaller #20 #21 #22, Estaciona #3 #4)" y PENDIENTE DE JOSUÉ arriba = Cloudflare Listo en las apps tocadas (+ Actualizar base si hubo SQL) + revisar en el CM las fallas 🔧 y cerrarlas · marcar esta cadena ✅.
  Cierre: informe corto como página privada (artifact) + aviso al teléfono con los pasos de Josué.

## Bloqueado
(nada aún)
