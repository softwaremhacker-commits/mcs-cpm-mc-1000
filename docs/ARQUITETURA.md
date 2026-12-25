# Arquitetura do MCS-CPM

CP/M 2.2 no CCE MC-1000 com PL48 no modo de 64 KiB. Documento de projeto:
mapa de memória, discos, portas e o que falta integrar.

Preparado por Marcelo Coelho Silva.

## Hardware de base

- MC-1000: Z80A, MC6847, janela de VRAM em `$8000–$9FFF` alternada pelo
  bit 0 da porta `$80`; o MC6847 lê a VRAM de forma transparente ao Z80A,
  então a janela fica em RAM no repouso e só abre para escrever na tela.
- PL48 modo 64 KiB (jumper JP64 em 2–3): SRAM UM61512 cobrindo
  `$0000–$FFFF`, RAM interna desabilitada pelo `DSB64`, topo
  `$C000–$FFFF` comutável entre flash da ROM B e RAM pelos bits D7+D6 da
  porta `$0A` — topo em RAM só com `OUT $0A, banco OR $C0`, qualquer escrita
  normal de banco volta à flash, reset nasce em flash.
- CH376S nas portas `$08` (dados) e `$09` (comando/status), pendrive FAT.
- RS-232, Centronics e PS/2 da PL48 para auxiliar, lista e teclado.
- Interrupção periódica do 555 gerando `RST $38`: a BIOS instala tratador
  próprio na página zero e devolve o controle sem sujar o sistema.

## Mapa de memória do sistema

Sistema de 62 KiB nominal, área de programas (TPA) de `$0100` a `$DBFF`,
cerca de 54,7 KiB livres para programas `.COM`.

| Faixa | Conteúdo |
|---|---|
| `$0000–$00FF` | Página zero do CP/M: salto ao boot quente, vetor do BDOS em `$0005`, FCBs padrão em `$005C`/`$006C`, buffer DMA em `$0080` |
| `$0100–$DBFF` | TPA — programas transitórios |
| `$DC00–$DFFF` | CCP (2 KiB) |
| `$E400–$EFFF` | BDOS (3,5 KiB) — endereço de entrada realocado conforme a montagem |
| `$F200–$FFFF` | BIOS do MCS-CPM, buffers de diretório e de setor, pilha do sistema |

Os endereços exatos de CCP/BDOS seguem a montagem escolhida na rodada de
integração; a BIOS é montada para a base `$F200` e a tabela de saltos dela
começa nesse endereço, como manda o padrão CP/M.

## Discos: arquivos-imagem no pendrive

Cada drive CP/M é um arquivo comum na raiz do pendrive FAT, apresentado ao
BDOS como disco de setores de 128 bytes:

| Drive | Arquivo | Papel |
|---|---|---|
| `A:` | `CPM-A.IMG` | Sistema e utilitários |
| `B:` | `CPM-B.IMG` | Trabalho |
| `C:` | `CPM-C.IMG` | Reserva/extra, se existir |

Geometria declarada de cada imagem (4 MiB):

- Setores de 128 bytes, 64 setores por trilha, 512 trilhas.
- 2 trilhas reservadas no início (área do sistema: carregador, CCP, BDOS).
- Blocos de alocação de 4 KiB, 1.020 blocos úteis.
- Diretório de 512 entradas.

Parâmetros do bloco de disco (DPB) correspondentes: `SPT=64`, `BSH=5`,
`BLM=31`, `EXM=1`, `DSM=1019`, `DRM=511`, `AL0=$FF`, `AL1=$00`, `CKS=128`,
`OFF=2`.

A BIOS traduz trilha/setor para posição dentro do arquivo
(`posição = (trilha × 64 + setor) × 128`) e usa os comandos de leitura e
escrita por bytes do CH376S sobre o arquivo aberto. Trocar de drive é fechar
um arquivo e abrir outro; o pendrive nunca é formatado pelo CP/M.

## Console: 64 × 24

Formato oficial do console, decidido por Marcelo em 25/12/2026: **64
colunas × 24 linhas**.

- **Renderização:** modo gráfico RG6 do MC6847, 256 × 192 pixels, com
  célula de caractere de 4 × 8 pixels — 64 células na horizontal e 24 na
  vertical, sem sobra. Fonte própria da BIOS, glifo de 3 × 7 pixels com
  1 pixel de respiro à direita e 1 linha em branco embaixo. Monocromático
  no par de cores do RG6; inverso por célula invertendo os bits do glifo
  (atributo guardado junto do caractere no buffer, bit 7).
- **Buffer de tela:** sombra de texto de 64 × 24 = 1.536 bytes na região da
  BIOS (`$F200–$FFFF`, 3.584 bytes). Cabe sem mudar o mapa: restam cerca de
  2 KiB para código da BIOS, fonte, tabelas e buffers de disco — a conta é
  conferida na montagem da BIOS; se estourar, a saída declarada é descer a
  base da BIOS e encolher a TPA na mesma medida, nunca espremer o buffer.
  Rolagem copia o buffer de texto (1.472 bytes) e redesenha as linhas
  afetadas na VRAM, em vez de mover o mapa de bits inteiro.
- **Quebra de linha:** automática na coluna 64, sem rolagem horizontal.
  Linha de programa de época feita para 80 colunas ocupa duas linhas do
  console. Posicionamento absoluto de cursor (VT52/ADM-3A, interpretados na
  BIOS) limita a coluna a 63 e a linha a 23.
- **Cursor:** bloco invertido sobre a célula atual, piscando pelo tratador
  do `RST $38` do 555.
- **Relação com a ROM B:** o console não usa o `COLUMN 80` da ROM B; é
  renderização própria da BIOS sobre o RG6, porque a ROM B sai da frente
  quando o topo vira RAM. A rotina de texto gráfico da ROM B (TXPRN) serve
  de referência de fonte e de escrita na janela, não de dependência.
- **Relação com a VRAM2:** com a futura VRAM2, o mesmo formato 64 × 24 pode
  ganhar cor e atributos por célula pelo plano de atributos, sem mudar
  geometria, buffer nem programas — troca só a camada de desenho da BIOS.
- Teclado da matriz do MC-1000 e, quando presente, teclado PS/2 da PL48.
- A janela de VRAM abre só no instante de escrever na tela e volta para RAM
  em seguida; programa CP/M nenhum percebe a janela no meio da TPA.

## Boot

1. Reset com JP64 em 64 KiB: topo em flash, ROM B no comando.
2. O carregador, num banco da flash, abre `CPM-A.IMG` pelo CH376S, lê a
   área de sistema da imagem para o topo da RAM e prepara a página zero.
3. De RAM baixa, escreve `OUT $0A, banco OR $C0`: o topo vira RAM.
4. Salta para a entrada de boot frio da BIOS, que inicializa console e
   discos e entrega ao CCP. O prompt `A>` aparece.

Boot quente (fim de programa, `Ctrl-C`): a BIOS relê CCP e BDOS da área de
sistema da imagem, sem passar pela flash.

## Origem e licença dos componentes

- BIOS e carregador: código próprio deste projeto, em `src/`.
- CCP, BDOS e utilitários clássicos (`STAT`, `PIP`, `ED`, `ASM`, `LOAD`,
  `DDT`, `SUBMIT`, `DUMP`): obra da Digital Research. Desde 2022 a DRDOS,
  Inc. autoriza usar, distribuir, modificar e melhorar o CP/M e derivados da
  Digital Research. Mesmo assim, esta primeira entrega **não** redistribui
  esses binários: as imagens saem com a estrutura pronta e os arquivos de
  texto do projeto, e a ferramenta `monta-imagem.py` coloca nelas os
  binários que o usuário obtiver das fontes públicas (Computer History
  Museum e arquivos da comunidade CP/M). Numa rodada seguinte, com a
  montagem CCP/BDOS realocada conferida, os utilitários podem entrar nas
  imagens com a origem declarada arquivo a arquivo.
- Programas de terceiros (editores, linguagens, jogos) não fazem parte do
  projeto.

## Estado e próximos passos

Pronto e conferido localmente: manual de uso, esta arquitetura, ferramenta
de imagens e as imagens `CPM-A.IMG`/`CPM-B.IMG` geradas e verificadas por
leitura de volta com a própria ferramenta.

Especificação e código-fonte inicial, aguardando integração: BIOS
(`src/bios-mcs-cpm.asm`) e carregador (`src/carregador-boot.asm`). Os pontos
de integração com a ROM B estão marcados como `EQU` a preencher na rodada
autorizada de remontagem da ROM — nenhuma ROM foi remontada nesta entrega.

Pendente: rodada da ROM B com o banco do carregador, montagem CCP/BDOS
realocada para o mapa acima, teste em emulador e, com a PL48 modo 64
fabricada, teste em hardware.
