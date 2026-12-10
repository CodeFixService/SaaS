# 📴 G199 · Informe final: las apps funcionan SIN INTERNET

Cadena de 6 chats (10/12/2026). **Nada está en main**: todo en ramas, listo para revisar y publicar.

## Qué funciona sin red (por app)
Regla común (núcleo `cola.js`, en las 6): lo anotado sin señal queda **⏳ en el teléfono** y se sube **solo** al volver la red
(al abrir, al volver la señal y cada 30 s). Arriba sale **"📴 Sin conexión · ⏳ N pendientes"** (tocar = bandeja).
Nunca se duplica (el servidor recuerda cada envío: `cfx_op`). Si el servidor rechaza algo al volver (hora tomada, sin stock, límite)
queda **⚠️ en la bandeja con el motivo** → Reintentar o Descartar. Las pantallas clave muestran la última copia ("📴 datos de hace X").
Con internet todo funciona igual que antes.

| App | ✅ Se anota sin red | 🟡 Se confirma al volver | 🔴 Necesita red (aviso) |
|---|---|---|---|
| 💼 Billetera | Movimientos, caja, clientes, productos, categorías (la cola vieja se migró sola) | Fiado con límite ("Anotar igual") | Pagar fiado/cuota (sin red: anotarlo como Abono), recordatorios WhatsApp/push, pagos |
| 🚀 Despega | Caja (ventas, gastos, anulaciones) y Diseños (se publican solos después); varios teléfonos se juntan | Stock (caja_descontar) | Pagos MP/Flow, boleta/factura SII, courier, vitrina pública |
| 🚲 BiciTaller | Servicios, promos, días cerrados y el resto de lo 🟢 del inventario | Caja/stock, reservas | Avisos (lista), reservar/pagar como invitado (t/ r/), pagos |
| 🅿️ Estaciona | Patentes, estacionamientos, tarifas, favoritos, alertas, cierres | Arriendos, extensiones, lista de espera | Mapa, pagos, chat |
| 💈 Barbería | Cortes en caja, servicios, ofertas, clientes, tiempos, perfil, avisos | Horas/reservas (crear, mover, confirmar, anular), productos, gift cards, membresías, bloqueos | Pagos, chat, fotos, admin, reservar como invitado (/b/ /r/) |

## Ramas (en los 6 repos: SaaS, Aplicaciones, Barberia, Emprendedor, Taller, Estacionamiento)
La última contiene todo lo anterior: **`claude/g199-p6-barberia-cierre-1796909314`**.
(Partes: p1-inventario-1796882827 · p2-nucleo-1796882884 · p3-servidor-1796883173 · p4-piloto-1796883533 · p5-taller-estaciona-1796908909 · p6-barberia-cierre-1796909314.)

## SQL (se instala solo con "⬆️ Actualizar base" al subir la versión `bd`)
- Núcleo `nucleo/sql/cola.sql` (tabla `cfx_ops` + despachador `cfx_op`) → ya va dentro de instalar.sql/schema.sql de **las 6**.
- Despega: `caja_registros` + `caja_registro_guardar` + `caja_registros_desde` (instalar.sql).
- BiciTaller: `taller_fila_guardar` / `taller_fila_borrar` (schema.sql → `node supabase/generar.mjs`).
- Ninguna RPC antigua cambió de firma (apps viejas siguen funcionando). Probado solo en la base local.

## Pasos para publicar (Josué)
1. Claude (chat nuevo): en cada repo `git fetch origin claude/g199-p6-barberia-cierre-1796909314 && git checkout FETCH_HEAD`.
2. Claude: `python3 SaaS/nucleo/versiones.py --subir saas despega barberia billetera bicitaller estaciona` (bd en las 6: cambió el SQL del núcleo).
3. Claude: pruebas `cd SaaS/pruebas && node g199a.js` (modo avión de las 6) → `git push origin HEAD:main` en los 6.
4. Josué: Cloudflare → **Listo** en las 6.
5. Josué: en cada app → ⚙️ Ajustes → **⬆️ Actualizar base** (o se actualiza sola).
6. Josué: probar en el teléfono: modo avión → anotar algo → ver "⏳ 1 pendiente" → quitar modo avión → se sube solo.
7. Recordar a los clientes con iPhone: **instalar la app** (si no, iOS puede borrar lo guardado).

## Pruebas
`SaaS/pruebas/g199a.js` corre todo: g199b (núcleo, en las 6) · g199c (servidor, 6 bases) · g199d (Billetera + Despega) · g199e (BiciTaller + Estaciona) · g199f (Barbería). Cada una falla con el código viejo.

## Riesgos / notas
- 🧹 "Limpiar y abrir" (CM) ya NO borra la bandeja de pendientes (parte 6).
- Sesión: la app abre sin red con la cuenta guardada (Barbería 3 días; las demás según su app); lo pendiente solo se sube con la misma cuenta.
- Barbería/BiciTaller: lo anotado sin red no aparece en la lista hasta que sube (sale el aviso ⏳ y la bandeja).
