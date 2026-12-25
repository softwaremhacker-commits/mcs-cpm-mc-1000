#!/usr/bin/env python3
"""Monta o sistema MCS-CPM: CCP ($DC00) + BDOS ($E400) + BIOS ($F200).

Fontes: src/cpm22/ccp.asm e bdos.asm (Digital Research, via
brouhaha/cpm22; ver docs/ORIGEM.md) e src/bios-mcs-cpm.asm (proprio).
Montador: z88dk-z80asm (CCP/BDOS em mnemonicos 8080, -m8080).
Saidas em build/: ccp.bin, bdos.bin, bios.bin, sistema.bin
($DC00-$FFFF, 9216 bytes) e sistema.json com tamanhos e CRC32.
"""
import binascii
import json
import os
import re
import subprocess
import sys

AQUI = os.path.dirname(os.path.abspath(__file__))
RAIZ = os.path.dirname(AQUI)
ASM = os.path.expanduser(
    "~/workspace/projects/freeway-mc1000/tools/z88dk/bin/z88dk-z80asm")
sys.path.insert(0, os.path.join(RAIZ, "src"))
from fonte import packed_pairs  # noqa: E402


def prep_cpm22(origem, destino):
    """Adapta a sintaxe do Macro Assembler AS para o z80asm:
    tira .cpu/title/end e troca 'set' por 'equ' nos equates de BIOS."""
    saida = []
    for linha in open(origem, encoding="latin-1"):
        s = linha.rstrip("\n")
        if re.match(r"\s*\.(cpu|title)\b", s) or re.match(r"\s*title\b", s):
            continue
        if re.match(r"\s*end(\s|$)", s):
            continue
        s = re.sub(r"^(\w+)\s+set\s+", r"\1\tequ\t", s)
        saida.append(s)
    open(destino, "w", encoding="latin-1").write("\n".join(saida) + "\n")


def monta(args, cwd=AQUI):
    print("+", " ".join(args))
    subprocess.run(args, check=True, cwd=cwd)


# Tabelas PS/2 set 2, layout US: scancode -> ASCII (0 = sem caractere).
# So ate $6F; enter/backspace/esc/tab/setas sao tratados no codigo.
PS2_NORMAL = {
    0x0E: "`", 0x15: "q", 0x16: "1", 0x1A: "z", 0x1B: "s", 0x1C: "a",
    0x1D: "w", 0x1E: "2", 0x21: "c", 0x22: "x", 0x23: "d", 0x24: "e",
    0x25: "4", 0x26: "3", 0x29: " ", 0x2A: "v", 0x2B: "f", 0x2C: "t",
    0x2D: "r", 0x2E: "5", 0x31: "n", 0x32: "b", 0x33: "h", 0x34: "g",
    0x35: "y", 0x36: "6", 0x3A: "m", 0x3B: "j", 0x3C: "u", 0x3D: "7",
    0x3E: "8", 0x41: ",", 0x42: "k", 0x43: "i", 0x44: "o", 0x45: "0",
    0x46: "9", 0x49: ".", 0x4A: "/", 0x4B: "l", 0x4C: ";", 0x4D: "p",
    0x4E: "-", 0x52: "'", 0x54: "[", 0x55: "=", 0x5B: "]", 0x5D: "\\",
    0x69: "1", 0x6B: "4", 0x6C: "7", 0x70: "0", 0x71: ".", 0x72: "2",
    0x73: "5", 0x74: "6", 0x75: "8", 0x79: "+", 0x7A: "3", 0x7B: "-",
    0x7C: "*", 0x7D: "9",
}
PS2_SHIFT = {
    0x0E: "~", 0x15: "Q", 0x16: "!", 0x1A: "Z", 0x1B: "S", 0x1C: "A",
    0x1D: "W", 0x1E: "@", 0x21: "C", 0x22: "X", 0x23: "D", 0x24: "E",
    0x25: "$", 0x26: "#", 0x29: " ", 0x2A: "V", 0x2B: "F", 0x2C: "T",
    0x2D: "R", 0x2E: "%", 0x31: "N", 0x32: "B", 0x33: "H", 0x34: "G",
    0x35: "Y", 0x36: "^", 0x3A: "M", 0x3B: "J", 0x3C: "U", 0x3D: "&",
    0x3E: "*", 0x41: "<", 0x42: "K", 0x43: "I", 0x44: "O", 0x45: ")",
    0x46: "(", 0x49: ">", 0x4A: "?", 0x4B: "L", 0x4C: ":", 0x4D: "P",
    0x4E: "_", 0x52: '"', 0x54: "{", 0x55: "+", 0x5B: "}", 0x5D: "|",
    0x69: "1", 0x6B: "4", 0x6C: "7", 0x70: "0", 0x71: ".", 0x72: "2",
    0x73: "5", 0x74: "6", 0x75: "8", 0x79: "+", 0x7A: "3", 0x7B: "-",
    0x7C: "*", 0x7D: "9",
}


def tabela_ps2(nome, mapa):
    linhas = [f"{nome}:"]
    dados = [ord(mapa.get(i + 0x0E, "\0")) for i in range(0x50)]
    for i in range(0, len(dados), 16):
        linhas.append("        defb    " +
                      ",".join(str(b) for b in dados[i:i + 16]))
    return "\n".join(linhas)


def main():
    # CCP e BDOS realocados
    prep_cpm22(os.path.join(RAIZ, "src/cpm22/ccp.asm"),
               os.path.join(AQUI, "ccp-prep.asm"))
    prep_cpm22(os.path.join(RAIZ, "src/cpm22/bdos.asm"),
               os.path.join(AQUI, "bdos-prep.asm"))
    monta([ASM, "-m8080", "-Dorigin=0xDC00", "-b", "-o=ccp.bin",
           "ccp-prep.asm"])
    monta([ASM, "-m8080", "-Dorigin=0xE400", "-b", "-o=bdos.bin",
           "bdos-prep.asm"])
    ccp = open(os.path.join(AQUI, "ccp.bin"), "rb").read()
    bdos = open(os.path.join(AQUI, "bdos.bin"), "rb").read()
    assert len(ccp) <= 0x800, f"CCP {len(ccp)} > 2048"
    assert len(bdos) <= 0xE00, f"BDOS {len(bdos)} > 3584"
    # entrada do BDOS em +6 tem de ser JP para dentro do BDOS
    assert bdos[6] == 0xC3
    destino = bdos[7] | (bdos[8] << 8)
    assert 0xE400 <= destino < 0xF200, hex(destino)

    # BIOS com fonte e tabelas PS/2 geradas
    fonte = packed_pairs()
    assert len(fonte) == 288
    linhas_fonte = []
    for i in range(0, len(fonte), 16):
        linhas_fonte.append("        defb    " + ",".join(
            "$%02x" % b for b in fonte[i:i + 16]))
    bios_src = open(os.path.join(RAIZ, "src/bios-mcs-cpm.asm")).read()
    bios_src = bios_src.replace("\n@FONTE@\n", "\n"+"\n".join(linhas_fonte)+"\n")
    pares = [(c, PS2_SHIFT[c]) for c in sorted(PS2_SHIFT)
             if PS2_NORMAL.get(c) != PS2_SHIFT[c]
             and not PS2_NORMAL.get(c, " ").islower()]
    linhas_pares = ["PS2_TAB_SHIFT:"]
    for i in range(0, len(pares), 8):
        linhas_pares.append("        defb    " + ",".join(
            f"{c},{ord(ch)}" for c, ch in pares[i:i + 8]))
    linhas_pares.append("        defb    0")
    bios_src = bios_src.replace(
        "\n@PS2TAB@\n",
        "\n" + tabela_ps2("PS2_TAB_NORMAL", PS2_NORMAL) + "\n" +
        "\n".join(linhas_pares) + "\n")
    open(os.path.join(AQUI, "bios-final.asm"), "w").write(bios_src)
    monta([ASM, "-b", "-m", "-s", "-o=bios.bin", "bios-final.asm"])
    bios = open(os.path.join(AQUI, "bios.bin"), "rb").read()
    assert len(bios) <= 0xE00, f"BIOS {len(bios)} > 3584 ($F200-$FFFF)"
    # tabela de saltos: 17 JP
    for i in range(17):
        assert bios[i * 3] == 0xC3, f"salto {i} da BIOS"

    sistema = (ccp.ljust(0x800, b"\0") + bdos.ljust(0xE00, b"\0") +
               bios.ljust(0xE00, b"\0"))
    assert len(sistema) == 0x2400
    open(os.path.join(AQUI, "sistema.bin"), "wb").write(sistema)
    info = {
        "ccp": {"bytes": len(ccp), "crc32": "%08x" % binascii.crc32(ccp)},
        "bdos": {"bytes": len(bdos),
                 "crc32": "%08x" % binascii.crc32(bdos)},
        "bios": {"bytes": len(bios), "livre": 0xE00 - len(bios),
                 "crc32": "%08x" % binascii.crc32(bios)},
        "sistema": {"bytes": len(sistema),
                    "crc32": "%08x" % binascii.crc32(sistema),
                    "soma16": sum(sistema) & 0xFFFF},
    }
    json.dump(info, open(os.path.join(AQUI, "sistema.json"), "w"),
              indent=1)
    print(json.dumps(info, indent=1))


if __name__ == "__main__":
    main()
