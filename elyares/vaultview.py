"""El panel de Claves de la isla suelta: tu base de KeePassXC, sin abrir la app.

Se abre desde «Más → Claves» o con `elyares-ctl vault`. Pide la clave maestra una vez (un campo
de verdad que no muestra lo que se teclea) y la guarda solo en memoria (`vault.py`); al cerrar el
panel o tras unos minutos sin tocarlo, se olvida. Un clic en una fila copia la contraseña (se
borra del portapapeles a los 20 s); «u» copia el usuario, «✎» edita, «✕» borra (con confirmación).
«＋ Nueva» abre un asistente de cuatro pasos con el mismo campo: título, usuario, contraseña (vacía
= generar una) y URL.

Nada de esto pasa por Claude ni por el socket: el panel no se puede abrir por `elyares-ctl` con
datos, y las contraseñas nunca se dibujan. `VaultView` es parte de la isla (`app.Island` la hereda).
"""

import threading
import time

now_clock = time.monotonic

import gi

gi.require_version('Gtk', '4.0')
gi.require_version('Gtk4LayerShell', '1.0')

from gi.repository import Gdk, GLib, Gtk  # noqa: E402
from gi.repository import Gtk4LayerShell as LayerShell  # noqa: E402

from . import mascot, prefsview, themes, vault  # noqa: E402

VL_W = 520
VL_PAD = prefsview.PREFS_PAD
VL_HEAD = prefsview.PREFS_HEAD
VL_ROW = 28
VL_FOOT = 24
VL_MAX = 8                       # filas a la vista; las demás con la rueda
REVEAL_SECS = 10                 # cuánto se ve una contraseña tras el ◉
NO_GROUP = '(sin proyecto)'
VL_IDLE_SECS = 60                # sin teclear tanto rato, el campo suelta el teclado
FONT = prefsview.FONT_PREFS
FONT_NOTE = prefsview.FONT_PREFS_NOTE
FONT_TITLE = prefsview.FONT_PREFS_TITLE
STEPS = (('title', 'Título (con grupo: Web/Gmail)'), ('user', 'Usuario'),
         ('password', 'Contraseña (vacío: {empty})'), ('url', 'Dirección (URL)'))


class VaultView:
    """Lo que guarda: `vl_open` (el panel está a la vista), `vl_mode` (lock, list, form o confirm),
    `vl_entries` (rutas), `vl_msg` (último aviso), y el asistente en `vl_form`."""

    vl_open = False
    vl_mode = 'lock'
    vl_entries = ()
    vl_filter = ''
    vl_scroll = 0
    vl_msg = ''
    vl_busy = False
    vl_typing = False
    vl_keyed = 0.0
    vl_entry = None
    vl_css = None
    vl_form = None                 # {'path', 'step', 'values', 'new'} mientras se añade o edita
    vl_doomed = ''                 # la entrada que espera confirmación para borrarse
    vl_vault = None
    vl_fold = None                 # grupos (proyectos) abiertos en la lista
    vl_reveal = None               # (ruta, secreto, hasta) mientras una contraseña está a la vista

    # -- campo de texto --------------------------------------------------------
    def vault_widgets(self, overlay):
        entry = Gtk.Entry()
        entry.add_css_class('elyares-vaultentry')
        entry.set_halign(Gtk.Align.START)
        entry.set_valign(Gtk.Align.START)
        entry.set_visible(False)
        entry.set_visibility(False)
        entry.connect('changed', self.on_vault_text)
        entry.connect('activate', self.on_vault_enter)
        keys = Gtk.EventControllerKey()
        keys.set_propagation_phase(Gtk.PropagationPhase.CAPTURE)
        keys.connect('key-pressed', self.on_vault_key)
        entry.add_controller(keys)
        click = Gtk.GestureClick()
        click.set_propagation_phase(Gtk.PropagationPhase.CAPTURE)
        click.connect('pressed', lambda *_: self.vault_type(True))
        entry.add_controller(click)
        focus = Gtk.EventControllerFocus()
        focus.connect('enter', lambda *_: None if self.vl_typing else self.vault_type(True))
        entry.add_controller(focus)
        overlay.add_overlay(entry)
        self.vl_entry = entry
        self.vl_css = Gtk.CssProvider()
        self.vault_theme()
        Gtk.StyleContext.add_provider_for_display(
            Gdk.Display.get_default(), self.vl_css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1)
        wheel = Gtk.EventControllerScroll.new(Gtk.EventControllerScrollFlags.VERTICAL)
        wheel.connect('scroll', self.on_vault_scroll)
        self.da.add_controller(wheel)

    def vault_theme(self):
        if self.vl_css is not None:
            ink = themes.get()['chat_ink']
            self.vl_css.load_from_string(
                f'entry.elyares-vaultentry {{ color: {ink}; background: alpha({ink}, 0.08); border: none;'
                f' box-shadow: none; border-radius: 8px; min-height: 0; padding: 2px 10px;'
                f' font-family: "JetBrainsMono Nerd Font"; font-size: 9pt; }}')

    def vault_type(self, on):
        """El campo toma el teclado (solo al pulsarlo) o lo suelta."""
        self.vl_typing = bool(on) and self.vl_open
        self.vl_keyed = time.monotonic()
        win = getattr(self, 'win', None)
        if win is not None:
            LayerShell.set_keyboard_mode(win, LayerShell.KeyboardMode.ON_DEMAND if self.vl_typing
                                         else LayerShell.KeyboardMode.NONE)
        if self.vl_typing and self.vl_entry is not None:
            self.vl_entry.grab_focus()
        self.ensure_tick()

    def on_vault_key(self, _ctrl, keyval, _code, _mods):
        self.vl_keyed = time.monotonic()
        if keyval != Gdk.KEY_Escape:
            return False
        if self.vl_mode == 'form':
            self.vault_show('list')
        elif self.vl_entry.get_text():
            self.vl_entry.set_text('')
        else:
            self.vault_type(False)
        return True

    def on_vault_text(self, entry):
        if self.vl_mode == 'list':
            self.vl_filter = entry.get_text().strip().lower()
            self.vl_scroll = 0
            self.ensure_tick()

    def on_vault_enter(self, entry):
        text = entry.get_text()
        if self.vl_mode == 'lock':
            entry.set_text('')                              # la clave sale del campo apenas se envía
            self.vault_job(lambda: self.vl_vault.unlock(text), self.vault_unlocked, 'Abriendo la base…')
        elif self.vl_mode == 'form':
            self.vault_form_next(text)
        else:
            self.vault_type(False)

    def on_vault_scroll(self, _ctrl, _dx, dy):
        if not (self.vl_open and self.target() == 'vault' and self.vl_mode == 'list'):
            return False
        self.vl_scroll = max(0, min(self.vl_scroll + (1 if dy > 0 else -1), self.vault_max_scroll()))
        self.ensure_tick()
        return True

    def vault_tick(self, now):
        """Cada segundo: suelta el teclado si hace rato que no se teclea, y bloquea si la base se durmió."""
        if self.vl_typing and now - self.vl_keyed > VL_IDLE_SECS:
            self.vault_type(False)
        if self.vl_reveal and now_clock() > self.vl_reveal[2]:
            self.vl_reveal = None
        if self.vl_open and self.vl_mode != 'lock' and self.vl_vault is not None and not self.vl_vault.unlocked:
            self.vault_show('lock', 'La base se bloqueó por inactividad.')

    def vault_place(self, x, width, alpha, y):
        entry = self.vl_entry
        if entry is None:
            return
        show = self.target() == 'vault' and alpha > .6 and not self.vl_busy and self.vl_mode != 'confirm'
        if show:
            if (entry.get_margin_start(), entry.get_margin_top()) != (int(x), int(y)):
                entry.set_margin_start(int(x))
                entry.set_margin_top(int(y))
            entry.set_size_request(int(width), 24)
        if entry.get_visible() != show:
            entry.set_visible(show)
        if not show and self.vl_typing:
            self.vault_type(False)

    def vault_away(self):
        """Si el panel ya no es lo que se ve, el campo se esconde y suelta el teclado, y la base se
        bloquea. Se llama en cada cuadro, antes de dibujar nada."""
        if self.vl_open and self.target() == 'vault' and not self.windowed:
            return
        entry = self.vl_entry
        if entry is not None and entry.get_visible():
            entry.set_visible(False)
        if self.vl_typing:
            self.vault_type(False)
        if self.vl_vault is not None and self.vl_vault.master is not None:
            self.vl_vault.lock()
            self.vl_entries, self.vl_mode, self.vl_form = (), 'lock', None
        self.vl_reveal = None

    # -- estados ---------------------------------------------------------------
    def toggle_vault(self):
        if self.windowed:
            return
        self.vl_open = not self.vl_open
        self.off = False
        if self.vl_open:
            if self.chat_open:
                self.close_chat()
            self.projects_open = self.prefs_open = self.more_open = self.boxes_open = self.themes_open = False
            self.gf_open = self.sp_open = self.sv_open = self.us_open = self.pm_open = False
            if self.vl_vault is None:
                self.vl_vault = vault.Vault()
            self.vault_show('list' if self.vl_vault.unlocked else 'lock')
            if self.vl_mode == 'list':
                self.vault_reload()
        else:
            self.vault_away()
        self.ensure_tick()

    def vault_show(self, mode, msg=''):
        """Cambia de estado y prepara el campo (qué pide y si esconde lo que se teclea)."""
        self.vl_mode, self.vl_msg, self.vl_reveal = mode, msg, None
        entry = self.vl_entry
        if entry is None:
            return
        entry.set_text('')
        entry.set_visibility(mode == 'list')
        entry.set_placeholder_text({'lock': 'Clave maestra', 'list': 'Buscar…'}.get(mode, ''))
        if mode == 'lock' and self.vl_vault is not None:
            self.vl_vault.lock()
            self.vl_entries = ()
        if mode != 'form':
            self.vl_form = None
        self.vl_filter, self.vl_scroll = '', 0
        if mode == 'lock':
            self.vl_fold = set()
        self.ensure_tick()

    def vault_job(self, work, done, msg):
        """Corre `work` fuera del hilo de la isla (la CLI tarda ~1 s) y llama `done(error)` al acabar."""
        if self.vl_busy:
            return
        self.vl_busy, self.vl_msg = True, msg

        def run():
            try:
                work()
                error = ''
            except vault.VaultError as exc:
                error = str(exc)
            GLib.idle_add(self.vault_done, done, error)
        threading.Thread(target=run, daemon=True).start()
        self.ensure_tick()

    def vault_done(self, done, error):
        self.vl_busy = False
        done(error)
        self.ensure_tick()
        return False

    def vault_unlocked(self, error):
        if error:
            self.vault_show('lock', error)
        else:
            self.vault_show('list')
            self.vault_reload()

    def vault_reload(self, keep=''):
        found = []

        def load():
            found.extend(self.vl_vault.entries())

        def done(error):
            self.vl_entries = tuple(found)
            self.vl_msg = error or keep
        self.vault_job(load, done, 'Leyendo la base…')

    # -- asistente de alta y edición ---------------------------------------------
    def vault_begin(self, path='', group=''):
        """Empieza el asistente: sin `path` es una entrada nueva; con él, edita esa."""
        values = dict(title=path.rsplit('/', 1)[-1] if path else (f'{group}/' if group else ''), user='', password='', url='')
        if path:
            def load():
                values.update(user=self.vl_vault.username(path), url=self.vl_vault.details(path).get('URL', ''))

            def done(error):
                if error:
                    self.vl_msg = error
                else:
                    self.vault_open_form(path, values)
            self.vault_job(load, done, 'Leyendo la entrada…')
        else:
            self.vault_open_form('', values)

    def vault_open_form(self, path, values):
        self.vault_show('form')
        self.vl_form = dict(path=path, new=not path, step=0, values=values)
        self.vault_form_prompt()
        self.vault_type(True)

    def vault_form_prompt(self):
        form = self.vl_form
        name = STEPS[form['step']][0]
        self.vl_entry.set_visibility(name != 'password')
        self.vl_entry.set_text('' if name == 'password' else form['values'][name])
        self.vl_entry.set_position(-1)

    def vault_form_next(self, text):
        form = self.vl_form
        name = STEPS[form['step']][0]
        if name == 'title' and (not vault.valid_path(text) if form['new'] else not vault.valid_title(text)):
            self.vl_msg = 'Título no válido (sin «/» al renombrar, sin «-» al inicio).'
            return
        form['values'][name] = text
        form['step'] += 1
        if form['step'] < len(STEPS):
            self.vault_form_prompt()
            return
        self.vault_save()

    def vault_save(self):
        form, values = self.vl_form, self.vl_form['values']
        v = self.vl_vault
        generated = []

        def work():
            if form['new']:
                secret = values['password'] or v.generate()
                if not values['password']:
                    generated.append(secret)
                v.add(values['title'], values['user'], secret, values['url'])
                form['path'] = values['title']
            else:
                path = form['path']
                v.edit(path, user=values['user'], url=values['url'],
                       password=values['password'] or None)
                if values['title'] != path.rsplit('/', 1)[-1]:
                    v.edit(path, title=values['title'])
            if generated:
                vault.copy(generated[0])

        def done(error):
            if error:
                self.vault_show('list', error)
                return
            self.vault_show('list')
            self.vault_reload('Guardada.' + (' Contraseña generada y copiada.' if generated else ''))
        self.vault_job(work, done, 'Guardando…')

    # -- datos a la vista ----------------------------------------------------------
    def vault_items(self):
        """Lo que se ve en la lista, en orden: ('g', proyecto, cuántas, abierto) y ('e', ruta). Con algo
        escrito en el buscador va plana (solo lo que coincide); si no, por proyecto, cerrados al inicio."""
        needle = self.vl_filter
        if needle:
            return [('e', p) for p in self.vl_entries if needle in p.lower()]
        groups = {}
        for path in self.vl_entries:
            groups.setdefault(path.rsplit('/', 1)[0] if '/' in path else NO_GROUP, []).append(path)
        items = []
        for name in sorted(groups, key=str.lower):
            opened = name in (self.vl_fold or ())
            items.append(('g', name, len(groups[name]), opened))
            if opened:
                items.extend(('e', p) for p in groups[name])
        return items

    def vault_rows(self):
        return self.vault_items()

    def vault_max_scroll(self):
        return max(0, len(self.vault_items()) - VL_MAX)

    def vault_goal(self):
        if self.vl_mode == 'list':
            rows = max(2, min(VL_MAX, len(self.vault_rows())))
            return VL_W, VL_HEAD + 30 + rows * VL_ROW + VL_FOOT + 6
        return VL_W, VL_HEAD + 70 + VL_FOOT

    # -- dibujo ----------------------------------------------------------------
    def draw_vault(self, cr, x0, w, h, alpha):
        left, width = x0 + VL_PAD, w - 2 * VL_PAD
        soft = mascot.rgba(self.ink('text', .62))[:3]
        text = mascot.rgba(self.ink('text'))[:3]
        self.put(cr, 'Claves', FONT_TITLE, left, 14, text, alpha)
        right = left + width
        for label, key in (('Cerrar', 'close'), ('Bloquear', 'lock'), ('＋ Nueva', 'new')):
            if key != 'close' and self.vl_mode != 'list':
                continue
            layout = self._layout(cr, label, 'Sans Semi-Bold 9')
            lw, lh = layout.get_pixel_size()
            right -= lw
            over = self.over(right - 4, 10, lw + 8, lh + 8)
            self.tip_text(cr, layout, right, 14, themes.hot() if over else mascot.rgba(self.ink('text', .7))[:3],
                          alpha, False)
            self.hits.append(('vault', key, right - 4, 10, lw + 8, lh + 8))
            right -= 14
        cr.set_source_rgba(*themes.glow(), .07 * alpha)
        cr.rectangle(left, VL_HEAD - 8, width, 1)
        cr.fill()
        red = themes.tuple_of(themes.signal()[2])
        note_color = red if self.vl_msg and self.vl_mode != 'list' and not self.vl_busy else soft
        if self.vl_mode == 'list':
            self.draw_vault_list(cr, left, width, h, soft, alpha)
            self.vault_place(left, width, alpha, VL_HEAD - 6)
        else:
            self.draw_vault_prompt(cr, left, width, text, soft, alpha)
            self.vault_place(left, width, alpha, VL_HEAD + 22)
        note = self.vl_msg or 'La clave maestra solo vive en memoria y se olvida al cerrar.'
        self.put(cr, note, FONT_NOTE, left, h - VL_FOOT + 6, note_color, alpha * .9, width=width)

    def draw_vault_prompt(self, cr, left, width, text, soft, alpha):
        if self.vl_mode == 'confirm':
            self.put(cr, f'¿Borrar «{self.vl_doomed}»?', FONT, left, VL_HEAD + 2, text, alpha, width=width)
            self.draw_vault_button(cr, 'Sí, borrar', 'yes', left, VL_HEAD + 30, alpha)
            self.draw_vault_button(cr, 'No', 'no', left + 100, VL_HEAD + 30, alpha)
            return
        if self.vl_mode == 'form' and self.vl_form:
            step = min(self.vl_form['step'], len(STEPS) - 1)      # al guardar, step ya vale len(STEPS)
            empty = 'generar una' if self.vl_form['new'] else 'dejar la actual'
            label = STEPS[step][1].format(empty=empty)
            self.put(cr, f'Paso {step + 1} de {len(STEPS)}: {label}', FONT, left, VL_HEAD + 2, text, alpha, width=width)
            self.put(cr, 'Enter sigue · Esc cancela', FONT_NOTE, left, VL_HEAD + 50, soft, alpha, width=width)
        else:
            self.put(cr, 'Escribe la clave maestra y pulsa Enter.', FONT, left, VL_HEAD + 2, text, alpha, width=width)

    def draw_vault_button(self, cr, label, key, x, y, alpha):
        layout = self._layout(cr, label, 'Sans Semi-Bold 9')
        lw, lh = layout.get_pixel_size()
        over = self.over(x - 6, y - 4, lw + 12, lh + 8)
        mascot.box(cr, x - 6, y - 4, lw + 12, lh + 8, 6)
        cr.set_source_rgba(*themes.glow(), (.16 if over else .08) * alpha)
        cr.fill()
        self.tip_text(cr, layout, x, y, mascot.rgba(self.ink('text'))[:3], alpha, False)
        self.hits.append(('vault', key, x - 6, y - 4, lw + 12, lh + 8))

    def draw_vault_list(self, cr, left, width, h, soft, alpha):
        rows = self.vault_items()
        if self.vl_busy:
            self.put(cr, self.vl_msg, FONT, left + 4, VL_HEAD + 32, soft, alpha)
            return
        if not rows:
            self.put(cr, 'No hay entradas.' if not self.vl_filter else 'Nada coincide.', FONT, left + 4,
                     VL_HEAD + 32, soft, alpha)
        start = min(self.vl_scroll, self.vault_max_scroll())
        head = mascot.rgba(self.ink('head'))[:3]
        for i, item in enumerate(rows[start:start + VL_MAX]):
            y = VL_HEAD + 30 + i * VL_ROW
            if self.over(left - 4, y, width + 8, VL_ROW):
                mascot.box(cr, left - 4, y, width + 8, VL_ROW, 6)
                cr.set_source_rgba(*themes.glow(), .08 * alpha)
                cr.fill()
            if item[0] == 'g':
                self.draw_vault_group(cr, item, left, y, width, head, soft, alpha)
            else:
                self.draw_vault_entry(cr, item[1], left, y, width, head, soft, alpha)

    def draw_vault_group(self, cr, item, left, y, width, head, soft, alpha):
        """Un proyecto: ▸/▾, su nombre y cuántas cuentas tiene; «＋» añade una dentro de él."""
        _, name, count, opened = item
        self.put(cr, ('▾ ' if opened else '▸ ') + name, FONT, left + 4, y + 6, head, alpha, width=width - 110)
        self.put(cr, str(count), FONT_NOTE, left + width - 70, y + 8, soft, alpha, align=1.0)
        self.hits.append(('vault', f'fold\t{name}', left - 4, y, width - 40, VL_ROW))
        over = self.over(left + width - 36, y, 32, VL_ROW)
        self.put(cr, '＋', FONT, left + width - 30, y + 6, themes.hot() if over else soft, alpha)
        self.hits.append(('vault', f'add\t{name}', left + width - 36, y, 32, VL_ROW))

    def draw_vault_entry(self, cr, path, left, y, width, head, soft, alpha):
        """Una cuenta: su nombre (o la contraseña, si se pidió verla) y u ◉ ✎ ✕."""
        reveal = self.vl_reveal if self.vl_reveal and self.vl_reveal[0] == path else None
        indent = 0 if self.vl_filter else 16
        if reveal:
            self.put(cr, reveal[1], 'JetBrainsMono Nerd Font 9', left + 4 + indent, y + 6, themes.hot(), alpha,
                     width=width - 160 - indent)
        else:
            self.put(cr, path if self.vl_filter else path.rsplit('/', 1)[-1], FONT, left + 4 + indent, y + 6, head,
                     alpha, width=width - 160 - indent)
        self.hits.append(('vault', f'copy\t{path}', left - 4, y, width - 120, VL_ROW))
        for j, (glyph, key) in enumerate((('u', 'user'), ('◉', 'eye'), ('✎', 'edit'), ('✕', 'del'))):
            bx = left + width - 128 + j * 32
            over = self.over(bx, y, 28, VL_ROW)
            self.put(cr, glyph, FONT, bx + 10, y + 6, themes.hot() if over else soft, alpha)
            self.hits.append(('vault', f'{key}\t{path}', bx, y, 28, VL_ROW))

    # -- clics -------------------------------------------------------------------
    def on_vault_hit(self, key):
        action, _, path = key.partition('\t')
        if action == 'close':
            self.vl_open = False
            self.vault_away()
        elif action == 'lock':
            self.vault_show('lock', 'Bloqueada.')
        elif action == 'new':
            self.vault_begin()
        elif action == 'yes' and self.vl_doomed:
            self.vault_delete(self.vl_doomed)
        elif action == 'no':
            self.vault_show('list')
        elif action == 'fold' and self.vl_mode == 'list':
            self.vl_fold = (self.vl_fold or set()) ^ {path}
        elif action == 'add' and self.vl_mode == 'list':
            self.vault_begin(group='' if path == NO_GROUP else path)
        elif path in self.vl_entries and self.vl_mode == 'list':
            if action == 'eye':
                self.vault_eye(path)
            elif action in ('copy', 'user'):
                self.vault_copy(path, action == 'user')
            elif action == 'edit':
                self.vault_begin(path)
            elif action == 'del':
                self.vl_doomed = path
                self.vault_show('confirm')
        self.ensure_tick()

    def vault_copy(self, path, user):
        """Copia la contraseña (o el usuario) y avisa; el secreto nunca pasa por el dibujo."""
        got = []

        def work():
            got.append(self.vl_vault.username(path) if user else self.vl_vault.password(path))

        def done(error):
            if error:
                self.vl_msg = error
            elif got and vault.copy(got[0], secs=vault.CLIP_SECS):
                self.vl_msg = ('Usuario copiado.' if user else f'Contraseña copiada; se borra en {vault.CLIP_SECS} s.')
            else:
                self.vl_msg = 'No se pudo copiar (¿falta wl-copy?).'
            got.clear()
        self.vault_job(work, done, 'Leyendo…')

    def vault_delete(self, path):
        def done(error):
            self.vault_show('list', error)
            if not error:
                self.vault_reload('Borrada.')
        self.vault_job(lambda: self.vl_vault.remove(path), done, 'Borrando…')

    def vault_eye(self, path):
        """Muestra la contraseña de esa cuenta `REVEAL_SECS` segundos (otra vez ◉ la esconde)."""
        if self.vl_reveal and self.vl_reveal[0] == path:
            self.vl_reveal = None
            return
        got = []

        def done(error):
            if error:
                self.vl_msg = error
            elif got:
                self.vl_reveal = (path, got[0], now_clock() + REVEAL_SECS)
                self.vl_msg = f'Se oculta en {REVEAL_SECS} s.'
            got.clear()
        self.vault_job(lambda: got.append(self.vl_vault.password(path)), done, 'Leyendo…')
