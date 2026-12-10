# ⛓️ CADENA G199 · Todas las apps funcionan SIN INTERNET (6 chats seguidos, cada uno lanza el siguiente)

Pedido de Josué (10/12/2026): que todas las apps se puedan usar sin internet, como Despega guarda los Diseños y la Caja en el teléfono,
y que lo anotado se suba solo apenas vuelva la señal. Lo que no pueda funcionar sin red, queda deshabilitado con nota (está bien).
Dividido en 6 chats para optimizar contexto; **el 6º manda el informe al correo de Josué**.

## Decisiones ya tomadas (no re-preguntar)
- 🌿 **NADA a main.** Todo en ramas de sesión. Josué revisa y publica al final (según PUBLICAR de PROMPT.md). NO subir versiones.
- 🗄️ **SQL**: se escribe y se prueba SOLO en la base local de pruebas (INDUCCION §2, `./base.sh`). **NUNCA** se corre en los Supabase de producción.
- 📱 Puede haber **varios celulares por negocio** a la vez → nada de "subir el archivo entero y pisar" para datos compartidos.
- 🟡 **Reservas / cupos / stock**: se anotan sin red y se confirman al volver; si el servidor la rechaza (hora tomada), aviso claro, nunca se pierde en silencio.
- 🧪 Piloto: **Billetera (Emprendedor)**, la más simple.

## Diseño (lo que se construye)
Hoy (Despega): `sw.js` guarda la app · Caja y Diseños viven en localStorage (`Core` db por cuenta) · se suben después
(`publicarFichasPendientes` al abrir, `caja.json` 1 vez/día, `recuperarFichas` repone). Las otras 4 apps llaman `.rpc()` directo → sin red no se anota nada.
Nuevo, en el NÚCLEO (`SaaS/nucleo`, una vez para las 6; las apps solo se enganchan):
1. **CFX_COLA (bandeja de salida)** en IndexedDB: cada escritura = `{op_id (uuid), app, rpc, args, creado, intentos, estado}`.
   Se muestra al tiro en pantalla con ⏳ (pendiente). Envía en orden al volver la red (`online`, al abrir, cada ~30 s si hay pendientes),
   renovando antes la sesión de Supabase. Rechazo del servidor → ⚠️ en la bandeja con el motivo y botón reintentar/descartar (descartar pide CFX_DIALOGO).
2. **Lecturas guardadas**: la última respuesta de cada lectura importante queda en IndexedDB y se muestra sin red ("📴 datos de hace X min").
3. **Indicador** en la cabecera: "📴 Sin conexión · N pendientes" (tocar = ver la bandeja). Nada de alert/confirm de Chrome.
4. **Servidor**: cada RPC 🟢/🟡 acepta `p_op_id uuid` opcional; tabla `cfx_ops(op_id pk, uid, rpc, resultado jsonb, creado)` → si ya se hizo, devuelve el mismo resultado (nunca duplica). Sin p_op_id = igual que hoy (apps viejas siguen funcionando).
5. 🔴 Necesita red (deshabilitado con nota sin conexión): Mercado Pago/Flow, boleta SII, primer ingreso, vitrina pública, verificación. Push/correos: quedan en cola.
Riesgos a cubrir: sesión vencida (cuenta.js ya da 7 días offline) · iPhone borra datos si no está instalada (recordar instalar) · localStorage ~5 MB → IndexedDB.

## Reglas para cada chat
1. Lee primero `SaaS/PROMPT.md` y este archivo. Lee SOLO el APP.md del repo que tocas. NO releas lo que no necesitas.
2. Repos en /home/user: SaaS, Aplicaciones, Barberia, Emprendedor, Taller, Estacionamiento. Si falta: `add_repo` (owner CodeFixService, access push) y clónalo en /home/user/<Nombre>.
3. Rama: en CADA repo parte de la rama de la parte anterior (`git fetch origin <RAMA_ANTERIOR> && git checkout -B <tu rama de sesión> FETCH_HEAD`; si no existe en ese repo, usa main). Empuja SOLO a tu rama de sesión, en los 6 repos aunque no los toques.
4. Haz SOLO tu parte. 🧪 PEDIDO DE JOSUÉ: pocas pruebas, **solo ~3 verificaciones clave** por parte (nada de baterías largas ni humo extra). Prueba g199a.js, g199b.js… (una letra por parte) que FALLE con lo viejo; usar `context.setOffline(true)` de Playwright para el modo avión. Si tocaste núcleo: `sincronizar.py` + `git checkout icons/badge.png`. Commit + push. Marca tu parte ✅ aquí abajo con tu rama y 1 línea por cosa hecha/decidida. Si un permiso bloquea: NO rodearlo; anotarlo en "Bloqueado".
5. 🛡️ Nada de lo que existe se pierde. 320 px y oscuro. Todo funciona igual CON internet que hoy.
6. Al terminar, lanza el siguiente chat con `create_session` (mismo entorno, sin source_url), title "CodeFix G199 · Parte N/6", prompt corto:
   `Continúa la CADENA G199 (apps sin internet). Eres la parte N de 6. Rama anterior: <TU_RAMA>. Lee SaaS/docs/CADENA-G199.md en esa rama (git fetch origin <TU_RAMA> en /home/user/SaaS y checkout) y sigue sus reglas.`
   Si create_session falla, deja ese prompt en tu respuesta final para que Josué lo pegue.
7. Respuestas cortas, en español. Nada de datos personales de Josué (correo incluido) en commits ni en el repo (es público).

## Partes
- ✅ **1/6 · Inventario** · Por app (Despega, Barbería, BiciTaller, Estaciona, Billetera): lista de cada escritura (`.rpc/.insert/.update/.delete`) y lectura clave, clasificada 🟢 sin red / 🟡 se confirma después / 🔴 necesita red, con archivo:línea. Va en `docs/OFFLINE-INVENTARIO.md` (una tabla por app, corta). Sin código de apps.
  ✅ Rama `claude/g199-p1-inventario-1796882827` (en los 6 repos; solo SaaS cambia). `docs/OFFLINE-INVENTARIO.md`: 🟢135 🟡73 🔴230 📖208 (llamadas distintas, por app con archivo:línea).
  · Billetera YA tiene cola propia `lc-cola-<uid>` (movimientos y caja) + lecturas guardadas → parte 4 la migra a CFX_COLA sin perder pendientes.
  · Despega: Caja/Diseños locales en localStorage; caja.json pisa el archivo entero (choca con varios celulares).
  · BiciTaller usa `.from().insert/update/delete` directo (servicios/promos/bloqueos/notificaciones) → pasarlos a RPC/upsert por id para que sean idempotentes.
  · Sin g199a.js: parte sin código (la letra a queda para la prueba modo avión de la parte 6).

- ✅ **2/6 · Núcleo** · `nucleo/cola.js` (CFX_COLA + lecturas guardadas + indicador), agregado a sw.js de las 6 vía sincronizar.py; g199b.js en modo avión.
  ✅ Rama `claude/g199-p2-nucleo-1796882884` (en los 6 repos). Núcleo sigue 4.04 (no se suben versiones en la cadena).
  · `nucleo/cola.js` en CABEZA de sincronizar.py → `<head>` de todas las páginas + sw.js de las 6 (shared/ o js/cola.js).
  · API para las partes 4-6: `CFX_COLA.usar(sb, {app})` 1 vez · `await CFX_COLA.poner(rpc, args, {etiqueta})` → `{op_id, estado:'hecho'|'pendiente'|'error', resultado|motivo}` (manda `p_op_id`; `{opId:false}` para RPC sin p_op_id aún) ·
    `CFX_COLA.leer(clave, () => sb.rpc(...))` → `{datos, viejo, hace}` (clave con uid/negocio) · `CFX_COLA.al(fn)` / evento `cfx-cola` para pintar ⏳ · `CFX_COLA.necesitaRed(boton, nota)` 🔴.
  · Guarda 1º en IndexedDB `cfx-offline` (ops, lecturas; sin IDB → localStorage). Envía en orden (navigator.locks entre pestañas), al abrir, `online`, volver a la pestaña y cada 30 s; renueva sesión si vence en <2 min; 401 → renueva y queda ⏳.
  · Red caída/5xx/429 → sigue ⏳; rechazo (4xx o `{error}` en data) → ⚠️ con motivo, Reintentar/Descartar (CFX_DIALOGO). Indicador arriba bajo CFX_FIJO.arriba(): "📴 Sin conexión · ⏳ N pendientes · ⚠️ N rechazados" → bandeja.
  · g199b.js (pruebas/, por defecto Billetera): 3 verificaciones en modo avión (⏳ sin red · sube solo en orden con p_op_id · rechazo ⚠️); falla con lo viejo. Humo: las 6 cargan cola.js sin errores y muestran 📴.
  · ⚠️ Para la parte 6/Josué: `?cfx-cero` (🧹 Limpiar y abrir, carga.js) borra IndexedDB → borraría pendientes sin subir. Si importa, que avise antes (no tocado aquí).
- ✅ **3/6 · Servidor** · `nucleo/sql/cola.sql` (cfx_ops + helper `cfx_op_hecha/guardar`) y `p_op_id` en las RPC 🟢 de las 5 apps (instalar.sql/schema de cada una); probado en la base local.
  ✅ Rama `claude/g199-p3-servidor-1796883173` (en los 6 repos). Sin subir versiones (al publicar: SQL del núcleo cambió → `versiones.py --subir` bd en las 6).
  · 🔁 DECIDIDO: en vez de cambiar la firma de ~200 RPC (🟢+🟡), UN despachador `cfx_op(p_op_id, p_rpc, p_args)` en `nucleo/sql/cola.sql`
    (en sincronizar.py → instalar.sql/schema.sql de las 6). Llama `public.<p_rpc>` COMO el usuario (security invoker: mismos permisos/validaciones)
    y guarda el resultado en `cfx_ops` en la misma transacción → mismo op_id = mismo resultado, nunca duplica. Ninguna RPC de las apps cambió.
  · raise → se deshace todo y el op_id queda libre (reintento vuelve a probar) · `{error}` → no se guarda (reintentable) · 2 envíos simultáneos:
    el 2.º espera al 1.º (llave primaria) · otro usuario con el mismo op_id no ve nada · anon no puede · arreglos/jsonb/setof/void como PostgREST · se borran a los 45 días.
    Helpers para RPC que quieran p_op_id propio: `cfx_op_hecha(op_id)` / `cfx_op_guardar(op_id, rpc, resultado)`.
  · `nucleo/cola.js`: `poner()` ahora envía por `cfx_op` (ya NO agrega p_op_id a los args); base sin cfx_op (PGRST202) → RPC directo como hoy. `{opId:false}` = directo.
    👉 Partes 4-6: solo usar `CFX_COLA.poner('rpc_de_siempre', args)`; no tocar SQL de las RPC para idempotencia.
  · g199c.js (base local, 6 bases; clave: mismo op_id 2× = 1 vez · raise/{error} reintentable · Billetera real `crear_cliente` 2× = 1 cliente); falla con lo viejo. g199b.js (3 verif. de la parte 2) adaptado a cfx_op y corre en las 6 (`node g199b.js <Repo>`).
- ✅ **4/6 · Piloto: Billetera + Despega** · Billetera completa por CFX_COLA. Despega: Caja (ventas/productos) y Diseños pasan a la cola (se mantiene el respaldo diario como red de seguridad).
  ✅ Rama `claude/g199-p4-piloto-1796883533` (en los 6 repos). Sin subir versiones (al publicar: núcleo cola.js cambió → las 6; Despega bd cambió; Billetera código).
  · Núcleo cola.js: `CFX_COLA.revisar(rpc, fn)` (respuesta "ok" que es rechazo, ej. `{ok:false, limite}` → ⚠️ con motivo y `r.resultado`) · `usar(sb, {app, uid})` → cada op guarda su uid y solo se envía con esa cuenta (varias cuentas en un teléfono) · el rechazo devuelve `r.error` original (pistas PLAN/hint).
  · Billetera (js/app.js): TODA escritura 🟢/🟡 por `escribir(rpc, args)` → con red igual que antes (límite/duplicado preguntan como siempre), sin red lanza pista 'COLA' = toast "Guardado sin internet ⏳" (core.js error()). `lc-cola-<uid>` se migra sola a CFX_COLA (op_id = id del movimiento). Por subir (#pendientes) = bandeja de la cuenta: ⚠️ con motivo, "Anotar igual" (límite/repetido), Reintentar, Descartar. Productos y categorías: lecturas guardadas. Cerrar sesión ya NO pierde lo pendiente.
  · Billetera 🟡/🔴 decididos: pagar fiado/cuota sin red → aviso "anótalo como Abono" (el servidor calcula la deuda más antigua) · registrar_recordatorio queda directo (abre WhatsApp/push: necesita red) · gastos_fijos_aplicar y cobranza_lote = directo.
  · Despega SQL (instalar.sql, tras caja_descontar): tabla `caja_registros` (uid, tipo venta|gasto, id, datos, borrado) + `caja_registro_guardar` (1 o p_lista sin pisar) + `caja_registros_desde(p_desde)`. Caja: cada venta/gasto/anulación → cola; al abrir junta lo de otros teléfonos (1.ª vez sube lo que ya había). caja_descontar (stock) → cola (ya no stockPend). caja.json diario sigue. Diseños: publicar_ficha + ficha_datos_guardar → cola (sin red se publican solos después).
  · g199d.js (3 verificaciones; base local): Billetera sin red ⏳ → sube 1 vez por cfx_op con la cola vieja migrada · límite → ⚠️ → Anotar igual · Despega venta sin red → caja_registros → otro teléfono la trae. Falla con lo viejo. g194 y g199b OK.
  · 👉 Parte 5: mismo patrón `escribir()` (copiar de Billetera/Despega) + `CFX_COLA.usar(sb, {app, uid})` en cada página; `.from().insert/update` de BiciTaller → RPC idempotente.
- ✅ **5/6 · BiciTaller + Estaciona**.
  ✅ Rama `claude/g199-p5-taller-estaciona-1796908909` (en los 6 repos). Sin subir versiones (al publicar: BiciTaller código + bd (schema.sql → generar.mjs); Estaciona código).
  · 🔁 Patrón CENTRAL (no sitio por sitio): `rpc()` de cada app (BiciTaller shared/app.js · Estaciona js/base.js) manda por `CFX_COLA.poner` las RPC 🟢/🟡 del inventario (lista ESCRIBE)
    y por `CFX_COLA.leer` las lecturas clave (lista LEE; sin red "📴 Sin conexión · datos de hace X", 1 vez/min). Con red = igual que hoy (rechazo → el error de siempre, no queda en la bandeja).
    Sin red → lanza Error con `.cola = true` "Guardado sin internet ⏳ Se subirá solo." (los toast/err de siempre lo muestran). `usar(sb, {app:'taller'|'estaciona', uid})` al tener cuenta (requerir / Api.guardar).
  · BiciTaller SQL (final de schema.sql): `taller_fila_guardar(p_tabla, p_id, p)` / `taller_fila_borrar` (solo servicios|promos|bloqueos; security invoker = mismas RLS y límites del plan; id del teléfono → upsert).
    taller.js: servicios/promos/bloqueos ya no usan `.from().insert/update/delete` (planilla y días cerrados incluidos; diálogos se cierran si quedó ⏳). Lecturas de servicios/promos/bloqueos guardadas.
  · Decidido: notificaciones (avisos) siguen `.from()` directo (la lista igual necesita red) · páginas públicas t/ r/ (reservar/pagar como invitado) = 🔴 directo · cliente/ usa App.rpc → cola.
    Estaciona 🟡 (arriendos/extensiones/espera): sin red ⏳; si al volver el servidor rechaza → ⚠️ en la bandeja del núcleo con el motivo. `mapa` no se guarda (args cambian con la vista).
  · g199e.js (3 verif.; base local): BiciTaller servicio sin red ⏳ → 1 vez por cfx_op · Estaciona patente ⏳ + copia de mis_patentes → sube 1 vez · arriendo 🟡 rechazado → ⚠️ con motivo. Falla con lo viejo.
- ✅ **6/6 · Barbería (reservas 🟡) + CIERRE** · Prueba modo avión de las 6 (g199a…f) → informe final (qué funciona sin red por app, ramas, SQL a correr, pasos de Josué para publicar) →
  **mandarlo al correo de Josué** (el de su cuenta, viene en el contexto de la sesión; NO escribirlo en el repo): 1º conector de correo si está conectado; si no, la función `enviar` de Despega si tiene una acción para mandar un correo al admin sin tocar producción de más; si no, página privada (artifact) + notificación al teléfono, y decirlo.
  ✅ Rama `claude/g199-p6-barberia-cierre-1796909314` (en los 6 repos). Sin subir versiones (al publicar: Barbería código; núcleo carga.js → las 6).
  · Barbería: mismo patrón central que la parte 5 en `shared/cuenta.js` rpc() (ESCRIBE 🟢/🟡 → cola · LEE → copia guardada) · `C.accion` muestra ⏳ sin ⚠️ y cierra la hoja (no se toca 2 veces).
    Reservas/horas 🟡 sin red ⏳ → al volver, hora ocupada → ⚠️ en la bandeja con el motivo. 🔴 directo: pagos, chat, fotos, admin, /b/ y /r/ (invitado sin cuenta).
  · Núcleo carga.js: 🧹 Limpiar y abrir (`?cfx-cero`) ya NO borra la bandeja `cfx-offline` (lo pendiente nunca se pierde).
  · g199f.js (Barbería, 3 verif.; falla con lo viejo) · g199a.js = modo avión de las 6 de una vez (g199b ×6 + c, d, e, f).
  · Informe final: `docs/G199-INFORME.md` (sin datos personales) → enviado como página privada + aviso al teléfono (no hay conector de correo; `enviar` de Despega no tiene acción de correo al admin).

## Bloqueado
(nada aún)
