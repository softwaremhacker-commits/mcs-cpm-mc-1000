; MCS-CPM - BASIC.COM: volta ao BASIC da ROM B.
; Preparado por Marcelo Coelho Silva.
; Desfaz a virada do topo (escrita normal de banco na porta $0A:
; topo volta a ser a flash) e salta para o vetor de reset da ROM B
; em $C000. Ponto de integracao com a frente da ROM B: confirmar o
; banco do BASIC (aqui banco 0) e o vetor de partida.

        org     $0100

BDOS            equ     $0005
PORTA_BANCO     equ     $0A

INICIO:
        ld      de,MSG
        ld      c,9
        call    BDOS
        di
        xor     a               ; banco 0, D7/D6 = 0: topo em flash
        out     (PORTA_BANCO),a
        jp      $C000           ; reset da ROM B

MSG:            defb    "Voltando ao BASIC...",13,10,"$"
