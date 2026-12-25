# Relatório da implementação — MCS-CPM

25/12/2026. Preparado por Marcelo Coelho Silva.

## Implementado

- **CCP/BDOS realocados** dos fontes públicos do CP/M 2.2
  (brouhaha/cpm22, commit fixado), CCP em `$DC00` (2034 bytes),
  BDOS em `$E400` (3566 bytes), origem e licença em
  `docs/ORIGEM.md`. Montagem reproduzível em
  `build/monta-sistema.py`.
- **BIOS completa** em `$F200–$FFFF`: console 64×24 no RG6
  (VT52/ADM-3A, inverso, quebra pendente na coluna 64), teclado da
  matriz pelo AY e PS/2 (leiaute US, sem auto-repeat), disco
  CH376S sobre `CPM-A/B/C.IMG`, Centronics, RS-232 9600 8N1,
  tratador RST `$38` (só conta tempo; cursor desenhado no poll),
  boot frio e quente. Ocupa 3581 dos 3584 bytes — 3 bytes livres.
- **Cabeçalho e sistema** gravados na área reservada do
  `CPM-A.IMG` (assinatura `MCS-CPM`, versão 1, carga `$DC00`,
  sistema de 9216 bytes, soma16 conferida).
- **Utilitários nas imagens**: PIP, STAT, ED, ASM, LOAD, DDT,
  SUBMIT, XSUB, DUMP (Digital Research via RomWBW, origem em
  `docs/ORIGEM.md`) e FORMAT, COPY, BASIC, OLA (próprios), mais
  `LEIA-ME.TXT` e `MANUAL.TXT`. `CPM-A.IMG`: 15 arquivos, 3976 KiB
  livres. `CPM-B.IMG`: só o leia-me, 4060 KiB livres.
- **Ferramenta estendida**: `monta-imagem.py` ganhou `adiciona`,
  `sistema` e `cabecalho`; manual dela atualizado.
- **Carregador de boot** montável para a ROM B: 934 bytes,
  residente de 164 bytes em `$B800–$BFFF`, mensagens, fallback ao
  BASIC, `CALL 49251`, códigos em `PEEK(241)`. Pontos de
  integração com a ROM B declarados no cabeçalho do fonte e em
  `docs/ARQUITETURA.md`. Nenhuma ROM foi remontada.

Desvios declarados do desenho inicial: `CKS=0` (trocar pendrive
exige reiniciar), sem sombra de texto de 1536 bytes (rolagem move
o bitmap na VRAM), glifo 4×6, sem auto-repeat, PS/2 em leiaute US.

## Testado (emulador Z80 local)

- `testes/teste-mcs-cpm.py`: **28/28** — boot frio até o prompt
  `A>`, banner na VRAM RG6 decodificada, IRQ RST `$38`, página
  zero, `DIR`, `DIR B:`, `TYPE`, `OLA` gravando e relendo
  `TESTE.TXT`, `STAT`, `PIP` A:→B:, `REN`, `ERA`, conferência do
  `CPM-B.IMG` alterado, `FORMAT B:` com confirmação e boot
  quente, `FORMAT A:` recusado, Ctrl-C, Ctrl-P para a
  Centronics, teclado PS/2, serial PUNCH/READER, VT52, `BASIC`
  desfazendo o topo, sem pendrive com trava limpa.
- `testes/teste-carregador.py`: **10/10** — partida até o prompt,
  mensagens, virada do topo (`OUT $0A,$C0`), pontos de progresso,
  fallbacks sem pendrive/sem imagem/imagem inválida/CTRL-C com
  `PEEK(241)` 1/2/3/5, CALL em 48 KiB com código 6, CALL em
  64 KiB entrando no CP/M. Stubs de `ROMB_PRINT`/`ROMB_TECLA` e
  porta de status JP64 simulada.
- Imagens conferidas pela ferramenta: estrutura e cabeçalho OK
  nas duas.

Não executado: `COPY` integral (32768 setores; lento por
natureza, código montado e presente na imagem, sem prova de
ponta a ponta no harness).

## Arquivos e CRC32

| Arquivo | Bytes | CRC32 |
|---|---:|---|
| CCP | 2034 | `87a5f52b` |
| BDOS | 3566 | `095ea73a` |
| BIOS | 3581 | `08c860ab` |
| Sistema (CCP+BDOS+BIOS) | 9216 | `f716eeed` |
| `pendrive/CPM-A.IMG` | 4194304 | `2876343b` |
| `pendrive/CPM-B.IMG` | 4194304 | `a5861700` |
| Carregador (montagem de teste) | 934 | `8f9f767d` |
| `FORMAT.COM` | 465 | `bf08b8c6` |
| `COPY.COM` | 547 | `c07b3b75` |
| `BASIC.COM` | 38 | `48c15310` |
| `OLA.COM` | 489 | `8c0c12e4` |

## Publicação e sincronização

GitHub `softwaremhacker-commits/mcs-cpm-mc-1000` e Dropbox
`Doc/MC-1000/MCS-CPM/`, conferidos por leitura de volta byte a
byte (tamanho e SHA/CRC de cada arquivo, inclusive `.IMG` e
`.COM`).

## Pendências restantes e motivo

1. **Integração do carregador à ROM B** — frente própria, rodada
   autorizada de remontagem da ROM. Pontos a declarar:
   `ROMB_PRINT`, `ROMB_TECLA`, endereço de `PEEK(241)`, célula do
   cursor, HIMEM do BASIC modo 64 abaixo de `$B800`, vetor do
   `CALL 49251`, banco do BASIC para o `BASIC.COM`.
2. **Leitura do JP64/MODE64** — o desenho inicial dizia porta
   `$0C` bit 1, mas `$0C` é a Centronics da PL48 de E/S; onde o
   estado é legível precisa ser declarado pelo hardware/ROM B.
   O carregador isola isso em `PORTA_STATUS`/`BIT_JP64`.
3. **Teste em hardware** — PL48 no modo 64 KiB, CH376S/pendrive
   reais, MC6847, teclado, Centronics e serial de verdade não
   foram provados; tudo acima é emulador/harness local.
