import os
import tempfile
import unittest

from elyares import chatdrop


class ChatDropTest(unittest.TestCase):
    def test_reparte_imagenes_y_documentos(self):
        with tempfile.TemporaryDirectory() as d:
            names = ['a.PNG', 'b.pdf', 'c.txt', 'd.jpg']
            paths = [os.path.join(d, n) for n in names]
            for p in paths:
                open(p, 'w').close()
            images, others = chatdrop.split(paths + [os.path.join(d, 'no-existe.png'), d, ''])
            self.assertEqual([os.path.basename(p) for p in images], ['a.PNG', 'd.jpg'])
            self.assertEqual([os.path.basename(p) for p in others], ['b.pdf', 'c.txt'])

    def test_mencion_con_espacios_va_entre_comillas(self):
        self.assertEqual(chatdrop.mention('/tmp/a b.pdf'), '"/tmp/a b.pdf"')
        self.assertEqual(chatdrop.mention('/tmp/ab.pdf'), '/tmp/ab.pdf')

    def test_png_de_una_imagen_ilegible_es_none(self):
        with tempfile.NamedTemporaryFile(suffix='.png') as f:
            f.write(b'no soy una imagen')
            f.flush()
            self.assertIsNone(chatdrop.png_of(f.name))

    def test_nombre_largo_se_corta_conservando_la_extension(self):
        self.assertEqual(chatdrop.short_name('/tmp/corto.pdf'), 'corto.pdf')
        corto = chatdrop.short_name('/tmp/un-curso-de-algebra-lineal-completo.pdf')
        self.assertTrue(corto.endswith('….pdf'))
        self.assertLessEqual(len(corto), 24)


if __name__ == '__main__':
    unittest.main()
