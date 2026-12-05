import os
import tempfile
import unittest

from elyares import attach


class TrayTests(unittest.TestCase):
    def test_documento_va_como_ruta_y_se_vacia(self):
        with tempfile.TemporaryDirectory() as d:
            path = os.path.join(d, 'nota.txt')
            open(path, 'w').write('hola')
            tray = attach.Tray()
            self.assertEqual(tray.add_path('file://' + path), '')
            self.assertEqual(tray.summary(), [{'name': 'nota.txt', 'image': False}])
            text, images = tray.take('mira')
            self.assertIn(path, text)
            self.assertEqual(images, [])
            self.assertEqual(tray.items, [])

    def test_no_es_archivo_y_tope(self):
        tray = attach.Tray()
        self.assertTrue(tray.add_path('/no/existe'))
        self.assertTrue(tray.add_path('relativa'))
        with tempfile.NamedTemporaryFile() as f:
            for _ in range(attach.MAX_ITEMS):
                self.assertEqual(tray.add_path(f.name), '')
            self.assertTrue(tray.add_path(f.name))


if __name__ == '__main__':
    unittest.main()


class BandejaEnHilo(unittest.TestCase):
    def test_varios_adjuntos_se_leen_en_un_hilo_y_dejan_el_indicador_en_cero(self):
        import threading
        tray, done, ends = attach.Tray(), threading.Event(), []
        with tempfile.TemporaryDirectory() as d:
            paths = []
            for n in ('a.txt', 'b.txt', 'c.txt'):
                paths.append(os.path.join(d, n))
                open(paths[-1], 'w').write('x')
            tray.run([lambda p=p: tray.add_path(p) for p in paths], lambda: ends.append(1) or (len(ends) == 3 and done.set()))
            self.assertTrue(done.wait(3))
        self.assertEqual((tray.busy, tray.error, len(tray.items)), (0, '', 3))

    def test_si_falla_uno_lo_dice_y_no_deja_adjuntando_para_siempre(self):
        import threading
        tray, done = attach.Tray(), threading.Event()
        tray.run([lambda: tray.add_path('/no/existe'), lambda: 1 / 0], done.set)
        done.wait(3)
        for _ in range(100):
            if not tray.busy:
                break
            done.wait(0.02)
        self.assertEqual(tray.busy, 0)
        self.assertTrue(tray.error)
        tray.drop(0)
        self.assertEqual(tray.error, '')
