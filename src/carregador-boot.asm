; MCS-CPM - carregador de boot para um banco da flash da PL48
; Preparado por Marcelo Coelho Silva.
;
; Especificacao e codigo-fonte para a rodada autorizada de remontagem da
; ROM B. Nenhuma ROM foi remontada para esta entrega.
;
; Especificacao de Marcelo (25/12/2026): com a PL48 em 64 KiB, a partida
; tenta buscar o MCS-CPM no pendrive mostrando mensagem ao usuario; sem
; pendrive ou sem o conteudo correto, carrega o BASIC normalmente. Ja no
; BASIC, CALL 49251 tenta carregar o MCS-CPM de novo.
;
; Fluxo completo:
;   PARTIDA (gancho de reset da ROM B, so com JP64 em 64 KiB) e
;   CALL_CPM (vetor proposto $C063 = CALL 49251 no BASIC) entram na
;   mesma rotina TENTA_CPM. No modo 48 KiB a partida nem tenta, e o
;   CALL responde com mensagem de erro limpo e volta ao BASIC.
;   TENTA_CPM mostra "BUSCANDO MCS-CPM NO PENDRIVE...", monta o
;   pendrive pelo CH376S com espera de ate 5 s, abre CPM-A.IMG na raiz,
;   valida tamanho (4 MiB exatos) e cabecalho da area de sistema
;   (assinatura "MCS-CPM", versao, endereco, tamanho e soma de
;   conferencia), copia o carregador residente para a faixa reservada
;   $B800-$BFFF, vira o topo para RAM de la (OUT $0A, banco OR $C0),
;   le o sistema para $DC00-$FFFF conferindo a soma e salta para o
;   boot frio da BIOS em $F200. CTRL-C cancela em qualquer etapa antes
;   da virada do topo; depois da virada o cancelamento e ignorado ate
;   o sucesso ou a volta. Teto total da tentativa: 20 s.
;   Qualquer falha mostra o motivo, desfaz a virada do topo se ela ja
;   tiver acontecido, restaura o modo de tela e devolve o comando ao
;   BASIC com o codigo do motivo em PEEK(241). Na partida, o BASIC
;   carrega normalmente em seguida; pelo CALL, programa e variaveis do
;   BASIC ficam preservados (a tentativa so usa $B800-$BFFF e a area de
;   trabalho da ROM B; arquivos abertos em PR#3/PR#4 sao invalidados,
;   feche-os antes do CALL).
;
; Codigos de motivo em PEEK(241): 0 entrou no CP/M (nao volta),
; 1 sem pendrive, 2 sem CPM-A.IMG na raiz, 3 imagem invalida,
; 4 erro de leitura, 5 cancelado com CTRL-C, 6 JP64 fora de 64 KiB.

        ORG     $C000           ; banco da flash, topo em ROM

CH376_DADOS     EQU     $08
CH376_CMD       EQU     $09
PORTA_BANCO     EQU     $0A
PORTA_STATUS    EQU     $0C
BIOS_BASE       EQU     $F200
CCP_BASE        EQU     $DC00
RAM_CARREGADOR  EQU     $B800   ; faixa reservada no modo 64 KiB (2 KiB):
                                ; o BASIC do modo 64 nasce com HIMEM
                                ; abaixo dela; programa e variaveis
                                ; nunca moram aqui
TAMANHO_IMAGEM  EQU     4194304 ; CPM-A.IMG tem 4 MiB exatos
ESPERA_MONTAGEM EQU     5       ; segundos aguardando o pendrive
TETO_TENTATIVA  EQU     20      ; segundos, teto total da tentativa

; --- Entradas ---------------------------------------------------------

PARTIDA:
        ; gancho chamado pelo reset da ROM B antes do banner do BASIC
        IN      A, (PORTA_STATUS)
        BIT     1, A            ; D1 = JP64 em 64 KiB?
        RET     Z               ; modo 48: BASIC de sempre, sem tentar
        LD      A, 1
        LD      (VEIO_DA_PARTIDA), A
        JR      TENTA_CPM

CALL_CPM:
        ; vetor proposto $C063 (CALL 49251 no BASIC), a confirmar livre
        ; na rodada da ROM B; se ocupado, vale o primeiro vetor livre
        ; apos a tabela $C000-$C060, com o decimal publicado no manual
        IN      A, (PORTA_STATUS)
        BIT     1, A
        JR      NZ, CALL_64
        LD      HL, MSG_MODO_48
        CALL    ROMB_PRINT      ; "MCS-CPM EXIGE JP64 EM 64KB."
        LD      A, 6
        LD      (PEEK_241), A
        RET                     ; volta ao BASIC, nada muda
CALL_64:
        XOR     A
        LD      (VEIO_DA_PARTIDA), A

; --- Tentativa ----------------------------------------------------------

TENTA_CPM:
        LD      HL, MSG_BUSCANDO
        CALL    ROMB_PRINT      ; "BUSCANDO MCS-CPM NO PENDRIVE..."
        LD      HL, MSG_CANCELA
        CALL    ROMB_PRINT      ; "[CTRL-C] CANCELA E VAI AO BASIC"
        CALL    CH376_MONTA     ; host USB + DISK_CONNECT + DISK_MOUNT,
                                ; repetindo ate ESPERA_MONTAGEM segundos;
                                ; CTRL-C no meio cancela (carry + A=5)
        JR      C, FALHA        ; A = codigo do motivo
        LD      HL, NOME_IMAGEM
        CALL    CH376_ABRE      ; FILE_OPEN "CPM-A.IMG" na raiz
        JR      C, FALHA        ; A = 2 (sem imagem) ou 4 (leitura)
        CALL    VALIDA_IMAGEM   ; tamanho 4 MiB exatos e cabecalho da
                                ; area de sistema: assinatura "MCS-CPM",
                                ; versao 1, carga em $DC00, tamanho e
                                ; soma16 do sistema; imagem atual, com
                                ; area de sistema zerada, reprova aqui
        JR      C, FALHA        ; A = 3 (invalida) ou 4 (leitura)
        LD      HL, MSG_CARREGANDO
        CALL    ROMB_PRINT      ; "CARREGANDO MCS-CPM" + um ponto por
                                ; KiB lido, desenhado pelo residente
        ; copia o carregador residente para a faixa reservada e executa
        ; de la: depois da virada do topo a flash sai da frente, entao
        ; leitura do sistema, conferencia da soma, volta em caso de
        ; falha e salto para a BIOS acontecem todos de RAM
        LD      HL, RESIDENTE
        LD      DE, RAM_CARREGADOR
        LD      BC, FIM_RESIDENTE-RESIDENTE
        LDIR
        JP      RAM_CARREGADOR

FALHA:
        ; A = codigo do motivo; topo ainda em flash neste caminho
        LD      (PEEK_241), A
        CALL    MOSTRA_MOTIVO   ; "MCS-CPM NAO CARREGADO:" + motivo
        LD      A, (VEIO_DA_PARTIDA)
        OR      A
        RET     Z               ; veio do CALL: volta ao BASIC com
                                ; programa e variaveis preservados
        LD      HL, MSG_BASIC
        CALL    ROMB_PRINT      ; "CARREGANDO O BASIC..."
        CALL    ESPERA_2S       ; tempo de ler o motivo
        RET                     ; partida segue e o BASIC carrega normal

; --- Carregador residente em RAM ($B800) --------------------------------
; Copiado para RAM_CARREGADOR e executado de la. Inclui as rotinas de
; leitura por bytes do CH376S reaproveitadas da ROM B na integracao.

RESIDENTE:
        LD      A, $C0          ; banco 0 + D7/D6: topo vira RAM
        OUT     (PORTA_BANCO), A
        LD      HL, CCP_BASE    ; sistema (apos o setor de cabecalho)
        LD      BC, $2400       ; tamanho declarado no cabecalho
        CALL    CH376_LE        ; BYTE_READ em blocos, ponto por KiB;
                                ; CTRL-C ignorado daqui em diante
        JR      C, RES_FALHA    ; A = 4
        CALL    CONFERE_SOMA    ; soma16 contra o cabecalho
        JR      C, RES_INVALIDA ; A = 3
        JP      BIOS_BASE       ; boot frio da BIOS: prompt A>
RES_INVALIDA:
        LD      A, 3
        JR      RES_VOLTA
RES_FALHA:
        LD      A, 4
RES_VOLTA:
        LD      (PEEK_241), A
        XOR     A               ; escrita normal de banco: topo volta
        OUT     (PORTA_BANCO), A ; a ser a flash da ROM B
        JP      FALHA_SEM_TOPO  ; mostra motivo e devolve ao BASIC
FIM_RESIDENTE:

; --- Mensagens (tela de texto de 32 colunas do BASIC) -------------------

MSG_BUSCANDO:   DB      "BUSCANDO MCS-CPM NO PENDRIVE...", 13, 0
MSG_CANCELA:    DB      "[CTRL-C] CANCELA E VAI AO BASIC", 13, 0
MSG_CARREGANDO: DB      "CARREGANDO MCS-CPM", 0
MSG_NAO_CARREG: DB      "MCS-CPM NAO CARREGADO:", 13, 0
MSG_SEM_PEN:    DB      "SEM PENDRIVE.", 13, 0
MSG_SEM_IMG:    DB      "SEM CPM-A.IMG NA RAIZ.", 13, 0
MSG_INVALIDA:   DB      "CPM-A.IMG INVALIDO.", 13, 0
MSG_LEITURA:    DB      "ERRO DE LEITURA DO PENDRIVE.", 13, 0
MSG_CANCELADO:  DB      "CANCELADO.", 13, 0
MSG_BASIC:      DB      "CARREGANDO O BASIC...", 13, 0
MSG_MODO_48:    DB      "MCS-CPM EXIGE JP64 EM 64KB.", 13, 0
NOME_IMAGEM:    DB      "CPM-A.IMG", 0

; --- Pontos de integracao com a ROM B (rodada autorizada) ---------------
; ROMB_PRINT: imprime string terminada em 0 na tela de texto.
; MOSTRA_MOTIVO: MSG_NAO_CARREG + linha do motivo pelo codigo em A.
; FALHA_SEM_TOPO: igual a FALHA, ja com o topo de volta em flash.
; ESPERA_2S, VALIDA_IMAGEM, CONFERE_SOMA: conforme a arquitetura.
; CH376_MONTA/ABRE/LE: reaproveitar as rotinas da ROM B, com os
; timeouts e a leitura de CTRL-C declarados acima.
; VEIO_DA_PARTIDA e PEEK_241: celulas na area de trabalho da ROM B;
; PEEK_241 e o endereco que o BASIC le como PEEK(241).

        END
