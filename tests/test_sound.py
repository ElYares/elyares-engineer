import unittest
from unittest import mock

from elyares import sound


class Comando(unittest.TestCase):
    def test_cada_gesto_tiene_su_sonido(self):
        self.assertEqual(sound.SOUNDS, {'permission': 'window-attention', 'done': 'message', 'annoyed': 'dialog-error'})

    def test_no_se_apilan_pero_un_permiso_siempre_suena(self):
        sound._last = -sound.GAP
        with mock.patch('elyares.sound.command', return_value=['x']), \
                mock.patch('elyares.sound.subprocess.Popen') as popen:
            self.assertTrue(sound.play('done', now=100.0))
            self.assertFalse(sound.play('annoyed', now=102.0))      # dentro de GAP
            self.assertTrue(sound.play('permission', now=102.5))    # el permiso no espera
            self.assertTrue(sound.play('annoyed', now=108.0))       # ya pasó GAP
        self.assertEqual(popen.call_count, 3)

    def test_un_gesto_sin_sonido_no_toca_nada(self):
        self.assertIsNone(sound.command('working'))

    def test_con_pipewire_usa_pw_play_y_el_archivo_estandar(self):
        with mock.patch('elyares.sound.shutil.which', return_value='/usr/bin/x'), \
                mock.patch('elyares.sound.os.path.exists', return_value=True):
            cmd = sound.command('permission')
        self.assertEqual(cmd[0], 'pw-play')
        self.assertTrue(cmd[-1].endswith('window-attention.oga'))

    def test_sin_pw_play_cae_a_canberra(self):
        which = lambda name: '/usr/bin/x' if name == 'canberra-gtk-play' else None
        with mock.patch('elyares.sound.shutil.which', side_effect=which):
            self.assertEqual(sound.command('done'), ['canberra-gtk-play', '-i', 'message'])

    def test_sin_nada_instalado_no_suena_y_no_falla(self):
        with mock.patch('elyares.sound.shutil.which', return_value=None):
            self.assertFalse(sound.play('done'))

    def test_si_no_se_puede_lanzar_no_falla(self):
        with mock.patch('elyares.sound.command', return_value=['x']), \
                mock.patch('elyares.sound.subprocess.Popen', side_effect=OSError):
            self.assertFalse(sound.play('done'))


if __name__ == '__main__':
    unittest.main()
