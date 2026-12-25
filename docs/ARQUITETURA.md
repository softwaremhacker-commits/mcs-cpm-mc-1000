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

## Boot: partida automática, fallback e CALL

Especificação de Marcelo em 25/12/2026. A tentativa de entrar no
MCS-CPM é a mesma na partida e pelo comando do BASIC; muda só quem
chama.

### Partida no modo 64 KiB

1. Reset com JP64 em 64 KiB: topo em flash, ROM B no comando. Antes do
   banner do BASIC, o gancho de partida mostra na tela de texto:

   ```text
   BUSCANDO MCS-CPM NO PENDRIVE...
   [CTRL-C] CANCELA E VAI AO BASIC
   ```

2. O carregador monta o pendrive pelo CH376S, repetindo por até **5 s**
   enquanto o pendrive acorda; `CTRL-C` cancela em qualquer etapa antes
   da virada do topo. Teto total da tentativa: **20 s** — a partida
   nunca fica presa esperando o CP/M.
3. Abre `CPM-A.IMG` na raiz e valida: tamanho de **4 MiB exatos** e o
   cabeçalho da área de sistema (formato abaixo). Imagem sem sistema
   instalado — inclusive as imagens atuais do projeto, com a área de
   sistema zerada — reprova aqui, como deve ser.
4. Mostra `CARREGANDO MCS-CPM` com um ponto por KiB lido, copia o
   carregador residente para a faixa reservada `$B800–$BFFF`, vira o
   topo para RAM de lá (`OUT $0A, banco OR $C0`), lê o sistema para
   `$DC00–$FFFF`, confere a soma e salta para o boot frio da BIOS em
   `$F200`. O prompt `A>` aparece. Depois da virada do topo o
   `CTRL-C` é ignorado até o sucesso ou a volta.
5. **Falha em qualquer ponto** — sem pendrive, sem `CPM-A.IMG`, imagem
   inválida, erro de leitura, cancelamento — mostra o motivo, desfaz a
   virada do topo se ela já tiver acontecido, restaura o modo de tela
   e carrega o **BASIC normalmente**, sem travar a partida:

   ```text
   MCS-CPM NAO CARREGADO:
   SEM PENDRIVE.
   CARREGANDO O BASIC...
   ```

   As linhas de motivo são `SEM PENDRIVE.`, `SEM CPM-A.IMG NA RAIZ.`,
   `CPM-A.IMG INVALIDO.`, `ERRO DE LEITURA DO PENDRIVE.` e
   `CANCELADO.`, com pausa de cerca de 2 s para leitura antes do
   banner do BASIC. O código do motivo fica em `PEEK(241)`: 1 sem
   pendrive, 2 sem imagem, 3 imagem inválida, 4 erro de leitura,
   5 cancelado, 6 JP64 fora de 64 KiB.

No modo **48 KiB** a partida é o BASIC de sempre, sem tentativa e sem
mensagem.

### De volta pelo BASIC: `CALL 49251`

Já no BASIC do modo 64 KiB — porque a partida caiu no fallback, ou
porque o pendrive só foi encaixado depois —, o comando

```basic
CALL 49251
```

repete a tentativa inteira, com as mesmas mensagens. O endereço
49251 (`$C063`) é o vetor proposto, o primeiro após a tabela de
saltos `$C000–$C060`, a confirmar livre na rodada da ROM B; se estiver
ocupado, vale o primeiro vetor livre seguinte e o decimal publicado no
manual muda junto. O `CALL` do BASIC do MC-1000 é numérico decimal,
como o `CALL 49169` do manual original.

- **Se a tentativa falhar**, volta ao BASIC com a mensagem do motivo e
  o código em `PEEK(241)`, com **programa e variáveis preservados**: a
  tentativa só usa a faixa reservada `$B800–$BFFF` e a área de trabalho
  da ROM B, e o BASIC do modo 64 KiB nasce com o HIMEM abaixo da faixa
  reservada justamente para isso. O que não se preserva: arquivos
  abertos em `PR#3`/`PR#4` são invalidados pela tentativa — feche-os
  antes do `CALL` — e o canal de saída volta ao `PR#0`.
- **Se a tentativa der certo**, é troca de sistema: o CP/M toma a
  máquina e o programa BASIC não é retomável. Salve antes se importar.
- **No modo 48 KiB**, `CALL 49251` não tenta nada: mostra
  `MCS-CPM EXIGE JP64 EM 64KB.`, põe 6 em `PEEK(241)` e volta ao BASIC
  sem mudar nada. É erro limpo, não erro de BASIC: dentro de um
  programa, a execução continua na instrução seguinte.

### Cabeçalho da área de sistema

O primeiro setor de 128 bytes da imagem é o cabeçalho; o sistema
(CCP, BDOS, BIOS) vem logo depois, ainda nas trilhas reservadas:

| Bytes | Conteúdo |
|---|---|
| 0–7 | Assinatura `MCS-CPM` seguida de zero |
| 8 | Versão do formato, 1 |
| 9–10 | Endereço de carga, `$DC00`, byte baixo primeiro |
| 11–12 | Tamanho do sistema em bytes |
| 13–14 | Soma de 16 bits de todos os bytes do sistema |
| 15–127 | Reservado, zeros |

O carregador confere assinatura, versão, endereço e tamanho antes da
virada do topo, e a soma depois da leitura, já com o topo em RAM; soma
errada desfaz a virada e cai no fallback como imagem inválida. Gravar
cabeçalho e sistema na imagem é trabalho da rodada de integração
(ferramenta e montagem CCP/BDOS/BIOS), registrado na fila abaixo.

Boot quente (fim de programa, `Ctrl-C` no CP/M): a BIOS relê CCP e
BDOS da área de sistema da imagem, pulando o setor de cabeçalho, sem
passar pela flash.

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

## Fila da ROM B (próxima rodada autorizada)

Registrado em 25/12/2026, sem remontar ROM nenhuma — a regra de Marcelo
é perguntar antes de refazer as ROMs. A rodada que ele autorizar
implementa, a partir de `src/carregador-boot.asm`:

1. Gancho de partida: no reset com JP64 em 64 KiB, antes do banner do
   BASIC, chamar a tentativa do MCS-CPM com as mensagens declaradas;
   no modo 48 KiB, partida intacta.
2. Vetor do `CALL`: confirmar `$C063` livre (ou o primeiro vetor livre
   após `$C060`), publicar o decimal no manual e ligar o vetor à mesma
   tentativa, com o erro limpo do modo 48 KiB.
3. Faixa reservada `$B800–$BFFF` no modo 64 KiB: HIMEM do BASIC abaixo
   dela só nesse modo, sem mudar o modo 48 KiB nem os `PEEK` de sempre.
4. Mensagens, timeouts (5 s de montagem, teto de 20 s, pausa de 2 s no
   fallback), cancelamento por `CTRL-C` antes da virada do topo,
   códigos de motivo em `PEEK(241)` e preservação de programa e
   variáveis na falha pelo `CALL`, com invalidação declarada dos
   arquivos `PR#3`/`PR#4`.
5. Validação da imagem: tamanho exato, cabeçalho da área de sistema e
   soma, com desfazimento da virada do topo em qualquer falha tardia.
6. Na mesma integração: gravar cabeçalho e sistema (CCP/BDOS/BIOS
   montados) no `CPM-A.IMG` pela ferramenta de imagens, para a
   tentativa passar a ter o que carregar.
