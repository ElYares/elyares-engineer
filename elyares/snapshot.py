"""El estado de la isla como datos puros: lo que un frontend (Quickshell, un panel, `elyares-ctl watch`)
necesita para dibujarla, sin GTK ni Cairo. Todo es JSON: números, cadenas, listas y diccionarios.

Es el contrato entre el daemon (la lógica de `state.py`) y quien dibuja. Los tiempos van en segundos
desde que empezó (`since_s`), no como reloj, para que no dependan de la máquina que los lee.
"""
import os
import time

from . import mascot, state

VERSION = 1


def member(m, now):
    """Uno de los cuatro de la familia en una sesión."""
    return {
        'role': m.role, 'accent': mascot.accent(m.role), 'name': m.name, 'state': m.state, 'busy': m.busy,
        'detail': m.detail, 'since_s': round(now - m.since, 1) if m.since else 0.0,
    }


_branches = {}      # cwd -> (cuándo se miró, rama)


def branch_of(cwd):
    """La rama git de una carpeta, leyendo `.git/HEAD` (sin lanzar git); '' si no es un repo. Se mira cada 5 s."""
    hit = _branches.get(cwd)
    if hit and time.monotonic() - hit[0] < 5:
        return hit[1]
    found, here = '', cwd
    while cwd and here and here != '/':
        dot = os.path.join(here, '.git')
        try:
            if os.path.isfile(dot):                 # un worktree: `gitdir: <ruta>`
                with open(dot) as f:
                    target = f.read().strip().removeprefix('gitdir:').strip()
                dot = target if os.path.isabs(target) else os.path.join(here, target)
            if os.path.isdir(dot):
                with open(os.path.join(dot, 'HEAD')) as f:
                    head = f.read().strip()
                found = head.removeprefix('ref: refs/heads/') if head.startswith('ref:') else head[:7]
                break
        except OSError:
            break
        here = os.path.dirname(here)
    _branches[cwd] = (time.monotonic(), found)
    return found


def group_of(s, now):
    """En qué grupo de la pestaña Sesiones va: 'wait' (espera algo de ti), 'work' (trabajando) o 'rest' (en reposo).
    Sigue el orden de `Model.view`, así que las filas ya vienen agrupadas."""
    if s.ask is not None or s.state in ('permission', 'waiting', 'done'):
        return 'wait'
    if s.state == 'alert':
        if now - s.changed < state.ALERT_OPEN_SECS:
            return 'wait'
        return 'work' if s.tone == 'run' else 'rest'
    return 'work' if s.state == 'working' else 'rest'


def signal_of(s):
    """Qué color lleva la tarjeta: 'ok' (salió bien), 'err' (falló), 'ask' (pregunta, permiso u opciones) o '' (trabaja:
    va con el color del personaje)."""
    if s.ask is not None or s.state == 'permission':
        return 'ask'
    if s.state == 'waiting':
        return 'err' if s.detail.startswith('Se cayó') else 'ask'
    if s.state == 'done':
        return 'ok'
    if s.state == 'alert':
        if s.reply or s.tone == 'ok':
            return 'ok'
        return 'ask' if s.tone == 'info' else '' if s.tone == 'run' else 'err'
    return ''


def steps_of(s, now, keep=12):
    """Lo que hizo la sesión, del más viejo al más nuevo: [{text, ago_s}]. Con el turno acabado queda al menos cómo
    terminó. Los pasos de un subagente van aparte, en su `member`."""
    steps = [(t, w) for t, w in s.steps if t]
    if s.detail and (not steps or steps[-1][0] != s.detail):
        steps.append((s.detail, s.changed))
    return [{'text': str(t)[:200], 'ago_s': round(max(0.0, now - w), 1)} for t, w in steps[-keep:]]


def session(s, now):
    """Una sesión (o una alerta) con su equipo."""
    lead = s.lead
    return {
        'sid': s.sid, 'proj': s.proj, 'state': s.state, 'detail': s.detail, 'tool': s.last_tool,
        'context': round(s.context, 1), 'role': lead.role if lead else state.MAIN_ROLE,
        'accent': mascot.accent(lead.role if lead else state.MAIN_ROLE),
        'asking': s.ask is not None, 'ask_tool': s.ask_tool,
        'signal': signal_of(s), 'alert': s.state == 'alert', 'tone': s.tone, 'tint': s.tint, 'label': s.label,
        'since_s': round(now - s.started, 1) if s.started else 0.0,
        'state_s': round(now - s.changed, 1), 'group': group_of(s, now), 'cwd': state.tilde(s.cwd) if s.cwd else '',
        'branch': branch_of(s.cwd) if s.cwd and s.state != 'alert' else '', 'blocked': s.blocked, 'pane': s.pane,
        'kind': s.kind, 'reply': s.reply, 'steps': steps_of(s, now), 'where': s.where, 'note': s.note,
        'lines': [str(x)[:300] for x in s.lines[:8]], 'actions': [{'label': a.get('label', ''), 'chat': bool(a.get('chat'))} for a in s.actions] if s.card else [],
        'card': s.card,
        'team': [member(m, now) for m in s.team()],
    }


def view(v):
    """Lo que la isla muestra ahora: el modo, el gesto de la mascota y la cabecera."""
    return {
        'mode': v.mode, 'pet': v.pet, 'title': v.title, 'detail': v.detail, 'count': v.count,
        'ask': v.ask, 'role': v.role, 'agent_name': v.agent_name,
        'sid': v.session.sid if v.session else '',
    }


def build(v, rev, now, dnd=False, pinned=False, tab='', panels=None, place=None):
    """El estado completo: `rev` sube con cada cambio, para que quien lee sepa si se perdió alguno.
    `place` es dónde va la isla (`pos` 0-100 a lo ancho, `y` en px, el `monitor`) y si está abierta (`expanded`),
    escondida (`off`) o compacta. `tab` es la sesión que el usuario eligió ver (con la rueda o el teclado), que puede no ser la más urgente."""
    shown = ([v.session] if v.session else []) + list(v.others)
    return {
        'v': VERSION, 'rev': rev, 'dnd': bool(dnd), 'pinned': bool(pinned), 'tab': tab,
        'view': view(v), 'sessions': [session(s, now) for s in shown], 'panels': panels or {}, 'place': place or {},
    }
