#!/usr/bin/env python3
"""Publica a arvore do projeto no GitHub (softwaremhacker-commits/
mcs-cpm-mc-1000) via API: cria blobs binarios (base64 no campo
encoding, nunca como conteudo de texto), monta a tree sobre o
commit atual, cria commit e atualiza a branch. Depois le a arvore
de volta e confere tamanho e SHA de cada arquivo.
Uso: python3 build/publica-github.py [mensagem]
Preparado por Marcelo Coelho Silva.
"""
import base64
import hashlib
import json
import os
import sys

sys.path.insert(0, "/opt/muse/skills/custom-connector-setup/bin")
from dynamic_credentials import (  # noqa: E402
    add_surrogate_to_request, read_json_response)

import urllib.request  # noqa: E402

REPO = "softwaremhacker-commits/mcs-cpm-mc-1000"
RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# O que entra no repositorio: fontes, docs, ferramentas, imagens
# prontas, utilitarios, testes e scripts de build. Fora: artefatos
# intermediarios de build/ (regeneraveis) e o zip (vai ao Dropbox).
INCLUI = [
    "README.md", "RELATORIO.md",
    "docs/ARQUITETURA.md", "docs/MANUAL-DE-USO.md",
    "docs/MANUAL-MONTA-IMAGEM.md", "docs/ORIGEM.md",
    "src/bios-mcs-cpm.asm", "src/carregador-boot.asm", "src/fonte.py",
    "src/cpm22/ccp.asm", "src/cpm22/bdos.asm",
    "src/cpm22/LICENSE.txt", "src/cpm22/README-origem.md",
    "src/cpm22/Makefile",
    "src/proprios/format.asm", "src/proprios/copy.asm",
    "src/proprios/basic.asm", "src/proprios/ola.asm",
    "ferramentas/monta-imagem.py",
    "build/busca-fontes.py", "build/busca-utilitarios.py",
    "build/monta-sistema.py", "build/monta-imagens.py",
    "build/publica-github.py", "build/sistema.json",
    "build/imagens.json",
    "testes/maquina.py", "testes/teclado.py", "testes/ch376_sim.py",
    "testes/teste-mcs-cpm.py", "testes/teste-carregador.py",
    "utilitarios/origem.json", "utilitarios/README-romwbw.txt",
    "pendrive/CPM-A.IMG", "pendrive/CPM-B.IMG",
    "pendrive/LEIA-ME.TXT",
] + [f"utilitarios/{n}.COM" for n in (
    "PIP", "STAT", "ED", "ASM", "LOAD", "DDT", "SUBMIT", "XSUB",
    "DUMP")]


def api(metodo, caminho, corpo=None):
    dados = json.dumps(corpo).encode() if corpo is not None else None
    req = urllib.request.Request(
        f"https://api.github.com{caminho}", data=dados,
        method=metodo,
        headers={"Accept": "application/vnd.github+json",
                 "Content-Type": "application/json",
                 "X-GitHub-Api-Version": "2022-11-28"})
    add_surrogate_to_request(req, "custom.github-mc1000",
                             allowed_hosts=["api.github.com"])
    with urllib.request.urlopen(req, timeout=120) as resp:
        return read_json_response(resp)


def blob_sha(dados):
    cab = f"blob {len(dados)}\0".encode()
    return hashlib.sha1(cab + dados).hexdigest()


def main():
    mensagem = sys.argv[1] if len(sys.argv) > 1 else \
        "MCS-CPM implementado: CCP/BDOS, BIOS, imagens e testes"
    ref = api("GET", f"/repos/{REPO}/git/ref/heads/main")
    pai = ref["object"]["sha"]
    commit_pai = api("GET", f"/repos/{REPO}/git/commits/{pai}")
    entradas = []
    esperado = {}
    for rel in INCLUI:
        caminho = os.path.join(RAIZ, rel)
        dados = open(caminho, "rb").read()
        esperado[rel] = (len(dados), blob_sha(dados))
        blob = api("POST", f"/repos/{REPO}/git/blobs", {
            "content": base64.b64encode(dados).decode(),
            "encoding": "base64"})
        assert blob["sha"] == esperado[rel][1], (rel, blob)
        entradas.append({"path": rel, "mode": "100644",
                         "type": "blob", "sha": blob["sha"]})
        print("blob", rel, len(dados), blob["sha"][:12])
    tree = api("POST", f"/repos/{REPO}/git/trees", {
        "base_tree": commit_pai["tree"]["sha"], "tree": entradas})
    commit = api("POST", f"/repos/{REPO}/git/commits", {
        "message": mensagem, "tree": tree["sha"],
        "parents": [pai]})
    api("PATCH", f"/repos/{REPO}/git/refs/heads/main",
        {"sha": commit["sha"]})
    print("commit", commit["sha"])
    # Leitura de volta: arvore recursiva, tamanho e SHA por arquivo
    arvore = api("GET", f"/repos/{REPO}/git/trees/{tree['sha']}"
                         "?recursive=1")
    vistos = {e["path"]: (e.get("size"), e["sha"])
              for e in arvore["tree"] if e["type"] == "blob"}
    erros = []
    for rel, (tam, sha) in esperado.items():
        if vistos.get(rel) != (tam, sha):
            erros.append((rel, esperado[rel], vistos.get(rel)))
    if erros:
        print("DIVERGENCIAS:", erros)
        raise SystemExit(1)
    print(f"leitura de volta OK: {len(esperado)} arquivos, "
          "tamanhos e SHAs conferem")
    json.dump({"commit": commit["sha"], "tree": tree["sha"],
               "arquivos": {k: {"bytes": v[0], "blob": v[1]}
                            for k, v in esperado.items()}},
              open(os.path.join(RAIZ, "build", "publicacao.json"),
                   "w"), indent=1)


if __name__ == "__main__":
    main()
