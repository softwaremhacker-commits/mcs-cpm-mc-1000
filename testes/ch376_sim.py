"""Simulador CH376 em nivel de porta/comando, copiado do projeto
pl48-ch376 (mesmo autor) para os testes do MCS-CPM. Portas $08 dados, $09 comando/status (bit7=INT#
ativo baixo, bit4=busy). FAT em memoria (dict nome 8.3 ->
bytearray, chaves com caminho "DIR/ARQ"); opcionalmente espelha
num diretorio temporario. Subdiretorios: FILE_OPEN em diretorio
($41) entra nele, DIR_CREATE $40 cria e abre, '/' inicial = raiz,
sem barra = diretorio atual, DISK_MOUNT volta p/ a raiz.
Implementa os comandos usados pelo driver/bootstrap conforme o
datasheet CH376DS1: CHECK_EXIST, SET_USB_MODE, DISK_MOUNT,
SET_FILE_NAME, FILE_OPEN (arquivo e enumeracao com '*'),
FILE_ENUM_GO, FILE_CREATE, FILE_CLOSE, GET_FILE_SIZE,
BYTE_READ/RD_GO, BYTE_WRITE/WR_GO, RD_USB_DATA0, WR_REQ_DATA,
BYTE_LOCATE, GET_STATUS, DISK_CAPACITY/QUERY, FILE_ERASE.
Nao simula: tempos/busy real, USB, setores, LFN.
"""
import os


class CH376:
    def __init__(self, files=None, present=True, card=True, directory=None):
        self.present = present
        self.card = card
        self.directory = directory
        self.files = {}
        self.dirs = set()
        self.cwd = []
        if directory:
            os.makedirs(directory, exist_ok=True)
            for root, dirnames, filenames in os.walk(directory):
                for dn in dirnames:
                    rel = os.path.relpath(os.path.join(root, dn), directory)
                    self.dirs.add(rel.replace(os.sep, '/').upper())
                for fn in filenames:
                    path = os.path.join(root, fn)
                    rel = os.path.relpath(path, directory)
                    self.files[rel.replace(os.sep, '/').upper()] = \
                        bytearray(open(path, 'rb').read())
        if files:
            for name, data in files.items():
                name = name.upper()
                parts = name.split('/')[:-1]
                for i in range(len(parts)):
                    self.dirs.add('/'.join(parts[:i + 1]))
                self.files[name] = bytearray(data)
        self.cmd = None
        self.data_in = bytearray()      # bytes escritos na porta de dados
        self.read_queue = bytearray()   # resposta imediata (porta de dados)
        self.int_status = None          # status pendente (INT# baixo)
        self.name = ''
        self.open_name = None
        self.open_pos = 0
        self.enum_items = None
        self.enum_idx = 0
        self.read_left = 0
        self.write_left = 0
        self.write_req = 0              # bytes aguardados via WR_REQ_DATA
        self.log = []

    # ---- persistencia opcional em diretorio ----
    def _sync(self, name):
        if self.directory:
            path = os.path.join(self.directory, *name.split('/'))
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, 'wb') as f:
                f.write(self.files[name])

    def _resolve(self, raw):
        """Nome CH376 -> caminho: '/' inicial raiz, senao cwd."""
        if raw.startswith('/'):
            base, name = [], raw[1:]
        else:
            base, name = list(self.cwd), raw
        name = name.upper()
        return '/'.join(base + [name]) if name else '/'.join(base)

    def _sync_delete(self, name):
        if self.directory:
            path = os.path.join(self.directory, *name.split('/'))
            if os.path.exists(path):
                os.remove(path)

    # ---- interface de portas ----
    def port_in(self, port):
        port &= 0xFF
        if not self.present:
            return 0xFF
        if port == 0x09:                # status: bit7 INT#, bit4 busy
            return 0x00 if self.int_status is not None else 0x80
        if port == 0x08:                # dados
            if self.read_queue:
                return self.read_queue.pop(0)
            return 0xFF
        return 0xFF

    def port_out(self, port, val):
        port &= 0xFF
        val &= 0xFF
        if not self.present:
            return
        if port == 0x09:
            self._command(val)
        elif port == 0x08:
            self._data(val)

    # ---- comandos ----
    def _command(self, cmd):
        self.cmd = cmd
        self.data_in = bytearray()
        self.log.append(('cmd', cmd))
        if cmd == 0x22:                 # GET_STATUS
            self.read_queue = bytearray(
                [self.int_status if self.int_status is not None else 0x14])
            self.int_status = None
        elif cmd == 0x27:               # RD_USB_DATA0: len + bloco
            block = getattr(self, '_pending_block', b'')
            self._pending_block = b''
            self.read_queue = bytearray([len(block)]) + bytearray(block)
        elif cmd == 0x2D:               # WR_REQ_DATA: len pedido
            self.read_queue = bytearray([self.write_req])
        elif cmd == 0x30:               # DISK_CONNECT (USB)
            self.int_status = 0x14 if self.card else 0x82
        elif cmd == 0x31:               # DISK_MOUNT
            if self.card:
                self._pending_block = bytes(36)
                self.int_status = 0x14
                self.cwd = []
                self.open_name = None
            else:
                self.int_status = 0x82  # ERR_DISK_DISCON
        elif cmd == 0x32:               # FILE_OPEN / enumeracao
            self._file_open()
        elif cmd == 0x33:               # FILE_ENUM_GO
            self._enum_next()
        elif cmd == 0x34:               # FILE_CREATE (apaga se existe)
            name = self._resolve(self.name)
            if not self.card or not name or name in self.dirs:
                self.int_status = 0x82 if not self.card else 0x43
            else:
                self.files[name] = bytearray()
                self._sync(name)
                self.open_name = name
                self.open_pos = 0
                self.enum_items = None
                self.int_status = 0x14
        elif cmd == 0x40:               # DIR_CREATE (cria e abre)
            name = self._resolve(self.name)
            if not self.card:
                self.int_status = 0x82
            elif name in self.files:
                self.int_status = 0x43  # existe arquivo com o nome
            else:
                self.dirs.add(name)
                if self.directory:
                    os.makedirs(os.path.join(
                        self.directory, *name.split('/')), exist_ok=True)
                self.cwd = name.split('/')
                self.open_name = None
                self.int_status = 0x41
        elif cmd == 0x3B:               # BYTE_RD_GO
            self._read_step()
        elif cmd == 0x3D:               # BYTE_WR_GO
            self._write_step()
        elif cmd == 0x35:               # FILE_ERASE
            name = self.open_name or self._resolve(self.name)
            if name in self.files:
                del self.files[name]
                self._sync_delete(name)
                self.int_status = 0x14
            elif name in self.dirs:
                self.dirs.discard(name)
                self.int_status = 0x14
            else:
                self.int_status = 0x42
            self.open_name = None
        elif cmd == 0x3E:               # DISK_CAPACITY
            self._pending_block = (65536).to_bytes(4, 'little')
            self.int_status = 0x14 if self.card else 0x82
        elif cmd == 0x3F:               # DISK_QUERY
            self._pending_block = (65536).to_bytes(4, 'little') + \
                (65000).to_bytes(4, 'little') + bytes([3])
            self.int_status = 0x14 if self.card else 0x82
        # demais comandos recebem dados em _data()

    def _clean_name(self):
        name = self.name
        if name.startswith('/'):
            name = name[1:]
        return name.upper()

    def _file_open(self):
        if not self.card:
            self.int_status = 0x82
            return
        raw = self.name
        if '*' in raw:                  # enumeracao por mascara
            prefix = raw.split('*')[0]
            base = [] if prefix.startswith('/') else list(self.cwd)
            prefix = prefix.lstrip('/').upper()
            items = []
            if base:
                items += [('.', True, '/'.join(base)),
                          ('..', True, '/'.join(base[:-1]))]
            children = {}
            for path in list(self.files) + list(self.dirs):
                parts = path.split('/')
                if parts[:-1] == base:
                    children[parts[-1]] = (parts[-1], path in self.dirs,
                                            path)
            items += [children[n] for n in sorted(children)
                      if n.startswith(prefix)]
            self.enum_items = items
            self.enum_idx = 0
            self.open_name = None
            self._enum_next()
            return
        name = self._resolve(raw)
        self.enum_items = None
        if name == '':
            self.cwd = []
            self.int_status = 0x41      # ERR_OPEN_DIR (raiz)
            self.open_name = None
        elif name in self.dirs:
            self.cwd = name.split('/')
            self.int_status = 0x41      # ERR_OPEN_DIR (entrou)
            self.open_name = None
        elif name in self.files:
            self.open_name = name
            self.open_pos = 0
            self.int_status = 0x14
        else:
            self.open_name = None
            self.int_status = 0x42      # ERR_MISS_FILE

    def _dir_record(self, item):
        name, is_dir, path = item
        if name in ('.', '..'):
            base, ext = name, ''
        elif '.' in name:
            base, ext = name.rsplit('.', 1)
        else:
            base, ext = name, ''
        rec = bytearray(32)
        rec[0:8] = base.ljust(8)[:8].encode()
        rec[8:11] = ext.ljust(3)[:3].encode()
        rec[11] = 0x10 if is_dir else 0x20
        if not is_dir:
            rec[28:32] = len(self.files[path]).to_bytes(4, 'little')
        return bytes(rec)

    def _enum_next(self):
        if self.enum_items is None or \
                self.enum_idx >= len(self.enum_items):
            self.int_status = 0x42      # fim da enumeracao
            return
        item = self.enum_items[self.enum_idx]
        self.enum_idx += 1
        self._pending_block = self._dir_record(item)
        self.int_status = 0x1D          # USB_INT_DISK_READ

    def _data(self, val):
        cmd = self.cmd
        self.data_in.append(val)
        d = self.data_in
        if cmd == 0x06:                 # CHECK_EXIST -> complemento
            self.read_queue = bytearray([val ^ 0xFF])
        elif cmd == 0x15:               # SET_USB_MODE
            self.read_queue = bytearray(
                [0x51 if val in (3, 5, 6) else 0x5F])  # SD ou USB host
        elif cmd == 0x2F:               # SET_FILE_NAME (ASCIIZ)
            if val == 0:
                self.name = bytes(d[:-1]).decode('ascii', 'replace')
        elif cmd == 0x36:               # FILE_CLOSE (1=atualiza tamanho)
            if self.open_name and self.open_name in self.files:
                self._sync(self.open_name)
            self.open_name = None
            self.int_status = 0x14
        elif cmd == 0x0C:               # GET_FILE_SIZE ($68)
            size = len(self.files[self.open_name]) \
                if self.open_name in self.files else 0xFFFFFFFF
            self.read_queue = bytearray(size.to_bytes(4, 'little'))
        elif cmd == 0x39 and len(d) == 4:   # BYTE_LOCATE
            off = int.from_bytes(d, 'little')
            size = len(self.files[self.open_name]) \
                if self.open_name in self.files else 0
            self.open_pos = size if off == 0xFFFFFFFF else min(off, size)
            self._pending_block = (0xFFFFFFFF if self.open_pos >= size
                                   else 0).to_bytes(4, 'little')
            self.int_status = 0x14
        elif cmd == 0x3A and len(d) == 2:   # BYTE_READ
            self.read_left = d[0] | d[1] << 8
            self._read_step()
        elif cmd == 0x3B:               # BYTE_RD_GO (sem dados)
            pass
        elif cmd == 0x3C and len(d) == 2:   # BYTE_WRITE
            self.write_left = d[0] | d[1] << 8
            self._write_step()
        elif cmd == 0x2D:               # WR_REQ_DATA: bytes do bloco
            if self.open_name in self.files and self.write_req > 0:
                data = self.files[self.open_name]
                if self.open_pos > len(data):
                    data.extend(bytes(self.open_pos - len(data)))
                if self.open_pos == len(data):
                    data.append(val)
                else:
                    data[self.open_pos] = val
                self.open_pos += 1
                self.write_req -= 1
                self.write_left -= 1
                if self.write_req == 0:
                    self._sync(self.open_name)

    def _read_step(self):
        if self.open_name not in self.files:
            self.int_status = 0x1F      # USB_INT_DISK_ERR
            return
        data = self.files[self.open_name]
        avail = len(data) - self.open_pos
        n = min(255, self.read_left, avail)
        if n <= 0:
            self.int_status = 0x14      # fim (pedido cumprido ou EOF)
            return
        self._pending_block = bytes(data[self.open_pos:self.open_pos + n])
        self.open_pos += n
        self.read_left -= n
        self.int_status = 0x1D

    def _write_step(self):
        if self.write_left <= 0:
            self.int_status = 0x14
            return
        self.write_req = min(255, self.write_left)
        self.int_status = 0x1E          # USB_INT_DISK_WRITE
