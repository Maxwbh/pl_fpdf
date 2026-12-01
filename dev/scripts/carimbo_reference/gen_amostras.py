# -*- coding: utf-8 -*-
"""
Amostras determinísticas do formato 1, para a homologação cruzada.

Cada caso é um PDF original, as opções, a data, a chave (ou nenhuma) e o PDF
carimbado que a referência produz. Ficam no git, em `homologacao/`:

  - a porta em PL/SQL tem de produzir o MESMO arquivo, byte a byte, a partir
    do mesmo original, opções, data e chave (Oracle emite, Python confere);
  - o VerifyStamp do PL/SQL tem de dar OK para cada carimbado daqui (Python
    emite, Oracle confere).

Os originais ficam gravados, e não são gerados de novo: o de xref em stream
sai do MuPDF, e uma versão nova dele mudaria os bytes sem o formato mudar.

`--check` (no CI) refaz cada carimbado a partir do original gravado e exige
o mesmo arquivo. É a trava do formato congelado: uma mudança na referência
que altere um byte da saída falha aqui -- e mudança de saída é formato novo,
não correção.

Uso:
  python dev/scripts/carimbo_reference/gen_amostras.py           # grava
  python dev/scripts/carimbo_reference/gen_amostras.py --check   # confere
"""
import hashlib
import json
import os
import sys

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, AQUI)
import carimbo_reference as C                                      # noqa: E402

DIR = os.path.join(AQUI, 'homologacao')
DATA = '2026-12-01T13:08:00Z'
CHAVE = bytes(range(32))

# (nome, construtor do original no validate.py, opções, com chave?)
CASOS = [
    ('classica_a', 'pdf_classico', {}, False),
    ('classica_b_qr_fracionario', 'pdf_classico',
     {'appearance': {'font_size': 8.125, 'show_full_hash': True},
      'qr': {'enabled': True, 'size': 20.555,
             'url': 'https://emissor.exemplo/valida?h={hash}'},
      'position': {'x': 10.005, 'y': 200.125}}, True),
    ('xref_stream_b_new_page', 'pdf_xref_stream', {'placement': 'new_page'}, True),
    ('herdado_rotate90_qr_a', 'pdf_herdado', {'qr': {'enabled': True}}, False),
    ('incremental_a_titulo_winansi', 'pdf_incremental',
     {'appearance': {'title': 'Emissão às 13h — ação nº 7 (cópia)',
                     'show_size': False, 'border': False}}, False),
    # gerado pelo próprio PL_FPDF no Oracle (paisagem, três páginas com QR,
    # SetCompression): o conteúdo vem em [/ASCIIHexDecode /FlateDecode]. O
    # original é o arquivo gravado -- não há construtor em Python para ele.
    ('pl_fpdf_comprimido_b', None, {'qr': {'enabled': True}}, True),
    # formato 2 (appearance.layout): os três níveis visuais, nos dois níveis
    # criptográficos, com a data em milissegundos. 'arquivo:x' usa o original
    # gravado de outra amostra.
    ('v2_minimal_a', 'pdf_classico',
     {'appearance': {'layout': 'minimal'}, 'date': '2026-12-01T13:08:45.327Z'}, False),
    ('v2_compact_b_fracionario', 'pdf_classico',
     {'appearance': {'layout': 'compact', 'font_size': 8.125, 'show_size': True},
      'position': {'x': 10.005, 'y': 200.125}, 'date': '2026-12-01T13:08:45.327Z'}, True),
    ('v2_compact_a_new_page', 'arquivo:xref_stream_b_new_page',
     {'appearance': {'layout': 'compact'}, 'placement': 'new_page',
      'date': '2026-12-01T13:08:45Z'}, False),
    ('v2_complete_b_rotate90', 'pdf_herdado',
     {'appearance': {'layout': 'complete'},
      'qr': {'url': 'https://emissor.exemplo/valida?h={hash}'},
      'date': '2026-12-01T13:08:45.327Z'}, True),
    ('v2_complete_en_pl_fpdf', 'arquivo:pl_fpdf_comprimido_b',
     {'appearance': {'layout': 'complete', 'language': 'en', 'title': 'Issued — ação nº 7'},
      'date': '2026-12-01T13:08:45.999Z'}, True),
]


def originais():
    # pelo caminho: as outras referências no sys.path também têm um validate.py
    import importlib.util
    spec = importlib.util.spec_from_file_location('carimbo_validate',
                                                  os.path.join(AQUI, 'validate.py'))
    V = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(V)
    # original já gravado não é refeito: o MuPDF não gera os mesmos bytes duas
    # vezes, e trocar o original trocaria a amostra inteira
    out = {}
    for nome, f, _, _ in CASOS:
        caminho = os.path.join(DIR, nome + '.pdf')
        if f and f.startswith('arquivo:'):
            caminho = os.path.join(DIR, f[8:] + '.pdf')
        out[nome] = (open(caminho, 'rb').read() if os.path.exists(caminho) or not f
                     else getattr(V, f)())
    return out


def carimba(original, op, com_chave):
    final, info = C.stamp_pdf(original, dict({'date': DATA}, **op),
                              CHAVE if com_chave else None)
    return final, info


def gravar():
    os.makedirs(DIR, exist_ok=True)
    origs = originais()
    manifesto = {'format_version': C.FORMATO, 'date': DATA, 'key_hex': CHAVE.hex(),
                 'casos': []}
    for nome, _, op, com_chave in CASOS:
        o = origs[nome]
        final, info = carimba(o, op, com_chave)
        assert C.verify_stamp(final, CHAVE if com_chave else None)['reason'] == 'OK'
        open(os.path.join(DIR, nome + '.pdf'), 'wb').write(o)
        open(os.path.join(DIR, nome + '.carimbado.pdf'), 'wb').write(final)
        manifesto['casos'].append({'name': nome, 'options': op, 'key': com_chave,
                                   'info': info})
    with open(os.path.join(DIR, 'manifesto.json'), 'w', encoding='utf-8') as f:
        json.dump(manifesto, f, ensure_ascii=False, indent=2)
        f.write('\n')
    print('gravadas %d amostras em %s' % (len(CASOS), DIR))


def conferir():
    with open(os.path.join(DIR, 'manifesto.json'), encoding='utf-8') as f:
        man = json.load(f)
    falhas = 0
    nomes = [c['name'] for c in man['casos']]
    if nomes != [n for n, _, _, _ in CASOS]:
        print('FALHA: manifesto com casos diferentes de CASOS — rode sem --check')
        return 1
    for c in man['casos']:
        o = open(os.path.join(DIR, c['name'] + '.pdf'), 'rb').read()
        gravado = open(os.path.join(DIR, c['name'] + '.carimbado.pdf'), 'rb').read()
        final, info = carimba(o, c['options'], c['key'])
        ok = (final == gravado and info == c['info'] and
              info['final_sha256'] == hashlib.sha256(gravado).hexdigest() and
              C.verify_stamp(gravado, CHAVE if c['key'] else None)['reason'] == 'OK')
        print(('  ok    ' if ok else '  FALHA ') + c['name'])
        falhas += not ok
    if falhas:
        print('\nA referência não reproduz as amostras gravadas. Se a saída mudou,')
        print('é formato novo, não correção: o formato 1 está congelado.')
        return 1
    print('\nOK — %d amostras dos formatos 1 e 2 reproduzidas byte a byte' % len(nomes))
    return 0


if __name__ == '__main__':
    sys.exit(conferir() if '--check' in sys.argv else gravar() or 0)
