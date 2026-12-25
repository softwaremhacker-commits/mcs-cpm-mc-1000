; MCS-CPM - OLA.COM: programa transitorio de exemplo.
; Preparado por Marcelo Coelho Silva.
; Imprime uma saudacao, grava TESTE.TXT no drive atual e le de
; volta conferindo o conteudo. Serve de prova de leitura/escrita.

        org     $0100

BDOS            equ     $0005

INICIO:
        ld      de,MSG_OLA
        ld      c,9
        call    BDOS
        ; apaga TESTE.TXT se existir
        ld      de,FCB
        ld      c,19
        call    BDOS
        ; cria
        ld      de,FCB
        ld      c,22
        call    BDOS
        cp      $FF
        jr      z,ERRO
        ; DMA = texto
        ld      de,TEXTO
        ld      c,26
        call    BDOS
        ; escreve um registro
        ld      de,FCB
        ld      c,21
        call    BDOS
        or      a
        jr      nz,ERRO
        ; fecha
        ld      de,FCB
        ld      c,16
        call    BDOS
        cp      $FF
        jr      z,ERRO
        ; reabre e le
        xor     a
        ld      (FCB+32),a      ; registro atual = 0
        ld      de,FCB
        ld      c,15
        call    BDOS
        cp      $FF
        jr      z,ERRO
        ld      de,BUFFER
        ld      c,26
        call    BDOS
        ld      de,FCB
        ld      c,20
        call    BDOS
        or      a
        jr      nz,ERRO
        ; confere os 16 primeiros bytes
        ld      hl,TEXTO
        ld      de,BUFFER
        ld      b,16
CONFERE:
        ld      a,(de)
        cp      (hl)
        jr      nz,ERRO
        inc     hl
        inc     de
        djnz    CONFERE
        ld      de,MSG_OK
        ld      c,9
        call    BDOS
        ret
ERRO:
        ld      de,MSG_ERRO
        ld      c,9
        call    BDOS
        ret

MSG_OLA:        defb    "OLA, MCS-CPM!",13,10,"$"
MSG_OK:         defb    "TESTE.TXT gravado e relido: OK",13,10,"$"
MSG_ERRO:       defb    "Erro em TESTE.TXT",13,10,"$"
FCB:            defb    0,"TESTE   TXT",0,0,0,0
                defs    16
                defb    0,0,0,0
TEXTO:          defb    "MCS-CPM funciona",13,10,26
                defs    128-19,26
BUFFER:         defs    128
