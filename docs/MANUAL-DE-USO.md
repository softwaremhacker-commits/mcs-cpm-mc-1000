# Manual de uso do MCS-CPM

CP/M 2.2 no CCE MC-1000 com expansão PL48.

Preparado por Marcelo Coelho Silva.

## 1. O que é o CP/M

O CP/M é o sistema operacional que dominou os micros profissionais de 8 bits
no fim dos anos 1970 e começo dos 1980: Osborne, Kaypro, e no Brasil os
micros de escritório da época. Ele é um sistema de linha de comandos: você
digita ordens curtas, como `DIR` para listar os arquivos do disco, e o
sistema executa. Programas do CP/M são arquivos com extensão `.COM`.

No MC-1000, o CP/M roda com a expansão PL48 no modo de 64 KiB. A tela vira
um console de **64 colunas × 24 linhas** em software, o teclado do micro (ou
um teclado PS/2
ligado na PL48) comanda, a impressora pode ser a Centronics da placa e os
discos são arquivos guardados no pendrive.

O sistema tem três partes, e vale conhecer os nomes porque eles aparecem em
mensagens e em outros manuais:

- **CCP** — o interpretador de comandos, dono do prompt `A>`.
- **BDOS** — o núcleo que cuida dos arquivos e dos pedidos dos programas.
- **BIOS** — a parte feita para esta máquina: tela, teclado, pendrive,
  impressora e serial.

## 2. Antes de ligar: o jumper e o pendrive

1. Com o micro **desligado**, coloque o jumper plástico **JP64** da PL48 na
   posição de **64 KiB** (pinos 2–3). Na posição de 48 KiB o micro liga no
   BASIC da ROM B, como sempre.
2. Copie para a **raiz do pendrive** os arquivos da pasta `pendrive/` do
   projeto: `CPM-A.IMG`, `CPM-B.IMG` e `LEIA-ME.TXT`. O pendrive continua
   sendo um pendrive comum, em FAT: os discos do CP/M são esses dois
   arquivos-imagem dentro dele.
3. Encaixe o pendrive na PL48 e ligue o micro.

Nunca troque o jumper com o micro ligado, e não retire o pendrive enquanto
um programa estiver gravando — o arquivo-imagem pode ficar inconsistente,
como aconteceria com um disquete retirado no meio da gravação.

## 3. Entrando no CP/M

Com o JP64 em 64 KiB, a partida tenta entrar no MCS-CPM sozinha. Ao
ligar, antes de qualquer banner, a tela mostra:

```text
BUSCANDO MCS-CPM NO PENDRIVE...
[CTRL-C] CANCELA E VAI AO BASIC
```

Se o pendrive estiver encaixado e o `CPM-A.IMG` estiver na raiz com o
sistema instalado, aparece `CARREGANDO MCS-CPM` com pontinhos de
progresso e, em poucos segundos, a tela de abertura e o prompt:

```text
MCS-CPM 2.2 - MC-1000 com PL48
A>
```

A letra antes do `>` é o **drive atual**: `A:` é o disco de sistema
(`CPM-A.IMG`) e `B:` é o disco de trabalho (`CPM-B.IMG`). Um terceiro
arquivo-imagem, `CPM-C.IMG`, se existir no pendrive, vira o drive `C:`.
Para trocar de drive, digite a letra seguida de dois-pontos e Enter:

```text
A>B:
B>
```

### Se não entrar: o BASIC carrega normalmente

Sem pendrive, sem `CPM-A.IMG` na raiz, com a imagem inválida ou com
erro de leitura, a partida **não trava**: mostra o motivo por cerca de
2 segundos e carrega o BASIC normalmente, como se nada fosse:

```text
MCS-CPM NAO CARREGADO:
SEM PENDRIVE.
CARREGANDO O BASIC...
```

Os motivos possíveis são `SEM PENDRIVE.`, `SEM CPM-A.IMG NA RAIZ.`,
`CPM-A.IMG INVALIDO.`, `ERRO DE LEITURA DO PENDRIVE.` e `CANCELADO.`
— este último quando você aperta `Ctrl-C` durante a busca para ir
direto ao BASIC. O código do motivo fica guardado em `PEEK(241)`, para
quem quiser conferir pelo BASIC: 1 sem pendrive, 2 sem imagem,
3 imagem inválida, 4 erro de leitura, 5 cancelado, 6 JP64 fora de
64 KiB. Com o MSC-DOS no mesmo pendrive há ainda 7 (`BOOT.TXT`
pedindo BASIC), 8 (sem `MSCDOS.SYS`) e 9 (`MSCDOS.SYS` inválido).

No modo de **48 KiB** não há tentativa nenhuma: o micro liga direto no
BASIC da ROM B, como sempre.

### Tentando de novo pelo BASIC: `CALL 49783`

Caiu no BASIC porque o pendrive não estava encaixado? Encaixe o
pendrive e, no prompt do BASIC, digite:

```basic
CALL 49783
```

A tentativa se repete inteira, com as mesmas mensagens da partida. Se
der certo, o CP/M toma a máquina — salve o programa BASIC antes, se
houver um, porque ele não volta. Se falhar, a mensagem do motivo
aparece e você continua no BASIC **com o programa e as variáveis
preservados**; só arquivos abertos em `PR#3`/`PR#4` são invalidados
pela tentativa, então feche-os antes do `CALL`.

No modo de 48 KiB, o `CALL 49783` não tenta nada: responde
`MCS-CPM EXIGE JP64 EM 64KB.` e volta ao BASIC sem mudar nada. Para
entrar no CP/M é preciso desligar, passar o JP64 para 64 KiB e ligar
de novo.

## 4. Nomes de arquivo

Todo arquivo tem nome de até **8 letras** e extensão de até **3 letras**,
separados por ponto: `CARTA.TXT`, `PIP.COM`, `AGENDA.DAT`. Não há pastas
dentro do disco CP/M; no lugar delas existem as **áreas de usuário**, de 0 a
15, dentro de cada drive (veja o comando `USER`).

Duas extensões têm significado especial:

- `.COM` — programa executável. Para rodar, digite só o nome, sem extensão.
- `.TXT` — texto comum, que o comando `TYPE` mostra na tela.

Nos comandos que aceitam vários arquivos, dois curingas funcionam:

- `*` substitui nome ou extensão inteiros: `DIR *.TXT` lista os textos.
- `?` substitui uma letra: `DIR CARTA?.TXT` pega `CARTA1.TXT`, `CARTA2.TXT`.

## 5. Comandos internos

Estes comandos moram no próprio CCP e funcionam mesmo sem nenhum programa no
disco.

| Comando | O que faz | Exemplo |
|---|---|---|
| `DIR` | Lista os arquivos do drive atual | `DIR`, `DIR B:`, `DIR *.COM` |
| `ERA` | Apaga arquivos | `ERA CARTA.TXT`, `ERA *.BAK` |
| `REN` | Renomeia: nome novo primeiro | `REN NOVO.TXT=VELHO.TXT` |
| `TYPE` | Mostra um arquivo de texto na tela | `TYPE LEIA-ME.TXT` |
| `SAVE` | Grava um trecho da memória num arquivo | `SAVE 10 PROG.COM` |
| `USER` | Troca a área de usuário (0 a 15) | `USER 3` |

Observações:

- `ERA *.*` pede confirmação antes de apagar tudo. Pense duas vezes: não há
  lixeira no CP/M.
- `SAVE n nome` grava `n` páginas de 256 bytes a partir do endereço `$0100`.
  É o jeito clássico de salvar um programa montado na memória.
- Arquivos de outra área de usuário não aparecem no `DIR`. Se um arquivo
  "sumiu", confira se você não trocou de área sem perceber.

## 6. Comandos externos principais

Estes são programas `.COM` que ficam no disco de sistema. Digite o nome e os
argumentos; quase todos aceitam `?` ou nenhum argumento para mostrar ajuda.

| Programa | Para que serve |
|---|---|
| `STAT` | Mostra espaço livre, tamanho dos arquivos e estado dos drives |
| `PIP` | Copia arquivos entre drives e dispositivos: `PIP B:=A:CARTA.TXT` |
| `ED` | Editor de textos de linha, o editor clássico do CP/M |
| `ASM` | Montador 8080: transforma `PROG.ASM` em `PROG.HEX` |
| `LOAD` | Transforma `PROG.HEX` em `PROG.COM` executável |
| `DDT` | Depurador: examina memória, roda programa passo a passo |
| `SUBMIT` | Executa uma lista de comandos guardada num arquivo `.SUB` |
| `DUMP` | Mostra o conteúdo de um arquivo em hexadecimal |

Estes comandos são próprios do MCS-CPM:

- `FORMAT B:` (ou `C:`) — limpa o disco de trabalho, apagando todos os
  arquivos dele; pede confirmação. O disco de sistema `A:` não é
  formatado, para o sistema não se apagar.
- `COPY B: C:` — copia um disco inteiro para outro, setor a setor, para
  fazer reserva do disco de trabalho. É lento por natureza: são 32768
  setores, e um pontinho marca cada trilha copiada.
- `BASIC` — encerra o CP/M e volta ao BASIC da ROM B sem desligar.
- `OLA` — programa de exemplo: saúda, cria o arquivo `TESTE.TXT`, grava,
  relê e confere. Serve para provar que o disco está gravando.

O `XSUB`, companheiro do `SUBMIT`, também está no disco de sistema.

## 7. Rodando programas

Para rodar um programa, digite o nome dele. O CP/M procura o `.COM` no drive
atual e na área de usuário atual:

```text
A>STAT
A>PIP B:=CARTA.TXT
```

Argumentos depois do nome são entregues ao programa. O console do MCS-CPM
tem **64 colunas × 24 linhas**. Muitos programas de época foram feitos para
telas de 80 colunas; neles, o comportamento é este:

- **Quebra automática de linha:** ao chegar à coluna 64, o texto continua na
  linha seguinte. Não há rolagem horizontal — nada fica escondido fora da
  tela, mas uma linha de 80 colunas ocupa duas linhas do console, e tabelas
  largas desalinham.
- Programas que posicionam o cursor por códigos de terminal VT52 ou ADM-3A
  (a BIOS entende os dois) têm a coluna limitada a 64: pedir a coluna 70
  coloca o cursor na última coluna. Telas desenhadas para 80 colunas podem
  ficar apertadas ou sobrepostas; quando o programa tiver opção de largura,
  ajuste-a para 64 colunas.
- Listagens e textos corridos funcionam sem ajuste: só quebram mais cedo.

Para interromper um programa travado, `Ctrl-C` volta ao prompt na maioria
dos casos. Se nem isso responder, desligue e ligue: o disco de sistema não
se perde, mas o arquivo que estava sendo gravado pode ficar incompleto.

## 8. Impressora e serial

- A **impressora Centronics** da PL48 é o dispositivo de lista do CP/M.
  `Ctrl-P` liga e desliga a cópia de tudo que aparece na tela para a
  impressora. Programas imprimem pelo dispositivo `LST:`.
- A **serial RS-232** da PL48 é o dispositivo auxiliar `AUX:`: serve para
  trocar arquivos com outro micro por cabo, com programas de transferência
  como o PIP em modo serial ou utilitários próprios.
- O teclado PS/2, quando ligado, funciona como o teclado do micro, no
  leiaute americano (US): as setas mandam os códigos VT52 de cursor e o
  bloco numérico digita números e sinais. Nem o teclado do micro nem o
  PS/2 têm repetição automática de tecla no CP/M: segurar a tecla digita
  uma vez só.

## 9. Voltando ao BASIC

Digite `BASIC` no prompt (programa próprio do MCS-CPM) ou desligue o micro,
volte o JP64 para a posição de 48 KiB e ligue de novo: a máquina acorda no
BASIC da ROM B, com os 48 KiB de sempre. Os arquivos-imagem continuam no
pendrive, intactos, esperando a próxima sessão de CP/M.

Programas e arquivos do CP/M não são visíveis pelo BASIC, e vice-versa: são
dois mundos que dividem o pendrive, cada um com seus arquivos.

## 10. Cuidados

- Jumper só com o micro desligado.
- Pendrive só sai com o prompt parado, sem programa gravando. Para trocar
  de pendrive, desligue ou volte ao BASIC e entre de novo: o sistema não
  relê o pendrive trocado no meio da sessão.
- Faça reserva do `CPM-B.IMG` de vez em quando, copiando o arquivo no
  computador ou com o comando `COPY`. É um arquivo comum: copiar é fácil.
- O disco de sistema `CPM-A.IMG` também merece uma cópia guardada. Se ele
  estragar, o micro volta ao BASIC e você repõe o arquivo a partir da
  reserva.

## 11. Solução de problemas

| Sintoma | Causa provável e conserto |
|---|---|
| Liga direto no BASIC, sem mensagem | JP64 na posição de 48 KiB: nesse modo não há tentativa. Desligue e passe para 64 KiB. |
| `MCS-CPM NAO CARREGADO` na partida | O motivo vem na linha seguinte e o código em `PEEK(241)`. Corrija — encaixe o pendrive, reponha o `CPM-A.IMG` na raiz — e tente de novo com `CALL 49783` no BASIC, sem desligar. |
| `CPM-A.IMG INVALIDO` | Imagem sem sistema instalado, tamanho errado ou arquivo estragado. Reponha o `CPM-A.IMG` da reserva. |
| `NO FILE` num `DIR` | Drive ou área de usuário errados, ou disco vazio. Confira a letra do prompt e o `USER`. |
| Programa diz que falta memória | Programa grande demais para a área livre. Feche o que der e rode a partir do drive de sistema. |
| Texto embaralhado na tela | Programa esperando outro terminal ou tela de 80 colunas. Veja se ele aceita VT52/ADM-3A e ajuste a largura para 64 colunas nas opções. |
| Impressora não imprime | Confira cabo, papel e se a impressora está "on-line"; teste com `Ctrl-P` e um `DIR`. |
| Arquivo gravado sumiu | Pendrive retirado durante a gravação, ou área de usuário trocada. Confira as áreas com `USER`. |

## 12. Onde conseguir programas

O CP/M tem uma biblioteca enorme de programas de época: editores, planilhas,
linguagens (BASIC, Pascal, C), jogos de texto e utilitários. As fontes
públicas clássicas são o acervo do Computer History Museum e os arquivos da
comunidade CP/M na internet. Baixe o programa `.COM`, coloque-o numa imagem
com a ferramenta `monta-imagem.py` do projeto, copie a imagem para o
pendrive e rode. Programas feitos para CP/M 2.2 genérico, sem depender de
hardware específico de outra máquina, funcionam no MCS-CPM.
