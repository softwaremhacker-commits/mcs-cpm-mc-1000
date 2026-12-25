#!/usr/bin/env python3
"""Busca os utilitarios DRI do CP/M 2.2 (PIP, STAT, ED, ASM, LOAD, DDT,
SUBMIT, XSUB, DUMP) do repositorio RomWBW (Source/Images/d_cpm22/u0),
via API do GitHub com o conector custom.github-mc1000.
Origem: programas da Digital Research distribuidos com o CP/M 2.2;
redistribuicao autorizada pela DRDOS, Inc. (2022). Ver docs/ORIGEM.md."""
import base64, hashlib, json, os, sys, urllib.request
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

ARQUIVOS = ["PIP.COM", "STAT.COM", "ED.COM", "ASM.COM", "LOAD.COM",
            "DDT.COM", "SUBMIT.COM", "XSUB.COM", "DUMP.COM"]
DEST = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..",
                    "utilitarios")
os.makedirs(DEST, exist_ok=True)
repo = api("/repos/wwarthen/RomWBW")
branch = api(f"/repos/wwarthen/RomWBW/branches/{repo['default_branch']}")
commit = branch["commit"]["sha"]
print("RomWBW", repo["default_branch"], commit)
manifesto = {"repo": "wwarthen/RomWBW", "commit": commit, "arquivos": {}}
for nome in ARQUIVOS:
    d = api(f"/repos/wwarthen/RomWBW/contents/Source/Images/d_cpm22/u0/{nome}?ref={commit}")
    dados = base64.b64decode(d["content"])
    calc = hashlib.sha1(b"blob %d\0" % len(dados) + dados).hexdigest()
    assert calc == d["sha"], (nome, calc, d["sha"])
    open(os.path.join(DEST, nome), "wb").write(dados)
    manifesto["arquivos"][nome] = {
        "bytes": len(dados), "blob": d["sha"],
        "sha256": hashlib.sha256(dados).hexdigest()}
    print(nome, len(dados), "blob", d["sha"][:12])
# ReadMe de proveniencia da pasta
d = api(f"/repos/wwarthen/RomWBW/contents/Source/Images/d_cpm22/ReadMe.txt?ref={commit}")
open(os.path.join(DEST, "README-romwbw.txt"), "wb").write(
    base64.b64decode(d["content"]))
json.dump(manifesto, open(os.path.join(DEST, "origem.json"), "w"),
          indent=1)
print("manifesto em utilitarios/origem.json")
