# 📴 Inventario sin internet (G199 parte 1/6)

Leyenda: 🟢 se anota sin red (cola, se sube sola) · 🟡 se anota sin red y **se confirma al volver** (el servidor puede rechazar: hora tomada, sin stock, límite) · 🔴 necesita red (deshabilitado con nota) · 📖 lectura (guardar última respuesta).
Sacado con `grep` de `.rpc/rpc/R/api(` y `.from().insert/update/upsert/delete/select` en el código propio de cada app (sin archivos del núcleo, vendor ni supabase). Formato: `función` archivo:línea (+N = otras llamadas).
🔴 agrupado en una fila: pagos (MP/Flow), boleta/factura SII, courier/Mercado Libre, cuenta/registro/legal/verificación, admin dentro de la app, vitrina y páginas públicas (t/ r/ b/ n/ g/ p/ u/ d/, portal), chat/mensajes, fotos/comprobantes/logo (subir archivos), push, respaldo/exportar, equipo/invitaciones, conexiones entre negocios.

## 💼 Billetera (repo Emprendedor) · PILOTO

**Ya sin red hoy:** cola propia `lc-cola-<uid>` en localStorage (js/app.js:171) para `registrar_movimiento`/`registrar_caja` (js/app.js:1112, :1998, :2084) con pantalla Por subir (#pendientes, js/app.js:1632) y límite de fiado (⚠️ 'Anotar igual'); lecturas guardadas `lc-clientes`, `lc-estado`, `lc-tablero` (js/app.js:34, :149, :247). Falta: op_id (si se corta a mitad, puede duplicar), el resto de escrituras y pasar a IndexedDB → migrar esta cola a CFX_COLA sin perder lo pendiente.

| | Escritura | Dónde |
|---|---|---|
| 🟢 | `acuerdo_anular` | js/app.js:2372 |
| 🟢 | `acuerdo_crear` | js/app.js:2385 |
| 🟢 | `anular_caja` | js/app.js:1946 (+2) |
| 🟢 | `anular_movimiento` | js/app.js:669 (+1) |
| 🟢 | `borrar_avisos` | js/app.js:1621 |
| 🟢 | `borrar_categoria` | js/app.js:1959 |
| 🟢 | `borrar_cliente` | js/app.js:886 |
| 🟢 | `borrar_producto` | js/app.js:1438 |
| 🟢 | `cpp_borrar` | js/app.js:2490 |
| 🟢 | `cpp_guardar` | js/app.js:2491 |
| 🟢 | `crear_cliente` | js/app.js:417 (+3) |
| 🟢 | `editar_cliente` | js/app.js:518 |
| 🟢 | `gasto_fijo_borrar` | js/app.js:2450 |
| 🟢 | `gasto_fijo_guardar` | js/app.js:2451 |
| 🟢 | `gastos_fijos_aplicar` | js/app.js:65 (+1) |
| 🟢 | `guardar_categoria` | js/app.js:1964 |
| 🟢 | `guardar_link_pago_cliente` | js/app.js:877 |
| 🟢 | `guardar_metas` | js/app.js:1918 |
| 🟢 | `guardar_negocio` | js/app.js:1516 |
| 🟢 | `guardar_perfil` | js/app.js:1653 (+1) |
| 🟢 | `guardar_producto` | js/app.js:1426 |
| 🟢 | `marcar_leidas` | js/app.js:1616 |
| 🟢 | `ordenar_productos` | js/app.js:1429 |
| 🟢 | `registrar_caja` | js/app.js:184 (+4) |
| 🟢 | `registrar_recordatorio` | js/app.js:1016 (+1) |
| 🟢 | `responder_reclamo` | js/app.js:678 |
| 🟡 | `anular_venta_cuotas` | js/app.js:669 (+1) |
| 🟡 | `cobranza_lote` | js/app.js:2139 |
| 🟡 | `cpp_pagar` | js/app.js:2499 |
| 🟡 | `crear_venta_cuotas` | js/app.js:842 (+1) |
| 🟡 | `pagar_cuota` | js/app.js:779 (+1) |
| 🟡 | `pagar_fiado` | js/app.js:721 (+1) |
| 🟡 | `registrar_movimiento` | js/app.js:187 (+3) |
| 🔴 | `aceptar_invitacion` js/inicio.js:252 · `adjuntar_foto` js/app.js:771 · `admin_auditoria` js/admin.js:249 · `admin_aviso` js/admin.js:210 · `admin_feriado` js/admin.js:287 · `admin_guardar_ajustes` js/admin.js:222 · `admin_negocio_detalle` js/admin.js:140 · `admin_negocios` js/admin.js:101 · `admin_oportunidades` js/admin.js:43 · `admin_plan` js/admin.js:178 · `admin_set_secret` js/admin.js:278 · `borrar_mi_cuenta` js/app.js:1692 · `borrar_push` js/app.js:1658 · `cfx_legal_aceptar` js/inicio.js:208 · `conectar` js/app.js:2254 · `conexion_anotar` js/app.js:2315 · `conexion_anular` js/app.js:2324 · `conexion_cerrar` js/app.js:2257 · `conexion_resolver` js/app.js:2322 · `conexion_responder` js/app.js:2256 · `config_publica` js/portal.js:7 · `contador_link` js/app.js:2399 · `crear_negocio` js/inicio.js:207 · `exportar_datos` js/app.js:1367 · `guardar_push` js/app.js:1657 · `invitar_ayudante` js/app.js:1458 · `limpiar_comprobantes` js/app.js:1264 · `limpiar_reporte` js/app.js:1327 · `link_cliente` js/app.js:901 · `pedir_conexiones` js/app.js:2299 · `portal_acuerdo` js/portal.js:81 · `portal_acuerdo_firmar` js/portal.js:95 · `portal_comprobante` js/portal.js:189 · `portal_confirmar` js/portal.js:208 · `portal_entrar` js/portal.js:70 · `portal_push` js/portal.js:214 · `portal_salir` js/portal.js:220 · `quitar_ayudante` js/app.js:1454 · `recuperar_mi_cuenta` js/inicio.js:263 · `revisar_comprobante` js/app.js:1276 | |

📖 **Lecturas clave (guardar y mostrar '📴 datos de hace X min'):** mi_estado, tablero, select clientes/productos/movimientos/caja, resumen_caja, cierre_ver, cpp_lista, estado_cliente.
<details><summary>📖 Todas las lecturas (39)</summary>

`acuerdos_de` js/app.js:2362 · `admin_estado` js/admin.js:189 🔴 · `admin_resumen` js/admin.js:43 🔴 · `aviso_vence_estado` js/app.js:2514 · `ayudantes` js/app.js:1450 · `cfx_pago_estado` js/app.js:41 🔴 · `cfx_precios` js/inicio.js:38 🔴 · `cfx_redes_publicas` js/portal.js:26 🔴 · `cierre_ver` js/app.js:1757 · `conexion_ver` js/app.js:2305 🔴 · `contador_ver` js/contador.js:19 🔴 · `cpp_lista` js/app.js:2460 · `cpp_pronto` js/app.js:272 · `estado_cliente` js/app.js:864 · `estado_fiados` js/app.js:595 · `gastos_fijos_lista` js/app.js:2433 · `mi_codigo_conexion` js/app.js:2249 🔴 · `mi_estado` js/app.js:73 · `mi_referidos` js/app.js:1589 · `mis_conexiones` js/app.js:2236 · `mis_modulos` js/app.js:64 · `portal_info` js/portal.js:44 🔴 · `portal_ver` js/portal.js:80 🔴 · `puede_cobrar` js/app.js:984 · `reporte` js/app.js:1301 · `reporte_pro` js/app.js:1341 · `resumen_caja` js/app.js:260 · `tablero` js/app.js:247 · ``.from` select ajustes` js/admin.js:215 · ``.from` select caja` js/app.js:1767 · ``.from` select categorias` js/app.js:1724 · ``.from` select clientes` js/app.js:146 · ``.from` select comprobantes` js/app.js:1230 · ``.from` select feriados` js/admin.js:284 · ``.from` select movimientos` js/app.js:352 · ``.from` select notificaciones` js/app.js:1615 · ``.from` select productos` js/app.js:152 · ``.from` select recordatorios` js/app.js:862 · ``.from` select ventas_cuotas` js/app.js:684

</details>

## 🚀 Despega (repo Aplicaciones)

**Ya sin red hoy:** Caja (ventas, productos, gastos, meta) en `Core.store('caja:<id>')` (apps/caja/app.js:24) + respaldo `caja.json` 1/día (apps/caja/app.js:1033); stock pendiente `stockPend` → `caja_descontar` al volver (apps/caja/app.js:95, :461); Diseños en `Core.store('fichas:<id>')` (apps/fichas/app.js:18) → `publicarFichasPendientes` (apps/fichas/app.js:521) / `recuperarFichas` (:509). ⚠️ Es localStorage (~5 MB) y caja.json **pisa el archivo entero** (choca con varios celulares).

| | Escritura | Dónde |
|---|---|---|
| 🟢 | ``.from` delete subscribers` | apps/fichas/app.js:975 |
| 🟢 | `bodega_borrar` | shared/extras.js:206 |
| 🟢 | `bodega_guardar` | shared/extras.js:192 (+1) |
| 🟢 | `catalog_delete` | apps/caja/app.js:703 (+1) |
| 🟢 | `catalog_upsert` | apps/caja/app.js:560 (+3) |
| 🟢 | `cfx_calificar` | apps/pedidos/index.html:436 (+2) |
| 🟢 | `cfx_desc_borrar` | apps/pedidos/index.html:508 |
| 🟢 | `cfx_desc_guardar` | apps/pedidos/index.html:472 (+1) |
| 🟢 | `ficha_datos_guardar` | apps/fichas/app.js:505 |
| 🟢 | `guardar_carrito` | apps/catalogo/index.html:545 |
| 🟢 | `limpiar_mis_avisos` | index.html:1382 (+1) |
| 🟢 | `mark_notification_read` | index.html:1416 (+2) |
| 🟢 | `medicion_guardar` | index.html:1172 |
| 🟢 | `ocultar_aviso` | index.html:1410 (+1) |
| 🟢 | `pedido_seguimiento` | apps/pedidos/index.html:431 |
| 🟢 | `proveedor_borrar` | shared/extras.js:148 |
| 🟢 | `proveedor_guardar` | shared/extras.js:141 |
| 🟢 | `set_client_phone` | apps/fichas/app.js:607 (+1) |
| 🟢 | `set_link_pago` | index.html:1198 |
| 🟢 | `set_mi_color` | index.html:1371 (+1) |
| 🟢 | `set_mi_perfil` | index.html:1308 |
| 🟢 | `set_mi_rubro` | index.html:1304 |
| 🟢 | `set_mi_tienda` | index.html:1311 (+1) |
| 🟢 | `set_mis_respuestas` | apps/mensajes/index.html:300 |
| 🟢 | `set_mute_offers` | index.html:1461 |
| 🟢 | `set_my_phone` | index.html:1309 (+2) |
| 🟢 | `set_vacaciones` | index.html:1310 |
| 🟢 | `update_my_company` | shared/cuenta.js:153 |
| 🟢 | `variantes_guardar` | apps/caja/app.js:882 |
| 🟡 | `actualizar_pedido` | apps/pedidos/index.html:392 |
| 🟡 | `bodega_mover` | shared/extras.js:197 |
| 🟡 | `bodega_stock_fijar` | shared/extras.js:186 |
| 🟡 | `borrar_publicacion` | apps/fichas/app.js:558 |
| 🟡 | `caja_descontar` | apps/caja/app.js:95 |
| 🟡 | `cancel_notification` | apps/fichas/app.js:817 |
| 🟡 | `cancelar_pedido` | apps/catalogo/index.html:790 (+1) |
| 🟡 | `catalogo_venta` | apps/caja/app.js:707 (+1) |
| 🟡 | `catalogo_venta_negocio` | shared/extras.js:102 (+1) |
| 🟡 | `crear_pedido` | apps/catalogo/index.html:662 |
| 🟡 | `giftcard_anular` | shared/extras.js:70 |
| 🟡 | `giftcard_canjear` | apps/caja/app.js:440 |
| 🟡 | `giftcard_crear` | shared/extras.js:53 |
| 🟡 | `marcar_devuelto` | apps/pedidos/index.html:421 |
| 🟡 | `publicar_ficha` | apps/fichas/app.js:495 |
| 🟡 | `schedule_notification` | apps/fichas/app.js:803 |
| 🟡 | `set_stock` | apps/caja/app.js:704 (+2) |
| 🟡 | `stock_sumar` | apps/caja/app.js:516 |
| 🔴 | `accept_terms` index.html:574 · `admin_id` index.html:1323 · `admin_liberar_version` shared/cuenta.js:394 · `admin_set_setting` shared/cuenta.js:395 · `avisame_stock` apps/catalogo/index.html:494 · `boleta_anotar` apps/pedidos/index.html:414 · `boleta_caja` apps/caja/app.js:411 · `boleta_emitir` apps/pedidos/index.html:407 · `boleta_guardar` index.html:1030 · `cambiar_codigo` apps/contactos/index.html:95 · `catalogo_publico` t/index.html:165 · `catalogo_venta_publica` t/index.html:168 · `cfx_carrito_wa` shared/extras.js:89 · `cfx_clave_reponer` apps/pedidos/index.html:380 · `cfx_legal_aceptar` index.html:574 · `cfx_modulos` shared/cuenta.js:449 · `cfx_modulos_tienda` shared/cuenta.js:453 · `cfx_msg_bloquear` apps/mensajes/index.html:329 · `cfx_msg_borrar` apps/mensajes/index.html:321 · `cfx_msg_enviar` apps/mensajes/index.html:254 · `cfx_msg_reportar` apps/mensajes/index.html:313 · `comprobante_pedido` apps/pedidos/index.html:359 · `courier_con_etiqueta` apps/pedidos/index.html:223 · `courier_cotizar` shared/extras.js:318 · `courier_etiqueta` shared/extras.js:326 · `courier_guardar` shared/extras.js:380 · `courier_preparar` shared/extras.js:301 · `crear_pedido_invitado` t/index.html:336 · `db_version` index.html:581 · `delete_my_account` index.html:1474 · `despacho_cotizar` t/index.html:323 · `dominio_guardar` index.html:1173 · `eliminar_conexion` apps/contactos/index.html:143 · `equipo_rol` index.html:1221 · `factura_disponible` t/index.html:326 · `kit_whatsapp` index.html:945 · `marca_publica` shared/cuenta.js:512 · `mi_correo_guardar` index.html:1283 · `mi_correo_quitar` index.html:1290 · `ml_conectar` shared/extras.js:221 · `ml_desconectar` shared/extras.js:252 · `ml_pausar` shared/extras.js:251 · `ml_publicaciones` shared/extras.js:255 · `ml_sincronizar_mio` shared/extras.js:250 · `ml_vincular` shared/extras.js:264 · `ml_volver` shared/extras.js:219 · `mp_guardar` index.html:995 · `mp_pagar` t/index.html:349 · `mp_revisar` r/index.html:209 · `negocio_publico` index.html:480 · `ofertas_publicas` t/index.html:238 · `pedido_correo_guardar` t/index.html:340 · `pedido_factura_guardar` t/index.html:341 · `public_config` shared/cuenta.js:321 · `public_settings` shared/cuenta.js:97 · `quitar_equipo` index.html:1236 · `redeem_license` shared/cuenta.js:291 · `registrar_actividad` shared/cuenta.js:90 · `registrar_vistas` apps/catalogo/index.html:368 · `reglas` n/index.html:99 · `remove_my_push` shared/cuenta.js:226 · `responder_conexion` apps/contactos/index.html:146 · `revisar_comprobante` apps/pedidos/index.html:372 · `save_my_push` shared/cuenta.js:348 · `set_desc_premium` index.html:1303 · `set_foto_producto` apps/caja/app.js:736 · `set_mi_logo` index.html:1352 · `solicitar_conexion` apps/contactos/index.html:103 · `subir_comprobante` apps/catalogo/index.html:765 · `subscribe_negocio` t/index.html:367 · `tienda_publica` t/index.html:120 · `webhook_probar` index.html:1185 | |

📖 **Lecturas clave (guardar y mostrar '📴 datos de hace X min'):** tienda_info, my_account, pedidos_tienda, my_clients, catalog_of, inventario, hoy_negocio, mis_fichas, cfx_msg_lista.
<details><summary>📖 Todas las lecturas (58)</summary>

`bodegas_lista` shared/extras.js:158 · `boleta_estado` index.html:1004 🔴 · `catalog_of` index.html:683 · `catalogo_codigo` apps/caja/app.js:710 · `catalogo_codigos` index.html:683 · `catalogo_venta_ver` apps/caja/app.js:899 · `cfx_analisis_mio` index.html:823 · `cfx_carritos_mios` shared/extras.js:77 · `cfx_clave_lista` apps/pedidos/index.html:383 · `cfx_desc_lista` apps/pedidos/index.html:452 · `cfx_desc_validar` apps/catalogo/index.html:629 · `cfx_hilos_sin_leer` apps/pedidos/index.html:229 · `cfx_msg_hilo` apps/mensajes/index.html:219 🔴 · `cfx_msg_lista` apps/mensajes/index.html:149 🔴 · `cfx_msg_restantes` apps/mensajes/index.html:240 🔴 · `cfx_msg_sin_leer` index.html:1431 🔴 · `cfx_pago_estado` index.html:1243 🔴 · `conexiones_estado` index.html:1062 🔴 · `courier_estado` shared/extras.js:336 🔴 · `courier_etiqueta_ver` shared/extras.js:302 🔴 · `estadisticas_tienda` apps/pedidos/index.html:521 · `fotos_productos` apps/caja/app.js:903 🔴 · `fotos_publicas` t/index.html:219 🔴 · `giftcard_lista` shared/extras.js:32 · `giftcard_saldo` apps/catalogo/index.html:635 · `hoy_negocio` index.html:769 · `imagenes_publicaciones` apps/catalogo/index.html:345 🔴 · `inventario` apps/caja/app.js:100 · `mi_codigo` apps/contactos/index.html:91 · `mi_correo` index.html:1274 🔴 · `mi_equipo` index.html:1206 · `mi_marca_web` index.html:1062 · `mi_respaldo` index.html:1467 🔴 · `mis_avisos_stock` apps/catalogo/index.html:487 · `mis_conexiones` apps/contactos/index.html:115 · `mis_fichas` apps/fichas/app.js:510 · `mis_links_pago` index.html:966 · `mis_respuestas` apps/mensajes/index.html:270 · `ml_estado` shared/extras.js:220 🔴 · `mp_estado` index.html:979 🔴 · `my_account` shared/cuenta.js:64 🔴 · `my_clients` index.html:685 · `my_contacts` apps/mensajes/index.html:180 · `my_inbox` index.html:1392 · `my_offers` index.html:1422 · `notification_views` apps/fichas/app.js:999 · `pedido_proveedor` shared/extras.js:144 · `pedidos_tienda` index.html:1043 · `premium_info` index.html:1242 🔴 · `producto_minimo` shared/extras.js:135 · `proveedores_lista` shared/extras.js:118 · `registro_negocios_abierto` n/index.html:99 🔴 · `stock_catalogo` apps/catalogo/index.html:260 · `tienda_info` index.html:666 🔴 · `ver_pedido` apps/catalogo/index.html:713 · ``.from` select notifications` apps/fichas/app.js:996 · ``.from` select subscribers` apps/fichas/app.js:957 · ``.from` select textos` shared/cuenta.js:108

</details>

## 🚲 BiciTaller (repo Taller)

**Ya sin red hoy:** copia de `bt:cuenta` y `bt:publica` (shared/app.js:186, :199). Toda escritura va directo a `rpc()`/`.from()` → sin red no se anota nada. ⚠️ servicios/promos/bloqueos usan `.from().insert/update/delete` directo (no RPC): para la cola hay que pasarlos a RPC con p_op_id (o reintento idempotente por id).

| | Escritura | Dónde |
|---|---|---|
| 🟢 | ``.from` delete notificaciones` | shared/app.js:238 (+3) |
| 🟢 | ``.from` delete promos` | taller/taller.js:1284 |
| 🟢 | ``.from` delete servicios` | taller/taller.js:1225 |
| 🟢 | ``.from` insert promos` | taller/taller.js:1280 |
| 🟢 | ``.from` insert servicios` | taller/taller.js:1195 (+1) |
| 🟢 | `cliente_bici_guardar` | cliente/index.html:192 |
| 🟢 | `link_guardar` | taller/taller.js:1248 |
| 🟢 | `mi_perfil_guardar` | shared/app.js:252 |
| 🟢 | `taller_caja_anular` | taller/taller.js:1392 |
| 🟢 | `taller_caja_cobrar` | taller/taller.js:1325 |
| 🟢 | `taller_calificar` | taller/taller.js:785 |
| 🟢 | `taller_checklist` | taller/taller.js:779 |
| 🟢 | `taller_domicilio_config` | taller/taller.js:2134 |
| 🟢 | `taller_garantia_borrar` | taller/taller.js:2087 |
| 🟢 | `taller_garantia_guardar` | taller/taller.js:2073 |
| 🟢 | `taller_garantia_resolver` | taller/taller.js:2083 |
| 🟢 | `taller_guardar` | shared/app.js:279 (+2) |
| 🟢 | `taller_ingreso_guardar` | taller/taller.js:339 |
| 🟢 | `taller_pasaporte_borrar` | taller/taller.js:1894 |
| 🟢 | `taller_pasaporte_guardar` | taller/taller.js:1877 |
| 🟢 | `taller_plan_borrar` | taller/taller.js:1952 |
| 🟢 | `taller_plan_guardar` | taller/taller.js:1947 |
| 🟢 | `taller_plan_orden` | taller/taller.js:1988 |
| 🟢 | `taller_presupuesto` | taller/taller.js:764 |
| 🟢 | `taller_proveedor_borrar` | taller/taller.js:1627 |
| 🟢 | `taller_proveedor_guardar` | taller/taller.js:1622 |
| 🟢 | `taller_puntos_cfg` | taller/taller.js:2356 |
| 🟢 | `taller_recordatorio_borrar` | taller/taller.js:2320 |
| 🟢 | `taller_recordatorio_guardar` | taller/taller.js:2314 |
| 🟢 | `taller_recordatorio_hecho` | taller/taller.js:2413 |
| 🟢 | `taller_repuesto_borrar` | taller/taller.js:1601 |
| 🟢 | `taller_repuesto_guardar` | taller/taller.js:866 (+1) |
| 🟢 | `taller_revisar` | taller/taller.js:421 (+1) |
| 🟢 | `taller_socio_borrar` | taller/taller.js:1982 |
| 🟢 | `taller_socio_guardar` | taller/taller.js:1974 |
| 🟢 | `taller_usada_borrar` | taller/taller.js:1760 |
| 🟢 | `taller_usada_guardar` | taller/taller.js:1745 |
| 🟢 | ``.from` update notificaciones` | shared/app.js:237 (+1) |
| 🟢 | ``.from` update promos` | taller/taller.js:1280 |
| 🟢 | ``.from` update servicios` | taller/taller.js:1194 (+1) |
| 🟡 | ``.from` delete bloqueos` | taller/taller.js:510 (+1) |
| 🟡 | ``.from` insert bloqueos` | taller/taller.js:525 (+1) |
| 🟡 | `reserva_calificar` | r/index.html:288 |
| 🟡 | `reserva_cancelar` | r/index.html:323 |
| 🟡 | `reserva_domicilio` | t/index.html:329 |
| 🟡 | `reserva_presupuesto` | r/index.html:249 |
| 🟡 | `reserva_reagendar` | r/index.html:349 |
| 🟡 | `reservar` | t/index.html:325 |
| 🟡 | `taller_caja_vender` | taller/taller.js:1452 (+1) |
| 🟡 | `taller_devuelto` | taller/taller.js:431 |
| 🟡 | `taller_en_camino` | taller/taller.js:2095 |
| 🟡 | `taller_ingreso_nueva` | taller/taller.js:316 |
| 🟡 | `taller_orden_nueva` | taller/taller.js:319 |
| 🟡 | `taller_plan_usar` | taller/taller.js:2003 |
| 🟡 | `taller_puntos_canjear` | taller/taller.js:2384 |
| 🟡 | `taller_reserva_manual` | taller/taller.js:544 |
| 🟡 | `taller_ruta_orden` | taller/taller.js:2125 |
| 🟡 | `taller_stock_sumar` | taller/taller.js:1556 (+1) |
| 🔴 | `admin_auditoria` admin/admin.js:303 · `admin_calificacion_borrar` admin/admin.js:297 · `admin_calificaciones` admin/admin.js:290 · `admin_clientes` admin/admin.js:172 · `admin_config_guardar` shared/app.js:271 · `admin_premium` admin/admin.js:114 · `admin_push_claves` admin/admin.js:270 · `admin_socios` admin/admin.js:313 · `admin_suspender` admin/admin.js:130 · `admin_talleres` admin/admin.js:68 · `chat_enviar` shared/app.js:531 · `chat_limpiar` shared/app.js:541 · `config_publica` shared/app.js:188 · `directorio` d/index.html:63 · `garantia_reclamar` g/index.html:93 · `pasaporte_rastro` p/index.html:145 · `pasaporte_reportar` p/index.html:122 · `planes_publicos` t/index.html:165 · `push_guardar` shared/app.js:445 · `push_quitar` shared/app.js:295 · `registrar_visto` shared/app.js:209 · `reserva_comprobante` r/index.html:165 · `reserva_fotos` r/index.html:268 · `reserva_mp_pagar` r/index.html:147 · `reserva_mp_revisar` r/index.html:100 · `taller_caja_boleta` taller/taller.js:1423 · `taller_comprobante` taller/taller.js:414 · `taller_equipo_puesto` taller/taller.js:2187 · `taller_equipo_suspender` taller/taller.js:2192 · `taller_foto_borrar` taller/taller.js:811 · `taller_foto_subir` taller/taller.js:255 · `taller_google_guardar` taller/taller.js:1062 · `taller_limpiar_comprobantes` taller/taller.js:2436 · `taller_publico` t/index.html:132 · `taller_repuesto_foto` taller/taller.js:1587 · `taller_retiro_verificar` taller/taller.js:689 · `tienda_publica` t/index.html:173 · `usadas_publicas` t/index.html:198 | |

📖 **Lecturas clave (guardar y mostrar '📴 datos de hace X min'):** mi_cuenta, taller_panel, taller_reservas, taller_clientes, taller_caja, taller_stock, select servicios/promos/bloqueos, taller_trabajo.
<details><summary>📖 Todas las lecturas (49)</summary>

`admin_resumen` admin/admin.js:41 🔴 · `cfx_pago_estado` cliente/index.html:141 🔴 · `chat_leer` shared/app.js:522 🔴 · `chat_lista` shared/app.js:485 🔴 · `cliente_bicis` cliente/index.html:179 · `cliente_estilo` shared/app.js:246 · `cliente_inicio` cliente/index.html:100 · `cliente_puntos` cliente/index.html:156 · `dias_libres` t/index.html:266 · `domicilio_info` t/index.html:308 · `entrega_estimada` t/index.html:301 · `garantia_ver` g/index.html:61 · `horas_libres` t/index.html:277 · `mi_cuenta` shared/app.js:204 🔴 · `mi_respaldo` taller/taller.js:2435 🔴 · `pasaporte_ver` p/index.html:76 · `registro_info` n/index.html:78 🔴 · `reserva_ver` r/index.html:300 · `taller_caja` taller/taller.js:1358 · `taller_cliente_bicis` taller/taller.js:290 · `taller_clientes` taller/taller.js:130 · `taller_domicilio` taller/taller.js:2152 · `taller_estadisticas` taller/taller.js:2227 · `taller_estado` taller/taller.js:224 · `taller_fotos` taller/taller.js:794 🔴 · `taller_garantia` taller/taller.js:2050 · `taller_garantias` taller/taller.js:2026 · `taller_panel` taller/taller.js:36 · `taller_pasaporte` taller/taller.js:1840 · `taller_pasaportes` taller/taller.js:1806 · `taller_planes` taller/taller.js:1905 · `taller_puntos` taller/taller.js:2332 · `taller_recordatorio_ver` taller/taller.js:2324 · `taller_recordatorios` taller/taller.js:2398 · `taller_referidos` taller/taller.js:393 · `taller_reporte` taller/taller.js:2271 · `taller_repuestos_fabrica` taller/taller.js:1565 · `taller_reservas` taller/taller.js:76 · `taller_ruta` taller/taller.js:2104 · `taller_servicios_fabrica` taller/taller.js:1206 · `taller_stock` taller/taller.js:1507 · `taller_trabajo` taller/taller.js:905 · `taller_usada` taller/taller.js:1679 · `taller_usadas` taller/taller.js:1661 · `usada_ver` u/index.html:63 · ``.from` select bloqueos` taller/taller.js:458 · ``.from` select notificaciones` shared/app.js:235 · ``.from` select promos` taller/taller.js:72 · ``.from` select servicios` taller/taller.js:71

</details>

## 🅿️ Estaciona (repo Estacionamiento)

**Ya sin red hoy:** copia de `est:cuenta`, `est:aj`, filtros del mapa (js/base.js:276, :289; js/mapa.js:8). Toda escritura va directo a `rpc()` → sin red no se anota nada.

| | Escritura | Dónde |
|---|---|---|
| 🟢 | `bloquear` | js/app.js:531 (+2) |
| 🟢 | `borrar_estacionamiento` | js/app.js:624 (+1) |
| 🟢 | `borrar_notificacion` | js/app.js:1257 |
| 🟢 | `borrar_patente` | js/app.js:846 |
| 🟢 | `calificar` | js/app.js:908 |
| 🟢 | `cierre_borrar` | js/app.js:817 |
| 🟢 | `cierre_guardar` | js/app.js:819 |
| 🟢 | `descuento_guardar` | js/app.js:767 |
| 🟢 | `favorito` | js/app.js:152 |
| 🟢 | `frecuentes_guardar` | js/app.js:803 |
| 🟢 | `guardar_alerta` | js/app.js:1058 (+1) |
| 🟢 | `guardar_estacionamiento` | js/app.js:642 |
| 🟢 | `guardar_link` | js/app.js:881 |
| 🟢 | `guardar_patente` | js/app.js:849 |
| 🟢 | `guardar_perfil` | js/app.js:1073 |
| 🟢 | `marcar_leidas` | js/app.js:1259 |
| 🟢 | `tarifa_guardar` | js/app.js:791 |
| 🟡 | `cerrar_arriendo` | js/app.js:357 (+2) |
| 🟡 | `espera_anotar` | js/app.js:157 |
| 🟡 | `pase_arriendo` | js/app.js:326 |
| 🟡 | `patente_arriendo` | js/app.js:403 |
| 🟡 | `pedir_extension` | js/app.js:380 (+1) |
| 🟡 | `renovar_arriendo` | js/app.js:373 |
| 🟡 | `responder_arriendo` | js/app.js:352 (+1) |
| 🟡 | `responder_extension` | js/app.js:359 (+1) |
| 🟡 | `solicitar_arriendo` | js/app.js:215 |
| 🔴 | `abrir_conversacion` js/app.js:485 · `acceso_validar` js/app.js:738 · `admin_config` js/admin.js:216 · `admin_conversacion` js/admin.js:111 · `admin_denuncias` js/admin.js:92 · `admin_estacionamientos` js/admin.js:184 · `admin_guardar_ajustes` js/admin.js:259 · `admin_guardar_config` js/admin.js:248 · `admin_ocultar` js/admin.js:207 · `admin_premium` js/admin.js:156 · `admin_prueba_push` js/admin.js:266 · `admin_resolver_denuncia` js/admin.js:122 · `admin_resolver_verificacion` js/admin.js:86 · `admin_suspender` js/admin.js:166 · `admin_usuarios` js/admin.js:133 · `admin_verificaciones` js/admin.js:69 · `ajustes_publicos` js/base.js:289 · `arriendo_mp_auto` js/app.js:367 · `arriendo_mp_auto_quitar` js/app.js:372 · `arriendo_mp_auto_revisar` js/app.js:237 · `arriendo_mp_pagar` js/app.js:341 · `arriendo_mp_revisar` js/app.js:232 · `borrar_conversacion` js/app.js:973 · `canjear_key` js/app.js:1179 · `comprobante_extension` js/app.js:377 · `denunciar` js/app.js:503 · `enviar_mensaje` js/app.js:966 · `enviar_verificacion` js/app.js:1138 · `guardar_push` js/base.js:358 · `quitar_push` js/base.js:369 · `soporte` js/app.js:925 · `subir_comprobante` js/app.js:349 | |

📖 **Lecturas clave (guardar y mostrar '📴 datos de hace X min'):** mi_cuenta, panel, mis_estacionamientos, mis_arriendos, mis_patentes, mis_notificaciones, ganancias, mapa (solo última vista).
<details><summary>📖 Todas las lecturas (24)</summary>

`admin_resumen` js/admin.js:40 🔴 · `cfx_precios` js/app.js:1151 🔴 · `cierres_mios` js/app.js:808 · `contadores` js/app.js:1285 · `esperas_mias` js/app.js:827 · `estacionamiento_detalle` js/app.js:103 · `estado_estacionamiento` js/app.js:144 · `frecuentes` js/app.js:796 · `ganancias` js/app.js:772 · `leer_mensajes` js/app.js:931 🔴 · `mapa` js/mapa.js:158 · `mi_cuenta` js/base.js:302 🔴 · `mi_respaldo` js/app.js:1066 🔴 · `mis_arriendos` js/app.js:240 · `mis_conversaciones` js/app.js:916 🔴 · `mis_estacionamientos` js/app.js:694 · `mis_estadisticas` js/app.js:893 · `mis_favoritos` js/app.js:855 · `mis_links` js/app.js:864 · `mis_modulos` js/app.js:721 · `mis_notificaciones` js/app.js:1237 · `mis_patentes` js/app.js:171 · `panel` js/app.js:457 · `perfil_publico` js/app.js:513 🔴

</details>

## 💈 Barbería (repo Barberia)

**Ya sin red hoy:** solo tema/color/rubro en localStorage (shared/core.js:316). Toda escritura va directo a `.rpc()` → sin red no se anota nada.

| | Escritura | Dónde |
|---|---|---|
| 🟢 | `anotar_corte` | equipo/equipo.js:726 (+2) |
| 🟢 | `bloquear_contacto` | shared/chat.js:177 (+1) |
| 🟢 | `borrar_corte` | equipo/equipo.js:823 |
| 🟢 | `borrar_oferta` | equipo/equipo.js:1336 |
| 🟢 | `borrar_servicio` | equipo/equipo.js:1296 |
| 🟢 | `calificar_barberia` | cliente/cliente.js:572 |
| 🟢 | `calificar_cliente` | equipo/equipo.js:505 |
| 🟢 | `descartar_devolucion` | equipo/equipo.js:221 |
| 🟢 | `guardar_barberia` | equipo/equipo.js:1093 (+5) |
| 🟢 | `guardar_barbero` | equipo/equipo.js:1128 |
| 🟢 | `guardar_cliente` | equipo/equipo.js:1058 |
| 🟢 | `guardar_oferta` | equipo/equipo.js:1332 |
| 🟢 | `guardar_perfil` | shared/perfil.js:181 (+2) |
| 🟢 | `guardar_servicio` | equipo/equipo.js:1238 (+4) |
| 🟢 | `guardar_tiempos` | equipo/equipo.js:1712 |
| 🟢 | `limpiar_avisos` | shared/avisos.js:95 (+1) |
| 🟢 | `marcar_vistos` | shared/avisos.js:72 (+2) |
| 🟢 | `membresia_guardar` | equipo/equipo.js:1652 |
| 🟢 | `ocultar_aviso` | shared/avisos.js:71 (+1) |
| 🟢 | `portafolio_borrar` | equipo/equipo.js:1456 |
| 🟢 | `producto_guardar` | equipo/equipo.js:1514 |
| 🟢 | `quitar_lista_negra` | equipo/equipo.js:992 |
| 🟢 | `set_agenda_abierta` | equipo/equipo.js:235 (+1) |
| 🟡 | `anular_mia` | cliente/cliente.js:531 |
| 🟡 | `borrar_bloqueo` | equipo/equipo.js:614 |
| 🟡 | `confirmar_hora` | equipo/equipo.js:210 (+1) |
| 🟡 | `crear_hora` | equipo/equipo.js:583 |
| 🟡 | `giftcard_anular` | equipo/equipo.js:1579 |
| 🟡 | `giftcard_canjear` | equipo/equipo.js:1552 |
| 🟡 | `giftcard_crear` | equipo/equipo.js:1563 |
| 🟡 | `guardar_bloqueo` | equipo/equipo.js:604 |
| 🟡 | `marcar_devuelto` | equipo/equipo.js:215 (+1) |
| 🟡 | `marcar_hora` | equipo/equipo.js:463 (+1) |
| 🟡 | `membresia_usar` | equipo/equipo.js:1613 |
| 🟡 | `mover_hora` | equipo/equipo.js:518 |
| 🟡 | `producto_vender` | equipo/equipo.js:717 (+1) |
| 🟡 | `reagendar_mia` | cliente/cliente.js:556 |
| 🟡 | `rechazar_hora` | equipo/equipo.js:253 |
| 🟡 | `reserva_calificar` | r/r.js:174 |
| 🟡 | `reserva_cancelar` | r/r.js:192 |
| 🟡 | `reserva_reagendar` | r/r.js:219 |
| 🟡 | `reservar` | cliente/cliente.js:437 |
| 🟡 | `unirse_espera` | cliente/cliente.js:382 |
| 🟡 | `ya_abone` | cliente/cliente.js:485 |
| 🔴 | `admin_activar` admin/admin.js:248 · `admin_auditoria` admin/admin.js:467 · `admin_barberia` admin/admin.js:287 · `admin_barberias` admin/admin.js:77 · `admin_borrar_calificacion` admin/admin.js:460 · `admin_calificaciones` admin/admin.js:453 · `admin_dias` admin/admin.js:252 · `admin_guardar_reglas` admin/admin.js:413 · `admin_guardar_socio` admin/admin.js:504 · `admin_por_vencer` admin/admin.js:132 · `admin_quitar_premium` admin/admin.js:246 · `admin_reportes` admin/admin.js:77 · `admin_resolver_reporte` admin/admin.js:116 · `admin_secreto` admin/admin.js:438 · `admin_socios` admin/admin.js:490 · `admin_suspender` admin/admin.js:278 · `admin_uso` admin/admin.js:77 · `admin_usuarios` admin/admin.js:197 · `ajustes_publicos` shared/cuenta.js:234 · `aviso_prueba` admin/admin.js:447 · `barberia_publica` index.html:100 · `cambiar_negocio` index.html:170 · `cfx_chat_iniciar` admin/admin.js:147 · `chat_borrar` shared/chat.js:175 · `chat_imagen` shared/chat.js:148 · `chat_mensajes` shared/chat.js:127 · `chat_restantes` shared/chat.js:94 · `clave_cambiada` shared/cuenta.js:152 · `config_publica` shared/cuenta.js:205 · `crear_negocio` equipo/equipo.js:1791 · `eliminar_cuenta` admin/admin.js:335 · `eliminar_mi_cuenta` shared/perfil.js:212 · `enviar_mensaje` shared/chat.js:81 · `guardar_dominio` equipo/equipo.js:1813 · `guardar_push` shared/cuenta.js:217 · `membresia_mp_auto` cliente/cliente.js:185 · `membresia_mp_auto_quitar` cliente/cliente.js:197 · `membresia_mp_auto_revisar` cliente/cliente.js:191 · `portafolio_agregar` equipo/equipo.js:1445 · `probar_premium` shared/perfil.js:135 · `quitar_push` shared/cuenta.js:143 · `ref_publico` registro/registro.js:17 · `reportar_mensaje` shared/chat.js:166 · `reserva_comprobante` r/r.js:157 · `reserva_mp_pagar` cliente/cliente.js:469 · `reservar_invitado` b/b.js:256 · `tienda_por_dominio` shared/cuenta.js:76 · `vista_publica` b/b.js:25 | |

📖 **Lecturas clave (guardar y mostrar '📴 datos de hace X min'):** mi_cuenta, ver_barberia, mis_pendientes, ver_caja, mis_clientes, productos_lista, resumen_mes, mis_horas, ocupacion, mis_avisos.
<details><summary>📖 Todas las lecturas (38)</summary>

`admin_resumen` admin/admin.js:77 🔴 · `admin_secretos_estado` admin/admin.js:428 🔴 · `avisos_de_reserva` equipo/equipo.js:445 · `avisos_enviados` shared/avisos.js:81 · `bar_caja_boleta_ver` equipo/equipo.js:770 🔴 · `cfx_pago_estado` shared/perfil.js:121 🔴 · `cfx_precios` shared/perfil.js:70 🔴 · `chat_lista` shared/chat.js:19 🔴 · `espera_resumen` equipo/equipo.js:116 · `estadisticas` equipo/equipo.js:1357 · `giftcard_buscar` equipo/equipo.js:1550 · `giftcard_lista` equipo/equipo.js:1584 · `membresia_lista` equipo/equipo.js:1604 · `mi_cuenta` shared/cuenta.js:87 🔴 · `mi_membresia` cliente/cliente.js:150 · `mi_respaldo` equipo/equipo.js:897 🔴 · `mis_avisos` shared/avisos.js:63 · `mis_calificaciones` equipo/equipo.js:1830 · `mis_clientes` equipo/equipo.js:44 · `mis_contactos` shared/chat.js:44 · `mis_horas` cliente/cliente.js:49 · `mis_pendientes` equipo/equipo.js:107 · `mis_referidos` equipo/equipo.js:1906 · `mis_sellos` cliente/cliente.js:157 · `no_vuelven` equipo/equipo.js:308 · `ocupacion` cliente/cliente.js:54 · `ocupacion_publica` b/b.js:80 🔴 · `portafolio_lista` equipo/equipo.js:1449 · `productos_fabrica` equipo/equipo.js:1486 · `productos_lista` equipo/equipo.js:698 · `resumen` shared/avisos.js:33 · `resumen_mes` equipo/equipo.js:296 · `servicios_fabrica` equipo/equipo.js:1246 · `ultima_conexion` shared/chat.js:97 · `ver_barberia` cliente/cliente.js:48 · `ver_caja` equipo/equipo.js:113 · `ver_comprobante` equipo/equipo.js:525 🔴 · `ver_lista_negra` equipo/equipo.js:964

</details>

## Resumen

| App | 🟢 | 🟡 | 🔴 | 📖 |
|---|---|---|---|---|
| 💼 Billetera (repo Emprendedor) · PILOTO | 26 | 7 | 40 | 39 |
| 🚀 Despega (repo Aplicaciones) | 29 | 18 | 72 | 58 |
| 🚲 BiciTaller (repo Taller) | 40 | 18 | 38 | 49 |
| 🅿️ Estaciona (repo Estacionamiento) | 17 | 9 | 32 | 24 |
| 💈 Barbería (repo Barberia) | 23 | 21 | 48 | 38 |

## Notas para las partes 2–6
- **Parte 3 (p_op_id)**: solo las filas 🟢/🟡 de arriba. 📖 marcadas 🔴 = lectura de algo que igual necesita red (se muestra la copia, sin botón de acción).
- **🟡 qué se confirma**: reservas/horas (reservar, confirmar/mover/rechazar_hora, reserva_*, bloqueos), stock (set_stock, stock_sumar, caja_descontar, producto_vender, taller_caja_vender, taller_stock_sumar), canjes/saldos (giftcard_*, puntos_canjear, membresia_usar, plan_usar), fiado con límite (registrar_movimiento, pagar_fiado — Billetera ya lo maneja con 'Anotar igual'), arriendos/extensiones de Estaciona, pedidos (crear/cancelar/actualizar_pedido).
- **Pantallas de cliente final** (cliente/ de Barbería y BiciTaller, catálogo de Despega): mismas reglas, pero reservar como invitado y pagar = 🔴.
- **Despega**: Caja y Diseños ya son locales → parte 4 los pasa a CFX_COLA por venta (no 'subir caja.json entero'); el respaldo diario se queda como red de seguridad.
- **Billetera**: migrar `lc-cola-<uid>` a CFX_COLA al abrir (sin perder pendientes) y mantener la pantalla Por subir enlazada a la bandeja.
- **BiciTaller**: `.from()` directo en servicios/promos/bloqueos/notificaciones → pasar a RPC (o upsert por id generado en el teléfono) para que sea idempotente.
- Clasificación hecha por nombre + revisión; si una parte ve un caso mal clasificado, lo corrige aquí con 1 línea.
- Parte 4: `registrar_recordatorio` (Billetera) en verdad 🔴 (abre WhatsApp/push); `pagar_fiado`/`pagar_cuota` necesitan la consulta previa del servidor → sin red se anota como Abono.
