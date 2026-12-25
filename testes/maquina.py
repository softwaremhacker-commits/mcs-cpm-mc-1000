"""Maquina MC-1000 + PL48 modo 64 KiB simulada para os testes do
MCS-CPM: RAM de 64 KiB, janela VRAM/RAM em $8000-$9FFF (porta $80
bit 0: 0 = VRAM, 1 = RAM), teclado matriz via AY ($20/$40/$60),
CH376S ($08/$09, ch376_sim.py), Centronics ($0C/$0D), UART 16C550
($0E/$0F), PS/2 ($0B) e IRQ do 555 (RST $38, ~367 Hz injetada
entre fatias de execucao quando IFF1 esta ligado).
Nao prova: tempos reais, niveis eletricos, USB/FAT de verdade,
MC6847 analogico. Preparado por Marcelo Coelho Silva.
"""
import os
import sys

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)
sys.path.insert(0, os.path.expanduser(
    "~/workspace/projects/mc1000-rom-analise/tests"))
import z80  # noqa: E402
from ch376_sim import CH376  # noqa: E402
from teclado import MAPA  # noqa: E402

BIOS = 0xF200
CONOUT = BIOS + 12


class Maquina:
    def __init__(self, arquivos_pendrive, pendrive=True):
        self.m = z80.Z80Machine()
        m = self.m
        self.ram = bytearray(65536)
        self.vram = bytearray(8192)
        self.janela_vram = False       # porta $80 bit 0 = 1: RAM
        self.video = 0x01
        self.ch = CH376(files=arquivos_pendrive, present=True,
                        card=pendrive)
        self.ay_reg = 0
        self.ay = [0] * 16
        self.ay[7] = 0x7F
        self.ay_latch = 0xFF
        self.pressionadas = {}         # linha -> mascara de coluna
        self.shift = False
        self.ctrl = False
        self.cent_dados = bytearray()
        self.cent_ctrl = []
        self.uart_indice = 0
        self.uart_regs = [0] * 8
        self.uart_tx = bytearray()
        self.uart_rx = bytearray()
        self.ps2_fila = []             # frames (lista de bits DATA)
        self.ps2_bit = None            # (data, clk) atual
        self.banco = []                # escritas na porta $0A
        self.saida = bytearray()       # caracteres do CONOUT
        self.irqs = 0
        self._ticks_desde_irq = 0

        def rd(addr):
            addr &= 0xFFFF
            if 0x8000 <= addr < 0xA000 and self.janela_vram:
                return self.vram[addr - 0x8000]
            return self.ram[addr]

        def wr(addr, val):
            addr &= 0xFFFF
            val &= 0xFF
            if 0x8000 <= addr < 0xA000 and self.janela_vram:
                self.vram[addr - 0x8000] = val
            else:
                self.ram[addr] = val

        self.rd, self.wr = rd, wr
        m.set_read_callback(rd)
        m.set_write_callback(wr)
        m.mark_addrs(0, 0x10000, m.READ_MARK | m.WRITE_MARK)
        m.set_output_callback(self._out)
        m.set_input_callback(self._in)
        m.set_breakpoint(CONOUT)

    # ---- portas ----
    def _out(self, port, val):
        port &= 0xFF
        val &= 0xFF
        if port in (0x08, 0x09):
            self.ch.port_out(port, val)
        elif port == 0x0A:
            self.banco.append(val)
        elif port == 0x80:
            self.video = val
            self.janela_vram = not (val & 1)
        elif port == 0x20:
            self.ay_reg = val & 0x0F
        elif port == 0x60:
            if self.ay_reg == 14 and self.ay[7] & 0x40:
                self.ay_latch = val
            self.ay[self.ay_reg] = val
        elif port == 0x0C:
            self.cent_dados.append(val)
        elif port == 0x0D:
            self.cent_ctrl.append(val)
        elif port == 0x0E:
            self.uart_indice = val & 7
        elif port == 0x0F:
            if self.uart_indice == 0 and not (self.uart_regs[3] & 0x80):
                self.uart_tx.append(val)
            else:
                self.uart_regs[self.uart_indice] = val

    def _in(self, port):
        port &= 0xFF
        if port in (0x08, 0x09):
            return self.ch.port_in(port)
        if port == 0x40:                # AY leitura
            if self.ay_reg == 15:
                if self.ay[7] & 0x80:
                    return self.ay[15]
                dados = 0x3F
                for linha, mascara in self.pressionadas.items():
                    if not (self.ay_latch >> linha) & 1:
                        dados &= ~mascara
                if self.shift:
                    dados &= ~0x40
                else:
                    dados |= 0x40
                if self.ctrl:
                    dados &= ~0x80
                else:
                    dados |= 0x80
                return dados & 0xFF
            return self.ay[self.ay_reg]
        if port == 0x0C:                # Centronics pronta: $58
            return 0x58
        if port == 0x0B:                # PS/2 DATA/CLK
            return self._ps2_le()
        if port == 0x0F:                # UART registrador
            if self.uart_indice == 5:   # LSR: THRE|TEMT + DR
                return 0x60 | (1 if self.uart_rx else 0)
            if self.uart_indice == 0 and not (self.uart_regs[3] & 0x80):
                return self.uart_rx.pop(0) if self.uart_rx else 0xFF
            return self.uart_regs[self.uart_indice]
        if port == 0x0C:
            return 0x58
        return 0xFF

    # ---- PS/2: frames agendados, um bit por leitura de CLK ----
    def ps2_envia(self, scancodes):
        for codigo in scancodes:
            bits = [0] + [(codigo >> i) & 1 for i in range(8)]
            bits.append(1 - (bin(codigo).count("1") & 1))  # paridade
            bits.append(1)                                  # stop
            self.ps2_fila.append(bits)

    def _ps2_le(self):
        # cada fase (DATA,CLK) dura 60 leituras: poll, amostra e
        # espera da BIOS enxergam o mesmo bit
        if self.ps2_bit is None:
            if not self.ps2_fila:
                return 0x03             # repouso DATA=1 CLK=1
            self.ps2_bits = self.ps2_fila.pop(0)
            self.ps2_fase = 0
            self.ps2_bit = (self.ps2_bits[0], 0)
            self.ps2_conta = 0
        data, clk = self.ps2_bit
        valor = data | (clk << 1)
        self.ps2_conta += 1
        if self.ps2_conta >= 60:
            self.ps2_conta = 0
            if clk == 0:
                self.ps2_bit = (data, 1)
            else:
                self.ps2_fase += 1
                if self.ps2_fase >= len(self.ps2_bits):
                    self.ps2_bit = None
                else:
                    self.ps2_bit = (self.ps2_bits[self.ps2_fase], 0)
        return valor

    # ---- execucao ----
    def roda(self, ticks):
        """Roda ate ticks, capturando CONOUT e injetando RST $38."""
        m = self.m
        restantes = ticks
        while restantes > 0:
            fatia = min(restantes, 5000)
            m.ticks_to_stop = fatia
            m.run()
            restantes -= fatia
            if m.pc == CONOUT:
                self.saida.append(m.c)
                m.step_over_breakpoint()
            if m.halted:
                break
            self._ticks_desde_irq += fatia
            if self._ticks_desde_irq >= 9750 and m.iff1:
                self._ticks_desde_irq = 0
                self.irqs += 1
                m.sp = (m.sp - 2) & 0xFFFF
                self.wr(m.sp, m.pc & 0xFF)
                self.wr(m.sp + 1, m.pc >> 8)
                m.pc = 0x0038
                m.iff1 = False
        return m.pc

    def roda_ate(self, padrao, max_ticks=60_000_000):
        """Roda ate padrao aparecer na saida (desde o inicio)."""
        inicio = len(self.saida)
        gastos = 0
        while gastos < max_ticks:
            self.roda(200_000)
            gastos += 200_000
            if padrao.encode() in bytes(self.saida[inicio:]):
                return True
            if self.m.halted:
                return False
        return False

    def texto_saida(self, desde=0):
        return bytes(self.saida[desde:]).decode("latin-1")

    # ---- teclado matriz ----
    def aperta(self, codigo):
        linha, mascara, shift, ctrl = MAPA[codigo]
        self.pressionadas = {linha: mascara}
        self.shift = shift
        self.ctrl = ctrl

    def solta(self):
        self.pressionadas = {}
        self.shift = False
        self.ctrl = False

    def digita(self, texto, ticks_tecla=300_000):
        for ch in texto:
            self.aperta(ord(ch))
            self.roda(ticks_tecla)
            self.solta()
            self.roda(ticks_tecla // 2)

    def espera_prompt(self, prompt="A>", max_ticks=80_000_000):
        """Espera a saida terminar no prompt e ficar quieta."""
        gastos = 0
        quieto = 0
        ultimo = len(self.saida)
        while gastos < max_ticks:
            self.roda(200_000)
            gastos += 200_000
            if len(self.saida) == ultimo:
                quieto += 1
            else:
                quieto = 0
                ultimo = len(self.saida)
            if quieto >= 3 and \
                    bytes(self.saida).endswith(prompt.encode()):
                return True
            if self.m.halted:
                return False
        return False

    def comando(self, texto, prompt="A>", max_ticks=80_000_000):
        """Digita comando + ENTER e espera o prompt voltar."""
        inicio = len(self.saida)
        self.digita(texto + "\r")
        ok = self.espera_prompt(prompt, max_ticks)
        return ok, self.texto_saida(inicio)

    # ---- tela: decodifica a VRAM RG6 de volta para texto ----
    def tela(self):
        sys.path.insert(0, os.path.join(
            os.path.dirname(AQUI), "src"))
        from fonte import glyph_nibbles
        # mapa nibbles -> caractere (primeiro que casa)
        reverso = {}
        for cod in range(32, 127):
            reverso.setdefault(tuple(glyph_nibbles(chr(cod))),
                               chr(cod))
        linhas = []
        for lin in range(24):
            chars = []
            for col in range(64):
                nibbles = []
                for y in range(1, 7):
                    byte = self.vram[(lin * 8 + y) * 32 + col // 2]
                    nib = byte >> 4 if col % 2 == 0 else byte & 0x0F
                    nibbles.append(nib)
                chars.append(reverso.get(tuple(nibbles), " "))
            linhas.append("".join(chars).rstrip())
        return linhas
