--------------------------------------------------------------------------------
-- PL_FPDF - Carimbo de status (HU-11): Aprovado, Cancelado, Rascunho...
--
-- StatusStamp desenha na página corrente do documento em geração;
-- AddStatusStamp guarda o pedido para o OutputModifiedPDF desenhar sobre o
-- PDF carregado. Tudo se afere no BLOB: operadores, recursos e o que muda
-- depois do carimbo. A régua de geometria (posição lida pelo MuPDF) e o
-- qpdf --check ficam no run_tests.py, que tem as ferramentas.
--
-- NADA aqui depende de coisa fora do schema. Sem V$, sem DBA, sem rede.
--
-- Roda na SQL Window do PL/SQL Developer (F8). Só SQL e PL/SQL.
--------------------------------------------------------------------------------

DECLARE
  -- TODAS as variáveis vêm ANTES do primeiro subprograma local.
  l_total  PLS_INTEGER := 0;
  l_ok     PLS_INTEGER := 0;
  l_falhas PLS_INTEGER := 0;
  l_skip   PLS_INTEGER := 0;

  l_pdf    BLOB;
  l_pdf2   BLOB;
  l_base   BLOB;
  l_n      NUMBER;
  l_n2     NUMBER;
  l_a      VARCHAR2(32767);
  l_b      VARCHAR2(32767);
  l_json   JSON_OBJECT_T;

  PROCEDURE caso(p_nome VARCHAR2) IS
  BEGIN
    l_total := l_total + 1;
    DBMS_OUTPUT.PUT_LINE('');
    DBMS_OUTPUT.PUT_LINE('Caso ' || l_total || ': ' || p_nome);
    DBMS_OUTPUT.PUT_LINE(RPAD('-', 70, '-'));
  END caso;

  PROCEDURE passou(p_msg VARCHAR2) IS
  BEGIN
    l_ok := l_ok + 1;
    DBMS_OUTPUT.PUT_LINE('  [PASS] ' || p_msg);
  END passou;

  PROCEDURE falhou(p_msg VARCHAR2) IS
  BEGIN
    l_falhas := l_falhas + 1;
    DBMS_OUTPUT.PUT_LINE('  [FAIL] ' || p_msg);
  END falhou;

  PROCEDURE confere(p_cond BOOLEAN, p_msg VARCHAR2) IS
  BEGIN
    IF p_cond THEN
      passou(p_msg);
    ELSE
      falhou(p_msg);
    END IF;
  END confere;

  FUNCTION acha(p_blob IN BLOB, p_txt IN VARCHAR2, p_nth IN PLS_INTEGER DEFAULT 1)
    RETURN PLS_INTEGER IS
  BEGIN
    RETURN DBMS_LOB.INSTR(p_blob, UTL_RAW.CAST_TO_RAW(p_txt), 1, p_nth);
  END acha;

  -- quantas vezes o texto aparece no arquivo
  FUNCTION conta(p_blob IN BLOB, p_txt IN VARCHAR2) RETURN PLS_INTEGER IS
    l_k PLS_INTEGER := 0;
  BEGIN
    WHILE acha(p_blob, p_txt, l_k + 1) > 0 LOOP
      l_k := l_k + 1;
    END LOOP;
    RETURN l_k;
  END conta;

  -- o trecho do fluxo entre a 1ª ocorrência de p_ini e a de p_fim depois dela
  FUNCTION trecho(p_blob IN BLOB, p_ini IN VARCHAR2, p_fim IN VARCHAR2)
    RETURN VARCHAR2 IS
    l_i PLS_INTEGER := acha(p_blob, p_ini);
    l_f PLS_INTEGER;
  BEGIN
    IF l_i = 0 THEN
      RETURN NULL;
    END IF;
    l_f := DBMS_LOB.INSTR(p_blob, UTL_RAW.CAST_TO_RAW(p_fim), l_i, 1);
    IF l_f = 0 THEN
      RETURN NULL;
    END IF;
    RETURN UTL_RAW.CAST_TO_VARCHAR2(DBMS_LOB.SUBSTR(p_blob,
             LEAST(l_f - l_i, 32000), l_i));
  END trecho;

  PROCEDURE novo_doc IS
  BEGIN
    PL_FPDF.Reset;
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.SetCompression(FALSE);
    PL_FPDF.AddPage;
    PL_FPDF.SetFont('Courier', '', 10);
  END novo_doc;

  -- o erro que a chamada levanta, ou 0
  FUNCTION erro_de(p_status IN VARCHAR2, p_opc IN VARCHAR2,
                   p_carregado IN BOOLEAN DEFAULT FALSE) RETURN NUMBER IS
  BEGIN
    IF p_carregado THEN
      PL_FPDF.AddStatusStamp(p_status,
        CASE WHEN p_opc IS NOT NULL THEN JSON_OBJECT_T(p_opc) END);
    ELSE
      PL_FPDF.StatusStamp(p_status,
        CASE WHEN p_opc IS NOT NULL THEN JSON_OBJECT_T(p_opc) END);
    END IF;
    RETURN 0;
  EXCEPTION
    WHEN OTHERS THEN
      RETURN SQLCODE;
  END erro_de;

  PROCEDURE espera_erro(p_cod IN NUMBER, p_status IN VARCHAR2,
                        p_opc IN VARCHAR2, p_msg IN VARCHAR2,
                        p_carregado IN BOOLEAN DEFAULT FALSE) IS
    l_c NUMBER := erro_de(p_status, p_opc, p_carregado);
  BEGIN
    confere(l_c = p_cod, p_msg || ': ' || CASE WHEN l_c = 0 THEN 'aceito'
                                               ELSE 'ORA' || l_c END);
  END espera_erro;

BEGIN
  DBMS_OUTPUT.PUT_LINE('PL_FPDF - Carimbo de status (HU-11)');
  DBMS_OUTPUT.PUT_LINE(RPAD('=', 70, '='));

  --------------------------------------------------------------------------
  caso('StatusStamp APROVADO: cor, opacidade e texto no fluxo da página');
  --------------------------------------------------------------------------
  novo_doc;
  PL_FPDF.StatusStamp('APROVADO');
  l_pdf := PL_FPDF.OutputBlob;
  confere(acha(l_pdf, '(APROVADO) Tj') > 0, 'o título sai no fluxo');
  confere(acha(l_pdf, '.12 .48 .2 RG') > 0, 'a moldura sai em verde 1E7B34');
  confere(acha(l_pdf, '/GSwm085 gs') > 0, 'a opacidade padrão é 0,85');
  confere(acha(l_pdf, '/ExtGState <<') > 0
          AND acha(l_pdf, '/GSwm085 << /Type /ExtGState /ca .85 /CA .85 >>') > 0,
          'o /ExtGState entra no dicionário de recursos');
  confere(acha(l_pdf, '/BaseFont /Helvetica-Bold') > 0,
          'a Helvetica-Bold do título é registrada');

  --------------------------------------------------------------------------
  caso('StatusStamp sem carimbo não mexe nos recursos');
  --------------------------------------------------------------------------
  novo_doc;
  PL_FPDF.Cell(0, 6, 'sem carimbo');
  l_pdf := PL_FPDF.OutputBlob;
  confere(acha(l_pdf, '/ExtGState') = 0, 'nenhum /ExtGState sem carimbo');

  --------------------------------------------------------------------------
  caso('Fonte e estado gráfico voltam ao que eram');
  --------------------------------------------------------------------------
  novo_doc;
  l_n := PL_FPDF.GetStringWidth('Medida');
  PL_FPDF.StatusStamp('PAGO', JSON_OBJECT_T('{"lines": ["17/12/2026"]}'));
  l_n2 := PL_FPDF.GetStringWidth('Medida');
  confere(l_n = l_n2, 'a largura medida na fonte corrente não mudou ('
          || l_n || ' e ' || l_n2 || ')');
  PL_FPDF.Cell(0, 6, 'depois');
  l_pdf := PL_FPDF.OutputBlob;
  l_a := trecho(l_pdf, 'q' || CHR(10) || 'BT /F', '(depois)');
  confere(l_a IS NOT NULL AND REGEXP_LIKE(l_a, 'Q Q\s+Q\s+BT'),
          'o desenho fecha os q/Q antes do texto seguinte');

  --------------------------------------------------------------------------
  caso('RASCUNHO: faixa diagonal, cinza, opacidade 0,18');
  --------------------------------------------------------------------------
  novo_doc;
  PL_FPDF.StatusStamp('RASCUNHO');
  l_pdf := PL_FPDF.OutputBlob;
  confere(acha(l_pdf, '(RASCUNHO) Tj') > 0, 'o título sai');
  confere(acha(l_pdf, '/GSwm018 gs') > 0, 'a opacidade da faixa é 0,18');
  confere(acha(l_pdf, '.42 .45 .5 rg') > 0, 'a cor é o cinza 6B7280');
  -- A4 em retrato: a diagonal tem atan(842/595) = 54,7 graus
  confere(acha(l_pdf, '.57733 .81651 -.81651 .57733 0 0 cm') > 0,
          'a faixa segue a diagonal da página');

  --------------------------------------------------------------------------
  caso('Status em inglês sai em inglês; language troca o idioma');
  --------------------------------------------------------------------------
  novo_doc;
  PL_FPDF.StatusStamp('VOID');
  PL_FPDF.StatusStamp('APPROVED', JSON_OBJECT_T('{"language": "pt-BR", "position": "base-direita"}'));
  l_pdf := PL_FPDF.OutputBlob;
  confere(acha(l_pdf, '(VOID) Tj') > 0, 'VOID sai em inglês');
  confere(acha(l_pdf, '(APROVADO) Tj') > 0, 'APPROVED com pt-BR sai APROVADO');

  --------------------------------------------------------------------------
  caso('CANCELADO: desgaste e X por padrão');
  --------------------------------------------------------------------------
  novo_doc;
  PL_FPDF.StatusStamp('CANCELADO');
  l_pdf := PL_FPDF.OutputBlob;
  confere(acha(l_pdf, 'W* n') > 0, 'o recorte do desgaste está no fluxo');
  confere(acha(l_pdf, ' l S 28 ') > 0 AND acha(l_pdf, '/GSwm051 gs') > 0,
          'o X de canto a canto sai com 60% da opacidade');

  --------------------------------------------------------------------------
  caso('Desgaste reprodutível: mesma semente, mesmos bytes');
  --------------------------------------------------------------------------
  novo_doc;
  PL_FPDF.StatusStamp('CANCELADO', JSON_OBJECT_T('{"seed": 42}'));
  l_pdf := PL_FPDF.OutputBlob;
  novo_doc;
  PL_FPDF.StatusStamp('CANCELADO', JSON_OBJECT_T('{"seed": 42}'));
  l_pdf2 := PL_FPDF.OutputBlob;
  l_a := trecho(l_pdf, '/GSwm085 gs', 'W* n');
  l_b := trecho(l_pdf2, '/GSwm085 gs', 'W* n');
  confere(l_a IS NOT NULL AND l_a = l_b, 'o desgaste é idêntico nas duas execuções ('
          || LENGTH(l_a) || ' bytes)');
  novo_doc;
  PL_FPDF.StatusStamp('CANCELADO', JSON_OBJECT_T('{"seed": 43}'));
  l_pdf2 := PL_FPDF.OutputBlob;
  l_b := trecho(l_pdf2, '/GSwm085 gs', 'W* n');
  confere(l_a <> l_b, 'outra semente, outro desgaste');

  --------------------------------------------------------------------------
  caso('Selo: texto curvo, um caractere por vez');
  --------------------------------------------------------------------------
  novo_doc;
  PL_FPDF.StatusStamp('APROVADO', JSON_OBJECT_T(
    '{"style": "selo", "lines": ["CONFERIDO", "17 DEZ 2026"]}'));
  l_pdf := PL_FPDF.OutputBlob;
  confere(conta(l_pdf, ' Tm (') = LENGTH('CONFERIDO') + LENGTH('17 DEZ 2026'),
          'um Tm por caractere dos dois arcos (' || conta(l_pdf, ' Tm (') || ')');
  confere(acha(l_pdf, '(APROVADO) Tj') > 0, 'o status no centro');

  --------------------------------------------------------------------------
  caso('Opções: texto personalizado com acento, borda, ângulo, fundo');
  --------------------------------------------------------------------------
  novo_doc;
  PL_FPDF.StatusStamp('PERSONALIZADO', JSON_OBJECT_T(
    '{"text": "CÓPIA — SEM VALOR", "border": "tracejada", "angle": 0,'
    || ' "background": true, "color": "#AA00AA", "radius": 0}'));
  l_pdf := PL_FPDF.OutputBlob;
  -- o texto vai em WinAnsi, com escape octal: Ó é o byte 323 e o travessão, 227
  confere(acha(l_pdf, '(C\323PIA \227 SEM VALOR) Tj') > 0,
          'o texto acentuado sai em WinAnsi');
  confere(acha(l_pdf, '] 0 d') > 0, 'a borda tracejada usa o operador d');
  confere(acha(l_pdf, '/GSwm070 gs 1 1 1 rg') > 0, 'o fundo branco a 70%');
  confere(acha(l_pdf, '.67 0 .67 RG') > 0, 'a cor com # é aceita');
  confere(acha(l_pdf, '1 0 -0 1 0 0 cm') > 0 OR acha(l_pdf, '1 0 0 1 0 0 cm') > 0,
          'ângulo 0 não gira');

  --------------------------------------------------------------------------
  caso('Erros: cada recusa com o seu código');
  --------------------------------------------------------------------------
  novo_doc;
  espera_erro(-20910, 'APROVADISSIMO', NULL, 'status desconhecido');
  espera_erro(-20910, 'PERSONALIZADO', NULL, 'PERSONALIZADO sem text');
  espera_erro(-20911, 'PERSONALIZADO', '{"text": "' || RPAD('X', 31, 'X') || '"}',
              'texto com 31 caracteres');
  espera_erro(-20911, 'PERSONALIZADO', '{"text": "ok ' || UNISTR('\2713') || '"}',
              'texto fora de WinAnsi');
  espera_erro(-20912, 'APROVADO', '{"colour": "FF0000"}', 'opção desconhecida');
  espera_erro(-20912, 'APROVADO', '{"pages": "1"}', 'pages no StatusStamp');
  espera_erro(-20912, 'APROVADO', '{"style": "oval"}', 'estilo fora da lista');
  espera_erro(-20912, 'APROVADO', '{"texture": "sim"}', 'texture que não é lógico');
  espera_erro(-20913, 'APROVADO', '{"color": "verde"}', 'cor que não é RRGGBB');
  espera_erro(-20914, 'APROVADO', '{"angle": 120}', 'ângulo fora de -90..90');
  espera_erro(-20914, 'APROVADO', '{"opacity": 0}', 'opacidade zero');
  espera_erro(-20914, 'APROVADO', '{"angle": "12"}', 'ângulo em texto');
  espera_erro(-20915, 'APROVADO', '{"lines": ["a", "b", "c", "d"]}', 'quatro linhas');
  espera_erro(-20915, 'APROVADO', '{"style": "selo", "lines": ["a", "b", "c"]}',
              'três linhas no selo');
  espera_erro(-20915, 'APROVADO', '{"lines": [" "]}', 'linha vazia');
  espera_erro(-20918, 'APROVADO', '{"position": {"x": 500, "y": 10}}',
              'centro fora da página');
  PL_FPDF.Reset;
  PL_FPDF.Init('P', 'mm', 'A4');
  espera_erro(-20916, 'APROVADO', NULL, 'sem página aberta');
  PL_FPDF.Reset;
  espera_erro(-20916, 'APROVADO', NULL, 'AddStatusStamp sem PDF carregado', TRUE);

  --------------------------------------------------------------------------
  caso('AddStatusStamp: desenhado pelo OutputModifiedPDF, nas páginas pedidas');
  --------------------------------------------------------------------------
  novo_doc;
  PL_FPDF.Cell(0, 6, 'pagina 1');
  PL_FPDF.AddPage;
  PL_FPDF.Cell(0, 6, 'pagina 2');
  PL_FPDF.AddPage;
  PL_FPDF.Cell(0, 6, 'pagina 3');
  l_base := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;
  PL_FPDF.LoadPDF(l_base);
  PL_FPDF.AddStatusStamp('PAGO', JSON_OBJECT_T('{"pages": "2"}'));
  confere(PL_FPDF.IsPDFModified, 'o pedido marca o PDF como modificado');
  l_pdf := PL_FPDF.OutputModifiedPDF();
  PL_FPDF.ClearPDFCache;
  confere(conta(l_pdf, '(PAGO) Tj') = 1, 'só a página 2 recebe o carimbo');
  confere(acha(l_pdf, '/FwmHB') > 0, 'a fonte do título entra no /Resources');

  --------------------------------------------------------------------------
  caso('AddStatusStamp em página com /Rotate 90: sai na orientação de leitura');
  --------------------------------------------------------------------------
  PL_FPDF.LoadPDF(l_base);
  PL_FPDF.RotatePage(1, 90);
  PL_FPDF.AddStatusStamp('APROVADO', JSON_OBJECT_T('{"pages": "1"}'));
  l_pdf := PL_FPDF.OutputModifiedPDF();
  PL_FPDF.ClearPDFCache;
  confere(acha(l_pdf, 'q 0 1 -1 0 595.28 0 cm') > 0,
          'a matriz leva o espaço de leitura à página crua');

  --------------------------------------------------------------------------
  caso('Recursos sem chave repetida ao modificar de novo (issue #24)');
  --------------------------------------------------------------------------
  PL_FPDF.LoadPDF(l_base);
  PL_FPDF.AddWatermark('UM', 0.3, 45, '1');
  l_pdf := PL_FPDF.OutputModifiedPDF();
  PL_FPDF.ClearPDFCache;
  PL_FPDF.LoadPDF(l_pdf);
  PL_FPDF.AddWatermark('DOIS', 0.3, 45, '1');
  l_pdf2 := PL_FPDF.OutputModifiedPDF();
  PL_FPDF.ClearPDFCache;
  -- antes da correção, o mesmo dicionário levava '/GSwm030 << ... >>  /GSwm030'
  confere(acha(l_pdf2, '/CA .3 >> /GSwm030') = 0
          AND acha(l_pdf2, '/CA .3 >>  /GSwm030') = 0,
          'a opacidade não se repete dentro do /ExtGState da página');

  --------------------------------------------------------------------------
  caso('Reset descarta o carimbo pendente do PDF carregado');
  --------------------------------------------------------------------------
  PL_FPDF.LoadPDF(l_base);
  PL_FPDF.AddStatusStamp('CANCELADO');
  PL_FPDF.Reset;
  PL_FPDF.LoadPDF(l_base);
  PL_FPDF.AddWatermark('SO A MARCA', 0.3, 45, '1');
  l_pdf := PL_FPDF.OutputModifiedPDF();
  PL_FPDF.ClearPDFCache;
  confere(acha(l_pdf, '(CANCELADO) Tj') = 0, 'o CANCELADO do pedido anterior não sai');

  --------------------------------------------------------------------------
  caso('Status antes do carimbo de integridade: VerifyStamp OK');
  --------------------------------------------------------------------------
  novo_doc;
  PL_FPDF.Cell(0, 6, 'documento aprovado');
  PL_FPDF.StatusStamp('APROVADO', JSON_OBJECT_T('{"lines": ["17/12/2026"]}'));
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;
  l_json := PL_FPDF.VerifyStamp(PL_FPDF.StampPDF(l_pdf));
  confere(l_json.get_String('reason') = 'OK', 'o StampPDF carimba e o VerifyStamp '
          || 'confere: ' || l_json.get_String('reason'));
  PL_FPDF.Reset;

  --------------------------------------------------------------------------
  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE(RPAD('=', 70, '='));
  DBMS_OUTPUT.PUT_LINE('Casos: ' || l_total
                       || ' | PASS: ' || l_ok
                       || ' | FAIL: ' || l_falhas
                       || ' | SKIP: ' || l_skip);
  IF l_falhas > 0 THEN
    DBMS_OUTPUT.PUT_LINE('RESULTADO: FALHOU');
  ELSIF l_skip > 0 THEN
    DBMS_OUTPUT.PUT_LINE('RESULTADO: OK, com ' || l_skip
                         || ' caso(s) sem conclusao — leia os [SKIP] acima');
  ELSE
    DBMS_OUTPUT.PUT_LINE('RESULTADO: OK');
  END IF;
  DBMS_OUTPUT.PUT_LINE(RPAD('=', 70, '='));
EXCEPTION
  WHEN OTHERS THEN
    DBMS_OUTPUT.PUT_LINE('  [FAIL] ' || SQLERRM);
    RAISE;
END;
/
