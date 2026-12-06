G195 · 🧩 MÓDULOS COMERCIALES (modelo "derechos de uso") — leer SaaS/PROMPT.md, INDUCCION.md y el APP.md de cada repo ANTES del código. Respuestas cortas a Josué. 🛡️ Nada de lo que existe se pierde.

DECISIONES DE JOSUÉ (cerradas, no volver a preguntar):
1. TODOS los módulos son DE PAGO para todos (Free y Premium). Premium = funcionalidad + % menos en módulos (hoy 20 %, configurable) + 2 o 3 módulos esenciales por app (configurable; los de fábrica están más abajo).
2. Gratis, regalo, oferta, prueba = DERECHOS con origen y fecha. NUNCA precio 0. Todo se configura en el CM, nada a mano en código.
3. Si vence un regalo, una oferta o una prueba → el módulo se apaga (los datos quedan) y se cobra el precio vigente.
4. Precio: con 🔁 renovación automática conserva su precio mientras no la corte. Si paga mes a mes a mano → al renovar paga el precio vigente.
5. Transición al prender la venta en una app: 🎁 regalo de 3 meses (configurable; 0 = nada) de los módulos que cada negocio USÓ, con aviso en la app.
6. Módulo nuevo: trae su ficha en su propio archivo y se registra solo → aparece al tiro en el CM y en 🧩 Módulos de cada negocio (espacio, candado, demo, comprar). Llega APAGADO, de pago, con el precio general.
7. Contenido y CM: fuera (sin módulos).

MODELO (como Shopify App Store / Stripe Entitlements): 3 capas separadas.
A) CATÁLOGO: tabla cfx_modulos_registro (clave, nombre, icono, detalle, orden, prendido, precio [null = general], prueba_dias [null = general], premium bool, gratis_todos + gratis_hasta, en_packs, lanzamiento). Reemplaza cfx_modulos_app() escrito a mano y cfx_modulos_catalogo(). Cada módulo se registra con insert … on conflict do nothing (lo que Josué editó nunca se pisa). cfx_modulos_app()/cfx_modulos_de_app() siguen funcionando leyendo el registro (compatibilidad).
B) OFERTA: precio general, precios, packs, campañas, cupones, precio programado (cfx_config 'modulos_venta' migrado o tabla propia).
C) DERECHOS: cfx_modulos_negocio extendida: origen (pago, regalo, prueba, campana, cupon, transicion, referido), hasta (null = para siempre, solo regalo), precio_congelado, renovacion_auto, nota, quien. + cfx_modulos_historial (cada alta, cambio o quita: quién, cuándo, por qué).
UNA sola función de acceso cfx_modulo_de(modulo, negocio): prendido y (gratis_todos vigente, o premium y el negocio es Premium, o derecho vigente). Con "Vender módulos" apagado en la app → todo como hoy (interruptor de seguridad para el lanzamiento).
⚠️ Verificar: hoy cfx_modulo_de NO mira cfx_modulo_plan (Barbería Premium lo muestra activo en la tienda: ¿el servidor lo bloquea?).

PREMIUM DE FÁBRICA (editable en el CM):
- Despega (Aplicaciones): 📈 estadisticas · 🏷️ cupones · 🧑‍🍳 equipo
- Barbería: ⏰ recordatorios · 🎟️ sellos · 📣 campanas (los mismos de hoy, G53: no se le quita nada a quien paga)
- BiciTaller: ✅ presupuesto · 🔔 aviso_lista · 🛡️ garantias
- Billetera (Emprendedor): 🔔 aviso_vence · 💵 cierre_caja
- Estaciona: 📊 ganancias · 📅 calendario
- Siempre de pago en todas: 🎬 estudio · 🔁 suscripciones · 🔀 otro_negocio · 📱 equipos_N

EXTRAS (que funcionen de verdad, todos configurables):
- 🏷️ Cupones de módulos: código, % o meses gratis, módulos/packs, fecha, usos máximos, 1 por negocio, segmento.
- 📢 Ofertas con fecha por segmento: todos · Free · Premium · nuevos (< N días) · negocios elegidos (amplía la campaña G74 b).
- 🚀 Precio de lanzamiento de un módulo nuevo (hasta una fecha o para los N primeros).
- 📅 Precio programado: cambia en una fecha y avisa N días antes (regla 4).
- 🧺 Descuento por cantidad (ej. 2 módulos -10 %, 3+ -15 %) + packs editables (ya existen).
- 🤝 Referidos: un negocio invita a otro → al primer pago, ambos ganan 1 mes de un módulo.
- 🔔 Avisos: vence en 3 días · el regalo u oferta termina · el pago falló → 3 días de gracia antes de apagar.
- ⭐ "Recomendado para ti" (por rubro y uso) y "Más vendido" en la tienda.
- 💔 Al cortar la renovación: motivo breve (lista) + oferta para que se quede (opcional).
- 📊 Métricas en el CM por módulo: activos por origen, ingresos del mes, % de prueba→pago, bajas, ranking.
- 🎁 Regalar en lote (varios negocios o un segmento) y regalar para siempre.
Mantener: prueba 1 vez por correo (G95), anual = 10 meses, demos (G24), nota cfx_modulo_listo_app (G163), renovación MP (G108), equipos (G164 b).

CM (REGLA G193: dentro de Control → 🧭 Panel de cada app): 🧩 Módulos con lista y filtros. Ficha de cada módulo: prender/apagar, precio, prueba, Premium, gratis para todos (con fecha), packs, lanzamiento, precio programado. Por negocio: sus derechos con origen y fecha, regalar/alargar/quitar, historial. TIENDA del negocio: ✅ Incluidos · 🧩 Tuyos (hasta cuándo y por qué) · 🛒 Disponibles.

ETAPAS (una por chat si hace falta; al cerrar cada una: pruebas → publicar → actualizar PLAN.md y PROMPT.md):
0) Leer: nucleo/sql/modulos.sql, modulos_venta.sql, pagos.sql, mp_negocio.sql, equipos.sql, nucleo/modulos.js, pagos.js; en cada app: cfx_modulos_app, cfx_modulo_plan_app, cfx_modulo_listo_app y cómo bloquea pantallas (cfx_modulo_mio, cfx_modulos). Consultar las 6 bases: venta prendida o no, negocios por módulo, derechos actuales. Informe corto a Josué ANTES de programar.
1) Núcleo SQL: registro + derechos + historial + migración (lo pagado, regalado o en prueba queda igual, con el mismo "hasta").
2) Núcleo JS: tienda nueva y panel del CM.
3) Extras.
4) Cada app: pasar sus listas a fichas del registro, Premium de fábrica (Barbería: plan_app → registro), sincronizar.py, versiones.py --subir.
5) Transición: en el CM, por app, "Prender venta" → vista previa (N negocios, módulos usados, regalo de 3 meses) → confirmar → avisos.
PRUEBAS: un gNNN.js por etapa que FALLE con lo viejo + central.js + SQL en las 6 bases. PUBLICAR según PROMPT.md.
