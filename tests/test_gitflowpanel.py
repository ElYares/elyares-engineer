"""El panel Git de QML: el estado, los segundos clics, el mensaje sugerido y lo que se publica."""
import json
import unittest
from unittest import mock

from elyares import gitflow, gitflowpanel, gitsuggest

FLOW = gitflow.Flow(root='/r', branch='v4-x', chain=['main', 'v2', 'v4', 'v4-<tema>'], parent='v4', grand='v2', declared=True)
STEPS = [gitflow.Step('commit', 'Commit', 'todo', '3 archivos sin commitear', 'Sugerir mensaje'),
         gitflow.Step('push', 'Subir v4-x', 'todo', 'sin subir', 'Subir')]


class Reloj:
    def __init__(self):
        self.t = 100.0

    def __call__(self):
        return self.t


def panel():
    clock = Reloj()
    p = gitflowpanel.GitFlowPanel(spawn=lambda fn: fn(), clock=clock)      # los hilos, en el acto
    return p, clock


class PanelGitFlow(unittest.TestCase):
    def setUp(self):
        for name, value in (('toplevel', '/r'), ('resolve', FLOW), ('status', STEPS)):
            patcher = mock.patch.object(gitflow, name, return_value=value)
            patcher.start()
            self.addCleanup(patcher.stop)

    def listo(self):
        p, clock = panel()
        p.ensure('/r/sub')
        return p, clock

    def test_publica_la_cadena_los_pasos_y_es_json(self):
        p, _ = self.listo()
        v = p.view()
        self.assertEqual((v['loaded'], v['branch'], v['parent'], v['grand']), (True, 'v4-x', 'v4', 'v2'))
        self.assertEqual([s['key'] for s in v['steps']], ['commit', 'push'])
        self.assertTrue(v['prompt'])
        json.dumps(v)

    def test_sin_repositorio_dice_que_cargo_y_no_hay_nada(self):
        with mock.patch.object(gitflow, 'toplevel', return_value=''):
            p, _ = panel()
            p.ensure('/tmp')
            v = p.view()
        self.assertEqual((v['loaded'], v['root']), (True, ''))
        self.assertNotIn('steps', v)

    def test_un_paso_pide_segundo_clic_y_el_segundo_lo_corre(self):
        p, _ = self.listo()
        with mock.patch.object(gitflow, 'act', return_value=(True, 'listo\nsubido')) as act:
            self.assertEqual(p.step('push'), '')
            self.assertTrue(next(s for s in p.view()['steps'] if s['key'] == 'push')['confirm'])
            act.assert_not_called()                 # el primer clic solo pregunta
            self.assertEqual(p.step('push'), '')
            act.assert_called_once_with('/r', FLOW, 'push')
        self.assertEqual(p.view()['result'], {'text': 'subido', 'ok': True})
        self.assertEqual(p.view()['busy'], '')

    def test_el_segundo_clic_tarde_vuelve_a_preguntar(self):
        p, clock = self.listo()
        with mock.patch.object(gitflow, 'act', return_value=(True, '')) as act:
            p.step('push')
            clock.t += gitflowpanel.CONFIRM_SECS + 1
            p.step('push')
            act.assert_not_called()

    def test_un_error_de_act_se_dice_y_no_deja_la_orden_en_camino(self):
        p, _ = self.listo()
        with mock.patch.object(gitflow, 'act', side_effect=RuntimeError('sin red')):
            p.step('push')
            p.step('push')
        self.assertEqual((p.view()['busy'], p.view()['result']), ('', {'text': 'sin red', 'ok': False}))

    def test_el_resultado_se_va_solo(self):
        p, clock = self.listo()
        with mock.patch.object(gitflow, 'act', return_value=(True, 'ok')):
            p.step('push')
            p.step('push')
        clock.t += gitflowpanel.RESULT_SECS + 1
        self.assertIsNone(p.view()['result'])

    def test_commit_sugiere_y_commitear_usa_el_mensaje(self):
        p, _ = self.listo()
        found = gitsuggest.Suggestion('feat: algo\n\ntrailer', gitsuggest.Changes(['a.py'], [], 12), '')
        with mock.patch.object(gitsuggest, 'suggest', return_value=found), \
                mock.patch.object(gitsuggest, 'commit', return_value=(True, 'commit hecho')) as commit:
            p.step('commit')
            self.assertEqual((p.view()['sug']['text'], p.view()['sug']['files']), ('feat: algo\n\ntrailer', ['a.py']))
            p.sug_action('use')
            commit.assert_called_once_with('/r', 'feat: algo\n\ntrailer', ['a.py'])
        self.assertIsNone(p.view()['sug'])
        self.assertEqual(p.view()['result']['ok'], True)

    def test_editar_en_el_chat_pide_abrirlo_con_el_asunto(self):
        p, _ = self.listo()
        p.sug = {'text': 'fix: arreglo\n\ncuerpo', 'files': [], 'lines': 0, 'risky': []}
        p.sug_action('edit')
        self.assertEqual(p.view()['chat'], {'seq': 1, 'text': '/commit fix: arreglo'})
        self.assertIsNone(p.view()['sug'])

    def test_rama_nueva_pide_el_chat_con_el_prefijo_de_la_cadena(self):
        p, _ = self.listo()
        p.prompt('new')
        self.assertIn('desde v4', p.view()['chat']['text'])
        self.assertTrue(p.view()['chat']['text'].endswith('v4-'))
        self.assertFalse(p.view()['prompt'])            # ya se contestó

    def test_seguir_aqui_apaga_la_pregunta(self):
        p, _ = self.listo()
        p.prompt('stay')
        self.assertFalse(p.view()['prompt'])
        self.assertIsNone(p.view()['chat'])

    def test_una_rama_que_falta_se_pregunta_y_la_respuesta_se_recuerda(self):
        flow = flow_con_pregunta = FLOW._replace(ask='develop', options=['main'])
        with mock.patch.object(gitflow, 'resolve', return_value=flow_con_pregunta), mock.patch.object(gitflow, 'remember') as remember:
            p, _ = panel()
            p.ensure('/r')
            self.assertEqual(p.view()['ask'], {'missing': 'develop', 'options': ['main']})
            p.answer('develop', 'main')
            remember.assert_called_once_with('/r', 'develop', 'main')

    def test_cambiar_de_repositorio_olvida_lo_anterior(self):
        p, _ = self.listo()
        p.sug = {'text': 'x', 'files': [], 'lines': 0, 'risky': []}
        with mock.patch.object(gitflow, 'toplevel', return_value='/otro'):
            p.ensure('/otro')
        self.assertIsNone(p.view()['sug'])

    def test_relee_cada_REFRESH_pero_no_con_una_orden_en_camino(self):
        p, clock = self.listo()
        with mock.patch.object(gitflow, 'status', return_value=STEPS) as status:
            clock.t += gitflowpanel.REFRESH - 1
            p.ensure('/r/sub')
            status.assert_not_called()
            p.busy = 'push'
            clock.t += 5
            p.ensure('/r/sub')
            status.assert_not_called()
            p.busy = None
            p.ensure('/r/sub')
            status.assert_called_once()


if __name__ == '__main__':
    unittest.main()
