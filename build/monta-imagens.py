#!/usr/bin/env python3
"""Monta as imagens do pendrive: pendrive/CPM-A.IMG (sistema +
utilitarios) e pendrive/CPM-B.IMG (trabalho).

Pre-requisitos: build/monta-sistema.py (sistema.bin) e os
utilitarios DRI em utilitarios/ (build/busca-utilitarios.py).
Os utilitarios proprios sao montados aqui de src/proprios/.
"""
import binascii
import json
import os
import subprocess
import sys
import unicodedata

AQUI = os.path.dirname(os.path.abspath(__file__))
RAIZ = os.path.dirname(AQUI)
ASM = os.path.expanduser(
    "~/workspace/projects/freeway-mc1000/tools/z88dk/bin/z88dk-z80asm")
sys.path.insert(0, os.path.join(RAIZ, "ferramentas"))
import importlib.util
spec = importlib.util.spec_from_file_location(
    "monta_imagem", os.path.join(RAIZ, "ferramentas", "monta-imagem.py"))
monta_imagem = importlib.util.module_from_spec(spec)
spec.loader.exec_module(monta_imagem)

PROPRIOS = ["format", "copy", "basic", "ola"]
DRI = ["PIP.COM", "STAT.COM", "ED.COM", "ASM.COM", "LOAD.COM",
       "DDT.COM", "SUBMIT.COM", "XSUB.COM", "DUMP.COM"]


def monta_proprios():
    saidas = []
    for nome in PROPRIOS:
        destino = os.path.join(AQUI, nome.upper() + ".COM")
        subprocess.run([ASM, "-b", "-o=" + destino,
                        os.path.join(RAIZ, "src", "proprios",
                                     nome + ".asm")],
                       check=True, cwd=AQUI)
        saidas.append(destino)
    return saidas


def manual_txt():
    """MANUAL.TXT: manual de uso em ASCII puro para o TYPE."""
    texto = open(os.path.join(RAIZ, "docs", "MANUAL-DE-USO.md"),
                 encoding="utf-8").read()
    texto = unicodedata.normalize("NFKD", texto)
    texto = texto.encode("ascii", "ignore").decode()
    texto = texto.replace("#", "").replace("`", "").replace("*", "")
    linhas = [l.rstrip()[:64] for l in texto.split("\n")]
    destino = os.path.join(AQUI, "MANUAL.TXT")
    open(destino, "w", newline="\r\n").write("\n".join(linhas))
    return destino


def main():
    proprios = monta_proprios()
    manual = manual_txt()
    leia = os.path.join(RAIZ, "pendrive", "LEIA-ME.TXT")
    dri = [os.path.join(RAIZ, "utilitarios", n) for n in DRI]
    for caminho in dri:
        assert os.path.exists(caminho), \
            f"falta {caminho}; rode build/busca-utilitarios.py"
    sistema = os.path.join(AQUI, "sistema.bin")
    assert os.path.exists(sistema), "rode build/monta-sistema.py antes"

    img_a = os.path.join(RAIZ, "pendrive", "CPM-A.IMG")
    img_b = os.path.join(RAIZ, "pendrive", "CPM-B.IMG")
    monta_imagem.cria(img_a, dri + proprios + [leia, manual])
    monta_imagem.grava_sistema(img_a, sistema)
    monta_imagem.cria(img_b, [leia])
    monta_imagem.verifica(img_a)
    monta_imagem.verifica(img_b)
    monta_imagem.lista(img_a)
    monta_imagem.lista(img_b)
    info = {}
    for nome, caminho in [("CPM-A.IMG", img_a), ("CPM-B.IMG", img_b)]:
        dados = open(caminho, "rb").read()
        info[nome] = {"bytes": len(dados),
                      "crc32": "%08x" % binascii.crc32(dados)}
    json.dump(info, open(os.path.join(AQUI, "imagens.json"), "w"),
              indent=1)
    print(json.dumps(info, indent=1))


if __name__ == "__main__":
    main()
