"""Los sonidos de la isla: uno al pedir permiso, otro al terminar un turno y otro con un problema
(pruebas o CI en rojo, un agente que se cayó).

Son los sonidos estándar de freedesktop (`sound-theme-freedesktop`), sin archivos propios.
Se tocan con `pw-play` (PipeWire) o, si no hay, con `canberra-gtk-play`; si no hay ninguno,
no suena nada. Nunca bloquean la isla: se lanzan aparte y se sueltan.
"""
import os
import shutil
import subprocess
import time

# El gesto de la mascota que dispara cada sonido -> el sonido estándar de freedesktop.
SOUNDS = {'permission': 'window-attention', 'done': 'message', 'annoyed': 'dialog-error'}
DIR = '/usr/share/sounds/freedesktop/stereo'
GAP = 5.0                           # s: tras un sonido, los que no son de permiso esperan para no apilarse
_last = -GAP


def command(kind):
    """El comando que toca el sonido de `kind`, o None si no hay con qué ni qué."""
    name = SOUNDS.get(kind)
    if not name:
        return None
    path = os.path.join(DIR, name + '.oga')
    if shutil.which('pw-play') and os.path.exists(path):
        return ['pw-play', '--volume', '0.6', path]
    if shutil.which('canberra-gtk-play'):
        return ['canberra-gtk-play', '-i', name]
    return None


def play(kind, now=None):
    """Toca el sonido y vuelve ya. Devuelve si lo lanzó. Un permiso siempre suena; lo demás
    espera GAP segundos tras el último sonido, para que no se apilen ni se repitan."""
    global _last
    now = time.monotonic() if now is None else now
    if kind != 'permission' and now - _last < GAP:
        return False
    cmd = command(kind)
    if cmd is None:
        return False
    _last = now
    try:
        subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, start_new_session=True)
    except OSError:
        return False
    return True
