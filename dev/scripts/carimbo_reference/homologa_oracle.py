# -*- coding: utf-8 -*-
"""
Homologação cruzada do carimbo (HU-06): referência em Python x PL_FPDF no banco.

O teste do banco (dev/tests/test_carimbo.sql) prova a porta nas cinco amostras
gravadas. Este script prova nos cenários todos dos testes da referência, nos
dois sentidos, e confere o que o Oracle emite com os leitores externos:

  1. Oracle emite, Python confere. Para cada cenário, o StampPDF do banco e o
     stamp_pdf da referência, com o mesmo PDF, opções, data e chave: os dois
     arquivos têm de ser IGUAIS byte a byte, ou os dois recusar com o MESMO
     código. Cada carimbado do Oracle passa ainda pelo verify_stamp da
     referência, pelo qpdf --check e pelo MuPDF, e o QR, quando há, é lido
     pelo zxing-cpp com o conteúdo esperado.
  2. Python emite, Oracle confere. As variantes adulteradas dos testes da
     referência -- um motivo por variante --, verificadas pelos dois: o JSON
     do VerifyStamp tem de ser igual ao da referência, campo a campo.

Pede o package instalado no usuário informado (run_tests.py --compile
instala). A conexão é a do run_tests.py: --user, --password, --dsn e
--wallet, ou PLFPDF_USER, PLFPDF_PASSWORD e PLFPDF_DSN; sem senha, ela é
perguntada.

Também roda como etapa do run_tests.py (--carimbo), com o progresso e o
consolidado de lá.

Uso:
  python dev/scripts/run_tests.py --carimbo --dsn devimesclaudo_high --user MEU_USER
  python dev/scripts/carimbo_reference/homologa_oracle.py --dsn devimesclaudo_high --user MEU_USER
"""
import argparse
import hashlib
import importlib.util
import json
import os
import re
import sys
import tempfile
import warnings

warnings.filterwarnings('ignore')
AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)
import conexao                                                     # noqa: E402


def carrega_validate():
    """O validate.py pelo caminho: as outras referências também têm um."""
    spec = importlib.util.spec_from_file_location('carimbo_validate',
                                                  os.path.join(AQUI, 'validate.py'))
    v = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(v)
    return v


V = carrega_validate()
C = V.C
DATA, K = V.DATA, V.CHAVE


def cenarios_emissao():
    """(nome, pdf, opções, chave): os cenários de emissão dos testes."""
    import pymupdf
    texto = b'BT /F1 14 Tf 72 742 Td (Indireto) Tj ET\n'
    fluxo = b'<</Length %d>>stream\n' % len(texto) + texto + b'\nendstream'
    base = V.pdf_classico()
    out = []

    def caso(nome, pdf, op=None, chave=None):
        o = dict(op or {})
        o.setdefault('date', DATA)
        out.append((nome, pdf, o, chave))

    caso('xref clássica, nível A', base)
    caso('xref clássica, nível B', base, chave=K)
    for r in (90, 180, 270):
        caso('/Rotate %d com QR' % r, V.pdf_classico(rotacao=r), {'qr': {'enabled': True}})
    caso('recursos e /Rotate herdados', V.pdf_herdado())
    caso('xref em stream', V.pdf_xref_stream())
    caso('revisão incremental anterior', V.pdf_incremental())
    caso('new_page', base, {'placement': 'new_page'})
    caso('números fracionários, nível B', base,
         {'appearance': {'font_size': 8.125}, 'qr': {'enabled': True, 'size': 20.555},
          'position': {'x': 10.005, 'y': 20.125}}, K)
    caso('URL com {hash}', base, {'qr': {'enabled': True, 'url': 'https://x.exemplo/v?h={hash}&t=1'}})
    caso('sem borda, data e tamanho', base,
         {'appearance': {'border': False, 'show_date': False, 'show_size': False}})
    caso('hash inteiro', base, {'appearance': {'show_full_hash': True, 'font_size': 6}})
    caso('título com acentos e símbolos', base,
         {'appearance': {'title': 'Emissão — ação nº 7 (cópia) € ‰'}})
    caso('título com parênteses e barra', base, {'appearance': {'title': 'A (b) \\ c'}})
    caso('/Contents -> array', V.pagina_unica(texto, extra={5: b'[6 0 R]', 6: fluxo}))
    indiretos = {2: b'<</Type/Pages/Count 6 0 R/Kids 7 0 R>>', 6: b'1', 7: b'[4 0 R]'}
    caso('/Kids e /Count indiretos', V.pagina_unica(texto, extra=indiretos))
    caso('/Kids e /Count indiretos, new_page', V.pagina_unica(texto, extra=indiretos),
         {'placement': 'new_page'})
    caso('/Resources e /Font indiretos', V.pagina_unica(
        texto, recursos=b'/Resources 6 0 R', extra={6: b'<</Font 7 0 R>>', 7: b'<</F1 3 0 R>>'}))
    caso('página sem /Contents', V.pagina_unica(
        b'', extra={4: b'<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]>>', 5: None}))
    caso('/Contents inexistente', V.pagina_unica(texto, extra={5: b'[6 0 R 9 0 R]', 6: fluxo}))
    caso('nome da fonte em uso', V.pagina_unica(
        texto, recursos=b'/Resources<</Font<</F1 3 0 R/PLFPDFStampF 3 0 R/PLFPDF#53tampF1 3 0 R>>>>'))
    caso('/Length indireto', V.pagina_unica(
        b'', extra={5: b'<</Length 6 0 R>>stream\n' + texto + b'\nendstream', 6: b'%d' % len(texto)}))
    caso('%%EOF no conteúdo', V.pagina_unica(
        b'BT /F1 9 Tf 72 700 Td (%%EOF) Tj ET\n% startxref\n% 9\n% %%EOF\n'))
    caso('q sem Q', V.pdf_classico(conteudo_extra=b'q 1 0 0 1 50 50 cm\n'))
    caso('Q sem q', V.pdf_classico(conteudo_extra=b'Q\n'))
    caso('q e Q que não são operadores', V.pagina_unica(
        b'BT /F1 9 Tf 72 700 Td (Q q \\) (Q)) Tj <5171> Tj ET\n/Q /q 2 MP\n% Q Q Q\n'
        b'q 10 0 0 10 100 100 cm BI /W 2 /H 2 /BPC 8 /CS /G ID \x00Q q EI Q\n'))
    caso('string sem fim', V.pagina_unica(b'BT (sem fim Tj ET\n'))
    caso('imagem inline com EI nos dados', V.pagina_unica(
        b'q 10 0 0 10 100 100 cm BI /W 5 /H 1 /BPC 8 /CS /G ID  EI Q EI Q\n'))
    caso('imagem inline ASCIIHex', V.pagina_unica(
        b'q 10 0 0 10 100 100 cm BI /W 2 /H 1 /BPC 8 /CS /G /F /AHx ID 5171> EI Q\n'))
    caso('imagem inline com /L', V.pagina_unica(
        b'q 10 0 0 10 100 100 cm BI /W 2 /H 1 /BPC 8 /CS /G /L 2 ID Qq EI Q\n'))
    caso('imagem inline ambígua', V.pagina_unica(
        b'q 10 0 0 10 100 100 cm BI /W 2 /H 1 /BPC 8 /CS /G /F /Fl ID xy EI Q\n'))
    caso('assinado', V.pdf_assinado())
    caso('assinado sem /SigFlags', V.pdf_assinado(sigflags=b''))
    caso('/Perms', V.pdf_assinado(sigflags=b'', perms=b'/Perms<<>>'))
    caso('assinatura em object stream', pymupdf.open(stream=V.pdf_assinado(sigflags=b''))
         .tobytes(use_objstms=1, garbage=1, deflate=True))
    caso('"/ByteRange" num texto', V.pagina_unica(
        b'BT /F1 9 Tf 72 700 Td (/ByteRange [0 1 2 3]) Tj ET\n',
        extra={6: b'<</Type/Sig/ByteRange[0 10 20 30]>>'}))
    caso('cifrado', pymupdf.open(stream=base).tobytes(
        encryption=pymupdf.PDF_ENCRYPT_AES_256, user_pw='u', owner_pw='o'))
    caso('cifrado com object streams', pymupdf.open(stream=base).tobytes(
        use_objstms=1, garbage=1, encryption=pymupdf.PDF_ENCRYPT_AES_256, user_pw='u', owner_pw='o'))
    caso('já carimbado', C.stamp_pdf(base, {'date': DATA})[0])
    caso('xref híbrida', V.pdf_hibrido())
    caso('sem páginas', V.montar({1: b'<</Type/Catalog/Pages 2 0 R>>',
                                  2: b'<</Type/Pages/Count 0/Kids[]>>'}))
    caso('malformado', b'%PDF-1.7\nlixo\n')
    for op, nome in [({'foo': {}}, 'opção desconhecida'),
                     ({'appearance': {'extra': {}}}, 'objeto dentro de grupo'),
                     ({'date': '2026-02-30T00:00:00Z'}, 'data impossível'),
                     ({'position': {'x': 500, 'y': 10}}, 'fora da página'),
                     ({'position': {'x': -1, 'y': 10}}, 'posição negativa'),
                     ({'appearance': {'font_size': 24, 'show_full_hash': True}}, 'maior que a página'),
                     ({'appearance': {'title': '漢字'}}, 'título fora do WinAnsi'),
                     ({'appearance': {'font_size': True}}, 'font_size booleano'),
                     ({'position': {'x': 1}}, 'position sem y'),
                     ({'position': {'x': 1, 'y': 1, 'unit': 'cm'}}, 'unit cm'),
                     ({'appearance': {'font': 'Courier'}}, 'outra fonte')]:
        caso(nome, base, op)
    caso('chave de 31 bytes', base, chave=K[:31])
    # formato 2: os três níveis visuais nos dois níveis criptográficos
    D2 = '2026-12-01T13:08:45.327Z'
    for lay in ('minimal', 'compact', 'complete'):
        caso('V2 %s, nível A' % lay, base, {'appearance': {'layout': lay}, 'date': D2})
        caso('V2 %s, nível B' % lay, base, {'appearance': {'layout': lay}, 'date': D2}, K)
    caso('V2 complete em inglês, /Rotate 90', V.pdf_classico(rotacao=90),
         {'appearance': {'layout': 'complete', 'language': 'en'}, 'date': D2}, K)
    caso('V2 compact, new_page, xref em stream', V.pdf_xref_stream(),
         {'appearance': {'layout': 'compact'}, 'placement': 'new_page', 'date': D2})
    caso('V2 nome das três fontes em uso', V.pagina_unica(
        texto, recursos=b'/Resources<</Font<</F1 3 0 R/PLFPDFStampF 3 0 R/PLFPDFStampFB 3 0 R'
                        b'/PLFPDFStampFC 3 0 R/PLFPDFStampFC1 3 0 R>>>>'),
         {'appearance': {'layout': 'complete'}, 'date': D2})
    caso('V2 hash abreviado, com tamanho', base,
         {'appearance': {'layout': 'compact', 'show_full_hash': False, 'show_size': True}, 'date': D2})
    caso('V2 date sem milissegundos (.000)', base,
         {'appearance': {'layout': 'minimal'}, 'date': '2026-12-01T13:08:45Z'})
    caso('V2 date com quatro casas', base,
         {'appearance': {'layout': 'minimal'}, 'date': '2026-12-01T13:08:45.3271Z'})
    caso('V2 idioma sem layout', base, {'appearance': {'language': 'en'}})
    caso('V2 idioma desconhecido', base, {'appearance': {'layout': 'compact', 'language': 'es'}})
    caso('V2 minimal com quadro', base, {'appearance': {'layout': 'minimal', 'border': True}})
    caso('V2 compact com QR', base, {'appearance': {'layout': 'compact'}, 'qr': {'enabled': True}})
    caso('V2 complete sem QR', base, {'appearance': {'layout': 'complete'}, 'qr': {'enabled': False}})
    caso('V2 minimal com título', base, {'appearance': {'layout': 'minimal', 'title': 'X'}})
    caso('V2 layout desconhecido', base, {'appearance': {'layout': 'grande'}})
    caso('V2 complete que não cabe', base,
         {'appearance': {'layout': 'complete'}, 'position': {'x': 150, 'y': 280}})
    return out


def cenarios_verificacao():
    """(nome, pdf, chave, exigido): as variantes adulteradas dos testes."""
    orig = V.pdf_classico()
    tam = len(orig)
    a, _ = C.stamp_pdf(orig, {'date': DATA})
    b, _ = C.stamp_pdf(orig, {'date': DATA}, K)
    h = hashlib.sha256(orig).hexdigest().encode()
    tag = re.search(rb'/MAC \(([0-9a-f]{64})\)', b).group(1)
    x = bytearray(a)
    x[a.index(b'Pagina 1')] = ord('X')
    desenho = C.desenho
    C.desenho = lambda *z: desenho(*z).replace(b'0 g 0 G\n', b'0 g 0 G\n1 g 100 100 50 50 re f 0 g\n', 1)
    try:
        retangulo = orig + C.revisao(C.Doc(orig), C.opcoes({}), 'A', h.decode(), None, DATA)
    finally:
        C.desenho = desenho
    dc = C.Doc(a)
    obj = b'1 0 obj\n<</Type/Catalog/Pages 2 0 R>>\nendobj\n'
    posterior = a + obj + b'xref\n1 1\n%010d 00000 n \ntrailer\n' % len(a) + C.dicionario(
        [(b'Size', C.valor(dc.trailer, b'Size')), (b'Root', b'1 0 R'),
         (b'Prev', str(dc.ultima).encode())]) + b'\nstartxref\n%d\n%%%%EOF\n' % (len(a) + len(obj))
    regerado = orig + C.revisao(C.Doc(orig), C.opcoes({'appearance': {'title': 'Carimbo DE integridade'}}),
                                'A', h.decode(), None, DATA)
    out = [('nível A', a, None, None), ('nível B', b, K, None),
           ('nível A com chave', a, K, None), ('nível A, exige B', a, None, 'B'),
           ('nível B sem chave', b, None, None), ('chave errada', b, bytes(32), None),
           ('/MAC editado', b.replace(tag, b'0' * 64), K, None),
           ('byte do original', bytes(x), None, None),
           ('/Hash editado', a.replace(h, b'0' * 64, 1), None, None),
           ('texto do carimbo editado', a[:tam] + a[tam:].replace(b'Carimbo de', b'Carimbo DE', 1), None, None),
           ('xref da revisão quebrada', a[:tam] + a[tam:].replace(b'0 g 0 G\n', b'0 g 0 G\n1 g 0 0 9 9 re f\n', 1), None, None),
           ('retângulo branco na revisão', retangulo, None, None),
           ('revisão posterior', posterior, None, None),
           ('/Len menor', a.replace(b'/Len %d' % tam, b'/Len %d' % (tam - 7), 1), None, None),
           ('cortado no %%EOF do carimbo', a[:len(a) - 3], None, None),
           ('cortado na revisão do carimbo', a[:tam + 40], None, None),
           ('cortado no fim do original', a[:tam], None, None),
           ('cortado no meio do original', a[:tam // 2], None, None),
           ('sem carimbo', orig, None, None),
           ('formato 3', b.replace(b'/V 1/', b'/V 3/', 1), K, None),
           ('limite do nível A', regerado, None, None)]
    D2 = '2026-12-01T13:08:45.327Z'
    v2, _ = C.stamp_pdf(orig, {'appearance': {'layout': 'complete'}, 'date': D2}, K)
    v2a, _ = C.stamp_pdf(orig, {'appearance': {'layout': 'minimal'}, 'date': D2})
    out += [('V2 complete, nível B', v2, K, None), ('V2 minimal, nível A', v2a, None, None),
            ('V2 milissegundo a mais no /Date', v2.replace(b'45.327Z)', b'45.328Z)', 1), K, None),
            ('V2 com /V 1', v2.replace(b'/V 2/', b'/V 1/', 1), K, None),
            ('V2 layout trocado no /Params', v2.replace(b'(complete)', b'(complet )', 1), K, None),
            ('V2 hash do texto editado', v2[:tam] + v2[tam:].replace(b'Algoritmo', b'Algoritmx', 1), K, None),
            ('V1 com /V 2', b.replace(b'/V 1/', b'/V 2/', 1), K, None)]
    for velho, novo, nome in [(b'/Hash (' + h, b'/Hash (\xe9' + h[1:], '/Hash não ASCII'),
                              (b'/Hash (' + h, b'/Hash (' + h.upper(), '/Hash maiúsculo'),
                              (b'/Date (2026-12-01', b'/Date (2026-13-01', '/Date mês 13'),
                              (b'/Len ' + str(tam).encode(), b'/Len -' + str(tam).encode()[1:], '/Len negativo'),
                              (b'/qr.size 20', b'/qr.sizf 20', '/Params com nome desconhecido'),
                              (b'/appearance.font_size 8', b'/appearance.font_size 0', '/Params fora do domínio'),
                              (b'/qr.enabled false', b'/qr.size 10000000', '/Params repetido'),
                              (b'/Alg /SHA256', b'/Alg /SHA999', '/Alg desconhecido')]:
        out.append((nome, a.replace(velho, novo, 1), None, None))
    return out


api_ausente = conexao.api_ausente


def homologar(con, verboso=True):
    """Roda os dois sentidos na conexão dada; devolve (passaram, falhas).

    `falhas` é a lista (origem, motivo) que o run_tests.py junta no consolidado.
    Com `verboso`, imprime uma linha por cenário; sem ele, só as divergências.
    """
    import oracledb
    import pymupdf
    falta = api_ausente(con)
    if falta:
        msg = ('o PL_FPDF instalado não é o desta branch (falta: %s) -- instale com '
               'run_tests.py --compile (ou rode o run_tests.py sem filtro)' % ', '.join(falta))
        print('  FALHA  ' + msg)
        return 0, [('carimbo', msg)]
    falhas = []
    passaram = 0

    def linha(ok, texto, detalhe, origem, nome, resumo):
        nonlocal passaram
        passaram += ok
        if verboso or not ok:
            print('  %s  %s' % ('ok   ' if ok else 'FALHA', texto))
            if not ok:
                print(detalhe)
        if not ok:
            falhas.append(('carimbo: ' + origem, '%s: %s' % (nome, resumo)))

    print('1. Oracle emite, Python confere')
    for nome, pdf, op, chave in cenarios_emissao():
        try:
            rp, bp = 'ok', C.stamp_pdf(pdf, op, chave)[0]
        except C.ErroCarimbo as e:
            rp, bp = e.codigo, None
        cur = con.cursor()
        cur.setinputsizes(k=oracledb.DB_TYPE_RAW)
        out = cur.var(oracledb.DB_TYPE_BLOB)
        try:
            cur.execute('begin :o := PL_FPDF.StampPDF(:p, JSON_OBJECT_T(:j), :k); end;', o=out,
                        p=con.createlob(oracledb.DB_TYPE_BLOB, pdf),
                        j=json.dumps(op, ensure_ascii=False), k=chave)
            ro, bo = 'ok', out.getvalue().read()
        except oracledb.DatabaseError as e:
            ro, bo = -e.args[0].code, None
        ok = rp == ro and bp == bo
        extra = ''
        if ok and bo is not None:
            # o que o Oracle emitiu, pelos leitores externos
            r = C.verify_stamp(bo, chave)['reason']
            qpdf = V.qpdf_ok(bo)
            abre = pymupdf.open(stream=bo).page_count >= 1
            qr = ''
            if op.get('qr', {}).get('enabled') or op.get('appearance', {}).get('layout') == 'complete':
                esperado = (op.get('qr', {}).get('url') or '{hash}').replace(
                    '{hash}', hashlib.sha256(pdf).hexdigest())
                lido, _, _ = V.qr_lido(bo)
                qr = ', QR ' + ('lido' if lido == esperado else 'DIVERGENTE')
                ok = ok and lido == esperado
            ok = ok and r == 'OK' and qpdf and abre
            extra = ' (verify %s, qpdf %s, MuPDF %s%s)' % (r, 'ok' if qpdf else 'FALHA',
                                                         'ok' if abre else 'FALHA', qr)
        linha(ok, '%-38s %s%s' % (nome, 'mesmos bytes' if ro == 'ok' else 'recusa %s' % ro,
                                  extra),
              '        referência: %s   Oracle: %s' % (rp, ro), 'Oracle emite', nome,
              'referência %s, Oracle %s%s' % (rp, ro, extra))

    print('2. Python emite, Oracle confere')
    for nome, pdf, chave, exig in cenarios_verificacao():
        rp = C.verify_stamp(pdf, chave, exig)
        cur = con.cursor()
        cur.setinputsizes(k=oracledb.DB_TYPE_RAW)
        out = cur.var(str)
        try:
            cur.execute('begin :o := PL_FPDF.VerifyStamp(:p, :k, :r).to_string; end;', o=out,
                        p=con.createlob(oracledb.DB_TYPE_BLOB, pdf), k=chave, r=exig)
            ro = json.loads(out.getvalue())
        except oracledb.DatabaseError as e:
            # o VerifyStamp não levanta: devolve o motivo. Erro aqui é defeito.
            ro = {'reason': 'ORA-%05d' % e.args[0].code}
        linha(rp == ro, '%-38s %s' % (nome, ro['reason']),
              '        referência: %s\n        Oracle:     %s' % (rp, ro), 'Python emite', nome,
              'campos divergentes: ' + ', '.join(
                  '%s (referência %s, Oracle %s)' % (c, rp.get(c), ro.get(c))
                  for c in sorted(set(rp) | set(ro)) if rp.get(c) != ro.get(c)))

    print('   %d cenário(s) convergem, %d divergem' % (passaram, len(falhas)))
    return passaram, falhas


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    conexao.argumentos(ap)
    args = ap.parse_args()
    con = conexao.fabrica(ap, args)()
    _, falhas = homologar(con)
    con.close()
    print('\n%s' % ('OK — referência e PL_FPDF convergem nos dois sentidos'
                    if not falhas else '%d divergência(s)' % len(falhas)))
    return 1 if falhas else 0


if __name__ == '__main__':
    sys.exit(main())
