# -*- coding: utf-8 -*-
"""
Gera dev/tests/test_carimbo.sql a partir das amostras de `homologacao/`.

O teste do carimbo precisa dos PDFs da homologação cruzada dentro do banco, e
a SQL Window do PL/SQL Developer não lê arquivo: eles entram em hexadecimal,
como no diag_xrefstm.sql. Escrever isso à mão seria transcrever 37 KB de
hexadecimal; por isso o arquivo é gerado, e o `--check` (no CI) acusa quando
as amostras mudaram e o teste ficou para trás.

O que o teste prova, pelas três funções públicas:
  - Python emite, Oracle confere: o VerifyStamp dá OK para cada carimbado;
  - Oracle emite, Python confere: o StampPDF produz cada carimbado byte a
    byte, e o GetStampInfo traz os mesmos hashes e tamanhos;
  - cada motivo do VerifyStamp, provocado sobre uma amostra;
  - as recusas do StampPDF, com o código da faixa -20900 a -20909;
  - o mesmo arquivo com outro NLS e outro fuso na sessão (CA-08).

Uso:
  python dev/scripts/carimbo_reference/gen_teste.py           # grava
  python dev/scripts/carimbo_reference/gen_teste.py --check   # confere
"""
import io
import json
import os
import sys

AQUI = os.path.dirname(os.path.abspath(__file__))
RAIZ = os.path.dirname(os.path.dirname(os.path.dirname(AQUI)))
DIR = os.path.join(AQUI, 'homologacao')
SAIDA = os.path.join(RAIZ, 'dev', 'tests', 'test_carimbo.sql')


def bloco_hex(dados):
    hexa = dados.hex().upper()
    partes = [hexa[i:i + 76] for i in range(0, len(hexa), 76)] or ['']
    saida = "      '%s'" % partes[0]
    for p in partes[1:]:
        saida += "\n   || '%s'" % p
    return saida


def sql_str(s):
    return "'" + s.replace("'", "''") + "'"


CABECALHO = r"""--------------------------------------------------------------------------------
-- Teste: carimbo de integridade (HU-06, formato 1)
--
-- GERADO por dev/scripts/carimbo_reference/gen_teste.py a partir das amostras
-- da homologação cruzada -- não edite à mão.
--
-- As amostras foram emitidas pela referência em Python, conferida contra
-- qpdf, MuPDF e zxing-cpp. Este teste prova a porta pelas três funções
-- públicas:
--
--   1. Python emite, Oracle confere: VerifyStamp = OK em cada carimbado.
--   2. Oracle emite, Python confere: StampPDF do original, com as mesmas
--      opções, data e chave, dá o MESMO arquivo, byte a byte. É o que
--      garante que um documento emitido por uma versão é reconstruído por
--      qualquer outra: o formato 1 é congelado.
--   3. Cada motivo do VerifyStamp, provocado sobre uma amostra. As trocas de
--      bytes mantêm o tamanho, para nenhum offset se deslocar e o motivo ser
--      o do campo trocado.
--   4. As recusas do StampPDF, cada uma com o código da faixa.
--   5. GetStampInfo vazio depois de um StampPDF que falhou e do Reset.
--   6. CA-08: o mesmo arquivo com NLS_NUMERIC_CHARACTERS ',.' e outro fuso.
--
-- Execute na SQL Window do PL/SQL Developer (F8).
--------------------------------------------------------------------------------

DECLARE
  l_ok    PLS_INTEGER := 0;
  l_mau   PLS_INTEGER := 0;
  co_data CONSTANT VARCHAR2(20) := '%(data)s';
  co_chave CONSTANT RAW(32) := HEXTORAW('%(chave)s');

  TYPE t_amostra IS RECORD (nome VARCHAR2(60), opcoes VARCHAR2(4000), com_chave BOOLEAN,
                            original_sha256 VARCHAR2(64), final_sha256 VARCHAR2(64),
                            final_size NUMBER, orig BLOB, carimbado BLOB);
  TYPE t_amostras IS TABLE OF t_amostra INDEX BY PLS_INTEGER;
  g_am t_amostras;

  FUNCTION doc(p_hex VARCHAR2) RETURN BLOB IS
    l_b BLOB;
  BEGIN
    DBMS_LOB.CREATETEMPORARY(l_b, TRUE);
    IF p_hex IS NOT NULL THEN
      DBMS_LOB.WRITEAPPEND(l_b, LENGTH(p_hex) / 2, HEXTORAW(p_hex));
    END IF;
    RETURN l_b;
  END doc;

  PROCEDURE amostra(p_nome VARCHAR2, p_opcoes VARCHAR2, p_chave BOOLEAN,
                    p_hash VARCHAR2, p_hash_final VARCHAR2, p_tam_final NUMBER,
                    p_orig VARCHAR2, p_carimbado VARCHAR2) IS
    l_a t_amostra;
  BEGIN
    l_a.nome := p_nome; l_a.opcoes := p_opcoes; l_a.com_chave := p_chave;
    l_a.original_sha256 := p_hash; l_a.final_sha256 := p_hash_final;
    l_a.final_size := p_tam_final;
    l_a.orig := doc(p_orig); l_a.carimbado := doc(p_carimbado);
    g_am(g_am.COUNT + 1) := l_a;
  END amostra;

  PROCEDURE confere(p_nome VARCHAR2, p_cond BOOLEAN, p_det VARCHAR2 DEFAULT NULL) IS
  BEGIN
    IF p_cond THEN
      l_ok := l_ok + 1;
      DBMS_OUTPUT.PUT_LINE('  [PASS] ' || p_nome);
    ELSE
      l_mau := l_mau + 1;
      DBMS_OUTPUT.PUT_LINE('  [FAIL] ' || p_nome || CASE WHEN p_det IS NOT NULL
                                                        THEN ': ' || p_det END);
    END IF;
  END confere;

  -- cópia com p_velho trocado por p_novo, do mesmo tamanho, na 1ª ocorrência
  FUNCTION troca(p_b BLOB, p_velho VARCHAR2, p_novo VARCHAR2) RETURN BLOB IS
    l_c BLOB;
    l_p NUMBER;
  BEGIN
    DBMS_LOB.CREATETEMPORARY(l_c, TRUE);
    DBMS_LOB.COPY(l_c, p_b, DBMS_LOB.GETLENGTH(p_b), 1, 1);
    l_p := DBMS_LOB.INSTR(l_c, UTL_RAW.CAST_TO_RAW(p_velho), 1, 1);
    IF l_p > 0 THEN
      DBMS_LOB.WRITE(l_c, LENGTH(p_novo), l_p, UTL_RAW.CAST_TO_RAW(p_novo));
    END IF;
    RETURN l_c;
  END troca;

  -- os primeiros p_n bytes
  FUNCTION corta(p_b BLOB, p_n NUMBER) RETURN BLOB IS
    l_c BLOB;
  BEGIN
    DBMS_LOB.CREATETEMPORARY(l_c, TRUE);
    DBMS_LOB.COPY(l_c, p_b, p_n, 1, 1);
    RETURN l_c;
  END corta;

  -- motivo do VerifyStamp
  PROCEDURE motivo(p_nome VARCHAR2, p_pdf BLOB, p_chave RAW, p_exige VARCHAR2,
                   p_esperado VARCHAR2) IS
    l_r JSON_OBJECT_T;
  BEGIN
    l_r := PL_FPDF.VerifyStamp(p_pdf, p_chave, p_exige);
    confere(p_nome || ': ' || p_esperado,
            l_r.get_string('reason') = p_esperado
            AND l_r.get_boolean('valid') = (p_esperado = 'OK'),
            'veio ' || l_r.to_string);
  EXCEPTION
    WHEN OTHERS THEN
      confere(p_nome || ': ' || p_esperado, FALSE, SQLERRM);
  END motivo;

  -- recusa do StampPDF
  PROCEDURE recusa(p_nome VARCHAR2, p_pdf BLOB, p_opcoes VARCHAR2, p_chave RAW,
                   p_codigo PLS_INTEGER) IS
    l_b BLOB;
  BEGIN
    l_b := PL_FPDF.StampPDF(p_pdf, CASE WHEN p_opcoes IS NOT NULL
                                        THEN JSON_OBJECT_T(p_opcoes) END, p_chave);
    confere(p_nome || ': ' || p_codigo, FALSE, 'não recusou');
  EXCEPTION
    WHEN OTHERS THEN
      confere(p_nome || ': ' || p_codigo, SQLCODE = p_codigo, SQLERRM);
  END recusa;

  -- um PDF mínimo, montado aqui: xref clássica com os offsets calculados
  FUNCTION minimo(p_catalogo VARCHAR2, p_extra VARCHAR2 DEFAULT NULL) RETURN BLOB IS
    l_b    BLOB;
    TYPE t_o IS TABLE OF VARCHAR2(400) INDEX BY PLS_INTEGER;
    l_o    t_o;
    l_off  t_o;
    l_x    NUMBER;
    PROCEDURE app(t VARCHAR2) IS
    BEGIN
      DBMS_LOB.WRITEAPPEND(l_b, LENGTH(t), UTL_RAW.CAST_TO_RAW(t));
    END app;
  BEGIN
    l_o(1) := p_catalogo;
    l_o(2) := '<</Type/Pages/Count 1/Kids[3 0 R]>>';
    l_o(3) := '<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]>>';
    l_o(4) := NVL(p_extra, '<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>');
    DBMS_LOB.CREATETEMPORARY(l_b, TRUE);
    app('%%PDF-1.7' || CHR(10));
    FOR i IN 1 .. 4 LOOP
      l_off(i) := TO_CHAR(DBMS_LOB.GETLENGTH(l_b));
      app(i || ' 0 obj' || CHR(10) || l_o(i) || CHR(10) || 'endobj' || CHR(10));
    END LOOP;
    l_x := DBMS_LOB.GETLENGTH(l_b);
    app('xref' || CHR(10) || '0 5' || CHR(10) || '0000000000 65535 f ' || CHR(10));
    FOR i IN 1 .. 4 LOOP
      app(LPAD(l_off(i), 10, '0') || ' 00000 n ' || CHR(10));
    END LOOP;
    app('trailer' || CHR(10) || '<</Size 5/Root 1 0 R>>' || CHR(10) || 'startxref'
        || CHR(10) || l_x || CHR(10) || '%%%%EOF' || CHR(10));
    RETURN l_b;
  END minimo;

  PROCEDURE carrega IS
  BEGIN
"""

MEIO = r"""  END carrega;

  PROCEDURE homologacao IS
    l_b    BLOB;
    l_info JSON_OBJECT_T;
    l_ch   RAW(32);
  BEGIN
    DBMS_OUTPUT.PUT_LINE('-- 1. Python emite, Oracle confere');
    FOR i IN 1 .. g_am.COUNT LOOP
      l_ch := CASE WHEN g_am(i).com_chave THEN co_chave END;
      motivo(g_am(i).nome, g_am(i).carimbado, l_ch, NULL, 'OK');
    END LOOP;
    DBMS_OUTPUT.PUT_LINE('-- 2. Oracle emite, Python confere (byte a byte)');
    FOR i IN 1 .. g_am.COUNT LOOP
      BEGIN
        l_ch := CASE WHEN g_am(i).com_chave THEN co_chave END;
        l_b := PL_FPDF.StampPDF(g_am(i).orig, JSON_OBJECT_T(g_am(i).opcoes), l_ch);
        l_info := PL_FPDF.GetStampInfo;
        confere(g_am(i).nome || ': mesmo arquivo',
                DBMS_LOB.GETLENGTH(l_b) = DBMS_LOB.GETLENGTH(g_am(i).carimbado)
                AND DBMS_LOB.COMPARE(l_b, g_am(i).carimbado) = 0,
                DBMS_LOB.GETLENGTH(l_b) || ' bytes; esperado '
                || DBMS_LOB.GETLENGTH(g_am(i).carimbado));
        confere(g_am(i).nome || ': GetStampInfo',
                l_info.get_string('original_sha256') = g_am(i).original_sha256
                AND l_info.get_string('final_sha256') = g_am(i).final_sha256
                AND l_info.get_number('final_size') = g_am(i).final_size,
                l_info.to_string);
      EXCEPTION
        WHEN OTHERS THEN
          confere(g_am(i).nome || ': StampPDF', FALSE, SQLERRM);
      END;
    END LOOP;
  END homologacao;

  PROCEDURE motivos IS
    a    BLOB := g_am(1).carimbado;          -- nível A
    b    BLOB := g_am(2).carimbado;          -- nível B
    l_t  NUMBER := DBMS_LOB.GETLENGTH(g_am(1).orig);
    l_mac VARCHAR2(64);
    l_p  NUMBER;
    l_c  BLOB;
    PROCEDURE app(t VARCHAR2) IS
    BEGIN
      DBMS_LOB.WRITEAPPEND(l_c, LENGTH(t), UTL_RAW.CAST_TO_RAW(t));
    END app;
  BEGIN
    DBMS_OUTPUT.PUT_LINE('-- 3. Cada motivo do VerifyStamp');
    motivo('sem carimbo', g_am(1).orig, NULL, NULL, 'NO_STAMP');
    motivo('PDF ilegível', doc(RAWTOHEX(UTL_RAW.CAST_TO_RAW('%%PDF-1.7 lixo'))), NULL, NULL,
           'INVALID_PDF');
    motivo('formato 3', troca(b, '/V 1/', '/V 3/'), co_chave, NULL, 'UNSUPPORTED_FORMAT');
    motivo('/Alg desconhecido', troca(a, '/Alg /SHA256', '/Alg /SHA999'), NULL, NULL,
           'INVALID_STAMP');
    motivo('nível A com p_require B', a, NULL, 'B', 'INSUFFICIENT_LEVEL');
    motivo('nível A com chave', a, co_chave, NULL, 'INSUFFICIENT_LEVEL');
    motivo('nível B sem chave', b, NULL, NULL, 'KEY_REQUIRED');
    motivo('cortado na revisão do carimbo', corta(a, l_t + 40), NULL, NULL, 'TRUNCATED');
    motivo('cortado no fim do original', corta(a, l_t), NULL, NULL, 'NO_STAMP');
    motivo('byte do original trocado', troca(a, 'Pagina 1', 'Xagina 1'), NULL, NULL,
           'HASH_MISMATCH');
    motivo('chave errada', b, HEXTORAW(RPAD('00', 64, '00')), NULL, 'AUTHENTICATION_FAILED');
    l_p := DBMS_LOB.INSTR(b, UTL_RAW.CAST_TO_RAW('/MAC ('), 1, 1);
    l_mac := UTL_RAW.CAST_TO_VARCHAR2(DBMS_LOB.SUBSTR(b, 64, l_p + 6));
    motivo('/MAC editado', troca(b, l_mac, RPAD('0', 64, '0')), co_chave, NULL,
           'AUTHENTICATION_FAILED');
    motivo('texto do carimbo editado', troca(a, 'Carimbo de', 'Carimbo DE'), NULL, NULL,
           'STAMP_MODIFIED');
    -- formato 2: a data autenticada tem milissegundos, e um a mais é pego
    motivo('formato 2: um milissegundo a mais no /Date',
           troca(g_am(8).carimbado, '45.327Z)', '45.328Z)'), co_chave, NULL, 'AUTHENTICATION_FAILED');
    motivo('formato 2 com /V 1', troca(g_am(8).carimbado, '/V 2/', '/V 1/'), co_chave, NULL,
           'INVALID_STAMP');
    -- revisão posterior bem formada que não aponta o dicionário
    DBMS_LOB.CREATETEMPORARY(l_c, TRUE);
    DBMS_LOB.COPY(l_c, a, DBMS_LOB.GETLENGTH(a), 1, 1);
    l_p := DBMS_LOB.GETLENGTH(l_c);
    app('1 0 obj' || CHR(10) || '<</Type/Catalog/Pages 2 0 R>>' || CHR(10) || 'endobj' || CHR(10));
    motivo('revisão posterior (bytes depois do carimbo)', l_c, NULL, NULL, 'LATER_REVISION');
  END motivos;

  PROCEDURE recusas IS
    l_b BLOB;
    l_g BLOB;
    l_r JSON_OBJECT_T;
  BEGIN
    DBMS_OUTPUT.PUT_LINE('-- 4. Recusas do StampPDF');
    recusa('PDF nulo', NULL, NULL, NULL, -20900);
    recusa('opção desconhecida', g_am(1).orig, '{"foo": {}}', NULL, -20901);
    recusa('data impossível', g_am(1).orig, '{"date": "2026-02-30T00:00:00Z"}', NULL, -20901);
    recusa('carimbo fora da página', g_am(1).orig, '{"position": {"x": 500, "y": 10}}', NULL, -20901);
    recusa('layout complete sem QR', g_am(1).orig,
           '{"appearance": {"layout": "complete"}, "qr": {"enabled": false}}', NULL, -20901);
    recusa('idioma sem layout', g_am(1).orig, '{"appearance": {"language": "en"}}', NULL, -20901);
    recusa('data com quatro casas', g_am(1).orig,
           '{"appearance": {"layout": "minimal"}, "date": "2026-12-01T13:08:45.3271Z"}', NULL, -20901);
    recusa('chave de 31 bytes', g_am(1).orig, NULL, UTL_RAW.SUBSTR(co_chave, 1, 31), -20902);
    recusa('PDF malformado', doc(RAWTOHEX(UTL_RAW.CAST_TO_RAW('%%PDF-1.7 lixo'))), NULL, NULL, -20903);
    recusa('PDF assinado', minimo('<</Type/Catalog/Pages 2 0 R/AcroForm<</Fields[]/SigFlags 3>>>>'),
           NULL, NULL, -20904);
    recusa('PDF já carimbado', g_am(1).carimbado, NULL, NULL, -20905);
    recusa('PDF sem páginas', troca(minimo('<</Type/Catalog/Pages 2 0 R>>'),
                                    '/Count 1/Kids[3 0 R]', '/Count 0/Kids[     ]'), NULL, NULL, -20906);
    -- um byte acima do limite: o tamanho é conferido antes de qualquer leitura
    DBMS_LOB.CREATETEMPORARY(l_g, TRUE);
    WHILE DBMS_LOB.GETLENGTH(l_g) + 32000 <= 52428800 LOOP
      DBMS_LOB.WRITEAPPEND(l_g, 32000, UTL_RAW.COPIES(HEXTORAW('20'), 32000));
    END LOOP;
    DBMS_LOB.WRITEAPPEND(l_g, 52428801 - DBMS_LOB.GETLENGTH(l_g),
                         UTL_RAW.COPIES(HEXTORAW('20'), 52428801 - DBMS_LOB.GETLENGTH(l_g)));
    recusa('um byte acima do limite', l_g, NULL, NULL, -20907);
    DBMS_LOB.FREETEMPORARY(l_g);

    DBMS_OUTPUT.PUT_LINE('-- 5. GetStampInfo');
    l_b := PL_FPDF.StampPDF(g_am(1).orig, JSON_OBJECT_T(g_am(1).opcoes));
    confere('preenchido depois do StampPDF',
            PL_FPDF.GetStampInfo().get_string('level') = 'A');
    recusa('StampPDF que falha', g_am(1).carimbado, NULL, NULL, -20905);
    confere('vazio depois de um StampPDF que falhou', PL_FPDF.GetStampInfo().get_size = 0);
    l_b := PL_FPDF.StampPDF(g_am(2).orig, JSON_OBJECT_T(g_am(2).opcoes), co_chave);
    confere('nível B traz a tag, e nunca a chave',
            PL_FPDF.GetStampInfo().has('authentication_tag')
            AND INSTR(PL_FPDF.GetStampInfo().to_string, LOWER(RAWTOHEX(co_chave))) = 0);
    -- estado isolado entre chamadas: o VerifyStamp não mexe no GetStampInfo,
    -- e o SHA-256 guardado por uma chamada (para continuar o hash do
    -- original no do arquivo final) não vaza para a seguinte
    l_r := PL_FPDF.VerifyStamp(g_am(1).carimbado);
    l_r := PL_FPDF.VerifyStamp(g_am(1).orig);
    confere('o VerifyStamp não mexe no GetStampInfo',
            PL_FPDF.GetStampInfo().get_string('level') = 'B');
    l_b := PL_FPDF.StampPDF(g_am(1).orig, JSON_OBJECT_T(g_am(1).opcoes));
    confere('StampPDF depois de outras chamadas: mesmo arquivo',
            DBMS_LOB.COMPARE(l_b, g_am(1).carimbado) = 0
            AND DBMS_LOB.GETLENGTH(l_b) = DBMS_LOB.GETLENGTH(g_am(1).carimbado)
            AND PL_FPDF.GetStampInfo().get_string('final_sha256') = g_am(1).final_sha256);
    PL_FPDF.Reset;
    confere('vazio depois do Reset', PL_FPDF.GetStampInfo().get_size = 0);
  END recusas;

  PROCEDURE nls IS
    l_b BLOB;
  BEGIN
    DBMS_OUTPUT.PUT_LINE('-- 6. CA-08: outro NLS e outro fuso');
    EXECUTE IMMEDIATE 'ALTER SESSION SET NLS_NUMERIC_CHARACTERS = '',.''';
    EXECUTE IMMEDIATE 'ALTER SESSION SET TIME_ZONE = ''-03:00''';
    l_b := PL_FPDF.StampPDF(g_am(2).orig, JSON_OBJECT_T(g_am(2).opcoes), co_chave);
    confere('mesmo arquivo com vírgula decimal e fuso -03:00',
            DBMS_LOB.COMPARE(l_b, g_am(2).carimbado) = 0
            AND DBMS_LOB.GETLENGTH(l_b) = DBMS_LOB.GETLENGTH(g_am(2).carimbado));
    motivo('e confere', g_am(2).carimbado, co_chave, NULL, 'OK');
    EXECUTE IMMEDIATE 'ALTER SESSION SET NLS_NUMERIC_CHARACTERS = ''.,''';
    EXECUTE IMMEDIATE 'ALTER SESSION SET TIME_ZONE = LOCAL';
  EXCEPTION
    WHEN OTHERS THEN
      confere('NLS e fuso', FALSE, SQLERRM);
      EXECUTE IMMEDIATE 'ALTER SESSION SET NLS_NUMERIC_CHARACTERS = ''.,''';
      EXECUTE IMMEDIATE 'ALTER SESSION SET TIME_ZONE = LOCAL';
  END nls;

BEGIN
  DBMS_OUTPUT.PUT_LINE('==== Carimbo de integridade (HU-06, formato 1) ====');
  carrega;
  homologacao;
  motivos;
  recusas;
  nls;
  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE(l_ok || ' passou | ' || l_mau || ' falhou');
END;
/
"""


def gerar():
    man = json.load(io.open(os.path.join(DIR, 'manifesto.json'), encoding='utf-8'))
    corpo = []
    for c in man['casos']:
        op = dict({'date': man['date']}, **c['options'])
        orig = open(os.path.join(DIR, c['name'] + '.pdf'), 'rb').read()
        carimbado = open(os.path.join(DIR, c['name'] + '.carimbado.pdf'), 'rb').read()
        corpo.append("    amostra(%s,\n      %s,\n      %s, %s, %s, %d,\n%s,\n%s);"
                     % (sql_str(c['name']), sql_str(json.dumps(op, ensure_ascii=False)),
                        'TRUE' if c['key'] else 'FALSE', sql_str(c['info']['original_sha256']),
                        sql_str(c['info']['final_sha256']), c['info']['final_size'],
                        bloco_hex(orig), bloco_hex(carimbado)))
    cab = CABECALHO.replace('%(data)s', man['date']).replace('%(chave)s', man['key_hex'].upper())
    # %% vira % no cabeçalho: os literais de PDF usam '%PDF' e '%%EOF'
    cab = cab.replace('%%', '%')
    meio = MEIO.replace('%%', '%')
    return cab + '\n'.join(corpo) + '\n' + meio


def main():
    texto = gerar()
    if '--check' in sys.argv:
        atual = io.open(SAIDA, encoding='utf-8').read() if os.path.exists(SAIDA) else ''
        if atual != texto:
            print('%s está desatualizado em relação às amostras.' % os.path.relpath(SAIDA, RAIZ))
            print('Rode: python dev/scripts/carimbo_reference/gen_teste.py')
            return 1
        print('OK — %s corresponde às amostras' % os.path.relpath(SAIDA, RAIZ))
        return 0
    io.open(SAIDA, 'w', encoding='utf-8').write(texto)
    print('%s: %d linhas' % (os.path.relpath(SAIDA, RAIZ), texto.count('\n')))
    return 0


if __name__ == '__main__':
    sys.exit(main())
