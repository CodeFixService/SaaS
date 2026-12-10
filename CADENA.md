# ⛓️ CADENA G198 · Fallas del túnel (6 chats seguidos, cada uno lanza el siguiente)

Pedido de Josué (10/12/2026): agrupar las fallas del túnel en 6 partes parejas (sin pisarse en el código), un chat por parte para optimizar contexto, y en la última **publicar todo directo en main**.
Fuente: `node SaaS/tunel/fallas.mjs` (15 abiertas el 10/12; la llave del túnel ya la pone el proxy: no pedirla).
Ya hecho antes de la cadena: Despega #20 (colores ovalados en la rueda) → núcleo 4.02, en main, 🔧 listo.
Cadena anterior (formato y lecciones): `docs/CADENA-G196.md`.

## Reglas para cada chat
1. Lee primero `SaaS/PROMPT.md` (reglas del proyecto) y este archivo. Lee SOLO el APP.md del repo que tocas. NO releas lo que no necesitas.
2. Repos en /home/user: SaaS, Aplicaciones, Barberia, Emprendedor, Taller, Estacionamiento. Si falta alguno: `add_repo` (owner CodeFixService, access push) y clónalo en /home/user/<Nombre>.
3. Rama: parte del trabajo de la parte anterior: en CADA repo `git fetch origin <RAMA_ANTERIOR> && git checkout -B <tu rama de sesión> FETCH_HEAD` (si no existe en ese repo, usa main). Empuja SOLO a tu rama de sesión (en los 6 repos, aunque no los toques, así la siguiente parte encuentra todo). **Main SOLO en la parte 6.**
4. Haz SOLO tu parte. Por falla: `node SaaS/tunel/fallas.mjs` (y `foto <app> <id>` si hay 📷) → arreglar → g198a.js, g198b.js… (una letra por parte) que FALLE con lo viejo → si tocaste núcleo/SQL: sincronizar.py + `git checkout icons/badge.png`. NO subas versiones (lo hace la parte 6). Commit + push. Marca tu parte ✅ aquí abajo con tu rama y 1 línea por falla (qué se hizo / qué se decidió). Mejora ambigua: decide lo más simple y útil que respete PROMPT.md y anótalo (Josué lo revisa al final). Si un permiso lo bloquea: NO lo rodees; anótalo en "Bloqueado".
5. 🛡️ Nada de lo que existe se pierde. 320 px y oscuro. NUNCA confirm/alert de Chrome. Reglas G186/G194/G195 (CFX_CAJON, CFX_VENTA, módulos por fichas).
6. Al terminar, lanza el siguiente chat con `create_session` (mismo entorno, sin source_url), title "CodeFix G198 · Parte N/6", prompt:
   `Continúa la CADENA G198. Eres la parte N de 6. Rama anterior: <TU_RAMA>. Lee SaaS/CADENA.md en esa rama (git fetch origin <TU_RAMA> en /home/user/SaaS y checkout) y sigue sus reglas.`
   Si create_session falla, escribe en tu respuesta final el prompt exacto para que Josué lo pegue en un chat nuevo.
7. Respuestas cortas, en español. Nada de datos personales de Josué en commits ni textos públicos.

## Partes (agrupadas por zona de código para no pisarse)
- ✅ **1/6 · Núcleo visual (ayuda.js / barra.js / tema.css)** · rama `claude/g198-parte1-1796872775` · prueba g198a.js (sin base; falla con lo viejo: 10 ✗) · g156, g185 y g91g_tienda OK · **Núcleo cambió (iconos.js, tema.css, carga.js, ayuda.js; sincronizado a las 6) → parte 6: subir núcleo.** Sin SQL. BiciTaller (taller.js, app.css) cambió → subir BiciTaller.
  - BiciTaller #18 + Estaciona #1 (globos): iconos.js marca `.cfx-cero` todo `.badge/.num/.cfx-badge` cuyo texto es 0 y tema.css lo oculta (arriba y en la barra, en las 6, también al cambiar el número en vivo). `.pill` no se toca (ahí un 0 es dato, p. ej. stock); `data-cfx-cero` deja ver el 0 si algún día se quiere.
  - Despega #21: carga.js (en el `<head>` de las 6) guarda y repone ANTES del primer cuadro los colores a tu gusto + 2º color + clases cfx-col-* (antes solo el color principal) · ayuda.js: el degradado se aplica en el mismo cuadro del cambio de color y, al navegar/tocar menús, solo sobre lo nuevo/cambiado y al tiro (antes esperaba 150 ms con el color liso → parpadeo).
  - CM #5 (la foto es BiciTaller → Repuestos): el número de stock va en su propia columna a la izquierda, círculo de 32 px centrado en la fila, igual en todas (antes se pegaba al nombre y bajaba de línea con nombres largos).
- ✅ **2/6 · Arreglos puntuales por app (sin núcleo si se puede)** · rama `claude/g198-parte2-1796873261` · prueba g198b.js (sin base; falla con lo viejo: 21 ✗) · g198a, g186, g189, g196b, g196c OK · **Núcleo cambió (ui.js: CFX_CAJON busca también en `extra`; vitrina.js: horarioEstado; sincronizado a las 6) → parte 6: subir núcleo.** Sin SQL. Apps tocadas → subir: **Despega** (core.js, caja/app.js, catalogo, index.html, t/) y **BiciTaller** (r/index.html, app.css).
  - BiciTaller #16: r/index.html: cuadros de la revisión de ancho mín. 170 px (1 columna en teléfono chico), el estado baja entero si no cabe y los nombres no se parten letra a letra (tema.css del núcleo pone overflow-wrap:anywhere; se anula solo ahí).
  - BiciTaller #17: app.css `h2.grow, h3.grow` (flex 1 1 200px, corte por palabras): el título "📋 Ingreso de la bici" se lee entero y los botones Completar / Orden de trabajo bajan a otra fila cuando no caben. Vale para todo título con botones al lado.
  - Despega #14: Core.codBuscar(código) = el código con y sin ceros ("00025 25 …"); se usa en Caja (cajón de vender, lista, inventario, productos), tienda pública t/, catálogo del cliente (antes no buscaba por código) y buscador universal (antes tampoco). Núcleo: CFX_CAJON busca también en `extra` (no se ve). Decisión: los códigos solo los tienen productos "Mostrar en mi catálogo" (así era).
  - Despega #23: vitrina.js (núcleo, tienda pública y catálogo): con "Abierto" y horario que se entiende → Abierto · Cierra pronto · en N min (≤ 10) · Cerrado ahora · Abre pronto · en N min (≤ 10), hora de Chile, se pone al día cada 30 s. Cerrado a mano y vacaciones mandan; horario escrito que no se entiende = "Abierto" como antes.
  - BiciTaller #16 (revisión con ✓ verdes: texto corrido/cortado) y #17 (Ingreso / Orden / Ingreso de bici cortados): que se lea en cualquier pantalla (320 px → PC).
  - Despega #14 ↩️: el código del producto (ej. "0025" o "25") no se encuentra en los buscadores: que TODOS los buscadores (Caja, vitrina, catálogo, CFX_BUSCAR/CFX_FILTRO) lo encuentren, con o sin ceros.
  - Despega #23: indicador de la tienda según su horario: Abierto · Cierra pronto (≤ 10 min) · Cerrado · Abre pronto (≤ 10 min antes).
- ✅ **3/6 · Mi plan universal (núcleo premium.js / modulos.js)** · rama `claude/g198-parte3-1796874002` · prueba g198c.js (sin base; falla con lo viejo) · g198a y g198b OK · g196b necesita base (pg) → correr en la parte 6 · **Núcleo cambió (premium.js: CFX_PLAN; modulos.js: texto por palabras; sincronizado a las 6) → parte 6: subir núcleo.** Sin SQL. Apps tocadas → subir: **Despega** (index.html), **Barbería** (shared/perfil.js), **Billetera** (js/app.js), **BiciTaller** (taller/taller.js), **Estaciona** (js/app.js).
  - Despega #22 + #19 ↩️ + BiciTaller #19: nuevo `CFX_PLAN.pintar(el, o)` (premium.js) = "Mi plan" igual en las 5 apps con la maqueta BiciTaller/Billetera: 1) Tu plan (Gratis · Premium activo · Prueba) con hasta cuándo, ⏳ pago en revisión/rechazado y 📊 Tu uso (barras) · 2) Planes: Gratis y Premium lado a lado (uno bajo otro en teléfono), precio de cfx_pago_estado, "✓ Tu plan" y botón Pasar a / Renovar (o "Pídele al dueño") · tabla Free/Premium plegable si la app la tiene (Billetera, Estaciona) · 3) 🧩 Módulos abajo: packs + cada módulo suelto (CFX_MODULOS_TIENDA, solo dueño). Cada app pone sus datos (límites, beneficios del CM). Lo propio se conserva debajo: Billetera (soporte, invita), Barbería (🎁 probar, WhatsApp), Estaciona (key), Despega (pagos, key y su bloque 🧩 Módulos de siempre).
  - Texto cortado: tema.css pone overflow-wrap:anywhere; en `.cfxp` y `.cfxm` (tienda de módulos) se corta solo por palabras → nada letra a letra en ninguna sección ni ancho (320/384/1280 px probados).
  - Decisiones: Despega no muestra "Tu uso" (no hay conteos a mano; los límites Free van en la lista). Clientes de Despega/Barbería ven el mismo formato con sus precios/beneficios de cliente, sin Módulos. Las entradas 🧩 Módulos sueltas de cada app quedan como estaban (nada se pierde).
- ⬜ **4/6 · Módulos y precios (CM → 🧩 Módulos, fichas G195)**
  - BiciTaller #12 ↩️: el módulo 🎟️ Puntos y premios no se deja prender: revisar el flujo de prender (CM → Módulos y en la app) y arreglarlo para cualquier módulo.
  - CM #6: comunicar bien los planes: todos parten Free; los módulos por ahora gratis (después mensuales); comprar el pack completo de módulos incluye Premium gratis; cada negocio ve claro qué usa y qué paga. Sin precios 0 (G195).
- ⬜ **5/6 · Caja universal (núcleo, módulo nuevo)**
  - Billetera #20: apertura y cierre de caja como módulo universal del núcleo para Despega, Billetera, BiciTaller y Estaciona (Barbería si aplica). Arreglar el bug: después de cerrar no deja abrir (queda siempre en "Cerrar caja"). Ficha en el registro G195. Lo que hoy existe en cada app se migra, no se pierde.
- ⬜ **6/6 · Un solo lugar + Estaciona mapa + CIERRE**
  - CM #7: referidos y ajustes repetidos entre apps → un solo lugar (el que manda); quitar duplicados sin perder datos. Anotar cada decisión.
  - Estaciona #1 (parte mapa): carga más rápida (diferir, caché de teselas, sin trabajo repetido), estilo tipo Google Maps con teselas gratis.
  - CIERRE: versiones.py --subir en las apps tocadas · bd de las que cambiaron SQL · núcleo +1 y sincronizar · notas de version.json · PLAN/LANZAMIENTO/APP.md · todas las g198* y pruebas vecinas OK · **publicar DIRECTO EN MAIN en los 6 (OK de Josué del 10/12)** · cada falla → `fallas.mjs listo`.

## Bloqueado
(nada)
