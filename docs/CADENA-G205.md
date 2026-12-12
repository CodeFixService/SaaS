# ⛓️ CADENA G205 · Módulos al núcleo (G199 b, d, e, f) + 5 pruebas universales (6 chats seguidos)

Pedido de Josué (12/12/2026): seguir el ORDEN de `SaaS/PROMPT.md`; Turnstile y la venta de módulos quedan al final (los hace Josué). Dividir en 6 pasos que se lanzan solos; **el paso 6 sube directo a main**. Pruebas: **5 pruebas universales** (abajo), no pruebas exhaustivas.
Estado al empezar: túnel sin fallas nuevas (12/12: solo Despega #28 y BiciTaller #22 en 🔧 Lista, esperando a Josué). main = G204 (núcleo 4.06).
Fuente de los bloques: `SaaS/docs/MODULOS.md` §4. Formato/lecciones: `docs/CADENA-G203.md`.

## Decisiones ya tomadas (no volver a preguntar)
- 🧩 Núcleo primero: motor en `SaaS/nucleo/` (sql + js) → gancho por app (`cfx_<x>_app`, opcional con `to_regprocedure`) → ficha al final de la lista G195 de cada app (`cfx_modulos_fichas`), **llega APAGADO** al precio general. Nada a mano en código (REGLA G195).
- 🛡️ Unir módulos SIN perder datos ni links: lo viejo de cada app sigue leyéndose (vista/migración re-ejecutable `insert … on conflict do nothing`); nunca `drop table` de datos. Ante la duda: dejar lo viejo y anotar.
- 🧪 Pasos 1–5: cero pruebas de navegador. Solo chequeos baratos: `node --check` de los .js tocados, `git diff --check`, sin marcas `<<<<<<<`, y el SQL tocado corrido 2 veces en base local (INDUCCION §2) si el entorno lo permite. Cada bloque deja su `pruebas/g205<letra>.js` (máx. 3 verificaciones que FALLEN con lo viejo) **sin correrlo** (lo corre el paso 6 dentro de U5).
- 🗄️ SQL solo en base local. **NUNCA** en los Supabase de producción.
- 🔢 Versiones: UNA vez, en el paso 5, con `python3 SaaS/nucleo/versiones.py --subir <apps tocadas>` + `bd` (cambió SQL del núcleo → las 6) según VERSIONES de PROMPT.md. Nunca a mano el version.json solo.
- Bloque que no cabe en su paso: dejar lo hecho funcionando, anotar lo que falta en "Pendiente" y seguir (no alargar el chat).

## 🧪 Las 5 pruebas universales (U1–U5) · se corren en el paso 6 y desde ahora en TODO cierre de bloque
Script: `SaaS/pruebas/universales.js` (lo crea el paso 6; uso `node universales.js [U1..U5] [gNNN.js…]`). Si una falla → solo la prueba suelta de esa área, arreglar, repetir esa universal. Nada más.
- **U1 🧾 Código**: en los 6 repos, `node --check` de todo .js cambiado vs `origin/main` (`.ts` con `node --experimental-strip-types --check`), `git diff --check`, sin `<<<<<<<`, y `python3 SaaS/nucleo/versiones.py` (sin argumentos) sin diferencias.
- **U2 🗄️ Base**: el SQL de las 6 (instalar.sql; BiciTaller schema.sql) corre 2 veces seguidas en base local sin ERROR (re-ejecutable) y las funciones nuevas existen.
- **U3 🚪 Arranque**: las 6 apps abren a 320 px en oscuro sin errores de consola ni de página, con el ingreso visible.
- **U4 🔑 Entrar y recorrer**: ingreso en las 6 (como `g66.js`) y tocar cada pestaña del menú de abajo: cero errores JS y ninguna pantalla vacía o caída.
- **U5 🆕 Lo nuevo**: las `gNNN.js` del cambio (aquí `g205a.js`…`g205e.js`), cada una con máx. 3 verificaciones.

## Reglas para cada chat (cortas: ahorrar contexto)
1. Lee SOLO este archivo y las líneas de `SaaS/PROMPT.md` que necesites (REGLAS / VERSIONES / PUBLICAR). APP.md solo del repo que tocas y solo con grep. Busca con grep, no leas archivos enteros.
2. Repos en /home/user: SaaS, Aplicaciones, Barberia, Emprendedor, Taller, Estacionamiento. Si falta: `add_repo` (owner CodeFixService, access push) y `git clone --depth 30` en /home/user/<Nombre>.
3. Rama: en cada repo parte de la rama del paso anterior (`git fetch origin <RAMA_ANTERIOR> && git checkout -B <tu rama de sesión> FETCH_HEAD`; si no existe en ese repo, parte de `origin/main`). Empuja SOLO a tu rama de sesión, **en los 6 repos aunque no los toques**. **Main SOLO en el paso 6.**
4. Núcleo tocado → scratchpad/sync con symlinks (saas Aplicaciones barberia emprendedor taller estacionamiento) → `python3 SaaS/nucleo/sincronizar.py <sync>` → `git checkout icons/badge.png` en cada repo.
5. Si un permiso bloquea o algo no se entiende sin preguntar: NO rodearlo; anotarlo en "Bloqueado" y seguir.
6. Marca tu paso ✅ aquí abajo con tu rama y 1 línea por cosa hecha (archivo/qué cambió). Commit + push.
7. Al terminar, lanza el siguiente con `create_session` (mismo entorno, sin source_url), title "CodeFix G205 · Paso N/6", prompt:
   `Continúa la CADENA G205 (módulos al núcleo + 5 pruebas universales). Eres el paso N de 6. Rama anterior: <TU_RAMA>. Lee SaaS/docs/CADENA-G205.md en esa rama (git fetch origin <TU_RAMA> en /home/user/SaaS y checkout) y sigue sus reglas.`
   Si create_session falla, deja ese prompt en tu respuesta final para que Josué lo pegue.
8. Respuestas cortas, en español. Nada de datos personales de Josué (correo incluido) en commits ni en el repo (es público).

## Pasos
- ✅ **0 · Plan** · rama `claude/g205-cadena` (solo SaaS): este archivo + PROMPT.md (ORDEN y 5 pruebas universales).
- ✅ **1/6 · G199 b 🧮 contador: motor al núcleo** · rama `claude/g205-paso1` (las 6):
  - `nucleo/sql/contador.sql`: tabla `cfx_contador` (negocio, token) + `cfx_contador_estado()`, `cfx_contador_link(bool)` (solo dueño, módulo `contador`), `cfx_contador_ver(token, mes)` público → gancho `cfx_contador_app(negocio uuid, mes date)` → `{negocio, caja:[{tipo,categoria,total,n}], cobros:[{t,v}], filas:[…]}`.
  - `nucleo/contador.js` (`CFX_CONTADOR`): página pública sola en `<main id="contador">` con `?t=` (usa `LC.rpc` o crea cliente anónimo con LC/CFX/BARB/BT/EST_CONFIG) + `CFX_CONTADOR.panel(zona, {rpc, base})` para el dueño.
  - `sincronizar.py`: `contador.sql` en el SQL común; `contador.js` en OPCIONAL de emprendedor (reemplaza `js/contador.js`, mismos ids).
  - Billetera `instalar.sql`: copia re-ejecutable `negocios.contador_token → cfx_contador` (on conflict do nothing; la columna NO se borra), gancho `cfx_contador_app` con su caja/fiado/abonos/por cobrar, `contador_link`/`contador_ver` quedan como atajos al núcleo (links viejos siguen abriendo).
  - SQL de las 6 corrido 2 veces en base local sin ERROR. `pruebas/g205a.js` (3 verificaciones) sin correr.
  - Para el paso 2: cada app necesita su página `contador/index.html` (como la de Billetera: config.js + vendor/supabase.js + `<main id="contador">` + contador.js; `contador/` ya está en SALTAR) + `contador.js` en su OPCIONAL + `CFX_CONTADOR.panel` en su menú.
- ✅ **2/6 · G199 b 🧮 contador: ganchos** · rama `claude/g205-paso2` (las 6):
  - `cfx_contador_app` + ficha `contador` al final de la lista G195 (APAGADO): Despega `instalar.sql` (caja_registros ventas/gastos del dueño y su equipo + pedidos online), Barbería `instalar.sql` (caja: servicio, propinas, abonos), BiciTaller `schema.sql` → `generar.mjs` (caja: con reserva / mostrador, boleta), Estaciona `instalar.sql` (arriendos aceptados/finalizados, por revisar, por devolver). Sin nombres de clientes; cobros = "Cobrado · <medio>" + líneas de cada app.
  - Núcleo: `ayuda.js` carga `contador.js` al abrir (`CFX_CONTADOR.panel(z, {rpc, probar})`, base = raíz/contador/); `contador.js` muestra "Activa el módulo" + 🧩 si está apagado; `sincronizar.py`: `contador.js` en OPCIONAL de Aplicaciones/barberia/taller/estacionamiento.
  - Páginas `contador/index.html` (config + supabase + contador.js) en Despega, Barbería, BiciTaller, Estaciona.
  - Panel del dueño: Despega Caja → Reporte (`apps/caja`), Barbería equipo → Caja (dueño), BiciTaller → Caja (dueño), Estaciona Más → 🧮.
  - SQL de las 4 corrido 2 veces en base local sin ERROR; gancho probado a mano en Despega. `pruebas/g205b.js` (3 verificaciones) sin correr.
- ✅ **3/6 · G199 d ⭐ reseñas al núcleo** · rama `claude/g205-paso3` (las 6):
  - `nucleo/sql/resenas.sql`: tabla `cfx_resenas` (negocio = dueño, link; '' = borrado) + `_cfx_resenas_de(n)` (núcleo o, si no hay fila, gancho `cfx_resenas_app(n)` = link viejo de la app), `cfx_resenas_link(n)` público (solo con módulo), `cfx_resenas_estado()` / `cfx_resenas_guardar(link)` (dueño; se puede guardar con el módulo apagado), `_cfx_resenas_poner` interno.
  - `nucleo/sql/calificaciones.sql`: `cfx_calificar` devuelve `google` (link) si el cliente pone 4-5 ★ y el negocio tiene `resenas`.
  - `nucleo/resenas.js` (`CFX_RESENAS.pedir(link, {nombre})` hoja al cliente feliz + `.panel(zona, {rpc, probar})` del dueño); `ayuda.js` lo carga al usarlo; `sincronizar.py`: `resenas.sql` en el SQL común y `resenas.js` en OPCIONAL de Aplicaciones/barberia/taller.
  - Barbería `instalar.sql`: gancho `cfx_resenas_app` (barberias.google_resenas) + copia re-ejecutable al núcleo (on conflict do nothing); `guardar_barberia` también guarda en el núcleo; `mi_cuenta`/`reserva_ver` = link de la barbería o el del núcleo (la columna NO se borra; con 2 barberías manda la de cada una).
  - BiciTaller `schema.sql` (→ `generar.mjs`): igual (talleres.google_resenas); `taller_google_guardar` copia al núcleo; `reserva_calificar` = columna o núcleo.
  - Despega: ficha `resenas` al final de la lista G195 (APAGADA); menú del dueño ⭐ Reseñas en Google (`index.html` → `CFX_RESENAS.panel`); cliente que califica 4-5 ★ ve la hoja (`apps/catalogo`, `r/`).
  - SQL de las 6 corrido 2 veces en base local sin ERROR; funciones probadas a mano. `pruebas/g205c.js` (3 verificaciones) sin correr. `g205b.js` check 1: 🧮 ya no tiene que ser la ÚLTIMA ficha (solo después de cierre_caja).
- ✅ **4/6 · G199 e 🎁 giftcards al núcleo** · rama `claude/g205-paso4` (las 6):
  - `nucleo/sql/giftcards.sql`: tablas `cfx_giftcards` / `cfx_giftcard_usos` (negocio = "local": el gancho de la app lo dice) + `cfx_giftcard_crear/_lista/_buscar/_canjear/_anular` (dueño vende y anula, staff canjea) + internas `cfx_giftcard_valida`, `_cfx_giftcard_usar`, `_cfx_giftcard_devolver`. Ganchos opcionales: `cfx_giftcards_yo_app()` {negocio, dueno, staff}, `cfx_giftcards_modulo_app(n)`, `cfx_giftcards_vendida_app(id, medio)` (venta → caja de la app).
  - `nucleo/giftcards.js` (`CFX_GIFTCARDS.panel(zona, {rpc, probar, dueno})`): resumen, 🛒 vender con `CFX_VENTA.montar` (montos sugeridos + Otro; cada línea × cant = 1 tarjeta), canjear y lista con anular; equipo (dueno:false) solo canjea. `ayuda.js` lo carga al abrirlo; `sincronizar.py`: `giftcards.sql` en el SQL común y `giftcards.js` en OPCIONAL de Aplicaciones/barberia/taller.
  - Despega `instalar.sql`: ganchos (negocio_de / equipo_puede('caja') / pro_o_modulo), copia re-ejecutable `giftcards`/`giftcard_usos` → núcleo con el MISMO id (on conflict do nothing; tablas viejas NO se borran), `giftcard_*` = atajos al núcleo, `guardar_pedido` (las 2 copias) usa `cfx_giftcard_valida` + `_cfx_giftcard_usar`, trigger de devolución usa `_cfx_giftcard_devolver`. `extras.js` → `CFX_GIFTCARDS.panel` (lo viejo queda de respaldo).
  - Barbería `instalar.sql`: negocio = barberia_id (yo_activo/es_staff/bar_tiene), la venta entra a `caja` como antes, copia `bar_giftcards`/`bar_giftcard_usos` → núcleo, `giftcard_*` = atajos (lista sigue devolviendo arreglo). `equipo.js` secGiftcards → `CFX_GIFTCARDS.panel`.
  - BiciTaller `schema.sql` (→ `generar.mjs`): ganchos (negocio = taller_oficina, dueño = es_dueno, venta → caja de mostrador) + ficha `giftcards` al final (APAGADA). `taller.js` Caja: tarjeta 🎁 (dueño o con módulo).
  - SQL de las 6 corrido 2 veces en base local sin ERROR; copia/uso/devolución/gancho probados a mano en Despega. `pruebas/g205d.js` (3 verificaciones) sin correr.
- ✅ **5/6 · G199 f 🟢 sueltos + versiones** · rama `claude/g205-paso5` (las 6) · hecho solo 🏷️ cupones → Barbería (lo demás a "Pendiente"):
  - Núcleo `cupones.js` (`CFX_CUPONES.panel(zona, {rpc, probar})`: crear código + % + vence, lista con usos y borrar; usa `cfx_desc_*` de `sql/fidelidad.sql`, sin SQL nuevo en el núcleo). `ayuda.js` lo carga al abrirlo; `sincronizar.py`: `cupones.js` en OPCIONAL de Aplicaciones/barberia/taller.
  - Barbería `instalar.sql`: `cupones` en `bar_nuevos()` + ficha al final de la lista G195 (APAGADA); ganchos `cfx_fid_dueno` (negocio = dueño de la barbería activa; owner/admin/socio), `cfx_fid_activo` (= `cfx_modulo_de`), `cfx_fid_cliente`; columnas `reservas.cupon` / `descuento`; `reserva_cupon(token, código)` (anon) rebaja el total una vez y suma el uso; `vista_publica` y `mi_cuenta` traen `cupones` (bar_tiene).
  - Barbería pantallas: equipo Más → 🏷️ Cupones (solo dueño, upsell si no está), `shared/cuenta.js` NUEVOS + cupones, campo "🏷️ Cupón (opcional)" al confirmar la hora en `b/b.js` (invitado) y `cliente/cliente.js` (con cuenta) → `reserva_cupon` con el token tras reservar.
  - SQL de Barbería corrido 2 veces en base local sin ERROR; flujo probado a mano (10000 → 8000 con 20 %, 1 uso, no se repite). `pruebas/g205e.js` (3 verificaciones) sin correr.
  - Versiones: `versiones.py --subir` en las 6 (CM 6.34 · Billetera 1.21.181 · Despega 7.66 · Barbería 4.27 · BiciTaller 3.108 · Estaciona 2.96) + bd en las 6 (Despega 6.18 · CM 4.92 · Barbería 3.48 · Billetera 100 · BiciTaller 2.95 · Estaciona 95; BiciTaller regenerado con `generar.mjs`). `versiones.py` sin diferencias.
- ✅ **6/6 · 5 pruebas universales + main** · rama `claude/g205-paso6` (las 6) → **main en las 6**:
  - `pruebas/universales.js` (U1–U5; `node universales.js [U1..U5] [gNNN.js…]`): U1 node --check/diff --check/marcas vs origin/main + versiones.py + BiciTaller instalar.sql = generar.mjs · U2 instalar.sql 2 veces + funciones del núcleo · U3 320 px oscuro con ingreso visible · U4 login (apps6.js) + cada pestaña (cierra tour/aviso de notificaciones) · U5 gNNN.js.
  - `pruebas/fichas.js`: base de prueba "como producción" (en base NUEVA la migración G195 prende TODAS las fichas; esto re-registra las nuevas → APAGADAS).
  - Arreglos SOLO en pruebas (las apps estaban bien): g205a caja con id (Billetera no tiene default) · g205b/c/d/e fichas.js + prender la ficha al darla · g205c/d cliente con empresa '' y auth.users con correo · g205d tienda de módulos prendida (si no, giftcards = solo Pro).
  - Resultado: ✅ universales OK (U1–U5, g205a…e 15/15). Push a main en las 6.

## Pendiente
- (paso 3) Barbería y BiciTaller siguen con su pantalla vieja del link y su hoja vieja al cliente (funcionan y escriben al núcleo); pasarlas a `CFX_RESENAS.panel/pedir` cuando se toquen.

- (paso 4) `sw.js` no precarga `giftcards.js` (igual que contador/resenas: se carga al abrir). Cuentas borradas: `cfx_giftcards` no tiene FK al negocio (revisar limpieza si hace falta).

- (paso 5) G199 f sin hacer (para la próxima cadena): 🏷️ cupones → BiciTaller (ojo: su total lo recalcula `orden_total(items, plan_desc)`; el cupón debe entrar ahí, no tocando `total` directo; mismo patrón que `reserva_domicilio` con token en `t/index.html`) · 🚐 domicilio → Barbería · ✅ presupuesto + 🛡️ garantías → Despega · 📤 cuentas_pagar → Despega · 💳 antifalta + 🖼️ portafolio → BiciTaller.
- (paso 5) `sw.js` no precarga `cupones.js` (se carga al abrir, como giftcards). Barbería: el r/ del invitado no muestra el cupón aplicado (solo el total ya rebajado); si el cupón no sirve, el invitado no ve aviso (la hora queda igual).

## Bloqueado
(nada aún)
