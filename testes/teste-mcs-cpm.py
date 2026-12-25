#!/usr/bin/env python3
"""Testes do MCS-CPM em emulador Z80 (maquina.py): boot frio ate o
prompt, DIR, TYPE, STAT, programa transitorio (OLA), PIP
leitura/escrita entre drives, ERA/REN, FORMAT, boot quente,
Ctrl-C, teclado PS/2, Centronics (Ctrl-P), serial (PIP AUX: nao;
PUNCH/READER via programa), BASIC.COM e o carregador de boot
(partida, CALL, fallbacks).
Uso: ~/workspace/projects/mc1000-rom-analise/.venv/bin/python
     testes/teste-mcs-cpm.py
Nao prova hardware: PL48, CH376S/pendrive reais, MC6847, teclado,
impressora e serial de verdade ficam para o teste em hardware.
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
ok = tot = 0


def check(nome, cond, extra=""):
    global ok, tot
    tot += 1
    ok += bool(cond)
    print(("OK  " if cond else "FAIL"), nome, "" if cond else extra)


def imagens():
    return {
        "CPM-A.IMG": open(os.path.join(RAIZ, "pendrive/CPM-A.IMG"),
                          "rb").read(),
        "CPM-B.IMG": open(os.path.join(RAIZ, "pendrive/CPM-B.IMG"),
                          "rb").read(),
    }


def boot(pendrive=True):
    imgs = imagens()
    maq = Maquina(imgs, pendrive=pendrive)
    maq.ram[0xDC00:0xDC00 + 9216] = imgs["CPM-A.IMG"][128:128 + 9216]
    maq.m.pc = 0xF200
    maq.m.sp = 0xDC00
    return maq


# ---------------------------------------------------------------- boot
maq = boot()
check("boot frio ate o prompt A>", maq.roda_ate("A>", 30_000_000),
      repr(maq.texto_saida()))
tela = maq.tela()
check("banner e prompt na VRAM RG6 (64x24)",
      tela[0].startswith("MCS-CPM 2.2") and tela[2] == "A>",
      repr(tela[:4]))
check("IRQ do 555 injetada e tratada (RST $38)", maq.irqs > 10,
      str(maq.irqs))
check("pagina zero: JP WBOOT e JP BDOS+6",
      maq.ram[0] == 0xC3 and maq.ram[1] | maq.ram[2] << 8 == 0xF203
      and maq.ram[5] == 0xC3
      and maq.ram[6] | maq.ram[7] << 8 == 0xE406)

# ----------------------------------------------------------------- DIR
ok_dir, saida = maq.comando("DIR")
check("DIR lista os utilitarios",
      ok_dir and "PIP" in saida and "STAT" in saida
      and "FORMAT" in saida and "LEIA-ME" in saida, saida)
ok_dir, saida = maq.comando("DIR B:")
check("DIR B: lista o drive de trabalho",
      ok_dir and "LEIA-ME" in saida, saida)

# ---------------------------------------------------------------- TYPE
ok_type, saida = maq.comando("TYPE LEIA-ME.TXT")
check("TYPE mostra o texto", ok_type and "INSTALACAO" in saida,
      saida[:200])

# ------------------------------------------------- programa transitorio
ok_ola, saida = maq.comando("OLA")
check("OLA.COM roda, grava e rele TESTE.TXT",
      ok_ola and "OLA, MCS-CPM!" in saida and "OK" in saida, saida)
ok_type, saida = maq.comando("TYPE TESTE.TXT")
check("TYPE TESTE.TXT confirma a escrita",
      ok_type and "MCS-CPM funciona" in saida, saida)

# ---------------------------------------------------------------- STAT
ok_stat, saida = maq.comando("STAT")
check("STAT mostra espaco livre", ok_stat and "Space:" in saida, saida)

# ------------------------------------------------------------ PIP/ERA
ok_pip, saida = maq.comando("PIP B:=A:TESTE.TXT")
check("PIP copia A: -> B:", ok_pip, saida)
ok_dir, saida = maq.comando("DIR B:")
check("TESTE.TXT chegou ao B:", "TESTE" in saida, saida)
ok_ren, saida = maq.comando("REN B:NOVO.TXT=TESTE.TXT")
ok_dir, saida = maq.comando("DIR B:")
check("REN renomeia no B:", "NOVO" in saida, saida)
ok_era, saida = maq.comando("ERA B:NOVO.TXT")
ok_dir, saida = maq.comando("DIR B:")
check("ERA apaga no B:", "NOVO" not in saida, saida)
# imagem do B: no pendrive simulado reflete escrita e apagamento
img_b = bytes(maq.ch.files["CPM-B.IMG"])
entradas = [img_b[16384 + i * 32:16384 + i * 32 + 12]
            for i in range(512)]
check("CPM-B.IMG alterado no pendrive (NOVO apagado, TESTE copiado)",
      not any(e[0] == 0 and e[1:5] == b"NOVO" for e in entradas)
      and any(e[0] == 0xE5 and e[1:5] == b"NOVO" for e in entradas))

# -------------------------------------------------------------- FORMAT
ok_fmt, saida = maq.comando("FORMAT B:", prompt="Confirma")
check("FORMAT B: pede confirmacao", "apaga TODOS" in saida, saida)
inicio = len(maq.saida)
maq.digita("S")
check("FORMAT B: limpa e volta ao prompt (boot quente, drive B:)",
      maq.espera_prompt("B>", 60_000_000), maq.texto_saida(inicio))
ok_dir, saida = maq.comando("DIR B:", prompt="B>")
check("B: vazio depois do FORMAT", "NO FILE" in saida, saida)
ok_a, saida = maq.comando("A:", prompt="A>")
check("volta ao drive A:", ok_a, saida)
ok_fmt, saida = maq.comando("FORMAT A:")
check("FORMAT A: recusado (sistema)", "nao formata" in saida, saida)

# ---------------------------------------------------------- boot quente
maq.aperta(3)                    # Ctrl-C no prompt
maq.roda(600_000)
maq.solta()
check("Ctrl-C no prompt: boot quente e prompt de volta",
      maq.roda_ate("A>", 30_000_000), maq.texto_saida()[-100:])

# ------------------------------------------------------------- Centronics
inicio_cent = len(maq.cent_dados)
maq.aperta(16)                   # Ctrl-P liga copia p/ impressora
maq.roda(600_000)
maq.solta()
maq.roda(300_000)
ok_dir, saida = maq.comando("DIR")
maq.aperta(16)
maq.roda(600_000)
maq.solta()
maq.roda(300_000)
check("Ctrl-P copia a saida para a Centronics",
      b"PIP" in bytes(maq.cent_dados[inicio_cent:]),
      repr(bytes(maq.cent_dados[inicio_cent:])[:80]))

# ----------------------------------------------------------------- PS/2
# digita "DIR" + enter pelo PS/2 (scancodes set 2)
maq.ps2_envia([0x23, 0xF0, 0x23,   # D
               0x43, 0xF0, 0x43,   # I
               0x2D, 0xF0, 0x2D,   # R
               0x5A, 0xF0, 0x5A])  # enter
inicio = len(maq.saida)
check("teclado PS/2 digita DIR e executa",
      maq.roda_ate("A>", 60_000_000)
      and "PIP" in maq.texto_saida(inicio),
      maq.texto_saida(inicio)[:200])

# ------------------------------------------- serial e console (BIOS)
def chama_bios(desloc, c=0):
    maq.ram[0x0100] = 0x76              # HALT de retorno
    maq.m.sp = 0xBFF0
    maq.ram[maq.m.sp] = 0x00
    maq.ram[maq.m.sp + 1] = 0x01
    maq.m.c = c
    maq.m.pc = 0xF200 + desloc
    maq.m.halted = False
    for _ in range(400):
        maq.roda(5000)
        if maq.m.pc in (0x0100, 0x0101):
            break
    return maq.m.a


chama_bios(18, ord("X"))                # PUNCH
check("serial: PUNCH envia pela UART", bytes(maq.uart_tx) == b"X",
      repr(bytes(maq.uart_tx)))
maq.uart_rx += b"Y"
check("serial: READER recebe da UART", chama_bios(21) == ord("Y"))
for c in (27, ord("Y"), 32 + 2, 32 + 5, ord("X")):
    chama_bios(12, c)                   # CONOUT, VT52 ESC Y lin col
check("console: VT52 posiciona e escreve", maq.tela()[2][5] == "X",
      repr(maq.tela()[2]))

# ------------------------------------------------------------- BASIC.COM
maq.m.halted = False
maq.m.pc = 0x0000                       # boot quente de volta ao CCP
maq.espera_prompt()
ok_bas, saida = maq.comando("BASIC", prompt="Voltando")
maq.roda(2_000_000)
check("BASIC.COM desfaz o topo (OUT $0A,0) e salta p/ $C000",
      maq.banco and maq.banco[-1] == 0,
      f"banco={maq.banco} pc={maq.m.pc:04X}")

# ------------------------------------------------------- sem pendrive
maq2 = boot(pendrive=False)
maq2.roda(80_000_000)
tela2 = maq2.tela()
check("sem pendrive: banner + SEM CPM-A.IMG. e trava limpa",
      tela2[0].startswith("MCS-CPM") and "SEM CPM-A.IMG." in tela2[1],
      repr(tela2[:3]))

print(f"\n{ok}/{tot} testes do sistema")
if ok != tot:
    sys.exit(1)
