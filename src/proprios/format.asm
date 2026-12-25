; MCS-CPM - FORMAT.COM: limpa o diretorio de um drive (B: ou C:).
; Preparado por Marcelo Coelho Silva.
; Uso: FORMAT B:   (o drive A:, de sistema, e recusado)
; Escreve $E5 nos 128 setores do diretorio (trilhas 2 e 3) chamando
; a BIOS diretamente e volta por boot quente.

        org     $0100

BDOS            equ     $0005
BIOS            equ     $F200
SELDSK          equ     BIOS+27
SETTRK          equ     BIOS+30
SETSEC          equ     BIOS+33
SETDMA          equ     BIOS+36
WRITE           equ     BIOS+42
FCB1            equ     $005C

INICIO:
        ld      a,(FCB1)        ; drive: 0 atual, 1=A:, 2=B:, 3=C:
        or      a
        jr      nz,TEM_DRIVE
        ld      c,25            ; drive atual
        call    BDOS
        inc     a
TEM_DRIVE:
        dec     a               ; 0=A:, 1=B:, 2=C:
        ld      (DRIVE),a
        or      a
        jr      z,RECUSA_A
        cp      3
        jr      nc,RECUSA_A
        ld      hl,MSG_CONFIRMA
        call    IMPRIME
        ld      a,(DRIVE)
        add     a,'A'
        call    PUTCHAR
        ld      hl,MSG_CONFIRMA2
        call    IMPRIME
        call    GETCHAR
        cp      'S'
        jr      z,FORMATA
        cp      's'
        jr      z,FORMATA
        ld      hl,MSG_CANCELOU
        call    IMPRIME
        ret
RECUSA_A:
        ld      hl,MSG_RECUSA
        call    IMPRIME
        ret
FORMATA:
        ld      a,(DRIVE)
        ld      c,a
        ld      e,0
        call    SELDSK
        ld      a,h
        or      l
        jr      z,ERRO
        ld      bc,BUFFER
        call    SETDMA
        ld      a,2             ; trilhas 2 e 3 = diretorio
        ld      (TRILHA),a
TRILHA_LACO:
        ld      a,(TRILHA)
        ld      c,a
        ld      b,0
        call    SETTRK
        xor     a
        ld      (SETOR),a
SETOR_LACO:
        ld      a,(SETOR)
        ld      c,a
        ld      b,0
        call    SETSEC
        ld      c,1             ; escrita de diretorio
        call    WRITE
        or      a
        jr      nz,ERRO
        ld      a,(SETOR)
        inc     a
        ld      (SETOR),a
        cp      64
        jr      c,SETOR_LACO
        ld      a,(TRILHA)
        inc     a
        ld      (TRILHA),a
        cp      4
        jr      c,TRILHA_LACO
        ld      hl,MSG_PRONTO
        call    IMPRIME
        jp      $0000           ; boot quente: BDOS relê o diretorio
ERRO:
        ld      hl,MSG_ERRO
        call    IMPRIME
        ret

IMPRIME:                        ; HL texto terminado em $
        ex      de,hl
        ld      c,9
        jp      BDOS
PUTCHAR:
        ld      e,a
        ld      c,2
        jp      BDOS
GETCHAR:
        ld      c,1
        jp      BDOS

MSG_CONFIRMA:   defb    "FORMAT apaga TODOS os arquivos do drive $"
MSG_CONFIRMA2:  defb    ":. Confirma (S/N)? $"
MSG_CANCELOU:   defb    13,10,"Cancelado.",13,10,"$"
MSG_RECUSA:     defb    "FORMAT nao formata o drive A: (sistema).",13,10,"$"
MSG_PRONTO:     defb    13,10,"Drive limpo.",13,10,"$"
MSG_ERRO:       defb    13,10,"Erro de escrita.",13,10,"$"
DRIVE:          defb    0
TRILHA:         defb    0
SETOR:          defb    0
BUFFER:         defs    128,$E5
