/*******************************************************************************
* Test Script: Phase 4.6 - PDF Merge & Split
* Version: 3.0.0-a.7
* Date: 2026-01-25
* Author: @maxwbh
*
* Description:
*   Comprehensive test suite for Phase 4.6 multi-document PDF operations
*   including merge, split, and extract functionality.
*******************************************************************************/


DECLARE
  -- Test counters
  l_test_count PLS_INTEGER := 0;
  l_pass_count PLS_INTEGER := 0;
  l_fail_count PLS_INTEGER := 0;

  -- Test data
  l_test_pdf1 BLOB;
  l_test_pdf2 BLOB;
  l_test_pdf3 BLOB;
  l_merged BLOB;
  l_split_pdfs JSON_ARRAY_T;
  l_extracted BLOB;
  l_pdfs JSON_ARRAY_T;
  l_pdf_obj JSON_OBJECT_T;
  TYPE tab_off IS TABLE OF PLS_INTEGER INDEX BY PLS_INTEGER;

  -- Vocabulário canônico da suite. ATÉ SETEMBRO/2026 ESTE ARQUIVO NÃO ERA
  -- CONTADO: ele imprimia "✓ Test 1: nome - PASS", e o runner conta [PASS] e
  -- [FAIL]. Resultado: o arquivo aparecia como "ok 0/0" -- rodava, e uma falha
  -- aqui dentro não chegava ao total. Sessenta e cinco aferições invisíveis.
  PROCEDURE confere(p_nome VARCHAR2, p_cond BOOLEAN) IS
  BEGIN
    l_test_count := l_test_count + 1;
    IF NVL(p_cond, FALSE) THEN
      l_pass_count := l_pass_count + 1;
      DBMS_OUTPUT.PUT_LINE('  [PASS] ' || p_nome);
    ELSE
      l_fail_count := l_fail_count + 1;
      DBMS_OUTPUT.PUT_LINE('  [FAIL] ' || p_nome);
    END IF;
  END confere;

  -- O erro esperado NÃO veio: o caso pedia recusa e a chamada passou.
  PROCEDURE faltou_erro(p_nome VARCHAR2, p_codigo NUMBER) IS
  BEGIN
    l_test_count := l_test_count + 1;
    l_fail_count := l_fail_count + 1;
    DBMS_OUTPUT.PUT_LINE('  [FAIL] ' || p_nome || ' — esperava ORA' ||
                         p_codigo || ' e a chamada foi aceita');
  END faltou_erro;

  PROCEDURE erro_esperado(p_nome VARCHAR2, p_codigo NUMBER, p_veio NUMBER) IS
  BEGIN
    l_test_count := l_test_count + 1;
    IF p_veio = p_codigo THEN
      l_pass_count := l_pass_count + 1;
      DBMS_OUTPUT.PUT_LINE('  [PASS] ' || p_nome);
    ELSE
      l_fail_count := l_fail_count + 1;
      DBMS_OUTPUT.PUT_LINE('  [FAIL] ' || p_nome || ' — esperava ORA' ||
                           p_codigo || ' e veio ORA' || p_veio);
    END IF;
  END erro_esperado;

BEGIN
  DBMS_OUTPUT.PUT_LINE('Starting Phase 4.6 Multi-Document Tests...');
  DBMS_OUTPUT.PUT_LINE('');

  -- Create valid test PDFs using PL_FPDF itself (guarantees correct structure)
  -- PDF 1
  PL_FPDF.Init('P', 'mm', 'Letter');
  PL_FPDF.AddPage();
  PL_FPDF.SetFont('Arial', '', 12);
  PL_FPDF.Cell(0, 10, 'Test PDF 1');
  l_test_pdf1 := PL_FPDF.OutputBlob();
  PL_FPDF.Reset();

  -- PDF 2
  PL_FPDF.Init('P', 'mm', 'Letter');
  PL_FPDF.AddPage();
  PL_FPDF.SetFont('Arial', '', 12);
  PL_FPDF.Cell(0, 10, 'Test PDF 2');
  l_test_pdf2 := PL_FPDF.OutputBlob();
  PL_FPDF.Reset();

  -- PDF 3
  PL_FPDF.Init('P', 'mm', 'Letter');
  PL_FPDF.AddPage();
  PL_FPDF.SetFont('Arial', '', 12);
  PL_FPDF.Cell(0, 10, 'Test PDF 3');
  l_test_pdf3 := PL_FPDF.OutputBlob();
  PL_FPDF.Reset();

  -- Estado limpo: sem isto, rodar o arquivo duas vezes na mesma sessão falha
  -- com ORA-20828 ('PDF ID already loaded'), porque a coleção multi-documento
  -- sobrevive entre execuções.
  BEGIN
    PL_FPDF.ClearPDFCache;
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  DBMS_OUTPUT.PUT_LINE('=== LoadPDFWithID Tests ===');
  DBMS_OUTPUT.PUT_LINE('');

  -- Test 1: Load single PDF with ID
  BEGIN
    PL_FPDF.LoadPDFWithID('pdf1', l_test_pdf1);
    confere('Load PDF with ID', TRUE);
  EXCEPTION
    WHEN OTHERS THEN
      confere('Load PDF with ID', FALSE);
      DBMS_OUTPUT.PUT_LINE('   Error: ' || SQLERRM);
  END;

  -- Test 2: Load multiple PDFs
  BEGIN
    PL_FPDF.LoadPDFWithID('pdf2', l_test_pdf2);
    PL_FPDF.LoadPDFWithID('pdf3', l_test_pdf3);
    confere('Load multiple PDFs', TRUE);
  EXCEPTION
    WHEN OTHERS THEN
      confere('Load multiple PDFs', FALSE);
      DBMS_OUTPUT.PUT_LINE('   Error: ' || SQLERRM);
  END;

  -- Test 3: Load duplicate ID (should error)
  BEGIN
    PL_FPDF.LoadPDFWithID('pdf1', l_test_pdf1);
    faltou_erro('Load duplicate PDF ID', -20828);
  EXCEPTION
    WHEN OTHERS THEN
      erro_esperado('Load duplicate PDF ID', -20828, SQLCODE);
  END;

  -- Test 4: Load with NULL ID (should error)
  BEGIN
    PL_FPDF.LoadPDFWithID(NULL, l_test_pdf1);
    faltou_erro('Load with NULL ID', -20830);
  EXCEPTION
    WHEN OTHERS THEN
      erro_esperado('Load with NULL ID', -20830, SQLCODE);
  END;

  -- Test 5: Load with NULL BLOB (should error)
  BEGIN
    PL_FPDF.LoadPDFWithID('pdf_null', NULL);
    faltou_erro('Load with NULL BLOB', -20830);
  EXCEPTION
    WHEN OTHERS THEN
      erro_esperado('Load with NULL BLOB', -20830, SQLCODE);
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('=== GetLoadedPDFs Tests ===');
  DBMS_OUTPUT.PUT_LINE('');

  -- Test 6: Get loaded PDFs
  BEGIN
    l_pdfs := PL_FPDF.GetLoadedPDFs();
    confere('GetLoadedPDFs returns array', l_pdfs IS NOT NULL AND l_pdfs.get_size() >= 3);
    DBMS_OUTPUT.PUT_LINE('   Found ' || l_pdfs.get_size() || ' loaded PDFs');

    -- Display PDF details
    FOR i IN 0..l_pdfs.get_size() - 1 LOOP
      l_pdf_obj := TREAT(l_pdfs.get(i) AS JSON_OBJECT_T);
      DBMS_OUTPUT.PUT_LINE('   - ' || l_pdf_obj.get_string('pdfId') ||
                          ': ' || l_pdf_obj.get_number('pageCount') || ' pages, ' ||
                          ROUND(l_pdf_obj.get_number('fileSize')/1024, 1) || ' KB');
    END LOOP;
  EXCEPTION
    WHEN OTHERS THEN
      confere('GetLoadedPDFs returns array', FALSE);
      DBMS_OUTPUT.PUT_LINE('   Error: ' || SQLERRM);
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('=== MergePDFs Tests ===');
  DBMS_OUTPUT.PUT_LINE('');

  -- Test 7: Merge 2 PDFs
  BEGIN
    l_merged := PL_FPDF.MergePDFs(JSON_ARRAY_T('["pdf1","pdf2"]'), NULL);
    confere('Merge 2 PDFs', l_merged IS NOT NULL AND DBMS_LOB.GETLENGTH(l_merged) > 0);
    DBMS_OUTPUT.PUT_LINE('   Merged PDF size: ' || DBMS_LOB.GETLENGTH(l_merged) || ' bytes');
  EXCEPTION
    WHEN OTHERS THEN
      confere('Merge 2 PDFs', FALSE);
      DBMS_OUTPUT.PUT_LINE('   Error: ' || SQLERRM);
  END;

  -- Test 8: Merge 3 PDFs
  BEGIN
    l_merged := PL_FPDF.MergePDFs(JSON_ARRAY_T('["pdf1","pdf2","pdf3"]'), NULL);
    confere('Merge 3 PDFs', l_merged IS NOT NULL AND DBMS_LOB.GETLENGTH(l_merged) > 0);
    DBMS_OUTPUT.PUT_LINE('   Merged PDF size: ' || DBMS_LOB.GETLENGTH(l_merged) || ' bytes');
  EXCEPTION
    WHEN OTHERS THEN
      confere('Merge 3 PDFs', FALSE);
      DBMS_OUTPUT.PUT_LINE('   Error: ' || SQLERRM);
  END;

  -- Test 9: Merge with empty array (should error)
  BEGIN
    l_merged := PL_FPDF.MergePDFs(JSON_ARRAY_T('[]'), NULL);
    faltou_erro('Merge with empty array', -20832);
  EXCEPTION
    WHEN OTHERS THEN
      erro_esperado('Merge with empty array', -20832, SQLCODE);
  END;

  -- Test 10: Merge with non-loaded PDF (should error)
  BEGIN
    l_merged := PL_FPDF.MergePDFs(JSON_ARRAY_T('["pdf1","pdf_notloaded"]'), NULL);
    faltou_erro('Merge with non-loaded PDF', -20833);
  EXCEPTION
    WHEN OTHERS THEN
      erro_esperado('Merge with non-loaded PDF', -20833, SQLCODE);
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('=== ExtractPages Tests ===');
  DBMS_OUTPUT.PUT_LINE('');

  -- Test 11: Extract ALL pages
  BEGIN
    l_extracted := PL_FPDF.ExtractPages('pdf1', 'ALL', NULL);
    confere('Extract ALL pages', l_extracted IS NOT NULL);
    DBMS_OUTPUT.PUT_LINE('   Extracted PDF size: ' || DBMS_LOB.GETLENGTH(l_extracted) || ' bytes');
  EXCEPTION
    WHEN OTHERS THEN
      confere('Extract ALL pages', FALSE);
      DBMS_OUTPUT.PUT_LINE('   Error: ' || SQLERRM);
  END;

  -- Test 12: Extract single page
  BEGIN
    l_extracted := PL_FPDF.ExtractPages('pdf1', '1', NULL);
    confere('Extract single page', l_extracted IS NOT NULL);
    DBMS_OUTPUT.PUT_LINE('   Extracted PDF size: ' || DBMS_LOB.GETLENGTH(l_extracted) || ' bytes');
  EXCEPTION
    WHEN OTHERS THEN
      confere('Extract single page', FALSE);
      DBMS_OUTPUT.PUT_LINE('   Error: ' || SQLERRM);
  END;

  -- Test 13: Extract from non-loaded PDF (should error)
  BEGIN
    l_extracted := PL_FPDF.ExtractPages('pdf_notexist', '1', NULL);
    faltou_erro('Extract from non-loaded PDF', -20831);
  EXCEPTION
    WHEN OTHERS THEN
      erro_esperado('Extract from non-loaded PDF', -20831, SQLCODE);
  END;

  -- Test 14: Extract with NULL page spec (should error)
  BEGIN
    l_extracted := PL_FPDF.ExtractPages('pdf1', NULL, NULL);
    faltou_erro('Extract with NULL page spec', -20838);
  EXCEPTION
    WHEN OTHERS THEN
      erro_esperado('Extract with NULL page spec', -20838, SQLCODE);
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('=== SplitPDF Tests ===');
  DBMS_OUTPUT.PUT_LINE('');

  -- Test 15: Split PDF
  BEGIN
    l_split_pdfs := PL_FPDF.SplitPDF('pdf1', JSON_ARRAY_T('["1"]'));
    confere('Split PDF into 1 part', l_split_pdfs IS NOT NULL AND l_split_pdfs.get_size() = 1);
    DBMS_OUTPUT.PUT_LINE('   Split into ' || l_split_pdfs.get_size() || ' parts');
  EXCEPTION
    WHEN OTHERS THEN
      confere('Split PDF into 1 part', FALSE);
      DBMS_OUTPUT.PUT_LINE('   Error: ' || SQLERRM);
  END;

  -- Test 16: Split with empty ranges (should error)
  BEGIN
    l_split_pdfs := PL_FPDF.SplitPDF('pdf1', JSON_ARRAY_T('[]'));
    faltou_erro('Split with empty ranges', -20835);
  EXCEPTION
    WHEN OTHERS THEN
      erro_esperado('Split with empty ranges', -20835, SQLCODE);
  END;

  -- Test 17: Split non-loaded PDF (should error)
  BEGIN
    l_split_pdfs := PL_FPDF.SplitPDF('pdf_notexist', JSON_ARRAY_T('["1"]'));
    faltou_erro('Split non-loaded PDF', -20831);
  EXCEPTION
    WHEN OTHERS THEN
      erro_esperado('Split non-loaded PDF', -20831, SQLCODE);
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('=== UnloadPDF Tests ===');
  DBMS_OUTPUT.PUT_LINE('');

  -- Test 18: Unload PDF
  BEGIN
    PL_FPDF.UnloadPDF('pdf3');
    l_pdfs := PL_FPDF.GetLoadedPDFs();
    confere('Unload PDF', l_pdfs.get_size() = 2);
    DBMS_OUTPUT.PUT_LINE('   Remaining PDFs: ' || l_pdfs.get_size());
  EXCEPTION
    WHEN OTHERS THEN
      confere('Unload PDF', FALSE);
      DBMS_OUTPUT.PUT_LINE('   Error: ' || SQLERRM);
  END;

  -- Test 19: Unload non-existent PDF (should error)
  BEGIN
    PL_FPDF.UnloadPDF('pdf_notexist');
    faltou_erro('Unload non-existent PDF', -20831);
  EXCEPTION
    WHEN OTHERS THEN
      erro_esperado('Unload non-existent PDF', -20831, SQLCODE);
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('=== Integration Tests ===');
  DBMS_OUTPUT.PUT_LINE('');

  -- Test 20: Load, merge, extract workflow
  BEGIN
    PL_FPDF.LoadPDFWithID('pdf4', l_test_pdf1);
    PL_FPDF.LoadPDFWithID('pdf5', l_test_pdf2);

    l_merged := PL_FPDF.MergePDFs(JSON_ARRAY_T('["pdf4","pdf5"]'), NULL);
    PL_FPDF.LoadPDFWithID('merged', l_merged);

    l_extracted := PL_FPDF.ExtractPages('merged', 'ALL', NULL);

    confere('Load-Merge-Extract workflow', l_extracted IS NOT NULL);
    DBMS_OUTPUT.PUT_LINE('   Final PDF size: ' || DBMS_LOB.GETLENGTH(l_extracted) || ' bytes');
  EXCEPTION
    WHEN OTHERS THEN
      confere('Load-Merge-Extract workflow', FALSE);
      DBMS_OUTPUT.PUT_LINE('   Error: ' || SQLERRM);
  END;

  -- Metadados (issue #27): o Merge leva o /Info do primeiro documento da
  -- lista; cada parte do Split e o ExtractPages levam o da origem. Antes os
  -- três saíam sem /Info nenhum.
  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('=== Metadados (/Info) ===');
  DECLARE
    l_a     BLOB;
    l_b     BLOB;
    l_saida BLOB;
    l_parte RAW(32767);
    -- o trecho de /Info procurado está no BLOB?
    FUNCTION tem(p_pdf BLOB, p_txt VARCHAR2) RETURN BOOLEAN IS
    BEGIN
      RETURN DBMS_LOB.INSTR(p_pdf, UTL_RAW.CAST_TO_RAW(p_txt), 1, 1) > 0;
    END tem;
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.SetTitle('Documento A');
    PL_FPDF.SetAuthor('Autor A');
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.AddPage();
    PL_FPDF.Cell(0, 10, 'A1');
    PL_FPDF.AddPage();
    PL_FPDF.Cell(0, 10, 'A2');
    l_a := PL_FPDF.OutputBlob();
    PL_FPDF.Reset();

    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.SetTitle('Documento B');
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.AddPage();
    PL_FPDF.Cell(0, 10, 'B1');
    l_b := PL_FPDF.OutputBlob();
    PL_FPDF.Reset();

    PL_FPDF.ClearPDFCache;
    PL_FPDF.LoadPDFWithID('meta_a', l_a);
    PL_FPDF.LoadPDFWithID('meta_b', l_b);

    l_saida := PL_FPDF.MergePDFs(JSON_ARRAY_T('["meta_b","meta_a"]'));
    confere('Merge leva o /Info do primeiro da lista',
            tem(l_saida, '/Info ') AND tem(l_saida, '(Documento B)')
            AND NOT tem(l_saida, '(Documento A)'));

    l_saida := PL_FPDF.ExtractPages('meta_a', '2');
    confere('ExtractPages leva o /Info da origem',
            tem(l_saida, '/Info ') AND tem(l_saida, '(Documento A)')
            AND tem(l_saida, '(Autor A)'));

    l_split_pdfs := PL_FPDF.SplitPDF('meta_a', JSON_ARRAY_T('["1", "2"]'));
    FOR i IN 0 .. l_split_pdfs.get_size() - 1 LOOP
      l_parte := UTL_ENCODE.BASE64_DECODE(
                   UTL_RAW.CAST_TO_RAW(l_split_pdfs.get_string(i)));
      confere('SplitPDF: parte ' || (i + 1) || ' leva o /Info da origem',
              INSTR(RAWTOHEX(l_parte),
                    RAWTOHEX(UTL_RAW.CAST_TO_RAW('(Documento A)'))) > 0);
    END LOOP;
    PL_FPDF.ClearPDFCache;
  EXCEPTION
    WHEN OTHERS THEN
      confere('Metadados no Merge, Split e Extract: ' || SQLERRM, FALSE);
  END;

  -- Links internos (issue #22). Um link para página que ficou de fora do
  -- resultado sai junto com ela; o que aponta para página presente fica,
  -- renumerado. Antes, ExtractPages('1') levava o link para a página 3 e,
  -- puxadas por ele, a página 3 e a árvore antiga inteira.
  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('=== Links internos ===');
  DECLARE
    l_src   BLOB;
    l_saida BLOB;
    l_txt   VARCHAR2(32767);
    l_off   tab_off;
    -- quantas vezes o trecho aparece no BLOB
    FUNCTION vezes(p_pdf BLOB, p_txt VARCHAR2) RETURN PLS_INTEGER IS
      l_n PLS_INTEGER := 0;
    BEGIN
      WHILE DBMS_LOB.INSTR(p_pdf, UTL_RAW.CAST_TO_RAW(p_txt), 1, l_n + 1) > 0 LOOP
        l_n := l_n + 1;
      END LOOP;
      RETURN l_n;
    END vezes;
    -- acrescenta o objeto N e guarda o offset dele para a xref
    PROCEDURE obj(p_n PLS_INTEGER, p_corpo VARCHAR2) IS
    BEGIN
      l_off(p_n) := LENGTHB(l_txt);
      l_txt := l_txt || p_n || ' 0 obj' || CHR(10) || p_corpo || CHR(10)
            || 'endobj' || CHR(10);
    END obj;
  BEGIN
    -- três páginas; na 1, links para a 3 (/Dest), por nome e para uma URL,
    -- num /Annots indireto; na 3, um /GoTo para a 2
    l_txt := '%PDF-1.4' || CHR(10);
    obj(1, '<</Type/Catalog/Pages 2 0 R>>');
    obj(2, '<</Type/Pages/Kids[3 0 R 4 0 R 5 0 R]/Count 3>>');
    obj(3, '<</Type/Page/Parent 2 0 R/MediaBox[0 0 200 200]/Annots 9 0 R>>');
    obj(4, '<</Type/Page/Parent 2 0 R/MediaBox[0 0 200 200]>>');
    obj(5, '<</Type/Page/Parent 2 0 R/MediaBox[0 0 200 200]/Annots[10 0 R]>>');
    obj(6, '<</Type/Annot/Subtype/Link/Rect[0 0 10 10]/Dest[5 0 R/Fit]/NM(A-p3)>>');
    obj(7, '<</Type/Annot/Subtype/Link/Rect[0 20 10 30]/Dest(capitulo)/NM(B-nome)>>');
    obj(8, '<</Type/Annot/Subtype/Link/Rect[0 40 10 50]/A<</S/URI/URI(https://exemplo.com)>>/NM(C-uri)>>');
    obj(9, '[6 0 R 7 0 R 8 0 R]');
    obj(10, '<</Type/Annot/Subtype/Link/Rect[0 60 10 70]/A<</S/GoTo/D[4 0 R/Fit]>>/NM(D-p2)>>');
    l_off(0) := LENGTHB(l_txt);              -- aqui começa a xref
    l_txt := l_txt || 'xref' || CHR(10) || '0 11' || CHR(10)
          || '0000000000 65535 f ' || CHR(10);
    FOR i IN 1 .. 10 LOOP
      l_txt := l_txt || LPAD(l_off(i), 10, '0') || ' 00000 n ' || CHR(10);
    END LOOP;
    l_txt := l_txt || 'trailer<</Size 11/Root 1 0 R>>' || CHR(10) || 'startxref'
          || CHR(10) || l_off(0) || CHR(10) || '%%EOF' || CHR(10);
    l_src := TO_BLOB(UTL_RAW.CAST_TO_RAW(l_txt));

    PL_FPDF.ClearPDFCache;
    PL_FPDF.LoadPDFWithID('links', l_src);

    l_saida := PL_FPDF.ExtractPages('links', '1');
    confere('ExtractPages 1: o link para a 3 e o link por nome saem',
            vezes(l_saida, '(A-p3)') = 0 AND vezes(l_saida, '(B-nome)') = 0);
    confere('ExtractPages 1: o link para URL fica',
            vezes(l_saida, '(C-uri)') = 1);
    confere('ExtractPages 1: um objeto de página só, sem a 3 nem a árvore antiga',
            vezes(l_saida, '/Type/Page/') = 1 AND vezes(l_saida, '(D-p2)') = 0);

    l_saida := PL_FPDF.ExtractPages('links', '1,3');
    confere('ExtractPages 1,3: o link para a 3 fica; o /GoTo para a 2 sai',
            vezes(l_saida, '(A-p3)') = 1 AND vezes(l_saida, '(D-p2)') = 0
            AND vezes(l_saida, '/Type/Page/') = 2);

    l_saida := PL_FPDF.MergePDFs(JSON_ARRAY_T('["links", "links"]'));
    confere('Merge: os links para páginas presentes ficam, nas duas cópias',
            vezes(l_saida, '(A-p3)') = 2 AND vezes(l_saida, '(D-p2)') = 2
            AND vezes(l_saida, '(C-uri)') = 2);
    PL_FPDF.ClearPDFCache;

    PL_FPDF.LoadPDF(l_src);
    PL_FPDF.RemovePage(3);
    l_saida := PL_FPDF.OutputModifiedPDF();
    confere('RemovePage(3): o link para a 3 sai, o da URL fica',
            vezes(l_saida, '(A-p3)') = 0 AND vezes(l_saida, '(C-uri)') = 1
            AND vezes(l_saida, '/Type/Page/') = 2);
    PL_FPDF.ClearPDFCache;
  EXCEPTION
    WHEN OTHERS THEN
      confere('Links internos: ' || SQLERRM, FALSE);
  END;

  -- Final summary
  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('========================================');
  DBMS_OUTPUT.PUT_LINE('Test Summary:');
  DBMS_OUTPUT.PUT_LINE('  Total Tests: ' || l_test_count);
  DBMS_OUTPUT.PUT_LINE('  Passed:      ' || l_pass_count || ' (' ||
                      ROUND(l_pass_count/l_test_count*100, 1) || '%)');
  DBMS_OUTPUT.PUT_LINE('  Failed:      ' || l_fail_count || ' (' ||
                      ROUND(l_fail_count/l_test_count*100, 1) || '%)');
  DBMS_OUTPUT.PUT_LINE('========================================');

  IF l_fail_count = 0 THEN
    DBMS_OUTPUT.PUT_LINE('✓ ALL TESTS PASSED');
  ELSE
    DBMS_OUTPUT.PUT_LINE('✗ SOME TESTS FAILED');
  END IF;

EXCEPTION
  WHEN OTHERS THEN
    DBMS_OUTPUT.PUT_LINE('');
    DBMS_OUTPUT.PUT_LINE('FATAL ERROR: ' || SQLERRM);
    DBMS_OUTPUT.PUT_LINE('Test execution aborted at test ' || l_test_count);
    RAISE;
END;
/

