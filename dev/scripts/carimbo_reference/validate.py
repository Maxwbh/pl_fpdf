# -*- coding: utf-8 -*-
"""
Valida a referência do carimbo de integridade (HU-06, formato 1).

Leitores independentes, cada um pegando uma coisa:

  - **qpdf --check**: a estrutura do arquivo carimbado — xref, offsets,
    objetos. Um offset errado na revisão incremental passa no MuPDF, que
    repara em silêncio, e o qpdf acusa;
  - **MuPDF**: abre, conta páginas, extrai o texto do carimbo e renderiza a
    página como o leitor a vê, inclusive girada;
  - **zxing-cpp**: lê o QR da página renderizada — conteúdo, posição e
    orientação;
  - **hashlib / hmac**: o hash e o MAC.

Os cenários seguem os critérios CA-01 a CA-08 da HU-06.

Uso:  python dev/scripts/carimbo_reference/validate.py
"""
import hashlib
import importlib.util
import os
import re
import shutil
import subprocess
import sys
import tempfile
import warnings

# Módulos e executáveis de que a validação depende, e de onde vem cada um. A
# falta de qualquer um é dita aqui, pelo nome, antes de começar: até a issue
# #23 o matplotlib ausente aparecia como "ORA-20903 PDF malformado" no meio
# dos cenários.
DEPENDENCIAS = [('pymupdf', 'pip install pymupdf'),
                ('zxingcpp', 'pip install zxing-cpp'),
                ('PIL', 'pip install pillow'),
                ('numpy', 'pip install numpy'),
                ('matplotlib', 'pip install matplotlib (larguras das fontes core)'),
                ('reportlab', 'pip install reportlab (tabela WinAnsi)')]
EXECUTAVEIS = [('qpdf', 'apt-get install qpdf'),
               ('openssl', 'apt-get install openssl')]


def dependencias_ausentes():
    """[(nome, como instalar)] do que falta no ambiente."""
    faltam = [(m, c) for m, c in DEPENDENCIAS if importlib.util.find_spec(m) is None]
    faltam += [(e, c) for e, c in EXECUTAVEIS if shutil.which(e) is None]
    return faltam


if __name__ == '__main__' and dependencias_ausentes():
    print('Dependência ausente — a validação não roda sem:')
    for nome, como in dependencias_ausentes():
        print('  %-11s %s' % (nome, como))
    sys.exit(2)

warnings.filterwarnings('ignore')
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy                                                       # noqa: E402
import pymupdf                                                     # noqa: E402
import zxingcpp                                                    # noqa: E402
import carimbo_reference as C                                      # noqa: E402

FALHAS = []
DATA = '2026-12-01T13:08:00Z'
CHAVE = bytes(range(32))


def check(cond, msg):
    print(('  ok    ' if cond else '  FALHA ') + msg)
    if not cond:
        FALHAS.append(msg)


def recusa(codigo, f, *a, **k):
    try:
        f(*a, **k)
    except C.ErroCarimbo as e:
        return e.codigo == codigo
    return False


def pdf_hibrido():
    """O PDF híbrido (tabela clássica + /XRefStm) do validador da xref.

    Construído na hora: as amostras daquela pasta são geradas e ficam fora do
    git, e esta validação não pode depender de outra ter rodado antes.
    """
    import importlib.util
    caminho = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..',
                           'pdfxref_reference', 'validate.py')
    spec = importlib.util.spec_from_file_location('pdfxref_validate', caminho)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    with tempfile.TemporaryDirectory() as d:
        p = os.path.join(d, 'hibrido.pdf')
        mod.monta_pdf_hibrido(p)
        return open(p, 'rb').read()


def qpdf_ok(pdf):
    with tempfile.NamedTemporaryFile(suffix='.pdf', delete=False) as t:
        t.write(pdf)
    r = subprocess.run(['qpdf', '--check', t.name], capture_output=True, text=True)
    os.unlink(t.name)
    return r.returncode == 0 and 'No syntax or stream encoding errors' in r.stdout


def qr_lido(pdf, pagina=-1):
    """(texto, posição relativa (x, y) do centro, orientação) do QR renderizado."""
    d = pymupdf.open(stream=pdf)
    pix = d[pagina].get_pixmap(dpi=200)
    img = numpy.frombuffer(pix.samples, dtype=numpy.uint8).reshape(pix.h, pix.w, pix.n)
    achados = zxingcpp.read_barcodes(img[:, :, :3].copy())
    if not achados:
        return None, None, None
    b = achados[0]
    p = b.position
    cx = (p.top_left.x + p.bottom_right.x) / 2 / pix.w
    cy = (p.top_left.y + p.bottom_right.y) / 2 / pix.h
    return b.text, (cx, cy), b.orientation


# ───────────────────────────── PDFs de teste ──────────────────────────────────
def pdf_classico(paginas=2, rotacao=0, conteudo_extra=b''):
    """PDF de xref clássica, montado à mão: controle total dos bytes."""
    objs = {1: b'<</Type/Catalog/Pages 2 0 R>>',
            3: b'<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>'}
    kids = []
    n = 4
    for i in range(paginas):
        fluxo = b'BT /F1 14 Tf 72 742 Td (Pagina %d) Tj ET\n' % (i + 1)
        if i == paginas - 1:
            fluxo += conteudo_extra
        objs[n] = b'<</Length %d>>stream\n' % len(fluxo) + fluxo + b'\nendstream'
        rot = b'/Rotate %d' % rotacao if rotacao else b''
        objs[n + 1] = (b'<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]' + rot +
                       b'/Resources<</Font<</F1 3 0 R>>>>/Contents %d 0 R>>' % n)
        kids.append(n + 1)
        n += 2
    objs[2] = (b'<</Type/Pages/Count %d/Kids[' % paginas +
               b' '.join(b'%d 0 R' % k for k in kids) + b']>>')
    return montar(objs)


def montar(objs, trailer_extra=b''):
    out = bytearray(b'%PDF-1.7\n%\xe2\xe3\xcf\xd3\n')
    offs = {}
    for oid in sorted(objs):
        offs[oid] = len(out)
        out += b'%d 0 obj\n' % oid + objs[oid] + b'\nendobj\n'
    x = len(out)
    size = max(objs) + 1
    out += b'xref\n0 %d\n0000000000 65535 f \n' % size
    for oid in range(1, size):
        out += (b'%010d 00000 n \n' % offs[oid]) if oid in offs else b'0000000000 65535 f \n'
    out += b'trailer\n<</Size %d/Root 1 0 R%s>>\nstartxref\n%d\n%%%%EOF\n' % (size, trailer_extra, x)
    return bytes(out)


def pdf_assinado(sigflags=b'/SigFlags 3', perms=b''):
    """Um campo de assinatura com valor, como um assinador deixa.

    O /FT fica no campo pai e o /V no filho: o tipo é herdável.
    """
    return montar({1: b'<</Type/Catalog/Pages 2 0 R/AcroForm<</Fields[5 0 R]' + sigflags +
                      b'>>' + perms + b'>>',
                   2: b'<</Type/Pages/Count 1/Kids[3 0 R]>>',
                   3: b'<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]>>',
                   4: b'<</Type/Sig/Filter/Adobe.PPKLite/ByteRange[0 10 20 30]/Contents<00>>>',
                   5: b'<</FT/Sig/T(assinatura)/Kids[6 0 R]>>',
                   6: b'<</Parent 5 0 R/V 4 0 R>>'})


def pdf_herdado():
    """Recursos, MediaBox e Rotate só no nó /Pages."""
    fluxo = b'BT /F1 14 Tf 72 742 Td (Herdado) Tj ET\n'
    return montar({
        1: b'<</Type/Catalog/Pages 2 0 R>>',
        2: b'<</Type/Pages/Count 1/Kids[4 0 R]/MediaBox[0 0 612 792]/Rotate 90'
           b'/Resources<</Font<</F1 3 0 R>>>>>>',
        3: b'<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>',
        4: b'<</Type/Page/Parent 2 0 R/Contents 5 0 R>>',
        5: b'<</Length %d>>stream\n' % len(fluxo) + fluxo + b'\nendstream',
    })


def pdf_xref_stream():
    d = pymupdf.open(stream=pdf_classico())
    return d.tobytes(use_objstms=1, garbage=1)


def pdf_incremental():
    """Um PDF que já chega com uma revisão incremental de outra origem."""
    base = pdf_classico()
    with tempfile.NamedTemporaryFile(suffix='.pdf', delete=False) as t:
        t.write(base)
    d = pymupdf.open(t.name)
    d[0].insert_text((72, 600), 'acrescentado depois')
    d.save(t.name, incremental=True, encryption=0)
    d.close()
    dados = open(t.name, 'rb').read()
    os.unlink(t.name)
    return dados


# ──────────────────────────────── cenários ────────────────────────────────────
def vetores():
    print('Vetores do autoteste (FIPS 180-4 e RFC 4231), a portar para o PL/SQL')
    for msg, esperado in C.VETORES_SHA256:
        check(hashlib.sha256(msg).hexdigest() == esperado,
              'SHA-256 de %d bytes' % len(msg))
    import hmac
    for chave, msg, esperado in C.VETORES_HMAC:
        check(hmac.new(chave, msg, hashlib.sha256).hexdigest() == esperado,
              'HMAC-SHA256, chave de %d bytes' % len(chave))


def ca01():
    print('CA-01 — emissão nível A')
    orig = pdf_classico()
    final, info = C.stamp_pdf(orig, {'date': DATA})
    check(final[:len(orig)] == orig, 'o original sai idêntico, byte a byte')
    check(info['original_sha256'] == hashlib.sha256(orig).hexdigest(),
          '/Hash é o sha256sum do original')
    check(info['final_sha256'] == hashlib.sha256(final).hexdigest(),
          'final_sha256 é o sha256sum do arquivo carimbado')
    check(qpdf_ok(final), 'qpdf --check sem erro')
    d = pymupdf.open(stream=final)
    texto = d[-1].get_text()
    check(d.page_count == 2, 'nenhuma página a mais')
    check('Carimbo de integridade' in texto and info['original_sha256'][:8] in texto,
          'o carimbo aparece na última página')
    caixas = [b['bbox'] for b in d[-1].get_text('dict')['blocks']
              if 'Carimbo' in str(b)]
    check(caixas and caixas[0][3] > d[-1].rect.height * 0.85,
          'no rodapé da página')
    check(C.verify_stamp(final)['reason'] == 'OK', 'VerifyStamp: OK')
    check('authentication_tag' not in info, 'nível A sem authentication_tag')


def ca02():
    print('CA-02 — emissão nível B')
    orig = pdf_classico()
    final, info = C.stamp_pdf(orig, {'date': DATA}, CHAVE)
    check(info['level'] == 'B' and 'authentication_tag' in info, 'nível B com tag')
    check(C.verify_stamp(final, CHAVE)['reason'] == 'OK', 'OK com a chave certa')
    check(CHAVE.hex() not in final.hex() and CHAVE not in final,
          'a chave não vai para o PDF')
    check(recusa(-20902, C.stamp_pdf, orig, None, CHAVE[:31]),
          'chave de 31 bytes: -20902')


def ca03():
    print('CA-03 — alteração')
    orig = pdf_classico()
    final, _ = C.stamp_pdf(orig, {'date': DATA})
    tam = len(orig)

    b = bytearray(final)
    i = b.index(b'Pagina 1')
    b[i] = ord('X')
    check(C.verify_stamp(bytes(b))['reason'] == 'HASH_MISMATCH', 'byte trocado no original')

    h = C.hashlib.sha256(orig).hexdigest()
    b = final.replace(h.encode(), ('0' * 64).encode(), 1)
    check(C.verify_stamp(b)['reason'] == 'HASH_MISMATCH', '/Hash editado')

    b = final[:tam] + final[tam:].replace(b'Carimbo de', b'Carimbo DE', 1)
    check(C.verify_stamp(b)['reason'] == 'STAMP_MODIFIED',
          'texto do carimbo editado só no conteúdo')

    # o retângulo branco: a revisão do carimbo regerada, bem formada, com um
    # retângulo a mais por cima do conteúdo -- é o ataque que a reconstrução
    # existe para pegar
    desenho = C.desenho
    C.desenho = lambda *a: desenho(*a).replace(
        b'0 g 0 G\n', b'0 g 0 G\n1 g 100 100 50 50 re f 0 g\n', 1)
    try:
        h = hashlib.sha256(orig).hexdigest()
        b = orig + C.revisao(C.Doc(orig), C.opcoes({}), 'A', h, None, DATA)
    finally:
        C.desenho = desenho
    check(qpdf_ok(b), 'o arquivo com o retângulo é um PDF bem formado')
    check(C.verify_stamp(b)['reason'] == 'STAMP_MODIFIED',
          'retângulo branco acrescentado na revisão do carimbo')

    # bytes inseridos sem acertar a xref: o arquivo não se lê mais
    rev = final[tam:]
    b = final[:tam] + rev.replace(b'0 g 0 G\n', b'0 g 0 G\n1 g 0 0 9 9 re f\n', 1)
    check(C.verify_stamp(b)['reason'] == 'INVALID_PDF',
          'revisão do carimbo com a xref quebrada: INVALID_PDF, não NO_STAMP')

    # revisão posterior bem formada cujo catálogo NÃO aponta o dicionário
    dc = C.Doc(final)
    obj = b'1 0 obj\n<</Type/Catalog/Pages 2 0 R>>\nendobj\n'
    pos_x = len(final) + len(obj)
    extra = obj + b'xref\n1 1\n%010d 00000 n \ntrailer\n' % len(final) + \
        C.dicionario([(b'Size', C.valor(dc.trailer, b'Size')), (b'Root', b'1 0 R'),
                      (b'Prev', str(dc.ultima).encode())]) + \
        b'\nstartxref\n%d\n%%%%EOF\n' % pos_x
    check(qpdf_ok(final + extra), 'a revisão posterior é um PDF bem formado')
    r = C.verify_stamp(final + extra)['reason']
    check(r == 'LATER_REVISION',
          'revisão posterior que não aponta o dicionário: LATER_REVISION (deu %s)' % r)

    with tempfile.NamedTemporaryFile(suffix='.pdf', delete=False) as t:
        t.write(final)
    d = pymupdf.open(t.name)
    d[0].draw_rect(pymupdf.Rect(10, 10, 50, 50), color=(1, 1, 1), fill=(1, 1, 1))
    d.save(t.name, incremental=True, encryption=0)
    d.close()
    depois = open(t.name, 'rb').read()
    os.unlink(t.name)
    r = C.verify_stamp(depois)['reason']
    check(r == 'LATER_REVISION', 'revisão posterior gravada pelo MuPDF: LATER_REVISION (deu %s)' % r)

    b = final.replace(b'/Len %d' % tam, b'/Len %d' % (tam - 7), 1)
    check(C.verify_stamp(b)['reason'] == 'TRUNCATED', '/Len que não cai no %%EOF: TRUNCATED')


def ca04():
    print('CA-04 — política de autenticação')
    orig = pdf_classico()
    a, _ = C.stamp_pdf(orig, {'date': DATA})
    b, _ = C.stamp_pdf(orig, {'date': DATA}, CHAVE)
    check(C.verify_stamp(a, None, 'B')['reason'] == 'INSUFFICIENT_LEVEL',
          "p_require 'B' sobre nível A, sem chave")
    check(C.verify_stamp(a, CHAVE, 'B')['reason'] == 'INSUFFICIENT_LEVEL',
          "p_require 'B' sobre nível A, com chave")
    check(C.verify_stamp(a, CHAVE)['reason'] == 'INSUFFICIENT_LEVEL',
          'chave sobre carimbo de nível A')
    check(C.verify_stamp(b)['reason'] == 'KEY_REQUIRED', 'nível B sem chave')
    check(C.verify_stamp(b, bytes(32))['reason'] == 'AUTHENTICATION_FAILED',
          'chave errada')
    m = C.mac(CHAVE, b'x', b'y')
    tag = re.search(rb'/MAC \(([0-9a-f]{64})\)', b).group(1)
    check(C.verify_stamp(b.replace(tag, b'0' * 64), CHAVE)['reason'] == 'AUTHENTICATION_FAILED',
          '/MAC editado')
    check(recusa(-20900, C.verify_stamp, a, None, 'C'), "p_require 'C': -20900")

    # o limite do nível A, de propósito: o carimbo regerado com outro texto
    orig_tam = len(orig)
    doc = C.Doc(orig)
    h = hashlib.sha256(orig).hexdigest()
    o = C.opcoes({'appearance': {'title': 'Documento autenticado'}})
    falso_a = orig + C.revisao(doc, o, 'A', h, None, DATA)
    check(C.verify_stamp(falso_a)['reason'] == 'OK',
          'nível A: texto e /Params trocados de forma coerente VALIDAM (é o limite do nível A)')
    tag_b = re.search(rb'/MAC \(([0-9a-f]{64})\)', b).group(1).decode()
    falso_b = orig + C.revisao(C.Doc(orig), o, 'B', h, tag_b, DATA)
    check(C.verify_stamp(falso_b, CHAVE)['reason'] == 'AUTHENTICATION_FAILED',
          'nível B: o mesmo truque dá AUTHENTICATION_FAILED')
    del m, orig_tam


def ca05():
    print('CA-05 — estrutura')
    xs = pdf_xref_stream()
    check(xs[C.Doc(xs).ultima:][:4] != b'xref', 'amostra com xref em stream')
    final, _ = C.stamp_pdf(xs, {'date': DATA})
    check(b'/Type /XRef' in final[len(xs):], 'a revisão usa xref em stream')
    check(qpdf_ok(final), 'xref em stream: qpdf --check sem erro')
    check(C.verify_stamp(final)['reason'] == 'OK', 'xref em stream: OK')

    inc = pdf_incremental()
    check(inc.count(b'%%EOF') >= 2, 'amostra com revisão anterior')
    final, _ = C.stamp_pdf(inc, {'date': DATA})
    check(qpdf_ok(final) and C.verify_stamp(final)['reason'] == 'OK',
          'revisões anteriores aceitas')

    her = pdf_herdado()
    final, info = C.stamp_pdf(her, {'date': DATA, 'qr': {'enabled': True}})
    nova = C.entradas(C.Doc(final).obj(4))
    check(C.valor(nova, b'MediaBox') is not None and C.valor(nova, b'Rotate') == b'90',
          'valores herdados ficam explícitos na página')
    check(qpdf_ok(final) and C.verify_stamp(final)['reason'] == 'OK', 'herdado: OK')


def ca06():
    print('CA-06 — apresentação')
    for rot in (0, 90, 180, 270):
        final, info = C.stamp_pdf(pdf_classico(rotacao=rot),
                                  {'date': DATA, 'qr': {'enabled': True}})
        txt, pos, ori = qr_lido(final)
        check(txt == info['original_sha256'], '/Rotate %d: QR lido com o hash' % rot)
        check(pos is not None and pos[1] > 0.75 and pos[0] < 0.6,
              '/Rotate %d: no rodapé da página vista (%s)' % (rot, pos))
        check(ori == 0, '/Rotate %d: QR na vertical (orientação %s)' % (rot, ori))
        check(qpdf_ok(final) and C.verify_stamp(final)['reason'] == 'OK',
              '/Rotate %d: qpdf e VerifyStamp' % rot)

    sujo = pdf_classico(conteudo_extra=b'2 0 0 2 300 300 cm 0 0 10 10 re W n 1 0 0 rg\n')
    final, info = C.stamp_pdf(sujo, {'date': DATA, 'qr': {'enabled': True}})
    txt, pos, _ = qr_lido(final)
    check(txt == info['original_sha256'] and pos[1] > 0.75,
          'conteúdo terminando com cm e recorte: o carimbo não herda')

    final, info = C.stamp_pdf(pdf_classico(), {'date': DATA, 'placement': 'new_page',
                                               'qr': {'enabled': True}})
    d = pymupdf.open(stream=final)
    txt, _, _ = qr_lido(final)
    check(d.page_count == 3 and txt == info['original_sha256'],
          'página adicional com o carimbo')
    check(qpdf_ok(final) and C.verify_stamp(final)['reason'] == 'OK',
          'página adicional: qpdf e VerifyStamp')

    final, info = C.stamp_pdf(pdf_classico(), {
        'date': DATA, 'position': {'x': 100, 'y': 20, 'unit': 'mm'},
        'qr': {'enabled': True, 'url': 'https://emissor.exemplo/valida?h={hash}'}})
    txt, pos, _ = qr_lido(final)
    check(txt == 'https://emissor.exemplo/valida?h=' + info['original_sha256'],
          'URL com {hash} trocado')
    check(pos[1] < 0.3, 'posição informada respeitada (topo)')


def ca07():
    print('CA-07 — recusas')
    base = pdf_classico()
    check(recusa(-20900, C.stamp_pdf, b''), 'PDF vazio: -20900')
    check(recusa(-20901, C.stamp_pdf, base, {'cor': 'azul'}), 'opção desconhecida: -20901')
    check(recusa(-20901, C.stamp_pdf, base, {'appearance': {'font_size': '8'}}),
          'tipo errado: -20901')
    check(recusa(-20901, C.stamp_pdf, base, {'appearance': {'title': '漢'}}),
          'título fora do WinAnsi: -20901')
    check(recusa(-20903, C.stamp_pdf, b'%PDF-1.7\nlixo\n'), 'malformado: -20903')
    cif = pymupdf.open(stream=base).tobytes(encryption=pymupdf.PDF_ENCRYPT_AES_256,
                                            user_pw='u', owner_pw='o')
    check(recusa(-20904, C.stamp_pdf, cif), 'cifrado: -20904')
    check(recusa(-20904, C.stamp_pdf, pdf_assinado()), 'assinado: -20904')
    ja, _ = C.stamp_pdf(base, {'date': DATA})
    check(recusa(-20905, C.stamp_pdf, ja), 'já carimbado: -20905')
    hib = pdf_hibrido()
    check(recusa(-20906, C.stamp_pdf, hib), 'xref híbrida: -20906')
    vazio = montar({1: b'<</Type/Catalog/Pages 2 0 R>>', 2: b'<</Type/Pages/Count 0/Kids[]>>'})
    check(recusa(-20906, C.stamp_pdf, vazio), 'sem páginas: -20906')
    check(recusa(-20906, C.stamp_pdf, pdf_classico(conteudo_extra=b'Q Q\n')),
          'Q sem q: -20906')


def ca08():
    print('CA-08 — reprodutibilidade e formato')
    orig = pdf_classico()
    a1, _ = C.stamp_pdf(orig, {'date': DATA}, CHAVE)
    os.environ['TZ'] = 'America/Sao_Paulo'
    a2, _ = C.stamp_pdf(orig, {'date': DATA}, CHAVE)
    check(a1 == a2, 'mesmo PDF, data e chave: mesmo arquivo, byte a byte')
    b = a1.replace(b'/V 1/', b'/V 3/', 1)
    check(C.verify_stamp(b, CHAVE)['reason'] == 'UNSUPPORTED_FORMAT', 'formato 3: UNSUPPORTED_FORMAT')
    check(C.verify_stamp(orig)['reason'] == 'NO_STAMP', 'sem carimbo: NO_STAMP')


# ─────────────────── ajustes da homologação (REF-01 a REF-06) ──────────────────
def emite_e_confere(orig, op, rotulo, chave=None):
    """Carimba, confere no qpdf e no VerifyStamp. Devolve o arquivo final."""
    final, _ = C.stamp_pdf(orig, dict({'date': DATA}, **op), chave)
    r = C.verify_stamp(final, chave)['reason']
    check(qpdf_ok(final) and r == 'OK', '%s: qpdf e OK (deu %s)' % (rotulo, r))
    return final


def pagina_unica(conteudo, recursos=b'/Resources<</Font<</F1 3 0 R>>>>', extra=None):
    """Uma página só, com o fluxo de conteúdo dado; `extra` troca objetos."""
    objs = {1: b'<</Type/Catalog/Pages 2 0 R>>',
            2: b'<</Type/Pages/Count 1/Kids[4 0 R]>>',
            3: b'<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>',
            4: b'<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]' + recursos +
               b'/Contents 5 0 R>>',
            5: b'<</Length %d>>stream\n' % len(conteudo) + conteudo + b'\nendstream'}
    objs.update(extra or {})
    return montar({k: v for k, v in objs.items() if v is not None})


def fontes_da_pagina(pdf, pagina=-1):
    d = pymupdf.open(stream=pdf)
    return {f[4] for f in d.get_page_fonts(d.page_count + pagina if pagina < 0 else pagina)}


def ct01():
    print('CT-01 — números fracionários (REF-01)')
    D = C.D
    check(C.num(D('2.675')) == '2.68' and C.num(2.675) == '2.68',
          'meia unidade para longe do zero: 2.675 -> 2.68 (o round do Python dá 2.67)')
    check(C.num(D('-1.005')) == '-1.01' and C.num(D('8.125')) == '8.13'
          and C.num(D('10.0')) == '10' and C.num(D('-0.001')) == '0',
          'negativo, zeros à direita e menos zero')
    op = {'appearance': {'font_size': 8.125}, 'qr': {'enabled': True, 'size': 20.555},
          'position': {'x': 10.005, 'y': 20.125}}
    orig = pdf_classico()
    a = emite_e_confere(orig, op, 'nível A com 8.125, 20.555, 10.005, 20.125')
    b = emite_e_confere(orig, op, 'nível B com os mesmos valores', CHAVE)
    rev = a[len(orig):]
    check(b'/appearance.font_size 8.13' in rev and b'/qr.size 20.56' in rev and
          b'/position.x 10.01' in rev and b'/position.y 20.13' in rev,
          '/Params guarda o valor já arredondado')
    check(b' 8.13 Tf ' in rev and b'8.125' not in rev,
          'o desenho usa o mesmo valor do /Params')
    import decimal
    op_dec = {'appearance': {'font_size': decimal.Decimal('8.125')},
              'qr': {'enabled': True, 'size': decimal.Decimal('20.555')},
              'position': {'x': decimal.Decimal('10.005'), 'y': decimal.Decimal('20.125')}}
    check(C.stamp_pdf(orig, dict(op_dec, date=DATA))[0] == a,
          'número do JSON lido como decimal ou como float: mesmo arquivo')
    texto, _, _ = qr_lido(a)
    check(texto == hashlib.sha256(orig).hexdigest(), 'QR de 20.56 mm lido pelo zxing')


def ct02():
    print('CT-02 — estado gráfico (REF-02)')
    check(recusa(-20906, C.stamp_pdf, pdf_classico(conteudo_extra=b'q 1 0 0 1 50 50 cm\n'),
                 {'date': DATA}), 'q sem Q: -20906')
    check(recusa(-20906, C.stamp_pdf, pdf_classico(conteudo_extra=b'Q\n'), {'date': DATA}),
          'Q sem q: -20906')
    # q e Q que não são operadores: string, string com parêntese aninhado,
    # hexadecimal, nome, comentário e os dados de uma imagem inline
    falsos = (b'BT /F1 9 Tf 72 700 Td (Q q \\) (Q)) Tj <5171> Tj ET\n'
              b'/Q /q 2 MP\n'
              b'% Q Q Q\n'
              b'q 10 0 0 10 100 100 cm BI /W 2 /H 2 /BPC 8 /CS /G ID \x00Q q EI Q\n')
    emite_e_confere(pagina_unica(falsos), {},
                    'q e Q em string, hexadecimal, comentário e imagem inline')
    check(recusa(-20906, C.stamp_pdf, pagina_unica(b'BT (sem fim Tj ET\n'), {'date': DATA}),
          'string sem fim: -20906, recusa explícita')
    check(recusa(-20906, C.stamp_pdf,
                 pagina_unica(b'q BI /W 1 /H 1 /BPC 8 /CS /G ID \x00 Q\n'), {'date': DATA}),
          'imagem inline sem EI: -20906')


def ct03():
    print('CT-03 — %%EOF dentro de conteúdo válido (REF-03)')
    # um fecho falso inteiro dentro do fluxo: startxref, número e %%EOF
    falso = (b'BT /F1 9 Tf 72 700 Td (%%EOF) Tj ET\n'
             b'% startxref\n% 9\n% %%EOF\n')
    orig = pagina_unica(falso)
    check(len(re.findall(rb'%%EOF', orig)) == 3, 'o original tem três %%EOF, um só de verdade')
    check(C.fins_de_revisao(orig) == [len(orig)], 'uma revisão só, terminando no fim do arquivo')
    final = emite_e_confere(orig, {}, 'carimbado com %%EOF falso no conteúdo')
    check(C.fins_de_revisao(final) == [len(orig), len(final)],
          'carimbado: duas revisões, nos dois fechos verdadeiros')
    with tempfile.NamedTemporaryFile(suffix='.pdf', delete=False) as t:
        t.write(final)
    d = pymupdf.open(t.name)
    d[0].insert_text((72, 600), '%%EOF startxref 9 %%EOF')
    d.save(t.name, incremental=True, encryption=0)
    d.close()
    depois = open(t.name, 'rb').read()
    os.unlink(t.name)
    r = C.verify_stamp(depois)['reason']
    check(r == 'LATER_REVISION',
          'revisão posterior com %%EOF no texto: LATER_REVISION (deu ' + r + ')')


def ct04():
    print('CT-04 — estruturas indiretas e nome da fonte (REF-04, REF-06)')
    texto = b'BT /F1 14 Tf 72 742 Td (Indireto) Tj ET\n'
    fluxo = b'<</Length %d>>stream\n' % len(texto) + texto + b'\nendstream'

    # o defeito que nenhum leitor acusava: /Resources direto com referência
    # dentro era trocado pelo dicionário da fonte, e a página perdia a /F1
    final = emite_e_confere(pdf_classico(), {}, '/Resources direto')
    check({'F1', 'PLFPDFStampF'} <= fontes_da_pagina(final),
          'a página carimbada mantém a /F1 e ganha a fonte do carimbo')

    p = pagina_unica(texto, extra={5: b'[6 0 R]', 6: fluxo})
    final = emite_e_confere(p, {}, '/Contents como referência a array')
    check(b'/Contents [7 0 R 6 0 R 8 0 R 9 0 R]' in final[len(p):],
          'o array indireto vira array direto dos fluxos, sem array dentro de array')

    p = pagina_unica(texto, extra={2: b'<</Type/Pages/Count 6 0 R/Kids 7 0 R>>',
                                   6: b'1', 7: b'[4 0 R]'})
    emite_e_confere(p, {}, '/Kids e /Count indiretos, última página')
    final = emite_e_confere(p, {'placement': 'new_page'}, '/Kids e /Count indiretos, new_page')
    check(pymupdf.open(stream=final).page_count == 2, 'new_page: a raiz passa a ter duas')

    p = pagina_unica(texto, recursos=b'/Resources 6 0 R',
                     extra={6: b'<</Font 7 0 R>>', 7: b'<</F1 3 0 R>>'})
    final = emite_e_confere(p, {}, '/Resources e /Font indiretos')
    check({'F1', 'PLFPDFStampF'} <= fontes_da_pagina(final), 'mantém a /F1')

    p = pagina_unica(b'', extra={4: b'<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]>>',
                                 5: None})
    emite_e_confere(p, {}, 'página sem /Contents nem /Resources')

    p = pagina_unica(texto, extra={5: b'[6 0 R 9 0 R]', 6: fluxo})
    check(recusa(-20903, C.stamp_pdf, p, {'date': DATA}),
          '/Contents com referência a objeto inexistente: -20903')

    # colisão: o nome do carimbo e o seguinte já existem, um deles escrito
    # com escape #xx -- é o mesmo nome
    p = pagina_unica(texto, recursos=b'/Resources<</Font<</F1 3 0 R'
                                     b'/PLFPDFStampF 3 0 R/PLFPDF#53tampF1 3 0 R>>>>')
    final = emite_e_confere(p, {}, 'nomes da fonte já usados na página')
    rev = final[len(p):]
    check(b'/PLFPDFStampF2 ' in rev and b'BT /PLFPDFStampF2 ' in rev,
          'o carimbo usa PLFPDFStampF2, o primeiro livre')
    check(rev.count(b'/PLFPDFStampF 3 0 R') == 1 and rev.count(b'/PLFPDF#53tampF1 3 0 R') == 1,
          'as entradas da página ficam como estavam')
    check('Indireto' in pymupdf.open(stream=final)[0].get_text(),
          'o texto original continua com a fonte dele')


def ct05():
    print('CT-05 — opções inválidas (REF-05)')
    orig = pdf_classico()
    casos = [
        ({'foo': {}}, 'propriedade desconhecida com objeto vazio'),
        ({'appearance': {'extra': {}}}, 'objeto dentro de grupo'),
        ({'date': '2026-99-99T99:99:99Z'}, 'data 2026-99-99T99:99:99Z'),
        ({'date': '2026-02-30T00:00:00Z'}, 'data 30 de fevereiro'),
        ({'date': '2026-12-01T24:00:00Z'}, 'data às 24:00:00'),
        ({'appearance': {'font_size': float('nan')}}, 'font_size NaN'),
        ({'qr': {'enabled': True, 'size': float('inf')}}, 'qr.size infinito'),
        ({'position': {'x': -1, 'y': 10}}, 'position negativa'),
        ({'position': {'x': 500, 'y': 10}}, 'position fora da página'),
        ({'position': {'x': 10, 'y': 290}}, 'carimbo passando da borda de baixo'),
        ({'appearance': {'font_size': 24, 'show_full_hash': True}},
         'carimbo maior que a área visível'),
    ]
    for op, rotulo in casos:
        check(recusa(-20901, C.stamp_pdf, orig, op), '%s: -20901' % rotulo)
    emite_e_confere(orig, {'position': {'x': 0, 'y': 0}}, 'carimbo encostado no canto')


def ct06():
    print('CT-06 — dicionário inválido, corte real e limite operacional')
    orig = pdf_classico()
    a, _ = C.stamp_pdf(orig, {'date': DATA})
    b, _ = C.stamp_pdf(orig, {'date': DATA}, CHAVE)
    r = C.verify_stamp(a.replace(b'/Alg /SHA256', b'/Alg /SHA999', 1))['reason']
    check(r == 'INVALID_STAMP', '/Alg desconhecido: INVALID_STAMP (deu %s)' % r)
    r = C.verify_stamp(b.replace(b'/qr.size 20', b'/qr.size XX', 1), CHAVE)['reason']
    check(r == 'INVALID_STAMP', '/Params com número fora do formato: INVALID_STAMP (deu %s)' % r)
    r = C.verify_stamp(a.replace(b'/Hash (', b'/Hush (', 1))['reason']
    check(r == 'INVALID_STAMP', '/Hash ausente: INVALID_STAMP (deu %s)' % r)

    tam = len(orig)
    cortes = [(len(a) - 3, 'TRUNCATED', 'cortado no %%EOF do carimbo'),
              (tam + 40, 'TRUNCATED', 'cortado no meio da revisão do carimbo'),
              (tam, 'NO_STAMP', 'cortado exatamente no fim do original — é o original'),
              (tam // 2, 'INVALID_PDF', 'cortado no meio do original')]
    for pos, esperado, rotulo in cortes:
        r = C.verify_stamp(a[:pos])['reason']
        check(r == esperado, '%s: %s (deu %s)' % (rotulo, esperado, r))

    grande = b'%PDF-1.7\n' + b'0' * (C.LIMITE + 1 - 9)
    check(len(grande) == C.LIMITE + 1 and recusa(-20907, C.stamp_pdf, grande),
          'um byte acima do limite: -20907')
    check(recusa(-20903, C.stamp_pdf, grande[:-1]),
          'exatamente no limite: o limite deixa passar, e a recusa é por malformado (-20903)')


def ct07():
    print('CT-07 — HMAC conferido fora da referência (openssl)')
    import hmac as _hmac

    def mensagem(campos):
        # a regra da HU-06, escrita de novo aqui: nome:tamanho:valor, UTF-8
        return b''.join(n.encode() + b':' + str(len(v.encode())).encode() + b':' + v.encode()
                        for n, v in campos)

    def openssl(chave, dados):
        with tempfile.NamedTemporaryFile(delete=False) as t:
            t.write(dados)
        r = subprocess.run(['openssl', 'dgst', '-sha256', '-mac', 'HMAC',
                            '-macopt', 'hexkey:' + chave.hex(), t.name],
                           capture_output=True, text=True)
        os.unlink(t.name)
        return r.stdout.strip().split()[-1]

    orig = pdf_classico()
    h = hashlib.sha256(orig).hexdigest()
    for op, fs, rotulo in (({}, '8', 'opções padrão'),
                           ({'appearance': {'font_size': 8.125}}, '8.13', 'font_size 8.125')):
        final, info = C.stamp_pdf(orig, dict(op, date=DATA), CHAVE)
        msg = mensagem([
            ('V', '1'), ('Alg', 'HMAC-SHA256'), ('Len', str(len(orig))), ('Hash', h),
            ('Date', DATA), ('appearance.border', 'true'), ('appearance.font', 'Helvetica'),
            ('appearance.font_size', fs), ('appearance.show_date', 'true'),
            ('appearance.show_full_hash', 'false'), ('appearance.show_size', 'true'),
            ('appearance.title', 'Carimbo de integridade'), ('placement', 'last_page'),
            ('qr.enabled', 'false'), ('qr.size', '20')])
        esperado = openssl(CHAVE, msg + orig)
        no_pdf = re.search(rb'/MAC \(([0-9a-f]{64})\)', final).group(1).decode()
        check(len(esperado) == 64 and no_pdf == esperado == info['authentication_tag'],
              '%s: /MAC igual ao do openssl sobre a canônica montada à mão' % rotulo)
        check(_hmac.compare_digest(esperado, _hmac.new(CHAVE, msg + orig, hashlib.sha256)
                                   .hexdigest()), '%s: openssl e hmac concordam' % rotulo)


def ct08():
    print('CT-08 — imagem inline, assinatura e domínio do dicionário (OBS-01 a OBS-03)')
    # OBS-01: o tamanho da imagem inline tem de ser conhecido
    img = b'q 10 0 0 10 100 100 cm BI /W 5 /H 1 /BPC 8 /CS /G ID  EI Q EI Q\n'
    emite_e_confere(pagina_unica(img), {},
                    'sem filtro: os 5 bytes " EI Q" são dado, não fim da imagem')
    img = b'q 10 0 0 10 100 100 cm BI /W 2 /H 1 /BPC 8 /CS /G /F /AHx ID 5171> EI Q\n'
    emite_e_confere(pagina_unica(img), {}, 'ASCIIHex: termina no ">"')
    img = b'q 10 0 0 10 100 100 cm BI /W 2 /H 1 /BPC 8 /CS /G /L 2 ID Qq EI Q\n'
    emite_e_confere(pagina_unica(img), {}, 'com /L: termina no tamanho declarado')
    img = b'q 10 0 0 10 100 100 cm BI /W 2 /H 1 /BPC 8 /CS /G /F /Fl ID xy EI Q\n'
    check(recusa(-20906, C.stamp_pdf, pagina_unica(img), {'date': DATA}),
          'filtro binário sem /L: ambígua, -20906')
    img = b'q 10 0 0 10 100 100 cm BI /W 2 /H 1 /BPC 8 /CS /Cs1 ID xy EI Q\n'
    check(recusa(-20906, C.stamp_pdf, pagina_unica(img), {'date': DATA}),
          'espaço de cor por nome de recurso: tamanho desconhecido, -20906')

    # OBS-02: assinatura pela estrutura, não pelos bytes
    check(recusa(-20904, C.stamp_pdf, pdf_assinado(sigflags=b''), {'date': DATA}),
          'campo /Sig com /V, sem /SigFlags: -20904')
    check(recusa(-20904, C.stamp_pdf, pdf_assinado(sigflags=b'', perms=b'/Perms<<>>'),
                 {'date': DATA}), '/Perms no catálogo: -20904')
    comp = pymupdf.open(stream=pdf_assinado(sigflags=b'')).tobytes(use_objstms=1, garbage=1,
                                                                    deflate=True)
    check(b'ByteRange' not in comp and recusa(-20904, C.stamp_pdf, comp, {'date': DATA}),
          'assinatura dentro de object stream comprimido: -20904 (a busca por bytes não via)')
    falso = pagina_unica(b'BT /F1 9 Tf 72 700 Td (/ByteRange [0 1 2 3]) Tj ET\n',
                         extra={6: b'<</Type/Sig/ByteRange[0 10 20 30]>>'})
    emite_e_confere(falso, {}, '"/ByteRange" no texto e num objeto solto: não é assinatura')

    # OBS-03: domínio de cada campo, retorno controlado
    orig = pdf_classico()
    a, _ = C.stamp_pdf(orig, {'date': DATA})
    h = hashlib.sha256(orig).hexdigest().encode()
    casos = [(b'/Hash (' + h, b'/Hash (\xe9' + h[1:], '/Hash com caractere não ASCII'),
             (b'/Hash (' + h, b'/Hash (' + h.upper(), '/Hash em maiúsculas'),
             (b'/Date (2026-12-01', b'/Date (2026-13-01', '/Date com mês 13'),
             (b'/Len ' + str(len(orig)).encode(), b'/Len -' + str(len(orig)).encode()[1:],
              '/Len negativo'),
             (b'/qr.size 20', b'/qr.sizf 20', '/Params com chave desconhecida'),
             (b'/appearance.font_size 8', b'/appearance.font_size 0',
              '/Params com valor fora do domínio'),
             (b'/V 1/', b'/V x/', '/V que não é número'),
             (b'/qr.enabled false', b'/qr.size 10000000', '/Params com parâmetro repetido')]
    for velho, novo, rotulo in casos:
        assert velho in a, rotulo
        try:
            r = C.verify_stamp(a.replace(velho, novo, 1))['reason']
        except Exception as e:                                     # noqa: BLE001
            r = 'exceção %s' % type(e).__name__
        check(r == 'INVALID_STAMP', '%s: INVALID_STAMP (deu %s)' % (rotulo, r))


def ct09():
    print('CT-09 — /Length indireto no conteúdo; cifrado com object streams')
    texto = b'BT /F1 14 Tf 72 742 Td (Length indireto) Tj ET\n'
    p = pagina_unica(b'', extra={5: b'<</Length 6 0 R>>stream\n' + texto + b'\nendstream',
                                 6: b'%d' % len(texto)})
    emite_e_confere(p, {}, 'fluxo da página com /Length indireto (pdfTeX, Word)')
    cif = pymupdf.open(stream=pdf_classico()).tobytes(
        use_objstms=1, garbage=1, encryption=pymupdf.PDF_ENCRYPT_AES_256,
        user_pw='u', owner_pw='o')
    check(b'/ObjStm' in cif and b'/Encrypt<<' in cif,
          'o arquivo tem object streams e o /Encrypt direto no trailer')
    ents = C.entradas(b'<</A <</O <AB>>>/B 1>>')
    check(ents == [(b'A', b'<</O <AB>>>'), (b'B', b'1')],
          'hexadecimal no fim de dicionário aninhado não fecha o nível cedo')
    check(recusa(-20904, C.stamp_pdf, cif, {'date': DATA}),
          'cifrado com object streams: -20904, não -20903')


def ct10():
    print('CT-10 — filtros do conteúdo: o que o próprio PL_FPDF grava')
    import zlib
    texto = b'q BT /F1 14 Tf 72 742 Td (comprimido) Tj ET Q\n'
    hexa = zlib.compress(texto).hex().upper().encode() + b'>'
    def com(filtro, dados, extra=b''):
        return V_pagina(b'', {5: b'<</Filter ' + filtro + extra + b'/Length %d>>stream\n' % len(dados)
                              + dados + b'\nendstream'})
    emite_e_confere(com(b'[/ASCIIHexDecode /FlateDecode]', hexa), {},
                    '[/ASCIIHexDecode /FlateDecode], como o PL_FPDF grava comprimido')
    emite_e_confere(com(b'/ASCIIHexDecode', texto.hex().encode() + b'>'), {}, 'só ASCIIHexDecode')
    emite_e_confere(com(b'[/FlateDecode]', zlib.compress(texto)), {}, '[/FlateDecode] em array')
    check(recusa(-20906, C.stamp_pdf, com(b'/ASCII85Decode', b'<~~>'), {'date': DATA}),
          'filtro fora da lista (ASCII85): -20906')
    check(recusa(-20906, C.stamp_pdf, com(b'[/ASCIIHexDecode /FlateDecode]', hexa,
                                          b'/DecodeParms[null<</Predictor 12>>]'), {'date': DATA}),
          'parâmetro de decodificação numa cadeia: -20906')
    check(recusa(-20906, C.stamp_pdf, com(b'/ASCIIHexDecode', b'zz>'), {'date': DATA}),
          'ASCIIHex com caractere inválido: -20906')
    # q sem Q escondido atrás da cadeia: a leitura decodifica antes de contar
    mau = zlib.compress(b'q 1 0 0 1 5 5 cm\n').hex().encode() + b'>'
    check(recusa(-20906, C.stamp_pdf, com(b'[/ASCIIHexDecode /FlateDecode]', mau), {'date': DATA}),
          'q sem Q dentro da cadeia: -20906')


def ct11():
    print('CT-11 — níveis visuais (formato 2)')
    orig = pdf_classico()
    a1, _ = C.stamp_pdf(orig, {'date': DATA})
    check(b'/V 1/' in a1 and b'layout' not in a1, 'sem appearance.layout: formato 1, como antes')
    for lay in ('minimal', 'compact', 'complete'):
        for chave in (None, CHAVE):
            op = {'appearance': {'layout': lay}}
            f = emite_e_confere(orig, op, '%s, nível %s' % (lay, 'B' if chave else 'A'), chave)
            rev = f[len(orig):]
            check(b'/V 2/' in rev and b'/appearance.layout (%s)' % lay.encode() in rev,
                  '%s: formato 2 com o layout no /Params' % lay)
            check((b' re S' in rev) == (lay != 'minimal') and (b'\nf\n' in rev) == (lay == 'complete'),
                  '%s: quadro e QR conforme o layout' % lay)
            check((b'Helvetica-Bold' in rev) == (lay != 'minimal'), '%s: título em negrito' % lay)
            if lay == 'complete':
                texto, _, _ = qr_lido(f)
                check(texto == hashlib.sha256(orig).hexdigest(), 'complete: QR lido pelo zxing')
    b, _ = C.stamp_pdf(orig, {'date': DATA, 'appearance': {'layout': 'compact'}}, CHAVE)
    falso = b.replace(b'/appearance.layout (compact)', b'/appearance.layout (complet)', 1)
    check(C.verify_stamp(falso, CHAVE)['reason'] == 'INVALID_STAMP', 'layout desconhecido no /Params: INVALID_STAMP')
    v1 = b.replace(b'/V 2/', b'/V 1/', 1)
    check(C.verify_stamp(v1, CHAVE)['reason'] == 'INVALID_STAMP',
          '/V 1 com layout no /Params: INVALID_STAMP, não outro formato')
    for op, rot in [({'appearance': {'layout': 'grande'}}, 'layout desconhecido'),
                    ({'appearance': {'layout': 'minimal', 'border': True}}, 'minimal com quadro'),
                    ({'appearance': {'layout': 'compact'}, 'qr': {'enabled': True}}, 'compact com QR'),
                    ({'appearance': {'layout': 'complete'}, 'qr': {'enabled': False}}, 'complete sem QR'),
                    ({'appearance': {'layout': 'compact'}, 'qr': {'url': 'x{hash}'}}, 'compact com URL de QR'),
                    ({'appearance': {'layout': 'minimal', 'title': 'X'}}, 'minimal com título'),
                    ({'appearance': {'layout': 'complete'}, 'position': {'x': 150, 'y': 280}}, 'complete que não cabe')]:
        check(recusa(-20901, C.stamp_pdf, orig, dict(op, date=DATA)), '%s: -20901' % rot)
    emite_e_confere(orig, {'appearance': {'layout': 'complete', 'border': True},
                           'qr': {'enabled': True, 'size': 25}}, 'complete com quadro e QR explícitos, coerentes')


def ct12():
    print('CT-12 — formato 2: milissegundos, hash completo e idioma')
    orig = pdf_classico()
    h = hashlib.sha256(orig).hexdigest()
    D2 = '2026-12-01T13:08:45.327Z'
    for lay in ('minimal', 'compact', 'complete'):
        for chave in (None, CHAVE):
            f = emite_e_confere(orig, {'appearance': {'layout': lay}, 'date': D2},
                                '%s, nível %s, A4 retrato' % (lay, 'B' if chave else 'A'), chave)
            txt = pymupdf.open(stream=f)[-1].get_text().replace('\n', ' ')
            check(('SHA-256: ' + h.upper()) in txt and '2026-12-01 13:08:45.327 UTC' in txt,
                  '%s: o texto extraído traz o SHA-256 inteiro, em maiúsculas, e os milissegundos' % lay)
            lido = re.search(r'SHA-256: ([0-9A-F]{64})', txt).group(1)
            check(lido.lower() == h and C.verify_stamp(f, chave)['original_sha256'] == lido.lower(),
                  '%s: o hash copiado da página confere com o /Hash, sem distinguir caixa' % lay)
            rev = f[len(orig):]
            check(b'/BaseFont/Courier-Bold/' in rev and b'/BaseFont/Courier/' not in rev and b'/Hash (' + h.encode() + b')' in rev,
                  '%s: hash em Courier-Bold na página (só ela), em minúsculas no /Hash' % lay)
            check(b'/Hash (' + h.encode() + b')' in f and b'/Date (' + D2.encode() + b')' in f,
                  '%s: /Hash e /Date iguais ao que se lê na página' % lay)
    f, info = C.stamp_pdf(orig, {'appearance': {'layout': 'compact'}, 'date': '2026-12-01T13:08:45Z'})
    check(info['issued_at'] == '2026-12-01T13:08:45.000Z', 'date sem milissegundos vira .000')
    check(recusa(-20901, C.stamp_pdf, orig, {'appearance': {'layout': 'compact'},
                                             'date': '2026-12-01T13:08:45.3271Z'}),
          'date com mais de três casas: -20901, sem arredondar')
    f, info = C.stamp_pdf(orig, {'appearance': {'layout': 'compact'}})
    check(re.fullmatch(r'\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z', info['issued_at']) is not None,
          'sem date: o instante da chamada, com milissegundos')
    a1, info1 = C.stamp_pdf(orig, {'date': DATA})
    check(info1['issued_at'] == DATA, 'formato 1: a data continua sem milissegundos')
    b, _ = C.stamp_pdf(orig, {'appearance': {'layout': 'complete'}, 'date': D2}, CHAVE)
    r = C.verify_stamp(b.replace(b'/Date (2026-12-01T13:08:45.327Z)',
                                 b'/Date (2026-12-01T13:08:45.328Z)', 1), CHAVE)['reason']
    check(r == 'AUTHENTICATION_FAILED', 'nível B: um milissegundo a mais no /Date é pego (%s)' % r)
    f = emite_e_confere(orig, {'appearance': {'layout': 'complete', 'language': 'en'}, 'date': D2},
                        'complete em inglês, nível B', CHAVE)
    txt = pymupdf.open(stream=f)[-1].get_text()
    check('Integrity stamp' in txt and 'Algorithm: HMAC-SHA256' in txt and 'Issued at:' in txt,
          'inglês: título, algoritmo e emissão')
    check(b'/appearance.language (en)' in f, 'o idioma vai no /Params')
    check(recusa(-20901, C.stamp_pdf, orig, {'appearance': {'layout': 'compact', 'language': 'es'}}),
          'idioma fora de pt-BR e en: -20901')
    check(recusa(-20901, C.stamp_pdf, orig, {'appearance': {'language': 'en'}}),
          'idioma sem layout (formato 1 não tem idioma): -20901')
    f, _ = C.stamp_pdf(orig, {'appearance': {'layout': 'compact', 'show_full_hash': False}, 'date': D2})
    check((h[:8] + '\u2026' + h[-8:]).upper() in pymupdf.open(stream=f)[-1].get_text(),
          'show_full_hash false explícito: hash abreviado')


def ct13():
    print('CT-13 — dependência ausente não vira PDF malformado (issue #23)')
    orig = pdf_classico()
    op = {'appearance': {'layout': 'complete'}, 'date': DATA}
    carimbado, _ = C.stamp_pdf(orig, op, CHAVE)
    tabs = dict(C._TABS)
    salvo = sys.modules.get('font_reference')
    C._TABS.clear()
    sys.modules['font_reference'] = None        # o import passa a falhar
    try:
        for rotulo, chamada in (
                ('stamp_pdf', lambda: C.stamp_pdf(orig, op, CHAVE)),
                ('verify_stamp', lambda: C.verify_stamp(carimbado, CHAVE))):
            try:
                r = chamada()
                veio = 'devolveu %r' % (r[1] if isinstance(r, tuple) else r.get('reason'),)
            except ModuleNotFoundError:
                veio = 'ModuleNotFoundError'
            except C.ErroCarimbo as e:
                veio = 'ErroCarimbo %d' % e.codigo
            check(veio == 'ModuleNotFoundError',
                  '%s sem o font_reference: a falta do módulo sobe como é (%s)' % (rotulo, veio))
    finally:
        if salvo is None:
            del sys.modules['font_reference']
        else:
            sys.modules['font_reference'] = salvo
        C._TABS.update(tabs)
    check(C.verify_stamp(carimbado, CHAVE)['reason'] == 'OK',
          'com o módulo de volta, o mesmo carimbado confere')


def V_pagina(conteudo, extra):
    return pagina_unica(conteudo, extra=extra)


def main():
    vetores()
    ca01(); ca02(); ca03(); ca04(); ca05(); ca06(); ca07(); ca08()
    ct01(); ct02(); ct03(); ct04(); ct05(); ct06(); ct07(); ct08(); ct09(); ct10(); ct11(); ct12(); ct13()
    print()
    if FALHAS:
        print('%d falha(s)' % len(FALHAS))
        return 1
    print('OK — referência do carimbo, formato 1, conferida contra qpdf, MuPDF e zxing-cpp')
    return 0


if __name__ == '__main__':
    sys.exit(main())
