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
| `$DC00–$E3FF` | CCP (2034 bytes montados, alocação de 2 KiB) |
| `$E400–$F1FF` | BDOS (3566 bytes montados, entrada em `$E406`) |
| `$F200–$FFFF` | BIOS do MCS-CPM, buffers de diretório e de setor, pilha do sistema |

CCP e BDOS são montados dos fontes públicos do CP/M 2.2 realocados para
essas bases (`build/monta-sistema.py`, origem em `docs/ORIGEM.md`); o BDOS
calcula a base da BIOS como o próximo `$xx00` acima dele, `$F200`, onde
começa a tabela de saltos padrão de 17 entradas. O sistema completo
(CCP + BDOS + BIOS, com enchimento) tem 9216 bytes (`$2400`).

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
`BLM=31`, `EXM=1`, `DSM=1019`, `DRM=511`, `AL0=$FF`, `AL1=$00`, `CKS=0`,
`OFF=2`. O `CKS=0` (sem vetor de conferência de diretório) é desvio
declarado do desenho inicial: a imagem é um arquivo fixo no pendrive,
que não é trocado no meio da sessão — trocar de pendrive exige voltar
ao BASIC ou religar — e os 128 bytes do vetor fazem falta na BIOS.

A BIOS traduz trilha/setor para posição dentro do arquivo
(`posição = (trilha × 64 + setor) × 128`) e usa os comandos de leitura e
escrita por bytes do CH376S sobre o arquivo aberto. Trocar de drive é fechar
um arquivo e abrir outro; o pendrive nunca é formatado pelo CP/M.

## Console: 64 × 24

Formato oficial do console, decidido por Marcelo em 25/12/2026: **64
colunas × 24 linhas**.

- **Renderização:** modo gráfico RG6 do MC6847, 256 × 192 pixels, com
  célula de caractere de 4 × 8 pixels — 64 células na horizontal e 24 na
  vertical, sem sobra. Fonte própria da BIOS (a mesma do texto de 64
  colunas/TXPRN do projeto), glifo de 4 × 6 pixels com respiro vertical.
  Monocromático no par de cores do RG6; o inverso (`ESC p`/`ESC q` do
  VT52) é estado de desenho: o que se escreve com inverso ligado sai
  invertido.
- **Sem sombra de texto (desvio declarado):** o desenho inicial previa
  sombra de 64 × 24 = 1.536 bytes, mas ela não coube em `$F200–$FFFF`
  (3.584 bytes) junto de fonte, tabelas de teclado, buffers de disco e
  código — a BIOS montada ocupa 3581 dos 3584 bytes. A rolagem move o
  mapa de bits na própria VRAM (5888 bytes) e limpa a última linha; não
  há atributo por célula guardado. O mapa de memória não mudou e a TPA
  ficou inteira.
- **Quebra de linha:** automática na coluna 64, sem rolagem horizontal.
  Linha de programa de época feita para 80 colunas ocupa duas linhas do
  console. Posicionamento absoluto de cursor (VT52/ADM-3A, interpretados na
  BIOS) limita a coluna a 63 e a linha a 23.
- **Cursor:** bloco invertido sobre a célula atual. O tratador do
  `RST $38` do 555 só conta o tempo (relógio de 16 bits e contador de
  piscamento, preservando AF/HL); quem desenha e apaga o cursor é a
  espera de tecla da BIOS, nunca a interrupção — a IRQ não toca VRAM
  nem AY.
- **Terminais:** VT52 (`ESC A/B/C/D/H/I/J/K/Y`, `ESC E`, `ESC p/q`) e
  ADM-3A (`ESC =`, `ESC T`), além de CR, LF, BS, TAB, FF, `^Z`, `^K` e
  `^^`. Quebra pendente na coluna 64: linha de exatamente 64 colunas
  seguida de CRLF não gera linha em branco extra.
- **Teclados:** matriz do MC-1000 pelo AY-3-8910, com debounce de duas
  varreduras e sem repetição automática; PS/2 da PL48 (scancodes
  conjunto 2, leiaute US, setas como sequências VT52), fila de 8 bytes.
  Sem auto-repeat é desvio declarado, por espaço na BIOS.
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
   instalado reprova aqui, como deve ser.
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
errada desfaz a virada e cai no fallback como imagem inválida. Cabeçalho e sistema já vêm gravados no `CPM-A.IMG` entregue; quem grava
é o comando `sistema` do `monta-imagem.py` sobre o `sistema.bin` da
montagem (`build/monta-sistema.py`).

Boot quente (fim de programa, `Ctrl-C` no CP/M): a BIOS relê CCP e
BDOS da área de sistema da imagem, pulando o setor de cabeçalho, sem
passar pela flash.

## Origem e licença dos componentes

Detalhe arquivo a arquivo em `docs/ORIGEM.md`. Em resumo:

- BIOS, carregador e utilitários próprios (`FORMAT`, `COPY`, `BASIC`,
  `OLA`): código próprio deste projeto, em `src/`.
- CCP e BDOS: fontes públicos do CP/M 2.2 (repositório brouhaha/cpm22,
  commit fixado), realocados sem mudança de comportamento.
- Utilitários clássicos (`PIP`, `STAT`, `ED`, `ASM`, `LOAD`, `DDT`,
  `SUBMIT`, `XSUB`, `DUMP`): distribuição DRI via RomWBW, commit fixado,
  com os patches declarados em `docs/ORIGEM.md` — inclusive o DDT usando
  RST 6, que convém aqui porque RST 7 é a IRQ do 555.
- A redistribuição se apoia na autorização da DRDOS, Inc. de 2022-07-07
  (`src/cpm22/LICENSE.txt`), que permite usar, distribuir, modificar e
  melhorar o CP/M e derivados da Digital Research.
- Programas de outras empresas não fazem parte do projeto.

## Estado e próximos passos

Implementado e testado em emulador em 25/12/2026 (placar em
`RELATORIO.md`): CCP/BDOS realocados, BIOS completa ocupando 3581 dos
3584 bytes de `$F200–$FFFF`, cabeçalho e sistema no `CPM-A.IMG`,
utilitários nas imagens, ferramenta estendida (`adiciona`, `sistema`,
`cabecalho`) e carregador de boot montável (934 bytes, residente de 164
bytes na faixa `$B800–$BFFF`), testado com stubs dos pontos de
integração. Nenhuma ROM foi remontada nesta frente.

Pontos de integração que a ROM B precisa declarar ao integrar o
carregador (cabeçalho de `src/carregador-boot.asm`):

1. `ROMB_PRINT` — imprimir string terminada em zero na tela de texto.
2. `ROMB_TECLA` — ler tecla sem esperar (0 = nenhuma, 3 = CTRL-C).
3. `PEEK_241` — endereço do código de motivo lido por `PEEK(241)`
   (provisório `$00F1`).
4. `CURSOR_CEL` — célula do cursor na tela de texto (`$015B` na ROM
   original), para os pontos de progresso.
5. **Leitura do JP64/MODE64** — o desenho inicial dizia porta `$0C`
   bit 1, mas `$0C` é a Centronics da PL48 de E/S; onde o estado do
   JP64 é legível por software precisa ser declarado pelo hardware/
   ROM B. O carregador isola isso em `PORTA_STATUS`/`BIT_JP64`.
6. HIMEM do BASIC modo 64 abaixo de `$B800` e o vetor do `CALL 49251`.
7. Banco do BASIC e vetor de reset para o `BASIC.COM` voltar
   (`OUT $0A,0` + `JP $C000` é a hipótese atual).

Pendente: rodada da ROM B com o banco do carregador e, com a PL48 modo
64 em mãos, teste em hardware — CH376S/pendrive reais, MC6847, teclado,
Centronics e serial de verdade não foram provados em emulador.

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
6. Declarar os pontos de integração listados em "Estado e próximos
   passos" (impressão, tecla, `PEEK(241)`, cursor, leitura do JP64,
   HIMEM, vetor do CALL, banco do BASIC). Cabeçalho e sistema já estão
   gravados no `CPM-A.IMG`; a tentativa já tem o que carregar.
