# Manual de instalação e uso do monta-imagem.py

Ferramenta do projeto MCS-CPM para criar e inspecionar os discos do
CP/M 2.2 do CCE MC-1000 com a expansão PL48.

Preparado por Marcelo Coelho Silva.

## O que é e para que serve

O CP/M não entende o sistema de arquivos do pendrive. Ele espera um
disco com trilhas, setores de 128 bytes e um diretório próprio, no
formato dele.

A saída adotada no MCS-CPM é guardar o disco do CP/M **dentro de um
arquivo comum** do pendrive. Esse arquivo chama-se **imagem de disco**:

- Para o pendrive e para o PC, `CPM-A.IMG` é só um arquivo de 4 MiB,
  como qualquer outro.
- Para o CP/M rodando no MC-1000, esse mesmo arquivo é o drive `A:`
  inteiro: trilhas, setores, diretório e arquivos.

É como uma caixa: por fora, um arquivo; por dentro, um disco CP/M
completo. O `monta-imagem.py` é a ferramenta que fabrica essa caixa,
coloca arquivos dentro dela, mostra o que há dentro, confere se ela
está íntegra e tira arquivos de volta — tudo no PC, antes ou depois
de a imagem ir para o pendrive.

Com ele você:

- cria os discos `CPM-A.IMG` (sistema) e `CPM-B.IMG` (trabalho), já
  com os arquivos que quiser dentro;
- acrescenta programas e textos baixados ou escritos no PC ao disco
  do CP/M, recriando a imagem com a lista nova de arquivos;
- resgata para o PC um arquivo criado no MC-1000 dentro da imagem;
- confere se uma imagem está estruturalmente sã antes de copiá-la
  para o pendrive.

## Instalação

### Requisitos

- **Python 3** instalado. Qualquer versão 3 recente serve; a
  ferramenta foi conferida com o Python 3.12.
- **Nenhuma biblioteca externa.** O programa usa só o que já vem com
  o Python. Não há nada para instalar além do próprio Python.
- Cerca de 4 MiB livres para cada imagem criada.

### Onde baixar

A ferramenta faz parte do projeto MCS-CPM e está nos dois lugares:

- GitHub: <https://github.com/softwaremhacker-commits/mcs-cpm-mc-1000>,
  na pasta `ferramentas/`, arquivo `monta-imagem.py`. Baixe o projeto
  inteiro pelo botão de download do repositório ou copie só esse
  arquivo.
- Dropbox: pasta `Doc/MC-1000/MCS-CPM/`, dentro do pacote
  `MCS-CPM.zip`, também em `ferramentas/monta-imagem.py`.

Guarde o arquivo numa pasta sua, por exemplo `MCS-CPM/ferramentas/`,
junto das imagens que você for montar. Não é preciso instalar em
lugar nenhum do sistema: a ferramenta roda da pasta onde estiver.

### Conferindo se funciona

Abra um terminal na pasta da ferramenta e peça a ajuda dela, sem
nenhum comando:

```
python3 monta-imagem.py
```

A saída esperada é o resumo de uso:

```
Monta e inspeciona imagens de disco CP/M do MCS-CPM.

Geometria: setores de 128 bytes, 64 setores/trilha, 512 trilhas,
2 trilhas reservadas, blocos de 4 KiB, diretorio de 512 entradas.
Imagem de 4 MiB, pronta para a raiz do pendrive da PL48.

Uso:
  monta-imagem.py cria CPM-A.IMG [arquivo ...]   cria imagem e adiciona arquivos
  monta-imagem.py adiciona CPM-A.IMG arquivo ... adiciona a imagem existente
  monta-imagem.py sistema CPM-A.IMG sistema.bin  grava sistema na area reservada
  monta-imagem.py cabecalho CPM-A.IMG            mostra e confere o cabecalho
  monta-imagem.py lista CPM-A.IMG                lista o diretorio
  monta-imagem.py verifica CPM-A.IMG             confere estrutura e arquivos
  monta-imagem.py extrai CPM-A.IMG NOME.EXT destino
```

Se essa tela aparecer, a ferramenta está pronta. Um teste completo,
criando uma imagem vazia e listando o conteúdo dela:

```
python3 monta-imagem.py cria TESTE.IMG
python3 monta-imagem.py lista TESTE.IMG
```

Saída esperada:

```
TESTE.IMG: 4194304 bytes, 1020 blocos de 4096
0 arquivos, 4/1020 blocos usados, 4064 KiB livres
```

Os 4 blocos usados numa imagem vazia são o diretório do disco. Depois
do teste, apague o `TESTE.IMG`.

### Windows, Linux e Android

- **Linux:** use `python3 monta-imagem.py ...` como nos exemplos
  deste manual. É o ambiente em que a ferramenta foi conferida.
- **Windows:** instale o Python 3 do site oficial
  (<https://www.python.org>) marcando a opção de adicionar o Python ao
  caminho do sistema. No Prompt de Comando ou no PowerShell, o
  comando costuma ser `python monta-imagem.py ...` ou
  `py monta-imagem.py ...`, no lugar de `python3`. O restante é
  idêntico, inclusive as mensagens. Este caminho segue o uso normal
  do Python no Windows, mas não foi conferido nesta entrega.
- **Android com Termux:** instale o Python pelo próprio Termux
  (`pkg install python`) e use `python monta-imagem.py ...`. Também
  não foi conferido nesta entrega; como a ferramenta só usa a
  biblioteca padrão, não há obstáculo conhecido.

Nos exemplos a seguir usa-se `python3`; troque pelo comando do seu
sistema, se for o caso.

## Uso, comando a comando

A ferramenta tem sete comandos: `cria`, `adiciona`, `sistema`,
`cabecalho`, `lista`, `verifica` e `extrai`. Todos trabalham sobre o arquivo-imagem indicado e nenhum
deles toca no pendrive diretamente — quem copia a imagem para o
pendrive é você, pelo gerenciador de arquivos do PC.

### cria — fabricar uma imagem nova, com arquivos dentro

Sintaxe:

```
python3 monta-imagem.py cria IMAGEM.IMG [arquivo ...]
```

Cria a imagem do zero, com 4 MiB, e coloca dentro dela cada arquivo
listado, na ordem dada. Exemplo completo, montando um disco A: com um
texto, um programa e um manual:

```
python3 monta-imagem.py cria CPM-A.IMG OLA.TXT PROGRAMA.COM manual-de-uso-longo.md
```

Saída:

```
adicionado OLA.TXT (61 bytes)
adicionado PROGRAMA.COM (5120 bytes)
adicionado MANUAL-D.MD (9632 bytes)
CPM-A.IMG: 4194304 bytes, 1020 blocos de 4096
```

Repare no terceiro arquivo: `manual-de-uso-longo.md` entrou como
`MANUAL-D.MD`, porque o CP/M usa nomes de até 8 letras e extensão de
até 3, sempre em maiúsculas. A conversão é automática; as regras
estão na seção de limites.

Sem nenhum arquivo listado, o `cria` faz uma imagem vazia, pronta
para ser o disco de trabalho:

```
python3 monta-imagem.py cria CPM-B.IMG
```

```
CPM-B.IMG: 4194304 bytes, 1020 blocos de 4096
```

**Atenção:** se já existir um arquivo com o nome da imagem, o `cria`
escreve por cima dele, sem perguntar. É assim que se atualiza um
disco — recriando a imagem com a lista nova de arquivos —, mas
significa também que uma imagem com trabalho dentro deve ser
guardada antes, se o conteúdo importar.

### lista — ver o que há dentro da imagem

Sintaxe:

```
python3 monta-imagem.py lista IMAGEM.IMG
```

Mostra o diretório do disco: usuário, nome e tamanho de cada
arquivo, e o espaço livre. É o equivalente ao `DIR` do CP/M, rodando
no PC. Exemplo, sobre a imagem criada acima:

```
python3 monta-imagem.py lista CPM-A.IMG
```

```
usuario  0  MANUAL-D.MD       9728 bytes
usuario  0  OLA.TXT            128 bytes
usuario  0  PROGRAMA.COM      5120 bytes
3 arquivos, 10/1020 blocos usados, 4040 KiB livres
```

Os tamanhos aparecem arredondados para cima em registros de 128
bytes, que é como o CP/M conta: o `OLA.TXT` de 61 bytes ocupa um
registro inteiro e aparece como 128 bytes. O usuário é sempre 0 nos
arquivos colocados pela ferramenta; arquivos criados no MC-1000 em
outro usuário aparecem com o número deles.

### verifica — conferir a estrutura da imagem

Sintaxe:

```
python3 monta-imagem.py verifica IMAGEM.IMG
```

Confere se a imagem tem o tamanho exato de 4 MiB, se toda entrada de
diretório aponta para blocos válidos do disco e se nenhum bloco
pertence a dois arquivos ao mesmo tempo. Exemplo:

```
python3 monta-imagem.py verifica CPM-A.IMG
```

```
CPM-A.IMG: estrutura OK, 6 blocos de dados conferidos
```

Use o `verifica` depois de montar uma imagem e antes de copiá-la
para o pendrive, e também numa imagem que voltou do MC-1000, para
confirmar que ela chegou inteira. Se algo estiver errado, o comando
para com uma mensagem dizendo o problema, como mostrado na seção de
erros.

### extrai — tirar um arquivo da imagem para o PC

Sintaxe:

```
python3 monta-imagem.py extrai IMAGEM.IMG NOME.EXT destino
```

Copia o arquivo `NOME.EXT` de dentro da imagem para o arquivo
`destino` no PC. O nome é o que aparece no `lista`, em maiúsculas e
formato 8.3. Exemplo:

```
python3 monta-imagem.py extrai CPM-A.IMG OLA.TXT ola-extraido.txt
```

```
OLA.TXT -> ola-extraido.txt (128 bytes)
```

O arquivo extraído sai com o tamanho arredondado ao registro de 128
bytes, com o resto preenchido — é o comportamento normal do CP/M,
que não guarda o tamanho exato em bytes. Num texto, o enchimento
aparece como caracteres estranhos depois do fim; basta apagar esse
restinho no editor. Num programa `.COM`, o enchimento não atrapalha.

## Fluxo completo de trabalho

### Montar ou atualizar os discos e levar ao pendrive

1. Junte numa pasta do PC os arquivos que vão para cada disco:
   utilitários e textos do sistema para o A:, programas e dados de
   trabalho para o B:.
2. Crie as imagens com o `cria`, listando os arquivos de cada uma:

   ```
   python3 monta-imagem.py cria CPM-A.IMG LEIA-ME.TXT MANUAL.TXT STAT.COM PIP.COM
   python3 monta-imagem.py cria CPM-B.IMG
   ```

3. Confira as duas:

   ```
   python3 monta-imagem.py verifica CPM-A.IMG
   python3 monta-imagem.py verifica CPM-B.IMG
   python3 monta-imagem.py lista CPM-A.IMG
   ```

4. Copie `CPM-A.IMG` e `CPM-B.IMG` para a **raiz** do pendrive da
   PL48, pelo gerenciador de arquivos do PC. Os nomes têm de ser
   exatamente esses, porque é por eles que o carregador e a BIOS
   encontram os discos: `CPM-A.IMG` é o drive `A:`, `CPM-B.IMG` é o
   `B:` e um eventual `CPM-C.IMG` é o `C:`.
5. Ejete o pendrive pelo sistema do PC antes de retirar, para a
   cópia terminar de gravar.

Para acrescentar um arquivo a um disco que já existe, use o
`adiciona`, que entra no diretório e nos blocos livres sem tocar no
restante da imagem:

```
python3 monta-imagem.py adiciona CPM-A.IMG PROGRAMA.COM
```

Se um arquivo de mesmo nome já existir dentro da imagem, ele é
substituído. Guarde antes uma cópia da imagem, se ela tiver trabalho
feito no MC-1000 que não esteja em outro lugar.

### sistema e cabecalho — a área reservada de boot

O disco de sistema `CPM-A.IMG` guarda, nas 2 trilhas reservadas, o
cabeçalho `MCS-CPM` e o sistema (CCP + BDOS + BIOS) que o
carregador de boot lê ao ligar. Quem grava é o comando `sistema`:

```
python3 monta-imagem.py sistema CPM-A.IMG sistema.bin
python3 monta-imagem.py cabecalho CPM-A.IMG
```

O `sistema` grava o cabeçalho (assinatura, versão, endereço de
carga `$DC00`, tamanho e soma de conferência) e o binário logo
depois, zerando o resto da área reservada. O `cabecalho` mostra
esses dados e confere a soma; o `verifica` também confere o
cabeçalho quando a assinatura está presente. O `sistema.bin` é
produzido pela montagem do projeto (`build/monta-sistema.py`); a
imagem `CPM-A.IMG` entregue já vem com o sistema gravado.

### Trazer de volta um arquivo criado no MC-1000

1. Com o MC-1000 desligado ou o CP/M encerrado, retire o pendrive e
   coloque-o no PC.
2. Copie a imagem desejada do pendrive para uma pasta do PC. Trabalhe
   sobre a cópia, nunca direto no pendrive, para não arriscar a
   imagem original.
3. Liste o conteúdo e extraia o que quiser:

   ```
   python3 monta-imagem.py lista CPM-B.IMG
   python3 monta-imagem.py extrai CPM-B.IMG MEUPROG.BAS meuprog.bas
   ```

4. Se for devolver a imagem ao pendrive depois de mexer nela, passe
   o `verifica` antes de copiar.

## Regras e limites

- **Tamanho e capacidade.** Toda imagem tem exatamente 4.194.304
  bytes (4 MiB): setores de 128 bytes, 64 por trilha, 512 trilhas.
  Desses, 16 KiB no início são a área reservada do sistema e 16 KiB
  são o diretório, restando **4.064 KiB úteis** para arquivos, em
  blocos de 4 KiB. O diretório comporta 512 entradas; arquivos
  grandes usam uma entrada a cada 16 KiB, então o limite prático de
  arquivos é menor para arquivos grandes.
- **Nomes 8.3, maiúsculos.** Dentro da imagem, todo arquivo tem nome
  de até 8 caracteres e extensão de até 3, em maiúsculas, como manda
  o CP/M. A ferramenta converte sozinha: corta o nome em 8, a
  extensão em 3, sobe para maiúsculas e descarta caracteres fora de
  letras, números, hífen e sublinhado. Dois arquivos do PC que
  convertam para o mesmo nome 8.3 vão colidir dentro da imagem —
  renomeie antes de montar.
- **Área de sistema reservada.** As 2 primeiras trilhas da imagem
  guardam o cabeçalho e o sistema (CCP + BDOS + BIOS). Uma imagem
  recém-criada pelo `cria` nasce com essa área zerada; o comando
  `sistema` grava o sistema nela. A `CPM-A.IMG` entregue já vem com
  o sistema gravado e conferido pelo `cabecalho`.
- **O que a ferramenta não faz:**
  - não formata nem apaga o pendrive — ela só cria e lê arquivos
    `.IMG` no PC;
  - não apaga um arquivo individual dentro de uma imagem existente
    (apagar é pelo `ERA` do CP/M; substituir é pelo `adiciona`);
  - não converte arquivos de outros formatos de disco CP/M — a
    geometria é a do MCS-CPM, declarada acima.
- **Sobrescrita sem aviso.** O `cria` escreve por cima de uma imagem
  existente com o mesmo nome, e o `extrai` escreve por cima do
  arquivo de destino. Confira os nomes antes de confirmar o comando.

## Mensagens de erro e o que fazer

- **`NOME.EXT nao encontrado`** — o `extrai` não achou esse arquivo
  na imagem. Rode o `lista` e confira o nome exato, em maiúsculas e
  formato 8.3: é o nome de dentro da imagem, não o nome original do
  PC.
- **`sem espaco para arquivo`** — os arquivos listados no `cria`
  somam mais que os 4.064 KiB úteis da imagem. Tire arquivos da
  lista ou divida entre o disco A: e o B:.
- **`AssertionError: tamanho N != 4194304`** — o `verifica` recebeu
  um arquivo que não é uma imagem do MCS-CPM, ou uma imagem cortada
  numa cópia incompleta. Recopie a imagem da origem e verifique de
  novo; se o tamanho estiver errado na origem, recrie a imagem.
- **`FileNotFoundError`** — o arquivo indicado não existe na pasta
  atual. Confira o nome e o caminho, ou entre na pasta onde a imagem
  e os arquivos estão antes de rodar o comando.
- **A tela de ajuda aparece em vez do comando** — o comando foi
  digitado errado ou faltou. Os comandos são `cria`, `adiciona`, `sistema`,
  `cabecalho`, `lista`, `verifica` e `extrai`, em minúsculas, logo depois do nome da
  ferramenta.

## Perguntas frequentes

**Preciso formatar o pendrive num formato especial?**
Não. O pendrive continua no formato comum dele, legível no PC. Os
discos do CP/M são os arquivos `CPM-A.IMG` e `CPM-B.IMG` na raiz.

**Posso ter mais discos além do A: e do B:?**
Sim: um `CPM-C.IMG` na raiz do pendrive é o drive `C:`. Crie-o com o
mesmo `cria`, com os arquivos que quiser.

**Como coloco um programa novo no disco de sistema?**
Use o `adiciona` sobre o `CPM-A.IMG`, verifique e copie a imagem por
cima da que está no pendrive. Guarde antes uma cópia da imagem
antiga.

**O arquivo extraído veio maior que o original. Está errado?**
Não. O CP/M conta tamanho em registros de 128 bytes, então a
extração sai arredondada para cima, com enchimento no fim. Em texto,
apague o restinho; em programa, ele não atrapalha.

**A imagem criada já dá boot no MC-1000?**
A `CPM-A.IMG` entregue, sim: ela já traz cabeçalho e sistema
gravados. Uma imagem nova do `cria` nasce com a área de sistema
zerada e só dá boot depois do comando `sistema`. O boot em si
depende da ROM B com o carregador e da PL48 em 64 KiB.

**Posso usar a ferramenta sem o MC-1000 e sem a PL48?**
Pode. Ela roda só no PC e serve para preparar e inspecionar as
imagens a qualquer momento; o MC-1000 só entra na hora de usar os
discos no pendrive.

**E se eu apagar um arquivo dentro do CP/M, ele some da imagem?**
Some do diretório do disco, como num disco de verdade: o `lista` no
PC deixa de mostrá-lo e o espaço volta a ficar livre para o CP/M
reusar.
