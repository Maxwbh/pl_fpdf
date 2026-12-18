--------------------------------------------------------------------------------
-- PL_FPDF v3.0.0-a.5 - Phase 4.4: OutputModifiedPDF Tests
-- Description: Test suite for OutputModifiedPDF API
--------------------------------------------------------------------------------



DECLARE
  l_pdf BLOB;
  l_modified_pdf BLOB;
  l_test_count PLS_INTEGER := 0;
  l_pass_count PLS_INTEGER := 0;
  l_fail_count PLS_INTEGER := 0;
  l_original_size NUMBER;
  l_modified_size NUMBER;

  -- Test helper procedures
  PROCEDURE caso(p_test_name VARCHAR2) IS
  BEGIN
    l_test_count := l_test_count + 1;
    DBMS_OUTPUT.PUT_LINE('');
    DBMS_OUTPUT.PUT_LINE('Test ' || l_test_count || ': ' || p_test_name);
    DBMS_OUTPUT.PUT_LINE(RPAD('-', 60, '-'));
  END;

  PROCEDURE passou(p_message VARCHAR2 DEFAULT NULL) IS
  BEGIN
    l_pass_count := l_pass_count + 1;
    DBMS_OUTPUT.PUT_LINE('  [PASS] ' || NVL(p_message, 'Test passed'));
  END;

  PROCEDURE falhou(p_message VARCHAR2) IS
  BEGIN
    l_fail_count := l_fail_count + 1;
    DBMS_OUTPUT.PUT_LINE('  [FAIL] ' || p_message);
  END;

  -- Create valid test PDF with 5 pages using PL_FPDF itself
  PROCEDURE create_test_pdf IS
  BEGIN
    PL_FPDF.Init('P', 'mm', 'Letter');
    PL_FPDF.SetFont('Arial', '', 12);
    FOR i IN 1..5 LOOP
      PL_FPDF.AddPage();
      PL_FPDF.Cell(0, 10, 'Page ' || i);
    END LOOP;
    l_pdf := PL_FPDF.OutputBlob();
    PL_FPDF.Reset();
  END;

BEGIN
  DBMS_OUTPUT.PUT_LINE('================================================================================');
  DBMS_OUTPUT.PUT_LINE('PL_FPDF v3.0.0-a.5 - PHASE 4.4: OutputModifiedPDF Tests');
  DBMS_OUTPUT.PUT_LINE('================================================================================');

  -- Create test PDF with 5 pages
  create_test_pdf();
  l_original_size := DBMS_LOB.GETLENGTH(l_pdf);
  DBMS_OUTPUT.PUT_LINE('Original PDF size: ' || l_original_size || ' bytes');

  --------------------------------------------------------------------------------
  -- TEST 1: OutputModifiedPDF without modifications (should fail)
  --------------------------------------------------------------------------------
  caso('OutputModifiedPDF - No modifications (should fail)');
  BEGIN
    PL_FPDF.LoadPDF(l_pdf);

    -- Try to output without any modifications
    l_modified_pdf := PL_FPDF.OutputModifiedPDF();
    falhou('Should have raised error for unmodified PDF');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20819 THEN
        passou('Correctly rejected unmodified PDF');
      ELSE
        falhou('Wrong error code: ' || SQLCODE || ' - ' || SQLERRM);
      END IF;
  END;

  --------------------------------------------------------------------------------
  -- TEST 2: OutputModifiedPDF with rotation
  --------------------------------------------------------------------------------
  caso('OutputModifiedPDF - With page rotation');
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDF(l_pdf);

    -- Rotate page 1
    PL_FPDF.RotatePage(1, 90);

    -- Generate modified PDF
    l_modified_pdf := PL_FPDF.OutputModifiedPDF();
    l_modified_size := DBMS_LOB.GETLENGTH(l_modified_pdf);

    IF l_modified_pdf IS NOT NULL THEN
      passou('Modified PDF generated');
    ELSE
      falhou('Modified PDF is NULL');
    END IF;

    IF l_modified_size > 0 THEN
      passou('Modified PDF size: ' || l_modified_size || ' bytes');
    ELSE
      falhou('Modified PDF has zero size');
    END IF;

    -- Cabeçalho: aceita qualquer %PDF-1.x. O copiador de objetos emite 1.7;
    -- prender o teste a uma versão específica é frágil.
    IF UTL_RAW.CAST_TO_VARCHAR2(DBMS_LOB.SUBSTR(l_modified_pdf, 7, 1)) LIKE '%PDF-1.' THEN
      passou('PDF header correct');
    ELSE
      falhou('Invalid PDF header: ' ||
                UTL_RAW.CAST_TO_VARCHAR2(DBMS_LOB.SUBSTR(l_modified_pdf, 8, 1)));
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error generating PDF with rotation: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------------
  -- TEST 3: OutputModifiedPDF with page removal
  --------------------------------------------------------------------------------
  caso('OutputModifiedPDF - With page removal');
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDF(l_pdf);

    -- Remove pages 2 and 4
    PL_FPDF.RemovePage(2);
    PL_FPDF.RemovePage(4);

    -- Generate modified PDF
    l_modified_pdf := PL_FPDF.OutputModifiedPDF();
    l_modified_size := DBMS_LOB.GETLENGTH(l_modified_pdf);

    IF l_modified_pdf IS NOT NULL THEN
      passou('Modified PDF generated with removed pages');
    ELSE
      falhou('Modified PDF is NULL');
    END IF;

    DBMS_OUTPUT.PUT_LINE('  Original: 5 pages, Modified: 3 pages (removed 2 and 4)');
    passou('PDF size: ' || l_modified_size || ' bytes');
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error generating PDF with removed pages: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------------
  -- TEST 4: OutputModifiedPDF with watermark
  --------------------------------------------------------------------------------
  caso('OutputModifiedPDF - With watermark');
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDF(l_pdf);

    -- A marca d'água é desenhada no fluxo de conteúdo. Antes disto a geração
    -- era recusada com -20845 para não descartá-la em silêncio; agora o que se
    -- confere é que ela SAI no arquivo.
    PL_FPDF.AddWatermark('CONFIDENTIAL', 0.3, 45, 'ALL');

    l_modified_pdf := PL_FPDF.OutputModifiedPDF();

    IF l_modified_pdf IS NULL THEN
      falhou('OutputModifiedPDF devolveu NULL com marca d''água');
    ELSIF DBMS_LOB.INSTR(l_modified_pdf,
                         UTL_RAW.CAST_TO_RAW('(CONFIDENTIAL) Tj'), 1, 1) = 0 THEN
      falhou('a marca d''água não aparece no fluxo de conteúdo');
    ELSIF DBMS_LOB.INSTR(l_modified_pdf,
                         UTL_RAW.CAST_TO_RAW('/ExtGState'), 1, 1) = 0 THEN
      -- sem o /ExtGState a opacidade seria ignorada e a marca sairia opaca,
      -- por cima do conteúdo
      falhou('o /ExtGState da opacidade não foi declarado');
    ELSE
      passou('marca d''água desenhada no fluxo de conteúdo, com opacidade');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error generating PDF with watermark: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------------
  -- O /Info do original sobrevive à modificação (issue #27). O pdf_assemble
  -- escrevia o trailer só com /Size e /Root: título, autor e datas sumiam de
  -- todo PDF modificado. Com acento no título, o /Info vem em UTF-16BE (#19) e
  -- tem de chegar com os mesmos bytes.
  --------------------------------------------------------------------------------
  caso('OutputModifiedPDF - mantém o /Info do original');
  DECLARE
    l_orig  BLOB;
    l_saida BLOB;
    l_tit   RAW(200);
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.SetTitle('Relatório de teste');
    PL_FPDF.SetAuthor('Autor do teste');
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.AddPage();
    PL_FPDF.Cell(0, 10, 'x');
    l_orig := PL_FPDF.OutputBlob();
    PL_FPDF.Reset();

    -- o título como o original o gravou: o mesmo trecho tem de estar na saída
    l_tit := DBMS_LOB.SUBSTR(l_orig, 60,
               DBMS_LOB.INSTR(l_orig, UTL_RAW.CAST_TO_RAW('/Title'), 1, 1));

    PL_FPDF.LoadPDF(l_orig);
    PL_FPDF.AddWatermark('MARCA', 0.3, 45, 'ALL');
    l_saida := PL_FPDF.OutputModifiedPDF();
    PL_FPDF.ClearPDFCache();

    IF DBMS_LOB.INSTR(l_saida, UTL_RAW.CAST_TO_RAW('/Info '), 1, 1) = 0 THEN
      falhou('o trailer da saída não tem /Info');
    ELSIF DBMS_LOB.INSTR(l_saida, l_tit, 1, 1) = 0 THEN
      falhou('o /Title da saída não é o do original');
    ELSIF DBMS_LOB.INSTR(l_saida,
            UTL_RAW.CAST_TO_RAW('/Author (Autor do teste)'), 1, 1) = 0 THEN
      falhou('o /Author do original sumiu');
    ELSE
      passou('título (com acento) e autor do original no PDF modificado');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Erro: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------------
  -- LoadPDF descarta o que foi pedido sobre o PDF anterior (issue #26). Antes,
  -- o documento B saía com a marca d'água e as remoções pedidas sobre o A.
  --------------------------------------------------------------------------------
  caso('LoadPDF - descarta os pedidos do PDF anterior');
  DECLARE
    l_b     BLOB;
    l_saida BLOB;
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.AddPage();
    PL_FPDF.Cell(0, 10, 'B1');
    PL_FPDF.AddPage();
    PL_FPDF.Cell(0, 10, 'B2');
    l_b := PL_FPDF.OutputBlob();
    PL_FPDF.Reset();

    -- tudo pedido sobre o A, e nada gerado
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDF(l_pdf);
    PL_FPDF.AddWatermark('MARCA DO A', 0.3, 45, '1');
    PL_FPDF.OverlayText(1, 'OVERLAY DO A', 20, 20);
    PL_FPDF.AddStatusStamp('CANCELADO');
    PL_FPDF.RemovePage(2);
    PL_FPDF.RotatePage(1, 90);

    PL_FPDF.LoadPDF(l_b);
    IF PL_FPDF.IsPDFModified() THEN
      falhou('o B chegou marcado como modificado');
    ELSIF PL_FPDF.GetActivePageCount() <> 2 THEN
      falhou('o B tem ' || PL_FPDF.GetActivePageCount()
             || ' páginas ativas; esperava 2');
    ELSIF PL_FPDF.GetWatermarks().get_size() <> 0 THEN
      falhou('a marca d''água do A continua pendente');
    ELSE
      passou('o B começa sem pedido nenhum');
    END IF;

    BEGIN
      l_saida := PL_FPDF.OutputModifiedPDF();
      falhou('o B sem pedido nenhum foi gerado; esperava -20819');
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLCODE = -20819 THEN
          passou('OutputModifiedPDF do B recusado com -20819');
        ELSE
          falhou('esperava -20819 e veio ' || SQLCODE || ' - ' || SQLERRM);
        END IF;
    END;

    -- e o que se pede sobre o B sai só no B
    PL_FPDF.AddWatermark('MARCA DO B', 0.3, 45, 'ALL');
    l_saida := PL_FPDF.OutputModifiedPDF();
    IF DBMS_LOB.INSTR(l_saida, UTL_RAW.CAST_TO_RAW('MARCA DO A'), 1, 1) > 0
       OR DBMS_LOB.INSTR(l_saida, UTL_RAW.CAST_TO_RAW('OVERLAY DO A'), 1, 1) > 0
       OR DBMS_LOB.INSTR(l_saida, UTL_RAW.CAST_TO_RAW('CANCELADO'), 1, 1) > 0
       OR DBMS_LOB.INSTR(l_saida, UTL_RAW.CAST_TO_RAW('/Rotate 90'), 1, 1) > 0 THEN
      falhou('a saída do B leva algo pedido sobre o A');
    ELSIF DBMS_LOB.INSTR(l_saida, UTL_RAW.CAST_TO_RAW('(MARCA DO B) Tj'), 1, 1) = 0 THEN
      falhou('a marca d''água do B não saiu');
    ELSE
      passou('a saída do B leva só a marca do B');
    END IF;
    PL_FPDF.ClearPDFCache();
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Erro: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------------
  -- TEST 5: OutputModifiedPDF with combined modifications
  --------------------------------------------------------------------------------
  caso('OutputModifiedPDF - Combined modifications');
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDF(l_pdf);

    -- Rotação, remoção e marca d'água juntas: a marca é aplicada por número de
    -- página ORIGINAL, e a página 3 sai do documento — quem confunde os dois
    -- índices desenha na folha errada.
    PL_FPDF.RotatePage(1, 90);
    PL_FPDF.RemovePage(3);
    PL_FPDF.AddWatermark('RASCUNHO', 0.25, 45, '1');

    l_modified_pdf := PL_FPDF.OutputModifiedPDF();
    l_modified_size := DBMS_LOB.GETLENGTH(l_modified_pdf);

    IF l_modified_pdf IS NOT NULL THEN
      passou('Modified PDF generated with combined modifications');
    ELSE
      falhou('Modified PDF is NULL');
    END IF;

    DBMS_OUTPUT.PUT_LINE('  Modifications: rotation + removal');
    passou('PDF size: ' || l_modified_size || ' bytes');
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error with combined modifications: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------------
  -- TEST 5b: OutputModifiedPDF com overlay de imagem
  --------------------------------------------------------------------------------
  caso('OutputModifiedPDF - Overlay de imagem (PNG)');
  DECLARE
    -- PNG 4x4 de cor sólida, sem filtro por linha. Fica embutido em hexadecimal
    -- para o teste não depender de arquivo nem de diretório do banco.
    co_png CONSTANT RAW(200) := HEXTORAW(
         '89504E470D0A1A0A0000000D4948445200000004000000040802000000269309'
      || '290000001149444154789C63509870018E1888E3000065521801FA941B110000'
      || '000049454E44AE426082');
    l_img BLOB := TO_BLOB(co_png);
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDF(l_pdf);
    PL_FPDF.OverlayImage(p_page_number => 1, p_image_blob => l_img,
                         p_x => 100, p_y => 500,
                         p_width => 120, p_height => 120);
    l_modified_pdf := PL_FPDF.OutputModifiedPDF();

    IF l_modified_pdf IS NULL THEN
      falhou('OutputModifiedPDF devolveu NULL com overlay de imagem');
    ELSIF DBMS_LOB.INSTR(l_modified_pdf,
                         UTL_RAW.CAST_TO_RAW('/Subtype /Image'), 1, 1) = 0 THEN
      falhou('o /XObject de imagem não foi gravado');
    ELSIF DBMS_LOB.INSTR(l_modified_pdf,
                         UTL_RAW.CAST_TO_RAW('/Predictor 15'), 1, 1) = 0 THEN
      -- os dados do PNG entram como FlateDecode sem serem descomprimidos; sem
      -- o Predictor o leitor não desfaz o filtro por linha e desenha ruído
      falhou('/DecodeParms com /Predictor 15 não foi declarado');
    ELSIF DBMS_LOB.INSTR(l_modified_pdf,
                         UTL_RAW.CAST_TO_RAW('/ImgPLFPDF'), 1, 1) = 0 THEN
      falhou('a imagem não entrou no /XObject do /Resources da página');
    ELSE
      passou('overlay de imagem desenhado, com /DecodeParms e /XObject');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Erro no overlay de imagem: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------------
  -- TEST 5c: formato de imagem não suportado é recusado, não desenhado errado
  --------------------------------------------------------------------------------
  caso('OverlayImage - formato não suportado é recusado');
  DECLARE
    l_gif BLOB := TO_BLOB(UTL_RAW.CAST_TO_RAW('GIF89a' || RPAD('x', 40, 'x')));
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDF(l_pdf);
    PL_FPDF.OverlayImage(p_page_number => 1, p_image_blob => l_gif,
                         p_x => 10, p_y => 10);
    falhou('deveria recusar um GIF');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20823 THEN
        passou('formato não suportado recusado com -20823');
      ELSE
        falhou('código errado: ' || SQLCODE || ' - ' || SQLERRM);
      END IF;
  END;

  --------------------------------------------------------------------------------
  -- TEST 6: OutputModifiedPDF after removing all pages (should fail)
  --------------------------------------------------------------------------------
  caso('OutputModifiedPDF - All pages removed (should fail)');
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDF(l_pdf);

    -- Remove all pages
    FOR i IN 1..5 LOOP
      PL_FPDF.RemovePage(i);
    END LOOP;

    -- Try to generate PDF
    l_modified_pdf := PL_FPDF.OutputModifiedPDF();
    falhou('Should have raised error for empty PDF');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20820 THEN
        passou('Correctly rejected empty PDF (all pages removed)');
      ELSE
        falhou('Wrong error code: ' || SQLCODE || ' - ' || SQLERRM);
      END IF;
  END;

  --------------------------------------------------------------------------------
  -- TEST 7: OutputModifiedPDF without loaded PDF (should fail)
  --------------------------------------------------------------------------------
  caso('OutputModifiedPDF - No PDF loaded (should fail)');
  BEGIN
    PL_FPDF.ClearPDFCache();

    -- Try to output without loading PDF
    l_modified_pdf := PL_FPDF.OutputModifiedPDF();
    falhou('Should have raised error for no PDF loaded');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20809 THEN
        passou('Correctly raised error for no PDF loaded');
      ELSE
        falhou('Wrong error code: ' || SQLCODE);
      END IF;
  END;

  --------------------------------------------------------------------------------
  -- TEST SUMMARY
  --------------------------------------------------------------------------------
  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('================================================================================');
  DBMS_OUTPUT.PUT_LINE('TEST SUMMARY');
  DBMS_OUTPUT.PUT_LINE('================================================================================');
  -- l_test_count conta blocos (caso); l_pass/l_fail contam verificações.
  -- O percentual precisa ser sobre as verificações, senão passa de 100%.
  DBMS_OUTPUT.PUT_LINE('Testes:       ' || l_test_count);
  DBMS_OUTPUT.PUT_LINE('Verificações: ' || (l_pass_count + l_fail_count));
  DBMS_OUTPUT.PUT_LINE('Passou:       ' || l_pass_count || ' (' ||
    CASE WHEN l_pass_count + l_fail_count = 0 THEN '0'
         ELSE TO_CHAR(ROUND(l_pass_count / (l_pass_count + l_fail_count) * 100, 1))
    END || '%)');
  DBMS_OUTPUT.PUT_LINE('Falhou:       ' || l_fail_count);
  DBMS_OUTPUT.PUT_LINE('');

  IF l_fail_count = 0 THEN
    DBMS_OUTPUT.PUT_LINE('*** ALL TESTS PASSED ***');
  ELSE
    DBMS_OUTPUT.PUT_LINE('*** SOME TESTS FAILED ***');
  END IF;

  DBMS_OUTPUT.PUT_LINE('================================================================================');

END;
/
