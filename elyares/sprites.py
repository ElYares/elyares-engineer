"""Los personajes de la v2 como imágenes PNG para la isla de QML.

QML no dibuja a los monos: el daemon los pinta con el mismo `mascot.draw` de la isla de GTK y QML solo muestra el
archivo. Así se ven idénticos y no hay un segundo dibujo que mantener. Se generan una vez por cada cambio de
`mascot.py` (su hash va en el nombre de la carpeta) en `~/.cache/elyares-engineer/sprites/`.
"""
import hashlib
import os

import cairo

from . import mascot

ROOT = os.path.expanduser('~/.cache/elyares-engineer/sprites')
STATES = ('idle', 'working', 'permission', 'done')     # waiting y lo demás se ven como idle
SIZES = (20, 28, 48)           # alto en px lógicos; el archivo es el doble (pantallas de más densidad)
BOX = (-125.0, -175.0, 250.0, 315.0)    # x, y, ancho y alto del dibujo que cubre a todos (con saltos y ondas)
_dir = ''


def folder():
    """La carpeta de esta versión de `mascot.py`."""
    global _dir
    if not _dir:
        with open(mascot.__file__, 'rb') as f:
            _dir = os.path.join(ROOT, hashlib.sha1(f.read()).hexdigest()[:10])
    return _dir


def name(role, state, size):
    return f'{role}-{state if state in STATES else "idle"}-{size}.png'


def render(role, state, size, path):
    """Pinta un personaje en un PNG de `size`×(`size`·315/250)·2 px, sin la parte de abajo recortada."""
    scale = 2 * size / BOX[3]
    w, h = round(BOX[2] * scale), round(BOX[3] * scale)
    surface = cairo.ImageSurface(cairo.FORMAT_ARGB32, w, h)
    cr = cairo.Context(surface)
    cr.scale(scale, scale)
    cr.translate(-BOX[0], -BOX[1])
    mascot.draw(cr, state, 0.3, 0.3, role=role)
    tmp = path + '.tmp'
    surface.write_to_png(tmp)
    os.replace(tmp, path)


def ensure():
    """Genera lo que falte y devuelve la carpeta. Se llama una vez al arrancar, en un hilo."""
    out = folder()
    os.makedirs(out, exist_ok=True)
    for role in mascot.ROLES:
        for state in STATES:
            for size in SIZES:
                path = os.path.join(out, name(role, state, size))
                if not os.path.exists(path):
                    render(role, state, size, path)
    return out
