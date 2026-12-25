; MCS-CPM - BIOS do CP/M 2.2 para o CCE MC-1000 com PL48 modo 64 KiB
; Preparado por Marcelo Coelho Silva.
;
; Mapa: CCP $DC00, BDOS $E400, BIOS $F200, TPA $0100-$DBFF.
; Console 64x24 no RG6 (256x192, celula 4x8, glifo 4x6 da fonte do
; TXPRN/texto64 + 2 linhas de respiro). A rolagem move o mapa de bits
; na VRAM; nao ha sombra de texto de 1536 bytes (nao cabe em
; $F200-$FFFF junto com fonte, buffers e codigo - conta em
; docs/ARQUITETURA.md). Inverso e estado de desenho (ESC p/ESC q).
; Teclado: matriz do MC-1000 via AY-3-8910 (decodificacao aritmetica
; igual a da ROM) e PS/2 da PL48 (layout US, set 2). Disco: CH376S
; sobre CPM-A.IMG/CPM-B.IMG/CPM-C.IMG na raiz do pendrive FAT.
; Lista: Centronics da PL48 ($0C/$0D). Auxiliar: UART 16C550
; ($0E indice/$0F registrador), 9600 8N1.
; Interrupcao do 555 (RST $38, ~367 Hz): relogio e piscamento do
; cursor; o desenho do cursor acontece no poll do console, nunca na
; IRQ (a janela de VRAM pode estar aberta).
;
; Montagem: build/monta-sistema.py substitui @FONTE@ e @PS2TAB@ e
; monta com z88dk-z80asm. Sem hardware testado: ver RELATORIO.md.

        org     $F200

; ---- Portas ----------------------------------------------------------
CH_DADOS        equ     $08     ; CH376S dados
CH_CMD          equ     $09     ; CH376S comando/status
PORTA_BANCO     equ     $0A     ; banco flash + topo D7/D6
PORTA_PS2       equ     $0B     ; PS/2: le D0=DATA D1=CLK; 1 puxa p/ baixo
CENT_DADOS      equ     $0C     ; Centronics dados (escrita)
CENT_STATUS     equ     $0C     ; Centronics status (leitura)
CENT_CTRL       equ     $0D     ; Centronics controle (1 = nivel baixo)
UART_INDICE     equ     $0E     ; 16C550 indice do registrador
UART_REG        equ     $0F     ; 16C550 registrador selecionado
AY_SEL          equ     $20     ; AY-3-8910 selecao de registrador
AY_LE           equ     $40     ; AY leitura
AY_ESCREVE      equ     $60     ; AY escrita
PORTA_VIDEO     equ     $80     ; MC6847 + janela VRAM/RAM (bit 0)

VIDEO_RG6_RAM   equ     $9F     ; RG6 CSS=1, janela em RAM (repouso)
VIDEO_RG6_VRAM  equ     $9E     ; idem, janela em VRAM (escrever tela)

CCP_BASE        equ     $DC00
BDOS_BASE       equ     $E400
TAM_SISTEMA     equ     $2400   ; CCP+BDOS+BIOS ($DC00-$FFFF)
TAM_CCP_BDOS    equ     $1600   ; CCP+BDOS ($DC00-$F1FF)

; ---- Tabela de saltos padrao da BIOS CP/M ----------------------------
BIOS:
        jp      BOOT            ; boot frio
        jp      WBOOT           ; boot quente
        jp      CONST           ; estado do console
        jp      CONIN           ; le caractere do console
        jp      CONOUT          ; escreve caractere no console
        jp      LIST            ; impressora
        jp      PUNCH           ; auxiliar saida (RS-232)
        jp      READER          ; auxiliar entrada (RS-232)
        jp      HOME            ; trilha zero
        jp      SELDSK          ; seleciona drive
        jp      SETTRK          ; define trilha
        jp      SETSEC          ; define setor
        jp      SETDMA          ; define endereco DMA
        jp      READ            ; le setor
        jp      WRITE           ; escreve setor
        jp      LISTST          ; estado da impressora
        jp      SECTRAN         ; traducao de setor (identidade)

; ======================================================================
; Boot frio e quente
; ======================================================================
BOOT:
        di
        ld      sp,PILHA
        call    INSTALA_VETORES
        call    AY_INIT
        call    CON_INIT        ; RG6, limpa tela, cursor no canto
        call    CENT_INIT
        call    UART_INIT
        ld      hl,MSG_BANNER
        call    IMPRIME
        call    CH_INIT         ; CH376S host USB + monta pendrive
        jr      c,BOOT_SEM_DISCO
        xor     a               ; abre CPM-A.IMG
        call    ABRE_IMAGEM
        jr      c,BOOT_SEM_DISCO
        ld      a,0
        ld      (DRIVE_ABERTO),a
        ld      (DRIVE_ATUAL),a
        call    PAGINA_ZERO
        ld      c,0             ; drive A:, usuario 0
        ei
        jp      CCP_BASE        ; comando inicial (vazio) e prompt
BOOT_SEM_DISCO:
        ld      hl,MSG_SEM_DISCO
        call    IMPRIME
BOOT_TRAVA:
        halt
        jr      BOOT_TRAVA

WBOOT:
        di
        ld      sp,PILHA
        call    INSTALA_VETORES
        ; rele CCP+BDOS da area de sistema do CPM-A.IMG (offset 128)
        ld      a,(DRIVE_ABERTO)
        or      a
        jr      z,WBOOT_LE      ; A: ja aberto
        call    FECHA_IMAGEM
        xor     a
        call    ABRE_IMAGEM
        jr      c,BOOT_SEM_DISCO
        ld      a,0
        ld      (DRIVE_ABERTO),a
WBOOT_LE:
        ld      hl,128          ; offset do sistema no arquivo
        ld      de,0
        call    CH_LOCATE
        jr      c,BOOT_SEM_DISCO
        ld      hl,CCP_BASE
        ld      bc,TAM_CCP_BDOS
        call    CH_LE_BLOCO
        jr      c,BOOT_SEM_DISCO
        ld      a,$FF
        ld      (POS_VALIDA),a  ; posicao do arquivo mudou
        call    PAGINA_ZERO
        ld      a,(DRIVE_ATUAL)
        ld      c,a             ; drive atual, usuario 0
        ei
        jp      CCP_BASE+3      ; boot quente: limpa comando

INSTALA_VETORES:
        ld      a,$C3           ; JP
        ld      ($0038),a       ; RST $38: IRQ do 555
        ld      hl,TRATA_555
        ld      ($0039),hl
        ld      a,$C9           ; RET
        ld      ($0030),a       ; RST $30 livre (DDT usa RST 6/$30)
        ret

PAGINA_ZERO:
        ld      hl,PAGINA_TAB
        ld      de,$0000
        ld      bc,8
        ldir
        ld      a,(DRIVE_ATUAL)
        ld      ($0004),a       ; drive/usuario atual
        ret
PAGINA_TAB:
        defb    $C3
        defw    BIOS+3          ; JP WBOOT
        defb    0               ; IOBYTE
        defb    0               ; drive/usuario (preenchido acima)
        defb    $C3
        defw    BDOS_BASE+6     ; JP BDOS

TRATA_555:                      ; ~367 Hz; nao toca VRAM nem AY
        push    af
        push    hl
        ld      hl,(RELOGIO)
        inc     hl
        ld      (RELOGIO),hl
        ld      hl,PISCA_CONT
        inc     (hl)
        pop     hl
        pop     af
        ei
        reti

IMPRIME:                        ; HL = texto terminado em 0
        ld      a,(hl)
        or      a
        ret     z
        push    hl
        ld      c,a
        call    CONOUT
        pop     hl
        inc     hl
        jr      IMPRIME

MSG_BANNER:
        defb    "MCS-CPM 2.2 - MC-1000 com PL48",13,10,0
MSG_SEM_DISCO:
        defb    "SEM CPM-A.IMG.",13,10,0

; ======================================================================
; Console 64x24 no RG6
; ======================================================================
CON_INIT:
        ld      a,VIDEO_RG6_RAM
        out     (PORTA_VIDEO),a
        xor     a
        ld      (CON_COL),a
        ld      (CON_LIN),a
        ld      (CON_ESC),a
        ld      (CON_INV),a
        ld      (CON_QUEBRA),a
        ld      (CURSOR_VIS),a
        jp      CON_LIMPA_TELA

; Endereco VRAM da celula (CON_LIN,CON_COL): HL=$8000+lin*256+col/2
CELULA_ADDR:
        ld      a,(CON_LIN)
        ld      h,a             ; lin*256: H=lin, L=0 (base $8000)
        ld      a,h
        add     a,$80
        ld      h,a
        ld      a,(CON_COL)
        srl     a
        ld      l,a
        ret

; XOR do cursor na celula atual (8 linhas, nibble $F)
CURSOR_XOR:
        push    bc
        push    de
        push    hl
        call    CELULA_ADDR
        ld      a,(CON_COL)
        and     1
        ld      c,$F0           ; coluna par: nibble alto
        jr      z,CX_OK
        ld      c,$0F           ; coluna impar: nibble baixo
CX_OK:
        ld      a,VIDEO_RG6_VRAM
        out     (PORTA_VIDEO),a
        ld      de,32
        ld      b,8
CX_LACO:
        ld      a,(hl)
        xor     c
        ld      (hl),a
        add     hl,de
        djnz    CX_LACO
        ld      a,VIDEO_RG6_RAM
        out     (PORTA_VIDEO),a
        ld      a,(CURSOR_VIS)
        xor     1
        ld      (CURSOR_VIS),a
        pop     hl
        pop     de
        pop     bc
        ret

CURSOR_APAGA:
        ld      a,(CURSOR_VIS)
        or      a
        ret     z
        jp      CURSOR_XOR

; Desenha glifo A (32..126) na celula atual, respeitando CON_INV.
; Destroi AF,BC,DE,HL.
DESENHA:                        ; A = caractere 32..126
        sub     32
        ld      c,a             ; C = indice (paridade = bit 0)
        srl     a
        ld      l,a
        ld      h,0
        add     hl,hl
        ld      e,l
        ld      d,h
        add     hl,hl
        add     hl,de           ; 6*par
        ld      de,FONTE
        add     hl,de
        push    hl
        pop     ix              ; IX = fonte do par
        call    CELULA_ADDR     ; HL = VRAM da celula
        push    hl
        pop     iy              ; IY = destino
        ld      a,(CON_COL)
        and     1
        ld      b,$0F           ; coluna impar: nibble baixo
        jr      nz,DES_MASCARA
        ld      b,$F0           ; coluna par: nibble alto
DES_MASCARA:                    ; B = mascara, C = indice
        ld      a,VIDEO_RG6_VRAM
        out     (PORTA_VIDEO),a
        xor     a
        call    DES_POE         ; linha 0: so inverso
        ld      e,6
DES_LACO:
        ld      a,(ix+0)
        bit     0,c
        jr      z,DES_BAIXO
        rrca
        rrca
        rrca
        rrca
DES_BAIXO:
        and     $0F
        call    DES_POE
        inc     ix
        dec     e
        jr      nz,DES_LACO
        xor     a
        call    DES_POE         ; linha 7
        ld      a,VIDEO_RG6_RAM
        out     (PORTA_VIDEO),a
        ret

; Poe nibble A em (IY) com mascara B e inverso; IY += 32.
; Preserva BC,DE,IX.
DES_POE:
        push    bc
        push    de
        ld      c,a
        ld      a,(CON_INV)
        or      a
        ld      a,c
        jr      z,DES_SEM_INV
        xor     $0F
DES_SEM_INV:
        bit     7,b
        jr      z,DES_POE_OK
        rlca
        rlca
        rlca
        rlca
DES_POE_OK:
        ld      c,a
        ld      a,b
        cpl
        and     (iy+0)
        or      c
        ld      (iy+0),a
        ld      de,32
        add     iy,de
        pop     de
        pop     bc
        ret

; Rolagem: sobe 23 linhas de texto (5888 bytes) na VRAM, limpa a ultima
ROLA:
        push    bc
        push    de
        push    hl
        ld      a,VIDEO_RG6_VRAM
        out     (PORTA_VIDEO),a
        ld      hl,$8100        ; linha 1
        ld      de,$8000        ; linha 0
        ld      bc,5888
        ldir
        ld      hl,$9700        ; linha 23
        ld      de,$9701
        ld      bc,255
        ld      a,(CON_INV)
        or      a
        ld      a,0
        jr      z,ROLA_LIMPA
        ld      a,$FF
ROLA_LIMPA:
        ld      (hl),a
        ldir
        ld      a,VIDEO_RG6_RAM
        out     (PORTA_VIDEO),a
        pop     hl
        pop     de
        pop     bc
        ret

CON_NOVA_LINHA:                 ; desce linha, rolando se preciso
        ld      a,(CON_LIN)
        inc     a
        cp      24
        jr      c,CNL_OK
        call    ROLA
        ld      a,23
CNL_OK:
        ld      (CON_LIN),a
        ret

CON_LIMPA_TELA:
        push    bc
        push    de
        push    hl
        ld      a,VIDEO_RG6_VRAM
        out     (PORTA_VIDEO),a
        ld      hl,$8000
        ld      de,$8001
        ld      bc,6143
        ld      a,(CON_INV)
        or      a
        ld      a,0
        jr      z,CLT_OK
        ld      a,$FF
CLT_OK:
        ld      (hl),a
        ldir
        ld      a,VIDEO_RG6_RAM
        out     (PORTA_VIDEO),a
        pop     hl
        pop     de
        pop     bc
        ret

; Limpa da celula atual ate o fim da linha (inclusive)
CON_LIMPA_LINHA:
        push    bc
        push    de
        push    hl
        ld      a,(CON_COL)
        ld      c,a
CLL_LACO:
        ld      a,' '
        call    DESENHA         ; usa CON_COL; nao avanca
        ld      a,(CON_COL)
        inc     a
        ld      (CON_COL),a
        cp      64
        jr      c,CLL_LACO
        ld      a,c
        ld      (CON_COL),a
        pop     hl
        pop     de
        pop     bc
        ret

; Limpa da celula atual ate o fim da tela
CON_LIMPA_RESTO:
        push    bc
        ld      a,(CON_LIN)
        ld      b,a
CLR_LACO:
        call    CON_LIMPA_LINHA
        ld      a,(CON_LIN)
        cp      23
        jr      z,CLR_FIM
        inc     a
        ld      (CON_LIN),a
        xor     a
        ld      (CON_COL),a
        jr      CLR_LACO
CLR_FIM:
        ld      a,b
        ld      (CON_LIN),a
        pop     bc
        ret

CONOUT:                         ; C = caractere
        push    bc
        push    de
        push    hl
        call    CURSOR_APAGA
        ld      a,(CON_ESC)
        or      a
        jp      nz,CON_ESCAPE
        ld      a,c
        and     $7F
        cp      27
        jr      z,CON_ESC_INI
        cp      13              ; CR
        jr      z,CON_CR
        cp      10              ; LF
        jp      z,CON_LF
        cp      8               ; BS
        jp      z,CON_BS
        cp      9               ; TAB
        jp      z,CON_TAB
        cp      12              ; FF: limpa e home
        jp      z,CON_FF
        cp      26              ; ^Z (ADM-3A): limpa e home
        jp      z,CON_FF
        cp      11              ; ^K (ADM-3A): sobe
        jp      z,CON_SOBE
        cp      30              ; ^^ (ADM-3A): home
        jp      z,CON_HOME
        cp      32
        jp      c,CON_FIM       ; demais controles: ignora
        cp      127
        jp      z,CON_FIM       ; DEL nao imprime
        ; imprimivel: quebra pendente?
        ld      a,(CON_QUEBRA)
        or      a
        jr      z,CON_IMPRIME
        xor     a
        ld      (CON_QUEBRA),a
        ld      (CON_COL),a
        call    CON_NOVA_LINHA
CON_IMPRIME:
        ld      a,c
        and     $7F
        call    DESENHA
        ld      a,(CON_COL)
        inc     a
        cp      64
        jp      c,CON_COL_OK
        ld      a,63
        ld      (CON_COL),a
        ld      a,1
        ld      (CON_QUEBRA),a  ; quebra so no proximo imprimivel
        jp      CON_FIM
CON_COL_OK:
        ld      (CON_COL),a
        jp      CON_FIM
CON_ESC_INI:
        ld      a,1
        ld      (CON_ESC),a
        jp      CON_FIM
CON_CR:
        xor     a
        ld      (CON_COL),a
        ld      (CON_QUEBRA),a
        jp      CON_FIM
CON_LF:
        xor     a
        ld      (CON_QUEBRA),a
        call    CON_NOVA_LINHA
        jp      CON_FIM
CON_BS:
        xor     a
        ld      (CON_QUEBRA),a
        ld      a,(CON_COL)
        or      a
        jr      z,CON_FIM
        dec     a
        ld      (CON_COL),a
        jp      CON_FIM
CON_TAB:
        ld      a,(CON_QUEBRA)
        or      a
        jp      nz,CON_TAB_QUEBRA
        ld      a,(CON_COL)
        and     $F8
        add     a,8
        cp      64
        jp      c,CON_TAB_OK
CON_TAB_QUEBRA:
        xor     a
        ld      (CON_QUEBRA),a
        ld      (CON_COL),a
        call    CON_NOVA_LINHA
        jp      CON_FIM
CON_TAB_OK:
        ld      (CON_COL),a
        jp      CON_FIM
CON_FF:
        call    CON_LIMPA_TELA
CON_HOME:
        xor     a
        ld      (CON_COL),a
        ld      (CON_LIN),a
        ld      (CON_QUEBRA),a
        jp      CON_FIM
CON_SOBE:
        ld      a,(CON_LIN)
        or      a
        jr      z,CON_FIM
        dec     a
        ld      (CON_LIN),a
        jp      CON_FIM
CON_FIM:
        pop     hl
        pop     de
        pop     bc
        ret

; Maquina de escape: CON_ESC 1=ESC, 2=ESC Y (espera linha),
; 3=ESC Y linha (espera coluna), 4=ESC = (espera linha),
; 5=ESC = linha (espera coluna). VT52 + ADM-3A.
CON_ESCAPE:
        ld      b,a             ; B = estado
        ld      a,c
        and     $7F
        ld      c,a
        ld      a,b
        cp      2
        jp      z,ESC_LINHA_Y
        cp      3
        jp      z,ESC_COLUNA
        cp      4
        jp      z,ESC_LINHA_IG
        cp      5
        jp      z,ESC_COLUNA
        ; estado 1: comando
        xor     a
        ld      (CON_ESC),a
        ld      (CON_QUEBRA),a
        ld      a,c
        cp      'A'             ; VT52 sobe
        jp      z,CON_SOBE
        cp      'B'             ; VT52 desce
        jp      z,CON_LF
        cp      'C'             ; VT52 direita
        jr      z,ESC_DIREITA
        cp      'D'             ; VT52 esquerda
        jp      z,CON_BS
        cp      'H'             ; VT52 home
        jr      z,CON_HOME
        cp      'I'             ; VT52 LF reverso
        jr      z,CON_SOBE
        cp      'J'             ; VT52 limpa ate fim da tela
        jr      z,ESC_LIMPA_RESTO
        cp      'K'             ; VT52 limpa ate fim da linha
        jr      z,ESC_LIMPA_LINHA
        cp      'T'             ; ADM-3A limpa ate fim da linha
        jr      z,ESC_LIMPA_LINHA
        cp      'Y'             ; VT52 posiciona / ADM-3A limpa resto
        jr      z,ESC_Y
        cp      '='             ; ADM-3A posiciona
        jr      z,ESC_IGUAL
        cp      'p'             ; inverso ligado
        jr      z,ESC_INV_ON
        cp      'q'             ; inverso desligado
        jr      z,ESC_INV_OFF
        cp      'E'             ; limpa e home (variante comum)
        jr      z,CON_FF
        jp      CON_FIM         ; desconhecido: ignora
ESC_DIREITA:
        ld      a,(CON_COL)
        cp      63
        jp      nc,CON_FIM
        inc     a
        ld      (CON_COL),a
        jp      CON_FIM
ESC_LIMPA_RESTO:
        call    CON_LIMPA_RESTO
        jp      CON_FIM
ESC_LIMPA_LINHA:
        call    CON_LIMPA_LINHA
        jp      CON_FIM
ESC_Y:
        ld      a,2
        ld      (CON_ESC),a
        jp      CON_FIM
ESC_IGUAL:
        ld      a,4
        ld      (CON_ESC),a
        jp      CON_FIM
ESC_INV_ON:
        ld      a,1
        ld      (CON_INV),a
        jp      CON_FIM
ESC_INV_OFF:
        xor     a
        ld      (CON_INV),a
        jp      CON_FIM
ESC_LINHA_Y:
        ld      a,3
        jp      ESC_GUARDA_LINHA
ESC_LINHA_IG:
        ld      a,5
ESC_GUARDA_LINHA:
        ld      (CON_ESC),a
        ld      a,c
        sub     32
        cp      24
        jp      c,ESC_LIN_OK
        ld      a,23            ; limita a ultima linha
ESC_LIN_OK:
        ld      (CON_LIN),a
        jp      CON_FIM
ESC_COLUNA:
        xor     a
        ld      (CON_ESC),a
        ld      (CON_QUEBRA),a
        ld      a,c
        sub     32
        cp      64
        jp      c,ESC_COL_OK
        ld      a,63            ; limita a ultima coluna
ESC_COL_OK:
        ld      (CON_COL),a
        jp      CON_FIM

; ======================================================================
; Teclado: matriz AY + PS/2, fila de 16 bytes
; ======================================================================
AY_INIT:
        ld      a,7             ; mixer: IOA saida, IOB entrada,
        out     (AY_SEL),a      ; tons/ruido desligados
        ld      a,$7F
        out     (AY_ESCREVE),a
        ret                     ; variaveis nascem zeradas na imagem

FILA_POE:                       ; A = caractere (descarta se cheia)
        push    bc
        push    hl
        ld      c,a
        ld      a,(FILA_TAIL)
        ld      b,a
        inc     a
        and     7
        ld      hl,FILA_HEAD
        cp      (hl)
        jr      z,FILA_FIM
        ld      (FILA_TAIL),a
        ld      a,b
        call    FILA_ADDR       ; HL = &FILA[A]
        ld      (hl),c
FILA_FIM:
        pop     hl
        pop     bc
        ret

FILA_ADDR:                      ; A = indice -> HL = &FILA[indice]
        ld      hl,FILA
        add     a,l
        ld      l,a
        ret     nc
        inc     h
        ret

FILA_TEM:                       ; Z = vazia
        ld      a,(FILA_HEAD)
        ld      hl,FILA_TAIL
        cp      (hl)
        ret

FILA_PEGA:                      ; A = caractere (fila nao vazia)
        push    hl
        ld      a,(FILA_HEAD)
        push    bc
        call    FILA_ADDR
        ld      b,(hl)
        ld      hl,FILA_HEAD
        inc     (hl)
        ld      a,(hl)
        and     7
        ld      (hl),a
        ld      a,b
        pop     bc
        pop     hl
        ret

; Varredura da matriz: devolve A = codigo ou 0. Decodificacao
; aritmetica igual a da ROM (linha*1 + coluna ajustada, SHIFT soma,
; CTRL mascara, ENTER/espaco/DEL traduzidos).
MATRIZ_SCAN:
        push    bc
        push    de
        push    hl
        ld      b,$FE           ; mascara da linha (ativo baixo)
        ld      c,0             ; linha 0..7
MS_LINHA:
        di
        ld      a,14
        out     (AY_SEL),a
        ld      a,b
        out     (AY_ESCREVE),a
        ld      a,15
        out     (AY_SEL),a
        in      a,(AY_LE)
        ei
        ld      e,a             ; E = colunas+SHIFT+CTRL
        and     $3F
        cp      $3F
        jr      z,MS_PROXIMA    ; nenhuma tecla nesta linha
        ; acha a coluna (bit 0..5 em 0)
        ld      d,0
MS_COLUNA:
        rrca
        jr      nc,MS_ACHOU
        inc     d
        jr      MS_COLUNA
MS_ACHOU:                       ; D = coluna, C = linha, E = reg15
        bit     7,e             ; CTRL ativo baixo
        jr      z,MS_CTRL
        ld      a,d
        cp      4
        jr      nc,MS_BASE
        add     a,6
MS_BASE:
        add     a,2
        add     a,a
        add     a,a
        add     a,a             ; L = base*8
        ld      l,a
        bit     6,e             ; SHIFT ativo baixo
        jr      nz,MS_SEM_SHIFT
        ld      a,d
        cp      4
        ld      a,$F0
        jr      nc,MS_SHIFT_SOMA
        ld      a,$20
MS_SHIFT_SOMA:
        add     a,l
        ld      l,a
MS_SEM_SHIFT:
        ld      a,l
        add     a,c             ; + linha
        jr      MS_AJUSTA
MS_CTRL:
        ld      a,d
        cp      4
        jr      c,MS_CTRL_BASE
        add     a,2
MS_CTRL_BASE:
        add     a,a
        add     a,a
        add     a,a
        add     a,c
        jr      MS_FIM          ; controle: sem ajuste de ENTER etc.
MS_AJUSTA:                      ; ajustes do modo BASIC da ROM
        ld      l,a
        and     $FC
        cp      $2C
        ld      h,0
        jr      nz,MS_AJ2
        ld      h,$10
MS_AJ2:
        cp      $3C
        jr      nz,MS_AJ3
        ld      h,$F0
MS_AJ3:
        ld      a,l
        add     a,h
        cp      $5B
        jr      nz,MS_AJ4
        ld      a,13            ; ENTER
        jr      MS_FIM
MS_AJ4:
        cp      $5C
        jr      nz,MS_AJ5
        ld      a,32            ; espaco
        jr      MS_FIM
MS_AJ5:
        cp      $5D
        jr      nz,MS_FIM
        ld      a,127           ; DEL
MS_FIM:
        pop     hl
        pop     de
        pop     bc
        ret
MS_PROXIMA:
        ld      a,b
        rlca
        ld      b,a
        inc     c
        ld      a,c
        cp      8
        jp      c,MS_LINHA
        xor     a
        pop     hl
        pop     de
        pop     bc
        ret

; Poll completo: matriz (com debounce, sem auto-repeat) + PS/2.
; Poe caracteres na fila. Preserva BC,DE,HL.
TECLADO_POLL:
        push    bc
        push    de
        push    hl
        call    PS2_POLL
        call    MATRIZ_SCAN     ; A = codigo ou 0
        ld      b,a
        ld      a,(TECLA_ATUAL)
        cp      b
        jr      z,TP_MESMA
        ld      a,b
        ld      (TECLA_ATUAL),a
        xor     a
        ld      (TECLA_ESTAVEL),a
        jr      TP_FIM          ; mudou: espera estabilizar
TP_MESMA:
        ld      a,b
        or      a
        jr      z,TP_FIM        ; nenhuma tecla
        ld      a,(TECLA_ESTAVEL)
        or      a
        jr      nz,TP_FIM       ; ja entregue; sem auto-repeat
        ld      a,1
        ld      (TECLA_ESTAVEL),a
        ld      a,b
        call    FILA_POE
TP_FIM:
        pop     hl
        pop     de
        pop     bc
        ret

; Cursor piscando: chamado no poll do console
CURSOR_PISCA:
        ld      a,(PISCA_CONT)
        cp      92              ; ~0,25 s
        ret     c
        xor     a
        ld      (PISCA_CONT),a
        jp      CURSOR_XOR

CONST:
        push    bc
        push    de
        push    hl
        call    TECLADO_POLL
        call    CURSOR_PISCA
        call    FILA_TEM
        pop     hl
        pop     de
        pop     bc
        ld      a,0
        ret     z
        ld      a,$FF
        ret

CONIN:
        push    bc
        push    de
        push    hl
CONIN_LACO:
        call    TECLADO_POLL
        call    CURSOR_PISCA
        call    FILA_TEM
        jr      z,CONIN_LACO
        call    CURSOR_APAGA
        call    FILA_PEGA
        pop     hl
        pop     de
        pop     bc
        ret

; ---- PS/2 (porta $0B, set 2, layout US) ------------------------------
; Frame de 11 bits amostrado na descida do CLK. Poll nao bloqueia se
; nao houver frame comecando; frame em curso e recebido inteiro.
PS2_POLL:
        in      a,(PORTA_PS2)
        and     3
        cp      3
        ret     z               ; repouso: DATA=1, CLK=1
        call    PS2_RECEBE      ; A = scancode, carry = erro
        ret     c
        ; decodifica
        cp      $F0
        jp      z,PS2_BREAK
        cp      $E0
        jp      z,PS2_EXT
        ld      b,a
        ld      a,(PS2_FLAGS)
        bit     0,a             ; break pendente?
        jp      nz,PS2_SOLTOU
        bit     1,a             ; estendido?
        jp      nz,PS2_ESTENDIDO
        ld      a,b
        cp      $12             ; shift esquerdo
        jp      z,PS2_SHIFT_ON
        cp      $59             ; shift direito
        jp      z,PS2_SHIFT_ON
        cp      $14             ; ctrl
        jp      z,PS2_CTRL_ON
        cp      $58             ; caps lock
        jp      z,PS2_CAPS
        cp      $5A             ; enter
        jp      z,PS2_ENTER
        cp      $66             ; backspace -> DEL do CP/M
        jp      z,PS2_DEL
        cp      $76             ; esc
        jp      z,PS2_ESC
        cp      $0D             ; tab
        jp      z,PS2_TAB
        ld      c,b             ; C = scancode
        ; tabela unica; shift/caps derivados
        ld      hl,PS2_TAB_NORMAL
        ld      a,b
        sub     $0E
        cp      $50
        ret     nc              ; fora da tabela
        add     a,l
        ld      l,a
        jr      nc,PS2_TB_OK
        inc     h
PS2_TB_OK:
        ld      a,(hl)
        or      a
        ret     z
        ld      b,a             ; B = caractere normal
        ld      a,(PS2_FLAGS)
        and     $0C             ; shift ou caps
        jr      z,PS2_CTRL_TESTE
        ld      a,b
        cp      'a'
        jr      c,PS2_SIMBOLO
        cp      'z'+1
        jr      nc,PS2_SIMBOLO
        sub     32              ; letra -> maiuscula
        ld      b,a
        jr      PS2_CTRL_TESTE
PS2_SIMBOLO:
        ld      a,(PS2_FLAGS)
        bit     2,a             ; caps sozinho nao muda simbolo
        jr      z,PS2_CTRL_TESTE
        ld      hl,PS2_TAB_SHIFT ; pares (scancode, caractere), 0 fim
PS2_SIM_LACO:
        ld      a,(hl)
        or      a
        jr      z,PS2_CTRL_TESTE
        inc     hl
        cp      c               ; scancode?
        jr      z,PS2_SIM_ACHOU
        inc     hl
        jr      PS2_SIM_LACO
PS2_SIM_ACHOU:
        ld      b,(hl)
PS2_CTRL_TESTE:
        ld      a,(PS2_FLAGS)
        bit     4,a             ; ctrl?
        jr      z,PS2_POE
        ld      a,b
        and     $1F             ; ctrl+letra = 1..26
        ld      b,a
PS2_POE:
        ld      a,b
        jp      FILA_POE
PS2_BREAK:
        ld      c,1
        jr      PS2_FLAG_OR
PS2_EXT:
        ld      c,2
        jr      PS2_FLAG_OR
PS2_SHIFT_ON:
        ld      c,4
        jr      PS2_FLAG_OR
PS2_CTRL_ON:
        ld      c,16
PS2_FLAG_OR:
        ld      a,(PS2_FLAGS)
        or      c
        ld      (PS2_FLAGS),a
        ret
PS2_SOLTOU:                     ; B = scancode solto
        ld      a,(PS2_FLAGS)
        and     $FC             ; limpa break+ext
        ld      (PS2_FLAGS),a
        ld      a,b
        cp      $12
        jr      z,PS2_SHIFT_OFF
        cp      $59
        jr      z,PS2_SHIFT_OFF
        cp      $14
        ret     nz
        ld      c,$EF
        jr      PS2_FLAG_AND
PS2_SHIFT_OFF:
        ld      c,$FB
PS2_FLAG_AND:
        ld      a,(PS2_FLAGS)
        and     c
        ld      (PS2_FLAGS),a
        ret
PS2_CAPS:
        ld      a,(PS2_FLAGS)
        xor     8
        ld      (PS2_FLAGS),a
        ret
PS2_ENTER:
        ld      a,13
        jp      FILA_POE
PS2_DEL:
        ld      a,127
        jp      FILA_POE
PS2_ESC:
        ld      a,27
        jp      FILA_POE
PS2_TAB:
        ld      a,9
        jp      FILA_POE
PS2_ESTENDIDO:                  ; B = scancode estendido: setas VT52
        ld      a,(PS2_FLAGS)
        and     $FD
        ld      (PS2_FLAGS),a
        ld      a,b
        cp      $75
        ld      b,'A'           ; cima
        jr      z,PS2_SETA
        cp      $72
        ld      b,'B'           ; baixo
        jr      z,PS2_SETA
        cp      $74
        ld      b,'C'           ; direita
        jr      z,PS2_SETA
        cp      $6B
        ld      b,'D'           ; esquerda
        jr      z,PS2_SETA
        cp      $5A             ; enter do keypad
        jr      z,PS2_ENTER
        cp      $71             ; delete
        jr      z,PS2_DEL
        ret
PS2_SETA:
        ld      a,27
        call    FILA_POE
        ld      a,b
        jp      FILA_POE

; Recebe um frame: A = scancode, carry = erro/timeout.
; Start (0), 8 bits de dados LSB primeiro, paridade, stop (1).
; Destroi BC,DE,HL.
PS2_RECEBE:
        call    PS2_BIT         ; start
        ret     c
        or      a
        jr      nz,PS2R_ERRO    ; start tem de ser 0
        ld      d,0
        ld      e,8
PS2R_DADO:
        call    PS2_BIT
        ret     c
        ld      b,a
        ld      a,d
        srl     a
        bit     0,b
        jr      z,PS2R_ZERO
        or      $80
PS2R_ZERO:
        ld      d,a
        dec     e
        jr      nz,PS2R_DADO
        call    PS2_BIT         ; paridade (nao confere)
        ret     c
        call    PS2_BIT         ; stop
        ret     c
        ld      a,d
        or      a               ; carry = 0
        ret
PS2R_ERRO:
        scf
        ret

; Um bit: espera CLK descer, amostra DATA, espera CLK subir.
; A = bit (0/1), carry = timeout. Destroi HL.
PS2_BIT:
        ld      hl,4000
PS2B_ESPERA0:
        in      a,(PORTA_PS2)
        bit     1,a
        jr      z,PS2B_AMOSTRA
        dec     hl
        ld      a,h
        or      l
        jr      nz,PS2B_ESPERA0
        scf
        ret
PS2B_AMOSTRA:
        in      a,(PORTA_PS2)
        and     1
        push    af
        ld      hl,4000
PS2B_ESPERA1:
        in      a,(PORTA_PS2)
        bit     1,a
        jr      nz,PS2B_OK
        dec     hl
        ld      a,h
        or      l
        jr      nz,PS2B_ESPERA1
        pop     af
        scf
        ret
PS2B_OK:
        pop     af
        or      a
        ret

@PS2TAB@

; ======================================================================
; Lista (Centronics) e auxiliar (RS-232)
; ======================================================================
CENT_INIT:
        ld      hl,CENT_TAB
        ld      b,3
CENT_INIT_LACO:
        ld      a,(hl)
        out     (CENT_CTRL),a
        inc     hl
        djnz    CENT_INIT_LACO
        ret
CENT_TAB:
        defb    $08,$0C,$08     ; repouso, pulso /INIT, repouso

CENT_PRONTA:                    ; Z = pronta
        in      a,(CENT_STATUS)
        and     $B8             ; BUSY|PE|SELECT|/ERROR
        cp      $18             ; SELECT=1, /ERROR=1, resto 0
        ret

LISTST:
        call    CENT_PRONTA
        ld      a,0
        ret     nz
        ld      a,$FF
        ret

LIST:                           ; C = byte
        push    bc
        push    de
        push    hl
        ld      hl,0            ; timeout ~1,4 s
LIST_ESPERA:
        call    CENT_PRONTA
        jr      z,LIST_ENVIA
        in      a,(CENT_STATUS)
        bit     7,a             ; so BUSY? espera; erro: desiste
        jr      z,LIST_DESISTE
        dec     hl
        ld      a,h
        or      l
        jr      nz,LIST_ESPERA
LIST_DESISTE:
        pop     hl
        pop     de
        pop     bc
        ret
LIST_ENVIA:
        ld      a,c
        out     (CENT_DADOS),a
        ld      a,$09           ; /STROBE acionado
        out     (CENT_CTRL),a
        ld      a,$08           ; repouso
        out     (CENT_CTRL),a
        pop     hl
        pop     de
        pop     bc
        ret

UART_INIT:                      ; 9600 8N1, FIFO ligada
        ld      hl,UART_TAB
        ld      b,8
UART_INIT_LACO:
        ld      a,(hl)
        out     (UART_INDICE),a
        inc     hl
        ld      a,(hl)
        out     (UART_REG),a
        inc     hl
        djnz    UART_INIT_LACO
        ret
UART_TAB:                       ; LCR DLAB, DLL=12, DLM=0, LCR 8N1,
        defb    3,$83, 0,12, 1,0, 3,$03  ; FCR, MCR DTR+RTS, IER=0
        defb    2,$C7, 4,$03, 1,0, 5,0

UART_LSR:                       ; A = LSR
        ld      a,5
        out     (UART_INDICE),a
        in      a,(UART_REG)
        ret

PUNCH:                          ; C = byte
        push    bc
        push    hl
        ld      hl,0
PUNCH_ESPERA:
        call    UART_LSR
        bit     5,a             ; THRE
        jr      nz,PUNCH_ENVIA
        dec     hl
        ld      a,h
        or      l
        jr      nz,PUNCH_ESPERA
        pop     hl
        pop     bc
        ret                     ; timeout: descarta
PUNCH_ENVIA:
        xor     a
        out     (UART_INDICE),a
        ld      a,c
        out     (UART_REG),a
        pop     hl
        pop     bc
        ret

READER:                         ; A = byte (bloqueia ate chegar)
        push    hl
READER_ESPERA:
        call    UART_LSR
        bit     0,a             ; DR
        jr      nz,READER_LE
        jr      READER_ESPERA
READER_LE:
        xor     a
        out     (UART_INDICE),a
        in      a,(UART_REG)
        pop     hl
        ret

; ======================================================================
; Disco: CH376S sobre arquivo-imagem FAT
; ======================================================================
; Comandos CH376S
CH_CHECK_EXIST  equ     $06
CH_GET_SIZE     equ     $0C
CH_SET_MODE     equ     $15
CH_GET_STATUS   equ     $22
CH_RD_DATA      equ     $27
CH_WR_REQ       equ     $2D
CH_SET_NAME     equ     $2F
CH_DISK_CONNECT equ     $30
CH_DISK_MOUNT   equ     $31
CH_FILE_OPEN    equ     $32
CH_FILE_CLOSE   equ     $36
CH_BYTE_LOCATE  equ     $39
CH_BYTE_READ    equ     $3A
CH_BYTE_RD_GO   equ     $3B
CH_BYTE_WRITE   equ     $3C
CH_BYTE_WR_GO   equ     $3D

; Espera interrupcao do CH376S (status bit 7 = 0) e devolve o
; status em A. Carry = timeout. Destroi BC,HL.
CH_ESPERA:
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
        ld      a,CH_GET_STATUS
        out     (CH_CMD),a
        in      a,(CH_DADOS)
        or      a               ; carry = 0
        ret

CH_INIT:                        ; carry = sem pendrive/CH376S
        ld      a,CH_CHECK_EXIST
        out     (CH_CMD),a
        ld      a,$57
        out     (CH_DADOS),a
        in      a,(CH_DADOS)
        cp      $A8
        jr      nz,CH_INIT_ERRO
        ld      a,CH_SET_MODE
        out     (CH_CMD),a
        ld      a,6             ; host USB com SOF automatico
        out     (CH_DADOS),a
        in      a,(CH_DADOS)
        cp      $51
        jr      nz,CH_INIT_ERRO
        ld      b,50            ; tentativas de conexao/montagem
CH_INIT_TENTA:
        push    bc
        ld      a,CH_DISK_CONNECT
        out     (CH_CMD),a
        call    CH_ESPERA
        jr      c,CH_INIT_PROXIMA
        cp      $14
        jr      nz,CH_INIT_PROXIMA
        ld      a,CH_DISK_MOUNT
        out     (CH_CMD),a
        call    CH_ESPERA
        jr      c,CH_INIT_PROXIMA
        cp      $14
        jr      nz,CH_INIT_PROXIMA
        call    CH_DESCARTA     ; 36 bytes de identificacao
        pop     bc
        or      a
        ret
CH_INIT_PROXIMA:
        pop     bc
        ; pausa curta entre tentativas
        ld      hl,20000
CH_INIT_PAUSA:
        dec     hl
        ld      a,h
        or      l
        jr      nz,CH_INIT_PAUSA
        djnz    CH_INIT_TENTA
CH_INIT_ERRO:
        scf
        ret

CH_DESCARTA:                    ; le e descarta bloco RD_USB_DATA0
        ld      a,CH_RD_DATA
        out     (CH_CMD),a
        in      a,(CH_DADOS)
        ld      b,a
        or      a
        ret     z
CH_DESC_LACO:
        in      a,(CH_DADOS)
        djnz    CH_DESC_LACO
        ret

; Abre CPM-x.IMG (A = drive 0..2). Carry = erro.
ABRE_IMAGEM:
        push    bc
        push    de
        push    hl
        add     a,'A'
        ld      (NOME_IMAGEM+5),a
        ld      a,CH_SET_NAME
        out     (CH_CMD),a
        ld      hl,NOME_IMAGEM
ABRE_NOME:
        ld      a,(hl)
        out     (CH_DADOS),a
        inc     hl
        or      a
        jr      nz,ABRE_NOME
        ld      a,CH_FILE_OPEN
        out     (CH_CMD),a
        call    CH_ESPERA
        jr      c,ABRE_ERRO
        cp      $14
        jr      nz,ABRE_ERRO
        ld      a,$FF
        ld      (POS_VALIDA),a  ; posicao desconhecida
        pop     hl
        pop     de
        pop     bc
        or      a
        ret
ABRE_ERRO:
        pop     hl
        pop     de
        pop     bc
        scf
        ret
NOME_IMAGEM:
        defb    "/CPM-A.IMG",0

FECHA_IMAGEM:                   ; fecha atualizando tamanho
        ld      a,CH_FILE_CLOSE
        out     (CH_CMD),a
        ld      a,1
        out     (CH_DADOS),a
        call    CH_ESPERA
        ret

; Posiciona no offset DE:HL (32 bits). Carry = erro.
CH_LOCATE:
        push    bc
        ld      a,CH_BYTE_LOCATE
        out     (CH_CMD),a
        ld      a,l
        out     (CH_DADOS),a
        ld      a,h
        out     (CH_DADOS),a
        ld      a,e
        out     (CH_DADOS),a
        ld      a,d
        out     (CH_DADOS),a
        call    CH_ESPERA
        jr      c,CH_LOC_ERRO
        cp      $14
        jr      nz,CH_LOC_ERRO
        call    CH_DESCARTA     ; LBA devolvido
        pop     bc
        or      a
        ret
CH_LOC_ERRO:
        pop     bc
        scf
        ret

; Le BC bytes para HL (arquivo ja posicionado). Carry = erro.
CH_LE_BLOCO:
        push    de
        ld      a,CH_BYTE_READ
        out     (CH_CMD),a
        ld      a,c
        out     (CH_DADOS),a
        ld      a,b
        out     (CH_DADOS),a
        ld      de,0             ; recebidos
CH_LE_LACO:
        call    CH_ESPERA
        jr      c,CH_LE_ERRO
        cp      $14
        jr      z,CH_LE_FIM
        cp      $1D
        jr      nz,CH_LE_ERRO
        ld      a,CH_RD_DATA
        out     (CH_CMD),a
        in      a,(CH_DADOS)     ; comprimento do bloco
        ld      b,a
        or      a
        jr      z,CH_LE_GO
CH_LE_BYTE:
        in      a,(CH_DADOS)
        ld      (hl),a
        inc     hl
        inc     de
        djnz    CH_LE_BYTE
CH_LE_GO:
        ld      a,CH_BYTE_RD_GO
        out     (CH_CMD),a
        jr      CH_LE_LACO
CH_LE_FIM:
        pop     de
        or      a
        ret
CH_LE_ERRO:
        pop     de
        scf
        ret

; Escreve BC bytes de HL. Carry = erro.
CH_ESCREVE_BLOCO:
        push    de
        ld      a,CH_BYTE_WRITE
        out     (CH_CMD),a
        ld      a,c
        out     (CH_DADOS),a
        ld      a,b
        out     (CH_DADOS),a
CH_ESC_LACO:
        call    CH_ESPERA
        jr      c,CH_ESC_ERRO
        cp      $14
        jr      z,CH_ESC_FIM
        cp      $1E
        jr      nz,CH_ESC_ERRO
        ld      a,CH_WR_REQ
        out     (CH_CMD),a
        in      a,(CH_DADOS)     ; quantos o chip quer agora
        ld      b,a
        or      a
        jr      z,CH_ESC_GO
CH_ESC_BYTE:
        ld      a,(hl)
        out     (CH_DADOS),a
        inc     hl
        djnz    CH_ESC_BYTE
CH_ESC_GO:
        ld      a,CH_BYTE_WR_GO
        out     (CH_CMD),a
        jr      CH_ESC_LACO
CH_ESC_FIM:
        pop     de
        or      a
        ret
CH_ESC_ERRO:
        pop     de
        scf
        ret

HOME:
        ld      bc,0
        ; cai em SETTRK
SETTRK:
        ld      (TRILHA),bc
        ret
SETSEC:
        ld      (SETOR),bc
        ret
SETDMA:
        ld      (DMA),bc
        ret
SECTRAN:                        ; identidade: HL = BC
        ld      h,b
        ld      l,c
        ret

SELDSK:                         ; C = drive, E bit0: 0 = 1a selecao
        push    bc
        push    de
        ld      a,c
        cp      3
        jr      nc,SEL_SEM
        ld      (DRIVE_ATUAL),a
        ld      hl,DRIVE_ABERTO
        cp      (hl)
        jr      z,SEL_OK        ; ja aberto
        push    af
        call    FECHA_IMAGEM
        pop     af
        call    ABRE_IMAGEM
        jr      c,SEL_SEM_FECHA
        ld      a,(DRIVE_ATUAL)
        ld      (DRIVE_ABERTO),a
SEL_OK:
        ld      a,(DRIVE_ATUAL)
        add     a,a
        add     a,a
        add     a,a
        add     a,a             ; drive*16
        ld      hl,DPH_A
        add     a,l
        ld      l,a
        jr      nc,SEL_RET
        inc     h
SEL_RET:
        pop     de
        pop     bc
        ret
SEL_SEM_FECHA:
        ld      a,$FF
        ld      (DRIVE_ABERTO),a
SEL_SEM:
        ld      hl,0
        pop     de
        pop     bc
        ret

; Posicao do setor atual: DE:HL = (trilha*64+setor)*128
POSICAO_SETOR:
        ld      hl,(TRILHA)     ; 0..511
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl
        add     hl,hl           ; trilha*64 (ate 32704)
        ld      de,(SETOR)
        add     hl,de           ; + setor (ate 32767)
        ; *128: DE:HL = HL << 7
        ld      d,0
        ld      e,h
        ld      h,l
        ld      l,0             ; HL = valor<<8, E = alto
        srl     e
        rr      h
        rr      l               ; >>1 = <<7 no total
        ret

; Posiciona se preciso (cache de posicao sequencial)
POSICIONA:
        call    POSICAO_SETOR   ; DE:HL = desejada
        ld      (POS_DESEJADA),hl
        ld      (POS_DESEJADA+2),de
        ld      a,(POS_VALIDA)
        or      a
        jr      nz,POS_VAI      ; invalida: posiciona
        ld      hl,POS_ATUAL
        ld      de,POS_DESEJADA
        ld      b,4
POS_CMP:
        ld      a,(de)
        cp      (hl)
        jr      nz,POS_VAI
        inc     hl
        inc     de
        djnz    POS_CMP
        xor     a               ; ja esta la
        ret
POS_VAI:
        ld      hl,(POS_DESEJADA)
        ld      de,(POS_DESEJADA+2)
        call    CH_LOCATE
        jr      nc,POS_OK
        ld      a,1
        ret
POS_OK:
        ld      hl,(POS_DESEJADA)
        ld      (POS_ATUAL),hl
        ld      hl,(POS_DESEJADA+2)
        ld      (POS_ATUAL+2),hl
        xor     a
        ld      (POS_VALIDA),a
        ret

; Avanca POS_ATUAL de 128 apos ler/escrever um setor
POS_AVANCA:
        ld      hl,(POS_ATUAL)
        ld      bc,128
        add     hl,bc
        ld      (POS_ATUAL),hl
        ret     nc
        ld      hl,(POS_ATUAL+2)
        inc     hl
        ld      (POS_ATUAL+2),hl
        ret

READ:
        xor     a
        jr      LE_ESCREVE
WRITE:                          ; C = tipo (0 normal,1 dir,2 novo)
        ld      a,1
LE_ESCREVE:
        push    bc
        push    de
        push    hl
        push    af              ; flag: 0 le, 1 escreve
        call    POSICIONA       ; A = 0 ok, 1 erro
        ld      b,a
        pop     af
        ld      c,a
        ld      a,b
        or      a
        jr      nz,LE_ERRO
        ld      hl,(DMA)
        ld      a,c             ; flag antes de BC=128 apagar C
        or      a
        ld      bc,128
        jr      nz,LE_ESCREVE2
        call    CH_LE_BLOCO
        jr      LE_CONFERE
LE_ESCREVE2:
        call    CH_ESCREVE_BLOCO
LE_CONFERE:
        jr      c,LE_ERRO
        call    POS_AVANCA
        xor     a
        jr      LE_RET
LE_ERRO:
        ld      a,$FF
        ld      (POS_VALIDA),a
        ld      a,1
LE_RET:
        pop     hl
        pop     de
        pop     bc
        ret

; ---- Tabelas de disco -------------------------------------------------
; DPB unico: 4 MiB, 64 setores/trilha, 512 trilhas, 2 reservadas,
; blocos de 4 KiB, 1020 blocos, diretorio de 512 entradas.
; CKS=0: imagem e arquivo fixo, sem troca de disco; trocar o
; pendrive exige reiniciar (ver manual). CSV vira dummy de 1 byte.
DPB:
        defw    64              ; SPT
        defb    5               ; BSH (4 KiB)
        defb    31              ; BLM
        defb    1               ; EXM
        defw    1019            ; DSM
        defw    511             ; DRM
        defb    $FF,$00         ; AL0/AL1 (4 blocos de diretorio)
        defw    0               ; CKS
        defw    2               ; OFF

DPH_A:
        defw    0,0,0,0
        defw    DIRBUF
        defw    DPB
        defw    DPB             ; CSV dummy (CKS=0)
        defw    ALV_A
DPH_B:
        defw    0,0,0,0
        defw    DIRBUF
        defw    DPB
        defw    DPB             ; CSV dummy (CKS=0)
        defw    ALV_B
DPH_C:
        defw    0,0,0,0
        defw    DIRBUF
        defw    DPB
        defw    DPB             ; CSV dummy (CKS=0)
        defw    ALV_C

; ---- Fonte 4x6 (288 bytes, pares) ------------------------------------
FONTE:
@FONTE@

; ---- Variaveis e buffers ----------------------------------------------
DRIVE_ATUAL:    defb    0
DRIVE_ABERTO:   defb    $FF
TRILHA:         defw    0
SETOR:          defw    0
DMA:            defw    $0080
POS_ATUAL:      defs    4
POS_DESEJADA:   defs    4
POS_VALIDA:     defb    $FF
RELOGIO:        defw    0
PISCA_CONT:     defb    0
CON_COL:        defb    0
CON_LIN:        defb    0
CON_ESC:        defb    0
CON_INV:        defb    0
CON_QUEBRA:     defb    0
CURSOR_VIS:     defb    0
TECLA_ATUAL:    defb    0
TECLA_ESTAVEL:  defb    0
PS2_FLAGS:      defb    0       ; 0 break 1 ext 2 shift 3 caps 4 ctrl
FILA_HEAD:      defb    0
FILA_TAIL:      defb    0
FILA:           defs    8
DIRBUF:         defs    128
ALV_A:          defs    128
ALV_B:          defs    128
ALV_C:          defs    128
        defs    6
PILHA:
BIOS_FIM:
