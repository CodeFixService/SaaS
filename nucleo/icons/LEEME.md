# Íconos del núcleo

✅ **«Reserva»** (check de cinta menta → oro con destellos y la palabra «Reserva», fondo turquesa → índigo; reemplaza al calendario con moneda): ícono universal de las apps de reservas
(Barbería y Spa, rama `spa-rubro` de Barberia, paso 5). Fuente: `reserva.svg`; los PNG se generaron desde el SVG con Chromium/Playwright.

| Archivo | En la app va como |
|---|---|
| `reserva.svg` | `icons/reserva.svg` (favicon SVG + entrada `sizes: any` del manifest) |
| `reserva-192.png` | `icons/icon-192.png` |
| `reserva-512.png` | `icons/icon-512.png` |
| `reserva-maskable-512.png` | `icons/icon-maskable-512.png` (dibujo al 72 %, dentro de la zona segura) |
| `reserva-badge.png` | `icons/badge.png` (silueta blanca de las notificaciones) |

`sincronizar.py` todavía no copia íconos: cada app tiene los suyos en `icons/`. La franja «otras apps» de `ayuda.js` usa el `icons/icon-192.png` de cada app.
