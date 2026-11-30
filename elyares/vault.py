"""Tus claves: la base de KeePassXC (`.kdbx`) manejada con `keepassxc-cli`, sin la app.

La clave maestra se pide una vez y vive solo en memoria (`Vault.master`); se olvida al bloquear o
tras `IDLE` segundos sin usarla. No se escribe en disco, ni en argv, ni en el log: va por stdin.
Las contraseñas de las entradas tampoco se guardan aquí: se piden a la base al copiar y se pasan a
`wl-copy` por stdin, que las borra del portapapeles a los `CLIP_SECS` segundos.

Escribir (añadir, editar, borrar) se niega si KeePassXC está abierto: dos programas con la misma
base se pisan.
"""

import os
import subprocess
import time

DEFAULT_DB = os.path.expanduser('~/.local/share/pw/vault.kdbx')
IDLE = 300                                  # segundos sin tocar la base y se vuelve a pedir la clave
CLIP_SECS = 20                              # el portapapeles se limpia a los N segundos
TIMEOUT = 20                                # una llamada a keepassxc-cli no pasa de esto (la base abre en ~1 s)
BAD_KEY = 'Invalid credentials'
LOWER, UPPER, DIGITS, SPECIAL = '-l', '-U', '-n', '-s'


class VaultError(Exception):
    """Algo salió mal con la base; el mensaje se puede mostrar tal cual (nunca trae secretos)."""


def db_path():
    return os.environ.get('ELYARES_VAULT') or DEFAULT_DB


def valid_path(path):
    """Una ruta de entrada o grupo segura de pasar a la CLI: no vacía, sin «-» al inicio (sería una
    opción), sin saltos de línea ni «..»."""
    if not path or path.startswith('-') or '\n' in path or '\r' in path or '\0' in path:
        return False
    return all(part and part != '..' for part in path.strip('/').split('/'))


def valid_title(title):
    """Un título de entrada: sin «/» (separaría grupos) y con las mismas reglas de arriba."""
    return bool(title) and '/' not in title and valid_path(title)


def parse_list(text):
    """Salida de `ls -R -f`: [(ruta, es_grupo)], sin la raíz. Los grupos acaban en «/»."""
    rows = []
    for line in text.splitlines():
        line = line.strip()
        if line and line != '[empty]':
            rows.append((line.rstrip('/'), line.endswith('/')))
    return rows


def parse_show(text):
    """Salida de `show`: {campo: valor} con Title, UserName, URL, Notes. La contraseña sale
    «PROTECTED» y se descarta; se pide aparte."""
    fields = {}
    for line in text.splitlines():
        key, sep, value = line.partition(': ')
        if sep and key in ('Title', 'UserName', 'URL', 'Notes'):
            fields[key] = value
    return fields


def keepassxc_open():
    """¿Está la app de KeePassXC corriendo? Entonces no se escribe."""
    try:
        return subprocess.run(['pgrep', '-x', 'keepassxc'], capture_output=True, timeout=3).returncode == 0
    except (OSError, subprocess.SubprocessError):
        return False


class Vault:
    """La base abierta con la clave maestra en memoria. Una por isla."""

    def __init__(self, path=None, clock=time.monotonic):
        self.path = path or db_path()
        self.clock = clock
        self.master = None
        self.last = 0.0

    # -- sesión ------------------------------------------------------------
    @property
    def unlocked(self):
        if self.master is not None and self.clock() - self.last > IDLE:
            self.lock()
        return self.master is not None

    def lock(self):
        self.master = None

    def unlock(self, master):
        """Prueba la clave contra la base; si sirve la guarda en memoria. Lanza `VaultError` si no."""
        if not os.path.exists(self.path):
            raise VaultError('No encuentro la base de claves.')
        self.master = master
        try:
            self._run('ls', ['-q'])
        except VaultError:
            self.lock()
            raise

    # -- llamadas a la CLI ----------------------------------------------------
    def _run(self, cmd, opts=(), paths=(), extra=''):
        """`keepassxc-cli <cmd> <opts> <base> <rutas>` con la clave maestra (y `extra`, las líneas que
        pida el comando) por stdin. Devuelve stdout."""
        if self.master is None:
            raise VaultError('La base está bloqueada.')
        argv = ['keepassxc-cli', cmd, *opts, self.path, *paths]
        try:
            done = subprocess.run(argv, input=self.master + '\n' + extra, capture_output=True, text=True,
                                  timeout=TIMEOUT, env={**os.environ, 'LC_ALL': 'C'})
        except FileNotFoundError:
            raise VaultError('Falta keepassxc-cli (paquete keepassxc).') from None
        except subprocess.TimeoutExpired:
            raise VaultError('La base tardó demasiado en abrir.') from None
        self.last = self.clock()
        if done.returncode != 0:
            if BAD_KEY in done.stderr or not done.stderr.strip():       # con -q una clave mala no dice nada
                raise VaultError('Clave maestra incorrecta.')
            raise VaultError(_short(done.stderr))
        return done.stdout

    # -- leer ---------------------------------------------------------------
    def entries(self):
        """Todas las entradas como rutas («Web/Gmail»), ordenadas sin distinguir mayúsculas."""
        rows = parse_list(self._run('ls', ['-q', '-R', '-f']))
        return sorted((p for p, group in rows if not group), key=str.lower)

    def groups(self):
        rows = parse_list(self._run('ls', ['-q', '-R', '-f']))
        return sorted((p for p, group in rows if group), key=str.lower)

    def details(self, path):
        """Título, usuario, URL y notas de una entrada (sin la contraseña)."""
        self._need(path)
        return parse_show(self._run('show', ['-q'], [path]))

    def password(self, path):
        self._need(path)
        return self._run('show', ['-q', '-s', '-a', 'Password'], [path]).rstrip('\n')

    def username(self, path):
        self._need(path)
        return self._run('show', ['-q', '-a', 'UserName'], [path]).rstrip('\n')

    # -- escribir -------------------------------------------------------------
    def add(self, path, user='', password='', url='', group_ok=True):
        self._writable(path)
        if group_ok and '/' in path:
            self._ensure_group(path.rsplit('/', 1)[0])
        args = ['-q', '-p']
        for flag, value in (('-u', user), ('--url', url)):
            if value:
                args += [flag, value]
        self._run('add', args, [path], password + '\n')

    def edit(self, path, user=None, password=None, url=None, title=None):
        """Cambia solo lo que no es None. Un título nuevo renombra la entrada."""
        self._writable(path)
        if title is not None and not valid_title(title):
            raise VaultError('El título no puede llevar «/» ni empezar con «-».')
        args = ['-q']
        for flag, value in (('-u', user), ('--url', url), ('-t', title)):
            if value is not None:
                args += [flag, value]
        if password is not None:
            args.append('-p')
        self._run('edit', args, [path], password + '\n' if password is not None else '')

    def remove(self, path):
        """Manda la entrada a la papelera de la base (`rm`; con papelera activa se puede recuperar)."""
        self._writable(path)
        self._run('rm', ['-q'], [path])

    def generate(self, length=20, special=True):
        """Una contraseña nueva; no toca la base."""
        args = ['keepassxc-cli', 'generate', '-q', '-L', str(max(8, min(int(length), 64))), LOWER, UPPER, DIGITS,
                '--exclude-similar']
        if special:
            args.append(SPECIAL)
        try:
            done = subprocess.run(args, capture_output=True, text=True, timeout=TIMEOUT)
        except (OSError, subprocess.SubprocessError):
            raise VaultError('No se pudo generar la contraseña.') from None
        if done.returncode != 0:
            raise VaultError('No se pudo generar la contraseña.')
        return done.stdout.strip()

    # -- internos -------------------------------------------------------------
    def _need(self, path):
        if not valid_path(path):
            raise VaultError('Ruta de entrada no válida.')

    def _writable(self, path):
        self._need(path)
        if keepassxc_open():
            raise VaultError('Cierra KeePassXC antes de cambiar la base.')

    def _ensure_group(self, group):
        """Crea los grupos que falten (`mkdir` lo hace por niveles y no falla si ya existe)."""
        have = set(self.groups())
        built = ''
        for part in group.split('/'):
            built = f'{built}/{part}' if built else part
            if built not in have:
                self._run('mkdir', ['-q'], [built])


def _short(stderr):
    """La primera línea útil del error de la CLI, para mostrarla."""
    for line in stderr.splitlines():
        line = line.strip()
        if line:
            return line[:120]
    return ''


def copy(secret, secs=CLIP_SECS):
    """Pone `secret` en el portapapeles (marcado sensible) y lo borra a los `secs` segundos. El secreto
    va por stdin: nunca por argv. Devuelve si pudo."""
    try:
        subprocess.run(['wl-copy', '--sensitive', '--trim-newline'], input=secret, text=True, timeout=5,
                       check=True)
        subprocess.Popen(['sh', '-c', f'sleep {int(secs)}; wl-copy --clear'], stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    except (OSError, subprocess.SubprocessError):
        return False
    return True
