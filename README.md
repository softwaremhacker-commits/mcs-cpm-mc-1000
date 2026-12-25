# MCS-CPM

CP/M 2.2 para o CCE MC-1000 com a expansão PL48 no modo de 64 KiB.

Preparado por Marcelo Coelho Silva.

## O que é

O MCS-CPM leva o CP/M 2.2, o sistema operacional clássico dos micros Z80,
ao MC-1000 equipado com a PL48. Com o jumper JP64 na posição de 64 KiB, a
SRAM da placa cobre todo o espaço de endereços e a partida tenta buscar
o MCS-CPM no pendrive, mostrando mensagem ao usuário: se o pendrive ou
o conteúdo correto faltarem, o BASIC carrega normalmente, e já no BASIC
o comando `CALL 49251` tenta de novo. Com o sistema carregado, a flash
da ROM B sai da frente e a máquina passa a rodar CP/M com
área de programas de quase 55 KiB, console de 64 colunas × 24 linhas em software,
impressora Centronics, serial RS-232 e discos guardados como arquivos-imagem
no pendrive.

## Conteúdo

- `docs/MANUAL-DE-USO.md` — manual de uso do CP/M 2.2 no MC-1000 com PL48,
  em português, para quem vai usar o sistema.
- `docs/ARQUITETURA.md` — mapa de memória, discos, portas e decisões de
  projeto.
- `docs/MANUAL-MONTA-IMAGEM.md` — manual de instalação e uso da
  ferramenta `monta-imagem.py`: criar, listar, verificar e extrair
  arquivos das imagens de disco.
- `src/bios-mcs-cpm.asm` — BIOS completa: console 64×24 no RG6, teclado do
  micro e PS/2, disco pelo CH376S sobre `CPM-A/B/C.IMG`, Centronics,
  RS-232, tratador RST `$38`, boot frio e quente.
- `src/cpm22/` — fontes do CCP e do BDOS do CP/M 2.2 (origem e licença em
  `docs/ORIGEM.md`), realocados para `$DC00`/`$E400` na montagem.
- `src/proprios/` — utilitários próprios: `FORMAT`, `COPY`, `BASIC`, `OLA`.
- `utilitarios/` — utilitários da Digital Research (PIP, STAT, ED, ASM,
  LOAD, DDT, SUBMIT, XSUB, DUMP), origem em `docs/ORIGEM.md`.
- `build/` — montagem reproduzível: busca as fontes públicas conferindo
  SHA, monta CCP/BDOS/BIOS, grava sistema e utilitários nas imagens.
- `testes/` — harness em emulador Z80: boot até o prompt, DIR, TYPE,
  programa transitório, leitura/escrita, FORMAT, PS/2, Centronics e o
  carregador de boot com os fallbacks.
- `docs/ORIGEM.md` — origem e licença de cada peça de terceiros.
- `RELATORIO.md` — placar da implementação: o que foi testado, CRCs e
  pendências.
- `src/carregador-boot.asm` — carregador que viverá num banco da flash da
  ROM B: partida automática no modo de 64 KiB com mensagens, fallback ao
  BASIC em qualquer falha, nova tentativa pelo `CALL 49251`, validação da
  imagem e virada do topo para o CP/M. Pontos de integração com a ROM B
  declarados no cabeçalho do fonte.
- `ferramentas/monta-imagem.py` — ferramenta que cria e inspeciona as
  imagens de disco CP/M.
- `pendrive/` — arquivos prontos para copiar à raiz do pendrive da PL48:
  `CPM-A.IMG` (disco de sistema), `CPM-B.IMG` (disco de trabalho) e o
  `LEIA-ME.TXT` de instalação.

## Estado

Sistema implementado e testado em emulador em 25/12/2026: CCP/BDOS
realocados de fontes públicas do CP/M 2.2, BIOS completa, cabeçalho e
sistema gravados na área reservada do `CPM-A.IMG`, utilitários nas imagens
e carregador de boot montável para a ROM B. O placar dos testes, os CRCs e
o que não foi testável sem hardware estão em `RELATORIO.md`. Restam a
integração do carregador à ROM B (rodada autorizada de remontagem da ROM,
frente própria) e o teste em hardware com a PL48 no modo de 64 KiB. CCP,
BDOS e utilitários da Digital Research são redistribuídos sob a
autorização da DRDOS de 2022, com origem declarada em `docs/ORIGEM.md`.

## Licença e origem

O CP/M é obra da Digital Research. Desde 2022, a DRDOS, Inc., detentora dos
direitos, autoriza usar, distribuir, modificar e melhorar o CP/M e seus
derivados da Digital Research. Programas de outras empresas não estão
cobertos por essa autorização e não fazem parte deste projeto.

## Segundo sistema: MSC-DOS

A PL48 em modo de 64 KiB terá um segundo sistema, o **MSC-DOS**
(MSX-DOS para o MC-1000, especificado em 25/12/2026): mesmos BIOS,
console 64×24, boot com mensagem, fallback ao BASIC e nova tentativa
por `CALL`, mas lendo o pendrive diretamente em FAT12/FAT16/FAT32 com
subdiretórios, em vez de arquivos-imagem. Os dois convivem no mesmo
pendrive — `CPM-A.IMG`/`CPM-B.IMG` de um lado, `MSCDOS.SYS`/
`COMMAND.COM` do outro — e, com os dois presentes, a partida oferece
a escolha do sistema, como especificado no projeto MSC-DOS. O
comportamento de partida só com o MCS-CPM no pendrive não muda.
