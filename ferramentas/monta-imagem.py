#!/usr/bin/env python3
"""Monta e inspeciona imagens de disco CP/M do MCS-CPM.

Geometria: setores de 128 bytes, 64 setores/trilha, 512 trilhas,
2 trilhas reservadas, blocos de 4 KiB, diretorio de 512 entradas.
Imagem de 4 MiB, pronta para a raiz do pendrive da PL48.

Uso:
  monta-imagem.py cria CPM-A.IMG [arquivo ...]   cria imagem e adiciona arquivos
  monta-imagem.py lista CPM-A.IMG                lista o diretorio
  monta-imagem.py verifica CPM-A.IMG             confere estrutura e arquivos
  monta-imagem.py extrai CPM-A.IMG NOME.EXT destino
"""
import os
import sys

SETOR = 128
SETORES_TRILHA = 64
TRILHAS = 512
TRILHAS_RESERVADAS = 2
BLOCO = 4096
ENTRADAS_DIR = 512
TAMANHO = SETOR * SETORES_TRILHA * TRILHAS          # 4 MiB
INICIO_DIR = SETOR * SETORES_TRILHA * TRILHAS_RESERVADAS
BLOCOS_DIR = (ENTRADAS_DIR * 32) // BLOCO           # 4 blocos
TOTAL_BLOCOS = (TAMANHO - INICIO_DIR) // BLOCO      # 1020


def nome_cpm(caminho):
    base = os.path.basename(caminho).upper()
    nome, _, ext = base.partition(".")
    nome = "".join(c for c in nome if c.isalnum() or c in "-_")[:8]
    ext = "".join(c for c in ext if c.isalnum())[:3]
    return nome.ljust(8), ext.ljust(3)


def entradas(img):
    for i in range(ENTRADAS_DIR):
        pos = INICIO_DIR + i * 32
        yield i, img[pos:pos + 32]


def blocos_usados(img):
    usados = set(range(BLOCOS_DIR))
    for _, e in entradas(img):
        if e[0] == 0xE5:
            continue
        for j in range(16, 32, 2):
            b = e[j] | (e[j + 1] << 8)
            if b:
                usados.add(b)
    return usados


def adiciona(img, caminho, usuario=0):
    dados = open(caminho, "rb").read()
    nome, ext = nome_cpm(caminho)
    registros = (len(dados) + 127) // 128
    blocos_necessarios = (len(dados) + BLOCO - 1) // BLOCO
    usados = blocos_usados(img)
    livres = [b for b in range(TOTAL_BLOCOS) if b not in usados]
    if len(livres) < blocos_necessarios:
        raise SystemExit(f"sem espaco para {caminho}")
    blocos = livres[:blocos_necessarios]
    for k, b in enumerate(blocos):
        trecho = dados[k * BLOCO:(k + 1) * BLOCO]
        img[INICIO_DIR + b * BLOCO:INICIO_DIR + b * BLOCO + len(trecho)] = trecho
    # Uma entrada de diretorio por extensao de ate 16 KiB (128 registros).
    restante = registros
    numero_ext = 0
    indice_bloco = 0
    while restante > 0 or numero_ext == 0:
        regs_ext = min(restante, 128)
        blocos_ext = blocos[indice_bloco:indice_bloco + 4]
        indice_bloco += len(blocos_ext)
        for i, e in entradas(img):
            if e[0] == 0xE5:
                pos = INICIO_DIR + i * 32
                entrada = bytearray(32)
                entrada[0] = usuario
                entrada[1:9] = nome.encode()
                entrada[9:12] = ext.encode()
                entrada[12] = numero_ext & 0x1F
                entrada[14] = (numero_ext >> 5) & 0x3F
                entrada[15] = regs_ext
                for j, b in enumerate(blocos_ext):
                    entrada[16 + j * 2] = b & 0xFF
                    entrada[17 + j * 2] = (b >> 8) & 0xFF
                img[pos:pos + 32] = entrada
                break
        restante -= regs_ext
        numero_ext += 1
        if restante <= 0:
            break
    return nome.strip(), ext.strip(), len(dados)


def cria(destino, arquivos):
    img = bytearray([0xE5]) * TAMANHO
    # Area de sistema zerada (carregador/CCP/BDOS entram na integracao).
    img[:INICIO_DIR] = bytes(INICIO_DIR)
    for arq in arquivos:
        nome, ext, tam = adiciona(img, arq)
        print(f"adicionado {nome}.{ext} ({tam} bytes)")
    with open(destino, "wb") as f:
        f.write(img)
    print(f"{destino}: {TAMANHO} bytes, {TOTAL_BLOCOS} blocos de {BLOCO}")


def lista(caminho):
    img = open(caminho, "rb").read()
    vistos = {}
    for _, e in entradas(img):
        if e[0] == 0xE5:
            continue
        nome = e[1:9].decode(errors="replace").strip()
        ext = e[9:12].decode(errors="replace").strip()
        chave = (e[0], nome, ext)
        vistos[chave] = vistos.get(chave, 0) + e[15] * 128
    for (usuario, nome, ext), tam in sorted(vistos.items()):
        print(f"usuario {usuario:2d}  {nome}.{ext:<3}  {tam:8d} bytes")
    usados = len(blocos_usados(img))
    print(f"{len(vistos)} arquivos, {usados}/{TOTAL_BLOCOS} blocos usados, "
          f"{(TOTAL_BLOCOS - usados) * BLOCO // 1024} KiB livres")


def verifica(caminho):
    img = open(caminho, "rb").read()
    assert len(img) == TAMANHO, f"tamanho {len(img)} != {TAMANHO}"
    dono = {}
    for i, e in entradas(img):
        if e[0] == 0xE5:
            continue
        assert e[0] < 16, f"entrada {i}: usuario invalido {e[0]}"
        for j in range(16, 32, 2):
            b = e[j] | (e[j + 1] << 8)
            if b:
                assert BLOCOS_DIR <= b < TOTAL_BLOCOS, f"entrada {i}: bloco {b}"
                assert b not in dono, f"bloco {b} em duas entradas"
                dono[b] = i
    print(f"{caminho}: estrutura OK, {len(dono)} blocos de dados conferidos")


def extrai(caminho, nome_ext, destino):
    img = open(caminho, "rb").read()
    nome, _, ext = nome_ext.upper().partition(".")
    partes = []
    for _, e in entradas(img):
        if e[0] == 0xE5:
            continue
        if e[1:9].decode().strip() == nome and e[9:12].decode().strip() == ext:
            partes.append(e)
    if not partes:
        raise SystemExit(f"{nome_ext} nao encontrado")
    partes.sort(key=lambda e: e[12] | (e[14] << 5))
    dados = bytearray()
    for e in partes:
        regs = e[15]
        bruto = bytearray()
        for j in range(16, 32, 2):
            b = e[j] | (e[j + 1] << 8)
            if b:
                bruto += img[INICIO_DIR + b * BLOCO:INICIO_DIR + (b + 1) * BLOCO]
        dados += bruto[:regs * 128]
    open(destino, "wb").write(dados)
    print(f"{nome_ext} -> {destino} ({len(dados)} bytes)")


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "cria":
        cria(sys.argv[2], sys.argv[3:])
    elif cmd == "lista":
        lista(sys.argv[2])
    elif cmd == "verifica":
        verifica(sys.argv[2])
    elif cmd == "extrai":
        extrai(sys.argv[2], sys.argv[3], sys.argv[4])
    else:
        print(__doc__)
        sys.exit(1)
