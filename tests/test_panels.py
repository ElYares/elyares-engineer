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

    def test_git_sin_repositorio_es_vacio(self):
        self.assertEqual(panels.git_data(''), {})
        with mock.patch.object(panels.gitflow, 'toplevel', return_value=''):
            self.assertEqual(panels.git_data('/tmp'), {})

    def test_git_trae_la_cadena_y_los_pasos(self):
        flow = panels.gitflow.Flow(root='/r', branch='v4', parent='v2', grand='main')
        step = panels.gitflow.Step('commit', 'Commit', 'done', 'todo commiteado', '')
        with mock.patch.object(panels.gitflow, 'toplevel', return_value='/r'), \
                mock.patch.object(panels.gitflow, 'resolve', return_value=flow), \
                mock.patch.object(panels.gitflow, 'status', return_value=[step]):
            out = panels.git_data('/r/sub')
        self.assertEqual((out['branch'], out['parent'], out['grand']), ('v4', 'v2', 'main'))
        self.assertEqual(out['steps'][0]['label'], 'Commit')
        json.dumps(out)

    def test_proyectos_por_workspace_con_los_abiertos_primero(self):
        from elyares.projects import Project as P
        found = [P('b', '/d/w/b', ws='w'), P('a', '/d/w/a', ws='w', session='a', here=True), P('s', '/x/s', session='s')]
        out = panels.projects_data(found, lambda p: ('trabaja', 'cmd') if p.name == 'a' else None)
        self.assertEqual([g['ws'] for g in out], ['w', 'otras'])
        self.assertEqual([i['name'] for i in out[0]['items']], ['a', 'b'])
        self.assertEqual((out[0]['open'], out[0]['total']), (1, 2))
        self.assertEqual((out[0]['items'][0]['claude'], out[0]['items'][1]['claude']), ('trabaja', ''))
        json.dumps(out)


if __name__ == '__main__':
    unittest.main()
