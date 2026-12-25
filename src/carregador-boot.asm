; MCS-CPM - carregador de boot para um banco da flash da PL48
; Preparado por Marcelo Coelho Silva.
;
; Especificacao de Marcelo (25/12/2026): com a PL48 em 64 KiB, a
; partida tenta buscar o MCS-CPM no pendrive mostrando mensagem ao
; usuario; sem pendrive ou sem o conteudo correto, carrega o BASIC
; normalmente. Ja no BASIC, CALL 49251 tenta carregar de novo.
;
; Este modulo e completo e montavel, mas vive num banco da flash da
; ROM B: a integracao (gancho de partida, vetor do CALL, faixa
; reservada $B800-$BFFF com HIMEM abaixo dela no modo 64 KiB) e da
; rodada autorizada da ROM B - nenhuma ROM foi remontada aqui.
; Pontos de integracao (EQU abaixo, a preencher nessa rodada):
;   ROMB_PRINT   imprime string terminada em 0 (HL) na tela de texto
;                de 32 colunas, avancando o cursor; preserva o que
;                puder (este modulo salva o que precisa).
;   ROMB_TECLA   devolve em A o codigo da tecla ou 0 se nenhuma
;                (sem bloquear); CTRL-C = 3.
;   PEEK_241     endereco da celula que o BASIC le como PEEK(241).
;   CURSOR_CEL   endereco da celula do cursor na VRAM de texto
;                ($015B na ROM original; confirmar na ROM B).
;   PORTA_STATUS/BIT_JP64  leitura do jumper JP64. ATENCAO: a
;                arquitetura declarou $0C D1, mas $0C e o status da
;                Centronics na PL48 de E/S - a frente de hardware/
;                ROM B precisa declarar onde o MODE64 e legivel
;                (ou confirmar o teste de RAM descrito em
;                docs/ARQUITETURA.md).
; Entradas neste banco: +0 PARTIDA (gancho de reset, so tenta com
; JP64 em 64 KiB), +3 CALL_CPM (alvo do vetor $C063 = CALL 49251,
; a confirmar livre na ROM B; se ocupado, primeiro vetor livre apos
; $C060 e o decimal do manual muda junto).
;
; Codigos de motivo em PEEK(241): 0 entrou no CP/M (nao volta),
; 1 sem pendrive, 2 sem CPM-A.IMG na raiz, 3 imagem invalida,
; 4 erro de leitura, 5 cancelado com CTRL-C, 6 JP64 fora de 64 KiB.

        org     $C000           ; banco da flash, topo em ROM

; ---- Integracao com a ROM B (preencher na rodada autorizada) -------
ifndef ROMB_PRINT
ROMB_PRINT      equ     $0000
endif
ifndef ROMB_TECLA
ROMB_TECLA      equ     $0000
endif
ifndef PEEK_241
PEEK_241        equ     $00F1   ; provisoria: celula livre a confirmar
endif
ifndef CURSOR_CEL
CURSOR_CEL      equ     $015B   ; CURSOR_POS da ROM original
endif
ifndef PORTA_STATUS
PORTA_STATUS    equ     $0C     ; ver atencao no cabecalho
endif
BIT_JP64        equ     1

CH_DADOS        equ     $08
CH_CMD          equ     $09
PORTA_BANCO     equ     $0A
PORTA_VIDEO     equ     $80
BIOS_BASE       equ     $F200
CCP_BASE        equ     $DC00
RAM_CARREGADOR  equ     $B800   ; faixa reservada no modo 64 KiB
TAMANHO_SISTEMA equ     $2400

; ---- Entradas ---------------------------------------------------------
        jp      PARTIDA
        jp      CALL_CPM

PARTIDA:
        in      a,(PORTA_STATUS)
        bit     BIT_JP64,a
        ret     z               ; modo 48: BASIC de sempre
        ld      a,1
        ld      (VEIO_DA_PARTIDA),a
        jr      TENTA_CPM

CALL_CPM:
        in      a,(PORTA_STATUS)
        bit     BIT_JP64,a
        jr      nz,CALL_64
        ld      hl,MSG_MODO_48
        call    ROMB_PRINT
        ld      a,6
        ld      (PEEK_241),a
        ret                     ; volta ao BASIC, nada muda
CALL_64:
        xor     a
        ld      (VEIO_DA_PARTIDA),a

TENTA_CPM:
        ld      hl,MSG_BUSCANDO
        call    ROMB_PRINT
        ld      hl,MSG_CANCELA
        call    ROMB_PRINT
        call    CH_MONTA        ; carry + A = motivo (1 ou 5)
        jp      c,FALHA
        call    CH_ABRE         ; carry + A = motivo (2 ou 4)
        jp      c,FALHA
        call    VALIDA_IMAGEM   ; carry + A = motivo (3 ou 4)
        jp      c,FALHA
        ld      hl,MSG_CARREGANDO
        call    ROMB_PRINT
        ; copia o residente para a faixa reservada e executa de la:
        ; depois da virada do topo a flash sai da frente
        ld      hl,RESIDENTE
        ld      de,RAM_CARREGADOR
        ld      bc,FIM_RESIDENTE-RESIDENTE
        ldir
        ld      hl,(SOMA_ESPERADA)
        push    hl              ; soma para o residente conferir
        ld      hl,FALHA_SEM_TOPO
        push    hl              ; retorno em caso de falha tardia
        jp      RAM_CARREGADOR

FALHA:                          ; A = motivo, topo ainda em flash
        ld      (PEEK_241),a
        call    MOSTRA_MOTIVO
        ld      a,(VEIO_DA_PARTIDA)
        or      a
        ret     z               ; veio do CALL: programa preservado
        ld      hl,MSG_BASIC
        call    ROMB_PRINT
        call    ESPERA_2S
        ret                     ; partida segue: BASIC carrega normal

FALHA_SEM_TOPO:                 ; residente ja desfez a virada;
        jr      FALHA           ; A = motivo (3 ou 4)

MOSTRA_MOTIVO:                  ; A = codigo 1..5
        push    af
        ld      hl,MSG_NAO_CARREG
        call    ROMB_PRINT
        pop     af
        dec     a
        add     a,a
        ld      hl,TAB_MOTIVOS
        add     a,l
        ld      l,a
        jr      nc,MM_OK
        inc     h
MM_OK:
        ld      a,(hl)
        inc     hl
        ld      h,(hl)
        ld      l,a
        jp      ROMB_PRINT
TAB_MOTIVOS:
        defw    MSG_SEM_PEN,MSG_SEM_IMG,MSG_INVALIDA
        defw    MSG_LEITURA,MSG_CANCELADO

ESPERA_2S:                      ; ~2 s a 3,58 MHz (laco de ~26 ciclos)
        ld      bc,0
        ld      de,4
ESPERA_LACO:
        dec     bc
        ld      a,b
        or      c
        jr      nz,ESPERA_LACO
        dec     de
        ld      a,d
        or      e
        jr      nz,ESPERA_LACO
        ret

; ---- CH376S -----------------------------------------------------------
CH_ESPERA:                      ; A = status; carry = timeout
        ld      bc,0
CH_ESP_LACO:
        in      a,(CH_CMD)
        bit     7,a
        jr      z,CH_ESP_OK
        dec     bc
        ld      a,b
        or      c
        jr      nz,CH_ESP_LACO
        scf
        ret
CH_ESP_OK:
        ld      a,$22           ; GET_STATUS
        out     (CH_CMD),a
        in      a,(CH_DADOS)
        or      a
        ret

; Monta o pendrive: presenca, modo host, conexao e montagem com
; repeticao por ate ~5 s; CTRL-C cancela. Carry + A = 1 ou 5.
CH_MONTA:
        ld      a,$06           ; CHECK_EXIST
        out     (CH_CMD),a
        ld      a,$57
        out     (CH_DADOS),a
        in      a,(CH_DADOS)
        cp      $A8
        jr      nz,CH_SEM_PEN
        ld      a,$15           ; SET_USB_MODE
        out     (CH_CMD),a
        ld      a,6             ; host USB com SOF
        out     (CH_DADOS),a
        in      a,(CH_DADOS)
        cp      $51
        jr      nz,CH_SEM_PEN
        ld      b,100           ; ~5 s de tentativas
CH_MONTA_LACO:
        push    bc
        call    ROMB_TECLA
        cp      3               ; CTRL-C
        jr      z,CH_CANCELADO_POP
        ld      a,$30           ; DISK_CONNECT
        out     (CH_CMD),a
        call    CH_ESPERA
        jr      c,CH_MONTA_PROXIMA
        cp      $14
        jr      nz,CH_MONTA_PROXIMA
        ld      a,$31           ; DISK_MOUNT
        out     (CH_CMD),a
        call    CH_ESPERA
        jr      c,CH_MONTA_PROXIMA
        cp      $14
        jr      nz,CH_MONTA_PROXIMA
        call    CH_DESCARTA     ; identificacao (36 bytes)
        pop     bc
        or      a
        ret
CH_MONTA_PROXIMA:
        pop     bc
        ld      hl,30000        ; pausa entre tentativas
CH_MONTA_PAUSA:
        dec     hl
        ld      a,h
        or      l
        jr      nz,CH_MONTA_PAUSA
        djnz    CH_MONTA_LACO
CH_SEM_PEN:
        ld      a,1
        scf
        ret
CH_CANCELADO_POP:
        pop     bc
        ld      a,5
        scf
        ret

CH_DESCARTA:
        ld      a,$27           ; RD_USB_DATA0
        out     (CH_CMD),a
        in      a,(CH_DADOS)
        ld      b,a
        or      a
        ret     z
CH_DESC_LACO:
        in      a,(CH_DADOS)
        djnz    CH_DESC_LACO
        ret

; Abre /CPM-A.IMG. Carry + A = 2 (sem imagem) ou 4 (leitura).
CH_ABRE:
        ld      a,$2F           ; SET_FILE_NAME
        out     (CH_CMD),a
        ld      hl,NOME_IMAGEM
CH_ABRE_NOME:
        ld      a,(hl)
        out     (CH_DADOS),a
        inc     hl
        or      a
        jr      nz,CH_ABRE_NOME
        ld      a,$32           ; FILE_OPEN
        out     (CH_CMD),a
        call    CH_ESPERA
        jr      c,CH_ABRE_LEITURA
        cp      $14
        ret     z
        cp      $42             ; nao achou
        jr      z,CH_ABRE_SEM
CH_ABRE_LEITURA:
        ld      a,4
        scf
        ret
CH_ABRE_SEM:
        ld      a,2
        scf
        ret
NOME_IMAGEM:
        defb    "/CPM-A.IMG",0

; Valida tamanho (4 MiB exatos) e cabecalho da area de sistema.
; Carry + A = 3 (invalida) ou 4 (leitura). Guarda a soma esperada.
VALIDA_IMAGEM:
        ld      a,$0C           ; GET_FILE_SIZE
        out     (CH_CMD),a
        ld      a,$68
        out     (CH_DADOS),a
        in      a,(CH_DADOS)    ; tamanho LE: 00 00 40 00
        or      a
        jr      nz,VALIDA_INVALIDA
        in      a,(CH_DADOS)
        or      a
        jr      nz,VALIDA_INVALIDA
        in      a,(CH_DADOS)
        cp      $40
        jr      nz,VALIDA_INVALIDA
        in      a,(CH_DADOS)
        or      a
        jr      nz,VALIDA_INVALIDA
        ; le o cabecalho (128 bytes) para a faixa reservada
        ld      hl,RAM_CARREGADOR
        ld      bc,128
        call    CH_LE
        jr      c,VALIDA_LEITURA
        ld      hl,RAM_CARREGADOR
        ld      de,ASSINATURA
        ld      b,8
VALIDA_ASS:
        ld      a,(de)
        cp      (hl)
        jr      nz,VALIDA_INVALIDA
        inc     hl
        inc     de
        djnz    VALIDA_ASS
        ld      a,(RAM_CARREGADOR+8)
        cp      1               ; versao do formato
        jr      nz,VALIDA_INVALIDA
        ld      hl,(RAM_CARREGADOR+9)
        ld      de,CCP_BASE
        or      a
        sbc     hl,de
        jr      nz,VALIDA_INVALIDA
        ld      hl,(RAM_CARREGADOR+11)
        ld      de,TAMANHO_SISTEMA
        or      a
        sbc     hl,de
        jr      nz,VALIDA_INVALIDA
        ld      hl,(RAM_CARREGADOR+13)
        ld      (SOMA_ESPERADA),hl
        or      a
        ret
VALIDA_INVALIDA:
        ld      a,3
        scf
        ret
VALIDA_LEITURA:
        ld      a,4
        scf
        ret
ASSINATURA:
        defb    "MCS-CPM",0
SOMA_ESPERADA:
        defw    0
VEIO_DA_PARTIDA:
        defb    0

; Le BC bytes para HL do arquivo aberto (posicao atual).
; Carry = erro. Usado so para o cabecalho; o residente tem a sua
; copia para o sistema inteiro.
CH_LE:
        ld      a,$3A           ; BYTE_READ
        out     (CH_CMD),a
        ld      a,c
        out     (CH_DADOS),a
        ld      a,b
        out     (CH_DADOS),a
CH_LE_LACO:
        call    CH_ESPERA
        ret     c
        cp      $14
        ret     z
        cp      $1D
        jr      nz,CH_LE_ERRO
        ld      a,$27           ; RD_USB_DATA0
        out     (CH_CMD),a
        in      a,(CH_DADOS)
        ld      b,a
        or      a
        jr      z,CH_LE_GO
CH_LE_BYTE:
        in      a,(CH_DADOS)
        ld      (hl),a
        inc     hl
        djnz    CH_LE_BYTE
CH_LE_GO:
        ld      a,$3B           ; BYTE_RD_GO
        out     (CH_CMD),a
        jr      CH_LE_LACO
CH_LE_ERRO:
        scf
        ret

; ---- Residente em RAM ($B800) -----------------------------------------
; Copiado para RAM_CARREGADOR e executado de la. Codigo independente
; de posicao (so saltos relativos e constantes): vira o topo para
; RAM, le o sistema (arquivo ja posicionado apos o cabecalho),
; confere a soma e salta para o boot frio da BIOS. Falha: desfaz a
; virada e retorna pelo endereco empilhado, com A = motivo.
; Pilha na entrada: [retorno][soma esperada].
RESIDENTE:                      ; pilha: [retorno][soma esperada]
        ld      a,$C0           ; banco 0 + D7/D6: topo vira RAM
        out     (PORTA_BANCO),a
        ld      hl,CCP_BASE
        ld      bc,TAMANHO_SISTEMA
        ld      a,$3A           ; BYTE_READ
        out     (CH_CMD),a
        ld      a,c
        out     (CH_DADOS),a
        ld      a,b
        out     (CH_DADOS),a
        ld      de,0            ; bytes lidos (ponto por KiB)
RES_LACO:
        ; espera interrupcao
        ld      bc,0
RES_ESPERA:
        in      a,(CH_CMD)
        bit     7,a
        jr      z,RES_STATUS
        dec     bc
        ld      a,b
        or      c
        jr      nz,RES_ESPERA
        jr      RES_FALHA_LEITURA
RES_STATUS:
        ld      a,$22           ; GET_STATUS
        out     (CH_CMD),a
        in      a,(CH_DADOS)
        cp      $14
        jr      z,RES_CONFERE
        cp      $1D
        jr      nz,RES_FALHA_LEITURA
        ld      a,$27           ; RD_USB_DATA0
        out     (CH_CMD),a
        in      a,(CH_DADOS)
        ld      b,a
        or      a
        jr      z,RES_GO
RES_BYTE:
        in      a,(CH_DADOS)
        ld      (hl),a
        inc     hl
        inc     de
        ld      a,e
        or      a
        jr      nz,RES_SEM_PONTO
        ld      a,d
        and     3
        call    z,RES_PONTO     ; um ponto por KiB lido
RES_SEM_PONTO:
        djnz    RES_BYTE
RES_GO:
        ld      a,$3B           ; BYTE_RD_GO
        out     (CH_CMD),a
        jr      RES_LACO
RES_CONFERE:
        pop     hl              ; retorno
        pop     de              ; soma esperada
        push    hl              ; retorno de volta
        push    de              ; esperada de volta
        ld      hl,CCP_BASE
        ld      bc,TAMANHO_SISTEMA
        ld      de,0            ; soma calculada
RES_SOMA:
        ld      a,(hl)
        add     a,e
        ld      e,a
        jr      nc,RES_SOMA_OK
        inc     d
RES_SOMA_OK:
        inc     hl
        dec     bc
        ld      a,b
        or      c
        jr      nz,RES_SOMA
        pop     bc              ; soma esperada
        ld      a,d
        cp      b
        jr      nz,RES_FALHA_SOMA
        ld      a,e
        cp      c
        jr      nz,RES_FALHA_SOMA
        pop     hl              ; descarta retorno
        jp      BIOS_BASE       ; boot frio: prompt A>
RES_FALHA_SOMA:
        ld      a,3
        jr      RES_VOLTA2
RES_FALHA_LEITURA:
        ld      a,4
        pop     hl              ; retorno
        pop     de              ; descarta soma
        push    hl
RES_VOLTA2:                     ; pilha: [retorno], A = motivo
        push    af
        xor     a               ; escrita normal: topo volta a flash
        out     (PORTA_BANCO),a
        pop     af
        pop     hl              ; retorno
        jp      (hl)
RES_PONTO:                      ; '.' na tela de texto, celula do cursor
        push    af
        push    bc
        push    hl
        ld      hl,(CURSOR_CEL)
        xor     a               ; janela em VRAM (texto $00)
        out     (PORTA_VIDEO),a
        ld      a,'.'
        ld      (hl),a
        inc     hl
        ld      (CURSOR_CEL),hl
        ld      a,1              ; janela em RAM (texto $01)
        out     (PORTA_VIDEO),a
        pop     hl
        pop     bc
        pop     af
        ret
FIM_RESIDENTE:

; ---- Mensagens (tela de texto de 32 colunas) ---------------------------
MSG_BUSCANDO:   defb    "BUSCANDO MCS-CPM NO PENDRIVE...",13,0
MSG_CANCELA:    defb    "[CTRL-C] CANCELA E VAI AO BASIC",13,0
MSG_CARREGANDO: defb    "CARREGANDO MCS-CPM",0
MSG_NAO_CARREG: defb    "MCS-CPM NAO CARREGADO:",13,0
MSG_SEM_PEN:    defb    "SEM PENDRIVE.",13,0
MSG_SEM_IMG:    defb    "SEM CPM-A.IMG NA RAIZ.",13,0
MSG_INVALIDA:   defb    "CPM-A.IMG INVALIDO.",13,0
MSG_LEITURA:    defb    "ERRO DE LEITURA DO PENDRIVE.",13,0
MSG_CANCELADO:  defb    "CANCELADO.",13,0
MSG_BASIC:      defb    "CARREGANDO O BASIC...",13,0
MSG_MODO_48:    defb    "MCS-CPM EXIGE JP64 EM 64KB.",13,0
