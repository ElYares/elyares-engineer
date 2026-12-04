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
