; MCS-CPM - BIOS do CP/M 2.2 para o CCE MC-1000 com PL48 modo 64 KiB
; Preparado por Marcelo Coelho Silva.
;
; Codigo-fonte inicial. Os pontos de integracao com a ROM B (rotinas de
; teclado, CH376S) estao marcados com EQU a preencher
; na rodada autorizada de remontagem da ROM. Nenhuma ROM foi remontada
; para esta entrega e nao ha teste em hardware declarado.
;
; Mapa: CCP $DC00, BDOS $E400, BIOS $F200, TPA $0100-$DBFF.

        ORG     $F200

; ---- Portas da PL48 -------------------------------------------------
CH376_DADOS     EQU     $08     ; CH376S dados
CH376_CMD       EQU     $09     ; CH376S comando/status
PORTA_BANCO     EQU     $0A     ; banco da flash + bit de topo D7/D6
PORTA_STATUS    EQU     $0C     ; status (D1 = JP64)
PORTA_VIDEO     EQU     $80     ; modo de video; bit 0 = janela VRAM/RAM

; ---- Comandos do CH376S (conferir no datasheet na integracao) -------
CMD_SET_USB_MODE EQU    $15
CMD_DISK_CONNECT EQU    $30
CMD_DISK_MOUNT  EQU     $31
CMD_FILE_OPEN   EQU     $32
CMD_FILE_CLOSE  EQU     $36
CMD_BYTE_LOCATE EQU     $39
CMD_BYTE_READ   EQU     $3A
CMD_BYTE_RD_GO  EQU     $3B
CMD_BYTE_WRITE  EQU     $3C
CMD_BYTE_WR_GO  EQU     $3D
CMD_GET_STATUS  EQU     $22

; ---- Pontos de integracao com a ROM B (preencher na rodada da ROM) --
ROM_TEXTO_INIT  EQU     $0000   ; inicializa video RG6 (console 64x24)
ROM_TEXTO_PUT   EQU     $0000   ; A = caractere, escreve no console
ROM_TECLA       EQU     $0000   ; devolve tecla em A, Z se nenhuma
ROM_CENTRONICS  EQU     $0000   ; A = byte para a impressora
ROM_SERIAL_TX   EQU     $0000   ; A = byte para a RS-232
ROM_SERIAL_RX   EQU     $0000   ; devolve byte da RS-232 em A

CCP_BASE        EQU     $DC00
BDOS_BASE       EQU     $E400

; ---- Console 64 x 24 (formato oficial, decisao de 25/12/2026) -------
CON_COLUNAS     EQU     64      ; colunas; quebra automatica, sem
                                ; rolagem horizontal
CON_LINHAS      EQU     24      ; linhas
CON_CELULA_L    EQU     4       ; pixels por celula no RG6 (256/64)
CON_CELULA_A    EQU     8       ; pixels por linha (192/24)
CON_BUFFER_TAM  EQU     64*24   ; sombra de texto: 1536 bytes na
                                ; regiao da BIOS, sem mudar o mapa

; ---- Tabela de saltos padrao da BIOS CP/M ---------------------------
BIOS:
        JP      BOOT            ; boot frio
        JP      WBOOT           ; boot quente
        JP      CONST           ; estado do console
        JP      CONIN           ; le caractere do console
        JP      CONOUT          ; escreve caractere no console
        JP      LIST            ; impressora
        JP      PUNCH           ; auxiliar saida (RS-232)
        JP      READER          ; auxiliar entrada (RS-232)
        JP      HOME            ; trilha zero
        JP      SELDSK          ; seleciona drive
        JP      SETTRK          ; define trilha
        JP      SETSEC          ; define setor
        JP      SETDMA          ; define endereco DMA
        JP      READ            ; le setor
        JP      WRITE           ; escreve setor
        JP      LISTST          ; estado da impressora
        JP      SECTRAN         ; traducao de setor (identidade)

; ---- Boot ------------------------------------------------------------
BOOT:
        LD      SP, PILHA
        CALL    INSTALA_RST38   ; doma a interrupcao do 555
        CALL    ROM_TEXTO_INIT
        CALL    CH376_INIT
        LD      A, 0            ; drive A: CPM-A.IMG
        CALL    ABRE_IMAGEM
        JR      ENTRA_CCP

WBOOT:
        LD      SP, PILHA
        CALL    RELE_SISTEMA    ; CCP+BDOS da area de sistema da imagem
ENTRA_CCP:
        LD      A, $C3          ; JP na pagina zero
        LD      ($0000), A
        LD      HL, BIOS+3      ; boot quente
        LD      ($0001), HL
        LD      A, $C3
        LD      ($0005), A      ; vetor do BDOS
        LD      HL, BDOS_BASE+6
        LD      ($0006), HL
        LD      A, (DRIVE_ATUAL)
        LD      C, A
        JP      CCP_BASE

INSTALA_RST38:
        LD      A, $C3
        LD      ($0038), A
        LD      HL, TRATA_555
        LD      ($0039), HL
        RET
TRATA_555:                      ; contagem de tempo, sem sujar o sistema
        PUSH    AF
        PUSH    HL
        LD      HL, (RELOGIO)
        INC     HL
        LD      (RELOGIO), HL
        POP     HL
        POP     AF
        EI
        RETI

; ---- Console ----------------------------------------------------------
CONST:
        CALL    ROM_TECLA
        LD      A, $FF
        RET     NZ
        XOR     A
        RET
CONIN:
        CALL    ROM_TECLA
        JR      Z, CONIN
        RET
CONOUT:                         ; console 64 colunas x 24 linhas
        LD      A, C
        JP      ROM_TEXTO_PUT   ; desenha celula 4x8 no RG6; quebra
                                ; automatica na coluna 64, rolagem
                                ; pelo buffer de texto (ver abaixo)

; ---- Lista e auxiliar -------------------------------------------------
LIST:
        LD      A, C
        JP      ROM_CENTRONICS
LISTST:
        LD      A, $FF          ; pronta (refinar com o sinal BUSY)
        RET
PUNCH:
        LD      A, C
        JP      ROM_SERIAL_TX
READER:
        JP      ROM_SERIAL_RX

; ---- Disco: arquivo-imagem FAT pelo CH376S ----------------------------
HOME:
        LD      BC, 0
        ; cai em SETTRK
SETTRK:
        LD      (TRILHA), BC
        RET
SETSEC:
        LD      (SETOR), BC
        RET
SETDMA:
        LD      (DMA), BC
        RET
SECTRAN:
        LD      H, B            ; sem entrelacamento: setor logico = fisico
        LD      L, C
        RET

SELDSK:
        LD      A, C
        CP      3
        JR      NC, SEM_DRIVE
        LD      (DRIVE_ATUAL), A
        CALL    ABRE_IMAGEM     ; fecha a anterior, abre CPM-x.IMG
        LD      HL, DPH
        RET
SEM_DRIVE:
        LD      HL, 0
        RET

READ:
        CALL    POSICIONA       ; BYTE_LOCATE na posicao do setor
        LD      HL, (DMA)
        LD      B, 128
        ; BYTE_READ 128 bytes para (DMA); detalhe na integracao
        XOR     A               ; 0 = sucesso
        RET
WRITE:
        CALL    POSICIONA
        LD      HL, (DMA)
        LD      B, 128
        ; BYTE_WRITE 128 bytes de (DMA); detalhe na integracao
        XOR     A
        RET

POSICIONA:                      ; posicao = (trilha*64 + setor) * 128
        ; calculo de 32 bits e CMD_BYTE_LOCATE na integracao
        RET

CH376_INIT:
        ; SET_USB_MODE host, DISK_CONNECT, DISK_MOUNT; na integracao
        RET
ABRE_IMAGEM:
        ; FILE_OPEN "CPM-A.IMG"/"CPM-B.IMG"/"CPM-C.IMG" conforme A
        RET
RELE_SISTEMA:
        ; le trilhas reservadas da imagem para CCP_BASE..BIOS-1
        RET

; ---- Tabelas de disco -------------------------------------------------
DPH:                            ; cabecalho de parametros, drives A:/B:/C:
        DW      0, 0, 0, 0      ; traducao, rascunho x3
        DW      DIRBUF          ; buffer de diretorio
        DW      DPB             ; bloco de parametros
        DW      CSV             ; vetor de conferencia
        DW      ALV             ; vetor de alocacao

DPB:                            ; 4 MiB: 64x128/trilha, 512 trilhas
        DW      64              ; SPT setores por trilha
        DB      5               ; BSH bloco de 4 KiB
        DB      31              ; BLM
        DB      1               ; EXM
        DW      1019            ; DSM blocos - 1
        DW      511             ; DRM entradas de diretorio - 1
        DB      $FF, $00        ; AL0/AL1 blocos do diretorio
        DW      128             ; CKS
        DW      2               ; OFF trilhas reservadas

; ---- Variaveis e buffers ----------------------------------------------
DRIVE_ATUAL:    DB      0
TRILHA:         DW      0
SETOR:          DW      0
DMA:            DW      $0080
RELOGIO:        DW      0
CON_COL:        DB      0       ; coluna atual 0-63
CON_LIN:        DB      0       ; linha atual 0-23
CON_ATRIB:      DB      0       ; bit 7 = inverso da celula
DIRBUF:         DS      128
CSV:            DS      128
ALV:            DS      128
CON_BUFFER:     DS      CON_BUFFER_TAM  ; 64x24, bit 7 = inverso
        DS      64
PILHA:
        END
