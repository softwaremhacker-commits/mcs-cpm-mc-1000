; MCS-CPM - COPY.COM: copia um disco inteiro para outro drive.
; Preparado por Marcelo Coelho Silva.
; Uso: COPY B: C:   (origem e destino; o destino e sobrescrito)
; Copia as 512 trilhas setor a setor chamando a BIOS. E lento por
; natureza (32768 setores pelo CH376S): um ponto por trilha.
; Copiar para A: sobrescreve tambem o sistema e pede confirmacao
; extra; ao fim, boot quente.

        org     $0100

BDOS            equ     $0005
BIOS            equ     $F200
SELDSK          equ     BIOS+27
SETTRK          equ     BIOS+30
SETSEC          equ     BIOS+33
SETDMA          equ     BIOS+36
READ            equ     BIOS+39
WRITE           equ     BIOS+42
FCB1            equ     $005C
FCB2            equ     $006C

INICIO:
        ld      a,(FCB1)
        or      a
        jr      z,USO
        dec     a
        ld      (ORIGEM),a
        ld      a,(FCB2)
        or      a
        jr      z,USO
        dec     a
        ld      (DESTINO),a
        ld      hl,ORIGEM
        cp      (hl)
        jr      z,USO           ; mesmo drive
        ld      a,(ORIGEM)
        cp      3
        jr      nc,USO
        ld      a,(DESTINO)
        cp      3
        jr      nc,USO
        ld      hl,MSG_CONFIRMA
        call    IMPRIME
        ld      a,(ORIGEM)
        add     a,'A'
        call    PUTCHAR
        ld      hl,MSG_PARA
        call    IMPRIME
        ld      a,(DESTINO)
        add     a,'A'
        call    PUTCHAR
        ld      hl,MSG_CONFIRMA2
        call    IMPRIME
        call    GETCHAR
        cp      'S'
        jr      z,COPIA
        cp      's'
        jr      z,COPIA
        ld      hl,MSG_CANCELOU
        call    IMPRIME
        ret
USO:
        ld      hl,MSG_USO
        call    IMPRIME
        ret
COPIA:
        ld      bc,BUFFER
        call    SETDMA
        xor     a
        ld      (TRILHA),a
        ld      (TRILHA+1),a
TRILHA_LACO:
        xor     a
        ld      (SETOR),a
SETOR_LACO:
        ; le da origem
        ld      a,(ORIGEM)
        call    SELECIONA
        jr      c,ERRO
        call    POSICIONA
        call    READ
        or      a
        jr      nz,ERRO
        ; escreve no destino
        ld      a,(DESTINO)
        call    SELECIONA
        jr      c,ERRO
        call    POSICIONA
        ld      c,0
        call    WRITE
        or      a
        jr      nz,ERRO
        ld      a,(SETOR)
        inc     a
        ld      (SETOR),a
        cp      64
        jr      c,SETOR_LACO
        ld      a,'.'
        call    PUTCHAR
        ld      hl,(TRILHA)
        inc     hl
        ld      (TRILHA),hl
        ld      a,h
        cp      2               ; 512 trilhas = $0200
        jr      c,TRILHA_LACO
        ld      hl,MSG_PRONTO
        call    IMPRIME
        jp      $0000           ; boot quente
ERRO:
        ld      hl,MSG_ERRO
        call    IMPRIME
        ret

SELECIONA:                      ; A = drive; carry = sem drive
        ld      c,a
        ld      e,0
        call    SELDSK
        ld      a,h
        or      l
        ret     nz
        scf
        ret
POSICIONA:
        ld      bc,(TRILHA)
        call    SETTRK
        ld      a,(SETOR)
        ld      c,a
        ld      b,0
        jp      SETSEC

IMPRIME:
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

MSG_USO:        defb    "Uso: COPY origem: destino:  (ex.: COPY B: C:)",13,10,"$"
MSG_CONFIRMA:   defb    "COPY sobrescreve o destino. Copiar $"
MSG_PARA:       defb    ": para $"
MSG_CONFIRMA2:  defb    ":. Confirma (S/N)? $"
MSG_CANCELOU:   defb    13,10,"Cancelado.",13,10,"$"
MSG_PRONTO:     defb    13,10,"Copia pronta.",13,10,"$"
MSG_ERRO:       defb    13,10,"Erro de leitura/escrita.",13,10,"$"
ORIGEM:         defb    0
DESTINO:        defb    0
TRILHA:         defw    0
SETOR:          defb    0
BUFFER:         defs    128
