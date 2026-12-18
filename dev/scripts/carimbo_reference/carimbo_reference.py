# -*- coding: utf-8 -*-
"""
Referência do carimbo de integridade (HU-06, formato 1), a ser portada.

O que é
-------
O `StampPDF` acrescenta ao fim de um PDF uma **atualização incremental** com um
carimbo visível na página e um dicionário `/PLFPDF_Carimbo` no catálogo. O
original não muda um byte: o carimbo declara o tamanho dele (`/Len`) e o
SHA-256 dele (`/Hash`); no nível B, também um HMAC-SHA256 (`/MAC`) sobre uma
representação canônica do carimbo seguida do original. O `VerifyStamp` acha a
revisão do carimbo, confere hash e MAC e **gera de novo** a revisão, comparando
byte a byte — é isso que impede a revisão do carimbo de esconder outra
alteração da página.

Esta referência fixa os **bytes** do formato 1. A porta em PL/SQL tem de
produzir exatamente o que `revisao()` produz: é o que o `VerifyStamp` de
qualquer versão futura vai reconstruir. Mudar qualquer coisa aqui que mude a
saída é **formato novo**, não correção.

O que fica congelado no formato 1
---------------------------------
- a ordem e a numeração dos objetos da revisão (`revisao`);
- a aritmética (`D`, `num`): decimal, como o NUMBER do Oracle, nunca ponto
  flutuante binário; arredondamento só na escrita, para duas casas, com a
  metade para longe do zero — o `ROUND(x, 2)` do Oracle; sem zero à direita,
  ponto decimal. As opções numéricas são arredondadas assim ANTES de entrar
  no desenho, no `/Params` e na canônica, para os três usarem o mesmo valor;
- o texto: WinAnsi com escape octal acima de 0x7E, como o resto do PL_FPDF;
- o desenho (`desenho`): caixa, linhas, corpo, entrelinha, margens e o QR;
- o QR: `qr_reference.make_qr`, nível M, zona de silêncio de 4 módulos;
- os fluxos sem compressão e a xref em stream com `/W [1 4 2]`, sem filtro;
- a representação canônica (`canonica`).

O que não é deste arquivo
-------------------------
SHA-256 e HMAC vêm do `hashlib` e do `hmac`. A implementação própria em
PL/SQL é conferida contra os vetores de `VETORES_SHA256` e `VETORES_HMAC`,
que estão aqui para serem portados para o autoteste.

Uso:  importado por validate.py
"""
import datetime
import decimal
import hashlib
import hmac
import os
import re
import sys
import zlib

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(AQUI, '..', 'pdfxref_reference'))
sys.path.insert(0, os.path.join(AQUI, '..', 'qr_reference'))
sys.path.insert(0, os.path.join(AQUI, '..', 'font_reference'))
import pdfxref_reference as X                                      # noqa: E402
from qr_reference import make_qr                                   # noqa: E402

FORMATO = 1                    # sem appearance.layout: o formato 1, congelado
FORMATOS = (1, 2)              # com appearance.layout: o formato 2 (níveis visuais)
LAYOUTS = ('minimal', 'compact', 'complete')
# formato 2: os rótulos fixos, por idioma; o título é configurável
ROTULOS = {
    'pt-BR': {'titulo': 'Carimbo de integridade', 'alg': 'Algoritmo: ',
              'emitido': 'Emitido em: '},
    'en':    {'titulo': 'Integrity stamp', 'alg': 'Algorithm: ',
              'emitido': 'Issued at: '},
}
# Decimal com folga: as contas são frações de denominador pequeno (mm -> pt,
# módulos do QR), e com 50 dígitos nenhuma delas cai perto o bastante de uma
# meia-unidade para o arredondamento final divergir do NUMBER do Oracle.
CTX = decimal.Context(prec=50, rounding=decimal.ROUND_HALF_UP)
decimal.setcontext(CTX)
D = decimal.Decimal
CENTESIMO = D('0.01')
MM = D(72) / D('25.4')
CHAVE_MIN = 32
LIMITE = 50 * 1024 * 1024      # definido pelas medidas no Oracle 19c e 26ai
NOME_FONTE = b'PLFPDFStampF'

# ─────────────────────────────── erros ────────────────────────────────────────
class ErroCarimbo(Exception):
    """Espelha a faixa -20900..-20909 da HU-06."""
    def __init__(self, codigo, msg):
        super().__init__('ORA%d: %s' % (codigo, msg))
        self.codigo = codigo


def erro(codigo, msg):
    raise ErroCarimbo(codigo, msg)


# O que a LEITURA de um PDF ruim levanta: o erro do leitor de xref, e o que um
# byte inesperado provoca no meio da análise (número que não converte, índice
# fora da lista, chave ausente, fluxo que não descomprime, árvore que não
# termina). É isto, e só isto, que vira -20903, INVALID_PDF ou STAMP_MODIFIED.
# Antes era `except Exception`, e uma dependência ausente no ambiente (o
# matplotlib que o font_reference importa) saía como "PDF malformado": a
# homologação mandava investigar o PDF errado (issue #23). Erro de ambiente
# (ImportError, OSError) sobe como é.
FALHAS_DE_LEITURA = (X.ErroXref, ValueError, IndexError, KeyError, TypeError,
                     AttributeError, zlib.error, decimal.InvalidOperation,
                     OverflowError, RecursionError)


# ─────────────────────── vetores para o autoteste em PL/SQL ───────────────────
VETORES_SHA256 = [
    (b'', 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855'),
    (b'abc', 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'),
    (b'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq',
     '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1'),
    (b'a' * 1000000, 'cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0'),
]
# RFC 4231, casos 1 a 4, 6 e 7 (o 5 trunca a saída, e o carimbo não trunca)
VETORES_HMAC = [
    (b'\x0b' * 20, b'Hi There',
     'b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7'),
    (b'Jefe', b'what do ya want for nothing?',
     '5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843'),
    (b'\xaa' * 20, b'\xdd' * 50,
     '773ea91e36800e46854db8ebd09181a72959098b3ef8c122d9635514ced565fe'),
    (bytes(range(1, 26)), b'\xcd' * 50,
     '82558a389a443c0ea4cc819899f2083a85f0faa3e578f8077a2e3ff46729665b'),
    (b'\xaa' * 131, b'Test Using Larger Than Block-Size Key - Hash Key First',
     '60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54'),
    (b'\xaa' * 131,
     b'This is a test using a larger than block-size key and a larger than '
     b'block-size data. The key needs to be hashed before being used by the '
     b'HMAC algorithm.',
     '9b09ffa71b942fcb27635fbcd5b0e944bfdc63644f0713938a7f51535c3a35e2'),
]


# ───────────────────────────── escrita de valores ─────────────────────────────
def dec(x):
    """Valor numérico -> Decimal exato. float vira o literal que o JSON trazia.

    Recusa bool (que em Python é int) e o que não for finito.
    """
    if isinstance(x, bool):
        raise ValueError('booleano não é número')
    if isinstance(x, float):
        x = repr(x)                 # o literal mais curto: 8.125, não 8.1249999…
    v = D(x)
    if not v.is_finite():
        raise ValueError('número não finito')
    return v


def q2(x):
    """ROUND(x, 2) do Oracle: duas casas, metade para longe do zero."""
    return dec(x).quantize(CENTESIMO, rounding=decimal.ROUND_HALF_UP)


def num(x):
    """Número no formato 1: q2, sem zero à direita, ponto decimal."""
    s = format(q2(x), 'f')
    if '.' in s:
        s = s.rstrip('0').rstrip('.')
    return '0' if s in ('-0', '') else s


def winansi(texto):
    """Texto -> bytes de string literal PDF, em WinAnsi com escape octal."""
    try:
        b = texto.encode('cp1252')
    except UnicodeEncodeError:
        erro(-20901, 'texto do carimbo com caractere fora do WinAnsi: %r' % texto)
    out = bytearray()
    for c in b:
        if c in (0x28, 0x29, 0x5C):
            out += b'\\' + bytes([c])
        elif c < 0x20 or c > 0x7E:
            out += b'\\%03o' % c
        else:
            out.append(c)
    return bytes(out)


def literal_pdf(texto):
    """Texto -> string literal PDF (UTF-16BE com BOM se não for ASCII)."""
    if all(32 <= ord(c) < 127 for c in texto):
        b = texto.encode('ascii')
    else:
        b = b'\xfe\xff' + texto.encode('utf-16-be')
    out = bytearray(b'(')
    for c in b:
        if c in (0x28, 0x29, 0x5C):
            out += b'\\' + bytes([c])
        elif c < 0x20 or c > 0x7E:
            out += b'\\%03o' % c
        else:
            out.append(c)
    return bytes(out + b')')


def ler_literal(tok):
    """Inverso de literal_pdf."""
    assert tok[:1] == b'(' and tok[-1:] == b')'
    s, out, i = tok[1:-1], bytearray(), 0
    while i < len(s):
        c = s[i]
        if c == 0x5C:
            i += 1
            d = s[i:i + 1]
            if d.isdigit():
                j = i
                while j < i + 3 and j < len(s) and 0x30 <= s[j] <= 0x37:
                    j += 1
                out.append(int(s[i:j], 8))
                i = j
                continue
            out.append({b'n': 10, b'r': 13, b't': 9, b'b': 8, b'f': 12}.get(d, s[i]))
        else:
            out.append(c)
        i += 1
    b = bytes(out)
    return b[2:].decode('utf-16-be') if b[:2] == b'\xfe\xff' else b.decode('latin-1')


# ─────────────────────────── dicionário PDF por entradas ──────────────────────
def _fim_valor(t, i):
    """Índice logo depois do valor que começa em t[i] (nível de topo)."""
    n = len(t)
    c = t[i:i + 1]
    if t[i:i + 2] == b'<<':
        nivel, i = 0, i
        while i < n:
            if t[i:i + 2] == b'<<':
                nivel += 1; i += 2; continue
            if t[i:i + 2] == b'>>':
                nivel -= 1; i += 2
                if nivel == 0:
                    return i
                continue
            if t[i:i + 1] == b'(':
                i = _fim_valor(t, i); continue
            if t[i:i + 1] == b'<':
                # string hexadecimal: sem pular, o '>' dela somado ao '>>' do
                # fim do dicionário fechava o aninhamento um nível cedo
                # (<</O <AB…ED>>>, o /Encrypt direto num trailer)
                i = _fim_valor(t, i); continue
            i += 1
        return n
    if c == b'[':
        nivel = 0
        while i < n:
            ch = t[i:i + 1]
            if ch == b'(':
                i = _fim_valor(t, i); continue
            if t[i:i + 2] == b'<<' or ch == b'<':
                i = _fim_valor(t, i); continue
            if ch == b'[':
                nivel += 1
            elif ch == b']':
                nivel -= 1
                if nivel == 0:
                    return i + 1
            i += 1
        return n
    if c == b'(':
        nivel, i = 0, i
        while i < n:
            ch = t[i:i + 1]
            if ch == b'\\':
                i += 2; continue
            if ch == b'(':
                nivel += 1
            elif ch == b')':
                nivel -= 1
                if nivel == 0:
                    return i + 1
            i += 1
        return n
    if c == b'<':
        return t.index(b'>', i) + 1
    if c == b'/':
        i += 1
        while i < n and not X.is_ws(t[i:i + 1]) and t[i:i + 1] not in b'/[]<>()':
            i += 1
        return i
    # número, referência "n g R", true/false/null
    m = re.match(rb'\d+\s+\d+\s+R', t[i:])
    if m:
        return i + m.end()
    m = re.match(rb'[^\s/\[\]<>()]+', t[i:])
    return i + (m.end() if m else 1)


def entradas(dic):
    """Texto de dicionário -> [(nome, valor cru)], na ordem do arquivo."""
    t = dic.strip()
    assert t[:2] == b'<<', t[:40]
    i, n, out = 2, len(t), []
    while True:
        while i < n and X.is_ws(t[i:i + 1]):
            i += 1
        if t[i:i + 2] == b'>>' or i >= n:
            return out
        assert t[i:i + 1] == b'/', t[i:i + 40]
        j = _fim_valor(t, i)
        nome = t[i + 1:j]
        i = j
        while i < n and X.is_ws(t[i:i + 1]):
            i += 1
        k = _fim_valor(t, i)
        out.append((nome, t[i:k].strip()))
        i = k


def dicionario(ents):
    return b'<<' + b''.join(b'/' + k + b' ' + v for k, v in ents) + b'>>'


def valor(ents, nome):
    for k, v in ents:
        if k == nome:
            return v
    return None


def troca(ents, nome, novo):
    """Troca o valor no lugar, ou acrescenta no fim."""
    for i, (k, _) in enumerate(ents):
        if k == nome:
            ents[i] = (k, novo)
            return ents
    ents.append((nome, novo))
    return ents


def nome_pdf(k):
    """Nome PDF com os escapes #xx desfeitos."""
    return re.sub(rb'#([0-9A-Fa-f]{2})', lambda m: bytes([int(m.group(1), 16)]), k)


def ref(v):
    r = X.refs(v)
    return r[0] if r else None


# ─────────────────────────────── leitura ──────────────────────────────────────
class Doc(object):
    """O original já indexado, com o que a revisão precisa saber dele."""

    def __init__(self, dados):
        self.dados = dados
        # A xref primeiro, sem abrir os object streams: num PDF cifrado eles
        # vêm cifrados, e abri-los antes de olhar o /Encrypt transformava
        # "cifrado" (-20904) em "malformado" (-20903).
        # Os trailers são lidos por entradas(), que respeita o aninhamento: a
        # leitura da xref pega o PRIMEIRO /Filter do dicionário, e num trailer
        # com /Encrypt direto esse é o /Filter /Standard da cifra.
        try:
            trailers = [t for _, _, t, _ in cadeia(dados)]
        except FALHAS_DE_LEITURA as e:
            erro(-20903, 'PDF malformado: %s' % e)
        if any(valor(t, b'Encrypt') is not None for t in trailers):
            erro(-20904, 'PDF cifrado')
        try:
            self.idx = X.indexar(dados)
        except FALHAS_DE_LEITURA as e:
            erro(-20903, 'PDF malformado: %s' % e)
        self.ultima = X.inteiros(dados[dados.rfind(b'startxref') + 9:][:40])[0]
        self.trailer = self._trailer()
        self.tipo_xref = 'stream' if dados[self.ultima:self.ultima + 4] != b'xref' else 'tabela'
        self.gen = {oid: e.b if e.tipo == 1 else 0 for oid, e in self.idx.xref.items()}

    def _trailer(self):
        d = self.dados
        if d[self.ultima:self.ultima + 4] == b'xref':
            return self._trailer_de(self.ultima)
        dic, _ = X.corpo_do_objeto(d, self.ultima)
        return entradas(dic[dic.index(b'<<'):])

    def obj(self, oid):
        """Texto do objeto, sem o cabeçalho; num fluxo, só o dicionário.

        Não passa pelo /Length: o dicionário termina no 'stream', e exigir o
        tamanho do payload para lê-lo recusava /Length indireto.
        """
        if oid in self.idx.corpos:
            return self.idx.corpos[oid]
        e = self.idx.xref.get(oid)
        if e is None or e.tipo != 1:
            raise X.ErroXref('objeto %d ausente da xref' % oid)
        cab = self.dados[e.a:e.a + 65536]
        ps, pe = cab.find(b'stream'), cab.find(b'endobj')
        if pe < 0 and ps < 0:
            raise X.ErroXref('endobj nao encontrado no objeto %d' % oid)
        fim = ps if ps >= 0 and (pe < 0 or ps < pe) else pe
        dic = cab[:fim]
        i = dic.find(b'obj')
        return dic[i + 3:].strip() if i >= 0 else dic.strip()

    def resolve(self, v):
        """O valor, ou o objeto apontado se o valor for SÓ uma referência.

        `<</Font<</F1 3 0 R>>>>` é um dicionário direto, não uma referência:
        seguir a primeira referência de dentro dele trocava os recursos da
        página pelo dicionário da fonte.
        """
        m = re.fullmatch(rb'\s*(\d+)\s+(\d+)\s+R\s*', v)
        if m is None:
            return v
        oid = int(m.group(1))
        e = self.idx.xref.get(oid)
        if oid not in self.idx.corpos and (e is None or e.tipo != 1):
            erro(-20903, 'referência %d 0 R a objeto inexistente' % oid)
        return self.obj(oid).strip()

    def hibrido(self):
        return any(valor(self._trailer_de(off), b'XRefStm') is not None
                   for tipo, off in self.idx.secoes if tipo == 'tabela')

    def _trailer_de(self, off):
        d = self.dados
        t = d[d.index(b'trailer', off) + 7:].lstrip()
        return entradas(t[:_fim_valor(t, 0)])

    def paginas(self):
        """[(oid, entradas, herdados)] das folhas, na ordem."""
        cat = entradas(self.obj(self.idx.root))
        raiz = ref(valor(cat, b'Pages'))
        out = []

        def desce(oid, herdados, profundidade):
            if profundidade > 64:
                erro(-20903, 'árvore de páginas profunda demais')
            ents = entradas(self.obj(oid))
            h = dict(herdados)
            for k in (b'Resources', b'MediaBox', b'CropBox', b'Rotate'):
                v = valor(ents, k)
                if v is not None:
                    h[k] = v
            tipo = valor(ents, b'Type')
            if tipo == b'/Pages':
                for kid in kids(self, ents):
                    desce(kid, h, profundidade + 1)
            else:
                out.append((oid, ents, h))
        if raiz is not None:
            desce(raiz, {}, 0)
        return cat, raiz, out


def _so_refs(v, o_que):
    """Array de referências -> [oid]. Qualquer outra coisa no array é recusa."""
    t = v.strip()
    if t[:1] != b'[' or t[-1:] != b']':
        erro(-20903, '%s deveria ser um array' % o_que)
    corpo = t[1:-1]
    achadas = re.findall(rb'(\d+)\s+(\d+)\s+R', corpo)
    if re.sub(rb'\d+\s+\d+\s+R', b'', corpo).strip():
        erro(-20903, '%s com elemento que não é referência' % o_que)
    return [int(a) for a, _ in achadas]


def kids(doc, ents):
    """Os /Kids de um nó /Pages, direto ou num objeto à parte."""
    v = valor(ents, b'Kids')
    return [] if v is None else _so_refs(doc.resolve(v), '/Kids')


def numero(doc, v):
    """Número direto ou indireto -> Decimal."""
    t = doc.resolve(v).strip()
    try:
        return dec(t.decode('ascii'))
    except FALHAS_DE_LEITURA:
        erro(-20903, 'número inválido: %r' % t[:40])


def _caixa(doc, v):
    t = doc.resolve(v).strip()
    if t[:1] != b'[' or t[-1:] != b']':
        erro(-20903, 'caixa da página não é array')
    itens = t[1:-1].split()
    if len(itens) != 4:
        erro(-20903, 'caixa da página sem quatro números')
    return [numero(doc, x) for x in itens]


def fluxos_conteudo(doc, ents):
    """oids dos fluxos do /Contents: referência a fluxo, array direto, ou
    referência a um objeto que é o array. Ausente: página vazia."""
    v = valor(ents, b'Contents')
    if v is None:
        return []
    alvo = doc.resolve(v)
    if alvo.lstrip()[:1] == b'[':
        oids = _so_refs(alvo, '/Contents')
    else:
        m = re.fullmatch(rb'\s*(\d+)\s+\d+\s+R\s*', v)
        if m is None:
            erro(-20903, '/Contents não é fluxo nem array')
        oids = [int(m.group(1))]
    for oid in oids:
        e = doc.idx.xref.get(oid)
        if e is None or e.tipo == 0:
            erro(-20903, '/Contents aponta objeto %d inexistente' % oid)
        if e.tipo != 1:                     # dentro de object stream: não é fluxo
            erro(-20903, '/Contents aponta objeto %d que não é fluxo' % oid)
        fluxo(doc, oid)                     # recusa o que não é fluxo
    return oids


def fluxo(doc, oid):
    """(dicionário, payload cru) do fluxo `oid`, com /Length direto ou indireto.

    A leitura da xref (X.corpo_do_objeto) recusa /Length indireto, e com
    razão: lá a xref ainda não existe. Num fluxo de conteúdo ela existe, e
    /Length indireto é comum (pdfTeX, Word) -- recusá-lo recusava a página.
    """
    d = doc.dados
    e = doc.idx.xref[oid]
    cab = d[e.a:e.a + 65536]
    ps, pe = cab.find(b'stream'), cab.find(b'endobj')
    if ps < 0 or 0 <= pe < ps:
        erro(-20903, '/Contents aponta objeto %d que não é fluxo' % oid)
    dic = cab[:ps]
    v = X.dict_value(dic, b'/Length')
    if v is None:
        erro(-20903, 'fluxo %d sem /Length' % oid)
    n = numero(doc, v)
    if n < 0 or n != int(n):
        erro(-20903, '/Length inválido no fluxo %d' % oid)
    ini = e.a + ps + 6
    ini += 2 if d[ini:ini + 2] == b'\r\n' else (1 if d[ini:ini + 1] in (b'\r', b'\n') else 0)
    if ini + int(n) > len(d):
        erro(-20903, 'fluxo %d passa do fim do arquivo' % oid)
    return dic, d[ini:ini + int(n)]


_FILTROS = {b'FlateDecode': 'flate', b'ASCIIHexDecode': 'ahx'}


def ascii_hex(dados):
    """ASCIIHexDecode: pares hexadecimais, espaço ignorado, '>' encerra, e um
    dígito sobrando vale como se seguido de 0."""
    hexa = bytearray()
    for c in dados:
        if c == 0x3E:                                    # '>'
            break
        if c in b' \t\r\n\x0c\x00':
            continue
        if not (0x30 <= c <= 0x39 or 0x41 <= c <= 0x46 or 0x61 <= c <= 0x66):
            raise ValueError('ASCIIHexDecode com caractere inválido')
        hexa.append(c)
    if len(hexa) % 2:
        hexa.append(0x30)
    return bytes.fromhex(hexa.decode('ascii'))


def _predictor(parms, dados):
    """O /DecodeParms de um filtro só: o predictor, se houver."""
    if parms is None or parms == b'null':
        return dados
    if parms.startswith(b'['):                   # array de um elemento só
        i = parms.find(b'<<')
        parms = X.dict_value(parms, b'/DecodeParms') if i < 0 else parms[i:-1]
    pred = X.dict_value(parms, b'/Predictor')
    if pred is None:
        return dados
    return X.desfazer_predictor(
        dados, int(pred),
        int(X.dict_value(parms, b'/Colors') or 1),
        int(X.dict_value(parms, b'/BitsPerComponent') or 8),
        int(X.dict_value(parms, b'/Columns') or 1))


def decodifica(dic, dados):
    """Os filtros do fluxo, na ordem: FlateDecode e ASCIIHexDecode, sozinhos
    ou em cadeia -- a cadeia [/ASCIIHexDecode /FlateDecode] é como o próprio
    PL_FPDF grava o conteúdo comprimido, porque monta o documento em texto.
    Outro filtro, ou parâmetro de decodificação numa cadeia, é recusa. As
    abreviações (/Fl, /AHx) só valem em imagem inline, não aqui."""
    v = X.dict_value(dic, b'/Filter')
    nomes = [] if v is None else re.findall(rb'/([^\s/\[\]<>()]+)', v)
    if v is not None and (not nomes or re.sub(rb'/[^\s/\[\]<>()]+', b'', v)
                          .strip(b' \t\r\n\x0c\x00[]')):
        raise ValueError('/Filter ilegível')
    if any(n not in _FILTROS for n in nomes):
        raise ValueError('filtro não suportado')
    parms = X.dict_value(dic, b'/DecodeParms')
    if len(nomes) > 1 and parms is not None and re.sub(rb'[\[\]\s]|null', b'', parms):
        raise ValueError('parâmetro de decodificação numa cadeia de filtros')
    for n in nomes:
        dados = ascii_hex(dados) if _FILTROS[n] == 'ahx' else zlib.decompress(dados)
    return _predictor(parms, dados) if len(nomes) <= 1 else dados


def _conteudo(doc, oids):
    """Bytes decodificados dos fluxos de conteúdo, concatenados."""
    out = b''
    for oid in oids:
        dic, dados = fluxo(doc, oid)
        try:
            out += decodifica(dic, dados) + b'\n'
        except FALHAS_DE_LEITURA:
            erro(-20906, 'fluxo de conteúdo %d com filtro não suportado' % oid)
    return out


# ─────────────────────── operadores do fluxo de conteúdo ──────────────────────
_WS = b' \t\r\n\x0c\x00'
_DELIM = b'()<>[]{}/%'


def operadores(c):
    """Os operadores do fluxo de conteúdo, na ordem, fora de comentários,
    strings, nomes, dicionários e dados de imagem inline.

    Recusa (ValueError) o que não sabe ler: string sem fim, hexadecimal com
    caractere estranho, delimitador solto, imagem inline sem `EI`.
    """
    i, n = 0, len(c)
    while i < n:
        ch = c[i:i + 1]
        if ch in _WS:
            i += 1
        elif ch == b'%':                                   # comentário até o fim da linha
            while i < n and c[i:i + 1] not in b'\r\n':
                i += 1
        elif ch == b'(':                                   # string literal, aninhada
            nivel = 0
            while True:
                if i >= n:
                    raise ValueError('string literal sem fim')
                b = c[i:i + 1]
                if b == b'\\':
                    i += 2
                    continue
                if b == b'(':
                    nivel += 1
                elif b == b')':
                    nivel -= 1
                    if nivel == 0:
                        i += 1
                        break
                i += 1
        elif c[i:i + 2] in (b'<<', b'>>'):
            i += 2
        elif ch == b'<':                                   # string hexadecimal
            j = c.find(b'>', i)
            if j < 0 or not re.fullmatch(rb'[0-9A-Fa-f \t\r\n\x0c\x00]*', c[i + 1:j]):
                raise ValueError('string hexadecimal inválida')
            i = j + 1
        elif ch in b'[]{}':
            i += 1
        elif ch in b')>':
            raise ValueError('delimitador %r solto' % ch)
        else:                                              # nome, número ou operador
            j = i + 1
            while j < n and c[j:j + 1] not in _WS and c[j:j + 1] not in _DELIM:
                j += 1
            tok = c[i:j]
            i = j
            if ch == b'/' or re.fullmatch(rb'[+-]?(\d+\.?\d*|\.\d+)', tok) \
                    or tok in (b'true', b'false', b'null'):
                continue
            yield tok
            if tok == b'BI':
                i = _fim_imagem_inline(c, i)


_COMPONENTES = {b'G': 1, b'DeviceGray': 1, b'RGB': 3, b'DeviceRGB': 3,
                b'CMYK': 4, b'DeviceCMYK': 4, b'I': 1, b'Indexed': 1}


def _tamanho_imagem_inline(cab):
    """Bytes dos dados de uma imagem inline sem filtro, pelas dimensões.

    None se não dá para saber com certeza: filtro binário, espaço de cor por
    nome de recurso, parâmetro ausente ou indireto.
    """
    pares = dict(re.findall(rb'/(\w+)\s*(\[[^\]]*\]|/\w+|[-+\d.]+|true|false)', cab))
    if pares.get(b'F', pares.get(b'Filter')) is not None:
        return None
    try:
        w = int(pares.get(b'W', pares.get(b'Width')))
        h = int(pares.get(b'H', pares.get(b'Height')))
    except (TypeError, ValueError):
        return None
    if pares.get(b'IM', pares.get(b'ImageMask')) == b'true':
        comp, bpc = 1, 1
    else:
        cs = pares.get(b'CS', pares.get(b'ColorSpace')) or b''
        if cs[:1] == b'[':                  # [/I base hival lookup]: um componente
            nome = re.match(rb'\[\s*/(\w+)', cs)
            cs = b'/' + nome.group(1) if nome else b''
        comp = _COMPONENTES.get(cs[1:]) if cs[:1] == b'/' else None
        try:
            bpc = int(pares.get(b'BPC', pares.get(b'BitsPerComponent')))
        except (TypeError, ValueError):
            return None
        if comp is None or bpc not in (1, 2, 4, 8, 16):
            return None
    return (w * comp * bpc + 7) // 8 * h


def _fim_imagem_inline(c, i):
    """Pula o dicionário e os dados de uma imagem inline; devolve o índice
    depois do `EI`.

    Os dados são binários e podem conter `EI` cercado de espaço; presumir que
    o primeiro termina a imagem é adivinhar. O tamanho tem de ser conhecido:
    `/L` ou `/Length` (PDF 2.0), as dimensões de uma imagem sem filtro, ou o
    marcador de fim de um filtro ASCII (`>` do ASCIIHex, `~>` do ASCII85).
    Fora disso a imagem é ambígua, e a página é recusada.
    """
    ws = re.escape(_WS)
    a = re.compile(rb'(?:^|[' + ws + rb'])ID[' + ws + rb']').search(c, i)
    if a is None:
        raise ValueError('imagem inline sem ID')
    cab = c[i:a.start()]
    ini = a.end()
    fim = None
    tam = re.search(rb'/(?:L|Length)\s+(\d+)', cab)
    filtro = re.search(rb'/(?:F|Filter)\s*(/\w+|\[[^\]]*\])', cab)
    if tam:
        fim = ini + int(tam.group(1))
    elif filtro is None:
        n = _tamanho_imagem_inline(cab)
        if n is not None:
            fim = ini + n
    elif filtro.group(1) in (b'/AHx', b'/ASCIIHexDecode'):
        j = c.find(b'>', ini)
        fim = None if j < 0 else j + 1
    elif filtro.group(1) in (b'/A85', b'/ASCII85Decode'):
        j = c.find(b'~>', ini)
        fim = None if j < 0 else j + 2
    if fim is None:
        raise ValueError('imagem inline de tamanho ambíguo (filtro binário sem /L)')
    e = re.compile(rb'[' + ws + rb']*EI(?=[' + ws + rb']|$)').match(c, fim)
    if e is None:
        raise ValueError('imagem inline que não termina em EI no tamanho esperado')
    return e.end()


def q_equilibrado(conteudo):
    """O conteúdo da página fecha todo `q` que abre, e não fecha nenhum que não
    abriu? Os dois desequilíbrios quebram o envoltório `q … Q`: `Q` a mais
    desfaz o `q` do carimbo; `q` a mais faz o `Q` do carimbo fechar o estado
    da página, e o desenho sai com a matriz e as cores que ela deixou."""
    try:
        nivel = 0
        for op in operadores(conteudo):
            if op == b'q':
                nivel += 1
            elif op == b'Q':
                nivel -= 1
                if nivel < 0:
                    return 'Q sem q'
        return None if nivel == 0 else 'q sem Q'
    except ValueError as e:
        return 'conteúdo que a referência não interpreta (%s)' % e


# ──────────────────────────────── opções ──────────────────────────────────────
PADRAO = {
    'placement': 'last_page',
    'position': None,
    'appearance.layout': None,
    'appearance.language': None,
    'appearance.title': 'Carimbo de integridade',
    'appearance.font': 'Helvetica',
    'appearance.font_size': D(8),
    'appearance.show_date': True,
    'appearance.show_size': True,
    'appearance.show_full_hash': False,
    'appearance.border': True,
    'qr.enabled': False,
    'qr.size': D(20),
    'qr.url': None,
}
NUMERO = (int, float, decimal.Decimal)
TIPOS = {
    'placement': str, 'appearance.layout': str, 'appearance.language': str, 'appearance.title': str,
    'appearance.font': str,
    'appearance.font_size': NUMERO, 'appearance.show_date': bool,
    'appearance.show_size': bool, 'appearance.show_full_hash': bool,
    'appearance.border': bool, 'qr.enabled': bool, 'qr.size': NUMERO,
    'qr.url': str, 'position.x': NUMERO, 'position.y': NUMERO,
    'position.unit': str, 'date': str,
}
GRUPOS = ('appearance', 'qr', 'position')


def data_valida(s, ms=False):
    """AAAA-MM-DDTHH:MI:SSZ (formato 1) ou AAAA-MM-DDTHH:MI:SS.sssZ (formato
    2, milissegundos), com componentes que existem no calendário."""
    m = re.fullmatch(r'(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)'
                     + (r'\.\d{3}Z' if ms else 'Z'), s)
    if m is None:
        return False
    try:
        datetime.datetime(*(int(x) for x in m.groups()))
    except ValueError:
        return False
    return True


def opcoes(op):
    """p_options -> dicionário plano validado. Recusa o que não conhece.

    Os números saem daqui já arredondados por `q2`: desenho, `/Params` e
    canônica usam o mesmo valor, na emissão e na reconstrução.
    """
    op = {} if op is None else op
    plano = {}

    def achata(prefixo, d):
        if not isinstance(d, dict):
            erro(-20901, '%s deveria ser objeto' % (prefixo or 'p_options'))
        for k, v in d.items():
            nome = (prefixo + '.' + k) if prefixo else k
            if isinstance(v, dict):
                # só os três grupos são objetos; vazio ou não, outro nome é
                # propriedade desconhecida
                if prefixo or k not in GRUPOS:
                    erro(-20901, 'opção desconhecida: %s' % nome)
                achata(nome, v)
            else:
                plano[nome] = v
    achata('', op)
    for k, v in plano.items():
        if k not in TIPOS:
            erro(-20901, 'opção desconhecida: %s' % k)
        if TIPOS[k] is NUMERO:
            if isinstance(v, bool) or not isinstance(v, NUMERO):
                erro(-20901, '%s deveria ser número' % k)
            try:
                plano[k] = q2(v)
            except (ValueError, decimal.InvalidOperation):
                erro(-20901, '%s não é um número finito' % k)
        elif not isinstance(v, TIPOS[k]):
            erro(-20901, '%s com tipo errado' % k)
    o = dict(PADRAO)
    for k in PADRAO:
        if k in plano:
            o[k] = plano[k]
    if o['placement'] not in ('last_page', 'new_page'):
        erro(-20901, 'placement deve ser last_page ou new_page')
    if o['appearance.layout'] is not None:
        _layout(o, plano)
    elif 'appearance.language' in plano:
        erro(-20901, 'appearance.language só existe com appearance.layout')
    for k in ('appearance.title',):
        winansi(o[k])                          # recusa com -20901 o que não é WinAnsi
    if o['appearance.font'] != 'Helvetica':
        erro(-20901, 'o formato 1 só tem a Helvetica')
    if not 4 <= o['appearance.font_size'] <= 24:
        erro(-20901, 'font_size fora de 4..24')
    if not 10 <= o['qr.size'] <= 100:
        erro(-20901, 'qr.size fora de 10..100 mm')
    if 'position.x' in plano or 'position.y' in plano or 'position.unit' in plano:
        if plano.get('position.unit', 'mm') != 'mm':
            erro(-20901, 'position.unit só aceita mm')
        if 'position.x' not in plano or 'position.y' not in plano:
            erro(-20901, 'position exige x e y')
        o['position'] = (plano['position.x'], plano['position.y'])
        if o['position'][0] < 0 or o['position'][1] < 0:
            erro(-20901, 'position fora da página')
    if 'date' in plano:
        d = plano['date']
        if o['appearance.layout'] is not None:
            # formato 2: milissegundos; sem eles, .000; mais casas, recusa --
            # nunca arredondar em silêncio
            if re.fullmatch(r'.{19}Z', d):
                d = d[:19] + '.000Z'
            if not data_valida(d, ms=True):
                erro(-20901, 'date deve ser AAAA-MM-DDTHH:MI:SSZ ou AAAA-MM-DDTHH:MI:SS.sssZ')
        elif not data_valida(d):
            erro(-20901, 'date deve ser uma data válida AAAA-MM-DDTHH:MI:SSZ')
        o['date'] = d
    return o


def _layout(o, plano):
    """Formato 2: o nível visual decide quadro e QR. O que for explícito e
    contradisser o layout é recusado (-20901), nunca corrigido em silêncio."""
    lay = o['appearance.layout']
    if lay not in LAYOUTS:
        erro(-20901, 'appearance.layout deve ser minimal, compact ou complete')
    quadro, qr = lay != 'minimal', lay == 'complete'
    if plano.get('appearance.border', quadro) != quadro:
        erro(-20901, 'appearance.border contradiz o layout %s' % lay)
    if plano.get('qr.enabled', qr) != qr:
        erro(-20901, 'qr.enabled contradiz o layout %s' % lay)
    if not qr and ('qr.url' in plano or 'qr.size' in plano):
        erro(-20901, 'o layout %s não tem QR Code' % lay)
    if lay == 'minimal' and 'appearance.title' in plano:
        erro(-20901, 'o layout minimal não tem título')
    o['appearance.border'], o['qr.enabled'] = quadro, qr
    lang = o['appearance.language'] = plano.get('appearance.language', 'pt-BR')
    if lang not in ROTULOS:
        erro(-20901, 'appearance.language deve ser pt-BR ou en')
    if 'appearance.title' not in plano:
        o['appearance.title'] = ROTULOS[lang]['titulo']
    # formato 2: o SHA-256 inteiro, que é o que se confere; abreviado só pedido
    if 'appearance.show_full_hash' not in plano:
        o['appearance.show_full_hash'] = True
    # nos layouts o tamanho só aparece se pedido: o padrão é a data
    if 'appearance.show_size' not in plano:
        o['appearance.show_size'] = False


def formato(o):
    return 1 if o.get('appearance.layout') is None else 2


def params(o):
    """As opções efetivas, como entram no /Params e na canônica."""
    p = {k: v for k, v in o.items() if k not in ('position', 'date') and v is not None}
    if o.get('appearance.layout') in ('minimal', 'compact'):
        del p['qr.size']                 # formato 2 sem QR: tamanho de QR não existe
    if o.get('appearance.layout') == 'minimal':
        del p['appearance.title']        # nem título
    if o['position'] is not None:
        p['position.x'], p['position.y'] = o['position']
    return p


def texto_param(v):
    if isinstance(v, bool):
        return 'true' if v else 'false'
    if isinstance(v, NUMERO):
        return num(v)
    return v


def params_pdf(p):
    ents = []
    for k in sorted(p):
        v = p[k]
        ents.append((k.encode(), literal_pdf(v) if isinstance(v, str)
                     else texto_param(v).encode()))
    return dicionario(ents)


def params_de_pdf(txt):
    out = {}
    for k, v in entradas(txt):
        nome = k.decode()
        if v[:1] == b'(':
            out[nome] = ler_literal(v)
        elif v in (b'true', b'false'):
            out[nome] = v == b'true'
        else:
            if not re.fullmatch(rb'-?\d+(\.\d{1,2})?', v):
                raise ValueError('número fora do formato 1: %r' % v)
            out[nome] = D(v.decode('ascii'))
    return out


def opcoes_de_params(p):
    o = dict(PADRAO)
    o['qr.url'] = None
    for k, v in p.items():
        if k in o:
            o[k] = v
    if 'position.x' in p:
        o['position'] = (p['position.x'], p['position.y'])
    return o


# ─────────────────────────────── canônica ─────────────────────────────────────
def canonica(v, alg, tam, hsh, data, p):
    """A mensagem que o MAC autentica, sem o original (que vai depois)."""
    campos = [('V', str(v)), ('Alg', alg), ('Len', str(tam)), ('Hash', hsh),
              ('Date', data)]
    campos += [(k, texto_param(p[k])) for k in sorted(p)]
    out = b''
    for nome, val in campos:
        b = val.encode('utf-8')
        out += nome.encode() + b':' + str(len(b)).encode() + b':' + b
    return out


def mac(chave, msg, original):
    return hmac.new(chave, msg + original, hashlib.sha256).hexdigest()


# ─────────────────────────────── desenho ──────────────────────────────────────
_LARG = None


_TABS = {}


def largura(texto, corpo, negrito=False, fonte=None):
    """Largura do texto em pt: Helvetica, ou a fonte 'b' (negrito) ou 'c'
    (Courier) dos segmentos do formato 2."""
    global _LARG
    if not _TABS:
        import font_reference
        _TABS.update({'n': font_reference.larguras('Helvetica'),
                      'b': font_reference.larguras('Helveticab'),
                      # Courier-Bold: a mesma largura nominal da Courier,
                      # 600 em todo caractere
                      'c': font_reference.larguras('Courier')})
        _LARG = _TABS['n']
    tab = _TABS[fonte or ('b' if negrito else 'n')]
    return D(sum(tab[c] for c in texto.encode('cp1252'))) * corpo / 1000


def largura_linha(linha, corpo, negrito=False):
    if isinstance(linha, str):                       # formato 1
        return largura(linha, corpo, negrito)
    return sum((largura(t, corpo, fonte=f) for t, f in linha), D(0))


def _linhas_layout(o, nivel, h, tam, data):
    """Formato 2: cada linha é uma lista de segmentos (texto, fonte), com a
    fonte 'n' (Helvetica), 'b' (Helvetica-Bold, o título) ou 'c' (Courier-Bold,
    o hash). O hash sai em MAIÚSCULAS e em Courier-Bold, inteiro, sem espaço nem
    quebra: é texto selecionável, num objeto de texto só com o resto da linha.
    A data vai com milissegundos, em UTC; o separador é o ponto de lista."""
    lay = o['appearance.layout']
    rot = ROTULOS[o['appearance.language']]
    sep = ' \u2022 '
    H = h.upper()
    quando = []
    if o['appearance.show_date']:
        quando.append(data[:10] + ' ' + data[11:23] + ' UTC')
    if o['appearance.show_size']:
        quando.append('%d bytes' % tam)
    quando = sep.join(quando)
    alg = 'SHA-256' if nivel == 'A' else 'HMAC-SHA256'
    if lay == 'minimal':
        lin = [(('' if nivel == 'A' else alg + sep) + 'SHA-256: ', 'n'), (H, 'c')]
        if quando:
            lin.append((sep + quando, 'n'))
        return [lin]
    if lay == 'compact':
        out = [[(o['appearance.title'] + ('' if nivel == 'A' else sep + alg), 'b')],
               [('SHA-256: ', 'n'), (H, 'c')]]
    else:
        out = [[(o['appearance.title'], 'b')], [(rot['alg'] + alg, 'n')],
               [('SHA-256: ', 'n'), (H, 'c')]]
    if quando:
        out.append([((rot['emitido'] if o['appearance.show_date'] else '') + quando, 'n')])
    return out


def titulo_negrito(o):
    """Formato 2, compact e complete: o título sai em Helvetica-Bold."""
    return o.get('appearance.layout') in ('compact', 'complete')


def linhas(o, nivel, hsh, tam, data):
    h = hsh if o['appearance.show_full_hash'] else hsh[:8] + '\u2026' + hsh[-8:]
    if o.get('appearance.layout') is not None:
        return _linhas_layout(o, nivel, h, tam, data)
    out = [o['appearance.title'],
           ('SHA-256 ' if nivel == 'A' else 'HMAC-SHA256 \u00b7 SHA-256 ') + h]
    meta = []
    if o['appearance.show_size']:
        meta.append('%d bytes' % tam)
    if o['appearance.show_date']:
        meta.append(data[:10] + ' ' + data[11:16] + ' UTC')
    if meta:
        out.append(' \u00b7 '.join(meta))
    return out


def desenho(o, nivel, hsh, tam, data, larg_vis, alt_vis, matriz, fonte=NOME_FONTE,
            fonte_b=None, fonte_c=None):
    """O fluxo de conteúdo do carimbo, no formato 1. Toda conta em Decimal."""
    corpo = dec(o['appearance.font_size'])
    entre = corpo * D('1.25')
    pad = 2 * MM
    ls = linhas(o, nivel, hsh, tam, data)
    neg = titulo_negrito(o)
    larg_txt = max(largura_linha(t, corpo, neg and i == 0) for i, t in enumerate(ls))
    alt_txt = entre * (len(ls) - 1) + corpo
    qr_lado = dec(o['qr.size']) * MM if o['qr.enabled'] else D(0)
    larg = pad + larg_txt + pad + (qr_lado + pad if qr_lado else 0)
    alt = max(alt_txt, qr_lado) + 2 * pad
    if o['position'] is not None:
        s, topo = dec(o['position'][0]) * MM, alt_vis - dec(o['position'][1]) * MM
    else:
        s, topo = 10 * MM, 10 * MM + alt
    base = topo - alt
    # Sem detecção de área livre: o espaço é de quem gera o documento. Mas um
    # carimbo que sai da área visível não é carimbo -- é configuração inválida.
    if s < 0 or base < 0 or s + larg > larg_vis or topo > alt_vis:
        erro(-20901, 'o carimbo (%s x %s pt em %s, %s) não cabe na área visível '
             '(%s x %s pt)' % (num(larg), num(alt), num(s), num(base),
                               num(larg_vis), num(alt_vis)))
    ops = [b'q', b' '.join(num(x).encode() for x in matriz) + b' cm',
           b'0 g 0 G']
    if o['appearance.border']:
        ops.append(b'0.5 w ' + b' '.join(num(x).encode() for x in (s, base, larg, alt)) + b' re S')
    y = topo - pad - corpo
    if o.get('appearance.layout') is not None:
        # formato 2: texto e QR centrados entre si na altura do quadro
        y -= (alt - 2 * pad - alt_txt) / 2
    nomes = {'n': fonte, 'b': fonte_b, 'c': fonte_c}
    for i, t in enumerate(ls):
        if isinstance(t, str):                       # formato 1
            f = fonte_b if neg and i == 0 else fonte
            ops.append(b'BT /' + f + b' ' + num(corpo).encode() + b' Tf ' +
                       num(s + pad).encode() + b' ' + num(y).encode() + b' Td (' +
                       winansi(t) + b') Tj ET')
        else:
            # formato 2: os segmentos num objeto de texto só, trocando a fonte
            # com Tf; o texto continua de onde o anterior parou
            op = b'BT'
            for k, (txt, f) in enumerate(t):
                op += b' /' + nomes[f] + b' ' + num(corpo).encode() + b' Tf'
                if k == 0:
                    op += b' ' + num(s + pad).encode() + b' ' + num(y).encode() + b' Td'
                op += b' (' + winansi(txt) + b') Tj'
            ops.append(op + b' ET')
        y -= entre
    if qr_lado:
        conteudo = (o['qr.url'] or '{hash}').replace('{hash}', hsh)
        mat, _, _ = make_qr(conteudo, 'M')
        n = len(mat)
        mod = qr_lado / (n + 8)
        x0 = s + larg - pad - qr_lado + 4 * mod
        y0 = base + pad + 4 * mod
        if o.get('appearance.layout') is not None:
            y0 += (alt - 2 * pad - qr_lado) / 2
        for r in range(n):
            c = 0
            while c < n:
                if mat[r][c]:
                    c0 = c
                    while c < n and mat[r][c]:
                        c += 1
                    ops.append(b' '.join(num(v).encode() for v in (
                        x0 + c0 * mod, y0 + (n - 1 - r) * mod, (c - c0) * mod, mod)) + b' re')
                else:
                    c += 1
        ops.append(b'f')
    ops.append(b'Q')
    return b'\n'.join(ops) + b'\n'


def matriz_visivel(caixa, rot):
    """cm que leva o sistema da página como o leitor a vê para o espaço do usuário."""
    x0, y0, x1, y1 = caixa
    rot = int(rot) % 360
    if rot == 90:
        return (0, 1, -1, 0, x1, y0), (y1 - y0, x1 - x0)
    if rot == 180:
        return (-1, 0, 0, -1, x1, y1), (x1 - x0, y1 - y0)
    if rot == 270:
        return (0, -1, 1, 0, x0, y1), (y1 - y0, x1 - x0)
    return (1, 0, 0, 1, x0, y0), (x1 - x0, y1 - y0)


# ─────────────────────────────── revisão ──────────────────────────────────────
def _stream(corpo):
    return b'<</Length ' + str(len(corpo)).encode() + b'>>stream\n' + corpo + b'\nendstream'


def revisao(doc, o, nivel, hsh, mac_hex, data):
    """Os bytes da revisão do carimbo, no formato 1. Determinístico."""
    d = doc.dados
    cat, raiz, pags = doc.paginas()
    if not pags:
        erro(-20906, 'PDF sem páginas')
    tam = len(d)
    size = int(valor(doc.trailer, b'Size'))
    prox = [size]

    def novo():
        prox[0] += 1
        return prox[0] - 1

    n_q, n_Q, n_stamp, n_font, n_dic = novo(), novo(), novo(), novo(), novo()
    # formato 2, compact e complete: a Helvetica-Bold do título, depois dos
    # objetos do formato 1 -- o formato 1 não aloca nada a mais
    n_fontb = novo() if titulo_negrito(o) else None
    # formato 2: a Courier-Bold do hash, em todos os layouts
    n_fontc = novo() if formato(o) == 2 else None
    alg = b'/SHA256' if nivel == 'A' else b'/HMAC-SHA256'
    p = params(o)
    dic = [(b'V', str(formato(o)).encode()), (b'Alg', alg), (b'Len', str(tam).encode()),
           (b'Hash', literal_pdf(hsh))]
    if nivel == 'B':
        dic.append((b'MAC', literal_pdf(mac_hex)))
    dic += [(b'Date', literal_pdf(data)), (b'Params', params_pdf(p))]
    fonte = b'<</Type/Font/Subtype/Type1/BaseFont/Helvetica/Encoding/WinAnsiEncoding>>'

    objs = {}                                   # oid -> corpo, existentes e novos
    if o['placement'] == 'new_page':
        oid_pag, ents_ult, h = pags[-1]
        caixa = _caixa(doc, h.get(b'CropBox') or h.get(b'MediaBox') or b'[0 0 595 842]')
        matriz, (lv, av) = matriz_visivel(caixa, 0)
        n_pag = novo()
        objs[n_pag] = dicionario([
            (b'Type', b'/Page'), (b'Parent', b'%d %d R' % (raiz, doc.gen[raiz])),
            (b'MediaBox', b'[' + b' '.join(num(x).encode() for x in caixa) + b']'),
            (b'Resources', b'<</Font<</' + NOME_FONTE + b' %d 0 R' % n_font +
             (b'/' + NOME_FONTE + b'B %d 0 R' % n_fontb if n_fontb else b'') +
             (b'/' + NOME_FONTE + b'C %d 0 R' % n_fontc if n_fontc else b'') + b'>>>>'),
            (b'Contents', b'%d 0 R' % n_stamp)])
        r_ents = entradas(doc.obj(raiz))
        # /Kids e /Count podem ser indiretos: a nova versão da raiz os escreve
        # diretos, com a página nova no fim
        lista = kids(doc, r_ents) + [n_pag]
        troca(r_ents, b'Kids', b'[' + b' '.join(
            b'%d %d R' % (k, doc.gen.get(k, 0)) if k < size else b'%d 0 R' % k
            for k in lista) + b']')
        troca(r_ents, b'Count', num(numero(doc, valor(r_ents, b'Count') or b'0') + 1).encode())
        objs[raiz] = dicionario(r_ents)
        objs[n_q] = _stream(b'q')
        objs[n_Q] = _stream(b'Q')
        nome_fonte = NOME_FONTE
        nome_b = NOME_FONTE + b'B'
        nome_c = NOME_FONTE + b'C'
    else:
        oid_pag, ents, h = pags[-1]
        oids_cont = fluxos_conteudo(doc, ents)
        problema = q_equilibrado(_conteudo(doc, oids_cont))
        if problema:
            erro(-20906, 'conteúdo da página: %s' % problema)
        caixa = _caixa(doc, h.get(b'CropBox') or h.get(b'MediaBox') or b'[0 0 595 842]')
        rot = numero(doc, h.get(b'Rotate', b'0'))
        if rot % 90:
            erro(-20903, '/Rotate que não é múltiplo de 90')
        matriz, (lv, av) = matriz_visivel(caixa, int(rot))
        ents = list(ents)
        for k in (b'MediaBox', b'CropBox', b'Rotate'):
            if valor(ents, k) is None and k in h:
                ents.append((k, h[k]))
        res = entradas(doc.resolve(h.get(b'Resources', b'<<>>')))
        fontes = valor(res, b'Font')
        f_ents = entradas(doc.resolve(fontes)) if fontes is not None else []
        # nome livre, determinístico: PLFPDFStampF, PLFPDFStampF1, PLFPDFStampF2…
        # comparado já com os #xx desfeitos, que /A#42 e /AB são o mesmo nome
        usados = {nome_pdf(k) for k, _ in f_ents}
        nome_fonte, i = NOME_FONTE, 0
        while nome_fonte in usados:
            i += 1
            nome_fonte = NOME_FONTE + str(i).encode()
        f_ents.append((nome_fonte, b'%d 0 R' % n_font))
        nome_b = None
        if n_fontb:
            usados.add(nome_fonte)
            nome_b, i = NOME_FONTE + b'B', 0
            while nome_b in usados:
                i += 1
                nome_b = NOME_FONTE + b'B' + str(i).encode()
            f_ents.append((nome_b, b'%d 0 R' % n_fontb))
        nome_c = None
        if n_fontc:
            usados.update({nome_fonte, nome_b})
            nome_c, i = NOME_FONTE + b'C', 0
            while nome_c in usados:
                i += 1
                nome_c = NOME_FONTE + b'C' + str(i).encode()
            f_ents.append((nome_c, b'%d 0 R' % n_fontc))
        troca(res, b'Font', dicionario(f_ents))
        troca(ents, b'Resources', dicionario(res))
        # o /Contents é reescrito sempre como array direto dos fluxos, seja ele
        # uma referência a fluxo, um array, ou uma referência a um array
        meio = b' '.join(b'%d %d R' % (oid, doc.gen.get(oid, 0)) for oid in oids_cont)
        troca(ents, b'Contents', b'[%d 0 R ' % n_q + (meio + b' ' if meio else b'') +
              b'%d 0 R %d 0 R]' % (n_Q, n_stamp))
        objs[oid_pag] = dicionario(ents)
        objs[n_q] = _stream(b'q')
        objs[n_Q] = _stream(b'Q')

    objs[n_stamp] = _stream(desenho(o, nivel, hsh, tam, data, lv, av, matriz, nome_fonte,
                                    nome_b, nome_c))
    objs[n_font] = fonte
    if n_fontb:
        objs[n_fontb] = fonte.replace(b'/Helvetica/', b'/Helvetica-Bold/')
    if n_fontc:
        objs[n_fontc] = fonte.replace(b'/Helvetica/', b'/Courier-Bold/')
    objs[n_dic] = dicionario(dic)
    troca(cat, b'PLFPDF_Carimbo', b'%d 0 R' % n_dic)
    objs[doc.idx.root] = dicionario(cat)

    # Escrita: existentes em ordem crescente, depois os novos em ordem crescente
    existentes = sorted(k for k in objs if k < size)
    novos = sorted(k for k in objs if k >= size)
    out = bytearray(b'' if d.endswith((b'\n', b'\r')) else b'\n')
    offs = {}
    for oid in existentes + novos:
        offs[oid] = tam + len(out)
        g = doc.gen.get(oid, 0) if oid < size else 0
        out += b'%d %d obj\n' % (oid, g) + objs[oid] + b'\nendobj\n'

    tr = [(b'Size', str(prox[0] + (1 if doc.tipo_xref == 'stream' else 0)).encode()),
          (b'Root', b'%d %d R' % (doc.idx.root, doc.gen[doc.idx.root]))]
    for k in (b'Info', b'ID'):
        v = valor(doc.trailer, k)
        if v is not None:
            tr.append((k, v))
    tr.append((b'Prev', str(doc.ultima).encode()))

    if doc.tipo_xref == 'tabela':
        pos_xref = tam + len(out)
        out += b'xref\n'
        for ini, grupo in _faixas(sorted(offs)):
            out += b'%d %d\n' % (ini, len(grupo))
            for oid in grupo:
                g = doc.gen.get(oid, 0) if oid < size else 0
                out += b'%010d %05d n \n' % (offs[oid], g)
        out += b'trailer\n' + dicionario(tr) + b'\n'
    else:
        n_x = prox[0]
        pos_xref = tam + len(out)
        offs[n_x] = pos_xref
        linhas_x, index = b'', []
        for ini, grupo in _faixas(sorted(offs)):
            index += [ini, len(grupo)]
            for oid in grupo:
                g = doc.gen.get(oid, 0) if oid < size else 0
                linhas_x += bytes([1]) + offs[oid].to_bytes(4, 'big') + g.to_bytes(2, 'big')
        xd = [(b'Type', b'/XRef')] + tr + [
            (b'Index', b'[' + b' '.join(str(x).encode() for x in index) + b']'),
            (b'W', b'[1 4 2]'), (b'Length', str(len(linhas_x)).encode())]
        out += b'%d 0 obj\n' % n_x + dicionario(xd) + b'stream\n' + linhas_x + \
            b'\nendstream\nendobj\n'
    out += b'startxref\n' + str(pos_xref).encode() + b'\n%%EOF\n'
    return bytes(out)


def tem_assinatura(doc):
    """O documento declara assinatura digital? Pela estrutura, não pelos bytes.

    Procurar `/ByteRange` no arquivo erra para os dois lados: acusa o PDF que
    só menciona a palavra num texto ou num objeto solto, e não vê a assinatura
    cujo dicionário está dentro de um object stream comprimido. Aqui:
    - `/Perms` no catálogo (DocMDP ou UR3: o documento restringe alteração);
    - `/AcroForm /SigFlags` com o bit 1 (SignaturesExist);
    - um campo `/FT /Sig` com valor `/V`, percorrendo `/Fields` e `/Kids`.
    """
    cat = entradas(doc.obj(doc.idx.root))
    if valor(cat, b'Perms') is not None:
        return True
    af = valor(cat, b'AcroForm')
    if af is None:
        return False
    af = entradas(doc.resolve(af))
    flags = valor(af, b'SigFlags')
    if flags is not None and int(numero(doc, flags)) & 1:
        return True
    # o /FT é herdável: o tipo pode estar no pai e o /V no filho
    pendentes = [(oid, None) for oid in
                 _so_refs(doc.resolve(valor(af, b'Fields') or b'[]'), '/Fields')]
    vistos = set()
    while pendentes:
        oid, ft = pendentes.pop()
        if oid in vistos or len(vistos) > 10000:
            continue
        vistos.add(oid)
        campo = entradas(doc.obj(oid))
        ft = valor(campo, b'FT') or ft
        if ft == b'/Sig' and valor(campo, b'V') is not None:
            return True
        k = valor(campo, b'Kids')
        if k is not None:
            pendentes += [(f, ft) for f in _so_refs(doc.resolve(k), '/Kids')]
    return False


def _faixas(oids):
    grupos = []
    for oid in oids:
        if grupos and grupos[-1][-1] == oid - 1:
            grupos[-1].append(oid)
        else:
            grupos.append([oid])
    return [(g[0], g) for g in grupos]


# ─────────────────────────────── API ──────────────────────────────────────────
def agora(ms=False):
    t = datetime.datetime.now(datetime.timezone.utc)
    if ms:
        return t.strftime('%Y-%m-%dT%H:%M:%S.') + '%03dZ' % (t.microsecond // 1000)
    return t.strftime('%Y-%m-%dT%H:%M:%SZ')


def stamp_pdf(pdf, options=None, key=None):
    """StampPDF. Devolve (pdf_carimbado, info) — o info é o GetStampInfo."""
    if pdf is None or len(pdf) == 0:
        erro(-20900, 'p_pdf nulo ou vazio')
    if key is not None and len(key) < CHAVE_MIN:
        erro(-20902, 'chave com menos de %d bytes' % CHAVE_MIN)
    if len(pdf) > LIMITE:
        erro(-20907, 'PDF acima do limite operacional')
    o = opcoes(options)
    doc = Doc(pdf)                                  # -20904 se cifrado
    try:
        assinado = tem_assinatura(doc)
    except ErroCarimbo:
        raise
    except FALHAS_DE_LEITURA as e:
        erro(-20903, 'estrutura do PDF inválida: %s' % e)
    if assinado:
        erro(-20904, 'PDF assinado digitalmente')
    if doc.hibrido():
        erro(-20906, 'xref híbrida (/XRefStm) não é suportada')
    cat = entradas(doc.obj(doc.idx.root))
    if valor(cat, b'PLFPDF_Carimbo') is not None:
        erro(-20905, 'PDF já carimbado')
    nivel = 'B' if key is not None else 'A'
    data = o.pop('date', None) or agora(formato(o) == 2)
    hsh = hashlib.sha256(pdf).hexdigest()
    p = params(o)
    m = mac(key, canonica(formato(o), 'HMAC-SHA256', len(pdf), hsh, data, p), pdf) \
        if nivel == 'B' else None
    try:
        rev = revisao(doc, o, nivel, hsh, m, data)
    except ErroCarimbo:
        raise
    except FALHAS_DE_LEITURA as e:
        # estrutura que a leitura não esperava: recusa explícita, nunca saída
        erro(-20903, 'estrutura do PDF inválida: %s' % e)
    final = pdf + rev
    info = {'format_version': formato(o), 'level': nivel,
            'algorithm': 'HMAC-SHA256' if nivel == 'B' else 'SHA-256',
            'original_sha256': hsh, 'original_size': len(pdf),
            'final_sha256': hashlib.sha256(final).hexdigest(),
            'final_size': len(final), 'issued_at': data}
    if m:
        info['authentication_tag'] = m
    return final, info


_FECHO = rb'startxref[ \t\r\n\x0c\x00]+(\d+)[ \t\r\n\x0c\x00]+%%EOF(?:\r\n|\r|\n)?'


def cadeia(d):
    """As revisões do arquivo pela cadeia de /Prev, da mais nova para a mais
    antiga: [(offset da xref, 'tabela'|'stream', trailer, fim da revisão)].

    Começa no ÚLTIMO fecho completo `startxref <n> %%EOF` do arquivo; o que
    vier depois dele não é revisão. Cada revisão termina no fecho que vem
    depois da seção dela e aponta para ela -- não em qualquer %%EOF, que pode
    estar dentro de um fluxo ou de uma string.

    Levanta ValueError se a cadeia não se lê.
    """
    fechos = list(re.finditer(_FECHO, d))
    if not fechos:
        raise ValueError('nenhum startxref … %%EOF')
    off = int(fechos[-1].group(1))
    out, vistos = [], set()
    while off is not None:
        if off in vistos or len(vistos) >= X.MAX_SECOES or off >= len(d):
            raise ValueError('cadeia de /Prev inválida')
        vistos.add(off)
        if d[off:off + 4] == b'xref':
            tipo = 'tabela'
            t = d.find(b'trailer', off)
            if t < 0:
                raise ValueError('xref sem trailer em %d' % off)
            tr = d[t + 7:].lstrip()
            ini_tr = len(d) - len(tr)
            trailer = entradas(tr[:_fim_valor(tr, 0)])
            depois = ini_tr + _fim_valor(tr, 0)
        else:
            # o dicionário pelas entradas de topo: a leitura da xref pega o
            # primeiro /Length que aparece, e num /Encrypt direto ele é o
            # tamanho da chave, não o do fluxo
            tipo = 'stream'
            cab = d[off:off + 65536]
            ps = cab.find(b'stream')
            if ps < 0:
                raise ValueError('xref em stream sem stream em %d' % off)
            dic = cab[:ps]
            trailer = entradas(dic[dic.index(b'<<'):])
            if valor(trailer, b'Type') != b'/XRef':
                raise ValueError('objeto em %d não é /Type /XRef' % off)
            tam = valor(trailer, b'Length')
            if tam is None or not re.fullmatch(rb'\d+', tam):
                raise ValueError('xref em stream sem /Length direto em %d' % off)
            ini = off + ps + 6                          # depois de 'stream'
            ini += 2 if d[ini:ini + 2] == b'\r\n' else (1 if d[ini:ini + 1] in b'\r\n' else 0)
            depois = ini + int(tam)
        fecho = next((m for m in fechos if m.start() >= depois and int(m.group(1)) == off),
                     None)
        if fecho is None:
            raise ValueError('revisão em %d sem startxref … %%EOF' % off)
        out.append((off, tipo, trailer, fecho.end()))
        prev = valor(trailer, b'Prev')
        off = int(prev) if prev is not None else None
    return out


def fins_de_revisao(d):
    """Onde termina cada revisão, da mais antiga para a mais nova."""
    return sorted(set(f for _, _, _, f in cadeia(d)))


def _so_espaco(b):
    return not b.strip(b' \t\r\n\x0c\x00')


_HEX64 = re.compile(r'[0-9a-f]{64}')


def dicionario_do_carimbo(dic, ver=FORMATO):
    """Lê e valida o domínio de cada campo do /PLFPDF_Carimbo, formato 1.

    Tudo que não for exatamente o que o StampPDF escreve levanta ValueError,
    e o VerifyStamp devolve INVALID_STAMP -- nunca uma exceção no meio da
    comparação (um /Hash com caractere não ASCII derrubava o compare_digest).
    """
    nomes = [k for k, _ in dic]
    if len(nomes) != len(set(nomes)):
        raise ValueError('campo repetido')
    alg = valor(dic, b'Alg')
    nivel = {b'/SHA256': 'A', b'/HMAC-SHA256': 'B'}.get(alg)
    if nivel is None:
        raise ValueError('/Alg desconhecido')
    esperados = {b'V', b'Alg', b'Len', b'Hash', b'Date', b'Params'} | \
        ({b'MAC'} if nivel == 'B' else set())
    if set(nomes) != esperados:
        raise ValueError('campos do dicionário diferentes dos do formato 1')
    lento = valor(dic, b'Len')
    if not re.fullmatch(rb'[1-9]\d{0,11}', lento):
        raise ValueError('/Len fora do domínio')
    tam = int(lento)
    hsh = ler_literal(valor(dic, b'Hash'))
    if not _HEX64.fullmatch(hsh):
        raise ValueError('/Hash não é SHA-256 em hexadecimal minúsculo')
    data = ler_literal(valor(dic, b'Date'))
    if not data_valida(data, ms=(ver == 2)):
        raise ValueError('/Date inválida')
    m_decl = None
    if nivel == 'B':
        m_decl = ler_literal(valor(dic, b'MAC'))
        if not _HEX64.fullmatch(m_decl):
            raise ValueError('/MAC não é HMAC-SHA256 em hexadecimal minúsculo')
    pars = entradas(valor(dic, b'Params'))
    if len(pars) != len(set(k for k, _ in pars)):
        raise ValueError('parâmetro repetido no /Params')
    p = params_de_pdf(valor(dic, b'Params'))
    # os parâmetros têm de ser os que o StampPDF escreveria: domínio das
    # opções, todas presentes, números já na forma arredondada
    aninhado = {}
    for k, v in p.items():
        if '.' in k:
            g, s = k.split('.', 1)
            aninhado.setdefault(g, {})[s] = v
        else:
            aninhado[k] = v
    try:
        o = opcoes(aninhado)
    except ErroCarimbo as e:
        raise ValueError(str(e))
    if params(o) != p:
        raise ValueError('/Params incompleto ou fora da forma canônica')
    if formato(o) != ver:
        raise ValueError('/V não corresponde ao /Params (layout só no formato 2)')
    return nivel, tam, hsh, data, p, m_decl


def verify_stamp(pdf, key=None, require=None):
    """VerifyStamp. Documento que não confere devolve valid False, sem exceção."""
    if pdf is None or len(pdf) == 0:
        erro(-20900, 'p_pdf nulo ou vazio')
    if require not in (None, 'A', 'B'):
        erro(-20900, "p_require deve ser 'A' ou 'B'")
    if key is not None and len(key) < CHAVE_MIN:
        erro(-20902, 'chave com menos de %d bytes' % CHAVE_MIN)

    def fim(reason, **extra):
        r = {'valid': reason == 'OK', 'reason': reason}
        r.update(extra)
        return r

    # 1. a revisão do carimbo, pela cadeia de /Prev, da mais nova para a mais
    #    antiga. Toda revisão da cadeia tem de se ler: uma que não se lê é
    #    arquivo corrompido, e pular para a anterior daria NO_STAMP a um PDF
    #    carimbado.
    achado = None
    try:
        fins = fins_de_revisao(pdf)
        for f in reversed(fins):
            d = Doc(pdf[:f])
            v = valor(entradas(d.obj(d.idx.root)), b'PLFPDF_Carimbo')
            if v is not None:
                achado = (f, d, v)
                break
    except ErroCarimbo:
        return fim('INVALID_PDF')
    except FALHAS_DE_LEITURA:
        return fim('INVALID_PDF')
    if achado is None:
        # Sem carimbo na cadeia, mas com bytes depois da última revisão
        # completa: o arquivo foi cortado no meio de uma revisão -- a do
        # carimbo, se ele existia. Dizer NO_STAMP afirmaria que nunca houve.
        if not _so_espaco(pdf[fins[-1]:]):
            return fim('TRUNCATED')
        return fim('NO_STAMP')
    f_rev, d_rev, v = achado

    # 2. formato e dicionário
    try:
        dic = entradas(d_rev.obj(ref(v)))
        ver = int(valor(dic, b'V'))
    except FALHAS_DE_LEITURA:
        return fim('INVALID_STAMP')
    if ver not in FORMATOS:
        return fim('UNSUPPORTED_FORMAT', format_version=ver)
    try:
        nivel, tam, hsh, data, p, m_decl = dicionario_do_carimbo(dic, ver)
    except FALHAS_DE_LEITURA:
        return fim('INVALID_STAMP')
    base = {'format_version': ver, 'level': nivel,
            'algorithm': 'HMAC-SHA256' if nivel == 'B' else 'SHA-256',
            'original_sha256': hsh, 'original_size': tam,
            'final_sha256': hashlib.sha256(pdf).hexdigest(),
            'final_size': len(pdf), 'issued_at': data}

    # 3. nível exigido, antes de qualquer conta
    if nivel == 'A' and (require == 'B' or key is not None):
        return fim('INSUFFICIENT_LEVEL', **base)
    if nivel == 'B' and key is None:
        return fim('KEY_REQUIRED', **base)

    # 4. tamanho e %%EOF do original
    original = pdf[:tam]
    if len(pdf) < tam or not re.search(rb'%%EOF[\r\n]*$', original):
        return fim('TRUNCATED', **base)

    # 5. hash do original
    if not hmac.compare_digest(hashlib.sha256(original).hexdigest(), hsh):
        return fim('HASH_MISMATCH', **base)

    # 6. MAC
    if nivel == 'B':
        calc = mac(key, canonica(ver, 'HMAC-SHA256', tam, hsh, data, p), original)
        if not hmac.compare_digest(calc, m_decl):
            return fim('AUTHENTICATION_FAILED', **base)

    # 7. reconstrução, comparada só na extensão da revisão do carimbo
    try:
        rev = revisao(Doc(original), opcoes_de_params(p), nivel, hsh, m_decl, data)
    except FALHAS_DE_LEITURA:
        return fim('STAMP_MODIFIED', **base)
    if pdf[tam:tam + len(rev)] != rev:
        return fim('STAMP_MODIFIED', **base)

    # 8. bytes depois da revisão do carimbo
    if len(pdf) > tam + len(rev):
        return fim('LATER_REVISION', **base)
    return fim('OK', **base)
