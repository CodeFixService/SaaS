#!/usr/bin/env python3
"""CodeFix · Núcleo · Versiones de las apps: que version.json y el código digan SIEMPRE lo mismo.

Por qué: la app compara la versión de su código (core.js / config.js) con version.json. Si version.json dice 7.49
y el código sigue en 7.48, el teléfono "instala" la 7.49, recarga, se ve 7.48 y vuelve a pedir "Actualizar" sin fin
(ni "Reparar la app" lo arregla, porque lo publicado está mal). Este script lo evita:

  python3 nucleo/versiones.py [carpeta]              revisa las 6 apps (sale con error si alguna no calza)
  python3 nucleo/versiones.py [carpeta] --subir      sube +1 la versión de TODAS (las dos partes juntas, correlativo)
  python3 nucleo/versiones.py [carpeta] --subir Aplicaciones taller   … solo las apps nombradas
  python3 nucleo/versiones.py [carpeta] --igualar    deja el código con la versión de version.json (arreglo rápido)

[carpeta] = la que contiene los repos (por defecto, la de arriba de saas). sincronizar.py lo corre al final.
"""
import json, os, re, sys

# repo → (archivo con la versión del código, patrón; el grupo 2 es la versión)
CODIGO = {
    'saas': ('shared/config.js', r"(\bVERSION:\s*')([^']+)(')"),
    'emprendedor': ('js/core.js', r"(\bconst VERSION = ')([^']+)(')"),
    'Aplicaciones': ('shared/core.js', r"(\bconst APP_VERSION = ')([^']+)(')"),
    'barberia': ('shared/core.js', r"(\bconst VERSION = ')([^']+)(')"),
    'taller': ('shared/config.js', r"(\bVERSION:\s*')([^']+)(')"),
    'estacionamiento': ('js/config.js', r"(\bVERSION:\s*')([^']+)(')"),
}


def carpeta(base, repo):
    """El repo tal cual o con otra mayúscula (saas / SaaS, taller / Taller…)."""
    for n in os.listdir(base):
        if n.lower() == repo.lower() and os.path.isdir(os.path.join(base, n)):
            return os.path.join(base, n)
    return None


def leer(r, repo):
    archivo, pat = CODIGO[repo]
    vj = json.load(open(os.path.join(r, 'version.json'), encoding='utf-8'))
    m = re.search(pat, open(os.path.join(r, archivo), encoding='utf-8').read())
    return str(vj.get('version', '')), (m.group(2) if m else None)


def escribir(r, repo, v):
    archivo, pat = CODIGO[repo]
    ruta = os.path.join(r, archivo)
    s = open(ruta, encoding='utf-8').read()
    s, n = re.subn(pat, lambda m: m.group(1) + v + m.group(3), s, count=1)
    if n != 1:
        raise SystemExit('✗ ' + repo + ': no encontré la versión en ' + archivo)
    open(ruta, 'w', encoding='utf-8').write(s)
    pj = os.path.join(r, 'version.json')
    txt = open(pj, encoding='utf-8').read()
    txt2 = re.sub(r'("version"\s*:\s*")[^"]*(")', lambda m: m.group(1) + v + m.group(2), txt, count=1)  # sin reordenar ni tocar notas
    open(pj, 'w', encoding='utf-8').write(txt2)


def mas_uno(v):
    p = v.split('.')
    p[-1] = str(int(p[-1]) + 1)
    return '.'.join(p)


def mayor(a, b):
    x, y = [int(n) for n in a.split('.')], [int(n) for n in b.split('.')]
    n = max(len(x), len(y))
    return x + [0] * (n - len(x)) > y + [0] * (n - len(y))


def revisar(base, solo=None):
    """Devuelve la lista de problemas (vacía = todo calza)."""
    malos = []
    for repo in CODIGO:
        if solo and repo.lower() not in solo:
            continue
        r = carpeta(base, repo)
        if not r:
            continue
        vj, vc = leer(r, repo)
        if vc is None:
            malos.append(repo + ': no encontré la versión en ' + CODIGO[repo][0])
        elif vj != vc:
            malos.append(repo + ': version.json dice ' + vj + ' y ' + CODIGO[repo][0] + ' dice ' + vc)
    return malos


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    base = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))  # la carpeta que contiene saas
    if args and os.path.isdir(args[0]) and carpeta(args[0], 'saas'):
        base = args.pop(0)
    solo = {a.lower() for a in args if a.lower() in {k.lower() for k in CODIGO}} or None
    if '--subir' in sys.argv or '--igualar' in sys.argv:
        for repo in CODIGO:
            r = carpeta(base, repo)
            if not r or (solo and repo.lower() not in solo):
                continue
            vj, vc = leer(r, repo)
            alta = vj if vc is None or mayor(vj, vc) or vj == vc else vc  # nunca hacia atrás
            nueva = mas_uno(alta) if '--subir' in sys.argv else alta
            escribir(r, repo, nueva)
            print('✓', repo, (vc or '?') + ' / ' + vj, '→', nueva)
    malos = revisar(base, solo)
    if malos:
        print('\n✗ VERSIONES QUE NO CALZAN (la app quedaría pidiendo "Actualizar" sin fin):')
        for m in malos:
            print('   ·', m)
        print('  Arreglo: python3 nucleo/versiones.py --igualar   (o --subir para publicar una nueva)')
        sys.exit(1)
    print('✓ versiones al día: version.json = código en todas las apps')


if __name__ == '__main__':
    main()
