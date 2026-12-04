"""Socket donde la isla publica su estado para quien la dibuja (Quickshell, `elyares-ctl watch`).

Es solo de salida: quien se conecta recibe una línea JSON con el estado entero (`snapshot.build`) y
otra cada vez que cambia. No se le contesta nada ni se le acepta nada: las órdenes siguen yendo por
`elyares.sock`, que ya sabe de quién vienen. Permisos 0600, como el otro.
"""

import json
import os
import socket
import threading


def socket_path():
    base = os.environ.get('XDG_RUNTIME_DIR', f'/run/user/{os.getuid()}')
    return os.path.join(base, 'elyares-ui.sock')


def same_state(a, b):
    """Dos estados son el mismo si solo cambia el contador `rev`."""
    return a is not None and b is not None and {**a, 'rev': 0} == {**b, 'rev': 0}


class Publisher:
    """Guarda el último estado, se lo manda a quien se conecta y a todos cuando cambia."""

    def __init__(self, path=None):
        self.path = path or socket_path()
        self.clients = []
        self.last = None
        self.lock = threading.Lock()
        self.srv = None

    def start(self):
        try:
            os.unlink(self.path)
        except FileNotFoundError:
            pass
        self.srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.srv.bind(self.path)
        os.chmod(self.path, 0o600)
        self.srv.listen(8)
        threading.Thread(target=self._accept, daemon=True, name='uisock').start()
        return self.path

    def _accept(self):
        while True:
            try:
                conn, _ = self.srv.accept()
            except OSError:
                return                  # cerrado
            conn.setblocking(False)
            with self.lock:
                self.clients.append(conn)
                line = self._line(self.last)
            if line:
                self._send(conn, line)

    @staticmethod
    def _line(snap):
        return (json.dumps(snap, ensure_ascii=False, separators=(',', ':')) + '\n').encode() if snap else b''

    def _send(self, conn, line):
        """Manda sin esperar: quien no lee a tiempo se suelta, la isla no se frena por él."""
        try:
            conn.send(line)
            return True
        except OSError:
            with self.lock:
                if conn in self.clients:
                    self.clients.remove(conn)
            try:
                conn.close()
            except OSError:
                pass
            return False

    def publish(self, snap):
        """Manda el estado a todos si cambió. Devuelve a cuántos se mandó."""
        with self.lock:
            if same_state(snap, self.last):
                return 0
            self.last = snap
            clients, line = list(self.clients), self._line(snap)
        return sum(1 for c in clients if self._send(c, line))

    def stop(self):
        if self.srv is not None:
            self.srv.close()
        with self.lock:
            for c in self.clients:
                c.close()
            self.clients = []
        try:
            os.unlink(self.path)
        except FileNotFoundError:
            pass
