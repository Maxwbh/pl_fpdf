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
- a escrita de número (`num`): até duas casas, sem zero à direita, ponto
  decimal;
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
import hashlib
import hmac
import os
import re
import sys

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(AQUI, '..', 'pdfxref_reference'))
sys.path.insert(0, os.path.join(AQUI, '..', 'qr_reference'))
sys.path.insert(0, os.path.join(AQUI, '..', 'font_reference'))
import pdfxref_reference as X                                      # noqa: E402
from qr_reference import make_qr                                   # noqa: E402

FORMATO = 1
MM = 72 / 25.4
CHAVE_MIN = 32
LIMITE = 50 * 1024 * 1024      # provisório: o definitivo sai das medidas no Oracle
NOME_FONTE = b'PLFPDFStampF'

# ─────────────────────────────── erros ────────────────────────────────────────
class ErroCarimbo(Exception):
    """Espelha a faixa -20900..-20909 da HU-06."""
    def __init__(self, codigo, msg):
        super().__init__('ORA%d: %s' % (codigo, msg))
        self.codigo = codigo


def erro(codigo, msg):
    raise ErroCarimbo(codigo, msg)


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
def num(x):
    """Número no formato 1: até duas casas, sem zero à direita, ponto decimal."""
    s = '%.2f' % round(float(x) + 0.0, 2)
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
            i += 1
        return n
    if c == b'[':
        nivel = 0
        while i < n:
            ch = t[i:i + 1]
            if ch == b'(':
                i = _fim_valor(t, i); continue
            if t[i:i + 2] == b'<<':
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


def ref(v):
    r = X.refs(v)
    return r[0] if r else None


# ─────────────────────────────── leitura ──────────────────────────────────────
class Doc(object):
    """O original já indexado, com o que a revisão precisa saber dele."""

    def __init__(self, dados):
        self.dados = dados
        try:
            self.idx = X.indexar(dados)
        except Exception as e:                                      # noqa: BLE001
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
        return X.corpo(self.dados, self.idx, oid)

    def resolve(self, v):
        r = ref(v)
        return self.obj(r) if r is not None else v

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
                for kid in X.refs(valor(ents, b'Kids') or b'[]'):
                    desce(kid, h, profundidade + 1)
            else:
                out.append((oid, ents, h))
        if raiz is not None:
            desce(raiz, {}, 0)
        return cat, raiz, out


def _caixa(doc, v):
    nums = [float(x) for x in re.findall(rb'-?\d+(?:\.\d+)?', doc.resolve(v))]
    return nums[:4]


def _conteudo(doc, ents):
    """Bytes decodificados do /Contents da página."""
    v = valor(ents, b'Contents')
    if v is None:
        return b''
    refs = X.refs(v) if v[:1] == b'[' else [ref(v)]
    out = b''
    for r in refs:
        e = doc.idx.xref.get(r)
        if e is None or e.tipo != 1:
            continue
        dic, dados = X.corpo_do_objeto(doc.dados, e.a)
        out += X.descomprimir(dic, dados) + b'\n'
    return out


def _qQ_equilibrado(conteudo):
    """Q sem q correspondente? Conta os operadores, fora de strings."""
    sem_strings = re.sub(rb'\((?:\\.|[^\\)])*\)', b'()', conteudo)
    nivel = 0
    for tok in re.findall(rb'(?<![^\s\]>)])[qQ](?=[\s\[<(/]|$)', sem_strings):
        nivel += 1 if tok == b'q' else -1
        if nivel < 0:
            return False
    return True


# ──────────────────────────────── opções ──────────────────────────────────────
PADRAO = {
    'placement': 'last_page',
    'position': None,
    'appearance.title': 'Carimbo de integridade',
    'appearance.font': 'Helvetica',
    'appearance.font_size': 8,
    'appearance.show_date': True,
    'appearance.show_size': True,
    'appearance.show_full_hash': False,
    'appearance.border': True,
    'qr.enabled': False,
    'qr.size': 20,
    'qr.url': None,
}
TIPOS = {
    'placement': str, 'appearance.title': str, 'appearance.font': str,
    'appearance.font_size': (int, float), 'appearance.show_date': bool,
    'appearance.show_size': bool, 'appearance.show_full_hash': bool,
    'appearance.border': bool, 'qr.enabled': bool, 'qr.size': (int, float),
    'qr.url': str, 'position.x': (int, float), 'position.y': (int, float),
    'position.unit': str, 'date': str,
}


def opcoes(op):
    """p_options -> dicionário plano validado. Recusa o que não conhece."""
    op = op or {}
    plano = {}

    def achata(prefixo, d):
        if not isinstance(d, dict):
            erro(-20901, '%s deveria ser objeto' % (prefixo or 'p_options'))
        for k, v in d.items():
            nome = (prefixo + '.' + k) if prefixo else k
            if isinstance(v, dict):
                achata(nome, v)
            else:
                plano[nome] = v
    achata('', op)
    for k, v in plano.items():
        if k not in TIPOS:
            erro(-20901, 'opção desconhecida: %s' % k)
        if isinstance(v, bool) and TIPOS[k] in ((int, float),):
            erro(-20901, '%s deveria ser número' % k)
        if not isinstance(v, TIPOS[k]):
            erro(-20901, '%s com tipo errado' % k)
    o = dict(PADRAO)
    for k in PADRAO:
        if k in plano:
            o[k] = plano[k]
    if o['placement'] not in ('last_page', 'new_page'):
        erro(-20901, 'placement deve ser last_page ou new_page')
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
        o['position'] = (float(plano['position.x']), float(plano['position.y']))
    if 'date' in plano:
        if not re.fullmatch(r'\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ', plano['date']):
            erro(-20901, 'date deve ser AAAA-MM-DDTHH:MI:SSZ')
        o['date'] = plano['date']
    return o


def params(o):
    """As opções efetivas, como entram no /Params e na canônica."""
    p = {k: v for k, v in o.items() if k not in ('position', 'date') and v is not None}
    if o['position'] is not None:
        p['position.x'], p['position.y'] = o['position']
    return p


def texto_param(v):
    if isinstance(v, bool):
        return 'true' if v else 'false'
    if isinstance(v, (int, float)):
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
            out[nome] = float(v) if b'.' in v else int(v)
    return out


def opcoes_de_params(p):
    o = dict(PADRAO)
    o['qr.url'] = None
    for k, v in p.items():
        if k in o:
            o[k] = v
    if 'position.x' in p:
        o['position'] = (float(p['position.x']), float(p['position.y']))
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


def largura(texto, corpo):
    global _LARG
    if _LARG is None:
        import font_reference
        _LARG = font_reference.larguras('Helvetica')
    return sum(_LARG[c] for c in texto.encode('cp1252')) * corpo / 1000.0


def linhas(o, nivel, hsh, tam, data):
    h = hsh if o['appearance.show_full_hash'] else hsh[:8] + '\u2026' + hsh[-8:]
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


def desenho(o, nivel, hsh, tam, data, larg_vis, alt_vis, matriz):
    """O fluxo de conteúdo do carimbo, no formato 1."""
    corpo = float(o['appearance.font_size'])
    entre = corpo * 1.25
    pad = 2 * MM
    ls = linhas(o, nivel, hsh, tam, data)
    larg_txt = max(largura(t, corpo) for t in ls)
    alt_txt = entre * (len(ls) - 1) + corpo
    qr_lado = o['qr.size'] * MM if o['qr.enabled'] else 0
    larg = pad + larg_txt + pad + (qr_lado + pad if qr_lado else 0)
    alt = max(alt_txt, qr_lado) + 2 * pad
    if o['position'] is not None:
        s, topo = o['position'][0] * MM, alt_vis - o['position'][1] * MM
    else:
        s, topo = 10 * MM, 10 * MM + alt
    base = topo - alt
    ops = [b'q', b' '.join(num(x).encode() for x in matriz) + b' cm',
           b'0 g 0 G']
    if o['appearance.border']:
        ops.append(b'0.5 w ' + b' '.join(num(x).encode() for x in (s, base, larg, alt)) + b' re S')
    y = topo - pad - corpo
    for t in ls:
        ops.append(b'BT /' + NOME_FONTE + b' ' + num(corpo).encode() + b' Tf ' +
                   num(s + pad).encode() + b' ' + num(y).encode() + b' Td (' +
                   winansi(t) + b') Tj ET')
        y -= entre
    if qr_lado:
        conteudo = (o['qr.url'] or '{hash}').replace('{hash}', hsh)
        mat, _, _ = make_qr(conteudo, 'M')
        n = len(mat)
        mod = qr_lado / (n + 8)
        x0 = s + larg - pad - qr_lado + 4 * mod
        y0 = base + pad + 4 * mod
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
    alg = b'/SHA256' if nivel == 'A' else b'/HMAC-SHA256'
    p = params(o)
    dic = [(b'V', str(FORMATO).encode()), (b'Alg', alg), (b'Len', str(tam).encode()),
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
            (b'Resources', b'<</Font<</' + NOME_FONTE + b' %d 0 R>>>>' % n_font),
            (b'Contents', b'%d 0 R' % n_stamp)])
        r_ents = entradas(doc.obj(raiz))
        kids = valor(r_ents, b'Kids').strip()
        troca(r_ents, b'Kids', kids[:-1].rstrip() + b' %d 0 R]' % n_pag)
        troca(r_ents, b'Count', str(int(valor(r_ents, b'Count')) + 1).encode())
        objs[raiz] = dicionario(r_ents)
        objs[n_q] = _stream(b'q')
        objs[n_Q] = _stream(b'Q')
    else:
        oid_pag, ents, h = pags[-1]
        if not _qQ_equilibrado(_conteudo(doc, ents)):
            erro(-20906, 'conteúdo da página com Q sem q')
        caixa = _caixa(doc, h.get(b'CropBox') or h.get(b'MediaBox') or b'[0 0 595 842]')
        rot = int(h.get(b'Rotate', b'0'))
        matriz, (lv, av) = matriz_visivel(caixa, rot)
        ents = list(ents)
        for k in (b'MediaBox', b'CropBox', b'Rotate'):
            if valor(ents, k) is None and k in h:
                ents.append((k, h[k]))
        res = entradas(doc.resolve(h.get(b'Resources', b'<<>>')))
        fontes = valor(res, b'Font')
        f_ents = entradas(doc.resolve(fontes)) if fontes is not None else []
        f_ents.append((NOME_FONTE, b'%d 0 R' % n_font))
        troca(res, b'Font', dicionario(f_ents))
        troca(ents, b'Resources', dicionario(res))
        cont = valor(ents, b'Contents')
        meio = b'' if cont is None else (cont.strip()[1:-1].strip() if cont[:1] == b'[' else cont)
        troca(ents, b'Contents', b'[%d 0 R ' % n_q + (meio + b' ' if meio else b'') +
              b'%d 0 R %d 0 R]' % (n_Q, n_stamp))
        objs[oid_pag] = dicionario(ents)
        objs[n_q] = _stream(b'q')
        objs[n_Q] = _stream(b'Q')

    objs[n_stamp] = _stream(desenho(o, nivel, hsh, tam, data, lv, av, matriz))
    objs[n_font] = fonte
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


def _faixas(oids):
    grupos = []
    for oid in oids:
        if grupos and grupos[-1][-1] == oid - 1:
            grupos[-1].append(oid)
        else:
            grupos.append([oid])
    return [(g[0], g) for g in grupos]


# ─────────────────────────────── API ──────────────────────────────────────────
def agora():
    return datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')


def stamp_pdf(pdf, options=None, key=None):
    """StampPDF. Devolve (pdf_carimbado, info) — o info é o GetStampInfo."""
    if pdf is None or len(pdf) == 0:
        erro(-20900, 'p_pdf nulo ou vazio')
    if key is not None and len(key) < CHAVE_MIN:
        erro(-20902, 'chave com menos de %d bytes' % CHAVE_MIN)
    if len(pdf) > LIMITE:
        erro(-20907, 'PDF acima do limite operacional')
    o = opcoes(options)
    doc = Doc(pdf)
    if doc.idx.encrypt is not None:
        erro(-20904, 'PDF cifrado')
    if b'/ByteRange' in pdf:
        erro(-20904, 'PDF assinado digitalmente')
    if doc.hibrido():
        erro(-20906, 'xref híbrida (/XRefStm) não é suportada')
    cat = entradas(doc.obj(doc.idx.root))
    if valor(cat, b'PLFPDF_Carimbo') is not None:
        erro(-20905, 'PDF já carimbado')
    nivel = 'B' if key is not None else 'A'
    data = o.pop('date', None) or agora()
    hsh = hashlib.sha256(pdf).hexdigest()
    p = params(o)
    m = mac(key, canonica(FORMATO, 'HMAC-SHA256', len(pdf), hsh, data, p), pdf) \
        if nivel == 'B' else None
    rev = revisao(doc, o, nivel, hsh, m, data)
    final = pdf + rev
    info = {'format_version': FORMATO, 'level': nivel,
            'algorithm': 'HMAC-SHA256' if nivel == 'B' else 'SHA-256',
            'original_sha256': hsh, 'original_size': len(pdf),
            'final_sha256': hashlib.sha256(final).hexdigest(),
            'final_size': len(final), 'issued_at': data}
    if m:
        info['authentication_tag'] = m
    return final, info


def _fins_de_revisao(d):
    """Posições logo depois de cada %%EOF (com a quebra de linha que o segue)."""
    out = []
    for m in re.finditer(rb'%%EOF', d):
        f = m.end()
        if d[f:f + 2] == b'\r\n':
            f += 2
        elif d[f:f + 1] in (b'\n', b'\r'):
            f += 1
        out.append(f)
    return out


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

    # 1. a revisão do carimbo, da mais nova para a mais antiga
    achado = None
    fins = _fins_de_revisao(pdf)
    if not fins:
        return fim('INVALID_PDF')
    for f in reversed(fins):
        try:
            d = Doc(pdf[:f])
            cat = entradas(d.obj(d.idx.root))
        except Exception:                                          # noqa: BLE001
            # a revisão mais nova tem de se ler: se não se lê, o arquivo está
            # corrompido, e pular para a anterior daria NO_STAMP a um PDF
            # carimbado. Só as anteriores podem ser puladas -- um %%EOF dentro
            # de um fluxo binário não é fim de revisão.
            if f == fins[-1]:
                return fim('INVALID_PDF')
            continue
        v = valor(cat, b'PLFPDF_Carimbo')
        if v is not None:
            achado = (f, d, v)
            break
    if achado is None:
        try:
            Doc(pdf)
        except Exception:                                          # noqa: BLE001
            return fim('INVALID_PDF')
        return fim('NO_STAMP')
    f_rev, d_rev, v = achado

    # 2. formato e dicionário
    try:
        dic = entradas(d_rev.obj(ref(v)))
        ver = int(valor(dic, b'V'))
    except Exception:                                              # noqa: BLE001
        return fim('INVALID_STAMP')
    if ver != FORMATO:
        return fim('UNSUPPORTED_FORMAT', format_version=ver)
    try:
        alg = valor(dic, b'Alg')
        nivel = {b'/SHA256': 'A', b'/HMAC-SHA256': 'B'}[alg]
        tam = int(valor(dic, b'Len'))
        hsh = ler_literal(valor(dic, b'Hash'))
        data = ler_literal(valor(dic, b'Date'))
        p = params_de_pdf(valor(dic, b'Params'))
        m_decl = ler_literal(valor(dic, b'MAC')) if nivel == 'B' else None
    except Exception:                                              # noqa: BLE001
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
    except Exception:                                              # noqa: BLE001
        return fim('STAMP_MODIFIED', **base)
    if pdf[tam:tam + len(rev)] != rev:
        return fim('STAMP_MODIFIED', **base)

    # 8. bytes depois da revisão do carimbo
    if len(pdf) > tam + len(rev):
        return fim('LATER_REVISION', **base)
    return fim('OK', **base)
