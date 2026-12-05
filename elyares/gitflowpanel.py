"""El panel Git para el frontend en QML: lo mismo que el de la isla de GTK (`gitflowview.py`), pero como datos.

Guarda el estado del panel (la última lectura de `git` y `gh`, la orden en camino, el paso que espera su segundo clic,
lo que dijo la última orden y el mensaje de commit sugerido) y corre cada orden en un hilo: nada bloquea al daemon.
La lógica de git sigue en `gitflow.py` y `gitsuggest.py`; aquí solo se junta y se vuelve JSON (`view`).

Reglas que vienen de la v2: cada paso con botón pide un segundo clic (salvo «Commit», que sugiere un mensaje);
una rama de la cadena que no existe se pregunta una vez; «¿seguir aquí o rama nueva?» sale una vez por rama y por apertura.
"""
import threading
import time

from . import gitflow, gitsuggest

REFRESH = 6.0               # cada cuánto se vuelve a mirar `git` y `gh` con el panel a la vista
CONFIRM_SECS = 4            # lo que dura el «¿Seguro?» tras el primer clic
RESULT_SECS = 10            # cuánto se queda lo que dijo la última orden
CHAT_SECS = 10              # cuánto se ofrece «abrir el chat con esto» antes de olvidarlo


def _thread(fn):
    threading.Thread(target=fn, daemon=True).start()


class GitFlowPanel:
    def __init__(self, spawn=_thread, clock=time.monotonic):
        self.spawn, self.clock = spawn, clock
        self.reset('')
        self.chat_seq = 0

    def reset(self, root):
        """Otro repositorio (o el panel recién abierto): nada de lo anterior vale."""
        self.root, self.data, self.loading, self.at = root, None, False, 0.0
        self.busy = None                # el paso (o 'commit') que va en camino
        self.confirm = None             # (paso, cuándo) del botón que espera su segundo clic
        self.result = None              # (texto, ok, cuándo)
        self.sug = None                 # {'loading'} o {'text', 'error', 'files', 'lines', 'risky'}
        self.seen = set()               # (raíz, rama) a las que ya se contestó «¿seguir aquí?»
        self.chat = None                # {'seq', 'text', 'at'}: pedir que QML abra el chat con ese texto

    # ── lectura ─────────────────────────────────────────────────────────────

    def ensure(self, cwd):
        """Con el panel a la vista: relee si cambió el repositorio o pasó `REFRESH` (y no hay nada en camino)."""
        root = gitflow.toplevel(cwd) if cwd else ''
        if root != self.root:
            self.reset(root)
        now = self.clock()
        if not self.loading and not self.busy and (self.data is None or now - self.at > REFRESH):
            self.refresh()

    def refresh(self):
        if self.loading:
            return
        self.loading, self.at = True, self.clock()
        root = self.root

        def go():
            try:
                if not root:
                    self.data = ('', None, [])
                else:
                    flow = gitflow.resolve(root)
                    self.data = (root, flow, gitflow.status(root, flow))
            except Exception:                   # noqa: BLE001  (git o gh fallan: el panel lo dice, no se cae)
                self.data = (root, None, [])
            finally:
                self.loading = False
        self.spawn(go)

    # ── órdenes ─────────────────────────────────────────────────────────────

    def step(self, key):
        """Un paso del flujo. «Commit» sugiere un mensaje; los demás piden un segundo clic. Devuelve por qué no, o ''."""
        if not self.data or not self.data[1]:
            return 'no hay un repositorio a la vista'
        root, flow, _ = self.data
        if key == 'commit':
            self.suggest()
            return ''
        if self.busy:
            return 'hay una orden en camino'
        now = self.clock()
        if not (self.confirm and self.confirm[0] == key and now - self.confirm[1] < CONFIRM_SECS):
            self.confirm = (key, now)
            return ''
        self.confirm, self.busy, self.result = None, key, None

        def go():
            try:
                ok, said = gitflow.act(root, flow, key)
            except Exception as err:            # noqa: BLE001
                ok, said = False, str(err)
            self.result = ((said.splitlines()[-1] if said else 'listo' if ok else 'falló')[:120], ok, self.clock())
            self.busy, self.loading = None, False
            self.refresh()
        self.spawn(go)
        return ''

    def suggest(self):
        """«Sugerir mensaje»: lo redacta `gitsuggest` (claude) en un hilo; mientras, `sug` dice que carga."""
        if not self.data or self.busy or (self.sug and self.sug.get('loading')):
            return
        root = self.data[0]
        self.sug = {'loading': True}

        def go():
            try:
                found = gitsuggest.suggest(root)
                self.sug = {'text': found.text, 'error': found.error,
                            'files': list(found.changes.files) if found.changes else [],
                            'lines': found.changes.lines if found.changes else 0,
                            'risky': list(found.changes.risky) if found.changes else []}
            except Exception as err:            # noqa: BLE001
                self.sug = {'error': f'no pude redactarlo: {err}'}
        self.spawn(go)

    def sug_action(self, what):
        """Los botones del mensaje: commitear con él, pedir otro, seguir en el chat o descartarlo."""
        sug, root = self.sug, (self.data[0] if self.data else '')
        if what == 'drop' or not sug or sug.get('loading'):
            self.sug = None
        elif what == 'again':
            self.sug = None
            self.suggest()
        elif what == 'edit':
            subject = (sug.get('text') or '').splitlines()[0] if sug.get('text') else ''
            self.sug = None
            self.ask_chat(f'/commit {subject}'.strip())
        elif what == 'use' and sug.get('text') and not self.busy:
            text, files = sug['text'], sug['files']
            self.busy, self.result = 'commit', None

            def go():
                try:
                    ok, said = gitsuggest.commit(root, text, files)
                except Exception as err:        # noqa: BLE001
                    ok, said = False, str(err)
                self.result = ((said.splitlines()[-1] if said else 'commit hecho')[:120], ok, self.clock())
                if ok:
                    self.sug = None
                self.busy, self.loading = None, False
                self.refresh()
            self.spawn(go)

    def prompt(self, key):
        """«¿Seguir aquí o rama nueva?»: 'stay' lo deja; 'new' pide abrir el chat con la petición de crear la rama."""
        if not self.data or not self.data[1]:
            return
        flow = self.data[1]
        self.seen.add((flow.root, flow.branch))
        if key == 'new':
            prefix = next((gitflow.prefix_of(n) for n in (flow.chain or []) if gitflow.prefix_of(n)), '')
            self.ask_chat(f'Crea una rama nueva desde {flow.parent} (`git switch -c`) con el nombre {prefix}')

    def answer(self, missing, target):
        """Una rama de la cadena no existe: se recuerda a cuál va en su lugar."""
        if not self.data or not self.data[0]:
            return
        gitflow.remember(self.data[0], missing, target)
        self.refresh()

    def ask_chat(self, text):
        self.chat_seq += 1
        self.chat = {'seq': self.chat_seq, 'text': text, 'at': self.clock()}

    # ── lo que se publica ───────────────────────────────────────────────────

    def view(self):
        """Todo el panel como JSON para QML."""
        now = self.clock()
        if self.result and now - self.result[2] >= RESULT_SECS:
            self.result = None
        if self.chat and now - self.chat['at'] >= CHAT_SECS:
            self.chat = None
        out = {'loaded': self.data is not None, 'loading': self.loading, 'busy': self.busy or '',
               'result': {'text': self.result[0], 'ok': self.result[1]} if self.result else None,
               'chat': {'seq': self.chat['seq'], 'text': self.chat['text']} if self.chat else None,
               'sug': self.sug}
        if not self.data:
            return out
        root, flow, steps = self.data
        out['root'] = root
        if flow is None:
            return out
        asking = self.confirm[0] if self.confirm and now - self.confirm[1] < CONFIRM_SECS else ''
        out.update({
            'branch': flow.branch or '', 'parent': flow.parent or '', 'grand': flow.grand or '', 'declared': bool(flow.declared),
            'prompt': (flow.root, flow.branch) not in self.seen and bool(flow.parent) and flow.branch != flow.parent,
            'ask': {'missing': flow.ask, 'options': list(flow.options or [])} if flow.ask else None,
            'steps': [{'key': s.key, 'label': s.label, 'state': s.state, 'note': s.note, 'go': s.go,
                       'confirm': bool(asking) and s.key == asking and s.key != 'commit',
                       'pending': self.busy == s.key} for s in steps]})
        return out
