"""Archivos pegados en el chat (Ctrl+V tras copiarlos en el gestor): qué hacer con cada uno.

Las imágenes se adjuntan como las que se pegan desde el portapapeles (PNG en
bytes). Todo lo demás (PDF, texto, código, documentos) se deja en la caja como
una mención con su ruta, para que Claude lo lea con sus herramientas; no se sube
nada. Arrastrar y soltar no llega: la isla es una capa de Hyprland.
"""

import os

IMAGE_EXT = ('.png', '.jpg', '.jpeg', '.webp', '.gif', '.bmp')
MAX_PNG = 4_500_000          # Claude rechaza imágenes de más de ~5 MB: más grandes van por ruta


def is_image(path):
    return path.lower().endswith(IMAGE_EXT)


def mention(path):
    """La ruta como se escribe en la caja; con espacios, entre comillas."""
    return f'"{path}"' if ' ' in path else path


def split(paths):
    """(imágenes, otros) de las rutas soltadas: solo archivos que existen."""
    files = [p for p in paths if p and os.path.isfile(p)]
    return [p for p in files if is_image(p)], [p for p in files if not is_image(p)]


def png_of(path):
    """La imagen de `path` como PNG en bytes, o None si no se puede leer o pesa de más."""
    from gi.repository import Gdk
    try:
        data = Gdk.Texture.new_from_filename(path).save_to_png_bytes().get_data()
    except Exception:       # GLib.Error: formato que GTK no lee
        return None
    return data if len(data) <= MAX_PNG else None


def short_name(path, limit=24):
    """El nombre del archivo, cortado por el medio si es largo (conserva la extensión)."""
    name = os.path.basename(path)
    if len(name) <= limit:
        return name
    stem, ext = os.path.splitext(name)
    keep = max(limit - len(ext) - 1, 4)
    return f'{stem[:keep]}…{ext}'
