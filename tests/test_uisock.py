"""El socket donde la isla publica su estado para quien la dibuja por fuera."""

import json
import os
import socket
import tempfile
import time
import unittest

from elyares import uisock


def snap(rev=1, mode='hidden'):
    return {'v': 1, 'rev': rev, 'view': {'mode': mode}, 'sessions': []}


class Publicador(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.pub = uisock.Publisher(os.path.join(self.dir, 'ui.sock'))
        self.pub.start()
        self.addCleanup(self.pub.stop)

    def conectar(self):
        c = socket.socket(socket.AF_UNIX)
        c.settimeout(2)
        c.connect(self.pub.path)
        self.addCleanup(c.close)
        return c

    def linea(self, c):
        data = b''
        while not data.endswith(b'\n'):
            data += c.recv(65536)
        return json.loads(data)

    def esperar(self, n):
        for _ in range(100):
            if len(self.pub.clients) == n:
                return
            time.sleep(0.01)
        self.fail('no se conectó')

    def test_quien_se_conecta_recibe_el_ultimo_estado(self):
        self.pub.publish(snap(5, 'open'))
        c = self.conectar()
        self.assertEqual(self.linea(c)['view']['mode'], 'open')

    def test_cada_cambio_llega_a_todos(self):
        a, b = self.conectar(), self.conectar()
        self.esperar(2)
        self.assertEqual(self.pub.publish(snap(1, 'peek')), 2)
        self.assertEqual((self.linea(a)['view']['mode'], self.linea(b)['view']['mode']), ('peek', 'peek'))

    def test_si_solo_cambia_rev_no_se_manda(self):
        c = self.conectar()
        self.esperar(1)
        self.assertEqual(self.pub.publish(snap(1)), 1)
        self.assertEqual(self.pub.publish(snap(2)), 0)
        self.assertEqual(self.pub.publish(snap(3, 'open')), 1)

    def test_el_socket_es_solo_del_usuario(self):
        self.assertEqual(os.stat(self.pub.path).st_mode & 0o777, 0o600)

    def test_quien_se_va_se_suelta_sin_romper_nada(self):
        c = self.conectar()
        self.esperar(1)
        c.close()
        for i in range(5):                       # el primer envío puede aún pasar; luego falla y lo suelta
            self.pub.publish(snap(i, 'm%d' % i))
        self.assertEqual(self.pub.clients, [])


if __name__ == '__main__':
    unittest.main()
