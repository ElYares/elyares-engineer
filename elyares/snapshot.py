"""El estado de la isla como datos puros: lo que un frontend (Quickshell, un panel, `elyares-ctl watch`)
necesita para dibujarla, sin GTK ni Cairo. Todo es JSON: números, cadenas, listas y diccionarios.

Es el contrato entre el daemon (la lógica de `state.py`) y quien dibuja. Los tiempos van en segundos
desde que empezó (`since_s`), no como reloj, para que no dependan de la máquina que los lee.
"""
from . import mascot, state

VERSION = 1


def member(m, now):
    """Uno de los cuatro de la familia en una sesión."""
    return {
        'role': m.role, 'accent': mascot.accent(m.role), 'name': m.name, 'state': m.state, 'busy': m.busy,
        'detail': m.detail, 'since_s': round(now - m.since, 1) if m.since else 0.0,
    }


def session(s, now):
    """Una sesión (o una alerta) con su equipo."""
    lead = s.lead
    return {
        'sid': s.sid, 'proj': s.proj, 'state': s.state, 'detail': s.detail, 'tool': s.last_tool,
        'context': round(s.context, 1), 'role': lead.role if lead else state.MAIN_ROLE,
        'accent': mascot.accent(lead.role if lead else state.MAIN_ROLE),
        'asking': s.ask is not None, 'ask_tool': s.ask_tool,
        'alert': s.state == 'alert', 'tone': s.tone, 'tint': s.tint, 'label': s.label,
        'since_s': round(now - s.started, 1) if s.started else 0.0,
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
