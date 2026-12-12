#!/usr/bin/env python3
"""CodeFix · Núcleo · Copia los archivos comunes a cada app y los enlaza en sus páginas.

Uso:  python3 nucleo/sincronizar.py /ruta/a/los/repos      (carpeta que contiene saas, emprendedor, barberia, …)
Hace en cada repositorio:
  1b. Módulos opcionales (OPCIONAL: tienda.js y despacho.js de la tienda) solo a las apps que los usan.
  1. Copia los scripts de JS (seguro, humano, carga y cola [G199 📴 sin internet] en el <head>; iconos, instalar, barra, ui, auto, fotos, voz, respaldo, pagos, verificar, premium, ayuda, datos, vitrina) y tema.css a la carpeta que usa esa app.
  2. Enlaza Bootstrap (solo utilidades, antes del CSS propio) y tema.css en cada página (después del CSS propio) y los scripts al final del <body>, si faltan.
  3. Agrega los archivos a la lista del service worker (para que funcionen sin internet).
  4. Crea icons/badge.png (ícono chico de las notificaciones de Android, insignia.py) si falta o cambió el ícono.
  5. Escribe nucleo.json con la versión del núcleo (el Centro de Mando la muestra en cada tarjeta).
  6. SQL común (nucleo/sql/*.sql: pagos, administración e inventario): lo pone entre las marcas "-- >>> CFX núcleo" y "-- <<< CFX núcleo"
     de cada instalar.sql (BiciTaller: schema.sql y luego node supabase/generar.mjs). <CHK> = cómo exige ser admin cada app.
  7. Copia _headers (encabezados de seguridad y caché de Cloudflare) a la raíz.
  8. Escribe nucleo/proyectos.json (URL y clave anon públicas de cada app): lo usan salud.yml y respaldo.yml de GitHub Actions.
  9. Revisa que version.json y el código digan la misma versión en cada app (versiones.py). Si no calzan, avisa y sale con error:
     así nunca se publica una versión que deja la app pidiendo "Actualizar" sin fin. Para subir versión: versiones.py --subir.
No toca nada más: ni la base de datos, ni la lógica de cada app. Se puede correr las veces que quieras.
"""
import json, os, re, shutil, subprocess, sys
sys.dont_write_bytecode = True  # sin __pycache__ en el repo
from insignia import insignia
from versiones import carpeta, revisar

AQUI = os.path.dirname(os.path.abspath(__file__))
VERSION = json.load(open(os.path.join(AQUI, 'nucleo.json')))['nucleo']
# repo → (carpeta de los .js, carpeta del .css, archivo del service worker)
APPS = {  # G112: Cerebro (contenido) retirado; su motor vive en el CM (🎬 Estudio)
    'saas': ('shared', 'shared', 'sw.js'),
    'emprendedor': ('js', 'css', 'sw.js'),
    'Aplicaciones': ('shared', 'shared', 'sw.js'),
    'barberia': ('shared', 'shared', 'sw.js'),
    'taller': ('shared', 'shared', 'sw.js'),
    'estacionamiento': ('js', 'css', 'sw.js'),
}
# repo → (archivo SQL donde va el bloque común, chequeo de administrador de esa app)
SQL = {
    'saas': ('supabase/instalar.sql', 'public.super_check()'),
    'emprendedor': ('supabase/instalar.sql', 'privado.solo_admin()'),
    'Aplicaciones': ('supabase/instalar.sql', 'public.cfx_es_admin()'),
    'barberia': ('supabase/instalar.sql', 'public.cfx_es_admin()'),
    'taller': ('supabase/schema.sql', 'public.admin_check()'),
    'estacionamiento': ('supabase/instalar.sql', 'public.cfx_es_admin()'),
}
INI, FIN = '-- >>> CFX núcleo (no editar aquí: se copia de saas/nucleo/sql con sincronizar.py)', '-- <<< CFX núcleo'
TABLA = re.compile(r'create table (?:if not exists )?((?:public|privado)\.[a-z_]+)', re.I)
CABEZA = ('seguro.js', 'humano.js', 'equipos.js', 'carga.js', 'cola.js')  # G199: cola.js (📴 bandeja de salida sin internet) · van primero en el <head> (antes de que la app cree su conexión a Supabase)
JS = ('iconos.js', 'instalar.js', 'barra.js', 'ui.js', 'auto.js', 'fotos.js', 'voz.js', 'respaldo.js', 'pagos.js', 'verificar.js', 'premium.js', 'empresa.js', 'ayuda.js', 'datos.js', 'vitrina.js', 'filtro.js', 'limpiar.js', 'buscar.js')
# Módulos de JS opcionales: se copian solo a las apps que los usan (la app los enlaza donde corresponde; no van en todas las páginas).
OPCIONAL = {'Aplicaciones': ('estudio.js', 'recurrente.js', 'cierre.js', 'est-motor.js', 'est-importador.js', 'est-links.js', 'tienda.js', 'despacho.js', 'modulos.js', 'qr.js', 'comprobante.js', 'impresora.js', 'tap.js', 'contador.js', 'resenas.js', 'giftcards.js', 'cupones.js'), 'saas': ('est-motor.js', 'est-importador.js', 'est-links.js', 'qr.js', 'comprobante.js', 'impresora.js'), 'barberia': ('estudio.js', 'recurrente.js', 'cierre.js', 'est-motor.js', 'est-importador.js', 'est-links.js', 'qr.js', 'modulos.js', 'comprobante.js', 'impresora.js', 'boleta.js', 'contador.js', 'resenas.js', 'giftcards.js', 'cupones.js'),  # G37: comprobante + impresora · G39: módulos
            'emprendedor': ('estudio.js', 'recurrente.js', 'cierre.js', 'est-motor.js', 'est-importador.js', 'est-links.js', 'modulos.js', 'qr.js', 'comprobante.js', 'contador.js'), 'taller': ('estudio.js', 'recurrente.js', 'cierre.js', 'est-motor.js', 'est-importador.js', 'est-links.js', 'modulos.js', 'qr.js', 'comprobante.js', 'boleta.js', 'tap.js', 'catalogo.js', 'ingreso.js', 'contador.js', 'resenas.js', 'giftcards.js', 'cupones.js'), 'estacionamiento': ('estudio.js', 'recurrente.js', 'cierre.js', 'est-motor.js', 'est-importador.js', 'est-links.js', 'modulos.js', 'qr.js', 'comprobante.js', 'contador.js')}  # G35 · G90: 🧾 comprobante del pago ⚡ MP (pagos.js lo carga al tocarlo)
# CSS de terceros (G20): Bootstrap 5.3.8, SOLO utilidades (sin reboot, grid ni componentes: su .row/.card/.btn chocarían con core.css).
# Va en <css>/vendor/ y se enlaza ANTES de la hoja propia de la app, así core.css y tema.css siguen mandando.
VENDOR_CSS = ('vendor/bootstrap-utilities.min.css',)
LETRAS = tuple('vendor/letras/' + n + '.woff2' for n in ('inter', 'roboto', 'open-sans', 'montserrat', 'nunito'))  # G143 🔤 letras comunes (tema.css las usa)
SALTAR = re.compile(r'(^docs/|guia|legal|actualizar\.html|^contador/)')  # contador/: link público de solo lectura (Billetera G94), sin el núcleo


def paginas(repo):
    out = subprocess.check_output(['git', '-C', repo, 'ls-files', '*.html']).decode().split()
    return [f for f in out if not SALTAR.search(f)]


def enlazar(repo, js, css):
    for f in paginas(repo):
        p = os.path.join(repo, f)
        s = open(p, encoding='utf-8').read()
        rel = '../' * f.count('/')
        nuevo = s
        for v in VENDOR_CSS:
            if v not in nuevo and '</head>' in nuevo:
                link = '<link rel="stylesheet" href="' + rel + css + '/' + v + '">'
                h = re.search(r'<link[^>]+rel="stylesheet"[^>]*>', nuevo)
                nuevo = (nuevo[:h.start()] + link + '\n' + nuevo[h.start():]) if h else nuevo.replace('</head>', link + '\n</head>', 1)
        if 'tema.css' not in nuevo and '</head>' in nuevo:
            link = '<link rel="stylesheet" href="' + rel + css + '/tema.css">'
            hojas = list(re.finditer(r'<link[^>]+rel="stylesheet"[^>]*>', nuevo))
            if hojas:
                fin = hojas[-1].end()
                nuevo = nuevo[:fin] + '\n' + link + nuevo[fin:]
            else:
                nuevo = nuevo.replace('</head>', link + '\n</head>', 1)
        for nombre in CABEZA:
            if nombre not in nuevo and '</head>' in nuevo:
                cab = nuevo[:nuevo.index('</head>')]
                k = cab.find('<script')
                etiqueta = '<script src="' + rel + js + '/' + nombre + '"></script>\n'
                nuevo = (nuevo[:k] + etiqueta + nuevo[k:]) if k >= 0 else nuevo.replace('</head>', etiqueta + '</head>', 1)
        for nombre in JS:
            if nombre not in nuevo and '</body>' in nuevo:
                nuevo = nuevo.replace('</body>', '<script src="' + rel + js + '/' + nombre + '"></script>\n</body>', 1)
        if nuevo != s:
            open(p, 'w', encoding='utf-8').write(nuevo)


def cachear(repo, js, css, sw):
    p = os.path.join(repo, sw)
    if not os.path.exists(p):
        return
    s = open(p, encoding='utf-8').read()
    falta = [x for x in [js + '/' + n for n in CABEZA + JS] + [css + '/tema.css'] + [css + '/' + v for v in VENDOR_CSS + LETRAS] if "'" + x + "'" not in s]
    if not falta:
        return
    # Se agregan junto al primer archivo de esa carpeta que ya esté en la lista.
    m = re.search(r"'" + re.escape(js) + r"/[^']+\.js',", s)
    if not m:
        print('  ⚠️  revisar a mano la lista del service worker de', repo, '→ falta', falta)
        return
    s = s[:m.end()] + ' ' + ' '.join("'" + x + "'," for x in falta) + s[m.end():]
    open(p, 'w', encoding='utf-8').write(s)


def sql_comun(repo, nombre):
    archivo, chk = SQL[nombre]
    p = os.path.join(repo, archivo)
    s = open(p, encoding='utf-8').read()
    if INI not in s:
        print('  ⚠️ ', nombre, 'no tiene las marcas del SQL común en', archivo)
        return
    i, j = s.index(INI), s.index(FIN)
    comun = ''.join(open(os.path.join(AQUI, 'sql', f), encoding='utf-8').read() for f in ('pagos.sql', 'admin.sql', 'ayuda.sql', 'legal.sql', 'referidos.sql', 'socios.sql', 'inventario.sql', 'salud.sql', 'modulos.sql', 'modulos_venta.sql', 'modulos_extras.sql', 'chat.sql', 'calificaciones.sql', 'fidelidad.sql', 'carrito.sql', 'limpieza.sql', 'optimizar.sql', 'analisis.sql', 'qr.sql', 'seguridad.sql', 'dominio.sql', 'push.sql', 'boleta.sql', 'anuncios.sql', 'mp_negocio.sql', 'estudio.sql', 'fotos.sql', 'personal.sql', 'redes.sql', 'catalogo.sql', 'reclamar.sql', 'tipo.sql', 'recurrente.sql', 'equipos.sql', 'caja.sql', 'cola.sql', 'contador.sql', 'resenas.sql', 'giftcards.sql'))
    tablas = sorted(set(TABLA.findall(s[:i] + s[j:])) | set(TABLA.findall(comun)))
    comun = comun.replace('<CHK>', chk).replace('<LISTA>', "array['" + "', '".join(tablas) + "']")
    nuevo = s[:i] + INI + '\n' + comun + s[j:]
    if nuevo != s:
        open(p, 'w', encoding='utf-8').write(nuevo)
    if nombre == 'taller':
        subprocess.check_call(['node', os.path.join(repo, 'supabase', 'generar.mjs')], stdout=subprocess.DEVNULL)


CONF = re.compile(r"SUPABASE_URL:\s*'([^']+)'[\s\S]*?SUPABASE_ANON_KEY:\s*'([^']+)'")


def main():
    base = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.dirname(AQUI))
    proyectos = {}
    for repo, (js, css, sw) in APPS.items():
        r = carpeta(base, repo) or os.path.join(base, repo)  # saas o SaaS, taller o Taller…
        if not os.path.isdir(r):
            print('—', repo, 'no está en', base)
            continue
        os.makedirs(os.path.join(r, js), exist_ok=True)
        os.makedirs(os.path.join(r, css), exist_ok=True)
        for nombre in CABEZA + JS:
            destino = os.path.join(r, js, nombre)
            if os.path.abspath(destino) != os.path.abspath(os.path.join(AQUI, nombre)):
                shutil.copy(os.path.join(AQUI, nombre), destino)
        for nombre in OPCIONAL.get(repo, ()):
            shutil.copy(os.path.join(AQUI, nombre), os.path.join(r, js, nombre))
        shutil.copy(os.path.join(AQUI, 'tema.css'), os.path.join(r, css, 'tema.css'))
        for v in VENDOR_CSS + LETRAS:
            os.makedirs(os.path.dirname(os.path.join(r, css, v)), exist_ok=True)
            shutil.copy(os.path.join(AQUI, v), os.path.join(r, css, v))
        shutil.copy(os.path.join(AQUI, '_headers'), os.path.join(r, '_headers'))  # encabezados de seguridad (Cloudflare)
        enlazar(r, js, css)
        cachear(r, js, css, sw)
        sql_comun(r, repo)
        insignia(r)
        json.dump({'nucleo': VERSION}, open(os.path.join(r, 'nucleo.json'), 'w'))
        m = CONF.search(open(os.path.join(r, js, 'config.js'), encoding='utf-8').read()) if os.path.exists(os.path.join(r, js, 'config.js')) else None
        if m:
            proyectos[repo] = {'url': m.group(1), 'anon': m.group(2)}
        print('✓', repo, '· núcleo', VERSION)
    if len(proyectos) == len(APPS):
        json.dump(proyectos, open(os.path.join(AQUI, 'proyectos.json'), 'w'), indent=1)
    malos = revisar(base)
    if malos:
        print('\n✗ VERSIONES QUE NO CALZAN (la app quedaría pidiendo "Actualizar" sin fin):')
        for m in malos:
            print('   ·', m)
        print('  Arreglo: python3 nucleo/versiones.py --subir   (sube las dos partes juntas)')
        sys.exit(1)


if __name__ == '__main__':
    main()
