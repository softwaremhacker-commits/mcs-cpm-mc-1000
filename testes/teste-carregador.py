#!/usr/bin/env python3
"""Testes do carregador de boot (src/carregador-boot.asm) em
emulador: partida com sucesso ate o prompt, fallbacks (sem
pendrive, sem imagem, imagem invalida, cancelado), CALL no modo
48 KiB e CALL com sucesso. ROMB_PRINT/ROMB_TECLA sao stubs do
harness (pontos de integracao com a ROM B); JP64 e lido da porta
de status simulada.
Uso: ~/workspace/projects/mc1000-rom-analise/.venv/bin/python
     testes/teste-carregador.py
Preparado por Marcelo Coelho Silva.
"""
import os
import subprocess
import sys

AQUI = os.path.dirname(os.path.abspath(__file__))
RAIZ = os.path.dirname(AQUI)
sys.path.insert(0, AQUI)
from maquina import Maquina  # noqa: E402

ASM = os.path.expanduser(
    "~/workspace/projects/freeway-mc1000/tools/z88dk/bin/z88dk-z80asm")
STUB_PRINT = 0xB000
STUB_TECLA = 0xB100
PEEK_241 = 0x00F1
ok = tot = 0


def check(nome, cond, extra=""):
    global ok, tot
    tot += 1
    ok += bool(cond)
    print(("OK  " if cond else "FAIL"), nome, "" if cond else extra)


def monta_carregador():
    destino = os.path.join(RAIZ, "build", "carregador-teste.bin")
    subprocess.run([ASM, "-b", "-o=" + destino,
                    "-DROMB_PRINT=0xB000", "-DROMB_TECLA=0xB100",
                    os.path.join(RAIZ, "src", "carregador-boot.asm")],
                   check=True, cwd=os.path.join(RAIZ, "build"))
    return open(destino, "rb").read()


CARREGADOR = monta_carregador()


def cenario(arquivos, pendrive=True, jp64=True, tecla=0):
    maq = Maquina(arquivos, pendrive=pendrive)
    maq.ram[0xC000:0xC000 + len(CARREGADOR)] = CARREGADOR
    maq.ram[STUB_PRINT] = 0xC9          # RET
    maq.ram[STUB_TECLA] = 0xC9
    maq.ram[0x015B] = 0x00              # cursor texto em $8100
    maq.ram[0x015C] = 0x81
    maq.mensagens = []
    maq.tecla_stub = tecla
    # porta de status: bit 1 = JP64 em 64 KiB (integracao a declarar)
    entrada_original = maq._in

    def _in(port):
        if port & 0xFF == 0x0C:
            return 0x02 if jp64 else 0x00
        return entrada_original(port)
    maq._in = _in
    maq.m.set_input_callback(_in)
    maq.m.set_breakpoint(STUB_PRINT)
    maq.m.set_breakpoint(STUB_TECLA)
    orig_roda = maq.roda

    maq.pontos_max = 0

    def roda(ticks):
        rest = ticks
        while rest > 0:
            orig_roda(min(rest, 5000))
            rest -= 5000
            # a BIOS limpa a VRAM ao entrar; guarda o maximo visto
            maq.pontos_max = max(maq.pontos_max,
                                 bytes(maq.vram).count(ord(".")))
            if maq.m.pc == STUB_PRINT:
                hl = maq.m.hl
                texto = bytearray()
                while maq.ram[hl] != 0:
                    texto.append(maq.ram[hl])
                    hl += 1
                maq.mensagens.append(texto.decode("latin-1"))
                maq.m.step_over_breakpoint()
            elif maq.m.pc == STUB_TECLA:
                maq.m.a = maq.tecla_stub
                maq.m.step_over_breakpoint()
    maq.roda = roda
    maq.m.sp = 0xB7F0
    # retorno sentinela $0000 (HALT plantado)
    maq.ram[0] = 0x76
    maq.ram[maq.m.sp] = 0
    maq.ram[maq.m.sp + 1] = 0
    return maq


def imagens():
    return {
        "CPM-A.IMG": open(os.path.join(RAIZ, "pendrive/CPM-A.IMG"),
                          "rb").read(),
        "CPM-B.IMG": open(os.path.join(RAIZ, "pendrive/CPM-B.IMG"),
                          "rb").read(),
    }


# ------------------------------------------------------- partida ok
maq = cenario(imagens())
maq.m.pc = 0xC000                       # PARTIDA
check("partida: busca, carrega e chega ao prompt A>",
      maq.roda_ate("A>", 60_000_000), repr(maq.mensagens))
check("partida: mensagens de busca e carga",
      any("BUSCANDO MCS-CPM" in m for m in maq.mensagens)
      and any("CARREGANDO MCS-CPM" in m for m in maq.mensagens),
      repr(maq.mensagens))
check("partida: topo virado para RAM (OUT $0A,$C0)",
      0xC0 in maq.banco, repr(maq.banco))
check("partida: pontos de progresso na tela de texto",
      maq.pontos_max >= 9, str(maq.pontos_max))

# ------------------------------------------------------ sem pendrive
maq = cenario(imagens(), pendrive=False)
maq.m.pc = 0xC000
maq.roda(120_000_000)
check("sem pendrive: motivo, PEEK(241)=1 e volta (BASIC)",
      any("SEM PENDRIVE." in m for m in maq.mensagens)
      and maq.ram[PEEK_241] == 1 and maq.m.halted,
      f"{maq.mensagens} peek={maq.ram[PEEK_241]} pc={maq.m.pc:04X}")

# -------------------------------------------------------- sem imagem
maq = cenario({"CPM-B.IMG": imagens()["CPM-B.IMG"]})
maq.m.pc = 0xC000
maq.roda(60_000_000)
check("sem CPM-A.IMG: motivo e PEEK(241)=2",
      any("SEM CPM-A.IMG" in m for m in maq.mensagens)
      and maq.ram[PEEK_241] == 2 and maq.m.halted,
      f"{maq.mensagens} peek={maq.ram[PEEK_241]}")

# ----------------------------------------------------- imagem invalida
imgs = imagens()
imgs["CPM-A.IMG"] = bytes(4194304)      # area de sistema zerada
maq = cenario(imgs)
maq.m.pc = 0xC000
maq.roda(60_000_000)
check("imagem sem sistema: invalida, PEEK(241)=3",
      any("INVALIDO" in m for m in maq.mensagens)
      and maq.ram[PEEK_241] == 3 and maq.m.halted,
      f"{maq.mensagens} peek={maq.ram[PEEK_241]}")

# ---------------------------------------------------------- cancelado
maq = cenario(imagens(), tecla=3)       # CTRL-C
maq.m.pc = 0xC000
maq.roda(60_000_000)
check("CTRL-C cancela: motivo e PEEK(241)=5",
      any("CANCELADO." in m for m in maq.mensagens)
      and maq.ram[PEEK_241] == 5 and maq.m.halted,
      f"{maq.mensagens} peek={maq.ram[PEEK_241]}")

# ------------------------------------------------------ CALL modo 48
maq = cenario(imagens(), jp64=False)
maq.m.pc = 0xC003                       # CALL_CPM
maq.roda(10_000_000)
check("CALL em 48 KiB: erro limpo, PEEK(241)=6, volta",
      any("EXIGE JP64" in m for m in maq.mensagens)
      and maq.ram[PEEK_241] == 6 and maq.m.halted,
      f"{maq.mensagens} peek={maq.ram[PEEK_241]}")

# ------------------------------------------------------ CALL sucesso
maq = cenario(imagens())
maq.m.pc = 0xC003
check("CALL 49783 em 64 KiB: entra no CP/M",
      maq.roda_ate("A>", 60_000_000), repr(maq.mensagens))

print(f"\n{ok}/{tot} testes do carregador")
if ok != tot:
    sys.exit(1)
