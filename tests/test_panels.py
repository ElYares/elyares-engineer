"""Los datos de los paneles para el frontend en QML."""

import json
import unittest
from unittest import mock

from elyares import panels


class Paneles(unittest.TestCase):
    def test_consumo_pasa_de_tuplas_a_diccionarios(self):
        data = {'plan': 'max', 'session': (7.0, 0), 'weekly': (25.0, 0), 'models': [('Fable', 0.0)]}
        out = panels.usage_data(data)
        self.assertEqual(out['session']['pct'], 7.0)
        self.assertEqual(out['models'], [{'name': 'Fable', 'pct': 0.0}])
        self.assertIn('left', out['weekly'])
        json.dumps(out)

    def test_consumo_sin_datos_es_none(self):
        self.assertIsNone(panels.usage_data(None))

    def test_proyectos_por_workspace_con_los_abiertos_primero(self):
        from elyares.projects import Project as P
        found = [P('b', '/d/w/b', ws='w'), P('a', '/d/w/a', ws='w', session='a', here=True), P('s', '/x/s', session='s')]
        out = panels.projects_data(found, lambda p: ('trabaja', 'cmd') if p.name == 'a' else None)
        self.assertEqual([g['ws'] for g in out], ['w', 'otras'])
        self.assertEqual([i['name'] for i in out[0]['items']], ['a', 'b'])
        self.assertEqual((out[0]['open'], out[0]['total']), (1, 2))
        self.assertEqual((out[0]['items'][0]['claude'], out[0]['items'][1]['claude']), ('trabaja', ''))
        json.dumps(out)


class Docker(unittest.TestCase):
    DATA = {'totals': {}, 'projects': [{'name': 'a', 'path': '/p/a', 'running': 0, 'total': 0, 'cpu': 0.0, 'mem': 0.0},
                                       {'name': 'b', 'path': '', 'running': 1, 'total': 1, 'cpu': 1.0, 'mem': 1.0}]}

    def test_sin_contenedores_tambien_sale_con_su_carpeta(self):
        out = panels.containers_data(self.DATA, {'/p/a': ('up', 'Pulling')})
        self.assertEqual([p['path'] for p in out['projects']], ['/p/a'])
        self.assertEqual((out['projects'][0]['busy'], out['projects'][0]['note']), ('up', 'Pulling'))

    def test_box_act_rechaza_lo_desconocido(self):
        pan = panels.Panels()
        pan.cont.data = self.DATA
        self.assertTrue(pan.box_act('up', '/otra'))
        self.assertTrue(pan.box_act('rm', '/p/a'))

    def test_box_act_corre_up_en_su_carpeta(self):
        pan = panels.Panels()
        pan.cont.data = self.DATA
        with mock.patch.object(panels.containers, 'act', return_value=(True, '')) as act:
            self.assertEqual(pan.box_act('stop-project', '/p/a'), '')
            for _ in range(50):
                if not pan.busy:
                    break
                panels.time.sleep(0.02)
        act.assert_called_once()
        self.assertEqual(act.call_args[0][:2], ('stop-project', '/p/a'))


if __name__ == '__main__':
    unittest.main()
