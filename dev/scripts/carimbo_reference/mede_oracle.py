# -*- coding: utf-8 -*-
"""
Mede o carimbo (HU-06) no banco: tempo e memória do StampPDF e do VerifyStamp.

O limite operacional do StampPDF (50 MB) foi definido por estas medidas. Os
tamanhos são os da HU-06 -- 100 KB, 1 MB, 10 MB e 50 MB --, em PDFs cuja massa
é uma imagem (o caso comum de um PDF grande, digitalizado), mais um caso em
que a massa é o próprio conteúdo da última página, que o carimbo lê inteiro
para conferir q/Q (o pior caso).

Cada medida roda numa sessão nova, para o "máximo da sessão" ser o da
chamada. A memória vem de V$MYSTAT (session pga memory max, session uga
memory max); sem acesso a ela, só o tempo é medido. O resultado de cada
chamada é conferido pela referência em Python: medir um carimbo errado não
mede nada.

A conexão é a do run_tests.py: --user, --password, --dsn e --wallet, ou
PLFPDF_USER, PLFPDF_PASSWORD e PLFPDF_DSN; sem senha, ela é perguntada.

Também roda pelo run_tests.py (--medir), com o consolidado de lá.

Uso:
  python dev/scripts/run_tests.py --medir --dsn devimesclaudo_high --user MEU_USER
  python dev/scripts/carimbo_reference/mede_oracle.py --dsn devimesclaudo_high --user MEU_USER
  python dev/scripts/carimbo_reference/mede_oracle.py ... --tamanhos 0.1,1   # só alguns
"""
import argparse
import json
import os
import random
import sys
import time
import zlib

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)
import carimbo_reference as C                                      # noqa: E402
import conexao                                                     # noqa: E402

DATA = '2026-12-01T13:08:00Z'
CHAVE = bytes(range(32))


def pdf_de(tamanho, massa_no_conteudo=False):
    """PDF válido de ~tamanho bytes: uma página, a massa numa imagem ou no conteúdo."""
    rnd = random.Random(tamanho)
    if massa_no_conteudo:
        # conteúdo de verdade, operadores e texto, sem compressão: é o que o
        # carimbo percorre byte a byte
        linha = b'q 1 0 0 1 10 10 cm BT /F1 9 Tf 72 700 Td (linha de texto %d) Tj ET Q\n'
        partes, n = [], 0
        i = 0
        while n < tamanho:
            l = linha % i
            partes.append(l); n += len(l); i += 1
        fluxo = b''.join(partes)
        img = None
    else:
        fluxo = b'q 200 0 0 200 100 400 cm /Im1 Do Q\nBT /F1 14 Tf 72 742 Td (massa numa imagem) Tj ET\n'
        img = bytes(rnd.getrandbits(8) for _ in range(max(0, tamanho - 900)))
    objs = {1: b'<</Type/Catalog/Pages 2 0 R>>',
            2: b'<</Type/Pages/Count 1/Kids[4 0 R]>>',
            3: b'<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>',
            4: b'<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]/Resources<</Font<</F1 3 0 R>>'
               + (b'/XObject<</Im1 6 0 R>>' if img is not None else b'') + b'>>/Contents 5 0 R>>',
            5: b'<</Length %d>>stream\n' % len(fluxo) + fluxo + b'\nendstream'}
    if img is not None:
        lado = int(len(img) ** 0.5) or 1
        img = img[:lado * lado]
        objs[6] = (b'<</Type/XObject/Subtype/Image/Width %d/Height %d/ColorSpace/DeviceGray'
                   b'/BitsPerComponent 8/Length %d>>stream\n' % (lado, lado, len(img)) + img + b'\nendstream')
    out = bytearray(b'%PDF-1.7\n%\xe2\xe3\xcf\xd3\n')
    offs = {}
    for oid in sorted(objs):
        offs[oid] = len(out)
        out += b'%d 0 obj\n' % oid + objs[oid] + b'\nendobj\n'
    x = len(out)
    out += b'xref\n0 %d\n0000000000 65535 f \n' % (max(objs) + 1)
    for oid in range(1, max(objs) + 1):
        out += b'%010d 00000 n \n' % offs[oid]
    out += b'trailer\n<</Size %d/Root 1 0 R>>\nstartxref\n%d\n%%%%EOF\n' % (max(objs) + 1, x)
    return bytes(out)


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    conexao.argumentos(ap)
    ap.add_argument('--tamanhos', default='0.1,1,10,50', help='em MB, separados por vírgula')
    ap.add_argument('--json', default=None, help='grava as medidas neste arquivo')
    ap.add_argument('--layout', default=None, choices=('minimal', 'compact', 'complete'),
                    help='mede o formato 2 com este nível visual (sem ele, o formato 1)')
    ap.add_argument('--sem-conteudo', action='store_true',
                    help='não mede o caso com a massa no conteúdo da página')
    args = ap.parse_args()
    sessao = conexao.fabrica(ap, args)
    with sessao() as con:
        falta = conexao.api_ausente(con)
    if falta:
        print('O PL_FPDF instalado não é o desta branch (falta: %s): instale com '
              'run_tests.py --compile' % ', '.join(falta))
        return 1
    versao, medidas = medir(sessao, [float(t) for t in args.tamanhos.split(',')],
                            args.layout, not args.sem_conteudo)
    if args.json:
        with open(args.json, 'w', encoding='utf-8') as f:
            json.dump({'banco': versao, 'medidas': medidas}, f, ensure_ascii=False, indent=2)
    return 0 if all(m['confere'] for m in medidas) else 1


def medir(sessao, tamanhos, layout=None, com_conteudo=True):
    """Mede cada tamanho (em MB) nos níveis A e B; devolve (banco, medidas).

    `sessao()` abre uma conexão nova a cada medida. Também é chamada pelo
    run_tests.py (--medir).
    """
    import oracledb

    def memoria(cur):
        try:
            cur.execute("""select n.name, s.value from v$mystat s join v$statname n
                            on n.statistic# = s.statistic#
                           where n.name in ('session pga memory max', 'session uga memory max')""")
            return {k: v for k, v in cur.fetchall()}
        except oracledb.DatabaseError:
            return None

    con = sessao()
    cur = con.cursor()
    cur.execute("select banner_full from v$version where rownum = 1")
    versao = cur.fetchone()[0].split('\n')[0]
    con.close()
    print(versao)
    medidas = []
    casos = [(t, False) for t in tamanhos]
    if com_conteudo:
        casos.append((min(10.0, max(tamanhos)), True))
    opcoes = {'date': DATA}
    if layout:
        opcoes = {'date': '2026-12-01T13:08:45.327Z', 'appearance': {'layout': layout}}
        print('formato 2, layout %s' % layout)
    for mb, no_conteudo in casos:
        pdf = pdf_de(int(mb * 1024 * 1024), no_conteudo)
        rotulo = '%g MB%s' % (mb, ' (massa no conteúdo)' if no_conteudo else '')
        print('\n%s: %d bytes' % (rotulo, len(pdf)))
        for nivel in ('A', 'B'):
            chave = CHAVE if nivel == 'B' else None
            esperado, _ = C.stamp_pdf(pdf, opcoes, chave)
            for op in ('StampPDF', 'VerifyStamp'):
                con = sessao()
                cur = con.cursor()
                cur.setinputsizes(k=oracledb.DB_TYPE_RAW)
                antes = memoria(cur)
                entrada = pdf if op == 'StampPDF' else esperado
                lob = con.createlob(oracledb.DB_TYPE_BLOB, entrada)
                t = time.time()
                if op == 'StampPDF':
                    out = cur.var(oracledb.DB_TYPE_BLOB)
                    cur.execute('begin :o := PL_FPDF.StampPDF(:p, JSON_OBJECT_T.parse(:j), :k); end;',
                                o=out, p=lob, j=json.dumps(opcoes), k=chave)
                    dur = time.time() - t
                    ok = out.getvalue().read() == esperado
                else:
                    out = cur.var(str)
                    cur.execute('begin :o := PL_FPDF.VerifyStamp(:p, :k).to_string; end;',
                                o=out, p=lob, k=chave)
                    dur = time.time() - t
                    ok = json.loads(out.getvalue())['reason'] == 'OK'
                depois = memoria(cur)
                m = {'formato': 2 if layout else 1, 'layout': layout, 'tamanho_mb': mb, 'massa_no_conteudo': no_conteudo, 'nivel': nivel,
                     'operacao': op, 'segundos': round(dur, 2), 'confere': ok}
                txt = ''
                if depois:
                    m['pga_max_mb'] = round(depois['session pga memory max'] / 1048576, 1)
                    m['uga_max_mb'] = round(depois['session uga memory max'] / 1048576, 1)
                    txt = ', PGA máx %.1f MB, UGA máx %.1f MB' % (m['pga_max_mb'], m['uga_max_mb'])
                print('  nível %s %-12s %7.2f s%s%s' % (nivel, op, dur, txt,
                                                      '' if ok else '  RESULTADO ERRADO'))
                medidas.append(m)
                con.close()
    return versao, medidas


if __name__ == '__main__':
    sys.exit(main())
