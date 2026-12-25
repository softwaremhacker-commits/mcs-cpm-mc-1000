# Origem e licenças — MCS-CPM

Preparado por Marcelo Coelho Silva.

## CCP e BDOS (CP/M 2.2)

`src/cpm22/ccp.asm` e `src/cpm22/bdos.asm` vêm do repositório
público **brouhaha/cpm22** (github.com/brouhaha/cpm22), commit
`01018abbccce0bdf4874b0b2ed1a048c5fcc2987`, baixados por
`build/busca-fontes.py`, que confere o SHA do blob do Git de cada
arquivo:

| Arquivo | Bytes | Blob Git |
|---|---:|---|
| `ccp.asm` | 26689 | `2f1ae7d16e05a6b9e5794db7d6472c637da66daf` |
| `bdos.asm` | 67207 | `edc42d6bbaff4cd329b7f1e69f3f5048c7c7db98` |
| `LICENSE.txt` | — | `e7cefdf2b27a7ee2b38056c0d65f182aefc8fb85` |

São os fontes do CP/M 2.2 da Digital Research, desmontados e
comentados pelo projeto de origem, remontados aqui sem alteração
de comportamento, realocados para CCP em `$DC00` e BDOS em
`$E400` (`build/monta-sistema.py` só adapta a sintaxe do montador
e fixa a origem; os números de série CCP/BDOS ficam zerados, como
no fonte).

A licença é a carta de Bryan Sparks (DRDOS, Inc.) de 2022-07-07,
em `src/cpm22/LICENSE.txt`: a DRDOS autoriza usar, distribuir,
modificar, melhorar e disponibilizar o CP/M e trabalhos derivados
do código da Digital Research. É essa autorização que permite
redistribuir CCP, BDOS e os utilitários abaixo, com a origem
declarada neste arquivo.

## Utilitários da Digital Research

`utilitarios/*.COM` vêm do repositório público **wwarthen/RomWBW**
(github.com/wwarthen/RomWBW), pasta `Source/Images/d_cpm22/u0/`,
commit `316a45b34f5e69a0ab7a420b6967ae9877379f8e`, baixados por
`build/busca-utilitarios.py`, que confere o SHA do blob do Git de
cada arquivo e grava o inventário em `utilitarios/origem.json`.
É a distribuição DRI do CP/M-80 2.2, adaptada ao RomWBW, sob a
mesma autorização da DRDOS citada acima. O leia-me da origem está
em `utilitarios/README-romwbw.txt`.

| Arquivo | Bytes | Observação da origem |
|---|---:|---|
| `PIP.COM` | 7424 | |
| `STAT.COM` | 5248 | |
| `ED.COM` | 6656 | |
| `ASM.COM` | 8192 | |
| `LOAD.COM` | 1792 | |
| `DDT.COM` | 4864 | patch RomWBW: usa RST 6 em vez de RST 7 — convém ao MCS-CPM, onde RST 7 (`$38`) é a interrupção do 555 |
| `SUBMIT.COM` | 1280 | patch oficial DRI: `$$$.SUB` sempre no drive A: |
| `XSUB.COM` | 768 | |
| `DUMP.COM` | 512 | |

## Código próprio

Escritos para este projeto, sem código de terceiros:

- `src/bios-mcs-cpm.asm` — BIOS completa.
- `src/carregador-boot.asm` — carregador de boot da ROM B.
- `src/proprios/*.asm` — `FORMAT.COM`, `COPY.COM`, `BASIC.COM`,
  `OLA.COM`.
- `ferramentas/monta-imagem.py` — ferramenta de imagens.
- `build/*.py` — busca de fontes e montagem reproduzível.
- `testes/*.py` — harness de emulador. O simulador do CH376S
  (`testes/ch376_sim.py`) foi copiado do projeto PL48/CH376 do
  mesmo autor e adaptado ao modo host USB (modo 6 e
  `DISK_CONNECT`); a fonte de 64×24 (`src/fonte.py`) veio do
  projeto de texto 64 colunas/TXPRN do mesmo autor.
