#!/usr/bin/env python3
"""Busca fontes publicos do CP/M 2.2 (brouhaha/cpm22) via API do GitHub,
com o conector custom.github-mc1000. Commit fixado; confere o SHA do blob."""
import base64, hashlib, json, os, sys, urllib.request, urllib.error
sys.path.insert(0, "/opt/muse/skills/custom-connector-setup/bin")
from dynamic_credentials import add_surrogate_to_request, read_json_response

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a):
        raise RuntimeError("redirect refused")

def api(path):
    req = urllib.request.Request("https://api.github.com" + path,
        headers={"Accept": "application/vnd.github+json",
                 "X-GitHub-Api-Version": "2022-11-28"})
    add_surrogate_to_request(req, "custom.github-mc1000",
                             allowed_hosts=["api.github.com"])
    with urllib.request.build_opener(NoRedirect()).open(req, timeout=120) as r:
        return read_json_response(r)

COMMIT = "01018abbccce0bdf4874b0b2ed1a048c5fcc2987"
DEST = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "src", "cpm22")
ESPERADO = {  # blob sha visto na listagem do repositorio
    "LICENSE.txt": "e7cefdf2b27a7ee2b38056c0d65f182aefc8fb85",
    "ccp.asm": "2f1ae7d16e05a6b9e5794db7d6472c637da66daf",
    "bdos.asm": "edc42d6bbaff4cd329b7f1e69f3f5048c7c7db98",
    "README.md": "49096d5c1e721a636a0ac30de7adf093afa13d69",
    "Makefile": "da3398f78951f173186e48854482ee2944b6884b",
}
os.makedirs(DEST, exist_ok=True)
for nome, sha in ESPERADO.items():
    d = api(f"/repos/brouhaha/cpm22/contents/{nome}?ref={COMMIT}")
    assert d["sha"] == sha, (nome, d["sha"], sha)
    dados = base64.b64decode(d["content"])
    # conferencia do blob sha do git: sha1("blob <tam>\\0" + dados)
    calc = hashlib.sha1(b"blob %d\0" % len(dados) + dados).hexdigest()
    assert calc == sha, (nome, calc)
    destino = os.path.join(DEST, nome if nome != "README.md" else "README-origem.md")
    open(destino, "wb").write(dados)
    print(nome, len(dados), "bytes, blob", sha[:12], "OK")
