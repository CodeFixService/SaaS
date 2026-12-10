# 🧩 MÓDULOS · Evaluación de todas las apps (G199, 10/12/2026)

Fuente: fichas de `cfx_modulos_fichas(...)` en el instalar.sql de cada app + catálogo del núcleo (`nucleo/sql/modulos_venta.sql`) +
estado real de las 6 bases por el túnel (`cfx_tunel_modulos`, 10/12: venta de módulos APAGADA en todas, todavía sin clientes que paguen).

**Leyenda:** ✅ ya lo tiene · 🆕 agregado en G199 · 🟢 conviene (en la cadena G199, abajo) · 🔀 lo tiene con otro nombre/motor (unificar) · ⚪ no aplica (y por qué)
Apps: **Despega** (tienda) · **Barbería** (agenda) · **Billetera** (cobranza; sus clientes NO tienen cuenta, solo link) · **BiciTaller** (órdenes de trabajo) · **Estaciona** (personas que arriendan; una sola cuenta).
CM no lleva módulos (regla).

## 1. Universales (sirven a todo negocio)
| Módulo | Despega | Barbería | Billetera | BiciTaller | Estaciona | Motor |
|---|---|---|---|---|---|---|
| 🎬 estudio · Estudio de contenido | ✅ | ✅ | ✅ | ✅ | ✅ | núcleo |
| 🔁 suscripciones · Compras/cobros recurrentes | ✅ | ✅ | ✅ | ✅ | ✅ | núcleo |
| 📣 promos · Promo destacada | ✅ | ✅ | ⚪ sin app de clientes | ✅ | 🆕 G199 a | núcleo |
| 🧮 contador · Link para el contador | 🟢 | 🟢 | ✅ | 🟢 | 🟢 | Billetera → pasar al núcleo |
| 💵 cierre_caja · Caja (abrir → cerrar) | ✅ | ✅ | ✅ | ✅ | ✅ | núcleo (G198 parte 5) |
| ⭐ resenas · Reseñas en Google | 🟢 | ✅ | ⚪ cobranza | ✅ | ⚪ personas, sin ficha Google | 2 copias → núcleo |
| 🎁 giftcards · Gift cards | ✅ | ✅ | ⚪ | 🟢 | ⚪ | Despega/Barbería → núcleo |
| 🎟️ fidelidad (sellos / puntos / frecuentes) | ✅ sellos | 🔀 sellos propio | ⚪ | 🔀 puntos | 🔀 frecuentes | 4 motores → 1 (núcleo fidelidad.sql) |
| 📣 campanas · Campañas automáticas | ✅ | ✅ | ⚪ (ya tiene escalonado/aviso_vence) | 🟢 | ⚪ | 2 copias |

## 2. Por rubro (sirven a 2–3 apps)
| Módulo | Despega | Barbería | Billetera | BiciTaller | Estaciona | Nota |
|---|---|---|---|---|---|---|
| 📦 stock + proveedor (proveedores / productos / stock) | ✅ proveedores | 🔀 productos | ⚪ | 🔀 stock | ⚪ | mismo concepto, 3 motores |
| 🔁 plan mensual (membresia / plan_mant) | 🔀 suscripciones | ✅ membresia | ⚪ | ✅ plan_mant | ⚪ | se parecen a 🔁 suscripciones del núcleo: revisar si se funden |
| ⏳ lista de espera (espera / avisame) | ⚪ | ✅ espera | ⚪ | ⚪ | ✅ avisame | igual idea, motores distintos (INNECESARIO unir: no hay 3.ª app) |
| 💳 antifalta | ⚪ | ✅ | ⚪ | 🟢 (reservas que no llegan) | ⚪ ya se paga antes | |
| 🚐 domicilio | ⚪ | 🟢 barbero a domicilio | ⚪ | ✅ | ⚪ | |
| 🖼️ portafolio | ⚪ | ✅ | ⚪ | 🟢 fotos de trabajos | ⚪ | |
| ✅ presupuesto por link | 🟢 cotización | ⚪ | ⚪ | ✅ | ⚪ | |
| 🛡️ garantias | 🟢 garantía de productos | ⚪ | ⚪ | ✅ | ⚪ | |
| 📤 cuentas_pagar | 🟢 deudas con proveedores | ⚪ | ✅ | ⚪ | ⚪ | |
| 🏷️ cupones del negocio | ✅ | 🟢 | ⚪ | 🟢 | ⚪ (tiene descuento por estadía, no cupones) | núcleo fidelidad.sql |
| 📅 calendario (cerrar fechas) | ⚪ | 🔀 horario propio | ⚪ | ⚪ | ✅ | |

## 3. Exclusivos (bien donde están; no se copian)
- **Despega:** chat, calificaciones, carrito, analisis, estadisticas, equipo, redes, webhooks, medicion, dominio, sucursales, mercadolibre, courier.
- **Barbería:** recordatorios, agenda_redes, otro_negocio (barbería + spa).
- **Billetera:** acuerdo, escalonado, gastos_fijos, aviso_vence.
- **BiciTaller:** aviso_lista, mantencion, certificadas, tradein, pasaporte.
- **Estaciona:** destacar, acceso, descuentos, ganancias, tarifas.
(chat / calificaciones / estadísticas existen gratis dentro de otras apps: NO se vuelven módulo allá, porque lo que ya funciona no se quita (🛡️).)

## 4. Cadena G199 (un bloque por chat, núcleo primero; cada uno: motor en nucleo/ → gancho por app → ficha al final de la lista, llega APAGADO)
- ✅ **G199 a** · 📣 promos → Estaciona (gancho `cfx_promo_negocios_app` = quienes le arrendaron · Más → 📣 Promo destacada · Estaciona 2.90 bd 91 · prueba g199a.js).
- **G199 b** · 🧮 contador al núcleo (`nucleo/sql/contador.sql` + `contador.js`; gancho `cfx_contador_app(negocio, mes)` → ventas/gastos/cobros) → Despega, Barbería, BiciTaller, Estaciona. Billetera pasa a usar el del núcleo sin perder links. NECESARIO: todo negocio en Chile le manda el mes a su contador.
- ✅ **G199 c** · 💵 caja → hecho por G198 parte 5 (caja universal del núcleo en las 5).
- **G199 d** · ⭐ resenas al núcleo (une Barbería + BiciTaller) → Despega. ÚTIL.
- **G199 e** · 🎁 giftcards al núcleo (une Despega + Barbería) → BiciTaller. ÚTIL.
- **G199 f** · 🟢 sueltos que suman: presupuesto + garantias → Despega · domicilio → Barbería · antifalta + portafolio → BiciTaller · cuentas_pagar → Despega · cupones → Barbería/BiciTaller. ÚTIL.
- **Después (riesgo de datos, solo con OK de Josué):** 🎟️ fidelidad única (sellos/puntos/frecuentes) · 📦 stock único · 🔁 plan mensual dentro de suscripciones.
