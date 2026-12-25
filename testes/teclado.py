# Mapa inverso da matriz do MC-1000: caractere -> (linha, mascara
# de coluna, shift, ctrl), pela mesma aritmetica da ROM/BIOS.
def _decode(linha, coluna, shift, ctrl):
    if ctrl:
        base = coluna if coluna < 4 else coluna + 2
        return base * 8 + linha
    base = coluna + 6 if coluna < 4 else coluna
    valor = (base + 2) * 8
    if shift:
        valor += 0x20 if coluna < 4 else 0xF0
    valor += linha
    ajuste = 0
    if valor & 0xFC == 0x2C:
        ajuste = 0x10
    elif valor & 0xFC == 0x3C:
        ajuste = 0xF0
    valor = (valor + ajuste) & 0xFF
    if valor == 0x5B:
        return 13
    if valor == 0x5C:
        return 32
    if valor == 0x5D:
        return 127
    return valor

MAPA = {}
for _shift, _ctrl in [(False, False), (True, False), (False, True)]:
    for _linha in range(8):
        for _coluna in range(6):
            if True:
                if _shift and _ctrl:
                    continue
                _cod = _decode(_linha, _coluna, _shift, _ctrl)
                if 32 <= _cod < 127 or _cod in (3, 13, 16, 19, 26, 27):
                    MAPA.setdefault(_cod, (_linha, 1 << _coluna,
                                           _shift, _ctrl))
