"""Los datos de los paneles (Pomodoro, Spotify, Consumo, Git) como JSON, para el frontend en QML.

Reúne los mismos vigilantes que usa la isla de GTK; ninguno corre si nadie escucha (`Panels.poll` lo
llama la app solo con un cliente conectado). Cada lectura se hace en un hilo: el dibujo nunca espera.
"""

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


def containers_data(data):
    """`containers.snapshot` a lo que QML dibuja: los proyectos con algo arriba y los totales (None sin docker)."""
    if not data:
        return None
    return {'totals': data['totals'],
            'projects': [{'name': p['name'], 'running': p['running'], 'total': p['total'],
                          'cpu': round(p['cpu'], 1), 'mem': containers.fmt_bytes(p['mem'])}
                         for p in data['projects'] if p['total']][:8]}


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
            self.last['containers'] = containers_data(self.cont.read())
        elif want == 'servers':
            self.last['servers'] = servers.hosts()[:servers.MAX]
        return dict(self.last)
