"""El estado de la isla como datos puros, para el frontend nuevo."""

import json
import unittest
from unittest import mock

from elyares import snapshot, state
from elyares.state import Model

T = 1000.0
CWD = '/x/proj'


class Instantanea(unittest.TestCase):
    def setUp(self):
        patcher = mock.patch.object(state, 'project_root', lambda cwd: cwd)
        patcher.start()
        self.addCleanup(patcher.stop)
        self.m = Model()

    def send(self, event, sid='a', **extra):
        self.m.handle({'event': event, 'session_id': sid, 'cwd': CWD, **extra}, None, now=T)

    def build(self, **kw):
        return snapshot.build(self.m.view(now=T), rev=7, now=T, **kw)

    def test_sin_sesiones_esta_escondida_y_es_json(self):
        snap = self.build()
        self.assertEqual(snap['view']['mode'], 'hidden')
        self.assertEqual(snap['sessions'], [])
        self.assertEqual((snap['v'], snap['rev']), (snapshot.VERSION, 7))
        json.dumps(snap)                                    # todo se puede mandar por un socket

    def test_una_sesion_trabajando(self):
        self.send('start')
        self.send('tool', tool_name='Bash', tool_input={'command': 'npm test'})
        snap = self.build()
        s = snap['sessions'][0]
        self.assertEqual((s['state'], s['proj']), ('working', 'proj'))
        self.assertEqual(snap['view']['pet'], 'working')
        self.assertEqual([m['role'] for m in s['team']][:1], ['engineer'])
        self.assertTrue(s['team'][0]['busy'])
        json.dumps(snap)

    def test_un_permiso_pide_botones_y_lo_dice(self):
        self.send('start')
        req = mock.Mock(done=False)
        self.m.handle({'event': 'ask', 'session_id': 'a', 'cwd': CWD, 'tool_name': 'Bash',
                       'tool_input': {'command': 'rm x'}}, req, now=T)
        snap = self.build()
        self.assertTrue(snap['view']['ask'])
        self.assertTrue(snap['sessions'][0]['asking'])
        self.assertEqual(snap['sessions'][0]['ask_tool'], 'Bash')

    def test_la_tarjeta_lleva_el_color_de_lo_que_paso(self):
        self.send('start')
        self.assertEqual(self.build()['sessions'][0]['signal'], '')              # trabajando: el color del personaje
        self.send('stop')
        self.assertEqual(self.build()['sessions'][0]['signal'], 'ok')            # terminó
        self.send('idle')
        self.assertEqual(self.build()['sessions'][0]['signal'], 'ask')           # espera tu respuesta
        self.send('failure', error_type='rate_limit')
        self.assertEqual(self.build()['sessions'][0]['signal'], 'err')           # se cayó
        self.m.handle({'event': 'ask', 'session_id': 'b', 'cwd': CWD, 'tool_name': 'Bash',
                       'tool_input': {'command': 'rm x'}}, mock.Mock(done=False), now=T)
        by = {x['sid']: x['signal'] for x in self.build()['sessions']}
        self.assertEqual(by['b'], 'ask')                                         # un permiso

    def test_el_contrato_trae_las_claves_que_qml_lee(self):
        """QML lee estas claves por nombre: quitar o renombrar una rompe la isla sin avisar."""
        self.send('start')
        self.send('tool', tool_name='Bash', tool_input={'command': 'ls'})
        snap = self.build()
        self.assertGreaterEqual(set(snap), {'v', 'rev', 'dnd', 'pinned', 'tab', 'view', 'sessions'})
        self.assertGreaterEqual(set(snap['view']), {'mode', 'pet', 'title', 'detail', 'count', 'ask', 'role', 'agent_name', 'sid'})
        self.assertGreaterEqual(set(snap['sessions'][0]), {
            'sid', 'proj', 'state', 'detail', 'tool', 'context', 'role', 'accent', 'asking', 'ask_tool',
            'alert', 'tone', 'tint', 'label', 'since_s', 'team'})
        self.assertGreaterEqual(set(snap['sessions'][0]['team'][0]), {
            'role', 'accent', 'name', 'state', 'busy', 'detail', 'since_s'})
        self.assertRegex(snap['sessions'][0]['accent'], r'^#[0-9a-fA-F]{6}$')

    def test_trae_donde_va_la_isla(self):
        place = {'pos': 25, 'y': 60, 'monitor': 'HDMI-A-1', 'expanded': False, 'off': False, 'compact': False}
        self.assertEqual(self.build(place=place)['place'], place)
        self.assertEqual(self.build()['place'], {})

    def test_trae_la_sesion_que_el_usuario_eligio_ver(self):
        self.assertEqual(self.build(tab='b')['tab'], 'b')
        self.assertEqual(self.build()['tab'], '')

    def test_trae_no_molestar_y_fijada(self):
        snap = self.build(dnd=True, pinned=True)
        self.assertTrue(snap['dnd'] and snap['pinned'])


if __name__ == '__main__':
    unittest.main()
