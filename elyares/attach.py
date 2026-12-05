"""Adjuntos del chat de QML: imágenes (pegadas o soltadas) y documentos soltados.

Las imágenes llegan a Claude como PNG en base64 (`Chat.send(text, images)`); un documento no se copia: se le da a
Claude su ruta y él lo lee. La bandeja guarda lo adjuntado hasta que se manda o se quita con la ✕.
"""
import os
import subprocess
import threading
from urllib.parse import unquote, urlparse

MAX_ITEMS = 8
MAX_BYTES = 12_000_000
IMAGE_EXT = {'.png', '.jpg', '.jpeg', '.webp', '.gif', '.bmp'}


def to_png(data):
    """Los bytes de cualquier imagen que GdkPixbuf lea, como PNG; None si no es una imagen."""
    try:
        import gi
        gi.require_version('GdkPixbuf', '2.0')
        from gi.repository import GdkPixbuf
        loader = GdkPixbuf.PixbufLoader()
        loader.write(data)
        loader.close()
        ok, png = loader.get_pixbuf().save_to_bufferv('png', [], [])
        return bytes(png) if ok else None
    except Exception:               # noqa: BLE001  (formato raro o archivo roto: no es una imagen para Claude)
        return None


def uri_path(text):
    """La ruta de un `file://…` (o de una ruta suelta); '' si no es de un archivo local."""
    text = text.strip()
    if text.startswith('file://'):
        text = unquote(urlparse(text).path)
    return text if os.path.isabs(text) else ''


class Tray:
    def __init__(self):
        self.items = []             # {'name', 'image': bool, 'png': bytes | None, 'path': str}
        self.busy = 0               # cuántos adjuntos se están leyendo ahora (QML lo enseña como «Adjuntando…»)
        self.error = ''             # por qué falló el último, hasta que se adjunta otro bien o se quita algo

    def run(self, jobs, done):
        """Hace los `jobs` (cada uno devuelve '' o por qué no) en un hilo, para no frenar la isla mientras se
        decodifican las imágenes, y avisa con `done()`. Devuelve al momento."""
        self.busy += len(jobs)
        self.error = ''

        def work():
            for job in jobs:
                try:
                    why = job()
                except Exception:       # noqa: BLE001  (un adjunto roto no debe dejar «Adjuntando…» para siempre)
                    why = 'no se pudo adjuntar'
                self.busy -= 1
                self.error = self.error or why or ''
                done()
        threading.Thread(target=work, daemon=True, name='attach').start()
        return ''

    def add_path(self, raw):
        """Adjunta un archivo por su ruta. Devuelve por qué no, o ''."""
        path = uri_path(raw)
        if not path or not os.path.isfile(path):
            return 'eso no es un archivo'
        if len(self.items) >= MAX_ITEMS:
            return f'caben {MAX_ITEMS} adjuntos'
        if os.path.getsize(path) > MAX_BYTES and os.path.splitext(path)[1].lower() in IMAGE_EXT:
            return 'la imagen pesa demasiado'
        name = os.path.basename(path)
        if os.path.splitext(path)[1].lower() in IMAGE_EXT:
            with open(path, 'rb') as f:
                png = to_png(f.read())
            if png is None:
                return 'no se pudo leer la imagen'
            self.items.append({'name': name, 'image': True, 'png': png, 'path': path})
        else:
            self.items.append({'name': name, 'image': False, 'png': None, 'path': path})
        return ''

    def add_clipboard(self):
        """Lo que haya en el portapapeles: una imagen o archivos copiados. Devuelve por qué no, o ''. Si solo hay
        texto no hace nada (el pegado normal de la caja ya lo puso)."""
        try:
            types = subprocess.run(['wl-paste', '--list-types'], capture_output=True, text=True, timeout=2).stdout.split()
            if 'text/uri-list' in types:
                raw = subprocess.run(['wl-paste', '-t', 'text/uri-list'], capture_output=True, text=True, timeout=2).stdout
                why = [self.add_path(line) for line in raw.splitlines() if line.startswith('file://')]
                return next((w for w in why if w), '')
            image = next((t for t in types if t.startswith('image/')), '')
            if not image:
                return ''
            if len(self.items) >= MAX_ITEMS:
                return f'caben {MAX_ITEMS} adjuntos'
            data = subprocess.run(['wl-paste', '-t', image], capture_output=True, timeout=4).stdout
        except (OSError, subprocess.SubprocessError):
            return 'no se pudo leer el portapapeles'
        png = to_png(data) if data and len(data) <= MAX_BYTES else None
        if png is None:
            return 'no se pudo leer la imagen del portapapeles'
        self.items.append({'name': f'imagen {len(self.items) + 1}', 'image': True, 'png': png, 'path': ''})
        return ''

    def drop(self, i):
        self.error = ''
        if 0 <= i < len(self.items):
            del self.items[i]

    def take(self, text):
        """Lo que se manda: (texto con las rutas de los documentos, [PNG]). Vacía la bandeja."""
        images = [it['png'] for it in self.items if it['image']]
        files = [it['path'] for it in self.items if not it['image']]
        self.items = []
        if files:
            text = (text + '\n\n' if text else '') + 'Archivos adjuntos:\n' + '\n'.join(f'- {p}' for p in files)
        return text, images

    def summary(self):
        return [{'name': it['name'], 'image': it['image']} for it in self.items]
