; MCS-CPM - carregador de boot para um banco da flash da PL48
; Preparado por Marcelo Coelho Silva.
;
; Especificacao e codigo-fonte para a rodada autorizada de remontagem da
; ROM B. Nenhuma ROM foi remontada para esta entrega.
;
; Roteiro: com JP64 em 64 KiB o micro nasce com o topo em flash (ROM B).
; O carregador abre CPM-A.IMG no pendrive pelo CH376S, le a area de
; sistema da imagem (CCP, BDOS, BIOS) para o topo da RAM, copia o trecho
; final de troca para RAM baixa, escreve OUT $0A, banco OR $C0 para o
; topo virar RAM e salta para o boot frio da BIOS em $F200.
; Se o pendrive ou a imagem faltarem, devolve o comando ao BASIC da ROM B.

        ORG     $C000           ; banco da flash, topo em ROM

CH376_DADOS     EQU     $08
CH376_CMD       EQU     $09
PORTA_BANCO     EQU     $0A
PORTA_STATUS    EQU     $0C
BIOS_BASE       EQU     $F200
CCP_BASE        EQU     $DC00
RAM_BAIXA       EQU     $0100   ; trecho de troca, fora do caminho

CARREGADOR:
        IN      A, (PORTA_STATUS)
        BIT     1, A            ; D1 = JP64 em 64 KiB?
        RET     Z               ; nao: segue o boot normal do BASIC
        CALL    CH376_MONTA     ; host USB, DISK_CONNECT, DISK_MOUNT
        JR      C, SEM_CPM
        LD      HL, NOME_IMAGEM
        CALL    CH376_ABRE      ; FILE_OPEN "CPM-A.IMG"
        JR      C, SEM_CPM
        LD      HL, CCP_BASE    ; area de sistema -> topo da RAM
        LD      BC, BIOS_BASE-CCP_BASE+$E00
        CALL    CH376_LE        ; BYTE_READ em blocos
        JR      C, SEM_CPM
        ; copia o trecho de troca para RAM baixa e executa de la,
        ; porque a instrucao seguinte a virada do topo nao pode
        ; estar na flash que sai da frente
        LD      HL, TRECHO_TROCA
        LD      DE, RAM_BAIXA
        LD      BC, FIM_TROCA-TRECHO_TROCA
        LDIR
        JP      RAM_BAIXA

SEM_CPM:
        ; avisa na tela e devolve ao BASIC (rotinas da ROM B)
        RET

TRECHO_TROCA:
        LD      A, $C0          ; banco 0 + D7/D6: topo vira RAM
        OUT     (PORTA_BANCO), A
        JP      BIOS_BASE       ; boot frio da BIOS
FIM_TROCA:

NOME_IMAGEM:    DB      "CPM-A.IMG", 0

; Rotinas CH376S: reaproveitar as da ROM B na rodada de integracao.
CH376_MONTA:    RET
CH376_ABRE:     RET
CH376_LE:       RET

        END
