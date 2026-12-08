"""Los datos de los paneles (Pomodoro, Spotify, Consumo, Git) como JSON, para el frontend en QML.

Reúne los mismos vigilantes que usa la isla de GTK; ninguno corre si nadie escucha (`Panels.poll` lo
llama la app solo con un cliente conectado). Cada lectura se hace en un hilo: el dibujo nunca espera.
"""

import threading
import time

from . import containers, gitflow, gitflowpanel, pomodoro, servers, spotify, usage

TASKS_SHOWN = 6


def usage_data(data):
    """`usage.snapshot` trae tuplas (pct, reset): a dicts con lo que falta para el reinicio."""
    if not data:
        return None
    out = {'plan': data.get('plan', ''), 'models': [{'name': n, 'pct': p} for n, p in data.get('models', [])]}
    for key in ('session', 'weekly'):
        if key in data:
            pct, reset = data[key]
            out[key] = {'pct': pct, 'left': usage.left(reset)}
    return out


def containers_data(data, busy=None):
    """`containers.snapshot` a lo que QML dibuja: todos los proyectos de DevHerd (con `path` para levantarlos o
    tumbarlos) y los totales (None sin docker). `busy`: {carpeta: (orden, última línea)} de lo que está corriendo."""
    if not data:
        return None
    busy = busy or {}
    return {'totals': data['totals'],
            'projects': [{'name': p['name'], 'path': p['path'], 'running': p['running'], 'total': p['total'],
                          'cpu': round(p['cpu'], 1), 'mem': containers.fmt_bytes(p['mem']),
                          'busy': busy.get(p['path'], ('', ''))[0], 'note': busy.get(p['path'], ('', ''))[1]}
                         for p in data['projects'] if p['path']]}


def projects_data(found, claude_of):
    """Los proyectos de `projects.listing` para QML: [{ws, open, total, items: [...]}], los abiertos primero en cada
    workspace. `claude_of(p)` da (texto, papel) de su Claude, o None."""
    groups = {}
    for p in found:
        note = claude_of(p)
        groups.setdefault(p.ws or 'otras', []).append(
            {'key': p.key or p.name, 'name': p.name, 'open': p.open, 'here': p.here,
             'claude': note[0] if note else '', 'tone': note[1] if note else ''})
    return [{'ws': ws, 'open': sum(i['open'] for i in items), 'total': len(items),
             'items': sorted(items, key=lambda i: (not i['open'], i['name']))}
            for ws, items in groups.items()]


class Panels:
    """Cada panel solo se lee mientras está a la vista (`want`): docker, `gh` y `coffe` no corren por gusto."""

    def __init__(self):
        self.pomo, self.spot, self.use = pomodoro.Watcher(), spotify.Watcher(), usage.Watcher()
        self.cont = containers.Watcher()
        self.gitp = gitflowpanel.GitFlowPanel()
        self.last = {}
        self.busy = {}                  # carpeta → (orden, última línea de `devherd`) mientras corre

    def box_act(self, order, path):
        """«Levantar» (`devherd up`) o «Tumbar» (`devherd stop`: para, no borra) un proyecto, en un hilo. → por qué no, o ''."""
        known = {p['path'] for p in (self.cont.data or {}).get('projects', []) if p['path']}
        if order not in ('up', 'stop-project') or path not in known:
            return 'ese proyecto no está en DevHerd'
        if path in self.busy:
            return 'ya hay una orden corriendo en ese proyecto'
        self.busy[path] = (order, '')

        def note(line):
            self.busy[path] = (order, line[:80])

        def go():
            try:
                ok, said = containers.act(order, path, note)
                self.busy[path] = (order, '' if ok else 'Falló: ' + (said.splitlines() or [''])[-1][:80])
                if not ok:
                    time.sleep(8)                   # el fallo se queda a la vista un rato
            finally:
                self.busy.pop(path, None)
                self.cont.refresh()
        threading.Thread(target=go, daemon=True).start()
        return ''

    def collect(self, root='', want=''):
        """Lo último que se supo de cada panel. Solo el de `want` se vuelve a leer; de los demás queda lo que había."""
        if want == 'git':
            self.gitp.ensure(root)
            self.last['git'] = self.gitp.view()
        elif want == 'pomodoro':
            status, tasks = self.pomo.read()
            self.last['pomodoro'] = {'status': status, 'tasks': [
                {'id': t['id'], 'title': t['title'], 'project': t['project']} for t in tasks[:TASKS_SHOWN]]}
        elif want == 'spotify':
            self.last['spotify'] = self.spot.read()
        elif want == 'usage':
            self.last['usage'] = usage_data(self.use.read())
        elif want == 'containers':
            self.last['containers'] = containers_data(self.cont.read(), dict(self.busy))
        elif want == 'servers':
            self.last['servers'] = servers.hosts()[:servers.MAX]
        return dict(self.last)
