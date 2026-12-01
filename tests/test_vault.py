"""Pruebas de `vault.py` contra una base temporal real (nunca la de Yared)."""
import os
import shutil
import subprocess
import tempfile
import unittest
from unittest import mock

from elyares import vault

HAVE_CLI = shutil.which('keepassxc-cli') is not None


class ParseTests(unittest.TestCase):
    def test_list(self):
        self.assertEqual(vault.parse_list('Web/\nWeb/Gmail\n'), [('Web', True), ('Web/Gmail', False)])
        self.assertEqual(vault.parse_list('[empty]\n'), [])

    def test_show_drops_password(self):
        out = 'Title: G\nUserName: yo\nPassword: PROTECTED\nURL: http://x\nNotes: \n'
        self.assertEqual(vault.parse_show(out), dict(Title='G', UserName='yo', URL='http://x', Notes=''))

    def test_paths(self):
        for bad in ('', '-x', 'a/../b', 'a\nb', '/'):
            self.assertFalse(vault.valid_path(bad), bad)
        self.assertTrue(vault.valid_path('Web/Gmail'))
        self.assertFalse(vault.valid_title('a/b'))


@unittest.skipUnless(HAVE_CLI, 'sin keepassxc-cli')
class VaultTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.dir = tempfile.mkdtemp()
        cls.path = os.path.join(cls.dir, 't.kdbx')
        subprocess.run(['keepassxc-cli', 'db-create', '-q', '-p', cls.path], input='m1\nm1\n', text=True, check=True,
                       capture_output=True)

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.dir)

    def setUp(self):
        self.now = 0.0
        self.v = vault.Vault(self.path, clock=lambda: self.now)
        self.v.unlock('m1')
        patch = mock.patch.object(vault, 'keepassxc_open', return_value=False)
        patch.start()
        self.addCleanup(patch.stop)

    def test_bad_key_stays_locked(self):
        other = vault.Vault(self.path)
        with self.assertRaisesRegex(vault.VaultError, 'incorrecta'):
            other.unlock('mal')
        self.assertFalse(other.unlocked)

    def test_idle_locks(self):
        self.assertTrue(self.v.unlocked)
        self.now += vault.IDLE + 1
        self.assertFalse(self.v.unlocked)

    def test_crud(self):
        self.v.add('Web/Mail/Gmail', user='yo', password='s1', url='http://x')
        self.assertIn('Web/Mail/Gmail', self.v.entries())
        self.assertEqual(self.v.password('Web/Mail/Gmail'), 's1')
        self.assertEqual(self.v.details('Web/Mail/Gmail')['UserName'], 'yo')
        self.v.edit('Web/Mail/Gmail', password='s2', user='tu')
        self.assertEqual(self.v.password('Web/Mail/Gmail'), 's2')
        self.assertEqual(self.v.username('Web/Mail/Gmail'), 'tu')
        self.v.edit('Web/Mail/Gmail', title='Correo')
        self.assertIn('Web/Mail/Correo', self.v.entries())
        self.v.remove('Web/Mail/Correo')
        self.assertNotIn('Web/Mail/Correo', self.v.entries())

    def test_write_refused_when_app_open(self):
        with mock.patch.object(vault, 'keepassxc_open', return_value=True):
            with self.assertRaises(vault.VaultError):
                self.v.add('X', password='a')

    def test_generate(self):
        self.assertEqual(len(self.v.generate(24)), 24)

    def test_secret_never_in_argv(self):
        real = subprocess.run
        seen = []

        def spy(argv, *a, **k):
            seen.append(argv)
            return real(argv, *a, **k)
        with mock.patch('subprocess.run', spy):
            self.v.add('Z', password='SUPERSECRETO')
        self.assertFalse(any('SUPERSECRETO' in ' '.join(a) for a in seen))


class ClipTests(unittest.TestCase):
    def test_secret_by_stdin(self):
        with mock.patch('subprocess.run') as run, mock.patch('subprocess.Popen') as pop:
            self.assertTrue(vault.copy('SECRETO'))
        self.assertEqual(run.call_args.kwargs['input'], 'SECRETO')
        self.assertNotIn('SECRETO', ' '.join(run.call_args.args[0] + pop.call_args.args[0]))


if __name__ == '__main__':
    unittest.main()
