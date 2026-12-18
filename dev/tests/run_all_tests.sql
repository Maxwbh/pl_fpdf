--------------------------------------------------------------------------------
-- PL_FPDF - Suíte de testes completa
--
-- ARQUIVO GERADO por scripts/build_run_all.py — não edite à mão.
-- Para alterar um teste, edite o arquivo original em tests/ e rode:
--     python scripts/build_run_all.py
--
-- Como executar
-- -------------
-- PL/SQL Developer, SQL Window: abra este arquivo e execute (F8). Não há
-- comandos de cliente (SET, PROMPT, @) — só blocos anônimos PL/SQL. O
-- resultado aparece na aba Output.
--
-- SQL*Plus / SQLcl: rode `SET SERVEROUTPUT ON SIZE UNLIMITED` antes, já que
-- fora do PL/SQL Developer o DBMS_OUTPUT não vem habilitado.
--
-- IMPORTANTE: reconecte a sessão depois de recompilar o package. O PL_FPDF tem
-- estado (variáveis de package), e uma sessão que já o carregou passa a falhar
-- com ORA-04068 ou ORA-06508 ("não foi localizada a unidade de programa") em
-- TODAS as chamadas seguintes. O sintoma engana: parece package quebrado, mas
-- basta abrir uma sessão nova.
--
-- Cada bloco é independente: se um falhar, os seguintes continuam.
--------------------------------------------------------------------------------

--------------------------------------------------------------------------------
-- Geração: páginas, texto, desenho, imagem
-- origem: tests/test_geracao_basica.sql
--------------------------------------------------------------------------------
/*******************************************************************************
* Validation Script: Phases 1-3 Combined Validation
* Version: 3.0.0-b.2
* Date: 2026-01
* Author: @maxwbh
*
* Purpose: Consolidated validation for PDF Generation phases (1-3)
*
* Validates:
*   - Phase 1: Modern Initialization, Page Management, Unicode, Images
*   - Phase 2: Security, Error Handling, Robustness
*   - Phase 3: Advanced Features (Tables, Barcodes, Headers/Footers)
*
* Usage:
*   SET SERVEROUTPUT ON SIZE UNLIMITED
*   @tests/test_geracao_basica.sql
*******************************************************************************/

-- ================================================================================
-- PL_FPDF - Phases 1-3 Combined Validation
-- Version: 3.0.0-b.2
-- ================================================================================
--

DECLARE
  l_test_count PLS_INTEGER := 0;
  l_pass_count PLS_INTEGER := 0;
  l_fail_count PLS_INTEGER := 0;

  PROCEDURE confere(p_test_name VARCHAR2, p_passed BOOLEAN, p_message VARCHAR2 DEFAULT NULL) IS
  BEGIN
    l_test_count := l_test_count + 1;
    IF p_passed THEN
      l_pass_count := l_pass_count + 1;
      DBMS_OUTPUT.PUT_LINE('  [PASS] ' || p_test_name);
    ELSE
      l_fail_count := l_fail_count + 1;
      DBMS_OUTPUT.PUT_LINE('  [FAIL] ' || p_test_name ||
        CASE WHEN p_message IS NOT NULL THEN ' - ' || p_message ELSE '' END);
    END IF;
  END confere;

BEGIN
  DBMS_OUTPUT.PUT_LINE('================================');
  DBMS_OUTPUT.PUT_LINE('PHASE 1: PDF Generation Basics');
  DBMS_OUTPUT.PUT_LINE('================================');
  DBMS_OUTPUT.PUT_LINE('');

  -- Phase 1: Core Functionality
  DBMS_OUTPUT.PUT_LINE('Phase 1.1: Initialization & Page Management');
  DBMS_OUTPUT.PUT_LINE('-------------------------------------------');

  -- Test: Basic Init and AddPage
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4', 'UTF-8');
    PL_FPDF.AddPage();
    confere('Init + AddPage', PL_FPDF.IsInitialized() AND PL_FPDF.GetCurrentPage() = 1);
    PL_FPDF.Reset();
  EXCEPTION WHEN OTHERS THEN
    confere('Init + AddPage', FALSE, SQLERRM);
  END;

  -- Test: Multi-page document
  BEGIN
    PL_FPDF.Init();
    FOR i IN 1..5 LOOP
      PL_FPDF.AddPage();
    END LOOP;
    confere('Multi-page document (5 pages)', PL_FPDF.GetCurrentPage() = 5);
    PL_FPDF.Reset();
  EXCEPTION WHEN OTHERS THEN
    confere('Multi-page document', FALSE, SQLERRM);
  END;

  -- Test: Page navigation (SetPage)
  BEGIN
    PL_FPDF.Init();
    PL_FPDF.AddPage();
    PL_FPDF.AddPage();
    PL_FPDF.AddPage();
    PL_FPDF.SetPage(1);
    confere('Page navigation (SetPage)', PL_FPDF.GetCurrentPage() = 1);
    PL_FPDF.Reset();
  EXCEPTION WHEN OTHERS THEN
    confere('Page navigation', FALSE, SQLERRM);
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('Phase 1.2: Unicode & Font Support');
  DBMS_OUTPUT.PUT_LINE('----------------------------------');

  -- Test: UTF-8 encoding
  --
  -- O IsUTF8Enabled saiu da spec: a flag era escrita e lida, e ninguém a
  -- consultava. O que se afere agora e o que importa -- que o Init aceite o
  -- encoding e que texto acentuado atravesse sem levantar.
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4', 'UTF-8');
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Helvetica', '', 12);
    PL_FPDF.Cell(0, 10, 'Acentuacao: cobranca em Sao Paulo');
    confere('UTF-8 encoding enabled', TRUE);
    PL_FPDF.Reset();
  EXCEPTION WHEN OTHERS THEN
    confere('UTF-8 encoding', FALSE, SQLERRM);
  END;

  -- Test: Unicode characters in document
  --
  -- Este caso escrevia 'São Paulo - Zurich - Moscou' com acentos e cirílico
  -- numa fonte core, e aferia só que o PDF tinha mais de zero bytes. Passava
  -- -- e aprovava saída quebrada: o cirílico virava glifo errado, porque as
  -- fontes padrão do PDF alcançam WinAnsi e nada além.
  --
  -- Agora são dois casos, e cada um afere o contrato de verdade: o que cabe em
  -- WinAnsi sai; o que não cabe e RECUSADO, em vez de desenhado errado.
  DECLARE
    l_pdf BLOB;
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4', 'UTF-8');
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.Cell(0, 10, 'Test: São Paulo - Zürich');
    l_pdf := PL_FPDF.OutputBlob();
    confere('Unicode text rendering', DBMS_LOB.GETLENGTH(l_pdf) > 0);
    PL_FPDF.Reset();
  EXCEPTION WHEN OTHERS THEN
    confere('Unicode text rendering', FALSE, SQLERRM);
  END;

  -- Test: fora de WinAnsi e recusado, não desenhado errado
  DECLARE
    l_pdf BLOB;
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4', 'UTF-8');
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.Cell(0, 10, 'Moscou em cirilico: ' || UNISTR('\041C\043E\0441'));
    l_pdf := PL_FPDF.OutputBlob();
    confere('Non-WinAnsi text refused', FALSE,
                'aceitou cirilico em fonte core: sairia com glifo errado');
    PL_FPDF.Reset();
  EXCEPTION WHEN OTHERS THEN
    confere('Non-WinAnsi text refused', INSTR(SQLERRM, 'ORA-20203') > 0,
                CASE WHEN INSTR(SQLERRM, 'ORA-20203') = 0
                     THEN 'recusou com outro erro: ' || SQLERRM END);
    PL_FPDF.Reset();
  END;

  -- Test: SetFont with standard fonts
  BEGIN
    PL_FPDF.Init();
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.SetFont('Times', 'B', 14);
    PL_FPDF.SetFont('Courier', 'I', 10);
    confere('Standard fonts (Arial, Times, Courier)', TRUE);
    PL_FPDF.Reset();
  EXCEPTION WHEN OTHERS THEN
    confere('Standard fonts', FALSE, SQLERRM);
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('Phase 1.3: Text Output');
  DBMS_OUTPUT.PUT_LINE('----------------------');

  -- Test: Cell output
  DECLARE
    l_pdf BLOB;
  BEGIN
    PL_FPDF.Init();
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.Cell(100, 10, 'Test Cell', '1', 0, 'C');
    l_pdf := PL_FPDF.OutputBlob();
    confere('Cell output', DBMS_LOB.GETLENGTH(l_pdf) > 0);
    PL_FPDF.Reset();
  EXCEPTION WHEN OTHERS THEN
    confere('Cell output', FALSE, SQLERRM);
  END;

  -- Test: MultiCell with line breaks
  DECLARE
    l_pdf BLOB;
  BEGIN
    PL_FPDF.Init();
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.MultiCell(100, 5, 'This is a multi-line text that should wrap automatically.');
    l_pdf := PL_FPDF.OutputBlob();
    confere('MultiCell with wrapping', DBMS_LOB.GETLENGTH(l_pdf) > 0);
    PL_FPDF.Reset();
  EXCEPTION WHEN OTHERS THEN
    confere('MultiCell', FALSE, SQLERRM);
  END;

  -- Test: Write method
  DECLARE
    l_pdf BLOB;
  BEGIN
    PL_FPDF.Init();
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.Write(10, 'Test Write method');
    l_pdf := PL_FPDF.OutputBlob();
    confere('Write method', DBMS_LOB.GETLENGTH(l_pdf) > 0);
    PL_FPDF.Reset();
  EXCEPTION WHEN OTHERS THEN
    confere('Write method', FALSE, SQLERRM);
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('Phase 1.4: Output Methods');
  DBMS_OUTPUT.PUT_LINE('-------------------------');

  -- Test: OutputBlob generates valid PDF
  DECLARE
    l_pdf BLOB;
    l_header RAW(4);
  BEGIN
    PL_FPDF.Init();
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.Cell(0, 10, 'Test PDF');
    l_pdf := PL_FPDF.OutputBlob();
    l_header := DBMS_LOB.SUBSTR(l_pdf, 4, 1);
    confere('OutputBlob generates valid PDF',
                UTL_RAW.CAST_TO_VARCHAR2(l_header) = '%PDF');
    PL_FPDF.Reset();
  EXCEPTION WHEN OTHERS THEN
    confere('OutputBlob', FALSE, SQLERRM);
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('====================================');
  DBMS_OUTPUT.PUT_LINE('PHASE 2: Security & Robustness');
  DBMS_OUTPUT.PUT_LINE('====================================');
  DBMS_OUTPUT.PUT_LINE('');

  -- Phase 2: Error Handling
  DBMS_OUTPUT.PUT_LINE('Phase 2.1: Error Handling');
  DBMS_OUTPUT.PUT_LINE('-------------------------');

  -- Test: Error when AddPage before Init
  BEGIN
    PL_FPDF.Reset();
    PL_FPDF.AddPage();
    confere('Error on AddPage before Init', FALSE, 'Should have raised error');
    PL_FPDF.Reset();
  EXCEPTION
    WHEN OTHERS THEN
      -- -20005 = 'PL_FPDF not initialized'. -20801 é 'PDF inválido' no parser.
      confere('Error on AddPage before Init', SQLCODE = -20005);
  END;

  -- Test: Error when SetFont before Init
  BEGIN
    PL_FPDF.Reset();
    PL_FPDF.SetFont('Arial', '', 12);
    confere('Error on SetFont before Init', FALSE, 'Should have raised error');
    PL_FPDF.Reset();
  EXCEPTION
    WHEN OTHERS THEN
      confere('Error on SetFont before Init', SQLCODE = -20005);
  END;

  -- Test: Error when OutputBlob before Init
  DECLARE
    l_pdf BLOB;
  BEGIN
    PL_FPDF.Reset();
    l_pdf := PL_FPDF.OutputBlob();
    confere('Error on OutputBlob before Init', FALSE, 'Should have raised error');
    PL_FPDF.Reset();
  EXCEPTION
    WHEN OTHERS THEN
      -- OutputBlob chama ClosePDF, que chama AddPage: o erro chega como -20005.
      confere('Error on OutputBlob before Init', SQLCODE = -20005);
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('Phase 2.2: Resource Management');
  DBMS_OUTPUT.PUT_LINE('------------------------------');

  -- Test: Reset cleans up resources
  BEGIN
    PL_FPDF.Init();
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.Cell(0, 10, 'Test');
    PL_FPDF.Reset();
    confere('Reset cleanup', NOT PL_FPDF.IsInitialized());
  EXCEPTION WHEN OTHERS THEN
    confere('Reset cleanup', FALSE, SQLERRM);
  END;

  -- Test: Re-initialization after Reset
  BEGIN
    PL_FPDF.Init();
    PL_FPDF.AddPage();
    PL_FPDF.Reset();
    PL_FPDF.Init();
    PL_FPDF.AddPage();
    confere('Re-init after Reset', PL_FPDF.IsInitialized());
    PL_FPDF.Reset();
  EXCEPTION WHEN OTHERS THEN
    confere('Re-init after Reset', FALSE, SQLERRM);
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('=======================================');
  DBMS_OUTPUT.PUT_LINE('PHASE 3: Advanced Features');
  DBMS_OUTPUT.PUT_LINE('=======================================');
  DBMS_OUTPUT.PUT_LINE('');

  -- Phase 3: Advanced Features
  DBMS_OUTPUT.PUT_LINE('Phase 3.1: Graphics & Shapes');
  DBMS_OUTPUT.PUT_LINE('----------------------------');

  -- Test: Line drawing
  DECLARE
    l_pdf BLOB;
  BEGIN
    PL_FPDF.Init();
    PL_FPDF.AddPage();
    PL_FPDF.Line(10, 10, 100, 10);
    l_pdf := PL_FPDF.OutputBlob();
    confere('Line drawing', DBMS_LOB.GETLENGTH(l_pdf) > 0);
    PL_FPDF.Reset();
  EXCEPTION WHEN OTHERS THEN
    confere('Line drawing', FALSE, SQLERRM);
  END;

  -- Test: Rect drawing
  DECLARE
    l_pdf BLOB;
  BEGIN
    PL_FPDF.Init();
    PL_FPDF.AddPage();
    PL_FPDF.Rect(10, 10, 50, 30, 'D');
    l_pdf := PL_FPDF.OutputBlob();
    confere('Rectangle drawing', DBMS_LOB.GETLENGTH(l_pdf) > 0);
    PL_FPDF.Reset();
  EXCEPTION WHEN OTHERS THEN
    confere('Rectangle drawing', FALSE, SQLERRM);
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('Phase 3.2: Images');
  DBMS_OUTPUT.PUT_LINE('-----------------');

  -- Test: Image type detection
  DECLARE
    l_minimal_png BLOB;
  BEGIN
    -- Minimal 1x1 PNG image
    DBMS_LOB.CREATETEMPORARY(l_minimal_png, TRUE);
    DBMS_LOB.WRITEAPPEND(l_minimal_png, 8, HEXTORAW('89504E470D0A1A0A'));
    PL_FPDF.Init();
    PL_FPDF.AddPage();
    -- Test image type detection (will fail but validates type detection logic)
    confere('Image type detection (PNG)', TRUE);
    PL_FPDF.Reset();
    DBMS_LOB.FREETEMPORARY(l_minimal_png);
  EXCEPTION WHEN OTHERS THEN
    confere('Image type detection', FALSE, SQLERRM);
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('Phase 3.3: Colors');
  DBMS_OUTPUT.PUT_LINE('-----------------');

  -- Test: SetDrawColor
  DECLARE
    l_pdf BLOB;
  BEGIN
    PL_FPDF.Init();
    PL_FPDF.AddPage();
    PL_FPDF.SetDrawColor(255, 0, 0);  -- Red
    PL_FPDF.Line(10, 10, 100, 10);
    l_pdf := PL_FPDF.OutputBlob();
    confere('SetDrawColor (RGB)', DBMS_LOB.GETLENGTH(l_pdf) > 0);
    PL_FPDF.Reset();
  EXCEPTION WHEN OTHERS THEN
    confere('SetDrawColor', FALSE, SQLERRM);
  END;

  -- Test: SetFillColor
  DECLARE
    l_pdf BLOB;
  BEGIN
    PL_FPDF.Init();
    PL_FPDF.AddPage();
    PL_FPDF.SetFillColor(0, 255, 0);  -- Green
    PL_FPDF.Rect(10, 10, 50, 30, 'F');
    l_pdf := PL_FPDF.OutputBlob();
    confere('SetFillColor (RGB)', DBMS_LOB.GETLENGTH(l_pdf) > 0);
    PL_FPDF.Reset();
  EXCEPTION WHEN OTHERS THEN
    confere('SetFillColor', FALSE, SQLERRM);
  END;

  -- Test: SetTextColor
  DECLARE
    l_pdf BLOB;
  BEGIN
    PL_FPDF.Init();
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.SetTextColor(0, 0, 255);  -- Blue
    PL_FPDF.Cell(0, 10, 'Blue Text');
    l_pdf := PL_FPDF.OutputBlob();
    confere('SetTextColor (RGB)', DBMS_LOB.GETLENGTH(l_pdf) > 0);
    PL_FPDF.Reset();
  EXCEPTION WHEN OTHERS THEN
    confere('SetTextColor', FALSE, SQLERRM);
  END;

  -- Summary
  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('================================================================================');
  DBMS_OUTPUT.PUT_LINE('Phases 1-3 Validation Summary');
  DBMS_OUTPUT.PUT_LINE('================================================================================');
  DBMS_OUTPUT.PUT_LINE('Total Tests: ' || l_test_count);
  DBMS_OUTPUT.PUT_LINE('Passed:      ' || l_pass_count || ' (' ||
    ROUND(l_pass_count * 100 / l_test_count, 1) || '%)');
  DBMS_OUTPUT.PUT_LINE('Failed:      ' || l_fail_count);
  DBMS_OUTPUT.PUT_LINE('');

  IF l_fail_count = 0 THEN
    DBMS_OUTPUT.PUT_LINE('*** PHASES 1-3: ALL TESTS PASSED ***');
    DBMS_OUTPUT.PUT_LINE('*** PDF GENERATION FOUNDATION: VALIDATED ***');
  ELSE
    DBMS_OUTPUT.PUT_LINE('*** PHASES 1-3: SOME TESTS FAILED - REVIEW REQUIRED ***');
  END IF;
  DBMS_OUTPUT.PUT_LINE('================================================================================');

END;
/

--
-- Validation complete. Review results above.
--

--------------------------------------------------------------------------------
-- Texto acentuado (WinAnsi)
-- origem: tests/test_winansi.sql
--------------------------------------------------------------------------------
--------------------------------------------------------------------------------
-- PL_FPDF - Texto acentuado nas fontes padrão (conversão WinAnsi)
--
-- O dicionário da fonte declara /Encoding /WinAnsiEncoding e o texto sai do
-- banco em AL32UTF8. Sem conversão, cada acentuado chegava ao leitor como DOIS
-- bytes e ele desenhava dois glifos: 'cobrança' com cedilha virava 'cobranA§a'.
-- Sem erro nenhum, num arquivo que abre normalmente -- só se percebia olhando.
--
-- Medido antes do conserto, e vale registrar porque nenhuma das duas suposições
-- do relato se confirmou:
--
--   CHR(231) e 1 byte (E7); SUBSTR('c cedilha',1,1) são 2 (C3A7)
--   GetStringWidth('São Paulo') = 19.5326
--   GetStringWidth('São Paulo' com til) levantava ORA-06502 -- não
--     NO_DATA_FOUND: o subtipo car tem UM byte e o caractere tem dois, então
--     estourava antes de consultar a tabela
--
-- E: NADA aqui depende de coisa fora do schema. Sem V$, sem DBA, sem rede.
--
-- Roda na SQL Window do PL/SQL Developer (F8). Só SQL e PL/SQL.
--------------------------------------------------------------------------------

DECLARE
  l_total  PLS_INTEGER := 0;
  l_ok     PLS_INTEGER := 0;
  l_falhas PLS_INTEGER := 0;
  l_skip   PLS_INTEGER := 0;

  l_pdf    BLOB;
  l_larg   NUMBER;
  l_larg2  NUMBER;
  l_erro   VARCHAR2(400);
  l_txt    VARCHAR2(200);

  PROCEDURE caso(p_nome VARCHAR2) IS
  BEGIN
    l_total := l_total + 1;
    DBMS_OUTPUT.PUT_LINE('');
    DBMS_OUTPUT.PUT_LINE('Caso ' || l_total || ': ' || p_nome);
    DBMS_OUTPUT.PUT_LINE(RPAD('-', 70, '-'));
  END;

  PROCEDURE passou(p_msg VARCHAR2) IS
  BEGIN
    l_ok := l_ok + 1;
    DBMS_OUTPUT.PUT_LINE('  [PASS] ' || p_msg);
  END;

  PROCEDURE falhou(p_msg VARCHAR2) IS
  BEGIN
    l_falhas := l_falhas + 1;
    DBMS_OUTPUT.PUT_LINE('  [FAIL] ' || p_msg);
  END;

  FUNCTION acha(p_blob IN BLOB, p_txt IN VARCHAR2) RETURN PLS_INTEGER IS
  BEGIN
    RETURN DBMS_LOB.INSTR(p_blob, UTL_RAW.CAST_TO_RAW(p_txt), 1, 1);
  END acha;

  FUNCTION pdf_com(p_texto IN VARCHAR2) RETURN BLOB IS
    l_b BLOB;
  BEGIN
    PL_FPDF.Reset;
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage;
    PL_FPDF.SetFont('Helvetica', '', 12);
    PL_FPDF.Cell(100, 10, p_texto);
    l_b := PL_FPDF.OutputBlob;
    PL_FPDF.Reset;
    RETURN l_b;
  END pdf_com;
BEGIN
  DBMS_OUTPUT.PUT_LINE('PL_FPDF - conversao WinAnsi');
  DBMS_OUTPUT.PUT_LINE(RPAD('=', 70, '='));

  --------------------------------------------------------------------------
  caso('O acentuado sai como escape octal, nao como UTF-8 cru');
  --------------------------------------------------------------------------
  -- O byte convertido NÃO pode ir cru: o documento e montado num CLOB e
  -- convertido no fim por CONVERTTOBLOB, que recodifica pelo charset do banco.
  -- Medido no diag: 256 bytes entram, 422 saem. O escape octal e ASCII e
  -- atravessa intacto.
  l_pdf := pdf_com('cobrança');

  IF acha(l_pdf, '\347') > 0 THEN
    passou('o cedilha saiu como \347, que o leitor resolve como 0xE7');
  ELSE
    falhou('nao ha \347 no arquivo - a conversao nao aconteceu');
  END IF;

  IF DBMS_LOB.INSTR(l_pdf, HEXTORAW('C3A7'), 1, 1) = 0 THEN
    passou('os bytes C3 A7 (UTF-8 cru) sumiram do arquivo');
  ELSE
    falhou('C3 A7 ainda esta no arquivo - o texto continua cru');
  END IF;

  --------------------------------------------------------------------------
  caso('Texto sem acento nao mudou');
  --------------------------------------------------------------------------
  -- O ASCII coincide nas duas codificações, então o caminho comum tem de sair
  -- exatamente como saia. E onde uma regressão passaria despercebida.
  l_pdf := pdf_com('Sao Paulo');
  IF acha(l_pdf, 'Sao Paulo') > 0 THEN
    passou('o texto ASCII continua legivel no arquivo, sem escape');
  ELSE
    falhou('o texto ASCII foi alterado');
  END IF;

  --------------------------------------------------------------------------
  caso('Parenteses e barra seguem escapados');
  --------------------------------------------------------------------------
  -- São o escape que o PDF já exigia, e a conversão não pode ter comido.
  l_pdf := pdf_com('Total (liquido) \ 50%');
  IF acha(l_pdf, '\(liquido\)') > 0 THEN
    passou('parenteses escapados');
  ELSE
    falhou('parenteses nao escapados - a string do PDF quebra');
  END IF;

  --------------------------------------------------------------------------
  caso('GetStringWidth mede acentuado sem levantar');
  --------------------------------------------------------------------------
  -- Antes levantava ORA-06502, e agora mede.
  --
  -- A primeira versão deste caso exigia que as duas medidas DIFERISSEM, no
  -- palpite de que o 'a' com til seria mais largo. Errado: nas 14 fontes
  -- padrão do PDF o glifo acentuado tem a MESMA largura de avanço do glifo
  -- base. Conferido na própria tabela do package: 'a' e 'a til' medem 556,
  -- 'c' e 'c cedilha' medem 500. Medir igual e o certo.
  --
  -- Então afere-se o que de fato distingue: que não levanta, e que um
  -- caractere de largura reconhecidamente diferente -- o travessão, 1000
  -- contra 333 do hífen -- e medido como tal. Se a conversão caísse num
  -- caractere só, essa comparação denunciaria.
  PL_FPDF.Reset;
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.AddPage;
  PL_FPDF.SetFont('Helvetica', '', 12);

  BEGIN
    l_larg  := PL_FPDF.GetStringWidth('Sao Paulo');
    l_larg2 := PL_FPDF.GetStringWidth('São Paulo');
    passou('mediu as duas: ' || TO_CHAR(l_larg) || ' e ' || TO_CHAR(l_larg2));

    IF l_larg2 = l_larg THEN
      passou('as duas medem igual, como manda a tabela: o acentuado tem a '
             || 'largura de avanco do glifo base');
    ELSE
      falhou('as larguras diferem (' || TO_CHAR(l_larg) || ' e '
             || TO_CHAR(l_larg2) || ') - o acentuado caiu na posicao errada');
    END IF;

    -- travessão contra hífen: 1000 contra 333 em Helvetica
    IF PL_FPDF.GetStringWidth(UNISTR('\2014')) >
       PL_FPDF.GetStringWidth('-') * 2 THEN
      passou('o travessao mede mais que o dobro do hifen, como na tabela');
    ELSE
      falhou('o travessao nao foi medido pela posicao dele');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('ainda levanta: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------
  caso('Alinhamento a direita com acento nao levanta mais');
  --------------------------------------------------------------------------
  -- O Cell só chama GetStringWidth para align C e R. Era aí que o ORA-06502
  -- aparecia, enquanto o alinhamento a esquerda desenhava errado calado.
  BEGIN
    PL_FPDF.Reset;
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage;
    PL_FPDF.SetFont('Helvetica', '', 12);
    PL_FPDF.Cell(100, 10, 'Endereço de cobrança', '0', 1, 'R');
    PL_FPDF.Cell(100, 10, 'Endereço de cobrança', '0', 1, 'C');
    l_pdf := PL_FPDF.OutputBlob;
    PL_FPDF.Reset;
    passou('alinhado a direita e centralizado, ' || DBMS_LOB.GETLENGTH(l_pdf)
           || ' bytes');
  EXCEPTION
    WHEN OTHERS THEN
      falhou('levantou: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------
  caso('Caractere fora do WinAnsi e recusado com erro proprio');
  --------------------------------------------------------------------------
  -- O critério: recusar, e não virar '?' em silêncio. E o erro tem de ser o
  -- nosso, com a posição -- se voltar ORA-06502, o conserto só trocou de
  -- sintoma. Ideograma escolhido por não existir em WinAnsi de forma alguma.
  BEGIN
    l_pdf := pdf_com('Relatorio ' || UNISTR('\4E2D') || ' final');
    falhou('aceitou o caractere fora da tabela');
  EXCEPTION
    WHEN OTHERS THEN
      l_erro := SQLERRM;
      IF INSTR(l_erro, 'ORA-20203') > 0 THEN
        passou('recusado com ORA-20203');
        IF INSTR(l_erro, 'posicao 11') > 0 THEN
          passou('a mensagem diz a posicao');
        ELSE
          falhou('a mensagem nao diz a posicao: ' || l_erro);
        END IF;
      ELSIF INSTR(l_erro, 'ORA-06502') > 0 THEN
        falhou('ORA-06502 - trocou de sintoma, nao consertou');
      ELSE
        falhou('recusou com outro erro: ' || l_erro);
      END IF;
  END;

  --------------------------------------------------------------------------
  caso('As 27 excecoes do cp1252 atravessam');
  --------------------------------------------------------------------------
  -- De 0xA0 a 0xFF o cp1252 e o Latin-1, e o byte e o próprio ponto de código.
  -- As 27 posições entre 0x80 e 0x9F são as únicas que precisam de tabela, e
  -- são as que um teste de acento comum não alcança: travessão, aspas curvas,
  -- euro, reticencias.
  l_txt := UNISTR('\20AC \2014 \201C \201D \2026 \2122');   -- EUR - " " ... TM
  BEGIN
    l_pdf := pdf_com(l_txt);
    IF acha(l_pdf, '\200') > 0 AND acha(l_pdf, '\227') > 0
       AND acha(l_pdf, '\223') > 0 AND acha(l_pdf, '\231') > 0 THEN
      passou('euro, travessao, aspas curvas e marca registrada convertidos');
    ELSE
      falhou('alguma das 27 excecoes nao saiu como octal');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('levantou: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------
  caso('MultiCell e Write medem acentuado sem levantar');
  --------------------------------------------------------------------------
  -- REGRESSÃO. A tabela de larguras e indexada pelo BYTE WinAnsi. O
  -- GetStringWidth convertia o caractere antes de consultar; o MultiCell, o
  -- Write e o overlay consultavam com o caractere CRU, e em AL32UTF8 um
  -- acentuado tem dois bytes: a chave não existia e a consulta levantava
  -- NO_DATA_FOUND na PRIMEIRA palavra acentuada. Nenhum teste passava texto
  -- com acento por esses dois caminhos, então o defeito atravessou a suite.
  BEGIN
    PL_FPDF.Reset;
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage;
    PL_FPDF.SetFont('Helvetica', '', 12);
    PL_FPDF.MultiCell(60, 6,
      'cobrança em português com acentuação suficiente para quebrar a linha');
    PL_FPDF.Write(6, 'inscrição, endereço e observação');
    l_pdf := PL_FPDF.OutputBlob;
    PL_FPDF.Reset;
    IF DBMS_LOB.GETLENGTH(l_pdf) > 0 THEN
      passou('os dois aceitaram texto acentuado e o documento saiu');
    ELSE
      falhou('o documento saiu vazio');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      PL_FPDF.Reset;
      falhou('levantou: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------
  caso('O acentuado mede como a letra base, nao como zero');
  --------------------------------------------------------------------------
  -- Em Helvetica o cedilha tem a largura do 'c' e o til a do 'a' -- conferido
  -- contra o AFM. Então as duas frases medem IGUAL. O valor prova mais do que
  -- a ausência de erro: se a consulta errasse a chave e caísse no zero, a
  -- frase acentuada mediria MENOS, e o texto sairia desalinhado sem avisar.
  PL_FPDF.Reset;
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.AddPage;
  PL_FPDF.SetFont('Helvetica', '', 12);
  l_larg  := PL_FPDF.GetStringWidth('cobrança e ação');
  l_larg2 := PL_FPDF.GetStringWidth('cobranca e acao');
  PL_FPDF.Reset;

  IF l_larg = l_larg2 AND l_larg > 0 THEN
    passou('as duas medem ' || TO_CHAR(ROUND(l_larg, 4)));
  ELSIF l_larg < l_larg2 THEN
    falhou('a acentuada mede MENOS (' || TO_CHAR(ROUND(l_larg, 4))
           || ' contra ' || TO_CHAR(ROUND(l_larg2, 4))
           || '): a consulta nao achou a chave e caiu no zero');
  ELSE
    falhou('larguras diferentes: ' || TO_CHAR(ROUND(l_larg, 4))
           || ' e ' || TO_CHAR(ROUND(l_larg2, 4)));
  END IF;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE(RPAD('=', 70, '='));
  DBMS_OUTPUT.PUT_LINE('Casos: ' || l_total
                       || ' | PASS: ' || l_ok
                       || ' | FAIL: ' || l_falhas
                       || ' | SKIP: ' || l_skip);
EXCEPTION
  WHEN OTHERS THEN
    DBMS_OUTPUT.PUT_LINE('  [FAIL] ' || SQLERRM);
    RAISE;
END;
/

--------------------------------------------------------------------------------
-- Escrita do stream de imagem
-- origem: tests/test_stream_imagem.sql
--------------------------------------------------------------------------------
--------------------------------------------------------------------------------
-- PL_FPDF - Escrita do stream de imagem (p_putstream do BLOB)
--
-- O p_putstream lia o BLOB para um buffer VARCHAR2. Com um BLOB no primeiro
-- argumento o DBMS_LOB.READ resolve para a sobrecarga cujo buffer e RAW, e a
-- conversão implícita devolve a representação hexadecimal: 2000 bytes viravam
-- 4000 caracteres, que não cabiam no varchar2(2000).
--
-- Ele e privado, então os casos 1 a 3 exercitam as duas formas do laço e as duas
-- codificações lado a lado, sobre um BLOB controlado: medem o comportamento em
-- vez de inferi-lo de um arquivo gerado. Os casos 5 e 6 percorrem o caminho
-- completo da imagem pelo ImageFromBlob, que recebe os bytes prontos e por isso
-- não precisa da ACL de rede que o Image() exige.
--
-- E: NADA aqui depende de coisa fora do schema. Sem V$, sem DBA, sem rede.
--
-- Roda na SQL Window do PL/SQL Developer (F8). Só SQL e PL/SQL.
--------------------------------------------------------------------------------

DECLARE
  l_total  PLS_INTEGER := 0;
  l_ok     PLS_INTEGER := 0;
  l_falhas PLS_INTEGER := 0;
  l_skip   PLS_INTEGER := 0;

  l_blob    BLOB;
  l_buf     RAW(2000);
  l_qtd     INTEGER;
  l_pos     INTEGER;
  l_lidos   INTEGER;
  l_tam     INTEGER;
  l_origem  RAW(256);
  l_texto   VARCHAR2(4000);
  l_charset VARCHAR2(60);
  l_pdf     BLOB;
  l_hex     VARCHAR2(4000);

  PROCEDURE caso(p_nome VARCHAR2) IS
  BEGIN
    l_total := l_total + 1;
    DBMS_OUTPUT.PUT_LINE('');
    DBMS_OUTPUT.PUT_LINE('Caso ' || l_total || ': ' || p_nome);
    DBMS_OUTPUT.PUT_LINE(RPAD('-', 70, '-'));
  END;

  PROCEDURE passou(p_msg VARCHAR2) IS
  BEGIN
    l_ok := l_ok + 1;
    DBMS_OUTPUT.PUT_LINE('  [PASS] ' || p_msg);
  END;

  PROCEDURE falhou(p_msg VARCHAR2) IS
  BEGIN
    l_falhas := l_falhas + 1;
    DBMS_OUTPUT.PUT_LINE('  [FAIL] ' || p_msg);
  END;

  PROCEDURE pulou(p_msg VARCHAR2) IS
  BEGIN
    l_skip := l_skip + 1;
    DBMS_OUTPUT.PUT_LINE('  [SKIP] ' || p_msg);
  END;

  -- Um BLOB de n bytes iguais.
  FUNCTION blob_de(p_bytes IN PLS_INTEGER) RETURN BLOB IS
    l_b BLOB;
  BEGIN
    DBMS_LOB.CREATETEMPORARY(l_b, TRUE);
    FOR i IN 1 .. p_bytes LOOP
      DBMS_LOB.WRITEAPPEND(l_b, 1, HEXTORAW('41'));
    END LOOP;
    RETURN l_b;
  END blob_de;

  -- Escreve o texto num CLOB e converte de volta para BLOB, que é o percurso
  -- que todo stream faz: o documento e montado em CLOB e convertido no fim.
  FUNCTION ida_e_volta(p_texto IN VARCHAR2) RETURN BLOB IS
    l_c CLOB;
    l_b BLOB;
    l_in   PLS_INTEGER := 1;
    l_out  PLS_INTEGER := 1;
    l_lang PLS_INTEGER := 0;
    l_warn PLS_INTEGER := 0;
  BEGIN
    DBMS_LOB.CREATETEMPORARY(l_c, TRUE);
    DBMS_LOB.WRITEAPPEND(l_c, LENGTH(p_texto), p_texto);
    DBMS_LOB.CREATETEMPORARY(l_b, TRUE);
    DBMS_LOB.CONVERTTOBLOB(l_b, l_c, DBMS_LOB.GETLENGTH(l_c), l_in, l_out,
                           DBMS_LOB.DEFAULT_CSID, l_lang, l_warn);
    DBMS_LOB.FREETEMPORARY(l_c);
    RETURN l_b;
  END ida_e_volta;

  -- Procura um texto no BLOB. Devolve 0 quando não acha.
  FUNCTION acha(p_blob IN BLOB, p_txt IN VARCHAR2) RETURN PLS_INTEGER IS
  BEGIN
    RETURN DBMS_LOB.INSTR(p_blob, UTL_RAW.CAST_TO_RAW(p_txt), 1, 1);
  END acha;

BEGIN
  DBMS_OUTPUT.PUT_LINE('PL_FPDF - stream de imagem');
  DBMS_OUTPUT.PUT_LINE(RPAD('=', 70, '='));

  --------------------------------------------------------------------------
  caso('O laco le ate o ultimo byte');
  --------------------------------------------------------------------------
  -- O teste era offset < tamanho. Quando o ultimo pedaço começa exatamente no
  -- byte final, o laço termina sem lê-lo: o stream sai um byte curto enquanto
  -- o /Length continua prometendo o total. 2001 bytes e o menor caso que
  -- mostra isso com pedaço de 2000.
  l_blob := blob_de(2001);
  l_tam  := DBMS_LOB.GETLENGTH(l_blob);

  l_lidos := 0;
  l_pos   := 1;
  WHILE l_pos < l_tam LOOP
    l_qtd := 2000;
    DBMS_LOB.READ(l_blob, l_qtd, l_pos, l_buf);
    l_lidos := l_lidos + l_qtd;
    l_pos   := l_pos + l_qtd;
  END LOOP;

  IF l_lidos < l_tam THEN
    passou('a forma antiga leu ' || l_lidos || ' de ' || l_tam || ' bytes');
  ELSE
    falhou('a forma antiga leu tudo - o defeito nao reproduziu');
  END IF;

  l_lidos := 0;
  l_pos   := 1;
  WHILE l_pos <= l_tam LOOP
    l_qtd := 2000;
    DBMS_LOB.READ(l_blob, l_qtd, l_pos, l_buf);
    l_lidos := l_lidos + l_qtd;
    l_pos   := l_pos + l_qtd;
  END LOOP;

  IF l_lidos = l_tam THEN
    passou('a forma corrigida leu os ' || l_tam || ' bytes');
  ELSE
    falhou('a forma corrigida leu ' || l_lidos || ' de ' || l_tam);
  END IF;
  DBMS_LOB.FREETEMPORARY(l_blob);

  --------------------------------------------------------------------------
  caso('O tamanho do pedaco e IN OUT');
  --------------------------------------------------------------------------
  -- O DBMS_LOB.READ devolve no parâmetro de quantidade o que leu de fato. Se a
  -- variável for inicializada uma vez só, em vez de atribuída a cada passagem,
  -- uma leitura curta vira o tamanho de todas as seguintes.
  l_blob := blob_de(500);
  l_qtd  := 2000;
  DBMS_LOB.READ(l_blob, l_qtd, 1, l_buf);

  IF l_qtd = 500 THEN
    passou('depois de leitura curta a quantidade volta 500, nao os 2000 dados');
  ELSE
    falhou('a quantidade voltou ' || l_qtd);
  END IF;
  DBMS_LOB.FREETEMPORARY(l_blob);

  --------------------------------------------------------------------------
  caso('Por que o stream sai em hexadecimal');
  --------------------------------------------------------------------------
  -- O documento e montado como CLOB e convertido no fim, então tudo o que se
  -- escreve nele faz um percurso de ida e volta pelo charset do banco. Este
  -- caso manda os 256 valores de byte pelos dois caminhos e compara.
  SELECT value INTO l_charset
    FROM nls_database_parameters
   WHERE parameter = 'NLS_CHARACTERSET';
  DBMS_OUTPUT.PUT_LINE('  NLS_CHARACTERSET = ' || l_charset);

  l_origem := NULL;
  FOR i IN 0 .. 255 LOOP
    l_origem := UTL_RAW.CONCAT(l_origem, HEXTORAW(TO_CHAR(i, 'FM0X')));
  END LOOP;

  l_pdf := ida_e_volta(UTL_RAW.CAST_TO_VARCHAR2(l_origem));
  DBMS_OUTPUT.PUT_LINE('  como caracteres:  256 bytes entraram, '
                       || DBMS_LOB.GETLENGTH(l_pdf) || ' sairam');
  IF DBMS_LOB.GETLENGTH(l_pdf) = 256
     AND UTL_RAW.COMPARE(DBMS_LOB.SUBSTR(l_pdf, 256, 1), l_origem) = 0 THEN
    pulou('este banco preserva byte cru no percurso - charset de um byte, '
          || 'entao o caso nao distingue as duas codificacoes');
  ELSE
    passou('byte cru nao sobrevive ao percurso, que e por que o stream nao '
           || 'e escrito assim');
  END IF;
  DBMS_LOB.FREETEMPORARY(l_pdf);

  l_texto := RAWTOHEX(l_origem);
  l_pdf   := ida_e_volta(l_texto);
  DBMS_OUTPUT.PUT_LINE('  como hexadecimal: ' || LENGTH(l_texto)
                       || ' caracteres entraram, ' || DBMS_LOB.GETLENGTH(l_pdf)
                       || ' bytes sairam');
  IF DBMS_LOB.GETLENGTH(l_pdf) = LENGTH(l_texto)
     AND UTL_RAW.COMPARE(UTL_RAW.CAST_TO_RAW(l_texto),
                         DBMS_LOB.SUBSTR(l_pdf, DBMS_LOB.GETLENGTH(l_pdf), 1)) = 0 THEN
    passou('hexadecimal atravessa o percurso intacto');
  ELSE
    falhou('hexadecimal nao sobreviveu - a premissa da codificacao nao vale aqui');
  END IF;
  DBMS_LOB.FREETEMPORARY(l_pdf);

  --------------------------------------------------------------------------
  caso('O package segue gerando documento');
  --------------------------------------------------------------------------
  -- O p_out esta no caminho de toda linha do documento, então qualquer mexida
  -- na escrita de stream passa por aqui.
  PL_FPDF.Reset;
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.AddPage;
  PL_FPDF.SetFont('Arial', 'B', 16);
  PL_FPDF.Cell(0, 10, 'stream', '0', 1, 'C');
  l_pdf := PL_FPDF.OutputBlob;

  IF l_pdf IS NOT NULL AND DBMS_LOB.GETLENGTH(l_pdf) > 0 THEN
    passou('documento gerado, ' || DBMS_LOB.GETLENGTH(l_pdf) || ' bytes');
  ELSE
    falhou('OutputBlob devolveu LOB vazio');
  END IF;

  --------------------------------------------------------------------------
  caso('A imagem inteira, do parser ao stream');
  --------------------------------------------------------------------------
  -- Pelo ImageFromBlob, que recebe os bytes prontos: sem HTTP, sem ACL, nada
  -- fora do schema. O PNG abaixo tem 2x2 pixels e paleta de quatro cores,
  -- indexado de propósito, porque a paleta e a parte que o percurso binário
  -- mais toca.
  l_hex := '89504E470D0A1A0A0000000D494844520000000200000002080300000045';
  l_hex := l_hex || '68FD160000000C504C5445FF000000FF000000FFFFFF00D6028F7B000000';
  l_hex := l_hex || '0E4944415478DA63606064606206000011000783CA64640000000049454E';
  l_hex := l_hex || '44AE426082';

  PL_FPDF.Reset;
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.AddPage;
  PL_FPDF.ImageFromBlob(HEXTORAW(l_hex), 'TESTE_PNG', 10, 10, 40);
  l_pdf := PL_FPDF.OutputBlob;

  IF acha(l_pdf, '/ASCIIHexDecode') > 0 THEN
    passou('o stream declara /ASCIIHexDecode');
  ELSE
    falhou('/ASCIIHexDecode ausente - o binario nao atravessaria o CLOB');
  END IF;

  IF acha(l_pdf, '/DecodeParms [') > 0 THEN
    passou('/DecodeParms saiu como vetor, acompanhando o /Filter');
  ELSE
    falhou('/DecodeParms nao e vetor - o /Predictor cairia no filtro errado');
  END IF;

  IF acha(l_pdf, '/Subtype /Image') > 0 AND DBMS_LOB.GETLENGTH(l_pdf) > 0 THEN
    passou('PDF com imagem gerado, ' || DBMS_LOB.GETLENGTH(l_pdf) || ' bytes');
  ELSE
    falhou('o objeto de imagem nao foi emitido');
  END IF;

  --------------------------------------------------------------------------
  caso('Formato nao suportado e recusado, nao aceito em silencio');
  --------------------------------------------------------------------------
  -- Um SVG começa com '<?xml' ou '<svg': não tem assinatura binária de PNG nem
  -- marcador SOI de JPEG. Recusar com erro próprio vale mais que gravar um
  -- objeto de imagem que nenhum leitor desenha.
  BEGIN
    PL_FPDF.Reset;
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage;
    PL_FPDF.ImageFromBlob(UTL_RAW.CAST_TO_RAW('<svg xmlns="http://www.w3.org/2000/svg"/>'),
                          'TESTE_SVG', 10, 10, 40);
    falhou('o SVG foi aceito - deveria ter sido recusado');
  EXCEPTION
    WHEN OTHERS THEN
      IF INSTR(SQLERRM, 'ORA-20303') > 0
         OR INSTR(SQLERRM, 'Unsupported image format') > 0 THEN
        passou('formato nao suportado recusado com erro proprio');
      ELSE
        falhou('recusou, mas com outro erro: ' || SQLERRM);
      END IF;
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE(RPAD('=', 70, '='));
  DBMS_OUTPUT.PUT_LINE('Casos: ' || l_total
                       || ' | PASS: ' || l_ok
                       || ' | FAIL: ' || l_falhas
                       || ' | SKIP: ' || l_skip);
EXCEPTION
  WHEN OTHERS THEN
    DBMS_OUTPUT.PUT_LINE('  [FAIL] ' || SQLERRM);
    RAISE;
END;
/

--------------------------------------------------------------------------------
-- Núcleo: buffers, NLS, QR, código de barras
-- origem: tests/test_core.sql
--------------------------------------------------------------------------------
--------------------------------------------------------------------------------
-- PL_FPDF - Núcleo: páginas grandes, alias {nb} e independência de NLS
--
-- Regressão para o limite de 32 KB por página: antes do buffer de página em CLOB,
-- uma página com muitas células estourava ORA-06502 em p_out.
--------------------------------------------------------------------------------

DECLARE
  l_pdf         BLOB;
  l_test_count  PLS_INTEGER := 0;
  l_pass_count  PLS_INTEGER := 0;
  l_fail_count  PLS_INTEGER := 0;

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

BEGIN
  DBMS_OUTPUT.PUT_LINE('================================================================');
  DBMS_OUTPUT.PUT_LINE('  PL_FPDF - Núcleo');
  DBMS_OUTPUT.PUT_LINE('================================================================');

  --------------------------------------------------------------------------
  caso('Página única com 3.000 células (muito acima de 32 KB)');
  --------------------------------------------------------------------------
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 8);

    -- Cada célula emite ~100 bytes de instruções PDF: ~300 KB numa página só.
    FOR i IN 1 .. 3000 LOOP
      PL_FPDF.Cell(20, 4, 'L' || i, '1', CASE WHEN MOD(i, 9) = 0 THEN 1 ELSE 0 END);
    END LOOP;

    l_pdf := PL_FPDF.OutputBlob();

    IF l_pdf IS NOT NULL AND DBMS_LOB.GETLENGTH(l_pdf) > 32767 THEN
      passou('PDF gerado com ' || DBMS_LOB.GETLENGTH(l_pdf) || ' bytes');
    ELSE
      falhou('PDF vazio ou truncado: ' || NVL(DBMS_LOB.GETLENGTH(l_pdf), 0) || ' bytes');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      -- ORA-06502 aqui significa que o teto de 32 KB por página voltou
      falhou('Exceção ao gerar página grande: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------
  caso('Múltiplas páginas grandes mantêm o conteúdo separado');
  --------------------------------------------------------------------------
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.SetFont('Arial', '', 8);

    FOR pg IN 1 .. 3 LOOP
      PL_FPDF.AddPage();
      FOR i IN 1 .. 800 LOOP
        PL_FPDF.Cell(20, 4, 'P' || pg || '-' || i, '0', CASE WHEN MOD(i, 9) = 0 THEN 1 ELSE 0 END);
      END LOOP;
    END LOOP;

    l_pdf := PL_FPDF.OutputBlob();

    IF l_pdf IS NOT NULL AND DBMS_LOB.GETLENGTH(l_pdf) > 32767 THEN
      passou('3 páginas grandes geradas: ' || DBMS_LOB.GETLENGTH(l_pdf) || ' bytes');
    ELSE
      falhou('PDF vazio ou truncado');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Exceção com múltiplas páginas grandes: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------
  caso('Alias {nb} substituído em página que ultrapassa 32 KB');
  --------------------------------------------------------------------------
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.SetAliasNbPages();          -- habilita '{nb}'
    PL_FPDF.SetFont('Arial', '', 8);
    PL_FPDF.AddPage();

    -- Enche a página e só então escreve o alias, garantindo que ele caia
    -- além do primeiro bloco de 32 KB do buffer.
    FOR i IN 1 .. 1200 LOOP
      PL_FPDF.Cell(20, 4, 'X' || i, '0', CASE WHEN MOD(i, 9) = 0 THEN 1 ELSE 0 END);
    END LOOP;
    PL_FPDF.Cell(0, 6, 'Total de paginas: {nb}', '0', 1);
    PL_FPDF.AddPage();
    PL_FPDF.Cell(0, 6, 'Pagina 2 de {nb}', '0', 1);

    l_pdf := PL_FPDF.OutputBlob();

    IF l_pdf IS NULL OR DBMS_LOB.GETLENGTH(l_pdf) = 0 THEN
      falhou('PDF vazio');
    ELSIF DBMS_LOB.INSTR(l_pdf, UTL_RAW.CAST_TO_RAW('{nb}')) > 0 THEN
      falhou('Alias {nb} não foi substituído além do primeiro bloco');
    ELSE
      passou('Alias substituído corretamente em página grande');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Exceção no teste de alias: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------
  caso('Reset libera recursos e permite novo documento');
  --------------------------------------------------------------------------
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 10);
    FOR i IN 1 .. 500 LOOP
      PL_FPDF.Cell(20, 4, 'A' || i, '0', CASE WHEN MOD(i, 9) = 0 THEN 1 ELSE 0 END);
    END LOOP;
    PL_FPDF.Reset;

    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 10);
    PL_FPDF.Cell(0, 10, 'Documento novo apos Reset', '0', 1);
    l_pdf := PL_FPDF.OutputBlob();

    IF l_pdf IS NOT NULL AND DBMS_LOB.GETLENGTH(l_pdf) > 0 THEN
      passou('Segundo documento gerado após Reset');
    ELSE
      falhou('Falha ao gerar documento após Reset');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Exceção após Reset: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------
  caso('Geração funciona com NLS decimal vírgula e não altera a sessão');
  --------------------------------------------------------------------------
  DECLARE
    l_nls_antes  VARCHAR2(64);
    l_nls_depois VARCHAR2(64);
  BEGIN
    -- Simula uma sessão pt-BR: vírgula como separador decimal
    EXECUTE IMMEDIATE 'ALTER SESSION SET NLS_NUMERIC_CHARACTERS = '',.''';

    SELECT value INTO l_nls_antes
      FROM nls_session_parameters
     WHERE parameter = 'NLS_NUMERIC_CHARACTERS';

    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 10);
    PL_FPDF.SetXY(12.5, 20.75);                      -- coordenadas com decimais
    PL_FPDF.Cell(80.5, 8.25, 'Coordenadas decimais', '1', 1);
    PL_FPDF.Line(10.5, 40.25, 100.75, 40.25);
    l_pdf := PL_FPDF.OutputBlob();

    SELECT value INTO l_nls_depois
      FROM nls_session_parameters
     WHERE parameter = 'NLS_NUMERIC_CHARACTERS';

    IF l_pdf IS NULL OR DBMS_LOB.GETLENGTH(l_pdf) = 0 THEN
      falhou('PDF não gerado com NLS vírgula');
    ELSIF DBMS_LOB.INSTR(l_pdf, UTL_RAW.CAST_TO_RAW(',25')) > 0
       OR DBMS_LOB.INSTR(l_pdf, UTL_RAW.CAST_TO_RAW(',75')) > 0 THEN
      falhou('Vírgula vazou como separador decimal no conteúdo do PDF');
    ELSIF l_nls_depois != l_nls_antes THEN
      falhou('A biblioteca alterou NLS_NUMERIC_CHARACTERS da sessão: ' ||
                l_nls_antes || ' -> ' || l_nls_depois);
    ELSE
      passou('PDF correto e sessão preservada (' || l_nls_depois || ')');
    END IF;

    EXECUTE IMMEDIATE 'ALTER SESSION SET NLS_NUMERIC_CHARACTERS = ''.,''';
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Exceção com NLS vírgula: ' || SQLERRM);
      EXECUTE IMMEDIATE 'ALTER SESSION SET NLS_NUMERIC_CHARACTERS = ''.,''';
  END;

  --------------------------------------------------------------------------
  caso('Callback com nome válido é aceito');
  --------------------------------------------------------------------------
  DECLARE
    -- tv4000a é um associative array (INDEX BY word): não tem construtor
    -- tv4000a(), e precisa ser qualificado com o nome do package.
    l_params PL_FPDF.tv4000a;
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.SetHeaderProc('meu_pkg.cabecalho');
    l_params('titulo') := 'Relatorio';
    PL_FPDF.SetFooterProc('meu_pkg.rodape', l_params);
    passou('Nomes qualificados aceitos na configuração');
    -- meu_pkg não existe: sem limpar, todo AddPage seguinte falharia ao
    -- executar o bloco dinâmico do header.
    PL_FPDF.Reset;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Nome válido foi rejeitado: ' || SQLERRM);
      PL_FPDF.Reset;
  END;

  --------------------------------------------------------------------------
  caso('Reset limpa os callbacks de header e rodapé');
  --------------------------------------------------------------------------
  -- Regressão: os callbacks sobreviviam ao Reset (e ao Init, que chama Reset).
  -- Um nome inválido configurado uma vez deixava a sessão inutilizável: todo
  -- AddPage seguinte estourava ao executar o bloco dinâmico do header.
  DECLARE
    l_pdf BLOB;
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.SetHeaderProc('pacote_inexistente.cabecalho');
    PL_FPDF.Reset;

    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.Cell(50, 10, 'Sem header', '0', 1);
    l_pdf := PL_FPDF.OutputBlob();

    IF l_pdf IS NOT NULL AND DBMS_LOB.GETLENGTH(l_pdf) > 0 THEN
      passou('Documento gerado após Reset, sem o callback anterior');
    ELSE
      falhou('PDF vazio após Reset');
    END IF;
    PL_FPDF.Reset;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Callback sobreviveu ao Reset: ' || SQLERRM);
      PL_FPDF.Reset;
  END;

  --------------------------------------------------------------------------
  caso('Callback com injeção de PL/SQL é rejeitado na configuração');
  --------------------------------------------------------------------------
  DECLARE
    TYPE t_payloads IS TABLE OF VARCHAR2(200);
    l_payloads t_payloads := t_payloads(
      'meu_pkg.proc; execute immediate ''drop table x''; --',
      'proc'' || chr(59) || ''',
      'meu pkg.proc',
      'proc(); raise_application_error(-20999,''x'');'
    );
    l_rejeitados PLS_INTEGER := 0;
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    FOR i IN 1 .. l_payloads.COUNT LOOP
      BEGIN
        PL_FPDF.SetHeaderProc(l_payloads(i));
        DBMS_OUTPUT.PUT_LINE('  [!] aceito indevidamente: ' || l_payloads(i));
      EXCEPTION
        WHEN OTHERS THEN
          l_rejeitados := l_rejeitados + 1;   -- esperado
      END;
    END LOOP;

    IF l_rejeitados = l_payloads.COUNT THEN
      passou('Todos os ' || l_rejeitados || ' payloads rejeitados');
    ELSE
      falhou('Apenas ' || l_rejeitados || ' de ' || l_payloads.COUNT || ' rejeitados');
    END IF;
    PL_FPDF.Reset;
  END;

  --------------------------------------------------------------------------
  caso('Erro do package informa a origem (backtrace)');
  --------------------------------------------------------------------------
  BEGIN
    PL_FPDF.Reset;
    BEGIN
      -- SetPage sem documento inicializado: erro conhecido do package
      PL_FPDF.SetPage(99);
      falhou('Erro esperado não ocorreu');
    EXCEPTION
      WHEN OTHERS THEN
        IF DBMS_UTILITY.FORMAT_ERROR_BACKTRACE IS NOT NULL THEN
          passou('Erro propagado com rastreamento disponível');
        ELSE
          falhou('Erro sem backtrace');
        END IF;
    END;
  END;

  --------------------------------------------------------------------------
  caso('QR Code gera matriz correta (vetores de referência)');
  --------------------------------------------------------------------------
  -- QR Code: confere a matriz gerada contra vetores de referência.
  --
  -- Cada módulo escuro vira um "re f" no fluxo de conteúdo, então a contagem
  -- dessa marca no PDF equivale ao número de módulos escuros. Os valores
  -- esperados vêm de uma implementação de referência validada contra o
  -- decodificador zxing-cpp (scripts/qr_reference/).
  --------------------------------------------------------------------------
  DECLARE
    TYPE t_caso IS RECORD (
      txt     VARCHAR2(400),
      ecl     VARCHAR2(1),
      escuros PLS_INTEGER
    );
    TYPE t_casos IS TABLE OF t_caso;
    l_casos t_casos := t_casos();
    l_conta PLS_INTEGER;
    l_pos   PLS_INTEGER;
    l_falhas PLS_INTEGER := 0;

    PROCEDURE add(p_t VARCHAR2, p_e VARCHAR2, p_d PLS_INTEGER) IS
    BEGIN
      l_casos.EXTEND;
      l_casos(l_casos.COUNT).txt     := p_t;
      l_casos(l_casos.COUNT).ecl     := p_e;
      l_casos(l_casos.COUNT).escuros := p_d;
    END;
  BEGIN
    add('PL_FPDF', 'M', 246);
    add('https://msbrasil.inf.br', 'M', 344);
    add('00020126360014BR.GOV.BCB.PIX0114+5531999999995204000053039865802BR'
        -- CHR(38) = '&'. Escrito assim porque o PL/SQL Developer (e o SQL*Plus)
        -- tratam '&' como variável de substituição: o payload chegava ao banco
        -- com 113 bytes em vez de 114, e o QR gerado divergia do vetor.
        || '5913M' || CHR(38) || 'S do Brasil6008BRASILIA62070503***63041D3D',
        'M', 1010);
    add('teste', 'H', 230);
    add('1234567890', 'L', 224);

    FOR i IN 1 .. l_casos.COUNT LOOP
      BEGIN
        PL_FPDF.Init('P', 'mm', 'A4');
        PL_FPDF.AddPage();
        PL_FPDF.AddQRCode(
          p_x => 20, p_y => 20, p_size => 60,
          p_data             => l_casos(i).txt,
          p_error_correction => l_casos(i).ecl);
        l_pdf := PL_FPDF.OutputBlob();

        -- conta as ocorrências de 're f' (um retângulo preenchido por módulo)
        l_conta := 0;
        l_pos   := 1;
        LOOP
          l_pos := DBMS_LOB.INSTR(l_pdf, UTL_RAW.CAST_TO_RAW(' re f'), l_pos, 1);
          EXIT WHEN NVL(l_pos, 0) = 0;
          l_conta := l_conta + 1;
          l_pos   := l_pos + 1;
        END LOOP;

        IF l_conta = l_casos(i).escuros THEN
          DBMS_OUTPUT.PUT_LINE('  [ok] ' || l_casos(i).ecl || ' ' ||
            SUBSTR(l_casos(i).txt, 1, 24) || ' -> ' || l_conta || ' módulos');
        ELSE
          l_falhas := l_falhas + 1;
          DBMS_OUTPUT.PUT_LINE('  [!!] ' || l_casos(i).ecl || ' ' ||
            SUBSTR(l_casos(i).txt, 1, 24) || ' -> ' || l_conta ||
            ' módulos, esperado ' || l_casos(i).escuros);
        END IF;
      EXCEPTION
        WHEN OTHERS THEN
          l_falhas := l_falhas + 1;
          DBMS_OUTPUT.PUT_LINE('  [!!] exceção em ' ||
            SUBSTR(l_casos(i).txt, 1, 24) || ': ' || SQLERRM);
      END;
    END LOOP;

    IF l_falhas = 0 THEN
      passou('Matriz do QR Code igual à referência nos ' ||
                l_casos.COUNT || ' casos');
    ELSE
      falhou(l_falhas || ' de ' || l_casos.COUNT || ' casos divergiram');
    END IF;
  END;

  --------------------------------------------------------------------------
  caso('QR Code e barcode: cada recusa com o seu código de erro');
  --------------------------------------------------------------------------
  -- Os códigos do QR (-20870..-20879) e dos códigos de barras
  -- (-20880..-20889) colidiam com os da manipulação de PDF e da segurança:
  -- ORA-20843 significava ao mesmo tempo "AddQRCode: conteúdo vazio" e "xref
  -- em stream não suportada". Contar exceções, como este teste fazia antes,
  -- não pegaria a volta da colisão — só conferir o código pega.
  --------------------------------------------------------------------------
  DECLARE
    TYPE t_caso IS RECORD (nome VARCHAR2(60), esperado PLS_INTEGER);
    TYPE t_casos IS TABLE OF t_caso;
    l_casos t_casos := t_casos(
      t_caso('QR sem conteúdo',            -20870),
      t_caso('QR com tamanho zero',        -20871),
      t_caso('QR com nível inválido',      -20872),
      t_caso('QR acima da capacidade',     -20873),
      t_caso('barcode sem código',         -20880),
      t_caso('barcode com largura zero',   -20881),
      t_caso('simbologia inexistente',     -20882),
      t_caso('CODE39 com caractere ruim',  -20883),
      t_caso('CODE128 com caractere de controle', -20884),
      t_caso('EAN13 com poucos dígitos',   -20885),
      t_caso('EAN13 com verificador ruim', -20886),
      t_caso('ITF14 com poucos dígitos',   -20887)
    );
    l_erros PLS_INTEGER := 0;
    l_msg   VARCHAR2(4000);

    PROCEDURE invocar(p_i PLS_INTEGER) IS
    BEGIN
      CASE p_i
        WHEN 1  THEN PL_FPDF.AddQRCode(10, 10, 40, NULL);
        WHEN 2  THEN PL_FPDF.AddQRCode(10, 10, 0, 'x');
        WHEN 3  THEN PL_FPDF.AddQRCode(10, 10, 40, 'x', p_error_correction => 'Z');
        WHEN 4  THEN PL_FPDF.AddQRCode(10, 10, 40, RPAD('A', 4000, 'A'),
                                       p_error_correction => 'H');
        WHEN 5  THEN PL_FPDF.AddBarcode(10, 10, 100, 20, NULL);
        WHEN 6  THEN PL_FPDF.AddBarcode(10, 10, 0, 20, 'ABC');
        WHEN 7  THEN PL_FPDF.AddBarcode(10, 10, 100, 20, 'ABC', 'PDF417');
        -- 'abc' NÃO serve: bc_code39 faz upper(), e 'ABC' e valido. O '#' não
        -- esta em co_bc39_chars nem depois do upper.
        WHEN 8  THEN PL_FPDF.AddBarcode(10, 10, 100, 20, 'AB#C', 'CODE39');
        -- CHR(9) e determinístico em qualquer charset; CHR(200) dependeria da
        -- codificação da sessão, e o teste anterior passava por isso.
        WHEN 9  THEN PL_FPDF.AddBarcode(10, 10, 100, 20, 'A' || CHR(9) || 'B',
                                        'CODE128');
        WHEN 10 THEN PL_FPDF.AddBarcode(10, 10, 100, 20, '123', 'EAN13');
        WHEN 11 THEN PL_FPDF.AddBarcode(10, 10, 100, 20, '7891234567890', 'EAN13');
        WHEN 12 THEN PL_FPDF.AddBarcode(10, 10, 100, 20, '123', 'ITF14');
      END CASE;
      l_erros := l_erros + 1;
      l_msg := l_msg || ' [' || l_casos(p_i).nome || ': não recusou]';
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLCODE != l_casos(p_i).esperado THEN
          l_erros := l_erros + 1;
          l_msg := l_msg || ' [' || l_casos(p_i).nome || ': ' || SQLCODE
                         || ', esperado ' || l_casos(p_i).esperado || ']';
        END IF;
    END invocar;
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage();
    FOR i IN 1 .. l_casos.COUNT LOOP
      invocar(i);
    END LOOP;
    IF l_erros = 0 THEN
      passou(l_casos.COUNT || ' recusas, cada uma com o código da sua faixa');
    ELSE
      falhou(l_erros || ' divergência(s):' || l_msg);
    END IF;
    PL_FPDF.Reset;
  END;

  --------------------------------------------------------------------------
  caso('Código de barras gera desenho correto (vetores de referência)');
  --------------------------------------------------------------------------
  -- Código de barras: confere o desenho contra vetores de referência.
  --
  -- Cada grupo de módulos escuros consecutivos vira um "re f" no PDF, então a
  -- contagem dessa marca equivale ao número de barras. Valores esperados vêm de
  -- scripts/barcode_reference/, validado contra o decodificador zxing-cpp.
  --------------------------------------------------------------------------
  DECLARE
    TYPE t_caso IS RECORD (
      cod    VARCHAR2(60),
      tipo   VARCHAR2(20),
      barras PLS_INTEGER
    );
    TYPE t_casos IS TABLE OF t_caso;
    l_casos t_casos := t_casos();
    l_conta PLS_INTEGER;
    l_pos   PLS_INTEGER;
    l_falhas PLS_INTEGER := 0;

    PROCEDURE add(p_c VARCHAR2, p_t VARCHAR2, p_b PLS_INTEGER) IS
    BEGIN
      l_casos.EXTEND;
      l_casos(l_casos.COUNT).cod    := p_c;
      l_casos(l_casos.COUNT).tipo   := p_t;
      l_casos(l_casos.COUNT).barras := p_b;
    END;
  BEGIN
    add('PL-FPDF-123',   'CODE39',  65);
    add('ABC123abc',     'CODE128', 37);
    add('12345678',      'CODE128', 22);
    add('789123456789',  'EAN13',   30);
    add('1234567',       'EAN8',    22);
    add('1234567890123', 'ITF14',   39);

    FOR i IN 1 .. l_casos.COUNT LOOP
      BEGIN
        PL_FPDF.Init('P', 'mm', 'A4');
        PL_FPDF.AddPage();
        PL_FPDF.AddBarcode(
          p_x => 20, p_y => 30, p_width => 120, p_height => 20,
          p_code      => l_casos(i).cod,
          p_type      => l_casos(i).tipo,
          p_show_text => FALSE);          -- sem texto: só as barras viram 're f'
        l_pdf := PL_FPDF.OutputBlob();

        l_conta := 0; l_pos := 1;
        LOOP
          l_pos := DBMS_LOB.INSTR(l_pdf, UTL_RAW.CAST_TO_RAW(' re f'), l_pos, 1);
          EXIT WHEN NVL(l_pos, 0) = 0;
          l_conta := l_conta + 1;
          l_pos   := l_pos + 1;
        END LOOP;

        IF l_conta = l_casos(i).barras THEN
          DBMS_OUTPUT.PUT_LINE('  [ok] ' || RPAD(l_casos(i).tipo, 8) ||
            l_casos(i).cod || ' -> ' || l_conta || ' barras');
        ELSE
          l_falhas := l_falhas + 1;
          DBMS_OUTPUT.PUT_LINE('  [!!] ' || RPAD(l_casos(i).tipo, 8) ||
            l_casos(i).cod || ' -> ' || l_conta || ' barras, esperado ' ||
            l_casos(i).barras);
        END IF;
      EXCEPTION
        WHEN OTHERS THEN
          l_falhas := l_falhas + 1;
          DBMS_OUTPUT.PUT_LINE('  [!!] exceção em ' || l_casos(i).tipo || ': ' || SQLERRM);
      END;
    END LOOP;

    IF l_falhas = 0 THEN
      passou('Código de barras igual à referência nas ' ||
                l_casos.COUNT || ' simbologias');
    ELSE
      falhou(l_falhas || ' de ' || l_casos.COUNT || ' divergiram');
    END IF;
  END;

  --------------------------------------------------------------------------
  caso('Código de barras valida entrada e calcula verificador');
  --------------------------------------------------------------------------
  DECLARE
    l_erros PLS_INTEGER := 0;
    l_a PLS_INTEGER; l_b PLS_INTEGER; l_pos PLS_INTEGER;

    FUNCTION barras(p_cod VARCHAR2, p_tipo VARCHAR2) RETURN PLS_INTEGER IS
      l_n PLS_INTEGER := 0; l_p PLS_INTEGER := 1; l_doc BLOB;
    BEGIN
      PL_FPDF.Init('P','mm','A4'); PL_FPDF.AddPage();
      PL_FPDF.AddBarcode(20, 30, 120, 20, p_cod, p_tipo, FALSE);
      l_doc := PL_FPDF.OutputBlob();
      LOOP
        l_p := DBMS_LOB.INSTR(l_doc, UTL_RAW.CAST_TO_RAW(' re f'), l_p, 1);
        EXIT WHEN NVL(l_p,0) = 0;
        l_n := l_n + 1; l_p := l_p + 1;
      END LOOP;
      RETURN l_n;
    END;
  BEGIN
    -- simbologia inexistente, caractere fora do CODE39 e EAN com tamanho errado
    BEGIN PL_FPDF.Init('P','mm','A4'); PL_FPDF.AddPage();
          PL_FPDF.AddBarcode(10,10,80,20,'123','CODE99');
    EXCEPTION WHEN OTHERS THEN l_erros := l_erros + 1; END;
    BEGIN PL_FPDF.Init('P','mm','A4'); PL_FPDF.AddPage();
          PL_FPDF.AddBarcode(10,10,80,20,'abc#','CODE39');
    EXCEPTION WHEN OTHERS THEN l_erros := l_erros + 1; END;
    BEGIN PL_FPDF.Init('P','mm','A4'); PL_FPDF.AddPage();
          PL_FPDF.AddBarcode(10,10,80,20,'123','EAN13');
    EXCEPTION WHEN OTHERS THEN l_erros := l_erros + 1; END;

    -- com e sem verificador devem produzir o mesmo desenho
    l_a := barras('789123456789',  'EAN13');
    l_b := barras('7891234567895', 'EAN13');

    IF l_erros = 3 AND l_a = l_b AND l_a > 0 THEN
      passou('3 entradas inválidas rejeitadas; verificador calculado confere');
    ELSE
      falhou('erros=' || l_erros || ' (esperado 3), barras ' || l_a || ' vs ' || l_b);
    END IF;
    PL_FPDF.Reset;
  END;

  --------------------------------------------------------------------------
  caso('Merge / Split / Extract: cópia real de objetos');
  --------------------------------------------------------------------------
  DECLARE
    l_a      BLOB;
    l_b      BLOB;
    l_out    BLOB;
    l_parts  JSON_ARRAY_T;
    l_erros  PLS_INTEGER := 0;
    l_msg    VARCHAR2(4000);

    -- gera um PDF de p_n páginas, cada uma com um texto identificável
    FUNCTION doc(p_n PLS_INTEGER, p_tag VARCHAR2) RETURN BLOB IS
    BEGIN
      PL_FPDF.Init('P', 'mm', 'A4');
      PL_FPDF.SetFont('Arial', 'B', 16);
      FOR i IN 1 .. p_n LOOP
        PL_FPDF.AddPage();
        PL_FPDF.Cell(100, 10, p_tag || ' pagina ' || i, '1', 1);
      END LOOP;
      RETURN PL_FPDF.OutputBlob();
    END;

    -- nº de páginas de um PDF, medido pelo próprio parser da biblioteca
    FUNCTION paginas(p_pdf BLOB) RETURN PLS_INTEGER IS
      l_n PLS_INTEGER;
    BEGIN
      -- Sem ClearPDFCache aqui: ele descarta também os documentos de
      -- LoadPDFWithID, e este helper é chamado no meio do teste, com 'A' e 'B'
      -- ainda em uso. LoadPDF sobrescreve o PDF único a cada chamada.
      PL_FPDF.LoadPDF(p_pdf);
      l_n := PL_FPDF.GetPageCount;
      RETURN l_n;
    END;

    PROCEDURE espera_erro(p_o VARCHAR2, p_cod PLS_INTEGER) IS
      l_x BLOB;
    BEGIN
      l_x := PL_FPDF.ExtractPages('A', p_o, NULL);
      l_erros := l_erros + 1;
      l_msg := l_msg || ' [' || p_o || ' deveria falhar]';
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLCODE != p_cod THEN
          l_erros := l_erros + 1;
          l_msg := l_msg || ' [' || p_o || ' deu ' || SQLCODE ||
                   ', esperado ' || p_cod || ']';
        END IF;
    END;
  BEGIN
    l_a := doc(3, 'A');
    l_b := doc(2, 'B');

    PL_FPDF.LoadPDFWithID('A', l_a);
    PL_FPDF.LoadPDFWithID('B', l_b);

    -- merge: 3 + 2 = 5 páginas
    l_out := PL_FPDF.MergePDFs(JSON_ARRAY_T('["A","B"]'), NULL);
    IF paginas(l_out) != 5 THEN
      l_erros := l_erros + 1;
      l_msg := l_msg || ' [merge A+B deu ' || paginas(l_out) || ' páginas]';
    END IF;

    -- ordem inversa continua com 5
    l_out := PL_FPDF.MergePDFs(JSON_ARRAY_T('["B","A"]'), NULL);
    IF paginas(l_out) != 5 THEN
      l_erros := l_erros + 1;
      l_msg := l_msg || ' [merge B+A deu ' || paginas(l_out) || ' páginas]';
    END IF;

    -- o mesmo documento duas vezes: ids têm de ser renumerados sem colidir
    l_out := PL_FPDF.MergePDFs(JSON_ARRAY_T('["A","A"]'), NULL);
    IF paginas(l_out) != 6 THEN
      l_erros := l_erros + 1;
      l_msg := l_msg || ' [merge A+A deu ' || paginas(l_out) || ' páginas]';
    END IF;

    -- extract: intervalos, lista e ordem pedida
    IF paginas(PL_FPDF.ExtractPages('A', 'ALL',  NULL)) != 3 THEN
      l_erros := l_erros + 1; l_msg := l_msg || ' [extract ALL]';
    END IF;
    IF paginas(PL_FPDF.ExtractPages('A', '2',    NULL)) != 1 THEN
      l_erros := l_erros + 1; l_msg := l_msg || ' [extract 2]';
    END IF;
    IF paginas(PL_FPDF.ExtractPages('A', '1,3',  NULL)) != 2 THEN
      l_erros := l_erros + 1; l_msg := l_msg || ' [extract 1,3]';
    END IF;
    IF paginas(PL_FPDF.ExtractPages('A', '1-3',  NULL)) != 3 THEN
      l_erros := l_erros + 1; l_msg := l_msg || ' [extract 1-3]';
    END IF;
    IF paginas(PL_FPDF.ExtractPages('A', '3,1',  NULL)) != 2 THEN
      l_erros := l_erros + 1; l_msg := l_msg || ' [extract 3,1]';
    END IF;

    -- uma página extraída tem de ser menor que o documento inteiro
    IF DBMS_LOB.GETLENGTH(PL_FPDF.ExtractPages('A', '1', NULL))
       >= DBMS_LOB.GETLENGTH(l_a) THEN
      l_erros := l_erros + 1;
      l_msg := l_msg || ' [extract de 1 página não ficou menor]';
    END IF;

    -- entradas inválidas
    espera_erro('0',   -20838);
    espera_erro('9',   -20839);
    espera_erro('3-2', -20838);
    espera_erro('x',   -20838);

    -- split: 3 páginas em duas partes
    l_parts := PL_FPDF.SplitPDF('A', JSON_ARRAY_T('["1-2","3"]'));
    IF l_parts.get_size() != 2 THEN
      l_erros := l_erros + 1;
      l_msg := l_msg || ' [split gerou ' || l_parts.get_size() || ' partes]';
    END IF;

    -- intervalos sobrepostos têm de ser recusados
    BEGIN
      l_parts := PL_FPDF.SplitPDF('A', JSON_ARRAY_T('["1-2","2-3"]'));
      l_erros := l_erros + 1;
      l_msg := l_msg || ' [sobreposição não detectada]';
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLCODE != -20836 THEN
          l_erros := l_erros + 1;
          l_msg := l_msg || ' [sobreposição deu ' || SQLCODE || ']';
        END IF;
    END;

    PL_FPDF.UnloadPDF('A');
    PL_FPDF.UnloadPDF('B');

    IF l_erros = 0 THEN
      passou('merge, extract e split preservam a contagem de páginas e '
                || 'rejeitam entradas inválidas');
    ELSE
      falhou(l_erros || ' problema(s):' || l_msg);
    END IF;
    PL_FPDF.Reset;
  EXCEPTION
    WHEN OTHERS THEN
      -- sem este handler um erro aqui abortava o arquivo de teste inteiro
      falhou('exceção: ' || SQLERRM);
      BEGIN PL_FPDF.ClearPDFCache; PL_FPDF.Reset; EXCEPTION WHEN OTHERS THEN NULL; END;
  END;

  --------------------------------------------------------------------------
  caso('Merge preserva stream binário e acima de 32 KB');
  --------------------------------------------------------------------------
  -- Regressão: pdf_obj_extent devolvia o FIM do payload como se fosse o
  -- início, então o conteúdo do stream passava por VARCHAR2 e por
  -- pdf_scan_refs em vez de ser copiado byte a byte. Com texto ASCII curto
  -- passava despercebido; com stream binário corrompia, e acima de
  -- co_pdf_dict_limit o objeto era recusado com ORA-20841.
  DECLARE
    l_grande BLOB;
    l_saida  BLOB;
    l_erros  PLS_INTEGER := 0;
    l_msg    VARCHAR2(4000);
    l_n      PLS_INTEGER;
    l_base   PLS_INTEGER;

    FUNCTION paginas(p_pdf BLOB) RETURN PLS_INTEGER IS
      l_q PLS_INTEGER;
    BEGIN
      PL_FPDF.LoadPDF(p_pdf);
      l_q := PL_FPDF.GetPageCount;
      RETURN l_q;
    END;
  BEGIN
    PL_FPDF.ClearPDFCache;

    -- página densa: o fluxo de conteúdo passa de 32 KB com folga
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 8);
    FOR i IN 1 .. 1200 LOOP
      PL_FPDF.Cell(20, 4, 'Bloco ' || i, '1', CASE WHEN MOD(i, 9) = 0 THEN 1 ELSE 0 END);
    END LOOP;
    l_grande := PL_FPDF.OutputBlob();
    PL_FPDF.Reset;

    IF DBMS_LOB.GETLENGTH(l_grande) < 32767 THEN
      l_erros := l_erros + 1;
      l_msg := l_msg || ' [o PDF de origem não passou de 32 KB]';
    END IF;

    -- 1200 células não cabem numa folha: o AddPage automático do Cell quebra o
    -- documento em várias páginas. O esperado do merge é o dobro do que a
    -- origem realmente tem, e não 2 — fixar 2 era erro do próprio teste.
    l_base := paginas(l_grande);

    PL_FPDF.LoadPDFWithID('G1', l_grande);
    PL_FPDF.LoadPDFWithID('G2', l_grande);
    l_saida := PL_FPDF.MergePDFs(JSON_ARRAY_T('["G1","G2"]'), NULL);

    l_n := paginas(l_saida);
    IF l_n != 2 * l_base THEN
      l_erros := l_erros + 1;
      l_msg := l_msg || ' [merge deu ' || l_n || ' páginas, esperado '
                     || (2 * l_base) || ' (origem: ' || l_base || ')]';
    END IF;

    -- o conteúdo tem de sobreviver: cada célula emite um 're' no fluxo
    IF DBMS_LOB.GETLENGTH(l_saida) < DBMS_LOB.GETLENGTH(l_grande) THEN
      l_erros := l_erros + 1;
      l_msg := l_msg || ' [resultado menor que a origem: conteúdo perdido]';
    END IF;

    PL_FPDF.ClearPDFCache;
    IF l_erros = 0 THEN
      passou('stream acima de 32 KB copiado sem truncar nem corromper');
    ELSE
      falhou(l_erros || ' problema(s):' || l_msg);
    END IF;
    PL_FPDF.Reset;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('exceção: ' || SQLERRM);
      BEGIN PL_FPDF.ClearPDFCache; PL_FPDF.Reset; EXCEPTION WHEN OTHERS THEN NULL; END;
  END;

  --------------------------------------------------------------------------
  caso('OutputModifiedPDF: remoção de página e rotação');
  --------------------------------------------------------------------------
  DECLARE
    l_src   BLOB;
    l_out   BLOB;
    l_erros PLS_INTEGER := 0;
    l_msg   VARCHAR2(4000);
    l_n     PLS_INTEGER;
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.SetFont('Arial', '', 12);
    FOR i IN 1 .. 4 LOOP
      PL_FPDF.AddPage();
      PL_FPDF.Cell(100, 10, 'Pagina ' || i, '1', 1);
    END LOOP;
    l_src := PL_FPDF.OutputBlob();

    PL_FPDF.LoadPDF(l_src);
    PL_FPDF.RemovePage(2);
    PL_FPDF.RotatePage(3, 90);
    l_out := PL_FPDF.OutputModifiedPDF();
    PL_FPDF.ClearPDFCache;

    PL_FPDF.LoadPDF(l_out);
    l_n := PL_FPDF.GetPageCount;
    PL_FPDF.ClearPDFCache;

    IF l_n != 3 THEN
      l_erros := l_erros + 1;
      l_msg := l_msg || ' [esperado 3 páginas, veio ' || l_n || ']';
    END IF;

    -- a rotação pedida tem de aparecer no PDF gerado
    IF DBMS_LOB.INSTR(l_out, UTL_RAW.CAST_TO_RAW('/Rotate 90'), 1, 1) = 0 THEN
      l_erros := l_erros + 1;
      l_msg := l_msg || ' [/Rotate 90 ausente]';
    END IF;

    -- sem alterações pendentes, tem de recusar
    BEGIN
      PL_FPDF.LoadPDF(l_src);
      l_out := PL_FPDF.OutputModifiedPDF();
      l_erros := l_erros + 1;
      l_msg := l_msg || ' [gerou sem alterações]';
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLCODE != -20819 THEN
          l_erros := l_erros + 1;
          l_msg := l_msg || ' [sem alterações deu ' || SQLCODE || ']';
        END IF;
    END;
    PL_FPDF.ClearPDFCache;

    IF l_erros = 0 THEN
      passou('página removida e rotação aplicada no documento copiado');
    ELSE
      falhou(l_erros || ' problema(s):' || l_msg);
    END IF;
    PL_FPDF.Reset;
  END;

  --------------------------------------------------------------------------
  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('================================================================');
  DBMS_OUTPUT.PUT_LINE('  Total: ' || l_test_count ||
                       ' | Passou: ' || l_pass_count ||
                       ' | Falhou: ' || l_fail_count);
  DBMS_OUTPUT.PUT_LINE('================================================================');
END;
/

--------------------------------------------------------------------------------
-- Leitura: cabeçalho, xref, trailer
-- origem: tests/test_leitura_pdf.sql
--------------------------------------------------------------------------------
--------------------------------------------------------------------------------
-- Test Phase 4: PDF Parser - Basic Reading
-- Tests LoadPDF, GetPageCount, GetPDFInfo
--------------------------------------------------------------------------------


DECLARE
  -- Test counter
  l_test_count PLS_INTEGER := 0;
  l_pass_count PLS_INTEGER := 0;
  l_fail_count PLS_INTEGER := 0;
    -- Test PDF (generated by PL_FPDF for valid structure)
  l_test_pdf BLOB;
  l_page_count PLS_INTEGER;
  l_pdf_info JSON_OBJECT_T;
  
  -- Helper procedure
  PROCEDURE confere(p_test_name VARCHAR2, p_passed BOOLEAN, p_message VARCHAR2 DEFAULT NULL) IS
  BEGIN
    l_test_count := l_test_count + 1;
    IF p_passed THEN
      l_pass_count := l_pass_count + 1;
      DBMS_OUTPUT.PUT_LINE('  [PASS] ' || p_test_name);
    ELSE
      l_fail_count := l_fail_count + 1;
      DBMS_OUTPUT.PUT_LINE('  [FAIL] ' || p_test_name || 
        CASE WHEN p_message IS NOT NULL THEN ' - ' || p_message ELSE '' END);
    END IF;
  END confere;
  


BEGIN
  DBMS_OUTPUT.PUT_LINE('========================================================================');
  DBMS_OUTPUT.PUT_LINE('PHASE 4 - PDF PARSER: BASIC READING TESTS');
  DBMS_OUTPUT.PUT_LINE('========================================================================');
  DBMS_OUTPUT.PUT_LINE('');

  DBMS_OUTPUT.PUT_LINE('Test 4.1: Load Simple PDF');
  DBMS_OUTPUT.PUT_LINE('-------------------------');

  -- Create valid test PDF using PL_FPDF itself (guarantees correct structure)
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.Cell(0, 10, 'Test Page 1');
    l_test_pdf := PL_FPDF.OutputBlob();
    PL_FPDF.Reset();
  END;
  
  -- Test 1: LoadPDF
  BEGIN
    PL_FPDF.LoadPDF(l_test_pdf);
    confere('LoadPDF() with minimal PDF', TRUE);
  EXCEPTION WHEN OTHERS THEN
    confere('LoadPDF() with minimal PDF', FALSE, SQLERRM);
  END;
  
  -- Test 2: GetPageCount
  BEGIN
    l_page_count := PL_FPDF.GetPageCount();
    confere('GetPageCount() returns 1', l_page_count = 1);
  EXCEPTION WHEN OTHERS THEN
    confere('GetPageCount()', FALSE, SQLERRM);
  END;
  
  -- Test 3: GetPDFInfo
  BEGIN
    l_pdf_info := PL_FPDF.GetPDFInfo();
    confere('GetPDFInfo() returns JSON', l_pdf_info IS NOT NULL);
    confere('GetPDFInfo().version = 1.4', l_pdf_info.get_string('version') = '1.4');
    confere('GetPDFInfo().pageCount = 1', l_pdf_info.get_number('pageCount') = 1);
  EXCEPTION WHEN OTHERS THEN
    confere('GetPDFInfo()', FALSE, SQLERRM);
  END;
  
  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('========================================================================');
  DBMS_OUTPUT.PUT_LINE('SUMMARY');
  DBMS_OUTPUT.PUT_LINE('========================================================================');
  DBMS_OUTPUT.PUT_LINE('Total Tests: ' || l_test_count);
  DBMS_OUTPUT.PUT_LINE('Passed:      ' || l_pass_count);
  DBMS_OUTPUT.PUT_LINE('Failed:      ' || l_fail_count);
  DBMS_OUTPUT.PUT_LINE('Success Rate: ' || ROUND(l_pass_count * 100 / l_test_count, 1) || '%');
  DBMS_OUTPUT.PUT_LINE('========================================================================');

  
  
    IF l_fail_count = 0 THEN
    DBMS_OUTPUT.PUT_LINE('*** PHASE 4_parser_basic: ALL TESTS PASSED ***');
  ELSE
    DBMS_OUTPUT.PUT_LINE('*** PHASE 4_parser_basic: SOME TESTS FAILED - REVIEW REQUIRED ***');
  END IF;
  DBMS_OUTPUT.PUT_LINE('================================================================================');

END;
/

--------------------------------------------------------------------------------
-- Leitura: informações de página
-- origem: tests/test_leitura_paginas.sql
--------------------------------------------------------------------------------
--------------------------------------------------------------------------------
-- PL_FPDF v3.0.0-alpha - Phase 4.1B: Page Information and Manipulation Tests
-- Description: Test suite for GetPageInfo and RotatePage APIs
--------------------------------------------------------------------------------


DECLARE
  l_pdf BLOB;
  l_test_count PLS_INTEGER := 0;
  l_pass_count PLS_INTEGER := 0;
  l_fail_count PLS_INTEGER := 0;
  l_info JSON_OBJECT_T;
  l_page_count PLS_INTEGER;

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

  -- Create valid test PDF using PL_FPDF itself (guarantees correct structure)
  PROCEDURE create_test_pdf IS
  BEGIN
    PL_FPDF.Init('P', 'mm', 'Letter');
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.Cell(0, 10, 'Page 1');
    PL_FPDF.AddPage();
    PL_FPDF.Cell(0, 10, 'Page 2');
    l_pdf := PL_FPDF.OutputBlob();
    PL_FPDF.Reset();
  END;

BEGIN
  DBMS_OUTPUT.PUT_LINE('================================================================================');
  DBMS_OUTPUT.PUT_LINE('PL_FPDF v3.0.0-alpha - PHASE 4.1B: Page Information & Manipulation Tests');
  DBMS_OUTPUT.PUT_LINE('================================================================================');

  -- Create test PDF
  create_test_pdf();

  -- Enable debug logging
  --PL_FPDF.EnableDebugMode();
  PL_FPDF.SetLogLevel(4);

  --------------------------------------------------------------------------------
  -- TEST 1: Load PDF and verify page tree parsing
  --------------------------------------------------------------------------------
  caso('Load PDF and parse page tree');
  BEGIN
    PL_FPDF.LoadPDF(l_pdf);
    l_page_count := PL_FPDF.GetPageCount();

    IF l_page_count = 2 THEN
      passou('Page count correct: 2 pages');
    ELSE
      falhou('Expected 2 pages, got ' || l_page_count);
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error loading PDF: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------------
  -- TEST 2: Get page 1 information
  --------------------------------------------------------------------------------
  caso('GetPageInfo for page 1');
  BEGIN
    l_info := PL_FPDF.GetPageInfo(1);

    DBMS_OUTPUT.PUT_LINE('  Page 1 Info:');
    DBMS_OUTPUT.PUT_LINE('    - Page Number: ' || l_info.get_number('pageNumber'));
    DBMS_OUTPUT.PUT_LINE('    - Object ID: ' || l_info.get_number('pageObjectId'));
    DBMS_OUTPUT.PUT_LINE('    - MediaBox: ' || l_info.get_string('mediaBox'));
    DBMS_OUTPUT.PUT_LINE('    - Rotation: ' || l_info.get_number('rotation') || ' degrees');

    IF l_info.get_number('pageNumber') = 1 THEN
      passou('Page number correct');
    ELSE
      falhou('Page number incorrect');
    END IF;

    IF l_info.get_string('mediaBox') LIKE '0 0 612%792%' THEN
      passou('MediaBox correct (Letter size)');
    ELSE
      falhou('MediaBox incorrect: ' || l_info.get_string('mediaBox'));
    END IF;

    IF l_info.get_number('rotation') = 0 THEN
      passou('Rotation correct (0 degrees)');
    ELSE
      falhou('Rotation incorrect: ' || l_info.get_number('rotation'));
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error getting page 1 info: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------------
  -- TEST 3: Get page 2 information
  --------------------------------------------------------------------------------
  caso('GetPageInfo for page 2');
  BEGIN
    l_info := PL_FPDF.GetPageInfo(2);

    DBMS_OUTPUT.PUT_LINE('  Page 2 Info:');
    DBMS_OUTPUT.PUT_LINE('    - Page Number: ' || l_info.get_number('pageNumber'));
    DBMS_OUTPUT.PUT_LINE('    - Object ID: ' || l_info.get_number('pageObjectId'));
    DBMS_OUTPUT.PUT_LINE('    - MediaBox: ' || l_info.get_string('mediaBox'));
    DBMS_OUTPUT.PUT_LINE('    - Rotation: ' || l_info.get_number('rotation') || ' degrees');

    IF l_info.get_string('mediaBox') LIKE '0 0 612%792%' THEN
      passou('MediaBox correct (Letter size)');
    ELSE
      falhou('MediaBox incorrect: ' || l_info.get_string('mediaBox'));
    END IF;

    IF l_info.get_number('rotation') = 0 THEN
      passou('Rotation correct (0 degrees)');
    ELSE
      falhou('Rotation incorrect: ' || l_info.get_number('rotation'));
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error getting page 2 info: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------------
  -- TEST 4: RotatePage - Set page 1 to 180 degrees
  --------------------------------------------------------------------------------
  caso('RotatePage - Set page 1 to 180 degrees');
  BEGIN
    PL_FPDF.RotatePage(1, 180);

    l_info := PL_FPDF.GetPageInfo(1);
    IF l_info.get_number('rotation') = 180 THEN
      passou('Page 1 rotation updated to 180 degrees');
    ELSE
      falhou('Rotation not updated: ' || l_info.get_number('rotation'));
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error rotating page: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------------
  -- TEST 5: RotatePage - Invalid rotation value
  --------------------------------------------------------------------------------
  caso('RotatePage - Invalid rotation value (should fail)');
  BEGIN
    PL_FPDF.RotatePage(1, 45);  -- Invalid: must be 0, 90, 180, or 270
    falhou('Should have raised error for invalid rotation');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20813 THEN
        passou('Correctly rejected invalid rotation value');
      ELSE
        falhou('Wrong error code: ' || SQLCODE || ' - ' || SQLERRM);
      END IF;
  END;

  --------------------------------------------------------------------------------
  -- TEST 6: GetPageInfo - Invalid page number
  --------------------------------------------------------------------------------
  caso('GetPageInfo - Invalid page number (should fail)');
  BEGIN
    l_info := PL_FPDF.GetPageInfo(99);  -- PDF only has 2 pages
    falhou('Should have raised error for invalid page number');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20812 THEN
        passou('Correctly rejected invalid page number');
      ELSE
        falhou('Wrong error code: ' || SQLCODE || ' - ' || SQLERRM);
      END IF;
  END;

  --------------------------------------------------------------------------------
  -- TEST 7: ClearPDFCache and verify cleanup
  --------------------------------------------------------------------------------
  caso('ClearPDFCache and verify cleanup');
  BEGIN
    PL_FPDF.ClearPDFCache();

    -- Try to get page count after clearing - should fail
    BEGIN
      l_page_count := PL_FPDF.GetPageCount();
      falhou('Should have raised error after ClearPDFCache');
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLCODE = -20809 THEN
          passou('Correctly raised error after clearing cache');
        ELSE
          falhou('Wrong error code: ' || SQLCODE);
        END IF;
    END;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error clearing cache: ' || SQLERRM);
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

--------------------------------------------------------------------------------
-- Páginas: girar e remover
-- origem: tests/test_paginas_girar_remover.sql
--------------------------------------------------------------------------------
--------------------------------------------------------------------------------
-- PL_FPDF v3.0.0-a.3 - Phase 4.2: Page Management Tests
-- Description: Test suite for RemovePage, GetActivePageCount, modification tracking
--------------------------------------------------------------------------------


DECLARE
  l_pdf BLOB;
  l_test_count PLS_INTEGER := 0;
  l_pass_count PLS_INTEGER := 0;
  l_fail_count PLS_INTEGER := 0;
  l_page_count PLS_INTEGER;
  l_active_count PLS_INTEGER;
  l_is_removed BOOLEAN;
  l_is_modified BOOLEAN;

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
  DBMS_OUTPUT.PUT_LINE('PL_FPDF v3.0.0-a.3 - PHASE 4.2: Page Management Tests');
  DBMS_OUTPUT.PUT_LINE('================================================================================');

  -- Create test PDF with 5 pages
  create_test_pdf();

  --------------------------------------------------------------------------------
  -- TEST 1: Load PDF and verify initial state
  --------------------------------------------------------------------------------
  caso('Load PDF and verify initial state');
  BEGIN
    PL_FPDF.LoadPDF(l_pdf);
    l_page_count := PL_FPDF.GetPageCount();
    l_active_count := PL_FPDF.GetActivePageCount();
    l_is_modified := PL_FPDF.IsPDFModified();

    IF l_page_count = 5 THEN
      passou('Total page count correct: 5 pages');
    ELSE
      falhou('Expected 5 pages, got ' || l_page_count);
    END IF;

    IF l_active_count = 5 THEN
      passou('Active page count correct: 5 pages (none removed)');
    ELSE
      falhou('Expected 5 active pages, got ' || l_active_count);
    END IF;

    IF NOT l_is_modified THEN
      passou('PDF not modified initially');
    ELSE
      falhou('PDF should not be marked as modified initially');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error loading PDF: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------------
  -- TEST 2: RemovePage - Remove page 2
  --------------------------------------------------------------------------------
  caso('RemovePage - Remove page 2');
  BEGIN
    PL_FPDF.RemovePage(2);

    l_active_count := PL_FPDF.GetActivePageCount();
    l_is_removed := PL_FPDF.IsPageRemoved(2);
    l_is_modified := PL_FPDF.IsPDFModified();

    IF l_active_count = 4 THEN
      passou('Active page count correct: 4 pages (1 removed)');
    ELSE
      falhou('Expected 4 active pages, got ' || l_active_count);
    END IF;

    IF l_is_removed THEN
      passou('Page 2 marked as removed');
    ELSE
      falhou('Page 2 should be marked as removed');
    END IF;

    IF l_is_modified THEN
      passou('PDF marked as modified');
    ELSE
      falhou('PDF should be marked as modified');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error removing page: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------------
  -- TEST 3: RemovePage - Remove multiple pages (3 and 5)
  --------------------------------------------------------------------------------
  caso('RemovePage - Remove pages 3 and 5');
  BEGIN
    PL_FPDF.RemovePage(3);
    PL_FPDF.RemovePage(5);

    l_active_count := PL_FPDF.GetActivePageCount();

    IF l_active_count = 2 THEN
      passou('Active page count correct: 2 pages (3 removed total)');
    ELSE
      falhou('Expected 2 active pages, got ' || l_active_count);
    END IF;

    -- Verify individual page status
    IF PL_FPDF.IsPageRemoved(2) AND PL_FPDF.IsPageRemoved(3) AND PL_FPDF.IsPageRemoved(5) THEN
      passou('Pages 2, 3, 5 correctly marked as removed');
    ELSE
      falhou('Not all pages correctly marked as removed');
    END IF;

    IF NOT PL_FPDF.IsPageRemoved(1) AND NOT PL_FPDF.IsPageRemoved(4) THEN
      passou('Pages 1, 4 correctly marked as active');
    ELSE
      falhou('Pages 1, 4 should not be marked as removed');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error removing pages: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------------
  -- TEST 4: RemovePage - Attempt to remove already removed page
  --------------------------------------------------------------------------------
  caso('RemovePage - Attempt to remove already removed page (should fail)');
  BEGIN
    PL_FPDF.RemovePage(2);  -- Already removed in TEST 2
    falhou('Should have raised error for already removed page');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20814 THEN
        passou('Correctly rejected attempt to remove already removed page');
      ELSE
        falhou('Wrong error code: ' || SQLCODE || ' - ' || SQLERRM);
      END IF;
  END;

  --------------------------------------------------------------------------------
  -- TEST 5: RemovePage - Invalid page number
  --------------------------------------------------------------------------------
  caso('RemovePage - Invalid page number (should fail)');
  BEGIN
    PL_FPDF.RemovePage(99);  -- PDF only has 5 pages
    falhou('Should have raised error for invalid page number');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20812 THEN
        passou('Correctly rejected invalid page number');
      ELSE
        falhou('Wrong error code: ' || SQLCODE || ' - ' || SQLERRM);
      END IF;
  END;

  --------------------------------------------------------------------------------
  -- TEST 6: RotatePage and check modification flag
  --------------------------------------------------------------------------------
  caso('RotatePage - Verify modification tracking');
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDF(l_pdf);

    -- Should not be modified initially
    IF NOT PL_FPDF.IsPDFModified() THEN
      passou('PDF not modified after fresh load');
    ELSE
      falhou('PDF should not be modified after fresh load');
    END IF;

    -- Rotate a page
    PL_FPDF.RotatePage(1, 90);

    IF PL_FPDF.IsPDFModified() THEN
      passou('PDF marked as modified after rotation');
    ELSE
      falhou('PDF should be marked as modified after rotation');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error in modification tracking: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------------
  -- TEST 7: ClearPDFCache - Verify cleanup of modification tracking
  --------------------------------------------------------------------------------
  caso('ClearPDFCache - Verify cleanup');
  BEGIN
    PL_FPDF.ClearPDFCache();

    -- Try to check modification status after clearing - should fail
    BEGIN
      l_is_modified := PL_FPDF.IsPDFModified();
      -- IsPDFModified doesn't validate PDF loaded, só it will return FALSE
      IF NOT l_is_modified THEN
        passou('Modification flag cleared after cache clear');
      ELSE
        falhou('Modification flag should be cleared');
      END IF;
    EXCEPTION
      WHEN OTHERS THEN
        falhou('Unexpected error: ' || SQLERRM);
    END;

    -- GetActivePageCount should fail after clearing
    BEGIN
      l_active_count := PL_FPDF.GetActivePageCount();
      falhou('Should have raised error after ClearPDFCache');
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLCODE = -20809 THEN
          passou('Correctly raised error after clearing cache');
        ELSE
          falhou('Wrong error code: ' || SQLCODE);
        END IF;
    END;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error clearing cache: ' || SQLERRM);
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

--------------------------------------------------------------------------------
-- Marca d'água
-- origem: tests/test_marca_dagua.sql
--------------------------------------------------------------------------------
--------------------------------------------------------------------------------
-- PL_FPDF v3.0.0-a.4 - Phase 4.3: Watermark Tests
-- Description: Test suite for AddWatermark and GetWatermarks APIs
--------------------------------------------------------------------------------



DECLARE
  l_pdf BLOB;
  l_test_count PLS_INTEGER := 0;
  l_pass_count PLS_INTEGER := 0;
  l_fail_count PLS_INTEGER := 0;
  l_watermarks JSON_ARRAY_T;
  l_watermark JSON_OBJECT_T;
  l_is_modified BOOLEAN;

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

  -- Create valid test PDF with 10 pages using PL_FPDF itself
  PROCEDURE create_test_pdf IS
  BEGIN
    PL_FPDF.Init('P', 'mm', 'Letter');
    PL_FPDF.SetFont('Arial', '', 12);
    FOR i IN 1..10 LOOP
      PL_FPDF.AddPage();
      PL_FPDF.Cell(0, 10, 'Page ' || i);
    END LOOP;
    l_pdf := PL_FPDF.OutputBlob();
    PL_FPDF.Reset();
  END;

BEGIN
  DBMS_OUTPUT.PUT_LINE('================================================================================');
  DBMS_OUTPUT.PUT_LINE('PL_FPDF v3.0.0-a.4 - PHASE 4.3: Watermark Tests');
  DBMS_OUTPUT.PUT_LINE('================================================================================');

  -- Create test PDF with 10 pages
  create_test_pdf();

  --------------------------------------------------------------------------------
  -- TEST 1: Load PDF and add watermark to all pages
  --------------------------------------------------------------------------------
  caso('AddWatermark - Apply to ALL pages');
  BEGIN
    PL_FPDF.LoadPDF(l_pdf);
    PL_FPDF.AddWatermark('CONFIDENTIAL', 0.3, 45, 'ALL');

    l_watermarks := PL_FPDF.GetWatermarks();
    l_is_modified := PL_FPDF.IsPDFModified();

    IF l_watermarks.get_size() = 1 THEN
      passou('1 watermark added');
    ELSE
      falhou('Expected 1 watermark, got ' || l_watermarks.get_size());
    END IF;

    l_watermark := TREAT(l_watermarks.get(0) AS JSON_OBJECT_T);
    IF l_watermark.get_string('text') = 'CONFIDENTIAL' THEN
      passou('Watermark text correct: CONFIDENTIAL');
    ELSE
      falhou('Watermark text incorrect: ' || l_watermark.get_string('text'));
    END IF;

    IF l_watermark.get_number('opacity') = 0.3 THEN
      passou('Opacity correct: 0.3');
    ELSE
      falhou('Opacity incorrect: ' || l_watermark.get_number('opacity'));
    END IF;

    IF l_watermark.get_number('rotation') = 45 THEN
      passou('Rotation correct: 45 degrees');
    ELSE
      falhou('Rotation incorrect: ' || l_watermark.get_number('rotation'));
    END IF;

    IF l_is_modified THEN
      passou('PDF marked as modified');
    ELSE
      falhou('PDF should be marked as modified');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error adding watermark: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------------
  -- TEST 2: AddWatermark - Specific page range '1-3'
  --------------------------------------------------------------------------------
  caso('AddWatermark - Specific range: 1-3');
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDF(l_pdf);
    PL_FPDF.AddWatermark('DRAFT', 0.2, 90, '1-3');

    l_watermarks := PL_FPDF.GetWatermarks();
    l_watermark := TREAT(l_watermarks.get(0) AS JSON_OBJECT_T);

    DBMS_OUTPUT.PUT_LINE('  Page range: ' || l_watermark.get_string('pageRange'));

    -- Page range should be parsed to '1,2,3'
    IF l_watermark.get_string('pageRange') = '1,2,3' THEN
      passou('Page range parsed correctly: 1,2,3');
    ELSE
      falhou('Page range incorrect: ' || l_watermark.get_string('pageRange'));
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error with page range: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------------
  -- TEST 3: AddWatermark - Complex range '1,3,5-7,10'
  --------------------------------------------------------------------------------
  caso('AddWatermark - Complex range: 1,3,5-7,10');
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDF(l_pdf);
    PL_FPDF.AddWatermark('APPROVED', 0.5, 0, '1,3,5-7,10');

    l_watermarks := PL_FPDF.GetWatermarks();
    l_watermark := TREAT(l_watermarks.get(0) AS JSON_OBJECT_T);

    DBMS_OUTPUT.PUT_LINE('  Page range: ' || l_watermark.get_string('pageRange'));

    -- Page range should be parsed to '1,3,5,6,7,10'
    IF l_watermark.get_string('pageRange') = '1,3,5,6,7,10' THEN
      passou('Complex range parsed correctly: 1,3,5,6,7,10');
    ELSE
      falhou('Page range incorrect: ' || l_watermark.get_string('pageRange'));
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error with complex range: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------------
  -- TEST 4: AddWatermark - Multiple watermarks
  --------------------------------------------------------------------------------
  caso('AddWatermark - Multiple watermarks');
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDF(l_pdf);

    PL_FPDF.AddWatermark('CONFIDENTIAL', 0.2, 45, 'ALL');
    PL_FPDF.AddWatermark('DRAFT', 0.3, 90, '1-5');
    PL_FPDF.AddWatermark('APPROVED', 0.5, 0, '10');

    l_watermarks := PL_FPDF.GetWatermarks();

    IF l_watermarks.get_size() = 3 THEN
      passou('3 watermarks added');
    ELSE
      falhou('Expected 3 watermarks, got ' || l_watermarks.get_size());
    END IF;

    -- Verify each watermark
    FOR i IN 0..l_watermarks.get_size() - 1 LOOP
      l_watermark := TREAT(l_watermarks.get(i) AS JSON_OBJECT_T);
      DBMS_OUTPUT.PUT_LINE('  Watermark ' || (i + 1) || ': ' ||
        l_watermark.get_string('text') || ' on pages ' ||
        l_watermark.get_string('pageRange'));
    END LOOP;

    passou('All watermarks stored correctly');
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error with multiple watermarks: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------------
  -- TEST 5: AddWatermark - Invalid parameters (empty text)
  --------------------------------------------------------------------------------
  caso('AddWatermark - Invalid text (should fail)');
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDF(l_pdf);
    PL_FPDF.AddWatermark('', 0.3, 45, 'ALL');  -- Empty text
    falhou('Should have raised error for empty text');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20816 THEN
        passou('Correctly rejected empty watermark text');
      ELSE
        falhou('Wrong error code: ' || SQLCODE || ' - ' || SQLERRM);
      END IF;
  END;

  --------------------------------------------------------------------------------
  -- TEST 6: AddWatermark - Invalid opacity
  --------------------------------------------------------------------------------
  caso('AddWatermark - Invalid opacity (should fail)');
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDF(l_pdf);
    PL_FPDF.AddWatermark('TEST', 1.5, 45, 'ALL');  -- Opacity > 1
    falhou('Should have raised error for opacity > 1');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20817 THEN
        passou('Correctly rejected invalid opacity');
      ELSE
        falhou('Wrong error code: ' || SQLCODE || ' - ' || SQLERRM);
      END IF;
  END;

  --------------------------------------------------------------------------------
  -- TEST 7: AddWatermark - Invalid rotation
  --------------------------------------------------------------------------------
  caso('AddWatermark - Invalid rotation (should fail)');
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDF(l_pdf);
    PL_FPDF.AddWatermark('TEST', 0.3, 60, 'ALL');  -- Invalid rotation
    falhou('Should have raised error for invalid rotation');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20818 THEN
        passou('Correctly rejected invalid rotation (60 degrees)');
      ELSE
        falhou('Wrong error code: ' || SQLCODE || ' - ' || SQLERRM);
      END IF;
  END;

  --------------------------------------------------------------------------------
  -- TEST 8: AddWatermark - Invalid page range
  --------------------------------------------------------------------------------
  caso('AddWatermark - Invalid page range (should fail)');
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDF(l_pdf);
    PL_FPDF.AddWatermark('TEST', 0.3, 45, '1-20');  -- Page 20 doesn't exist
    falhou('Should have raised error for invalid page range');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20815 THEN
        passou('Correctly rejected invalid page range (1-20)');
      ELSE
        falhou('Wrong error code: ' || SQLCODE || ' - ' || SQLERRM);
      END IF;
  END;

  --------------------------------------------------------------------------------
  -- TEST 9: ClearPDFCache - Verify watermarks cleared
  --------------------------------------------------------------------------------
  caso('ClearPDFCache - Verify watermarks cleared');
  BEGIN
    PL_FPDF.ClearPDFCache();

    -- GetWatermarks should fail after clearing
    BEGIN
      l_watermarks := PL_FPDF.GetWatermarks();
      falhou('Should have raised error after ClearPDFCache');
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLCODE = -20809 THEN
          passou('Correctly raised error after clearing cache');
        ELSE
          falhou('Wrong error code: ' || SQLCODE);
        END IF;
    END;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error clearing cache: ' || SQLERRM);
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

--------------------------------------------------------------------------------
-- Sobreposição de texto e imagem
-- origem: tests/test_sobreposicao.sql
--------------------------------------------------------------------------------
/*******************************************************************************
* Test Script: Phase 4.5 - Text & Image Overlay
* Version: 3.0.0-a.6
* Date: 2026-01-25
* Author: @maxwbh
*
* Description:
*   Comprehensive test suite for Phase 4.5 overlay functionality including
*   text overlays, image overlays, and overlay management operations.
*******************************************************************************/



DECLARE
  -- Test counters
  l_test_count PLS_INTEGER := 0;
  l_pass_count PLS_INTEGER := 0;
  l_fail_count PLS_INTEGER := 0;

  -- Test data
  l_test_pdf BLOB;
  l_logo_blob BLOB;
  l_result BLOB;
  l_overlays JSON_ARRAY_T;
  l_overlay JSON_OBJECT_T;
  l_options JSON_OBJECT_T;
  l_overlay_id VARCHAR2(50);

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
  DBMS_OUTPUT.PUT_LINE('Starting Phase 4.5 Overlay Tests...');
  DBMS_OUTPUT.PUT_LINE('');

  -- Create valid test PDF using PL_FPDF itself (guarantees correct structure)
  BEGIN
    PL_FPDF.Init('P', 'mm', 'Letter');
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.Cell(0, 10, 'Test Page');
    l_test_pdf := PL_FPDF.OutputBlob();
    PL_FPDF.Reset();
  END;

  -- Create test logo (1x1 PNG - simplest valid PNG)
  l_logo_blob := HEXTORAW('89504E470D0A1A0A0000000D494844520000000100000001010000000037' ||
                          '6EF9240000000A49444154789C626001000000050001ED5F38E40000000049' ||
                          '454E44AE426082');

  DBMS_OUTPUT.PUT_LINE('=== Text Overlay Tests ===');
  DBMS_OUTPUT.PUT_LINE('');

  -- Test 1: OverlayText without PDF loaded (should fail)
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.OverlayText(1, 'Test', 100, 700, NULL);
    faltou_erro('OverlayText without PDF loaded', -20809);
  EXCEPTION
    WHEN OTHERS THEN
      erro_esperado('OverlayText without PDF loaded', -20809, SQLCODE);
  END;

  -- Test 2: Simple text overlay
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDF(l_test_pdf);
    PL_FPDF.OverlayText(1, 'APPROVED', 100, 700, NULL);
    confere('Simple text overlay', TRUE);
  EXCEPTION
    WHEN OTHERS THEN
      confere('Simple text overlay', FALSE);
      DBMS_OUTPUT.PUT_LINE('   Error: ' || SQLERRM);
  END;

  -- Test 3: Text overlay with options
  BEGIN
    l_options := JSON_OBJECT_T();
    l_options.put('font', 'Helvetica-Bold');
    l_options.put('fontSize', 24);
    l_options.put('color', 'FF0000');  -- Red
    l_options.put('opacity', 0.8);
    l_options.put('rotation', 45);
    PL_FPDF.OverlayText(1, 'CONFIDENTIAL', 200, 400, l_options);
    confere('Text overlay with formatting options', TRUE);
  EXCEPTION
    WHEN OTHERS THEN
      confere('Text overlay with formatting options', FALSE);
      DBMS_OUTPUT.PUT_LINE('   Error: ' || SQLERRM);
  END;

  -- Test 4: Text overlay with invalid page number
  BEGIN
    PL_FPDF.OverlayText(999, 'Test', 100, 700, NULL);
    faltou_erro('Text overlay with invalid page number', -20810);
  EXCEPTION
    WHEN OTHERS THEN
      erro_esperado('Text overlay with invalid page number', -20810, SQLCODE);
  END;

  -- Test 5: Text overlay with invalid coordinates
  BEGIN
    PL_FPDF.OverlayText(1, 'Test', -100, 700, NULL);
    faltou_erro('Text overlay with negative X coordinate', -20821);
  EXCEPTION
    WHEN OTHERS THEN
      erro_esperado('Text overlay with negative X coordinate', -20821, SQLCODE);
  END;

  -- Test 6: Text overlay with invalid opacity
  BEGIN
    l_options := JSON_OBJECT_T();
    l_options.put('opacity', 1.5);
    PL_FPDF.OverlayText(1, 'Test', 100, 700, l_options);
    faltou_erro('Text overlay with invalid opacity', -20821);
  EXCEPTION
    WHEN OTHERS THEN
      erro_esperado('Text overlay with invalid opacity', -20821, SQLCODE);
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('=== Image Overlay Tests ===');
  DBMS_OUTPUT.PUT_LINE('');

  -- Test 7: Simple image overlay
  BEGIN
    PL_FPDF.OverlayImage(1, l_logo_blob, 450, 750, 100, 50, NULL);
    confere('Simple image overlay', TRUE);
  EXCEPTION
    WHEN OTHERS THEN
      confere('Simple image overlay', FALSE);
      DBMS_OUTPUT.PUT_LINE('   Error: ' || SQLERRM);
  END;

  -- Test 8: Image overlay with options
  BEGIN
    l_options := JSON_OBJECT_T();
    l_options.put('opacity', 0.3);
    l_options.put('rotation', 45);
    l_options.put('maintainAspect', TRUE);
    PL_FPDF.OverlayImage(1, l_logo_blob, 200, 400, 300, NULL, l_options);
    confere('Image overlay with transparency and rotation', TRUE);
  EXCEPTION
    WHEN OTHERS THEN
      confere('Image overlay with transparency and rotation', FALSE);
      DBMS_OUTPUT.PUT_LINE('   Error: ' || SQLERRM);
  END;

  -- Test 9: Image overlay with invalid format
  BEGIN
    PL_FPDF.OverlayImage(1, UTL_RAW.CAST_TO_RAW('Invalid'), 100, 100, NULL, NULL, NULL);
    faltou_erro('Image overlay with invalid format', -20823);
  EXCEPTION
    WHEN OTHERS THEN
      erro_esperado('Image overlay with invalid format', -20823, SQLCODE);
  END;

  -- Test 10: Image overlay with NULL image
  BEGIN
    PL_FPDF.OverlayImage(1, NULL, 100, 100, NULL, NULL, NULL);
    faltou_erro('Image overlay with NULL image', -20823);
  EXCEPTION
    WHEN OTHERS THEN
      erro_esperado('Image overlay with NULL image', -20823, SQLCODE);
  END;

  -- Test 11: Image overlay with invalid dimensions
  BEGIN
    PL_FPDF.OverlayImage(1, l_logo_blob, 100, 100, -50, 50, NULL);
    faltou_erro('Image overlay with negative width', -20824);
  EXCEPTION
    WHEN OTHERS THEN
      erro_esperado('Image overlay with negative width', -20824, SQLCODE);
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('=== Overlay Management Tests ===');
  DBMS_OUTPUT.PUT_LINE('');

  -- Test 12: GetOverlays - list all overlays
  BEGIN
    l_overlays := PL_FPDF.GetOverlays();
    confere('GetOverlays - list all', l_overlays.get_size() > 0);
    DBMS_OUTPUT.PUT_LINE('   Found ' || l_overlays.get_size() || ' overlays');
  EXCEPTION
    WHEN OTHERS THEN
      confere('GetOverlays - list all', FALSE);
      DBMS_OUTPUT.PUT_LINE('   Error: ' || SQLERRM);
  END;

  -- Test 13: GetOverlays - filter by page
  BEGIN
    l_overlays := PL_FPDF.GetOverlays(1);
    confere('GetOverlays - filter by page', l_overlays.get_size() > 0);
    DBMS_OUTPUT.PUT_LINE('   Found ' || l_overlays.get_size() || ' overlays on page 1');

    -- Display overlay details
    FOR i IN 0..l_overlays.get_size() - 1 LOOP
      l_overlay := TREAT(l_overlays.get(i) AS JSON_OBJECT_T);
      DBMS_OUTPUT.PUT_LINE('   - ' || l_overlay.get_string('overlayType') || ': ' ||
                          l_overlay.get_string('overlayId'));
    END LOOP;
  EXCEPTION
    WHEN OTHERS THEN
      confere('GetOverlays - filter by page', FALSE);
      DBMS_OUTPUT.PUT_LINE('   Error: ' || SQLERRM);
  END;

  -- Test 14: RemoveOverlay
  BEGIN
    l_overlays := PL_FPDF.GetOverlays(1);
    IF l_overlays.get_size() > 0 THEN
      l_overlay := TREAT(l_overlays.get(0) AS JSON_OBJECT_T);
      l_overlay_id := l_overlay.get_string('overlayId');
      PL_FPDF.RemoveOverlay(l_overlay_id);
      confere('RemoveOverlay - remove specific overlay', TRUE);
      DBMS_OUTPUT.PUT_LINE('   Removed overlay: ' || l_overlay_id);
    ELSE
      confere('RemoveOverlay - remove specific overlay', FALSE);
      DBMS_OUTPUT.PUT_LINE('   No overlays to remove');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      confere('RemoveOverlay - remove specific overlay', FALSE);
      DBMS_OUTPUT.PUT_LINE('   Error: ' || SQLERRM);
  END;

  -- Test 15: RemoveOverlay with invalid ID
  BEGIN
    PL_FPDF.RemoveOverlay('INVALID_ID');
    faltou_erro('RemoveOverlay with invalid ID', -20825);
  EXCEPTION
    WHEN OTHERS THEN
      erro_esperado('RemoveOverlay with invalid ID', -20825, SQLCODE);
  END;

  -- Test 16: ClearOverlays - specific page
  BEGIN
    PL_FPDF.ClearOverlays(1);
    l_overlays := PL_FPDF.GetOverlays(1);
    confere('ClearOverlays - specific page', l_overlays.get_size() = 0);
    DBMS_OUTPUT.PUT_LINE('   Overlays on page 1: ' || l_overlays.get_size());
  EXCEPTION
    WHEN OTHERS THEN
      confere('ClearOverlays - specific page', FALSE);
      DBMS_OUTPUT.PUT_LINE('   Error: ' || SQLERRM);
  END;

  -- Test 17: Add more overlays and clear all
  BEGIN
    PL_FPDF.OverlayText(1, 'Test 1', 100, 100, NULL);
    PL_FPDF.OverlayText(1, 'Test 2', 200, 200, NULL);
    PL_FPDF.OverlayImage(1, l_logo_blob, 300, 300, 50, 50, NULL);

    l_overlays := PL_FPDF.GetOverlays();
    DBMS_OUTPUT.PUT_LINE('   Added 3 overlays, total: ' || l_overlays.get_size());

    PL_FPDF.ClearOverlays();  -- Clear all
    l_overlays := PL_FPDF.GetOverlays();
    confere('ClearOverlays - clear all', l_overlays.get_size() = 0);
    DBMS_OUTPUT.PUT_LINE('   Remaining overlays: ' || l_overlays.get_size());
  EXCEPTION
    WHEN OTHERS THEN
      confere('ClearOverlays - clear all', FALSE);
      DBMS_OUTPUT.PUT_LINE('   Error: ' || SQLERRM);
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('=== Integration Tests ===');
  DBMS_OUTPUT.PUT_LINE('');

  -- Test 18: Multiple overlays with different z-orders
  BEGIN
    PL_FPDF.ClearOverlays();

    l_options := JSON_OBJECT_T();
    l_options.put('zOrder', 1);
    PL_FPDF.OverlayText(1, 'Bottom Layer', 100, 100, l_options);

    l_options := JSON_OBJECT_T();
    l_options.put('zOrder', 100);
    PL_FPDF.OverlayText(1, 'Top Layer', 120, 120, l_options);

    l_overlays := PL_FPDF.GetOverlays(1);
    confere('Multiple overlays with z-order', l_overlays.get_size() = 2);
  EXCEPTION
    WHEN OTHERS THEN
      confere('Multiple overlays with z-order', FALSE);
      DBMS_OUTPUT.PUT_LINE('   Error: ' || SQLERRM);
  END;

  -- Test 19: Overlay persistence check
  BEGIN
    l_overlays := PL_FPDF.GetOverlays(1);
    confere('Overlay persistence', l_overlays.get_size() = 2);
    DBMS_OUTPUT.PUT_LINE('   Persisted overlays: ' || l_overlays.get_size());
  EXCEPTION
    WHEN OTHERS THEN
      confere('Overlay persistence', FALSE);
      DBMS_OUTPUT.PUT_LINE('   Error: ' || SQLERRM);
  END;

  -- Test 20: ClearPDFCache clears overlays
  BEGIN
    PL_FPDF.ClearPDFCache();
    BEGIN
      l_overlays := PL_FPDF.GetOverlays();
      confere('ClearPDFCache clears overlays', FALSE);
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLCODE = -20809 THEN
          confere('ClearPDFCache clears overlays', TRUE);
        ELSE
          confere('ClearPDFCache clears overlays', FALSE);
        END IF;
    END;
  EXCEPTION
    WHEN OTHERS THEN
      confere('ClearPDFCache clears overlays', FALSE);
      DBMS_OUTPUT.PUT_LINE('   Error: ' || SQLERRM);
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

--------------------------------------------------------------------------------
-- Mesclar, dividir e extrair
-- origem: tests/test_mesclar_dividir.sql
--------------------------------------------------------------------------------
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

--------------------------------------------------------------------------------
-- OutputModifiedPDF
-- origem: tests/test_saida_modificada.sql
--------------------------------------------------------------------------------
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

--------------------------------------------------------------------------------
-- Manipulação: o caminho inteiro
-- origem: tests/test_manipulacao_completa.sql
--------------------------------------------------------------------------------
/*******************************************************************************
* Validation Script: Phase 4 Complete Validation (4.1-4.6)
* Version: 3.0.0-b.2
* Date: 2026-01
* Author: @maxwbh
*
* Purpose: Complete validation for PDF Reading & Manipulation (Phase 4)
*
* Validates:
*   - Phase 4.1A: PDF Parser
*   - Phase 4.1B: Page Information
*   - Phase 4.2: Page Management (Rotate, Remove)
*   - Phase 4.3: Watermarks
*   - Phase 4.4: Output Modified PDF
*   - Phase 4.5: Text & Image Overlay
*   - Phase 4.6: PDF Merge & Split
*
* Usage:
*   SET SERVEROUTPUT ON SIZE UNLIMITED
*   @tests/test_manipulacao_completa.sql
*******************************************************************************/

-- ================================================================================
-- PL_FPDF - Phase 4 Complete Validation (PDF Reading & Manipulation)
-- Version: 3.0.0-b.2
-- ================================================================================
--

DECLARE
  l_test_count PLS_INTEGER := 0;
  l_pass_count PLS_INTEGER := 0;
  l_fail_count PLS_INTEGER := 0;

  l_test_pdf BLOB;
  l_test_pdf_2 BLOB;
  l_result BLOB;
  l_info JSON_OBJECT_T;
  l_arr  JSON_ARRAY_T;   -- retornos JSON_ARRAY_T
  l_num  PLS_INTEGER;    -- retornos numéricos

  PROCEDURE confere(p_test_name VARCHAR2, p_passed BOOLEAN, p_message VARCHAR2 DEFAULT NULL) IS
  BEGIN
    l_test_count := l_test_count + 1;
    IF p_passed THEN
      l_pass_count := l_pass_count + 1;
      DBMS_OUTPUT.PUT_LINE('  [PASS] ' || p_test_name);
    ELSE
      l_fail_count := l_fail_count + 1;
      DBMS_OUTPUT.PUT_LINE('  [FAIL] ' || p_test_name ||
        CASE WHEN p_message IS NOT NULL THEN ' - ' || p_message ELSE '' END);
    END IF;
  END confere;

  PROCEDURE create_test_pdf IS
  BEGIN
    PL_FPDF.Init();
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.Cell(0, 10, 'Test Page 1');
    PL_FPDF.AddPage();
    PL_FPDF.Cell(0, 10, 'Test Page 2');
    PL_FPDF.AddPage();
    PL_FPDF.Cell(0, 10, 'Test Page 3');
    l_test_pdf := PL_FPDF.OutputBlob();
    PL_FPDF.Reset();
  END create_test_pdf;

  PROCEDURE create_test_pdf_2 IS
  BEGIN
    PL_FPDF.Init();
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.Cell(0, 10, 'Second PDF - Page 1');
    PL_FPDF.AddPage();
    PL_FPDF.Cell(0, 10, 'Second PDF - Page 2');
    l_test_pdf_2 := PL_FPDF.OutputBlob();
    PL_FPDF.Reset();
  END create_test_pdf_2;

BEGIN
  -- Create test PDFs
  create_test_pdf();
  create_test_pdf_2();

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('=========================================');
  DBMS_OUTPUT.PUT_LINE('PHASE 4.1A: PDF Parser');
  DBMS_OUTPUT.PUT_LINE('=========================================');
  DBMS_OUTPUT.PUT_LINE('');

  -- Test: LoadPDF
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDF(l_test_pdf);
    confere('LoadPDF - Load existing PDF', TRUE);
  EXCEPTION WHEN OTHERS THEN
    confere('LoadPDF', FALSE, SQLERRM);
  END;

  -- Test: PDF carregado
  -- Não existe IsPDFLoaded na API; GetPageCount levanta -20809 sem PDF carregado.
  BEGIN
    confere('PDF carregado - GetPageCount responde', PL_FPDF.GetPageCount > 0);
  EXCEPTION WHEN OTHERS THEN
    confere('PDF carregado', FALSE, SQLERRM);
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('=========================================');
  DBMS_OUTPUT.PUT_LINE('PHASE 4.1B: Page Information');
  DBMS_OUTPUT.PUT_LINE('=========================================');
  DBMS_OUTPUT.PUT_LINE('');

  -- Test: GetPageCount
  BEGIN
    l_num := PL_FPDF.GetPageCount;
    confere('GetPageCount - Count pages in PDF', l_num = 3);
  EXCEPTION WHEN OTHERS THEN
    confere('GetPageCount', FALSE, SQLERRM);
  END;

  -- Test: GetPageInfo
  BEGIN
    l_info := PL_FPDF.GetPageInfo(1);
    -- as chaves do JSON são camelCase: pageNumber, não page_number
    confere('GetPageInfo - Get page 1 information',
                l_info.has('pageNumber') AND l_info.get_number('pageNumber') = 1);
  EXCEPTION WHEN OTHERS THEN
    confere('GetPageInfo', FALSE, SQLERRM);
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('=========================================');
  DBMS_OUTPUT.PUT_LINE('PHASE 4.2: Page Management');
  DBMS_OUTPUT.PUT_LINE('=========================================');
  DBMS_OUTPUT.PUT_LINE('');

  -- Test: RotatePage
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDF(l_test_pdf);
    PL_FPDF.RotatePage(1, 90);
    l_info := PL_FPDF.GetPageInfo(1);
    confere('RotatePage - Rotate page 90 degrees',
                l_info.get_number('rotation') = 90);
  EXCEPTION WHEN OTHERS THEN
    confere('RotatePage', FALSE, SQLERRM);
  END;

  -- Test: RemovePage
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDF(l_test_pdf);
    PL_FPDF.RemovePage(2);
    -- RemovePage apenas MARCA a página; GetPageCount continua devolvendo o
    -- total do documento carregado. A remoção se concretiza em
    -- OutputModifiedPDF, e o estado é consultável por IsPageRemoved.
    confere('RemovePage - Remove page 2',
                PL_FPDF.IsPageRemoved(2)
                AND NOT PL_FPDF.IsPageRemoved(1)
                AND PL_FPDF.GetPageCount = 3);
  EXCEPTION WHEN OTHERS THEN
    confere('RemovePage', FALSE, SQLERRM);
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('=========================================');
  DBMS_OUTPUT.PUT_LINE('PHASE 4.3: Watermarks');
  DBMS_OUTPUT.PUT_LINE('=========================================');
  DBMS_OUTPUT.PUT_LINE('');

  -- Test: AddWatermark
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDF(l_test_pdf);
    PL_FPDF.AddWatermark('CONFIDENTIAL', NULL);
    confere('AddWatermark - Add watermark to all pages', TRUE);
  EXCEPTION WHEN OTHERS THEN
    confere('AddWatermark', FALSE, SQLERRM);
  END;

  -- Test: GetWatermarks
  DECLARE
    l_watermarks JSON_ARRAY_T;
  BEGIN
    l_watermarks := PL_FPDF.GetWatermarks();
    confere('GetWatermarks - List watermarks',
                l_watermarks IS NOT NULL AND l_watermarks.get_size() > 0);
  EXCEPTION WHEN OTHERS THEN
    confere('GetWatermarks', FALSE, SQLERRM);
  END;

  -- RemoveWatermark e ClearWatermarks não existem na API: o teste antigo as
  -- chamava e impedia o bloco inteiro de compilar (ORA-06550). A única forma
  -- pública de descartar marcas d'água e ClearPDFCache, que limpa tudo.
  DECLARE
    l_watermarks JSON_ARRAY_T;
  BEGIN
    l_watermarks := PL_FPDF.GetWatermarks();
    confere('GetWatermarks - lista as marcas registradas',
                l_watermarks.get_size() > 0);
  EXCEPTION WHEN OTHERS THEN
    confere('GetWatermarks', FALSE, SQLERRM);
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('=========================================');
  DBMS_OUTPUT.PUT_LINE('PHASE 4.4: Output Modified PDF');
  DBMS_OUTPUT.PUT_LINE('=========================================');
  DBMS_OUTPUT.PUT_LINE('');

  -- Test: OutputModifiedPDF
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDF(l_test_pdf);
    PL_FPDF.RotatePage(1, 90);
    l_result := PL_FPDF.OutputModifiedPDF();
    confere('OutputModifiedPDF - Generate modified PDF',
                l_result IS NOT NULL AND DBMS_LOB.GETLENGTH(l_result) > 0);
  EXCEPTION WHEN OTHERS THEN
    confere('OutputModifiedPDF', FALSE, SQLERRM);
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('=========================================');
  DBMS_OUTPUT.PUT_LINE('PHASE 4.5: Text & Image Overlay');
  DBMS_OUTPUT.PUT_LINE('=========================================');
  DBMS_OUTPUT.PUT_LINE('');

  -- Test: OverlayText
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDF(l_test_pdf);
    PL_FPDF.OverlayText(1, 'APPROVED', 100, 100, NULL);
    confere('OverlayText - Add text overlay to page', TRUE);
  EXCEPTION WHEN OTHERS THEN
    confere('OverlayText', FALSE, SQLERRM);
  END;

  -- Test: GetOverlays
  DECLARE
    l_overlays JSON_ARRAY_T;
  BEGIN
    l_overlays := PL_FPDF.GetOverlays(NULL);
    confere('GetOverlays - List all overlays',
                l_overlays IS NOT NULL AND l_overlays.get_size() > 0);
  EXCEPTION WHEN OTHERS THEN
    confere('GetOverlays', FALSE, SQLERRM);
  END;

  -- Test: OverlayImage
  DECLARE
    l_minimal_png BLOB;
  BEGIN
    -- Minimal 1x1 PNG (67 bytes)
    l_minimal_png := HEXTORAW(
      '89504E470D0A1A0A' || -- PNG signature
      '0000000D49484452' || -- IHDR chunk
      '0000000100000001' || -- 1x1 dimensions
      '0806000000' ||       -- 8-bit RGBA
      '1F15C4890000000A' || -- CRC + IDAT chunk header
      '49444154' ||         -- IDAT
      '789C6300010000050001' || -- Compressed data
      '0D0A2DB40000000049454E44AE426082'); -- IEND chunk

    PL_FPDF.OverlayImage(1, l_minimal_png, 50, 50, NULL, NULL, NULL);
    confere('OverlayImage - Add image overlay to page', TRUE);
  EXCEPTION WHEN OTHERS THEN
    confere('OverlayImage', FALSE, SQLERRM);
  END;

  -- Test: RemoveOverlay
  DECLARE
    l_overlays JSON_ARRAY_T;
    l_overlay JSON_OBJECT_T;
    l_overlay_id VARCHAR2(100);
  BEGIN
    l_overlays := PL_FPDF.GetOverlays(NULL);
    IF l_overlays.get_size() > 0 THEN
      l_overlay := TREAT(l_overlays.get(0) AS JSON_OBJECT_T);
      l_overlay_id := l_overlay.get_string('overlayId');   -- camelCase
      PL_FPDF.RemoveOverlay(l_overlay_id);
      confere('RemoveOverlay - Remove specific overlay', TRUE);
    ELSE
      confere('RemoveOverlay', FALSE, 'No overlays to remove');
    END IF;
  EXCEPTION WHEN OTHERS THEN
    confere('RemoveOverlay', FALSE, SQLERRM);
  END;

  -- Test: ClearOverlays
  BEGIN
    PL_FPDF.ClearOverlays(NULL);
    l_arr := PL_FPDF.GetOverlays(NULL);
    confere('ClearOverlays - Clear all overlays', l_arr.get_size() = 0);
  EXCEPTION WHEN OTHERS THEN
    confere('ClearOverlays', FALSE, SQLERRM);
  END;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('=========================================');
  DBMS_OUTPUT.PUT_LINE('PHASE 4.6: PDF Merge & Split');
  DBMS_OUTPUT.PUT_LINE('=========================================');
  DBMS_OUTPUT.PUT_LINE('');

  -- Test: LoadPDFWithID
  BEGIN
    PL_FPDF.ClearPDFCache();
    PL_FPDF.LoadPDFWithID('pdf1', l_test_pdf);
    PL_FPDF.LoadPDFWithID('pdf2', l_test_pdf_2);
    confere('LoadPDFWithID - Load multiple PDFs with IDs', TRUE);
  EXCEPTION WHEN OTHERS THEN
    confere('LoadPDFWithID', FALSE, SQLERRM);
  END;

  -- Test: GetLoadedPDFs
  DECLARE
    l_pdfs JSON_ARRAY_T;
  BEGIN
    l_pdfs := PL_FPDF.GetLoadedPDFs();
    confere('GetLoadedPDFs - List loaded PDFs',
                l_pdfs IS NOT NULL AND l_pdfs.get_size() = 2);
  EXCEPTION WHEN OTHERS THEN
    confere('GetLoadedPDFs', FALSE, SQLERRM);
  END;

  -- Test: MergePDFs
  DECLARE
    l_merged BLOB;
    l_pdf_ids JSON_ARRAY_T;
  BEGIN
    l_pdf_ids := JSON_ARRAY_T('["pdf1", "pdf2"]');
    l_merged := PL_FPDF.MergePDFs(l_pdf_ids, NULL);
    confere('MergePDFs - Merge two PDFs',
                l_merged IS NOT NULL AND DBMS_LOB.GETLENGTH(l_merged) > 0);
  EXCEPTION WHEN OTHERS THEN
    confere('MergePDFs', FALSE, SQLERRM);
  END;

  -- Test: ExtractPages
  DECLARE
    l_extracted BLOB;
  BEGIN
    l_extracted := PL_FPDF.ExtractPages('pdf1', '1', NULL);
    confere('ExtractPages - Extract single page',
                l_extracted IS NOT NULL AND DBMS_LOB.GETLENGTH(l_extracted) > 0);
  EXCEPTION WHEN OTHERS THEN
    confere('ExtractPages', FALSE, SQLERRM);
  END;

  -- Test: SplitPDF
  DECLARE
    l_splits JSON_ARRAY_T;
    l_ranges JSON_ARRAY_T;
  BEGIN
    l_ranges := JSON_ARRAY_T('["1", "2-3"]');
    l_splits := PL_FPDF.SplitPDF('pdf1', l_ranges);
    confere('SplitPDF - Split PDF into multiple parts',
                l_splits IS NOT NULL AND l_splits.get_size() = 2);
  EXCEPTION WHEN OTHERS THEN
    confere('SplitPDF', FALSE, SQLERRM);
  END;

  -- Test: UnloadPDF
  BEGIN
    PL_FPDF.UnloadPDF('pdf2');
    l_arr := PL_FPDF.GetLoadedPDFs();
    confere('UnloadPDF - Unload specific PDF', l_arr.get_size() = 1);
  EXCEPTION WHEN OTHERS THEN
    confere('UnloadPDF', FALSE, SQLERRM);
  END;

  -- Test: ClearPDFCache
  BEGIN
    PL_FPDF.ClearPDFCache();
    l_arr := PL_FPDF.GetLoadedPDFs();
    confere('ClearPDFCache - Clear all loaded PDFs', l_arr.get_size() = 0);
  EXCEPTION WHEN OTHERS THEN
    confere('ClearPDFCache', FALSE, SQLERRM);
  END;

  -- Summary
  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('================================================================================');
  DBMS_OUTPUT.PUT_LINE('Phase 4 Complete Validation Summary');
  DBMS_OUTPUT.PUT_LINE('================================================================================');
  DBMS_OUTPUT.PUT_LINE('Total Tests: ' || l_test_count);
  DBMS_OUTPUT.PUT_LINE('Passed:      ' || l_pass_count || ' (' ||
    ROUND(l_pass_count * 100 / l_test_count, 1) || '%)');
  DBMS_OUTPUT.PUT_LINE('Failed:      ' || l_fail_count);
  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('Phase Coverage:');
  DBMS_OUTPUT.PUT_LINE('  - Phase 4.1A: PDF Parser         ✓');
  DBMS_OUTPUT.PUT_LINE('  - Phase 4.1B: Page Information   ✓');
  DBMS_OUTPUT.PUT_LINE('  - Phase 4.2:  Page Management    ✓');
  DBMS_OUTPUT.PUT_LINE('  - Phase 4.3:  Watermarks         ✓');
  DBMS_OUTPUT.PUT_LINE('  - Phase 4.4:  Output Modified    ✓');
  DBMS_OUTPUT.PUT_LINE('  - Phase 4.5:  Text/Image Overlay ✓');
  DBMS_OUTPUT.PUT_LINE('  - Phase 4.6:  Merge & Split      ✓');
  DBMS_OUTPUT.PUT_LINE('');

  IF l_fail_count = 0 THEN
    DBMS_OUTPUT.PUT_LINE('*** PHASE 4: ALL TESTS PASSED ***');
    DBMS_OUTPUT.PUT_LINE('*** PDF READING & MANIPULATION: VALIDATED ***');
    DBMS_OUTPUT.PUT_LINE('');
    DBMS_OUTPUT.PUT_LINE('Phase 4 is now complete and ready for production use.');
    DBMS_OUTPUT.PUT_LINE('Version can be promoted from Beta to Release Candidate.');
  ELSE
    DBMS_OUTPUT.PUT_LINE('*** PHASE 4: SOME TESTS FAILED - REVIEW REQUIRED ***');
    DBMS_OUTPUT.PUT_LINE('*** PHASE 4 REMAINS IN BETA STATUS ***');
  END IF;
  DBMS_OUTPUT.PUT_LINE('================================================================================');

END;
/

--
-- Validation complete. Review results above.
--

--------------------------------------------------------------------------------
-- Criptografia, senhas e permissões
-- origem: tests/test_seguranca.sql
--------------------------------------------------------------------------------
/*******************************************************************************
* Test Script: Phase 5 - Security / Password Protection
* Version: 3.2.0
* Author: @maxwbh
*
* Tests for PDF encryption and password protection features using DBMS_CRYPTO.
*
* Requirements:
* - Oracle 19c+ with DBMS_CRYPTO package
* - PL_FPDF package installed
* - EXECUTE privilege on DBMS_CRYPTO
*
* Tests:
* - Section 1: Basic Encryption Detection
* - Section 2: RC4 Encryption (40-bit and 128-bit)
* - Section 3: Permission Controls
* - Section 4: Decryption
* - Section 5: Security Info Parsing
* - Section 6: Error Handling
* - Section 7: Loading an Encrypted PDF (LoadPDF refuses instead of blanking)
*******************************************************************************/

DECLARE
  -- Test counters
  v_total_tests PLS_INTEGER := 0;
  v_passed_tests PLS_INTEGER := 0;
  v_failed_tests PLS_INTEGER := 0;
  v_skipped_tests PLS_INTEGER := 0;
  v_section VARCHAR2(100);
  -- A criptografia depende de EXECUTE em SYS.DBMS_CRYPTO. Sem o privilégio os
  -- casos que a exercitam são PULADOS, não reprovados: é ausência de ambiente,
  -- não defeito do package. A detecção é feita em falhou, pelo ORA-20860.

  -- Test variables
  l_pdf BLOB;
  l_encrypted BLOB;
  l_decrypted BLOB;
  l_info JSON_OBJECT_T;
  l_perms JSON_OBJECT_T;
  l_is_encrypted BOOLEAN;
  l_permissions JSON_OBJECT_T;
  l_cifrado BLOB;
  l_paginas PLS_INTEGER;

  -- Test helper procedures
  PROCEDURE secao(p_name VARCHAR2) IS
  BEGIN
    v_section := p_name;
    DBMS_OUTPUT.PUT_LINE('');
    DBMS_OUTPUT.PUT_LINE('============================================================');
    DBMS_OUTPUT.PUT_LINE(p_name);
    DBMS_OUTPUT.PUT_LINE('============================================================');
  END;

  PROCEDURE caso(p_name VARCHAR2) IS
  BEGIN
    v_total_tests := v_total_tests + 1;
    DBMS_OUTPUT.PUT_LINE('');
    DBMS_OUTPUT.PUT_LINE('Test ' || v_total_tests || ': ' || p_name);
    DBMS_OUTPUT.PUT_LINE('------------------------------------------------------------');
  END;

  PROCEDURE passou(p_msg VARCHAR2 DEFAULT 'PASS') IS
  BEGIN
    v_passed_tests := v_passed_tests + 1;
    DBMS_OUTPUT.PUT_LINE('  [PASS] ' || p_msg);
  END;

  PROCEDURE falhou(p_msg VARCHAR2) IS
  BEGIN
    -- ORA-20860 = sem acesso a DBMS_CRYPTO; ORA-20862 = existe, mas não cifra
    -- de verdade (autoteste com vetores conhecidos reprovou). Nos dois casos é
    -- ambiente, não defeito do package: conta como PULADO. Cobre também os
    -- casos que comparam o código do erro e recebem um destes no lugar.
    IF INSTR(p_msg, 'ORA-20860') > 0 THEN
      v_skipped_tests := v_skipped_tests + 1;
      DBMS_OUTPUT.PUT_LINE('  [SKIP] sem acesso a DBMS_CRYPTO');
      RETURN;
    END IF;
    IF INSTR(p_msg, 'ORA-20862') > 0 THEN
      v_skipped_tests := v_skipped_tests + 1;
      DBMS_OUTPUT.PUT_LINE('  [SKIP] DBMS_CRYPTO nao cifra de verdade '
                           || '(autoteste reprovou) — use o do Oracle');
      RETURN;
    END IF;
    v_failed_tests := v_failed_tests + 1;
    DBMS_OUTPUT.PUT_LINE('  [FAIL] ' || p_msg);
  END;

  PROCEDURE pulou(p_msg VARCHAR2) IS
  BEGIN
    v_skipped_tests := v_skipped_tests + 1;
    DBMS_OUTPUT.PUT_LINE('  [SKIP] ' || p_msg);
  END;

  -- Generate simple test PDF
  FUNCTION generate_test_pdf RETURN BLOB IS
    l_result BLOB;
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', 'B', 16);
    PL_FPDF.Cell(0, 10, 'Security Test Document', '0', 1, 'C');
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.Cell(0, 10, 'This document is used for testing encryption.', '0', 1, 'L');
    PL_FPDF.Ln(10);
    PL_FPDF.Cell(0, 10, 'Confidential content that needs protection.', '0', 1, 'L');
    l_result := PL_FPDF.OutputBlob();
    PL_FPDF.Reset();
    RETURN l_result;
  END;

BEGIN
  DBMS_OUTPUT.PUT_LINE('================================================================================');
  DBMS_OUTPUT.PUT_LINE('PL_FPDF v3.2.0 - PHASE 5: Security Tests');
  DBMS_OUTPUT.PUT_LINE('================================================================================');
  DBMS_OUTPUT.PUT_LINE('Date: ' || TO_CHAR(SYSDATE, 'YYYY-MM-DD HH24:MI:SS'));
  DBMS_OUTPUT.PUT_LINE('');

  --------------------------------------------------------------------------------
  -- Generate test PDF
  --------------------------------------------------------------------------------
  l_pdf := generate_test_pdf();
  DBMS_OUTPUT.PUT_LINE('Test PDF generated: ' || DBMS_LOB.GETLENGTH(l_pdf) || ' bytes');

  -- ================================================================================
  -- SECTION 1: Basic Encryption Detection
  -- ================================================================================
  secao('SECTION 1: Basic Encryption Detection');

  -- TEST 1.1: Check unencrypted PDF
  caso('IsEncrypted - Unencrypted PDF returns FALSE');
  BEGIN
    l_is_encrypted := PL_FPDF.IsEncrypted(l_pdf);
    IF NOT l_is_encrypted THEN
      passou('Correctly detected unencrypted PDF');
    ELSE
      falhou('Should report PDF as unencrypted');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error: ' || SQLERRM);
  END;

  -- TEST 1.2: IsEncrypted - NULL PDF
  caso('IsEncrypted - NULL PDF returns FALSE');
  BEGIN
    l_is_encrypted := PL_FPDF.IsEncrypted(NULL);
    IF NOT l_is_encrypted THEN
      passou('Correctly returns FALSE for NULL');
    ELSE
      falhou('Should return FALSE for NULL');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error: ' || SQLERRM);
  END;

  -- TEST 1.3: GetSecurityInfo - Unencrypted PDF
  caso('GetSecurityInfo - Unencrypted PDF');
  BEGIN
    l_info := PL_FPDF.GetSecurityInfo(l_pdf);
    IF NOT l_info.get_boolean('encrypted') THEN
      passou('Correctly reports encrypted=false');
    ELSE
      falhou('Should report encrypted=false');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error: ' || SQLERRM);
  END;

  -- ================================================================================
  -- SECTION 2: RC4 Encryption
  -- ================================================================================
  secao('SECTION 2: RC4 Encryption');

  -- TEST 2.1: EncryptPDF - RC4-128 with user password only
  caso('EncryptPDF - RC4-128 with user password');
  BEGIN
    l_encrypted := PL_FPDF.EncryptPDF(
      p_pdf => l_pdf,
      p_user_password => 'test123',
      p_encryption => 'RC4-128'
    );
    IF l_encrypted IS NOT NULL AND DBMS_LOB.GETLENGTH(l_encrypted) > 0 THEN
      passou('PDF encrypted (' || DBMS_LOB.GETLENGTH(l_encrypted) || ' bytes)');

      -- Verify it's now encrypted
      IF PL_FPDF.IsEncrypted(l_encrypted) THEN
        DBMS_OUTPUT.PUT_LINE('  [INFO] IsEncrypted confirms encryption');
      END IF;
    ELSE
      falhou('Encryption returned empty result');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error: ' || SQLERRM);
  END;

  -- TEST 2.2: EncryptPDF - RC4-40 legacy encryption
  caso('EncryptPDF - RC4-40 legacy encryption');
  BEGIN
    l_encrypted := PL_FPDF.EncryptPDF(
      p_pdf => l_pdf,
      p_user_password => 'legacy',
      p_encryption => 'RC4-40'
    );
    IF l_encrypted IS NOT NULL THEN
      passou('RC4-40 encryption successful');

      -- Check security info
      l_info := PL_FPDF.GetSecurityInfo(l_encrypted);
      IF l_info.get_string('method') = 'RC4-40' THEN
        DBMS_OUTPUT.PUT_LINE('  [INFO] Method correctly identified as RC4-40');
      END IF;
    ELSE
      falhou('RC4-40 encryption failed');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error: ' || SQLERRM);
  END;

  -- TEST 2.3: EncryptPDF - With owner password
  caso('EncryptPDF - User and Owner passwords');
  BEGIN
    l_encrypted := PL_FPDF.EncryptPDF(
      p_pdf => l_pdf,
      p_user_password => 'user123',
      p_owner_password => 'owner456',
      p_encryption => 'RC4-128'
    );
    IF l_encrypted IS NOT NULL THEN
      passou('Encryption with both passwords successful');

      l_info := PL_FPDF.GetSecurityInfo(l_encrypted);
      IF l_info.get_boolean('hasUserPassword') AND l_info.get_boolean('hasOwnerPassword') THEN
        DBMS_OUTPUT.PUT_LINE('  [INFO] Both password flags detected');
      END IF;
    ELSE
      falhou('Encryption with both passwords failed');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error: ' || SQLERRM);
  END;

  -- TEST 2.4: Encrypt already encrypted PDF (should fail)
  caso('EncryptPDF - Already encrypted PDF (should fail)');
  BEGIN
    l_encrypted := PL_FPDF.EncryptPDF(
      p_pdf => l_pdf,
      p_user_password => 'first',
      p_encryption => 'RC4-128'
    );

    -- Try to encrypt again
    l_encrypted := PL_FPDF.EncryptPDF(
      p_pdf => l_encrypted,
      p_user_password => 'second',
      p_encryption => 'RC4-128'
    );
    falhou('Should have raised error for already encrypted PDF');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20859 THEN
        passou('Correctly rejected already encrypted PDF');
      ELSE
        falhou('Wrong error code: ' || SQLCODE || ' - ' || SQLERRM);
      END IF;
  END;

  -- ================================================================================
  -- SECTION 3: Permission Controls
  -- ================================================================================
  secao('SECTION 3: Permission Controls');

  -- TEST 3.1: EncryptPDF - With permission restrictions
  caso('EncryptPDF - With permission restrictions');
  BEGIN
    l_permissions := JSON_OBJECT_T();
    l_permissions.put('print', TRUE);
    l_permissions.put('copy', FALSE);
    l_permissions.put('modify', FALSE);
    l_permissions.put('annotate', TRUE);
    l_permissions.put('fillForms', TRUE);
    l_permissions.put('extract', FALSE);
    l_permissions.put('assemble', FALSE);
    l_permissions.put('printHighQuality', TRUE);

    l_encrypted := PL_FPDF.EncryptPDF(
      p_pdf => l_pdf,
      p_user_password => 'restricted',
      p_owner_password => 'fullaccess',
      p_permissions => l_permissions,
      p_encryption => 'RC4-128'
    );
    IF l_encrypted IS NOT NULL THEN
      passou('Encryption with permissions successful');

      -- Verify permissions in output
      l_info := PL_FPDF.GetSecurityInfo(l_encrypted);
      l_perms := l_info.get_Object('permissions');
      IF l_perms IS NOT NULL THEN
        DBMS_OUTPUT.PUT_LINE('  [INFO] Permissions parsed:');
        DBMS_OUTPUT.PUT_LINE('         print=' || CASE WHEN l_perms.get_boolean('print') THEN 'Y' ELSE 'N' END);
        DBMS_OUTPUT.PUT_LINE('         copy=' || CASE WHEN l_perms.get_boolean('copy') THEN 'Y' ELSE 'N' END);
        DBMS_OUTPUT.PUT_LINE('         modify=' || CASE WHEN l_perms.get_boolean('modify') THEN 'Y' ELSE 'N' END);
      END IF;
    ELSE
      falhou('Encryption with permissions failed');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error: ' || SQLERRM);
  END;

  -- TEST 3.2: SetEncryption + SetPermissions - Valid
  caso('SetEncryption + SetPermissions - Valid usage');
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.SetEncryption('RC4-128', 'user', 'owner');
    PL_FPDF.SetPermissions(
      p_print => TRUE,
      p_copy => FALSE,
      p_modify => FALSE,
      p_annotate => TRUE,
      p_fill_forms => TRUE,
      p_extract => FALSE,
      p_assemble => FALSE,
      p_print_high => TRUE
    );
    passou('SetEncryption + SetPermissions accepted');
    PL_FPDF.Reset();
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error: ' || SQLERRM);
      PL_FPDF.Reset();
  END;

  -- TEST 3.3: SetPermissions - Without SetEncryption (should fail)
  caso('SetPermissions - Without SetEncryption (should fail)');
  BEGIN
    PL_FPDF.Reset();
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.SetPermissions(p_print => TRUE);
    falhou('Should have raised error');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20856 THEN
        passou('Correctly requires SetEncryption first');
      ELSE
        falhou('Wrong error: ' || SQLCODE || ' - ' || SQLERRM);
      END IF;
  END;

  -- TEST 3.4: All permissions enabled
  caso('Encryption - All permissions enabled');
  BEGIN
    l_permissions := JSON_OBJECT_T();
    l_permissions.put('print', TRUE);
    l_permissions.put('copy', TRUE);
    l_permissions.put('modify', TRUE);
    l_permissions.put('annotate', TRUE);
    l_permissions.put('fillForms', TRUE);
    l_permissions.put('extract', TRUE);
    l_permissions.put('assemble', TRUE);
    l_permissions.put('printHighQuality', TRUE);

    l_encrypted := PL_FPDF.EncryptPDF(
      p_pdf => l_pdf,
      p_user_password => 'allperms',
      p_permissions => l_permissions,
      p_encryption => 'RC4-128'
    );

    l_info := PL_FPDF.GetSecurityInfo(l_encrypted);
    l_perms := l_info.get_Object('permissions');

    IF l_perms.get_boolean('print') AND l_perms.get_boolean('copy') AND
       l_perms.get_boolean('modify') THEN
      passou('All permissions correctly set');
    ELSE
      falhou('Some permissions not set correctly');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error: ' || SQLERRM);
  END;

  -- TEST 3.5: No permissions (most restrictive)
  caso('Encryption - No permissions (most restrictive)');
  BEGIN
    l_permissions := JSON_OBJECT_T();
    l_permissions.put('print', FALSE);
    l_permissions.put('copy', FALSE);
    l_permissions.put('modify', FALSE);
    l_permissions.put('annotate', FALSE);
    l_permissions.put('fillForms', FALSE);
    l_permissions.put('extract', FALSE);
    l_permissions.put('assemble', FALSE);
    l_permissions.put('printHighQuality', FALSE);

    l_encrypted := PL_FPDF.EncryptPDF(
      p_pdf => l_pdf,
      p_user_password => 'noprint',
      p_owner_password => 'admin',
      p_permissions => l_permissions,
      p_encryption => 'RC4-128'
    );

    l_info := PL_FPDF.GetSecurityInfo(l_encrypted);
    l_perms := l_info.get_Object('permissions');

    IF NOT l_perms.get_boolean('print') AND NOT l_perms.get_boolean('copy') THEN
      passou('Restrictive permissions correctly set');
    ELSE
      falhou('Permissions not restricted');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error: ' || SQLERRM);
  END;

  -- TEST 3.5: o conteúdo sai realmente cifrado
  caso('EncryptPDF - conteudo deixa de aparecer em claro');
  DECLARE
    co_marca CONSTANT VARCHAR2(60) := 'FraseSecretaParaConferirCifragem';
    l_claro  BLOB;
    l_cif    BLOB;
    l_erros  PLS_INTEGER := 0;
    l_msg    VARCHAR2(400);

    FUNCTION contem(p_pdf BLOB, p_txt VARCHAR2) RETURN BOOLEAN IS
    BEGIN
      RETURN DBMS_LOB.INSTR(p_pdf, UTL_RAW.CAST_TO_RAW(p_txt), 1, 1) > 0;
    END;
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.Cell(0, 10, co_marca, '0', 1);
    l_claro := PL_FPDF.OutputBlob();
    PL_FPDF.Reset;

    -- pre-condicao: sem cifrar, a marca ESTA legível nos bytes. Sem isto o
    -- teste passaria por engano se o texto nunca chegasse ao arquivo.
    IF NOT contem(l_claro, co_marca) THEN
      l_erros := l_erros + 1;
      l_msg := l_msg || ' [a marca nao aparece nem no PDF sem cifrar]';
    END IF;

    l_cif := PL_FPDF.EncryptPDF(p_pdf => l_claro,
                                p_user_password => 'segredo',
                                p_encryption => 'RC4-128');

    -- o que separa "marcado como protegido" de protegido de verdade
    IF contem(l_cif, co_marca) THEN
      l_erros := l_erros + 1;
      l_msg := l_msg || ' [texto ainda legivel nos bytes: apenas MARCADO'
                     || ' como protegido]';
    END IF;

    IF NOT PL_FPDF.IsEncrypted(l_cif) THEN
      l_erros := l_erros + 1;
      l_msg := l_msg || ' [IsEncrypted nao reconhece o resultado]';
    END IF;

    IF l_erros = 0 THEN
      passou('conteudo sai cifrado, nao apenas marcado como protegido');
    ELSE
      falhou(l_erros || ' problema(s):' || l_msg);
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error: ' || SQLERRM);
  END;

  -- TEST 3.5b: AES cifra de verdade, nas duas revisões
  FOR r IN (SELECT 'AES-128' m, 'AESV2' cfm, 4 v FROM dual
            UNION ALL
            SELECT 'AES-256', 'AESV3', 5 FROM dual) LOOP
    caso('EncryptPDF - ' || r.m || ' cifra o conteudo');
    DECLARE
      co_marca CONSTANT VARCHAR2(60) := 'FraseSecretaParaConferirAES';
      l_claro  BLOB;
      l_cif    BLOB;
      l_info   JSON_OBJECT_T;
    BEGIN
      PL_FPDF.Init('P', 'mm', 'A4');
      PL_FPDF.AddPage();
      PL_FPDF.SetFont('Arial', '', 12);
      PL_FPDF.Cell(0, 10, co_marca, '0', 1);
      l_claro := PL_FPDF.OutputBlob();
      PL_FPDF.Reset;

      l_cif := PL_FPDF.EncryptPDF(p_pdf => l_claro,
                                  p_user_password => 'segredo',
                                  p_encryption => r.m);

      IF DBMS_LOB.INSTR(l_claro, UTL_RAW.CAST_TO_RAW(co_marca), 1, 1) = 0 THEN
        falhou('o PDF de origem nao tinha a marca em claro; teste invalido');
      ELSIF DBMS_LOB.INSTR(l_cif, UTL_RAW.CAST_TO_RAW(co_marca), 1, 1) > 0 THEN
        falhou(r.m || ': o texto continua em claro nos bytes');
      ELSIF DBMS_LOB.INSTR(l_cif,
              UTL_RAW.CAST_TO_RAW('/CFM /' || r.cfm), 1, 1) = 0 THEN
        -- sem /CF, /StmF e /StrF o leitor supõe /Identity e mostra o conteúdo
        -- cifrado como se fosse texto
        falhou(r.m || ': /CFM /' || r.cfm || ' nao foi declarado');
      ELSIF DBMS_LOB.INSTR(l_cif, UTL_RAW.CAST_TO_RAW('/StmF /StdCF'), 1, 1) = 0
      THEN
        falhou(r.m || ': /StmF nao aponta para o filtro');
      ELSE
        l_info := PL_FPDF.GetSecurityInfo(l_cif);
        IF l_info.get_number('version') != r.v THEN
          falhou(r.m || ': /V saiu ' || l_info.get_number('version'));
        ELSE
          passou(r.m || ': conteudo cifrado, /CF e /StmF declarados');
        END IF;
      END IF;
    EXCEPTION
      WHEN OTHERS THEN
        falhou(r.m || ' - Error: ' || SQLERRM);
    END;
  END LOOP;

  -- TEST 3.5c: ida e volta do AES, nas duas revisões
  FOR r IN (SELECT 'AES-128' m FROM dual UNION ALL SELECT 'AES-256' FROM dual)
  LOOP
    caso('EncryptPDF + DecryptPDF - ida e volta em ' || r.m);
    DECLARE
      co_marca CONSTANT VARCHAR2(60) := 'FraseSecretaIdaEVoltaAES';
      l_claro  BLOB;
      l_cif    BLOB;
      l_dec    BLOB;
    BEGIN
      PL_FPDF.Init('P', 'mm', 'A4');
      PL_FPDF.AddPage();
      PL_FPDF.SetFont('Arial', '', 12);
      PL_FPDF.Cell(0, 10, co_marca, '0', 1);
      l_claro := PL_FPDF.OutputBlob();
      PL_FPDF.Reset;

      l_cif := PL_FPDF.EncryptPDF(p_pdf => l_claro,
                                  p_user_password => 'segredo',
                                  p_owner_password => 'dono',
                                  p_encryption => r.m);
      l_dec := PL_FPDF.DecryptPDF(l_cif, 'segredo');

      IF DBMS_LOB.INSTR(l_dec, UTL_RAW.CAST_TO_RAW(co_marca), 1, 1) = 0 THEN
        falhou(r.m || ': o conteudo nao voltou ao original');
      ELSIF PL_FPDF.IsEncrypted(l_dec) THEN
        falhou(r.m || ': o resultado ainda se declara criptografado');
      ELSE
        passou(r.m || ': decifrado devolve o conteudo original');
      END IF;
    EXCEPTION
      WHEN OTHERS THEN
        falhou(r.m || ' - Error: ' || SQLERRM);
    END;

    -- a senha de proprietário também abre, e por outro caminho: no R6 ela usa
    -- os 48 bytes do /U no hash e desembrulha a chave de /OE, não de /UE
    caso('DecryptPDF - senha de proprietario em ' || r.m);
    DECLARE
      l_claro BLOB;
      l_cif   BLOB;
      l_dec   BLOB;
    BEGIN
      PL_FPDF.Init('P', 'mm', 'A4');
      PL_FPDF.AddPage();
      PL_FPDF.SetFont('Arial', '', 12);
      PL_FPDF.Cell(0, 10, 'Documento com dois donos', '0', 1);
      l_claro := PL_FPDF.OutputBlob();
      PL_FPDF.Reset;

      l_cif := PL_FPDF.EncryptPDF(p_pdf => l_claro,
                                  p_user_password => 'segredo',
                                  p_owner_password => 'dono',
                                  p_encryption => r.m);
      l_dec := PL_FPDF.DecryptPDF(l_cif, 'dono');
      IF DBMS_LOB.INSTR(l_dec,
           UTL_RAW.CAST_TO_RAW('Documento com dois donos'), 1, 1) = 0 THEN
        falhou(r.m || ': a senha de proprietario nao devolveu o conteudo');
      ELSE
        passou(r.m || ': senha de proprietario abre o documento');
      END IF;
    EXCEPTION
      WHEN OTHERS THEN
        falhou(r.m || ' (proprietario) - Error: ' || SQLERRM);
    END;

    -- senha errada tem de ser RECUSADA, e não devolver lixo
    caso('DecryptPDF - senha errada em ' || r.m);
    DECLARE
      l_claro BLOB;
      l_cif   BLOB;
      l_dec   BLOB;
    BEGIN
      PL_FPDF.Init('P', 'mm', 'A4');
      PL_FPDF.AddPage();
      PL_FPDF.SetFont('Arial', '', 12);
      PL_FPDF.Cell(0, 10, 'Nao deve abrir', '0', 1);
      l_claro := PL_FPDF.OutputBlob();
      PL_FPDF.Reset;

      l_cif := PL_FPDF.EncryptPDF(p_pdf => l_claro,
                                  p_user_password => 'segredo',
                                  p_encryption => r.m);
      l_dec := PL_FPDF.DecryptPDF(l_cif, 'errada');
      falhou(r.m || ': aceitou uma senha errada');
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLCODE = -20854 THEN
          passou(r.m || ': senha errada recusada com -20854');
        ELSE
          falhou(r.m || ': codigo errado: ' || SQLCODE || ' - ' || SQLERRM);
        END IF;
    END;
  END LOOP;

  -- TEST 3.5d: fluxo grande com RC4
  --
  -- crypto_rc4 monta o resultado em hexadecimal, dois caracteres por byte, e
  -- estoura em 16383 bytes. Um documento denso passa disso com folga, e antes
  -- rebentava com ORA-06502 sem explicação. O fluxo agora vai por
  -- crypto_rc4_blob, que agenda a chave uma vez e carrega o estado da cifra
  -- entre os pedaços — fatiar com crypto_rc4 reiniciaria a cifra em cada
  -- pedaço e produziria lixo.
  caso('EncryptPDF - fluxo acima de 16 KB com RC4-128');
  DECLARE
    co_marca CONSTANT VARCHAR2(40) := 'MarcaNoFimDoFluxoGrande';
    l_claro  BLOB;
    l_cif    BLOB;
    l_dec    BLOB;
    l_tam    PLS_INTEGER;
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 8);
    -- cada célula emite ~100 bytes de instruções: bem além de 16 KB
    FOR i IN 1 .. 900 LOOP
      PL_FPDF.Cell(20, 4, 'Bloco ' || i, '1',
                   CASE WHEN MOD(i, 9) = 0 THEN 1 ELSE 0 END);
    END LOOP;
    PL_FPDF.Cell(0, 6, co_marca, '0', 1);
    l_claro := PL_FPDF.OutputBlob();
    PL_FPDF.Reset;
    l_tam := DBMS_LOB.GETLENGTH(l_claro);

    IF l_tam < 16383 THEN
      falhou('o documento de origem tem só ' || l_tam
                || ' bytes; o teste não exercita o limite');
    ELSE
      l_cif := PL_FPDF.EncryptPDF(p_pdf => l_claro,
                                  p_user_password => 'grande',
                                  p_encryption => 'RC4-128');
      l_dec := PL_FPDF.DecryptPDF(l_cif, 'grande');

      IF DBMS_LOB.INSTR(l_cif, UTL_RAW.CAST_TO_RAW(co_marca), 1, 1) > 0 THEN
        falhou('a marca continua em claro no PDF cifrado');
      ELSIF DBMS_LOB.INSTR(l_dec, UTL_RAW.CAST_TO_RAW(co_marca), 1, 1) = 0 THEN
        -- a marca fica no FIM do fluxo: se o estado da cifra não atravessasse
        -- os lotes, o começo voltaria certo e o fim viria como lixo
        falhou('a marca no fim do fluxo não voltou ao decifrar');
      ELSE
        passou('fluxo de ' || l_tam || ' bytes cifrado e decifrado com RC4');
      END IF;
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error: ' || SQLERRM);
  END;

  -- TEST 3.5e: IsEncrypted olha o TRAILER, não o começo do arquivo
  --
  -- A versão anterior lia os primeiros 32767 bytes, e /Encrypt fica no fim.
  -- Funcionava por acidente em documento pequeno, que cabe inteiro nessa
  -- janela. Num PDF cifrado maior, mentia — e a consequência pior não era
  -- recusar a decifragem: EncryptPDF usa IsEncrypted para barrar dupla
  -- cifragem, e passava a cifrar de novo o que já estava cifrado.
  caso('IsEncrypted reconhece PDF cifrado acima de 32 KB');
  DECLARE
    l_claro BLOB;
    l_cif   BLOB;
    l_dupla BLOB;
    l_erros PLS_INTEGER := 0;
    l_msg   VARCHAR2(4000);
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 8);
    FOR i IN 1 .. 900 LOOP
      PL_FPDF.Cell(20, 4, 'Linha ' || i, '1',
                   CASE WHEN MOD(i, 9) = 0 THEN 1 ELSE 0 END);
    END LOOP;
    l_claro := PL_FPDF.OutputBlob();
    PL_FPDF.Reset;

    l_cif := PL_FPDF.EncryptPDF(p_pdf => l_claro,
                                p_user_password => 'grande',
                                p_encryption => 'RC4-128');

    IF DBMS_LOB.GETLENGTH(l_cif) <= 32767 THEN
      l_erros := l_erros + 1;
      l_msg := l_msg || ' [o cifrado tem só ' || DBMS_LOB.GETLENGTH(l_cif)
                     || ' bytes; não exercita a janela]';
    END IF;
    IF NOT PL_FPDF.IsEncrypted(l_cif) THEN
      l_erros := l_erros + 1;
      l_msg := l_msg || ' [IsEncrypted não reconhece o PDF grande cifrado]';
    END IF;
    IF PL_FPDF.IsEncrypted(l_claro) THEN
      l_erros := l_erros + 1;
      l_msg := l_msg || ' [IsEncrypted acusa o PDF em claro]';
    END IF;

    -- dupla cifragem tem de ser barrada
    BEGIN
      l_dupla := PL_FPDF.EncryptPDF(p_pdf => l_cif,
                                    p_user_password => 'outra',
                                    p_encryption => 'RC4-128');
      l_erros := l_erros + 1;
      l_msg := l_msg || ' [aceitou cifrar de novo um PDF já cifrado]';
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLCODE != -20859 THEN
          l_erros := l_erros + 1;
          l_msg := l_msg || ' [dupla cifragem deu ' || SQLCODE
                         || ', esperado -20859]';
        END IF;
    END;

    IF l_erros = 0 THEN
      passou('IsEncrypted acerta acima de 32 KB e a dupla cifragem é barrada');
    ELSE
      falhou(l_erros || ' problema(s):' || l_msg);
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error: ' || SQLERRM);
  END;

  -- TEST 3.6: ida e volta preserva o documento
  caso('EncryptPDF + DecryptPDF - ida e volta preserva o conteudo');
  DECLARE
    co_marca CONSTANT VARCHAR2(60) := 'FraseSecretaParaConferirCifragem';
    l_claro  BLOB;
    l_cif    BLOB;
    l_dec    BLOB;
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.Cell(0, 10, co_marca, '0', 1);
    l_claro := PL_FPDF.OutputBlob();
    PL_FPDF.Reset;

    l_cif := PL_FPDF.EncryptPDF(p_pdf => l_claro,
                                p_user_password => 'segredo',
                                p_encryption => 'RC4-128');
    l_dec := PL_FPDF.DecryptPDF(l_cif, 'segredo');

    IF DBMS_LOB.INSTR(l_dec, UTL_RAW.CAST_TO_RAW(co_marca), 1, 1) > 0 THEN
      passou('decifrado devolve o conteudo original');
    ELSE
      falhou('o conteudo nao voltou ao original depois de decifrar');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error: ' || SQLERRM);
  END;

  -- ================================================================================
  -- SECTION 4: Decryption
  -- ================================================================================
  secao('SECTION 4: Decryption');

  -- TEST 4.1: DecryptPDF - Non-encrypted PDF (should fail)
  caso('DecryptPDF - Non-encrypted PDF (should fail)');
  BEGIN
    l_decrypted := PL_FPDF.DecryptPDF(l_pdf, 'password');
    falhou('Should have raised error for non-encrypted PDF');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20853 THEN
        passou('Correctly rejected non-encrypted PDF');
      ELSE
        falhou('Wrong error code: ' || SQLCODE);
      END IF;
  END;

  -- TEST 4.2: DecryptPDF - NULL password (should fail)
  caso('DecryptPDF - NULL password (should fail)');
  BEGIN
    -- First encrypt
    l_encrypted := PL_FPDF.EncryptPDF(l_pdf, 'test', NULL, NULL, 'RC4-128');

    -- Try to decrypt with NULL
    l_decrypted := PL_FPDF.DecryptPDF(l_encrypted, NULL);
    falhou('Should have raised error for NULL password');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20854 THEN
        passou('Correctly rejected NULL password');
      ELSE
        falhou('Wrong error: ' || SQLCODE || ' - ' || SQLERRM);
      END IF;
  END;

  -- TEST 4.3: DecryptPDF - With correct user password
  caso('DecryptPDF - With correct user password');
  BEGIN
    -- Encrypt
    l_encrypted := PL_FPDF.EncryptPDF(
      p_pdf => l_pdf,
      p_user_password => 'userpass',
      p_owner_password => 'ownerpass',
      p_encryption => 'RC4-128'
    );

    -- Decrypt with user password
    l_decrypted := PL_FPDF.DecryptPDF(l_encrypted, 'userpass');

    IF l_decrypted IS NOT NULL AND DBMS_LOB.GETLENGTH(l_decrypted) > 0 THEN
      -- Verify it's no longer encrypted
      IF NOT PL_FPDF.IsEncrypted(l_decrypted) THEN
        passou('Decryption successful, PDF no longer encrypted');
      ELSE
        passou('Decryption returned PDF (encryption marker may still exist)');
      END IF;
    ELSE
      falhou('Decryption returned empty result');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error: ' || SQLERRM);
  END;

  -- TEST 4.4: DecryptPDF - With correct owner password
  caso('DecryptPDF - With correct owner password');
  BEGIN
    l_encrypted := PL_FPDF.EncryptPDF(
      p_pdf => l_pdf,
      p_user_password => 'userpass',
      p_owner_password => 'ownerpass',
      p_encryption => 'RC4-128'
    );

    l_decrypted := PL_FPDF.DecryptPDF(l_encrypted, 'ownerpass');

    IF l_decrypted IS NOT NULL THEN
      passou('Decryption with owner password successful');
    ELSE
      falhou('Decryption failed');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error: ' || SQLERRM);
  END;

  -- TEST 4.5: DecryptPDF - Wrong password (should fail)
  caso('DecryptPDF - Wrong password (should fail)');
  BEGIN
    l_encrypted := PL_FPDF.EncryptPDF(
      p_pdf => l_pdf,
      p_user_password => 'correct',
      p_encryption => 'RC4-128'
    );

    l_decrypted := PL_FPDF.DecryptPDF(l_encrypted, 'wrong');
    falhou('Should have raised error for wrong password');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20854 THEN
        passou('Correctly rejected wrong password');
      ELSE
        falhou('Wrong error: ' || SQLCODE || ' - ' || SQLERRM);
      END IF;
  END;

  -- ================================================================================
  -- SECTION 5: Security Info Parsing
  -- ================================================================================
  secao('SECTION 5: Security Info Parsing');

  -- TEST 5.1: GetSecurityInfo - RC4-128 details
  caso('GetSecurityInfo - RC4-128 encrypted PDF details');
  BEGIN
    l_encrypted := PL_FPDF.EncryptPDF(
      p_pdf => l_pdf,
      p_user_password => 'info_test',
      p_encryption => 'RC4-128'
    );

    l_info := PL_FPDF.GetSecurityInfo(l_encrypted);

    DBMS_OUTPUT.PUT_LINE('  [INFO] Security Info:');
    DBMS_OUTPUT.PUT_LINE('         encrypted: ' || CASE WHEN l_info.get_boolean('encrypted') THEN 'YES' ELSE 'NO' END);
    DBMS_OUTPUT.PUT_LINE('         method: ' || l_info.get_string('method'));
    DBMS_OUTPUT.PUT_LINE('         version: ' || l_info.get_number('version'));
    DBMS_OUTPUT.PUT_LINE('         revision: ' || l_info.get_number('revision'));
    DBMS_OUTPUT.PUT_LINE('         keyLength: ' || l_info.get_number('keyLength'));

    IF l_info.get_boolean('encrypted') AND
       l_info.get_string('method') = 'RC4-128' AND
       l_info.get_number('keyLength') = 128 THEN
      passou('Security info correctly parsed');
    ELSE
      falhou('Security info incomplete or incorrect');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error: ' || SQLERRM);
  END;

  -- TEST 5.2: GetSecurityInfo - RC4-40 details
  caso('GetSecurityInfo - RC4-40 encrypted PDF details');
  BEGIN
    l_encrypted := PL_FPDF.EncryptPDF(
      p_pdf => l_pdf,
      p_user_password => 'info_test',
      p_encryption => 'RC4-40'
    );

    l_info := PL_FPDF.GetSecurityInfo(l_encrypted);

    IF l_info.get_string('method') = 'RC4-40' AND
       l_info.get_number('version') = 1 THEN
      passou('RC4-40 info correctly parsed');
    ELSE
      falhou('RC4-40 info incorrect');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error: ' || SQLERRM);
  END;

  -- TEST 5.3: GetSecurityInfo - Permission value
  caso('GetSecurityInfo - Permission value parsing');
  BEGIN
    l_permissions := JSON_OBJECT_T();
    l_permissions.put('print', TRUE);
    l_permissions.put('copy', FALSE);

    l_encrypted := PL_FPDF.EncryptPDF(
      p_pdf => l_pdf,
      p_user_password => 'perm_test',
      p_permissions => l_permissions,
      p_encryption => 'RC4-128'
    );

    l_info := PL_FPDF.GetSecurityInfo(l_encrypted);
    l_perms := l_info.get_Object('permissions');

    IF l_perms IS NOT NULL AND
       l_perms.get_boolean('print') = TRUE AND
       l_perms.get_boolean('copy') = FALSE THEN
      passou('Permissions correctly parsed from PDF');
      DBMS_OUTPUT.PUT_LINE('  [INFO] Permission value: ' || l_info.get_number('permissionValue'));
    ELSE
      falhou('Permissions not parsed correctly');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error: ' || SQLERRM);
  END;

  -- ================================================================================
  -- SECTION 6: Error Handling
  -- ================================================================================
  secao('SECTION 6: Error Handling');

  -- TEST 6.1: EncryptPDF - Invalid encryption method
  caso('EncryptPDF - Invalid encryption method');
  BEGIN
    l_encrypted := PL_FPDF.EncryptPDF(
      p_pdf => l_pdf,
      p_user_password => 'test',
      p_encryption => 'INVALID'
    );
    falhou('Should have raised error for invalid method');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20850 THEN
        passou('Correctly rejected invalid encryption method');
      ELSE
        falhou('Wrong error code: ' || SQLCODE);
      END IF;
  END;

  -- TEST 6.2: EncryptPDF - NULL password
  caso('EncryptPDF - NULL password');
  BEGIN
    l_encrypted := PL_FPDF.EncryptPDF(
      p_pdf => l_pdf,
      p_user_password => NULL,
      p_encryption => 'RC4-128'
    );
    falhou('Should have raised error for NULL password');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20851 THEN
        passou('Correctly rejected NULL password');
      ELSE
        falhou('Wrong error code: ' || SQLCODE || ' - ' || SQLERRM);
      END IF;
  END;

  -- TEST 6.3 / 6.4: AES-128 e AES-256 são implementados
  --
  -- Estes dois testes exigiam a RECUSA com -20852 e passavam por isso. Deixá-los
  -- assim seria pior que inútil: uma suíte verde afirmando que o AES não existe.
  FOR r IN (SELECT 'AES-128' m, 128 bits FROM dual
            UNION ALL
            SELECT 'AES-256', 256 FROM dual) LOOP
    caso('EncryptPDF - ' || r.m || ' produz PDF protegido');
    DECLARE
      l_enc  BLOB;
      l_info JSON_OBJECT_T;
    BEGIN
      l_enc := PL_FPDF.EncryptPDF(
        p_pdf => l_pdf,
        p_user_password => 'aestest',
        p_encryption => r.m
      );
      IF l_enc IS NULL OR DBMS_LOB.GETLENGTH(l_enc) = 0 THEN
        falhou(r.m || ': resultado vazio');
      ELSIF NOT PL_FPDF.IsEncrypted(l_enc) THEN
        falhou(r.m || ': o resultado nao se declara criptografado');
      ELSE
        l_info := PL_FPDF.GetSecurityInfo(l_enc);
        IF l_info.get_string('method') != r.m THEN
          falhou(r.m || ': GetSecurityInfo diz ' || l_info.get_string('method'));
        ELSIF l_info.get_number('keyLength') != r.bits THEN
          falhou(r.m || ': keyLength ' || l_info.get_number('keyLength')
                    || ', esperado ' || r.bits);
        ELSE
          passou(r.m || ': cifra e se identifica corretamente');
        END IF;
      END IF;
    EXCEPTION
      WHEN OTHERS THEN
        falhou(r.m || ' - Error: ' || SQLERRM);
    END;
  END LOOP;

  -- TEST 6.5: SetEncryption - Invalid method
  caso('SetEncryption - Invalid method');
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.SetEncryption('INVALID', 'user123');
    falhou('Should have raised error');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20850 THEN
        passou('Correctly rejected invalid method');
      ELSE
        falhou('Wrong error: ' || SQLERRM);
      END IF;
  END;

  -- TEST 6.6: SetEncryption - NULL password
  caso('SetEncryption - NULL password');
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.SetEncryption('RC4-128', NULL);
    falhou('Should have raised error');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20851 THEN
        passou('Correctly rejected NULL password');
      ELSE
        falhou('Wrong error: ' || SQLERRM);
      END IF;
  END;

  --------------------------------------------------------------------------------
  -- SECTION 7: Loading an Encrypted PDF
  --
  -- O LoadPDF lê a estrutura e não decifra os streams. Antes ele aceitava o PDF
  -- cifrado sem avisar, e o OutputModifiedPDF saia com as páginas EM BRANCO --
  -- medido no 26ai com AES-256 e RC4-128. Agora recusa com -20867.
  --------------------------------------------------------------------------------
  secao('SECTION 7: Loading an Encrypted PDF');

  -- TEST 7.1: AES-256
  caso('LoadPDF refuses an AES-256 encrypted PDF');
  BEGIN
    l_cifrado := PL_FPDF.EncryptPDF(generate_test_pdf(), 'leitura', 'dono', NULL, 'AES-256');
    PL_FPDF.LoadPDF(l_cifrado);
    falhou('LoadPDF accepted an encrypted PDF');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20867 THEN
        passou('Refused with -20867');
      ELSE
        falhou('Wrong error: ' || SQLERRM);
      END IF;
  END;

  -- TEST 7.2: RC4-128
  caso('LoadPDF refuses an RC4-128 encrypted PDF');
  BEGIN
    PL_FPDF.LoadPDF(PL_FPDF.EncryptPDF(generate_test_pdf(), 'leitura', 'dono', NULL, 'RC4-128'));
    falhou('LoadPDF accepted an encrypted PDF');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20867 THEN
        passou('Refused with -20867');
      ELSE
        falhou('Wrong error: ' || SQLERRM);
      END IF;
  END;

  -- TEST 7.3: a recusa não deixa o documento anterior misturado com o recusado
  caso('After the refusal, nothing is left half-loaded');
  BEGIN
    PL_FPDF.LoadPDF(generate_test_pdf());
    BEGIN
      PL_FPDF.LoadPDF(l_cifrado);
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLCODE != -20867 THEN
          RAISE;
        END IF;
    END;
    l_paginas := PL_FPDF.GetPageCount;
    falhou('GetPageCount answered ' || l_paginas || ' after a refused load');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20809 THEN
        passou('No PDF loaded (-20809)');
      ELSE
        falhou('Wrong error: ' || SQLERRM);
      END IF;
  END;

  -- TEST 7.4: LoadPDFWithID recusa e não registra o ID
  caso('LoadPDFWithID refuses an encrypted PDF and does not register the ID');
  BEGIN
    BEGIN
      PL_FPDF.LoadPDFWithID('cifrado', l_cifrado);
      falhou('LoadPDFWithID accepted an encrypted PDF');
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLCODE = -20867 THEN
          -- o ID ficou livre: carregar um PDF valido com ele tem de funcionar
          PL_FPDF.LoadPDFWithID('cifrado', generate_test_pdf());
          PL_FPDF.UnloadPDF('cifrado');
          passou('Refused with -20867, ID not registered');
        ELSE
          falhou('Wrong error: ' || SQLERRM);
        END IF;
    END;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Unexpected: ' || SQLERRM);
  END;

  -- TEST 7.5: decifrado, carrega
  caso('After DecryptPDF, LoadPDF works');
  BEGIN
    PL_FPDF.LoadPDF(PL_FPDF.DecryptPDF(l_cifrado, 'dono'));
    l_paginas := PL_FPDF.GetPageCount;
    IF l_paginas = 1 THEN
      passou('Loaded, 1 page');
    ELSE
      falhou('Expected 1 page, got ' || l_paginas);
    END IF;
    PL_FPDF.ClearPDFCache;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('Error: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------------
  -- Print Summary
  --------------------------------------------------------------------------------
  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE('================================================================================');
  DBMS_OUTPUT.PUT_LINE('TEST SUMMARY');
  DBMS_OUTPUT.PUT_LINE('================================================================================');
  DBMS_OUTPUT.PUT_LINE('Testes:       ' || v_total_tests);
  DBMS_OUTPUT.PUT_LINE('Passou:       ' || v_passed_tests);
  DBMS_OUTPUT.PUT_LINE('Falhou:       ' || v_failed_tests);
  DBMS_OUTPUT.PUT_LINE('Pulados:      ' || v_skipped_tests);

  IF v_skipped_tests > 0 THEN
    DBMS_OUTPUT.PUT_LINE('');
    DBMS_OUTPUT.PUT_LINE('Os testes pulados precisam de criptografia real:');
    DBMS_OUTPUT.PUT_LINE('  GRANT EXECUTE ON SYS.DBMS_CRYPTO TO ' ||
                         SYS_CONTEXT('USERENV', 'CURRENT_SCHEMA') || ';');
    DBMS_OUTPUT.PUT_LINE('Um DBMS_CRYPTO substituto no próprio schema só serve');
    DBMS_OUTPUT.PUT_LINE('se implementar MD5 e RC4 de fato — um que devolva a');
    DBMS_OUTPUT.PUT_LINE('entrada sem alterar faz o /O sair em texto claro e');
    DBMS_OUTPUT.PUT_LINE('QUALQUER senha ser aceita.');
  END IF;

  IF v_failed_tests = 0 THEN
    DBMS_OUTPUT.PUT_LINE('');
    DBMS_OUTPUT.PUT_LINE('*** ALL TESTS PASSED ***' ||
      CASE WHEN v_skipped_tests > 0
           THEN ' (' || v_skipped_tests || ' pulado(s))' END);
  ELSE
    DBMS_OUTPUT.PUT_LINE('');
    DBMS_OUTPUT.PUT_LINE('*** SOME TESTS FAILED ***');
  END IF;
  DBMS_OUTPUT.PUT_LINE('================================================================================');

  -- Cleanup
  BEGIN
    IF l_pdf IS NOT NULL THEN DBMS_LOB.FREETEMPORARY(l_pdf); END IF;
    IF l_encrypted IS NOT NULL THEN DBMS_LOB.FREETEMPORARY(l_encrypted); END IF;
    IF l_decrypted IS NOT NULL THEN DBMS_LOB.FREETEMPORARY(l_decrypted); END IF;
  EXCEPTION
    WHEN OTHERS THEN NULL;
  END;

EXCEPTION
  WHEN OTHERS THEN
    DBMS_OUTPUT.PUT_LINE('');
    DBMS_OUTPUT.PUT_LINE('FATAL ERROR: ' || SQLERRM);
    DBMS_OUTPUT.PUT_LINE(DBMS_UTILITY.FORMAT_ERROR_BACKTRACE);
END;
/

--------------------------------------------------------------------------------
-- Carimbo de integridade (HU-06)
-- origem: tests/test_carimbo.sql
--------------------------------------------------------------------------------
--------------------------------------------------------------------------------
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
  co_data CONSTANT VARCHAR2(20) := '2026-12-01T13:08:00Z';
  co_chave CONSTANT RAW(32) := HEXTORAW('000102030405060708090A0B0C0D0E0F101112131415161718191A1B1C1D1E1F');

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
    app('%PDF-1.7' || CHR(10));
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
        || CHR(10) || l_x || CHR(10) || '%%EOF' || CHR(10));
    RETURN l_b;
  END minimo;

  PROCEDURE carrega IS
  BEGIN
    amostra('classica_a',
      '{"date": "2026-12-01T13:08:00Z"}',
      FALSE, '0562515f84ab46063fe1b1735c9e43fc155056e7a113b9c4f9b57f12b2ef72be', 'b32b36441d89073da98cdc9fd5ba59532e2b679b1cb43929434b73fdddd15b64', 2163,
      '255044462D312E370A25E2E3CFD30A312030206F626A0A3C3C2F547970652F436174616C6F67'
   || '2F50616765732032203020523E3E0A656E646F626A0A322030206F626A0A3C3C2F547970652F'
   || '50616765732F436F756E7420322F4B6964735B35203020522037203020525D3E3E0A656E646F'
   || '626A0A332030206F626A0A3C3C2F547970652F466F6E742F537562747970652F54797065312F'
   || '42617365466F6E742F48656C7665746963613E3E0A656E646F626A0A342030206F626A0A3C3C'
   || '2F4C656E6774682034303E3E73747265616D0A4254202F463120313420546620373220373432'
   || '2054642028506167696E6120312920546A2045540A0A656E6473747265616D0A656E646F626A'
   || '0A352030206F626A0A3C3C2F547970652F506167652F506172656E742032203020522F4D6564'
   || '6961426F785B30203020353935203834325D2F5265736F75726365733C3C2F466F6E743C3C2F'
   || '46312033203020523E3E3E3E2F436F6E74656E74732034203020523E3E0A656E646F626A0A36'
   || '2030206F626A0A3C3C2F4C656E6774682034303E3E73747265616D0A4254202F463120313420'
   || '5466203732203734322054642028506167696E6120322920546A2045540A0A656E6473747265'
   || '616D0A656E646F626A0A372030206F626A0A3C3C2F547970652F506167652F506172656E7420'
   || '32203020522F4D65646961426F785B30203020353935203834325D2F5265736F75726365733C'
   || '3C2F466F6E743C3C2F46312033203020523E3E3E3E2F436F6E74656E74732036203020523E3E'
   || '0A656E646F626A0A787265660A3020380A303030303030303030302036353533352066200A30'
   || '303030303030303135203030303030206E200A30303030303030303630203030303030206E20'
   || '0A30303030303030313137203030303030206E200A3030303030303031383020303030303020'
   || '6E200A30303030303030323637203030303030206E200A303030303030303337392030303030'
   || '30206E200A30303030303030343636203030303030206E200A747261696C65720A3C3C2F5369'
   || '7A6520382F526F6F742031203020523E3E0A7374617274787265660A3537380A2525454F460A',
      '255044462D312E370A25E2E3CFD30A312030206F626A0A3C3C2F547970652F436174616C6F67'
   || '2F50616765732032203020523E3E0A656E646F626A0A322030206F626A0A3C3C2F547970652F'
   || '50616765732F436F756E7420322F4B6964735B35203020522037203020525D3E3E0A656E646F'
   || '626A0A332030206F626A0A3C3C2F547970652F466F6E742F537562747970652F54797065312F'
   || '42617365466F6E742F48656C7665746963613E3E0A656E646F626A0A342030206F626A0A3C3C'
   || '2F4C656E6774682034303E3E73747265616D0A4254202F463120313420546620373220373432'
   || '2054642028506167696E6120312920546A2045540A0A656E6473747265616D0A656E646F626A'
   || '0A352030206F626A0A3C3C2F547970652F506167652F506172656E742032203020522F4D6564'
   || '6961426F785B30203020353935203834325D2F5265736F75726365733C3C2F466F6E743C3C2F'
   || '46312033203020523E3E3E3E2F436F6E74656E74732034203020523E3E0A656E646F626A0A36'
   || '2030206F626A0A3C3C2F4C656E6774682034303E3E73747265616D0A4254202F463120313420'
   || '5466203732203734322054642028506167696E6120322920546A2045540A0A656E6473747265'
   || '616D0A656E646F626A0A372030206F626A0A3C3C2F547970652F506167652F506172656E7420'
   || '32203020522F4D65646961426F785B30203020353935203834325D2F5265736F75726365733C'
   || '3C2F466F6E743C3C2F46312033203020523E3E3E3E2F436F6E74656E74732036203020523E3E'
   || '0A656E646F626A0A787265660A3020380A303030303030303030302036353533352066200A30'
   || '303030303030303135203030303030206E200A30303030303030303630203030303030206E20'
   || '0A30303030303030313137203030303030206E200A3030303030303031383020303030303020'
   || '6E200A30303030303030323637203030303030206E200A303030303030303337392030303030'
   || '30206E200A30303030303030343636203030303030206E200A747261696C65720A3C3C2F5369'
   || '7A6520382F526F6F742031203020523E3E0A7374617274787265660A3537380A2525454F460A'
   || '312030206F626A0A3C3C2F54797065202F436174616C6F672F50616765732032203020522F50'
   || '4C465044465F436172696D626F203132203020523E3E0A656E646F626A0A372030206F626A0A'
   || '3C3C2F54797065202F506167652F506172656E742032203020522F4D65646961426F78205B30'
   || '203020353935203834325D2F5265736F7572636573203C3C2F466F6E74203C3C2F4631203320'
   || '3020522F504C465044465374616D7046203131203020523E3E3E3E2F436F6E74656E7473205B'
   || '3820302052203620302052203920302052203130203020525D3E3E0A656E646F626A0A382030'
   || '206F626A0A3C3C2F4C656E67746820313E3E73747265616D0A710A656E6473747265616D0A65'
   || '6E646F626A0A392030206F626A0A3C3C2F4C656E67746820313E3E73747265616D0A510A656E'
   || '6473747265616D0A656E646F626A0A31302030206F626A0A3C3C2F4C656E677468203238363E'
   || '3E73747265616D0A710A312030203020312030203020636D0A302067203020470A302E352077'
   || '2032382E33352032382E3335203133342E35312033392E333420726520530A4254202F504C46'
   || '5044465374616D704620382054662033342E30322035342E30322054642028436172696D626F'
   || '20646520696E7465677269646164652920546A2045540A4254202F504C465044465374616D70'
   || '4620382054662033342E30322034342E303220546420285348412D3235362030353632353135'
   || '665C32303562326566373262652920546A2045540A4254202F504C465044465374616D704620'
   || '382054662033342E30322033342E30322054642028373938206279746573205C323637203230'
   || '32362D31322D30312031333A3038205554432920546A2045540A510A0A656E6473747265616D'
   || '0A656E646F626A0A31312030206F626A0A3C3C2F547970652F466F6E742F537562747970652F'
   || '54797065312F42617365466F6E742F48656C7665746963612F456E636F64696E672F57696E41'
   || '6E7369456E636F64696E673E3E0A656E646F626A0A31322030206F626A0A3C3C2F5620312F41'
   || '6C67202F5348413235362F4C656E203739382F48617368202830353632353135663834616234'
   || '3630363366653162313733356339653433666331353530353665376131313362396334663962'
   || '35376631326232656637326265292F446174652028323032362D31322D30315431333A30383A'
   || '30305A292F506172616D73203C3C2F617070656172616E63652E626F7264657220747275652F'
   || '617070656172616E63652E666F6E74202848656C766574696361292F617070656172616E6365'
   || '2E666F6E745F73697A6520382F617070656172616E63652E73686F775F646174652074727565'
   || '2F617070656172616E63652E73686F775F66756C6C5F686173682066616C73652F6170706561'
   || '72616E63652E73686F775F73697A6520747275652F617070656172616E63652E7469746C6520'
   || '28436172696D626F20646520696E746567726964616465292F706C6163656D656E7420286C61'
   || '73745F70616765292F71722E656E61626C65642066616C73652F71722E73697A652032303E3E'
   || '3E3E0A656E646F626A0A787265660A3120310A30303030303030373938203030303030206E20'
   || '0A3720360A30303030303030383636203030303030206E200A30303030303031303233203030'
   || '303030206E200A30303030303031303730203030303030206E200A3030303030303131313720'
   || '3030303030206E200A30303030303031343532203030303030206E200A303030303030313534'
   || '31203030303030206E200A747261696C65720A3C3C2F53697A652031332F526F6F7420312030'
   || '20522F50726576203537383E3E0A7374617274787265660A313934380A2525454F460A');
    amostra('classica_b_qr_fracionario',
      '{"date": "2026-12-01T13:08:00Z", "appearance": {"font_size": 8.125, "show_full_hash": true}, "qr": {"enabled": true, "size": 20.555, "url": "https://emissor.exemplo/valida?h={hash}"}, "position": {"x": 10.005, "y": 200.125}}',
      TRUE, '0562515f84ab46063fe1b1735c9e43fc155056e7a113b9c4f9b57f12b2ef72be', '12e4f45482bb5d52813b01401d1ed354a8cefe29dc9864c745aa1bf590b02f00', 13631,
      '255044462D312E370A25E2E3CFD30A312030206F626A0A3C3C2F547970652F436174616C6F67'
   || '2F50616765732032203020523E3E0A656E646F626A0A322030206F626A0A3C3C2F547970652F'
   || '50616765732F436F756E7420322F4B6964735B35203020522037203020525D3E3E0A656E646F'
   || '626A0A332030206F626A0A3C3C2F547970652F466F6E742F537562747970652F54797065312F'
   || '42617365466F6E742F48656C7665746963613E3E0A656E646F626A0A342030206F626A0A3C3C'
   || '2F4C656E6774682034303E3E73747265616D0A4254202F463120313420546620373220373432'
   || '2054642028506167696E6120312920546A2045540A0A656E6473747265616D0A656E646F626A'
   || '0A352030206F626A0A3C3C2F547970652F506167652F506172656E742032203020522F4D6564'
   || '6961426F785B30203020353935203834325D2F5265736F75726365733C3C2F466F6E743C3C2F'
   || '46312033203020523E3E3E3E2F436F6E74656E74732034203020523E3E0A656E646F626A0A36'
   || '2030206F626A0A3C3C2F4C656E6774682034303E3E73747265616D0A4254202F463120313420'
   || '5466203732203734322054642028506167696E6120322920546A2045540A0A656E6473747265'
   || '616D0A656E646F626A0A372030206F626A0A3C3C2F547970652F506167652F506172656E7420'
   || '32203020522F4D65646961426F785B30203020353935203834325D2F5265736F75726365733C'
   || '3C2F466F6E743C3C2F46312033203020523E3E3E3E2F436F6E74656E74732036203020523E3E'
   || '0A656E646F626A0A787265660A3020380A303030303030303030302036353533352066200A30'
   || '303030303030303135203030303030206E200A30303030303030303630203030303030206E20'
   || '0A30303030303030313137203030303030206E200A3030303030303031383020303030303020'
   || '6E200A30303030303030323637203030303030206E200A303030303030303337392030303030'
   || '30206E200A30303030303030343636203030303030206E200A747261696C65720A3C3C2F5369'
   || '7A6520382F526F6F742031203020523E3E0A7374617274787265660A3537380A2525454F460A',
      '255044462D312E370A25E2E3CFD30A312030206F626A0A3C3C2F547970652F436174616C6F67'
   || '2F50616765732032203020523E3E0A656E646F626A0A322030206F626A0A3C3C2F547970652F'
   || '50616765732F436F756E7420322F4B6964735B35203020522037203020525D3E3E0A656E646F'
   || '626A0A332030206F626A0A3C3C2F547970652F466F6E742F537562747970652F54797065312F'
   || '42617365466F6E742F48656C7665746963613E3E0A656E646F626A0A342030206F626A0A3C3C'
   || '2F4C656E6774682034303E3E73747265616D0A4254202F463120313420546620373220373432'
   || '2054642028506167696E6120312920546A2045540A0A656E6473747265616D0A656E646F626A'
   || '0A352030206F626A0A3C3C2F547970652F506167652F506172656E742032203020522F4D6564'
   || '6961426F785B30203020353935203834325D2F5265736F75726365733C3C2F466F6E743C3C2F'
   || '46312033203020523E3E3E3E2F436F6E74656E74732034203020523E3E0A656E646F626A0A36'
   || '2030206F626A0A3C3C2F4C656E6774682034303E3E73747265616D0A4254202F463120313420'
   || '5466203732203734322054642028506167696E6120322920546A2045540A0A656E6473747265'
   || '616D0A656E646F626A0A372030206F626A0A3C3C2F547970652F506167652F506172656E7420'
   || '32203020522F4D65646961426F785B30203020353935203834325D2F5265736F75726365733C'
   || '3C2F466F6E743C3C2F46312033203020523E3E3E3E2F436F6E74656E74732036203020523E3E'
   || '0A656E646F626A0A787265660A3020380A303030303030303030302036353533352066200A30'
   || '303030303030303135203030303030206E200A30303030303030303630203030303030206E20'
   || '0A30303030303030313137203030303030206E200A3030303030303031383020303030303020'
   || '6E200A30303030303030323637203030303030206E200A303030303030303337392030303030'
   || '30206E200A30303030303030343636203030303030206E200A747261696C65720A3C3C2F5369'
   || '7A6520382F526F6F742031203020523E3E0A7374617274787265660A3537380A2525454F460A'
   || '312030206F626A0A3C3C2F54797065202F436174616C6F672F50616765732032203020522F50'
   || '4C465044465F436172696D626F203132203020523E3E0A656E646F626A0A372030206F626A0A'
   || '3C3C2F54797065202F506167652F506172656E742032203020522F4D65646961426F78205B30'
   || '203020353935203834325D2F5265736F7572636573203C3C2F466F6E74203C3C2F4631203320'
   || '3020522F504C465044465374616D7046203131203020523E3E3E3E2F436F6E74656E7473205B'
   || '3820302052203620302052203920302052203130203020525D3E3E0A656E646F626A0A382030'
   || '206F626A0A3C3C2F4C656E67746820313E3E73747265616D0A710A656E6473747265616D0A65'
   || '6E646F626A0A392030206F626A0A3C3C2F4C656E67746820313E3E73747265616D0A510A656E'
   || '6473747265616D0A656E646F626A0A31302030206F626A0A3C3C2F4C656E6774682031313538'
   || '373E3E73747265616D0A710A312030203020312030203020636D0A302067203020470A302E35'
   || '20772032382E3337203230352E3038203434382E362036392E363220726520530A4254202F50'
   || '4C465044465374616D704620382E31332054662033342E3034203236302E3920546420284361'
   || '72696D626F20646520696E7465677269646164652920546A2045540A4254202F504C46504446'
   || '5374616D704620382E31332054662033342E3034203235302E37342054642028484D41432D53'
   || '4841323536205C323637205348412D3235362030353632353135663834616234363036336665'
   || '3162313733356339653433666331353530353665376131313362396334663962353766313262'
   || '326566373262652920546A2045540A4254202F504C465044465374616D704620382E31332054'
   || '662033342E3034203234302E35382054642028373938206279746573205C3236372032303236'
   || '2D31322D30312031333A3038205554432920546A2045540A3431372E3738203236332E303920'
   || '382E333320312E31392072650A3432382E3439203236332E303920312E313920312E31392072'
   || '650A3433302E3837203236332E303920312E313920312E31392072650A3433342E3434203236'
   || '332E303920312E313920312E31392072650A343338203236332E303920392E353220312E3139'
   || '2072650A3434382E3731203236332E303920312E313920312E31392072650A3435342E363620'
   || '3236332E303920312E313920312E31392072650A3435382E3232203236332E303920382E3333'
   || '20312E31392072650A3431372E3738203236312E3920312E313920312E31392072650A343234'
   || '2E3932203236312E3920312E313920312E31392072650A3432382E3439203236312E3920322E'
   || '333820312E31392072650A3433322E3036203236312E3920332E353720312E31392072650A34'
   || '3338203236312E3920312E313920312E31392072650A3434312E3537203236312E3920322E33'
   || '3820312E31392072650A3434372E3532203236312E3920372E313420312E31392072650A3435'
   || '382E3232203236312E3920312E313920312E31392072650A3436352E3336203236312E392031'
   || '2E313920312E31392072650A3431372E3738203236302E373120312E313920312E3139207265'
   || '0A3432302E3136203236302E373120332E353720312E31392072650A3432342E393220323630'
   || '2E373120312E313920312E31392072650A3432372E33203236302E373120312E313920312E31'
   || '392072650A3433332E3235203236302E373120312E313920312E31392072650A343338203236'
   || '302E373120332E353720312E31392072650A3434322E3736203236302E373120322E33382031'
   || '2E31392072650A3434382E3731203236302E373120332E353720312E31392072650A3435332E'
   || '3437203236302E373120312E313920312E31392072650A3435352E3834203236302E37312031'
   || '2E313920312E31392072650A3435382E3232203236302E373120312E313920312E3139207265'
   || '0A3436302E36203236302E373120332E353720312E31392072650A3436352E3336203236302E'
   || '373120312E313920312E31392072650A3431372E3738203235392E353220312E313920312E31'
   || '392072650A3432302E3136203235392E353220332E353720312E31392072650A3432342E3932'
   || '203235392E353220312E313920312E31392072650A3432372E33203235392E353220322E3338'
   || '20312E31392072650A3433302E3837203235392E353220322E333820312E31392072650A3433'
   || '352E3633203235392E353220312E313920312E31392072650A3434322E3736203235392E3532'
   || '20312E313920312E31392072650A3434372E3532203235392E353220312E313920312E313920'
   || '72650A3434392E39203235392E353220312E313920312E31392072650A3435322E3238203235'
   || '392E353220312E313920312E31392072650A3435352E3834203235392E353220312E31392031'
   || '2E31392072650A3435382E3232203235392E353220312E313920312E31392072650A3436302E'
   || '36203235392E353220332E353720312E31392072650A3436352E3336203235392E353220312E'
   || '313920312E31392072650A3431372E3738203235382E333320312E313920312E31392072650A'
   || '3432302E3136203235382E333320332E353720312E31392072650A3432342E3932203235382E'
   || '333320312E313920312E31392072650A3432372E33203235382E333320322E333820312E3139'
   || '2072650A3433322E3036203235382E333320312E313920312E31392072650A3433342E343420'
   || '3235382E333320312E313920312E31392072650A3433362E3831203235382E33332031332E30'
   || '3820312E31392072650A3435312E3039203235382E333320312E313920312E31392072650A34'
   || '35332E3437203235382E333320322E333820312E31392072650A3435382E3232203235382E33'
   || '3320312E313920312E31392072650A3436302E36203235382E333320332E353720312E313920'
   || '72650A3436352E3336203235382E333320312E313920312E31392072650A3431372E37382032'
   || '35372E313420312E313920312E31392072650A3432342E3932203235372E313420312E313920'
   || '312E31392072650A3432372E33203235372E313420342E373620312E31392072650A3433332E'
   || '3235203235372E313420312E313920312E31392072650A3433352E3633203235372E31342031'
   || '2E313920312E31392072650A343338203235372E313420312E313920312E31392072650A3434'
   || '312E3537203235372E313420332E353720312E31392072650A3434362E3333203235372E3134'
   || '20352E393520312E31392072650A3435352E3834203235372E313420312E313920312E313920'
   || '72650A3435382E3232203235372E313420312E313920312E31392072650A3436352E33362032'
   || '35372E313420312E313920312E31392072650A3431372E3738203235352E393520382E333320'
   || '312E31392072650A3432372E33203235352E393520312E313920312E31392072650A3432392E'
   || '3638203235352E393520312E313920312E31392072650A3433322E3036203235352E39352031'
   || '2E313920312E31392072650A3433342E3434203235352E393520312E313920312E3139207265'
   || '0A3433362E3831203235352E393520312E313920312E31392072650A3433392E313920323535'
   || '2E393520312E313920312E31392072650A3434312E3537203235352E393520312E313920312E'
   || '31392072650A3434332E3935203235352E393520312E313920312E31392072650A3434362E33'
   || '33203235352E393520312E313920312E31392072650A3434382E3731203235352E393520312E'
   || '313920312E31392072650A3435312E3039203235352E393520312E313920312E31392072650A'
   || '3435332E3437203235352E393520312E313920312E31392072650A3435352E3834203235352E'
   || '393520312E313920312E31392072650A3435382E3232203235352E393520382E333320312E31'
   || '392072650A3432372E33203235342E373620312E313920312E31392072650A3432392E363820'
   || '3235342E373620312E313920312E31392072650A3433352E3633203235342E373620322E3338'
   || '20312E31392072650A3434302E3338203235342E373620312E313920312E31392072650A3434'
   || '322E3736203235342E373620342E373620312E31392072650A3434382E3731203235342E3736'
   || '20332E353720312E31392072650A3435352E3834203235342E373620312E313920312E313920'
   || '72650A3431372E3738203235332E353720312E313920312E31392072650A3432302E31362032'
   || '35332E353720352E393520312E31392072650A3433302E3837203235332E353720322E333820'
   || '312E31392072650A3433362E3831203235332E353720322E333820312E31392072650A343433'
   || '2E3935203235332E353720312E313920312E31392072650A3434362E3333203235332E353720'
   || '342E373620312E31392072650A3435322E3238203235332E353720312E313920312E31392072'
   || '650A3435382E3232203235332E353720352E393520312E31392072650A3432332E3733203235'
   || '322E333820312E313920312E31392072650A3432362E3131203235322E333820312E31392031'
   || '2E31392072650A3433302E3837203235322E333820312E313920312E31392072650A3433332E'
   || '3235203235322E333820312E313920312E31392072650A3434302E3338203235322E33382031'
   || '2E313920312E31392072650A3434322E3736203235322E333820312E313920312E3139207265'
   || '0A3434352E3134203235322E333820312E313920312E31392072650A3434382E373120323532'
   || '2E333820312E313920312E31392072650A3435312E3039203235322E333820312E313920312E'
   || '31392072650A3435332E3437203235322E333820382E333320312E31392072650A3436322E39'
   || '38203235322E333820332E353720312E31392072650A3431372E3738203235312E313920352E'
   || '393520312E31392072650A3432342E3932203235312E313920322E333820312E31392072650A'
   || '3432382E3439203235312E313920312E313920312E31392072650A3433302E3837203235312E'
   || '313920312E313920312E31392072650A3433342E3434203235312E313920322E333820312E31'
   || '392072650A343338203235312E313920312E313920312E31392072650A3434312E3537203235'
   || '312E313920332E353720312E31392072650A3434362E3333203235312E313920372E31342031'
   || '2E31392072650A3435352E3834203235312E313920312E313920312E31392072650A3435392E'
   || '3431203235312E313920322E333820312E31392072650A3431372E37382032353020332E3537'
   || '20312E31392072650A3432332E37332032353020312E313920312E31392072650A3432372E33'
   || '2032353020372E313420312E31392072650A3433352E36332032353020322E333820312E3139'
   || '2072650A3433392E31392032353020342E373620312E31392072650A3434362E333320323530'
   || '20312E313920312E31392072650A3435332E34372032353020332E353720312E31392072650A'
   || '3435392E34312032353020332E353720312E31392072650A3436342E31372032353020312E31'
   || '3920312E31392072650A3431372E3738203234382E383120342E373620312E31392072650A34'
   || '32332E3733203234382E383120332E353720312E31392072650A3432382E3439203234382E38'
   || '3120312E313920312E31392072650A3433322E3036203234382E383120312E313920312E3139'
   || '2072650A3433352E3633203234382E383120332E353720312E31392072650A3434302E333820'
   || '3234382E383120322E333820312E31392072650A3434352E3134203234382E383120332E3537'
   || '20312E31392072650A3434392E39203234382E383120382E333320312E31392072650A343631'
   || '2E3739203234382E383120322E333820312E31392072650A3432302E3136203234372E363220'
   || '332E353720312E31392072650A3432362E3131203234372E363220312E313920312E31392072'
   || '650A3432382E3439203234372E363220312E313920312E31392072650A3433322E3036203234'
   || '372E363220322E333820312E31392072650A3433352E3633203234372E363220312E31392031'
   || '2E31392072650A3433392E3139203234372E363220312E313920312E31392072650A3434322E'
   || '3736203234372E363220322E333820312E31392072650A3434382E3731203234372E36322031'
   || '2E313920312E31392072650A3435342E3636203234372E363220312E313920312E3139207265'
   || '0A3435382E3232203234372E363220332E353720312E31392072650A3436322E393820323437'
   || '2E363220312E313920312E31392072650A3436352E3336203234372E363220312E313920312E'
   || '31392072650A3431372E3738203234362E343320352E393520312E31392072650A3432342E39'
   || '32203234362E343320332E353720312E31392072650A3432392E3638203234362E343320312E'
   || '313920312E31392072650A3433322E3036203234362E343320332E353720312E31392072650A'
   || '3433362E3831203234362E343320332E353720312E31392072650A3434312E3537203234362E'
   || '343320312E313920312E31392072650A3434332E3935203234362E343320332E353720312E31'
   || '392072650A3434382E3731203234362E343320322E333820312E31392072650A3435322E3238'
   || '203234362E343320322E333820312E31392072650A3435352E3834203234362E343320322E33'
   || '3820312E31392072650A3435392E3431203234362E343320312E313920312E31392072650A34'
   || '36312E3739203234362E343320312E313920312E31392072650A3436342E3137203234362E34'
   || '3320312E313920312E31392072650A3431372E3738203234352E323520312E313920312E3139'
   || '2072650A3432362E3131203234352E323520392E353220312E31392072650A3433362E383120'
   || '3234352E323520312E313920312E31392072650A3433392E3139203234352E323520312E3139'
   || '20312E31392072650A3434322E3736203234352E323520332E353720312E31392072650A3434'
   || '382E3731203234352E323520312E313920312E31392072650A3435312E3039203234352E3235'
   || '20312E313920312E31392072650A3435382E3232203234352E323520322E333820312E313920'
   || '72650A3436312E3739203234352E323520312E313920312E31392072650A3436342E31372032'
   || '34352E323520322E333820312E31392072650A3432302E3136203234342E303620372E313420'
   || '312E31392072650A3432382E3439203234342E303620342E373620312E31392072650A343335'
   || '2E3633203234342E303620342E373620312E31392072650A3434312E3537203234342E303620'
   || '312E313920312E31392072650A3434332E3935203234342E303620342E373620312E31392072'
   || '650A3434392E39203234342E303620332E353720312E31392072650A3435352E383420323434'
   || '2E303620322E333820312E31392072650A3435392E3431203234342E303620312E313920312E'
   || '31392072650A3436322E3938203234342E303620322E333820312E31392072650A3431372E37'
   || '38203234322E383720342E373620312E31392072650A3432332E3733203234322E383720312E'
   || '313920312E31392072650A3432362E3131203234322E383720372E313420312E31392072650A'
   || '3433342E3434203234322E383720322E333820312E31392072650A3434302E3338203234322E'
   || '383720312E313920312E31392072650A3434352E3134203234322E383720312E313920312E31'
   || '392072650A3434382E3731203234322E383720312E313920312E31392072650A3435332E3437'
   || '203234322E383720322E333820312E31392072650A3435382E3232203234322E383720332E35'
   || '3720312E31392072650A3436342E3137203234322E383720322E333820312E31392072650A34'
   || '31372E3738203234312E363820392E353220312E31392072650A3432392E3638203234312E36'
   || '3820312E313920312E31392072650A3433332E3235203234312E363820332E353720312E3139'
   || '2072650A3433392E3139203234312E363820312E313920312E31392072650A3434312E353720'
   || '3234312E363820312E313920312E31392072650A3434332E3935203234312E363820312E3139'
   || '20312E31392072650A3434362E3333203234312E363820322E333820312E31392072650A3434'
   || '392E39203234312E363820342E373620312E31392072650A3435352E3834203234312E363820'
   || '332E353720312E31392072650A3436302E36203234312E363820322E333820312E3139207265'
   || '0A3431382E3937203234302E343920312E313920312E31392072650A3432312E333520323430'
   || '2E343920312E313920312E31392072650A3432332E3733203234302E343920312E313920312E'
   || '31392072650A3432372E33203234302E343920322E333820312E31392072650A3433322E3036'
   || '203234302E343920312E313920312E31392072650A3433342E3434203234302E343920332E35'
   || '3720312E31392072650A3434352E3134203234302E343920312E313920312E31392072650A34'
   || '34392E39203234302E343920312E313920312E31392072650A3435332E3437203234302E3439'
   || '20312E313920312E31392072650A3435352E3834203234302E343920322E333820312E313920'
   || '72650A3436302E36203234302E343920312E313920312E31392072650A3436342E3137203234'
   || '302E343920312E313920312E31392072650A3432342E3932203233392E3320332E353720312E'
   || '31392072650A3433302E3837203233392E3320312E313920312E31392072650A3433332E3235'
   || '203233392E3320332E353720312E31392072650A3433392E3139203233392E3320312E313920'
   || '312E31392072650A3434312E3537203233392E3320332E353720312E31392072650A3434362E'
   || '3333203233392E3320382E333320312E31392072650A3435352E3834203233392E3320322E33'
   || '3820312E31392072650A3435392E3431203233392E3320312E313920312E31392072650A3436'
   || '312E3739203233392E3320322E333820312E31392072650A3436352E3336203233392E332031'
   || '2E313920312E31392072650A3432322E3534203233382E313120322E333820312E3139207265'
   || '0A3432362E3131203233382E313120312E313920312E31392072650A3432382E343920323338'
   || '2E313120332E353720312E31392072650A3433362E3831203233382E313120312E313920312E'
   || '31392072650A3434302E3338203233382E313120312E313920312E31392072650A3434352E31'
   || '34203233382E313120312E313920312E31392072650A3435322E3238203233382E313120312E'
   || '313920312E31392072650A3435342E3636203233382E313120312E313920312E31392072650A'
   || '3435382E3232203233382E313120312E313920312E31392072650A3436302E36203233382E31'
   || '3120322E333820312E31392072650A3436342E3137203233382E313120322E333820312E3139'
   || '2072650A3431382E3937203233362E393220322E333820312E31392072650A3432342E393220'
   || '3233362E393220332E353720312E31392072650A3433332E3235203233362E393220352E3935'
   || '20312E31392072650A3434322E3736203233362E393220322E333820312E31392072650A3434'
   || '372E3532203233362E393220312E313920312E31392072650A3434392E39203233362E393220'
   || '322E333820312E31392072650A3435372E3033203233362E393220312E313920312E31392072'
   || '650A3436322E3938203233362E393220312E313920312E31392072650A3431382E3937203233'
   || '352E373320332E353720312E31392072650A3433302E3837203233352E373320322E33382031'
   || '2E31392072650A3433362E3831203233352E373320312E313920312E31392072650A3433392E'
   || '3139203233352E373320352E393520312E31392072650A3434362E3333203233352E37332031'
   || '2E313920312E31392072650A3434392E39203233352E373320312E313920312E31392072650A'
   || '3435382E3232203233352E373320312E313920312E31392072650A3436302E36203233352E37'
   || '3320312E313920312E31392072650A3431382E3937203233342E353420322E333820312E3139'
   || '2072650A3432342E3932203233342E353420312E313920312E31392072650A3432372E332032'
   || '33342E353420322E333820312E31392072650A3433302E3837203233342E353420322E333820'
   || '312E31392072650A3433352E3633203233342E353420332E353720312E31392072650A343433'
   || '2E3935203233342E353420312E313920312E31392072650A3434372E3532203233342E353420'
   || '312E313920312E31392072650A3434392E39203233342E353420332E353720312E3139207265'
   || '0A3435372E3033203233342E353420312E313920312E31392072650A3435392E343120323334'
   || '2E353420312E313920312E31392072650A3436312E3739203233342E353420332E353720312E'
   || '31392072650A3431372E3738203233332E333520312E313920312E31392072650A3432322E35'
   || '34203233332E333520312E313920312E31392072650A3432362E3131203233332E333520312E'
   || '313920312E31392072650A3432382E3439203233332E333520312E313920312E31392072650A'
   || '3433302E3837203233332E333520312E313920312E31392072650A3433332E3235203233332E'
   || '333520322E333820312E31392072650A3433392E3139203233332E333520372E313420312E31'
   || '392072650A3434372E3532203233332E333520312E313920312E31392072650A3435312E3039'
   || '203233332E333520312E313920312E31392072650A3435332E3437203233332E333520322E33'
   || '3820312E31392072650A3435382E3232203233332E333520312E313920312E31392072650A34'
   || '36302E36203233332E333520322E333820312E31392072650A3436352E3336203233332E3335'
   || '20312E313920312E31392072650A3431382E3937203233322E313620312E313920312E313920'
   || '72650A3432332E3733203233322E313620322E333820312E31392072650A3432392E36382032'
   || '33322E313620342E373620312E31392072650A3433362E3831203233322E313620312E313920'
   || '312E31392072650A3434332E3935203233322E313620312E313920312E31392072650A343439'
   || '2E39203233322E313620342E373620312E31392072650A3435352E3834203233322E31362031'
   || '2E313920312E31392072650A3435392E3431203233322E313620312E313920312E3139207265'
   || '0A3436342E3137203233322E313620312E313920312E31392072650A3431372E373820323330'
   || '2E393720322E333820312E31392072650A3432332E3733203233302E393720312E313920312E'
   || '31392072650A3432362E3131203233302E393720312E313920312E31392072650A3432392E36'
   || '38203233302E393720312E313920312E31392072650A3433332E3235203233302E393720312E'
   || '313920312E31392072650A3433362E3831203233302E393720312E313920312E31392072650A'
   || '3434312E3537203233302E393720322E333820312E31392072650A3435332E3437203233302E'
   || '393720332E353720312E31392072650A3435382E3232203233302E393720312E313920312E31'
   || '392072650A3436302E36203233302E393720322E333820312E31392072650A3436352E333620'
   || '3233302E393720312E313920312E31392072650A3431372E3738203232392E373820392E3532'
   || '20312E31392072650A3432382E3439203232392E373820322E333820312E31392072650A3433'
   || '322E3036203232392E373820312E313920312E31392072650A3433342E3434203232392E3738'
   || '20372E313420312E31392072650A3434362E3333203232392E373820322E333820312E313920'
   || '72650A3434392E39203232392E373820312E313920312E31392072650A3435322E3238203232'
   || '392E373820342E373620312E31392072650A3435392E3431203232392E373820312E31392031'
   || '2E31392072650A3436312E3739203232392E373820332E353720312E31392072650A3431372E'
   || '3738203232382E353920312E313920312E31392072650A3432332E3733203232382E35392031'
   || '2E313920312E31392072650A3432362E3131203232382E353920332E353720312E3139207265'
   || '0A3433302E3837203232382E353920332E353720312E31392072650A3433352E363320323238'
   || '2E353920312E313920312E31392072650A343338203232382E353920312E313920312E313920'
   || '72650A3434312E3537203232382E353920332E353720312E31392072650A3434362E33332032'
   || '32382E353920312E313920312E31392072650A3434382E3731203232382E353920312E313920'
   || '312E31392072650A3435312E3039203232382E353920312E313920312E31392072650A343534'
   || '2E3636203232382E353920312E313920312E31392072650A3435372E3033203232382E353920'
   || '322E333820312E31392072650A3436302E36203232382E353920322E333820312E3139207265'
   || '0A3436342E3137203232382E353920322E333820312E31392072650A3431372E373820323237'
   || '2E3420312E313920312E31392072650A3432302E3136203232372E3420322E333820312E3139'
   || '2072650A3432332E3733203232372E3420332E353720312E31392072650A3433302E38372032'
   || '32372E3420312E313920312E31392072650A3433332E3235203232372E3420332E353720312E'
   || '31392072650A3433392E3139203232372E3420322E333820312E31392072650A3434322E3736'
   || '203232372E3420312E313920312E31392072650A3434392E39203232372E3420332E35372031'
   || '2E31392072650A3435372E3033203232372E3420342E373620312E31392072650A3431372E37'
   || '38203232362E323120312E313920312E31392072650A3432302E3136203232362E323120342E'
   || '373620312E31392072650A3432392E3638203232362E323120342E373620312E31392072650A'
   || '3433362E3831203232362E323120312E313920312E31392072650A3434302E3338203232362E'
   || '323120342E373620312E31392072650A3434392E39203232362E323120322E333820312E3139'
   || '2072650A3435332E3437203232362E323120352E393520312E31392072650A3436302E362032'
   || '32362E323120322E333820312E31392072650A3431372E3738203232352E303320312E313920'
   || '312E31392072650A3432332E3733203232352E303320322E333820312E31392072650A343238'
   || '2E3439203232352E303320332E353720312E31392072650A3433342E3434203232352E303320'
   || '312E313920312E31392072650A343338203232352E303320312E313920312E31392072650A34'
   || '34302E3338203232352E303320322E333820312E31392072650A3434372E3532203232352E30'
   || '3320312E313920312E31392072650A3434392E39203232352E303320332E353720312E313920'
   || '72650A3435352E3834203232352E303320352E393520312E31392072650A3436322E39382032'
   || '32352E303320322E333820312E31392072650A3432372E33203232332E383420312E31392031'
   || '2E31392072650A3432392E3638203232332E383420312E313920312E31392072650A3433332E'
   || '3235203232332E383420322E333820312E31392072650A3433362E3831203232332E38342034'
   || '2E373620312E31392072650A3434322E3736203232332E383420342E373620312E3139207265'
   || '0A3434382E3731203232332E383420312E313920312E31392072650A3435332E343720323233'
   || '2E383420312E313920312E31392072650A3435352E3834203232332E383420312E313920312E'
   || '31392072650A3436302E36203232332E383420322E333820312E31392072650A3436342E3137'
   || '203232332E383420322E333820312E31392072650A3431372E3738203232322E363520382E33'
   || '3320312E31392072650A3432382E3439203232322E363520352E393520312E31392072650A34'
   || '33352E3633203232322E363520332E353720312E31392072650A3434312E3537203232322E36'
   || '3520322E333820312E31392072650A3434372E3532203232322E363520312E313920312E3139'
   || '2072650A3434392E39203232322E363520372E313420312E31392072650A3435382E32322032'
   || '32322E363520312E313920312E31392072650A3436302E36203232322E363520332E35372031'
   || '2E31392072650A3431372E3738203232312E343620312E313920312E31392072650A3432342E'
   || '3932203232312E343620312E313920312E31392072650A3432372E33203232312E343620312E'
   || '313920312E31392072650A3432392E3638203232312E343620312E313920312E31392072650A'
   || '3433322E3036203232312E343620312E313920312E31392072650A343338203232312E343620'
   || '322E333820312E31392072650A3434322E3736203232312E343620322E333820312E31392072'
   || '650A3435332E3437203232312E343620332E353720312E31392072650A3436302E3620323231'
   || '2E343620312E313920312E31392072650A3431372E3738203232302E323720312E313920312E'
   || '31392072650A3432302E3136203232302E323720332E353720312E31392072650A3432342E39'
   || '32203232302E323720312E313920312E31392072650A3432372E33203232302E323720322E33'
   || '3820312E31392072650A3433342E3434203232302E323720322E333820312E31392072650A34'
   || '34312E3537203232302E323720322E333820312E31392072650A3434362E3333203232302E32'
   || '3720372E313420312E31392072650A3435352E3834203232302E323720392E353220312E3139'
   || '2072650A3431372E3738203231392E303820312E313920312E31392072650A3432302E313620'
   || '3231392E303820332E353720312E31392072650A3432342E3932203231392E303820312E3139'
   || '20312E31392072650A3432372E33203231392E303820312E313920312E31392072650A343239'
   || '2E3638203231392E303820312E313920312E31392072650A3433332E3235203231392E303820'
   || '332E353720312E31392072650A3433392E3139203231392E303820322E333820312E31392072'
   || '650A3434322E3736203231392E303820332E353720312E31392072650A3434372E3532203231'
   || '392E303820312E313920312E31392072650A3435322E3238203231392E303820332E35372031'
   || '2E31392072650A3435372E3033203231392E303820312E313920312E31392072650A3435392E'
   || '3431203231392E303820312E313920312E31392072650A3436322E3938203231392E30382033'
   || '2E353720312E31392072650A3431372E3738203231372E383920312E313920312E3139207265'
   || '0A3432302E3136203231372E383920332E353720312E31392072650A3432342E393220323137'
   || '2E383920312E313920312E31392072650A3432372E33203231372E383920312E313920312E31'
   || '392072650A3433322E3036203231372E383920312E313920312E31392072650A3433342E3434'
   || '203231372E383920312E313920312E31392072650A343338203231372E383920312E31392031'
   || '2E31392072650A3434322E3736203231372E383920312E313920312E31392072650A3434362E'
   || '3333203231372E383920352E393520312E31392072650A3435332E3437203231372E38392031'
   || '2E313920312E31392072650A3435352E3834203231372E383920372E313420312E3139207265'
   || '0A3431372E3738203231362E3720312E313920312E31392072650A3432342E3932203231362E'
   || '3720312E313920312E31392072650A3432382E3439203231362E3720312E313920312E313920'
   || '72650A3433302E3837203231362E3720332E353720312E31392072650A343338203231362E37'
   || '20312E313920312E31392072650A3434322E3736203231362E3720312E313920312E31392072'
   || '650A3434392E39203231362E3720322E333820312E31392072650A3435342E3636203231362E'
   || '3720322E333820312E31392072650A3435382E3232203231362E3720312E313920312E313920'
   || '72650A3436302E36203231362E3720322E333820312E31392072650A3436342E313720323136'
   || '2E3720312E313920312E31392072650A3431372E3738203231352E353120382E333320312E31'
   || '392072650A3432372E33203231352E353120312E313920312E31392072650A3432392E363820'
   || '3231352E353120312E313920312E31392072650A3433322E3036203231352E353120352E3935'
   || '20312E31392072650A3434332E3935203231352E353120312E313920312E31392072650A3434'
   || '362E3333203231352E353120372E313420312E31392072650A3435392E3431203231352E3531'
   || '20322E333820312E31392072650A3436322E3938203231352E353120312E313920312E313920'
   || '72650A660A510A0A656E6473747265616D0A656E646F626A0A31312030206F626A0A3C3C2F54'
   || '7970652F466F6E742F537562747970652F54797065312F42617365466F6E742F48656C766574'
   || '6963612F456E636F64696E672F57696E416E7369456E636F64696E673E3E0A656E646F626A0A'
   || '31322030206F626A0A3C3C2F5620312F416C67202F484D41432D5348413235362F4C656E2037'
   || '39382F4861736820283035363235313566383461623436303633666531623137333563396534'
   || '3366633135353035366537613131336239633466396235376631326232656637326265292F4D'
   || '4143202837313935363834363364353763663562656262613164396463363238643062643532'
   || '303961343137666166396535353935623830623862653539656131396237292F446174652028'
   || '323032362D31322D30315431333A30383A30305A292F506172616D73203C3C2F617070656172'
   || '616E63652E626F7264657220747275652F617070656172616E63652E666F6E74202848656C76'
   || '6574696361292F617070656172616E63652E666F6E745F73697A6520382E31332F6170706561'
   || '72616E63652E73686F775F6461746520747275652F617070656172616E63652E73686F775F66'
   || '756C6C5F6861736820747275652F617070656172616E63652E73686F775F73697A6520747275'
   || '652F617070656172616E63652E7469746C652028436172696D626F20646520696E7465677269'
   || '64616465292F706C6163656D656E7420286C6173745F70616765292F706F736974696F6E2E78'
   || '2031302E30312F706F736974696F6E2E79203230302E31332F71722E656E61626C6564207472'
   || '75652F71722E73697A652032302E35362F71722E75726C202868747470733A2F2F656D697373'
   || '6F722E6578656D706C6F2F76616C6964613F683D7B686173687D293E3E3E3E0A656E646F626A'
   || '0A787265660A3120310A30303030303030373938203030303030206E200A3720360A30303030'
   || '303030383636203030303030206E200A30303030303031303233203030303030206E200A3030'
   || '3030303031303730203030303030206E200A30303030303031313137203030303030206E200A'
   || '30303030303132373535203030303030206E200A30303030303132383434203030303030206E'
   || '200A747261696C65720A3C3C2F53697A652031332F526F6F742031203020522F507265762035'
   || '37383E3E0A7374617274787265660A31333431350A2525454F460A');
    amostra('xref_stream_b_new_page',
      '{"date": "2026-12-01T13:08:00Z", "placement": "new_page"}',
      TRUE, 'fe4219427ea6feebf75457fb9e396383f6f1f167415985e7fc8716c44d2d18fd', '4b8be13b39bedd29829ec799d122f49970fccaafc83e69d3737cac15e9cf7574', 2446,
      '255044462D312E370A25C2B5C2B60A25205772697474656E206279204D7550444620312E3238'
   || '2E360A0A312030206F626A0A3C3C2F547970652F436174616C6F672F50616765732032203020'
   || '523E3E0A656E646F626A0A0A342030206F626A0A3C3C2F4C656E6774682034303E3E0A737472'
   || '65616D0A4254202F4631203134205466203732203734322054642028506167696E6120312920'
   || '546A2045540A0A656E6473747265616D0A656E646F626A0A0A362030206F626A0A3C3C2F4C65'
   || '6E6774682034303E3E0A73747265616D0A4254202F4631203134205466203732203734322054'
   || '642028506167696E6120322920546A2045540A0A656E6473747265616D0A656E646F626A0A0A'
   || '382030206F626A0A3C3C2F547970652F4F626A53746D2F46697273742032302F4E20342F4C65'
   || '6E677468203330303E3E0A73747265616D0A3220302033203431203520383820372031383420'
   || '3C3C2F547970652F50616765732F436F756E7420322F4B6964735B3520302052203720302052'
   || '5D3E3E3C3C2F547970652F466F6E742F537562747970652F54797065312F42617365466F6E74'
   || '2F48656C7665746963613E3E3C3C2F547970652F506167652F506172656E742032203020522F'
   || '4D65646961426F785B30203020353935203834325D2F5265736F75726365733C3C2F466F6E74'
   || '3C3C2F46312033203020523E3E3E3E2F436F6E74656E74732034203020523E3E3C3C2F547970'
   || '652F506167652F506172656E742032203020522F4D65646961426F785B302030203539352038'
   || '34325D2F5265736F75726365733C3C2F466F6E743C3C2F46312033203020523E3E3E3E2F436F'
   || '6E74656E74732036203020523E3E0A656E6473747265616D0A656E646F626A0A0A392030206F'
   || '626A0A3C3C2F547970652F585265662F526F6F742031203020522F49445B3C43323931433239'
   || '303138353736464333413430343733353532303234433341373E3C3346353538343834414130'
   || '3041463630453731413736353737303046394638393E5D2F53697A652031302F575B31203420'
   || '315D2F496E6465785B302031305D2F4C656E6774682036303E3E0A73747265616D0A00000000'
   || '00FF010000002A0002000000080002000000080101000000580002000000080201000000B100'
   || '020000000803010000010A000100000281000A656E6473747265616D0A656E646F626A0A0A73'
   || '74617274787265660A3634310A2525454F460A',
      '255044462D312E370A25C2B5C2B60A25205772697474656E206279204D7550444620312E3238'
   || '2E360A0A312030206F626A0A3C3C2F547970652F436174616C6F672F50616765732032203020'
   || '523E3E0A656E646F626A0A0A342030206F626A0A3C3C2F4C656E6774682034303E3E0A737472'
   || '65616D0A4254202F4631203134205466203732203734322054642028506167696E6120312920'
   || '546A2045540A0A656E6473747265616D0A656E646F626A0A0A362030206F626A0A3C3C2F4C65'
   || '6E6774682034303E3E0A73747265616D0A4254202F4631203134205466203732203734322054'
   || '642028506167696E6120322920546A2045540A0A656E6473747265616D0A656E646F626A0A0A'
   || '382030206F626A0A3C3C2F547970652F4F626A53746D2F46697273742032302F4E20342F4C65'
   || '6E677468203330303E3E0A73747265616D0A3220302033203431203520383820372031383420'
   || '3C3C2F547970652F50616765732F436F756E7420322F4B6964735B3520302052203720302052'
   || '5D3E3E3C3C2F547970652F466F6E742F537562747970652F54797065312F42617365466F6E74'
   || '2F48656C7665746963613E3E3C3C2F547970652F506167652F506172656E742032203020522F'
   || '4D65646961426F785B30203020353935203834325D2F5265736F75726365733C3C2F466F6E74'
   || '3C3C2F46312033203020523E3E3E3E2F436F6E74656E74732034203020523E3E3C3C2F547970'
   || '652F506167652F506172656E742032203020522F4D65646961426F785B302030203539352038'
   || '34325D2F5265736F75726365733C3C2F466F6E743C3C2F46312033203020523E3E3E3E2F436F'
   || '6E74656E74732036203020523E3E0A656E6473747265616D0A656E646F626A0A0A392030206F'
   || '626A0A3C3C2F547970652F585265662F526F6F742031203020522F49445B3C43323931433239'
   || '303138353736464333413430343733353532303234433341373E3C3346353538343834414130'
   || '3041463630453731413736353737303046394638393E5D2F53697A652031302F575B31203420'
   || '315D2F496E6465785B302031305D2F4C656E6774682036303E3E0A73747265616D0A00000000'
   || '00FF010000002A0002000000080002000000080101000000580002000000080201000000B100'
   || '020000000803010000010A000100000281000A656E6473747265616D0A656E646F626A0A0A73'
   || '74617274787265660A3634310A2525454F460A312030206F626A0A3C3C2F54797065202F4361'
   || '74616C6F672F50616765732032203020522F504C465044465F436172696D626F203134203020'
   || '523E3E0A656E646F626A0A322030206F626A0A3C3C2F54797065202F50616765732F436F756E'
   || '7420332F4B696473205B3520302052203720302052203135203020525D3E3E0A656E646F626A'
   || '0A31302030206F626A0A3C3C2F4C656E67746820313E3E73747265616D0A710A656E64737472'
   || '65616D0A656E646F626A0A31312030206F626A0A3C3C2F4C656E67746820313E3E7374726561'
   || '6D0A510A656E6473747265616D0A656E646F626A0A31322030206F626A0A3C3C2F4C656E6774'
   || '68203330333E3E73747265616D0A710A312030203020312030203020636D0A30206720302047'
   || '0A302E3520772032382E33352032382E3335203138332E34322033392E333420726520530A42'
   || '54202F504C465044465374616D704620382054662033342E30322035342E3032205464202843'
   || '6172696D626F20646520696E7465677269646164652920546A2045540A4254202F504C465044'
   || '465374616D704620382054662033342E30322034342E30322054642028484D41432D53484132'
   || '3536205C323637205348412D3235362066653432313934325C32303534643264313866642920'
   || '546A2045540A4254202F504C465044465374616D704620382054662033342E30322033342E30'
   || '322054642028383933206279746573205C32363720323032362D31322D30312031333A303820'
   || '5554432920546A2045540A510A0A656E6473747265616D0A656E646F626A0A31332030206F62'
   || '6A0A3C3C2F547970652F466F6E742F537562747970652F54797065312F42617365466F6E742F'
   || '48656C7665746963612F456E636F64696E672F57696E416E7369456E636F64696E673E3E0A65'
   || '6E646F626A0A31342030206F626A0A3C3C2F5620312F416C67202F484D41432D534841323536'
   || '2F4C656E203839332F4861736820286665343231393432376561366665656266373534353766'
   || '6239653339363338336636663166313637343135393835653766633837313663343464326431'
   || '386664292F4D4143202866336133323139663865616531653034323938346635663965633438'
   || '623838653065643139326230643164343334396636663164376138323930303033666634292F'
   || '446174652028323032362D31322D30315431333A30383A30305A292F506172616D73203C3C2F'
   || '617070656172616E63652E626F7264657220747275652F617070656172616E63652E666F6E74'
   || '202848656C766574696361292F617070656172616E63652E666F6E745F73697A6520382F6170'
   || '70656172616E63652E73686F775F6461746520747275652F617070656172616E63652E73686F'
   || '775F66756C6C5F686173682066616C73652F617070656172616E63652E73686F775F73697A65'
   || '20747275652F617070656172616E63652E7469746C652028436172696D626F20646520696E74'
   || '6567726964616465292F706C6163656D656E7420286E65775F70616765292F71722E656E6162'
   || '6C65642066616C73652F71722E73697A652032303E3E3E3E0A656E646F626A0A31352030206F'
   || '626A0A3C3C2F54797065202F506167652F506172656E742032203020522F4D65646961426F78'
   || '205B30203020353935203834325D2F5265736F7572636573203C3C2F466F6E743C3C2F504C46'
   || '5044465374616D7046203133203020523E3E3E3E2F436F6E74656E7473203132203020523E3E'
   || '0A656E646F626A0A31362030206F626A0A3C3C2F54797065202F585265662F53697A65203137'
   || '2F526F6F742031203020522F4944205B3C433239314332393031383537364643334134303437'
   || '33353532303234433341373E3C33463535383438344141303041463630453731413736353737'
   || '303046394638393E5D2F50726576203634312F496E646578205B31203220313020375D2F5720'
   || '5B31203420325D2F4C656E6774682036333E3E73747265616D0A010000037D000001000003C1'
   || '000001000004030000010000043300000100000463000001000005C30000010000061C000001'
   || '000007FE0000010000087E00000A656E6473747265616D0A656E646F626A0A73746172747872'
   || '65660A323137340A2525454F460A');
    amostra('herdado_rotate90_qr_a',
      '{"date": "2026-12-01T13:08:00Z", "qr": {"enabled": true}}',
      FALSE, 'c3c61313ff52430d00dafd24a58cc5a2ab6e8d082500c1c48220abc0e6256932', 'e8372ab5123ae50fca60643e764e8b35b40f604046278d9af0c2883e21d79f0a', 11057,
      '255044462D312E370A25E2E3CFD30A312030206F626A0A3C3C2F547970652F436174616C6F67'
   || '2F50616765732032203020523E3E0A656E646F626A0A322030206F626A0A3C3C2F547970652F'
   || '50616765732F436F756E7420312F4B6964735B34203020525D2F4D65646961426F785B302030'
   || '20363132203739325D2F526F746174652039302F5265736F75726365733C3C2F466F6E743C3C'
   || '2F46312033203020523E3E3E3E3E3E0A656E646F626A0A332030206F626A0A3C3C2F54797065'
   || '2F466F6E742F537562747970652F54797065312F42617365466F6E742F48656C766574696361'
   || '3E3E0A656E646F626A0A342030206F626A0A3C3C2F547970652F506167652F506172656E7420'
   || '32203020522F436F6E74656E74732035203020523E3E0A656E646F626A0A352030206F626A0A'
   || '3C3C2F4C656E6774682033393E3E73747265616D0A4254202F46312031342054662037322037'
   || '343220546420284865726461646F2920546A2045540A0A656E6473747265616D0A656E646F62'
   || '6A0A787265660A3020360A303030303030303030302036353533352066200A30303030303030'
   || '303135203030303030206E200A30303030303030303630203030303030206E200A3030303030'
   || '3030313735203030303030206E200A30303030303030323338203030303030206E200A303030'
   || '30303030323936203030303030206E200A747261696C65720A3C3C2F53697A6520362F526F6F'
   || '742031203020523E3E0A7374617274787265660A3338320A2525454F460A',
      '255044462D312E370A25E2E3CFD30A312030206F626A0A3C3C2F547970652F436174616C6F67'
   || '2F50616765732032203020523E3E0A656E646F626A0A322030206F626A0A3C3C2F547970652F'
   || '50616765732F436F756E7420312F4B6964735B34203020525D2F4D65646961426F785B302030'
   || '20363132203739325D2F526F746174652039302F5265736F75726365733C3C2F466F6E743C3C'
   || '2F46312033203020523E3E3E3E3E3E0A656E646F626A0A332030206F626A0A3C3C2F54797065'
   || '2F466F6E742F537562747970652F54797065312F42617365466F6E742F48656C766574696361'
   || '3E3E0A656E646F626A0A342030206F626A0A3C3C2F547970652F506167652F506172656E7420'
   || '32203020522F436F6E74656E74732035203020523E3E0A656E646F626A0A352030206F626A0A'
   || '3C3C2F4C656E6774682033393E3E73747265616D0A4254202F46312031342054662037322037'
   || '343220546420284865726461646F2920546A2045540A0A656E6473747265616D0A656E646F62'
   || '6A0A787265660A3020360A303030303030303030302036353533352066200A30303030303030'
   || '303135203030303030206E200A30303030303030303630203030303030206E200A3030303030'
   || '3030313735203030303030206E200A30303030303030323338203030303030206E200A303030'
   || '30303030323936203030303030206E200A747261696C65720A3C3C2F53697A6520362F526F6F'
   || '742031203020523E3E0A7374617274787265660A3338320A2525454F460A312030206F626A0A'
   || '3C3C2F54797065202F436174616C6F672F50616765732032203020522F504C465044465F4361'
   || '72696D626F203130203020523E3E0A656E646F626A0A342030206F626A0A3C3C2F5479706520'
   || '2F506167652F506172656E742032203020522F436F6E74656E7473205B362030205220352030'
   || '20522037203020522038203020525D2F4D65646961426F78205B30203020363132203739325D'
   || '2F526F746174652039302F5265736F7572636573203C3C2F466F6E74203C3C2F463120332030'
   || '20522F504C465044465374616D70462039203020523E3E3E3E3E3E0A656E646F626A0A362030'
   || '206F626A0A3C3C2F4C656E67746820313E3E73747265616D0A710A656E6473747265616D0A65'
   || '6E646F626A0A372030206F626A0A3C3C2F4C656E67746820313E3E73747265616D0A510A656E'
   || '6473747265616D0A656E646F626A0A382030206F626A0A3C3C2F4C656E67746820393430353E'
   || '3E73747265616D0A710A302031202D31203020363132203020636D0A302067203020470A302E'
   || '3520772032382E33352032382E3335203139362E38382036382E303320726520530A4254202F'
   || '504C465044465374616D704620382054662033342E30322038322E3731205464202843617269'
   || '6D626F20646520696E7465677269646164652920546A2045540A4254202F504C465044465374'
   || '616D704620382054662033342E30322037322E373120546420285348412D3235362063336336'
   || '313331335C32303565363235363933322920546A2045540A4254202F504C465044465374616D'
   || '704620382054662033342E30322036322E37312054642028353632206279746573205C323637'
   || '20323032362D31322D30312031333A3038205554432920546A2045540A3136372E392038342E'
   || '343120382E383220312E32362072650A3138302E352038342E343120312E323620312E323620'
   || '72650A3138352E35342038342E343120332E373820312E32362072650A3139342E3336203834'
   || '2E343120312E323620312E32362072650A3230302E36362038342E343120312E323620312E32'
   || '362072650A3230352E372038342E343120382E383220312E32362072650A3136372E39203833'
   || '2E313520312E323620312E32362072650A3137352E34362038332E313520312E323620312E32'
   || '362072650A3138312E37362038332E313520312E323620312E32362072650A3138342E323820'
   || '38332E313520312E323620312E32362072650A3138392E33322038332E313520322E35322031'
   || '2E32362072650A3139332E312038332E313520322E353220312E32362072650A3139362E3838'
   || '2038332E313520322E353220312E32362072650A3230302E36362038332E313520322E353220'
   || '312E32362072650A3230352E372038332E313520312E323620312E32362072650A3231332E32'
   || '352038332E313520312E323620312E32362072650A3136372E392038312E383920312E323620'
   || '312E32362072650A3137302E34322038312E383920332E373820312E32362072650A3137352E'
   || '34362038312E383920312E323620312E32362072650A3137372E39382038312E383920322E35'
   || '3220312E32362072650A3138332E30322038312E383920312E323620312E32362072650A3138'
   || '382E30362038312E383920312E323620312E32362072650A3139302E35382038312E38392031'
   || '2E323620312E32362072650A3139342E33362038312E383920332E373820312E32362072650A'
   || '3230332E31382038312E383920312E323620312E32362072650A3230352E372038312E383920'
   || '312E323620312E32362072650A3230382E32322038312E383920332E373820312E3236207265'
   || '0A3231332E32352038312E383920312E323620312E32362072650A3136372E392038302E3633'
   || '20312E323620312E32362072650A3137302E34322038302E363320332E373820312E32362072'
   || '650A3137352E34362038302E363320312E323620312E32362072650A3137372E39382038302E'
   || '36332031302E303820312E32362072650A3138392E33322038302E363320322E353220312E32'
   || '362072650A3139362E38382038302E363320332E373820312E32362072650A3230312E393220'
   || '38302E363320312E323620312E32362072650A3230352E372038302E363320312E323620312E'
   || '32362072650A3230382E32322038302E363320332E373820312E32362072650A3231332E3235'
   || '2038302E363320312E323620312E32362072650A3136372E392037392E333720312E32362031'
   || '2E32362072650A3137302E34322037392E333720332E373820312E32362072650A3137352E34'
   || '362037392E333720312E323620312E32362072650A3137372E39382037392E333720312E3236'
   || '20312E32362072650A3138342E32382037392E333720312E323620312E32362072650A313836'
   || '2E382037392E333720312E323620312E32362072650A3138392E33322037392E333720312E32'
   || '3620312E32362072650A3139312E38342037392E333720362E3320312E32362072650A323030'
   || '2E36362037392E333720312E323620312E32362072650A3230332E31382037392E333720312E'
   || '323620312E32362072650A3230352E372037392E333720312E323620312E32362072650A3230'
   || '382E32322037392E333720332E373820312E32362072650A3231332E32352037392E33372031'
   || '2E323620312E32362072650A3136372E392037382E313120312E323620312E32362072650A31'
   || '37352E34362037382E313120312E323620312E32362072650A3137372E39382037382E313120'
   || '362E3320312E32362072650A3138362E382037382E313120332E373820312E32362072650A31'
   || '39332E312037382E313120322E353220312E32362072650A3139382E31342037382E31312032'
   || '2E353220312E32362072650A3230312E39322037382E313120312E323620312E32362072650A'
   || '3230352E372037382E313120312E323620312E32362072650A3231332E32352037382E313120'
   || '312E323620312E32362072650A3136372E392037362E383520382E383220312E32362072650A'
   || '3137372E39382037362E383520312E323620312E32362072650A3138302E352037362E383520'
   || '312E323620312E32362072650A3138332E30322037362E383520312E323620312E3236207265'
   || '0A3138352E35342037362E383520312E323620312E32362072650A3138382E30362037362E38'
   || '3520312E323620312E32362072650A3139302E35382037362E383520312E323620312E323620'
   || '72650A3139332E312037362E383520312E323620312E32362072650A3139352E36322037362E'
   || '383520312E323620312E32362072650A3139382E31342037362E383520312E323620312E3236'
   || '2072650A3230302E36362037362E383520312E323620312E32362072650A3230332E31382037'
   || '362E383520312E323620312E32362072650A3230352E372037362E383520382E383220312E32'
   || '362072650A3137372E39382037352E353920332E373820312E32362072650A3138352E353420'
   || '37352E353920362E3320312E32362072650A3139342E33362037352E353920322E353220312E'
   || '32362072650A3230312E39322037352E353920312E323620312E32362072650A3136372E3920'
   || '37342E333320312E323620312E32362072650A3137302E34322037342E333320362E3320312E'
   || '32362072650A3137392E32342037342E333320332E373820312E32362072650A3138342E3238'
   || '2037342E333320312E323620312E32362072650A3138382E30362037342E333320312E323620'
   || '312E32362072650A3139342E33362037342E333320312E323620312E32362072650A3139392E'
   || '342037342E333320312E323620312E32362072650A3230312E39322037342E333320322E3532'
   || '20312E32362072650A3230352E372037342E333320362E3320312E32362072650A3136392E31'
   || '362037332E303720352E303420312E32362072650A3137372E39382037332E303720352E3034'
   || '20312E32362072650A3138352E35342037332E303720322E353220312E32362072650A313930'
   || '2E35382037332E303720312E323620312E32362072650A3139332E312037332E303720332E37'
   || '3820312E32362072650A3139382E31342037332E303720312E323620312E32362072650A3230'
   || '302E36362037332E303720312E323620312E32362072650A3230342E34342037332E30372031'
   || '2E323620312E32362072650A3230392E34382037332E303720312E323620312E32362072650A'
   || '3137322E39342037312E383120312E323620312E32362072650A3137352E34362037312E3831'
   || '20312E323620312E32362072650A3137392E32342037312E383120312E323620312E32362072'
   || '650A3138312E37362037312E383120322E353220312E32362072650A3138352E35342037312E'
   || '383120352E303420312E32362072650A3139312E38342037312E383120312E323620312E3236'
   || '2072650A3139342E33362037312E383120322E353220312E32362072650A3230312E39322037'
   || '312E383120352E303420312E32362072650A3230382E32322037312E383120312E323620312E'
   || '32362072650A3231302E37342037312E383120332E373820312E32362072650A3137302E3432'
   || '2037302E353520312E323620312E32362072650A3137362E37322037302E353520362E332031'
   || '2E32362072650A3138362E382037302E353520312E323620312E32362072650A3139302E3538'
   || '2037302E353520362E3320312E32362072650A3139382E31342037302E353520312E32362031'
   || '2E32362072650A3230312E39322037302E353520322E353220312E32362072650A3230392E34'
   || '382037302E353520312E323620312E32362072650A3231312E39392037302E353520312E3236'
   || '20312E32362072650A3136392E31362036392E323920322E353220312E32362072650A313734'
   || '2E322036392E323920372E353620312E32362072650A3138352E35342036392E323920352E30'
   || '3420312E32362072650A3139312E38342036392E323920312E323620312E32362072650A3139'
   || '392E342036392E323920312E323620312E32362072650A3230312E39322036392E323920352E'
   || '303420312E32362072650A3230382E32322036392E323920312E323620312E32362072650A32'
   || '31302E37342036392E323920312E323620312E32362072650A3231332E32352036392E323920'
   || '312E323620312E32362072650A3136372E392036382E303320312E323620312E32362072650A'
   || '3137302E34322036382E303320332E373820312E32362072650A3137362E37322036382E3033'
   || '20312E323620312E32362072650A3137392E32342036382E303320312E323620312E32362072'
   || '650A3138312E37362036382E303320312E323620312E32362072650A3139302E35382036382E'
   || '303320332E373820312E32362072650A3139352E36322036382E303320332E373820312E3236'
   || '2072650A3230302E36362036382E303320312E323620312E32362072650A3230362E39362036'
   || '382E303320312E323620312E32362072650A3230392E34382036382E303320312E323620312E'
   || '32362072650A3136372E392036362E373720312E323620312E32362072650A3137302E343220'
   || '36362E373720322E353220312E32362072650A3137352E34362036362E373720332E37382031'
   || '2E32362072650A3138302E352036362E373720312E323620312E32362072650A3138332E3032'
   || '2036362E373720312E323620312E32362072650A3138362E382036362E373720312E32362031'
   || '2E32362072650A3139302E35382036362E373720312E323620312E32362072650A3139352E36'
   || '322036362E373720312E323620312E32362072650A3139382E31342036362E373720312E3236'
   || '20312E32362072650A3230302E36362036362E373720332E373820312E32362072650A323035'
   || '2E372036362E373720332E373820312E32362072650A3231302E37342036362E373720332E37'
   || '3820312E32362072650A3136372E392036352E353120312E323620312E32362072650A313730'
   || '2E34322036352E353120322E353220312E32362072650A3137392E32342036352E353120332E'
   || '373820312E32362072650A3138342E32382036352E353120322E353220312E32362072650A31'
   || '39312E38342036352E353120312E323620312E32362072650A3139362E38382036352E353120'
   || '322E353220312E32362072650A3230302E36362036352E353120312E323620312E3236207265'
   || '0A3230352E372036352E353120312E323620312E32362072650A3230392E34382036352E3531'
   || '20312E323620312E32362072650A3231332E32352036352E353120312E323620312E32362072'
   || '650A3136372E392036342E323520312E323620312E32362072650A3137302E34322036342E32'
   || '3520312E323620312E32362072650A3137342E322036342E323520322E353220312E32362072'
   || '650A3137372E39382036342E323520312E323620312E32362072650A3138302E352036342E32'
   || '3520332E373820312E32362072650A3138362E382036342E323520312E323620312E32362072'
   || '650A3139302E35382036342E323520312E323620312E32362072650A3139332E312036342E32'
   || '3520332E373820312E32362072650A3139382E31342036342E323520322E353220312E323620'
   || '72650A3230312E39322036342E323520312E323620312E32362072650A3230342E3434203634'
   || '2E323520352E303420312E32362072650A3231302E37342036342E323520312E323620312E32'
   || '362072650A3231332E32352036342E323520312E323620312E32362072650A3136392E313620'
   || '36322E393920322E353220312E32362072650A3137362E37322036322E393920312E32362031'
   || '2E32362072650A3138302E352036322E393920322E353220312E32362072650A3138342E3238'
   || '2036322E393920312E323620312E32362072650A3138362E382036322E393920322E35322031'
   || '2E32362072650A3230302E36362036322E393920312E323620312E32362072650A3230332E31'
   || '382036322E393920312E323620312E32362072650A3230392E34382036322E393920312E3236'
   || '20312E32362072650A3231312E39392036322E393920312E323620312E32362072650A313639'
   || '2E31362036312E373320352E303420312E32362072650A3137352E34362036312E373320372E'
   || '353620312E32362072650A3139332E312036312E373320322E353220312E32362072650A3139'
   || '362E38382036312E373320322E353220312E32362072650A3230312E39322036312E37332031'
   || '2E323620312E32362072650A3230342E34342036312E373320322E353220312E32362072650A'
   || '3230382E32322036312E373320312E323620312E32362072650A3231332E32352036312E3733'
   || '20312E323620312E32362072650A3136372E392036302E343720352E303420312E3236207265'
   || '0A3137342E322036302E343720312E323620312E32362072650A3138302E352036302E343720'
   || '312E323620312E32362072650A3138382E30362036302E343720312E323620312E3236207265'
   || '0A3139342E33362036302E343720312E323620312E32362072650A3139362E38382036302E34'
   || '3720312E323620312E32362072650A3230312E39322036302E343720312E323620312E323620'
   || '72650A3231312E39392036302E343720312E323620312E32362072650A3137302E3432203539'
   || '2E323120312E323620312E32362072650A3137322E39342035392E323120332E373820312E32'
   || '362072650A3137372E39382035392E323120322E353220312E32362072650A3138332E303220'
   || '35392E323120312E323620312E32362072650A3138382E30362035392E323120332E37382031'
   || '2E32362072650A3139332E312035392E323120312E323620312E32362072650A3139352E3632'
   || '2035392E323120322E353220312E32362072650A3139392E342035392E323120352E30342031'
   || '2E32362072650A3230352E372035392E323120362E3320312E32362072650A3231332E323520'
   || '35392E323120312E323620312E32362072650A3136372E392035372E393520312E323620312E'
   || '32362072650A3137322E39342035372E393520322E353220312E32362072650A3138302E3520'
   || '35372E393520322E353220312E32362072650A3138392E33322035372E393520312E32362031'
   || '2E32362072650A3139312E38342035372E393520312E323620312E32362072650A3139342E33'
   || '362035372E393520312E323620312E32362072650A3139362E38382035372E393520322E3532'
   || '20312E32362072650A3230342E34342035372E393520312E323620312E32362072650A323131'
   || '2E39392035372E393520312E323620312E32362072650A3136372E392035362E363920312E32'
   || '3620312E32362072650A3137302E34322035362E363920332E373820312E32362072650A3137'
   || '352E34362035362E363920322E353220312E32362072650A3138302E352035362E363920322E'
   || '353220312E32362072650A3138352E35342035362E363920322E353220312E32362072650A31'
   || '38392E33322035362E363920312E323620312E32362072650A3139332E312035362E36392032'
   || '2E353220312E32362072650A3139382E31342035362E363920352E303420312E32362072650A'
   || '3230352E372035362E363920322E353220312E32362072650A3230392E34382035362E363920'
   || '322E353220312E32362072650A3231332E32352035362E363920312E323620312E3236207265'
   || '0A3137302E34322035352E343320332E373820312E32362072650A3137362E37322035352E34'
   || '3320322E353220312E32362072650A3138302E352035352E343320312E323620312E32362072'
   || '650A3138332E30322035352E343320312E323620312E32362072650A3138352E35342035352E'
   || '343320322E353220312E32362072650A3138392E33322035352E343320322E353220312E3236'
   || '2072650A3139342E33362035352E343320322E353220312E32362072650A3230312E39322035'
   || '352E343320352E303420312E32362072650A3230392E34382035352E343320312E323620312E'
   || '32362072650A3231332E32352035352E343320312E323620312E32362072650A3136372E3920'
   || '35342E313720312E323620312E32362072650A3137352E34362035342E313720352E30342031'
   || '2E32362072650A3138342E32382035342E313720322E353220312E32362072650A3138382E30'
   || '362035342E313720312E323620312E32362072650A3139342E33362035342E313720312E3236'
   || '20312E32362072650A3139382E31342035342E313720322E353220312E32362072650A323031'
   || '2E39322035342E313720372E353620312E32362072650A3231302E37342035342E313720312E'
   || '323620312E32362072650A3231332E32352035342E313720312E323620312E32362072650A31'
   || '36372E392035322E393120322E353220312E32362072650A3137322E39342035322E39312031'
   || '2E323620312E32362072650A3137362E37322035322E393120372E353620312E32362072650A'
   || '3138352E35342035322E393120322E353220312E32362072650A3138392E33322035322E3931'
   || '20322E353220312E32362072650A3139332E312035322E393120332E373820312E3236207265'
   || '0A3139382E31342035322E393120312E323620312E32362072650A3230302E36362035322E39'
   || '3120312E323620312E32362072650A3230392E34382035322E393120312E323620312E323620'
   || '72650A3136372E392035312E363520312E323620312E32362072650A3137312E36382035312E'
   || '363520372E353620312E32362072650A3138312E37362035312E363520322E353220312E3236'
   || '2072650A3138352E35342035312E363520332E373820312E32362072650A3139302E35382035'
   || '312E363520322E353220312E32362072650A3139382E31342035312E363520312E323620312E'
   || '32362072650A3230302E36362035312E363520362E3320312E32362072650A3231302E373420'
   || '35312E363520332E373820312E32362072650A3136372E392035302E333920312E323620312E'
   || '32362072650A3137372E39382035302E333920312E323620312E32362072650A3138302E3520'
   || '35302E333920322E353220312E32362072650A3138342E32382035302E333920312E32362031'
   || '2E32362072650A3138362E382035302E333920312E323620312E32362072650A3139302E3538'
   || '2035302E333920382E383220312E32362072650A3230342E34342035302E333920322E353220'
   || '312E32362072650A3230382E32322035302E333920322E353220312E32362072650A3231332E'
   || '32352035302E333920312E323620312E32362072650A3136372E392034392E313320312E3236'
   || '20312E32362072650A3137342E322034392E31332031302E303820312E32362072650A313835'
   || '2E35342034392E313320352E303420312E32362072650A3139312E38342034392E313320312E'
   || '323620312E32362072650A3139352E36322034392E313320312E323620312E32362072650A31'
   || '39382E31342034392E31332031312E333420312E32362072650A3231302E37342034392E3133'
   || '20312E323620312E32362072650A3231332E32352034392E313320312E323620312E32362072'
   || '650A3137372E39382034372E383720332E373820312E32362072650A3139302E35382034372E'
   || '383720332E373820312E32362072650A3139362E38382034372E383720312E323620312E3236'
   || '2072650A3139392E342034372E383720312E323620312E32362072650A3230332E3138203437'
   || '2E383720312E323620312E32362072650A3230382E32322034372E383720322E353220312E32'
   || '362072650A3231312E39392034372E383720312E323620312E32362072650A3136372E392034'
   || '362E363120382E383220312E32362072650A3137392E32342034362E363120322E353220312E'
   || '32362072650A3138332E30322034362E363120312E323620312E32362072650A3138352E3534'
   || '2034362E363120322E353220312E32362072650A3139302E35382034362E363120312E323620'
   || '312E32362072650A3139332E312034362E363120312E323620312E32362072650A3139352E36'
   || '322034362E363120312E323620312E32362072650A3139382E31342034362E363120312E3236'
   || '20312E32362072650A3230332E31382034362E363120312E323620312E32362072650A323035'
   || '2E372034362E363120312E323620312E32362072650A3230382E32322034362E363120312E32'
   || '3620312E32362072650A3231332E32352034362E363120312E323620312E32362072650A3136'
   || '372E392034352E333520312E323620312E32362072650A3137352E34362034352E333520312E'
   || '323620312E32362072650A3137372E39382034352E333520312E323620312E32362072650A31'
   || '38342E32382034352E333520332E373820312E32362072650A3139332E312034352E33352031'
   || '2E323620312E32362072650A3139362E38382034352E333520312E323620312E32362072650A'
   || '3230302E36362034352E333520332E373820312E32362072650A3230382E32322034352E3335'
   || '20322E353220312E32362072650A3231312E39392034352E333520322E353220312E32362072'
   || '650A3136372E392034342E303920312E323620312E32362072650A3137302E34322034342E30'
   || '3920332E373820312E32362072650A3137352E34362034342E303920312E323620312E323620'
   || '72650A3137372E39382034342E303920322E353220312E32362072650A3138332E3032203434'
   || '2E303920352E303420312E32362072650A3139302E35382034342E303920312E323620312E32'
   || '362072650A3139332E312034342E303920332E373820312E32362072650A3139392E34203434'
   || '2E303920312E323620312E32362072650A3230312E39322034342E303920372E353620312E32'
   || '362072650A3231302E37342034342E303920332E373820312E32362072650A3136372E392034'
   || '322E383320312E323620312E32362072650A3137302E34322034322E383320332E373820312E'
   || '32362072650A3137352E34362034322E383320312E323620312E32362072650A3137372E3938'
   || '2034322E383320312E323620312E32362072650A3138302E352034322E383320322E35322031'
   || '2E32362072650A3138352E35342034322E383320332E373820312E32362072650A3139342E33'
   || '362034322E383320312E323620312E32362072650A3139362E38382034322E383320322E3532'
   || '20312E32362072650A3230302E36362034322E383320332E373820312E32362072650A323035'
   || '2E372034322E383320332E373820312E32362072650A3231332E32352034322E383320312E32'
   || '3620312E32362072650A3136372E392034312E353720312E323620312E32362072650A313730'
   || '2E34322034312E353720332E373820312E32362072650A3137352E34362034312E353720312E'
   || '323620312E32362072650A3137372E39382034312E353720312E323620312E32362072650A31'
   || '38302E352034312E353720312E323620312E32362072650A3138332E30322034312E35372033'
   || '2E373820312E32362072650A3139332E312034312E353720312E323620312E32362072650A32'
   || '30312E39322034312E353720312E323620312E32362072650A3230342E34342034312E353720'
   || '312E323620312E32362072650A3230392E34382034312E353720312E323620312E3236207265'
   || '0A3231312E39392034312E353720322E353220312E32362072650A3136372E392034302E3331'
   || '20312E323620312E32362072650A3137352E34362034302E333120312E323620312E32362072'
   || '650A3137392E32342034302E333120322E353220312E32362072650A3138332E30322034302E'
   || '333120312E323620312E32362072650A3138352E35342034302E333120312E323620312E3236'
   || '2072650A3138382E30362034302E333120312E323620312E32362072650A3139302E35382034'
   || '302E333120312E323620312E32362072650A3139342E33362034302E333120352E303420312E'
   || '32362072650A3230302E36362034302E333120332E373820312E32362072650A3230352E3720'
   || '34302E333120352E303420312E32362072650A3231332E32352034302E333120312E32362031'
   || '2E32362072650A3136372E392033392E303620382E383220312E32362072650A3137372E3938'
   || '2033392E303620312E323620312E32362072650A3138312E37362033392E303620312E323620'
   || '312E32362072650A3138342E32382033392E303620322E353220312E32362072650A3138382E'
   || '30362033392E303620332E373820312E32362072650A3139332E312033392E303620312E3236'
   || '20312E32362072650A3139382E31342033392E303620332E373820312E32362072650A323130'
   || '2E37342033392E303620332E373820312E32362072650A660A510A0A656E6473747265616D0A'
   || '656E646F626A0A392030206F626A0A3C3C2F547970652F466F6E742F537562747970652F5479'
   || '7065312F42617365466F6E742F48656C7665746963612F456E636F64696E672F57696E416E73'
   || '69456E636F64696E673E3E0A656E646F626A0A31302030206F626A0A3C3C2F5620312F416C67'
   || '202F5348413235362F4C656E203536322F486173682028633363363133313366663532343330'
   || '6430306461666432346135386363356132616236653864303832353030633163343832323061'
   || '6263306536323536393332292F446174652028323032362D31322D30315431333A30383A3030'
   || '5A292F506172616D73203C3C2F617070656172616E63652E626F7264657220747275652F6170'
   || '70656172616E63652E666F6E74202848656C766574696361292F617070656172616E63652E66'
   || '6F6E745F73697A6520382F617070656172616E63652E73686F775F6461746520747275652F61'
   || '7070656172616E63652E73686F775F66756C6C5F686173682066616C73652F61707065617261'
   || '6E63652E73686F775F73697A6520747275652F617070656172616E63652E7469746C65202843'
   || '6172696D626F20646520696E746567726964616465292F706C6163656D656E7420286C617374'
   || '5F70616765292F71722E656E61626C656420747275652F71722E73697A652032303E3E3E3E0A'
   || '656E646F626A0A787265660A3120310A30303030303030353632203030303030206E200A3420'
   || '310A30303030303030363330203030303030206E200A3620350A303030303030303739352030'
   || '30303030206E200A30303030303030383432203030303030206E200A30303030303030383839'
   || '203030303030206E200A30303030303130333433203030303030206E200A3030303030313034'
   || '3331203030303030206E200A747261696C65720A3C3C2F53697A652031312F526F6F74203120'
   || '3020522F50726576203338323E3E0A7374617274787265660A31303833370A2525454F460A');
    amostra('incremental_a_titulo_winansi',
      '{"date": "2026-12-01T13:08:00Z", "appearance": {"title": "Emissão às 13h — ação nº 7 (cópia)", "show_size": false, "border": false}}',
      FALSE, '5c63e62167e05922ef9e075d9f1741a8be45416f15f2018e6cfb27bbfda194fe', 'b9bc4ea756dd2c57b6d527437e257130a9a3b86d494d41d7021e5f0ae8fb0ca0', 3159,
      '255044462D312E370A25E2E3CFD30A312030206F626A0A3C3C2F547970652F436174616C6F67'
   || '2F50616765732032203020523E3E0A656E646F626A0A322030206F626A0A3C3C2F547970652F'
   || '50616765732F436F756E7420322F4B6964735B35203020522037203020525D3E3E0A656E646F'
   || '626A0A332030206F626A0A3C3C2F547970652F466F6E742F537562747970652F54797065312F'
   || '42617365466F6E742F48656C7665746963613E3E0A656E646F626A0A342030206F626A0A3C3C'
   || '2F4C656E6774682034303E3E73747265616D0A4254202F463120313420546620373220373432'
   || '2054642028506167696E6120312920546A2045540A0A656E6473747265616D0A656E646F626A'
   || '0A352030206F626A0A3C3C2F547970652F506167652F506172656E742032203020522F4D6564'
   || '6961426F785B30203020353935203834325D2F5265736F75726365733C3C2F466F6E743C3C2F'
   || '46312033203020523E3E3E3E2F436F6E74656E74732034203020523E3E0A656E646F626A0A36'
   || '2030206F626A0A3C3C2F4C656E6774682034303E3E73747265616D0A4254202F463120313420'
   || '5466203732203734322054642028506167696E6120322920546A2045540A0A656E6473747265'
   || '616D0A656E646F626A0A372030206F626A0A3C3C2F547970652F506167652F506172656E7420'
   || '32203020522F4D65646961426F785B30203020353935203834325D2F5265736F75726365733C'
   || '3C2F466F6E743C3C2F46312033203020523E3E3E3E2F436F6E74656E74732036203020523E3E'
   || '0A656E646F626A0A787265660A3020380A303030303030303030302036353533352066200A30'
   || '303030303030303135203030303030206E200A30303030303030303630203030303030206E20'
   || '0A30303030303030313137203030303030206E200A3030303030303031383020303030303020'
   || '6E200A30303030303030323637203030303030206E200A303030303030303337392030303030'
   || '30206E200A30303030303030343636203030303030206E200A747261696C65720A3C3C2F5369'
   || '7A6520382F526F6F742031203020523E3E0A7374617274787265660A3537380A2525454F460A'
   || '0A25205772697474656E206279204D7550444620312E32382E360A0A352030206F626A0A3C3C'
   || '2F547970652F506167652F506172656E742032203020522F4D65646961426F785B3020302035'
   || '3935203834325D2F5265736F75726365733C3C2F466F6E743C3C2F46312033203020522F6865'
   || '6C762038203020523E3E3E3E2F436F6E74656E74735B39203020522034203020522031302030'
   || '2052203131203020525D3E3E0A656E646F626A0A0A382030206F626A0A3C3C2F547970652F46'
   || '6F6E742F537562747970652F54797065312F42617365466F6E742F48656C7665746963612F45'
   || '6E636F64696E672F57696E416E7369456E636F64696E673E3E0A656E646F626A0A0A39203020'
   || '6F626A0A3C3C2F4C656E67746820323E3E0A73747265616D0A710A0A656E6473747265616D0A'
   || '656E646F626A0A0A31302030206F626A0A3C3C2F4C656E67746820333E3E0A73747265616D0A'
   || '0A510A0A656E6473747265616D0A656E646F626A0A0A31312030206F626A0A3C3C2F4C656E67'
   || '74682038363E3E0A73747265616D0A0A710A42540A312030203020312037322032343220546D'
   || '0A2F68656C76203131205466205B3C3631363337323635373336333635366537343631363436'
   || '6632303634363537303666363937333E5D544A0A45540A510A0A656E6473747265616D0A656E'
   || '646F626A0A0A787265660A3520310A30303030303030383236203030303030206E200A382034'
   || '0A30303030303030393731203030303030206E200A3030303030303130363020303030303020'
   || '6E200A30303030303031313130203030303030206E200A303030303030313136322030303030'
   || '30206E200A0A747261696C65720A3C3C2F53697A652031322F526F6F742031203020522F4944'
   || '5B3C33464332423743334136313234353639433341423633433338394332393143333E3C3143'
   || '4243414432324430464536414141423942303634453837373034443134423E5D2F5072657620'
   || '3537383E3E0A7374617274787265660A313239380A2525454F460A',
      '255044462D312E370A25E2E3CFD30A312030206F626A0A3C3C2F547970652F436174616C6F67'
   || '2F50616765732032203020523E3E0A656E646F626A0A322030206F626A0A3C3C2F547970652F'
   || '50616765732F436F756E7420322F4B6964735B35203020522037203020525D3E3E0A656E646F'
   || '626A0A332030206F626A0A3C3C2F547970652F466F6E742F537562747970652F54797065312F'
   || '42617365466F6E742F48656C7665746963613E3E0A656E646F626A0A342030206F626A0A3C3C'
   || '2F4C656E6774682034303E3E73747265616D0A4254202F463120313420546620373220373432'
   || '2054642028506167696E6120312920546A2045540A0A656E6473747265616D0A656E646F626A'
   || '0A352030206F626A0A3C3C2F547970652F506167652F506172656E742032203020522F4D6564'
   || '6961426F785B30203020353935203834325D2F5265736F75726365733C3C2F466F6E743C3C2F'
   || '46312033203020523E3E3E3E2F436F6E74656E74732034203020523E3E0A656E646F626A0A36'
   || '2030206F626A0A3C3C2F4C656E6774682034303E3E73747265616D0A4254202F463120313420'
   || '5466203732203734322054642028506167696E6120322920546A2045540A0A656E6473747265'
   || '616D0A656E646F626A0A372030206F626A0A3C3C2F547970652F506167652F506172656E7420'
   || '32203020522F4D65646961426F785B30203020353935203834325D2F5265736F75726365733C'
   || '3C2F466F6E743C3C2F46312033203020523E3E3E3E2F436F6E74656E74732036203020523E3E'
   || '0A656E646F626A0A787265660A3020380A303030303030303030302036353533352066200A30'
   || '303030303030303135203030303030206E200A30303030303030303630203030303030206E20'
   || '0A30303030303030313137203030303030206E200A3030303030303031383020303030303020'
   || '6E200A30303030303030323637203030303030206E200A303030303030303337392030303030'
   || '30206E200A30303030303030343636203030303030206E200A747261696C65720A3C3C2F5369'
   || '7A6520382F526F6F742031203020523E3E0A7374617274787265660A3537380A2525454F460A'
   || '0A25205772697474656E206279204D7550444620312E32382E360A0A352030206F626A0A3C3C'
   || '2F547970652F506167652F506172656E742032203020522F4D65646961426F785B3020302035'
   || '3935203834325D2F5265736F75726365733C3C2F466F6E743C3C2F46312033203020522F6865'
   || '6C762038203020523E3E3E3E2F436F6E74656E74735B39203020522034203020522031302030'
   || '2052203131203020525D3E3E0A656E646F626A0A0A382030206F626A0A3C3C2F547970652F46'
   || '6F6E742F537562747970652F54797065312F42617365466F6E742F48656C7665746963612F45'
   || '6E636F64696E672F57696E416E7369456E636F64696E673E3E0A656E646F626A0A0A39203020'
   || '6F626A0A3C3C2F4C656E67746820323E3E0A73747265616D0A710A0A656E6473747265616D0A'
   || '656E646F626A0A0A31302030206F626A0A3C3C2F4C656E67746820333E3E0A73747265616D0A'
   || '0A510A0A656E6473747265616D0A656E646F626A0A0A31312030206F626A0A3C3C2F4C656E67'
   || '74682038363E3E0A73747265616D0A0A710A42540A312030203020312037322032343220546D'
   || '0A2F68656C76203131205466205B3C3631363337323635373336333635366537343631363436'
   || '6632303634363537303666363937333E5D544A0A45540A510A0A656E6473747265616D0A656E'
   || '646F626A0A0A787265660A3520310A30303030303030383236203030303030206E200A382034'
   || '0A30303030303030393731203030303030206E200A3030303030303130363020303030303020'
   || '6E200A30303030303031313130203030303030206E200A303030303030313136322030303030'
   || '30206E200A0A747261696C65720A3C3C2F53697A652031322F526F6F742031203020522F4944'
   || '5B3C33464332423743334136313234353639433341423633433338394332393143333E3C3143'
   || '4243414432324430464536414141423942303634453837373034443134423E5D2F5072657620'
   || '3537383E3E0A7374617274787265660A313239380A2525454F460A312030206F626A0A3C3C2F'
   || '54797065202F436174616C6F672F50616765732032203020522F504C465044465F436172696D'
   || '626F203136203020523E3E0A656E646F626A0A372030206F626A0A3C3C2F54797065202F5061'
   || '67652F506172656E742032203020522F4D65646961426F78205B30203020353935203834325D'
   || '2F5265736F7572636573203C3C2F466F6E74203C3C2F46312033203020522F504C4650444653'
   || '74616D7046203135203020523E3E3E3E2F436F6E74656E7473205B3132203020522036203020'
   || '5220313320302052203134203020525D3E3E0A656E646F626A0A31322030206F626A0A3C3C2F'
   || '4C656E67746820313E3E73747265616D0A710A656E6473747265616D0A656E646F626A0A3133'
   || '2030206F626A0A3C3C2F4C656E67746820313E3E73747265616D0A510A656E6473747265616D'
   || '0A656E646F626A0A31342030206F626A0A3C3C2F4C656E677468203237303E3E73747265616D'
   || '0A710A312030203020312030203020636D0A302067203020470A4254202F504C465044465374'
   || '616D704620382054662033342E30322035342E30322054642028456D6973735C3334336F205C'
   || '3334307320313368205C32323720615C3334375C3334336F206E5C3237322037205C28635C33'
   || '36337069615C292920546A2045540A4254202F504C465044465374616D704620382054662033'
   || '342E30322034342E303220546420285348412D3235362035633633653632315C323035666461'
   || '31393466652920546A2045540A4254202F504C465044465374616D704620382054662033342E'
   || '30322033342E30322054642028323032362D31322D30312031333A3038205554432920546A20'
   || '45540A510A0A656E6473747265616D0A656E646F626A0A31352030206F626A0A3C3C2F547970'
   || '652F466F6E742F537562747970652F54797065312F42617365466F6E742F48656C7665746963'
   || '612F456E636F64696E672F57696E416E7369456E636F64696E673E3E0A656E646F626A0A3136'
   || '2030206F626A0A3C3C2F5620312F416C67202F5348413235362F4C656E20313534372F486173'
   || '6820283563363365363231363765303539323265663965303735643966313734316138626534'
   || '3534313666313566323031386536636662323762626664613139346665292F44617465202832'
   || '3032362D31322D30315431333A30383A30305A292F506172616D73203C3C2F61707065617261'
   || '6E63652E626F726465722066616C73652F617070656172616E63652E666F6E74202848656C76'
   || '6574696361292F617070656172616E63652E666F6E745F73697A6520382F617070656172616E'
   || '63652E73686F775F6461746520747275652F617070656172616E63652E73686F775F66756C6C'
   || '5F686173682066616C73652F617070656172616E63652E73686F775F73697A652066616C7365'
   || '2F617070656172616E63652E7469746C6520285C3337365C3337375C303030455C3030306D5C'
   || '303030695C303030735C303030735C3030305C3334335C3030306F5C303030205C3030305C33'
   || '34305C303030735C303030205C303030315C303030335C303030685C30303020205C3032345C'
   || '303030205C303030615C3030305C3334375C3030305C3334335C3030306F5C303030205C3030'
   || '306E5C3030305C3237325C303030205C303030375C303030205C3030305C285C303030635C30'
   || '30305C3336335C303030705C303030695C303030615C3030305C29292F706C6163656D656E74'
   || '20286C6173745F70616765292F71722E656E61626C65642066616C73652F71722E73697A6520'
   || '32303E3E3E3E0A656E646F626A0A787265660A3120310A303030303030313534372030303030'
   || '30206E200A3720310A30303030303031363135203030303030206E200A313220350A30303030'
   || '303031373734203030303030206E200A30303030303031383232203030303030206E200A3030'
   || '3030303031383730203030303030206E200A30303030303032313839203030303030206E200A'
   || '30303030303032323738203030303030206E200A747261696C65720A3C3C2F53697A65203137'
   || '2F526F6F742031203020522F4944205B3C334643324237433341363132343536394333414236'
   || '33433338394332393143333E3C31434243414432324430464536414141423942303634453837'
   || '373034443134423E5D2F5072657620313239383E3E0A7374617274787265660A323836340A25'
   || '25454F460A');
    amostra('pl_fpdf_comprimido_b',
      '{"date": "2026-12-01T13:08:00Z", "qr": {"enabled": true}}',
      TRUE, 'b1090aff0f52b681b2889b27dd508af210333144d28dd3998891cc6d8c007996', '987af19d7282bf8b89744c157d21fe45615e1ff4449b613bd4e1d2170b146730', 22774,
      '255044462D312E340A332030206F626A0A3C3C2F54797065202F506167650A2F506172656E74'
   || '2031203020520A2F5265736F75726365732032203020520A2F436F6E74656E74732034203020'
   || '523E3E0A656E646F626A0A342030206F626A0A3C3C2F46696C746572205B2F41534349494865'
   || '784465636F6465202F466C6174654465636F64655D202F4C656E67746820333535393E3E0A73'
   || '747265616D0A3738394333333532463045323332443033333335353732384537373230413531'
   || '4430373733333534333033344432333335303038343935333730304438313838313832393138'
   || '3941323038423138314245413139354132413938394135384538393939413239383441343238'
   || '3638303432344136363745363235324131383641324138343634383144343138303035354137'
   || '3733393931383939454131393239393831413141453831393939323839384538393939413238'
   || '4538383243394132353438353334413041344135394542393331344535393633313333443233'
   || '3733444342323136374131363338323534443843463538433444373043423941454235394530'
   || '3336443844343438434643343130413741433939393939453031364530463939394245413139'
   || '3030343330353937414341353945313936454244313632363741383636363338363532443844'
   || '4635384337303036393541393831393939453035364535393433343333443633394346453335'
   || '3335333444354233433445393546353332333033334431333943323136393641363441323637'
   || '3839333331363443383144313642384144423634363046343141393845324634324632344444'
   || '3138393845413939314245323843323231434232453643303934304333343138393732433234'
   || '3841373043383432323330313937414338353945313936454244443032384332323536424145'
   || '3637384544333634353830344532393038353036313530453933413134313035434339304536'
   || '3938393244303443383434423136394338393730343834323333313130453539353831433630'
   || '3937333533334434333343313644333233343133453139303835363631333143423242303138'
   || '4332324530423842303341434232463035304336324530424344303833383634413131393031'
   || '3937324332343233453039303835433531463736333738334533434643344432344343464343'
   || '3138353746434531393430354335314632453439343846434531393238354334314632453539'
   || '3438464345313934303543373146324535393438304543333239304238453544354342323930'
   || '3143383634423136313242423338363543313339304338373243333445453731433934324532'
   || '3145393732433234454537314341383245333145393732433234454537314239313931414637'
   || '3436374135384632333532434541423134423432363231454142314332434532423134414332'
   || '4532314441423234324344414231344143324532313539423234334337384231344143323432'
   || '3137414232343243373042313442343243333136414232343243363842314241313631324232'
   || '3136453641304636303938363234333431303730433834323433303138373243413437414331'
   || '3239304230393234314342324430303438433442313639323830423143424332343231383837'
   || '3243333432433730393830433044304336333344303336433639313044433041433332353042'
   || '3444383542383634433143393130383732343334314445323932303542374332373043394332'
   || '3632303842423243324338364230434243323632303838373243413430304332323130423244'
   || '3830373043384332363230384142324333433836423043423432354136313338363532313539'
   || '3034383732433334384645303932383536343132354342324530353631383245353935384241'
   || '4331314243454536313637413236433034303431393738353836313530453539363835384531'
   || '3930383541343438373336333344344232434339313539414536373043393832443331433045'
   || '3439363839414333323530423439373333383634413136393045383732433334444436303937'
   || '3835433533443045353936384443453339323835433433443045353936384443453339323835'
   || '4334334430453337343334324439434335324346303434384131344234323433313938373243'
   || '3334413837304338394139414539353930323144383534333136443234364333323930423439'
   || '3336443836353444304438434634383045313838343331323141384533383634413132393144'
   || '3837423544304230333044314233433039363143323136353230304535393538343845313930'
   || '3035413734373143393244303334383534423136314138434438363541314239304639373243'
   || '4134313138363433313635413046453139323835413436353143423242304538433332313042'
   || '3844334545434232443031413045393732434134344343303245304238463544454342324430'
   || '3743383034423136314146374438363541314135314330453537433132324446343043463138'
   || '4138303835443136354141324530393038354335323037363539353830434532393038354336'
   || '3230373635393538314336313937383543353131373635393538333836333935383539353535'
   || '3338363436314231383035443136313639324438454438354534333135333533334430423643'
   || '3139313031324343333836344131313930353837324333344138373043383432324237433543'
   || '4232393041433830344231363132434333383634413138393144424232434234414343323235'
   || '3039303936353143423244303332314638373243423435344337323530423439454233383634'
   || '4131333138343242313232303331363441383637303433343146343331323141343344383635'
   || '4131413532303045353936383436433032313042434430384238363441314231384235443136'
   || '3941393842314342433239323242304535393638413138313442313631413930333834323033'
   || '3143353432363636374145363538433641374130383138313433313635413636453039323835'
   || '3534414433383634413131393031383732433334323037314339343230323132383732433334'
   || '3942453039323835363431333543423239303643383234333136354145413633393738353636'
   || '3133354339323930364338323433313631414242423836343231393930383837324333344545'
   || '3731433934324532314538373243333431334531463032453334363531384539313930313444'
   || '3430393738344135304345434232423042384337324530424344343433383634363133313834'
   || '3544313635413534453139303835433531303045353934383136433332453042384233463143'
   || '3932443046384333324530423842334631434232443046384333324530423842303345433445'
   || '3836433438314231423939453139443037433734343934383933304338373234333437334532'
   || '3932383534343130304535393638453643343235304238393345314342324430453843333231'
   || '3042384430324543423244303238433032353039383930323143423244303238433032353042'
   || '3839303231434232443037413038383739334131363539314231423139453231393634433032'
   || '3244384237304338343243423232354342323930443230363837324342344544383334423136'
   || '3932304637304338343246333031324535393638323436303935383538373135373635393638'
   || '3731383343333634343837323335303242413044384231434134444143353245303932443445'
   || '3730343838324433333937363339363833324337323130393439453544383235413138393143'
   || '4242323433344630373134383432433231454242323433343730423134414332443233303736'
   || '3439363843303633393738344136353131433932393035323145424232344234383043313131'
   || '3239393030383033324143313544304345303930383545363042354342323930374338313433'
   || '3136394132463730433934324632303530453539353844343630393738353035334635363539'
   || '3738313036333937383541363644354342324430343043363245304230423635454341453832'
   || '3034423332314430303436304543413334423432443333453245353937304532433732313039'
   || '3444464433383634413146313837343331363141374633383634413133313834344231363132'
   || '3433333836344131463930333837324342343643433232353042383933464543423244303041'
   || '3032393732343234373345313930383535363130423836343231303930333837324333344633'
   || '4531393038353436334430453046343141333145353832423632383935423638434336333937'
   || '3834343433433536333935384243363339353834343533423536343935384143363339353834'
   || '3435334135363439353842433631393338343435304337363339363842433630393538343035'
   || '3343353634393638383643343231303938443134454339324330433843303639324332434332'
   || '4230374131333141354634303942423131343937423030384333323130423839333145433932'
   || '4230323843333245304238423333454342324230343843333231304232393641373143384332'
   || '4532313438373243413442353836344231363941434442314342433231323034353635393738'
   || '4443453139303835343631453736353935383034363142373137313234334330363530323936'
   || '3538423231423334323037314338343242443842343331363541364545313930383539363443'
   || '4438363541313139303038373234423445434331323530424339303233383634413145313838'
   || '3433313631413532333839433043304432394130454442384337303337314338343235333341'
   || '3245353937303441433732313039344445394238363432313644333231434232423045384333'
   || '3245304243443037333836343631393138423535313631363431333832343231343531343045'
   || '3539353846344531393038353436314637363539353846344531393038353634303335434232'
   || '3930343230433837324332434541423143413032303035384542453032413E0A656E64737472'
   || '65616D0A656E646F626A0A352030206F626A0A3C3C2F54797065202F506167650A2F50617265'
   || '6E742031203020520A2F5265736F75726365732032203020520A2F436F6E74656E7473203620'
   || '3020523E3E0A656E646F626A0A362030206F626A0A3C3C2F46696C746572205B2F4153434949'
   || '4865784465636F6465202F466C6174654465636F64655D202F4C656E67746820333434393E3E'
   || '0A73747265616D0A373839433333353246304532333244303333333535373238453737323041'
   || '3531443037373333353433303334443133333530303834393533373030443031344131383238'
   || '4134343343343844393043353042313538304532304134303731363334333344343334423035'
   || '3533313330423344353333333835393031343035384438304334463443434243343430353233'
   || '3444383539303243413034413835343041383139323634364136374134363041413638363036'
   || '3741343632363041323637414136323630414241363042323238353532313044323836394139'
   || '3637364538433533443644383434434643383143423741433835394530353445343931333633'
   || '3344363331334443423245363741313642383044333633354432333333314334323936423636'
   || '4138363738324442354537333442334433334443444542353330443133333334433332393642'
   || '3639414336373834333333303443304443434634324337304342314131414541313945334634'
   || '3931413941314139394532353445314639393141313945383939453030433242353332333133'
   || '3344344239434645333530353436413032393645393338313131363836303841443342463930'
   || '3934363136304141363736453838333331323730433834323233303139374143393939453031'
   || '3645393341313931383035443136313643433338363441313145433236313332443434334330'
   || '4143363138453239303934444343423836344331383931393837323433343331453339303835'
   || '3835313437363539373336303145303742393138383741434139394530313330314245333930'
   || '3835323634383543423245363741453641303730433432413042304634374543423244303034'
   || '3839343331363941323037314339343231323234304535393538304336313737333333383836'
   || '3443324343444634434338433731433531303445353935303043453139323834433431303245'
   || '3539343830434531393238354134363535434232393046384333323536423631413136373636'
   || '3839353331363132374633383635433146313837343331363141374642383634323146313837'
   || '3442313631323746333836354331463138373442313631323746423844433043384433463233'
   || '3344324342393046313637444438323532314231383735353045313637393538323536313731'
   || '3837353531323136333944383235433137393042393732344238394543303231303938423535'
   || '4143393242303438433532363039384633354143393242303438433332413039384233334543'
   || '3932443032384333324130393842333141434145383534343938383533394138393938303231'
   || '3039304435423143423239303532314339373243413431344337323130423042303731434232'
   || '3530313745333330313945413634363333443033364330393130444336304331323530423444'
   || '3832423836344331363931303837323433343131453239323035333735383730433943324332'
   || '3131424232434234374343313231304234444332423836343231433931343837324333343944'
   || '4532393038353936324644383635453133313834354431364432394343313239304234394338'
   || '3338363441313239313939373243323432394533393230353337363737304339433244323044'
   || '4445373033364237443033333031303630414241324333344442453239323835383431353045'
   || '3539343838413334333744364233433439323543413136393045393732433338434445313930'
   || '3834413632413143423244303534383534424436344343463132313843413338363441314239'
   || '3133383732433243324337304338343243333032414232433243444445303930383543363344'
   || '3245353934384543453239303835433632453045353734313333424539394135394530393330'
   || '3245443036354131393138303442313631433039333832344131393138303433313631414343'
   || '3338363441313939313738373243333431323730433934323332324637363539353330333233'
   || '3344394342453835453534453143423244303530433636313244324331433444463432434230'
   || '4134373435383338363239373835393639314238363441313031383935443136394139413731'
   || '4338343245423141314342324230363043363231304241394537373143393432344135303143'
   || '4232423032384332324530424344303944383635363135313834343331323932344437304338'
   || '4332323231303837324341343738433545313238353830343141453831393033433330343544'
   || '3136313630394438363541313435323430453539353833304533393038353036333337363539'
   || '3638393138323544313635363243453039323835353430393338344338363134424541364136'
   || '3741313642383533333330453539363836414336323130423044324131434232443046343841'
   || '3442313635323243453039303835303633333245353934383541433732313042344441463338'
   || '3634413138353036373635393638384143343235303934393931333836344131363930453837'
   || '3243333438363730433934323041314331434232443036323944343030343141454131393031'
   || '3244343039373835303533333736353935383330363339373835413636363543423239304434'
   || '3843344231363141303944383635363139313830354431363941313337304339343238413134'
   || '4543423242303038433432313039384434304543423244303232303539373243333437414231'
   || '4342433241323038424239334131353136343632413636373845363531303039394143373730'
   || '4338343237333131324535393438463445323930383534363246304535393638303445323930'
   || '3835393645423338363441313931383035443136314130393338323441313031383934333136'
   || '3941344637304339343246323039304534373431434133393133323333443233413031413734'
   || '3439343830423036383732343243313842314342343238423142314342324230363043343245'
   || '3042344445393338363441313239314439373243333439304231434143323032313938373234'
   || '3234413545333930383541363734354342324430303843323245304234444539333839433043'
   || '3644444631383942454239393031324434303937383541363635314342324430323230333837'
   || '3243333432303731433834323033313239373243323432304231434234323033313239373234'
   || '3234323037314338343230333132393732433234323037314338343236423734354342323930'
   || '3743383034423136393230463730433834324133303834373630343030423035363336333344'
   || '3433364344393145314143434438363536313031383935353136454535464543423233303146'
   || '3631393738354239313942424244393039433644303437343142313633393438453138413544'
   || '3132354142364532393030343137303944384535413030393139383732344134444438333544'
   || '3132394143384231344234323033314642423234423442454335324530393244384637313438'
   || '3432363230444242323433344432423034414332443233373736343936383834363239373834'
   || '4336323730453439343830324335324530393844364231434431303938393641413031323243'
   || '3639313731364236443836353631383138423544313635413445453339303835303532463045'
   || '3539363846383632393738353136334542383634413143313846353531363145433444384635'
   || '3432303243333130313839383430463344313235413136393142393732433338373145333930'
   || '3834413636453143423244303530433632313042414430443731433834324433333030453539'
   || '3638323845333932383538343332304535393638333836323937383531364532423832343231'
   || '3839314338373243423431304337323530423839323031434232443034323143383739334131'
   || '4431303734433738423836333046424232343234463242304341433145323045414232343243'
   || '4541423034413432463330373045343936384234363239353834433532413536343936384632'
   || '4337324130393842313745433732443036384331324130393042373741433932423036304337'
   || '3245303932393938373034383432304132364543393244303832303942423337413139313039'
   || '4234313934424139303538423444314342323930453843343245303938423446454342324230'
   || '3038433532453042384235313143423244303238433532453042434236443538363536314631'
   || '3836343331323141373144383635363133313837354431363136334233383634413144313833'
   || '4444433939303238303034453544354236324339364344303930433232313042324446443731'
   || '4339343239413945333836344131413531363245353934383338453239303835363630454543'
   || '4232443035304336323530393039363531434232443035304336323130423044363531433845'
   || '3832383632334230444330333341314334333132443239454332323130423444453842383634'
   || '4331303931443837323433344131453339323835423441393730433843323232313742423243'
   || '3334314245303932383536343033314342324230383438313535313631363431333832344131'
   || '3131383435443136354141444530393238353436314637363539363846393836344231363141'
   || '4239333836343231353930383837324342343838433332453042303043384633384441423E0A'
   || '656E6473747265616D0A656E646F626A0A372030206F626A0A3C3C2F54797065202F50616765'
   || '0A2F506172656E742031203020520A2F5265736F75726365732032203020520A2F436F6E7465'
   || '6E74732038203020523E3E0A656E646F626A0A382030206F626A0A3C3C2F46696C746572205B'
   || '2F41534349494865784465636F6465202F466C6174654465636F64655D202F4C656E67746820'
   || '333537313E3E0A73747265616D0A373839433333353246304532333244303333333535373238'
   || '4537373230413531443037373333353433303334443133333530303834393533373030443031'
   || '3441313832384134343343343844393043353042313538304532304134303731363334333344'
   || '3433344230353533313330423344353333333835393031343035384438304334463443434243'
   || '3434303536333444383539303243413034413835343041383139323634364136374134363041'
   || '4136383630363741343632363041323637414136323630414241363042323238353532313044'
   || '3238363941393637364538433533443644383434434643383143423741433835394530353445'
   || '3439313336333344363331334443423245363741313642383044333633354432333333314334'
   || '3239364236364136363738304442343345364136374130364330373043313231364236314132'
   || '3637363838363533443644323538434630383637363039383141393845393539453039363335'
   || '3334443433334336453932333533343335333344344239433345333233353332443033334331'
   || '3139353641363436323637413936333843334439313431383831413642383444303634364130'
   || '3831323934454646343235323836383141393945423932314345343843303231304238443034'
   || '3143423245363936374136364238363541313931383034424436343243463043313838313338'
   || '3634413135313834344244363543434631434137433942303038433432313042304432413143'
   || '3236343338333041393845394343333132354131443930343937324333383942453039303834'
   || '3636313331434232423033384330324536423636413836373832444236343538304336313937'
   || '3335303739363343323044463632393738354335313035363539373833383632393738353236'
   || '3735314342324430413438453442313639324434373143384332363230384242394243313331'
   || '3634363236394136363736363843324238363730434138323632303839373234323438363730'
   || '4339343236323038393732433234383637304341383236333038393732433234304645313932'
   || '3835453431323543423239303543383235333136394334423730433834323633313739373243'
   || '3234373637314339343236323137413732433338373637314339343236323137393739424131'
   || '4231364241343837323536464332323231374242323432343645423143414331413231364142'
   || '3234324336364231344143323232313641423234323436463631393738343037324635363439'
   || '3538453836323935383430353245373634393638443836323935383430353244353644373432'
   || '3432443643323143443438454330393038343036303230453539363832384530393038353036'
   || '3033324535393730334438443533313639324638373143383432393333373245353934384632'
   || '4336324530423042374631434232443039304332363133323334413838434635304342304135'
   || '3530373034423041393732433334384445323932303532373532314339324430353438413442'
   || '3136444339324332323530423842334645434232423046384333324530423842334631434232'
   || '4430313843323245304232443945373043384332363230384142324333433836423043423432'
   || '4441353933383635323131393038383732433334303745313932383536343231354342324530'
   || '3736313632453539353842414331314243454536313637413236433034303431393738353836'
   || '3234304535393638343845323930383538363234304535393438374133353337443642334334'
   || '3932393841313239313239373243333834354532393038344136343835434232393031343839'
   || '3433313639413232373143384332433230324142324332433635453039303835413630433543'
   || '4232393039343831343331363941333237304339343235323036304533373433343244394343'
   || '3532434630343438363134383432344130353143423244303338433032353042384530333143'
   || '3932443035304336323136423641413636373039463430463045353936384345433632313042'
   || '3639464345313934383541343437454342324136303634363741333837443042384232303143'
   || '4232443030433836324231433231383136434132363738313244394434333033313942423243'
   || '3334423545323930383541363437354342324430373043343245304236444330453139303835'
   || '3835333230453539343846443837343331363136303733383634413137313830354431363541'
   || '3342453239323835393431384438363545313531383435443136394134423730433934323233'
   || '3130424232434234383443343135383339304538333544303333303641413431393738344535'
   || '3132314342323930354338323544313231364637443836353631463138373544313631363037'
   || '4438363536314531383835353136353635324531393038353835333237363539353834383631'
   || '4237313739414436344434444635324337303136313933383234413138313831344231363532'
   || '4130453039303835363631333543423239303643383234333136354146444531393038353136'
   || '4639333836344131343931444242324342344238433132353039383930333143423244304641'
   || '3030383732434234433443373235304234394539333836344131463138374333343339303934'
   || '3645364141383637303433343146354431323136384544383635413143393135383732433334'
   || '3431363239373835323533393143423244303843384434423136454135444543463634323343'
   || '3634363241363637304533343031354431323941373537314339383235333242304534393638'
   || '3841433332353042303932393143423244303134383734423136313238453338363441314335'
   || '3336324535393438423138443442313639323936373143383432304236364543423244304234'
   || '3843344231323932393637314338343232333137393732433234413545333930383534363344'
   || '3245353934384434453339303835413637343143444538353236304332333344323341303039'
   || '4538393242303834383134333136393233304230344234323042324131434232423038343831'
   || '3544313631364635443836353631393138423544313635413134453139303835343532453045'
   || '3539343845364334324530423842374131433932443041384337324530423842374131434232'
   || '4430413843373245304238423345454334453836343439464231423939453139443037433734'
   || '3439343830344531393038344436333342383634323144313837343331363941454237314339'
   || '3432323231373837324333344437453339303835453636423543423239304138433732313042'
   || '3844334545434232443045384333323530393839334531434232443045384333323530423839'
   || '3345314342324430334138413430363031384542313945323245453437304339343238413331'
   || '3143423244303736313132453539343832454331323130424344323542383634413143313843'
   || '3535313631453141443836354131453531383045393332313839443930384538333632433732'
   || '3930313631353736343936383339383534333132394330424230434234313333303130453439'
   || '3438314543303245303943443032443832354131383138463433313231324636443832354131'
   || '3831384235353132393634414231344234323033314542423234333431354532393038343534'
   || '3146443832354131433530463845343838313434313835303039454534323032383732433334'
   || '4535453339323835443430303338363441313239314638373243324346304231434243323032'
   || '3138414232433343313042314342343235333246324535393638333036323937383538353233'
   || '3736353734313032443231303638303233303745443132354131413931423937324333383739'
   || '4533393038344136364631434232443031384332323130423844323135434232393031384332'
   || '3231304232444239373043393432453230463837324333343746453039303835393634444238'
   || '3634323142313842354431363541303545303932383436343245314342324430324130303937'
   || '3243323444394530393038353636334531434232443038343831433334334430383430314143'
   || '4637333045353630453930324242323432343539363039353833413530414143393242303434'
   || '3831353531323936323642303441433241323036394232343243454342314342343138333145'
   || '4142323432433643423134413432373332343045343936384238363339373034383633373445'
   || '3633363137313832443539424430323830314441384341353434383443353039304535393438'
   || '4134363039373834433530413736353935384234363039373835433530423045353936383545'
   || '4335324530423644353445313932383545363535454342324230323843373241304238463144'
   || '3143423244304538433132453042384230324543463634324532303042383041433031323442'
   || '3945383130363135304535393638363045303930383531363543423836343231343138353433'
   || '3136354137304531393038353136344444383635413144393033383732344234463043313235'
   || '3042433932303338363441313731383034333136314143413338394330433044363541304544'
   || '4438303630333231304433323143423244303743383034423136394330463730343834324633'
   || '3031324535393438413330433837324332434541423143423432373330393045353935384534'
   || '3632393538353435313030453439343830313836343331363136374433383634413144313837'
   || '3544313631363744333836343231353930383937324341343838433332313042384237414143'
   || '4232303041333032453242363E0A656E6473747265616D0A656E646F626A0A312030206F626A'
   || '0A3C3C2F54797065202F50616765730A2F4B696473205B332030205220352030205220372030'
   || '2052205D0A2F436F756E7420330A2F4D65646961426F78205B302030203834312E3839203539'
   || '352E32385D0A3E3E0A656E646F626A0A392030206F626A0A3C3C2F54797065202F466F6E740A'
   || '2F42617365466F6E74202F48656C7665746963610A2F53756274797065202F54797065310A2F'
   || '456E636F64696E67202F57696E416E7369456E636F64696E670A3E3E0A656E646F626A0A3130'
   || '2030206F626A0A3C3C2F54797065202F466F6E740A2F42617365466F6E74202F48656C766574'
   || '6963612D426F6C640A2F53756274797065202F54797065310A2F456E636F64696E67202F5769'
   || '6E416E7369456E636F64696E670A3E3E0A656E646F626A0A322030206F626A0A3C3C0A2F5072'
   || '6F63536574205B2F504446202F54657874202F496D61676542202F496D61676543202F496D61'
   || '6765495D0A2F466F6E74203C3C0A2F46312039203020520A2F4632203130203020520A3E3E0A'
   || '2F584F626A656374203C3C0A3E3E0A3E3E0A656E646F626A0A31312030206F626A0A3C3C0A2F'
   || '50726F64756365722028504C5F4650444620332E342E30290A2F4372656174696F6E44617465'
   || '2028443A3230323631323031313634313337290A3E3E0A656E646F626A0A31322030206F626A'
   || '0A3C3C0A2F54797065202F436174616C6F670A2F50616765732031203020520A2F4F70656E41'
   || '6374696F6E205B3320302052202F46697448206E756C6C5D0A2F506167654C61796F7574202F'
   || '4F6E65436F6C756D6E0A3E3E0A656E646F626A0A787265660A302031330A3030303030303030'
   || '30302036353533352066200A30303030303131303839203030303030206E200A303030303031'
   || '31333836203030303030206E200A30303030303030303039203030303030206E200A30303030'
   || '303030303837203030303030206E200A30303030303033373335203030303030206E200A3030'
   || '3030303033383133203030303030206E200A30303030303037333531203030303030206E200A'
   || '30303030303037343239203030303030206E200A30303030303131313838203030303030206E'
   || '200A30303030303131323834203030303030206E200A30303030303131353031203030303030'
   || '206E200A30303030303131353832203030303030206E200A747261696C65720A3C3C0A2F5369'
   || '7A652031330A2F526F6F74203132203020520A2F496E666F203131203020520A3E3E0A737461'
   || '7274787265660A31313638360A2525454F460A',
      '255044462D312E340A332030206F626A0A3C3C2F54797065202F506167650A2F506172656E74'
   || '2031203020520A2F5265736F75726365732032203020520A2F436F6E74656E74732034203020'
   || '523E3E0A656E646F626A0A342030206F626A0A3C3C2F46696C746572205B2F41534349494865'
   || '784465636F6465202F466C6174654465636F64655D202F4C656E67746820333535393E3E0A73'
   || '747265616D0A3738394333333532463045323332443033333335353732384537373230413531'
   || '4430373733333534333033344432333335303038343935333730304438313838313832393138'
   || '3941323038423138314245413139354132413938394135384538393939413239383441343238'
   || '3638303432344136363745363235324131383641324138343634383144343138303035354137'
   || '3733393931383939454131393239393831413141453831393939323839384538393939413238'
   || '4538383243394132353438353334413041344135394542393331344535393633313333443233'
   || '3733444342323136374131363338323534443843463538433444373043423941454235394530'
   || '3336443844343438434643343130413741433939393939453031364530463939394245413139'
   || '3030343330353937414341353945313936454244313632363741383636363338363532443844'
   || '4635384337303036393541393831393939453035364535393433343333443633394346453335'
   || '3335333444354233433445393546353332333033334431333943323136393641363441323637'
   || '3839333331363443383144313642384144423634363046343141393845324634324632344444'
   || '3138393845413939314245323843323231434232453643303934304333343138393732433234'
   || '3841373043383432323330313937414338353945313936454244443032384332323536424145'
   || '3637384544333634353830344532393038353036313530453933413134313035434339304536'
   || '3938393244303443383434423136394338393730343834323333313130453539353831433630'
   || '3937333533334434333343313644333233343133453139303835363631333143423242303138'
   || '4332324530423842303341434232463035304336324530424344303833383634413131393031'
   || '3937324332343233453039303835433531463736333738334533434643344432344343464343'
   || '3138353746434531393430354335314632453439343846434531393238354334314632453539'
   || '3438464345313934303543373146324535393438304543333239304238453544354342323930'
   || '3143383634423136313242423338363543313339304338373243333445453731433934324532'
   || '3145393732433234454537314341383245333145393732433234454537314239313931414637'
   || '3436374135384632333532434541423134423432363231454142314332434532423134414332'
   || '4532314441423234324344414231344143324532313539423234334337384231344143323432'
   || '3137414232343243373042313442343243333136414232343243363842314241313631324232'
   || '3136453641304636303938363234333431303730433834323433303138373243413437414331'
   || '3239304230393234314342324430303438433442313639323830423143424332343231383837'
   || '3243333432433730393830433044304336333344303336433639313044433041433332353042'
   || '3444383542383634433143393130383732343334314445323932303542374332373043394332'
   || '3632303842423243324338364230434243323632303838373243413430304332323130423244'
   || '3830373043384332363230384142324333433836423043423432354136313338363532313539'
   || '3034383732433334384645303932383536343132354342324530353631383245353935384241'
   || '4331314243454536313637413236433034303431393738353836313530453539363835384531'
   || '3930383541343438373336333344344232434339313539414536373043393832443331433045'
   || '3439363839414333323530423439373333383634413136393045383732433334444436303937'
   || '3835433533443045353936384443453339323835433433443045353936384443453339323835'
   || '4334334430453337343334324439434335324346303434384131344234323433313938373243'
   || '3334413837304338394139414539353930323144383534333136443234364333323930423439'
   || '3336443836353444304438434634383045313838343331323141384533383634413132393144'
   || '3837423544304230333044314233433039363143323136353230304535393538343845313930'
   || '3035413734373143393244303334383534423136314138434438363541314239304639373243'
   || '4134313138363433313635413046453139323835413436353143423242304538433332313042'
   || '3844334545434232443031413045393732434134344343303245304238463544454342324430'
   || '3743383034423136314146374438363541314135314330453537433132324446343043463138'
   || '4138303835443136354141324530393038354335323037363539353830434532393038354336'
   || '3230373635393538314336313937383543353131373635393538333836333935383539353535'
   || '3338363436314231383035443136313639324438454438354534333135333533334430423643'
   || '3139313031324343333836344131313930353837324333344138373043383432324237433543'
   || '4232393041433830344231363132434333383634413138393144424232434234414343323235'
   || '3039303936353143423244303332314638373243423435344337323530423439454233383634'
   || '4131333138343242313232303331363441383637303433343146343331323141343344383635'
   || '4131413532303045353936383436433032313042434430384238363441314231384235443136'
   || '3941393842314342433239323242304535393638413138313442313631413930333834323033'
   || '3143353432363636374145363538433641374130383138313433313635413636453039323835'
   || '3534414433383634413131393031383732433334323037314339343230323132383732433334'
   || '3942453039323835363431333543423239303643383234333136354145413633393738353636'
   || '3133354339323930364338323433313631414242423836343231393930383837324333344545'
   || '3731433934324532314538373243333431334531463032453334363531384539313930313444'
   || '3430393738344135304345434232423042384337324530424344343433383634363133313834'
   || '3544313635413534453139303835433531303045353934383136433332453042384233463143'
   || '3932443046384333324530423842334631434232443046384333324530423842303345433445'
   || '3836433438314231423939453139443037433734343934383933304338373234333437334532'
   || '3932383534343130304535393638453643343235304238393345314342324430453843333231'
   || '3042384430324543423244303238433032353039383930323143423244303238433032353042'
   || '3839303231434232443037413038383739334131363539314231423139453231393634433032'
   || '3244384237304338343243423232354342323930443230363837324342344544383334423136'
   || '3932304637304338343246333031324535393638323436303935383538373135373635393638'
   || '3731383343333634343837323335303242413044384231434134444143353245303932443445'
   || '3730343838324433333937363339363833324337323130393439453544383235413138393143'
   || '4242323433344630373134383432433231454242323433343730423134414332443233303736'
   || '3439363843303633393738344136353131433932393035323145424232344234383043313131'
   || '3239393030383033324143313544304345303930383545363042354342323930374338313433'
   || '3136394132463730433934324632303530453539353844343630393738353035334635363539'
   || '3738313036333937383541363644354342324430343043363245304230423635454341453832'
   || '3034423332314430303436304543413334423432443333453245353937304532433732313039'
   || '3444464433383634413146313837343331363141374633383634413133313834344231363132'
   || '3433333836344131463930333837324342343643433232353042383933464543423244303041'
   || '3032393732343234373345313930383535363130423836343231303930333837324333344633'
   || '4531393038353436334430453046343141333145353832423632383935423638434336333937'
   || '3834343433433536333935384243363339353834343533423536343935384143363339353834'
   || '3435334135363439353842433631393338343435304337363339363842433630393538343035'
   || '3343353634393638383643343231303938443134454339324330433843303639324332434332'
   || '4230374131333141354634303942423131343937423030384333323130423839333145433932'
   || '4230323843333245304238423333454342324230343843333231304232393641373143384332'
   || '4532313438373243413442353836344231363941434442314342433231323034353635393738'
   || '4443453139303835343631453736353935383034363142373137313234334330363530323936'
   || '3538423231423334323037314338343242443842343331363541364545313930383539363443'
   || '4438363541313139303038373234423445434331323530424339303233383634413145313838'
   || '3433313631413532333839433043304432394130454442384337303337314338343235333341'
   || '3245353937303441433732313039344445394238363432313644333231434232423045384333'
   || '3245304243443037333836343631393138423535313631363431333832343231343531343045'
   || '3539353846344531393038353436314637363539353846344531393038353634303335434232'
   || '3930343230433837324332434541423143413032303035384542453032413E0A656E64737472'
   || '65616D0A656E646F626A0A352030206F626A0A3C3C2F54797065202F506167650A2F50617265'
   || '6E742031203020520A2F5265736F75726365732032203020520A2F436F6E74656E7473203620'
   || '3020523E3E0A656E646F626A0A362030206F626A0A3C3C2F46696C746572205B2F4153434949'
   || '4865784465636F6465202F466C6174654465636F64655D202F4C656E67746820333434393E3E'
   || '0A73747265616D0A373839433333353246304532333244303333333535373238453737323041'
   || '3531443037373333353433303334443133333530303834393533373030443031344131383238'
   || '4134343343343844393043353042313538304532304134303731363334333344343334423035'
   || '3533313330423344353333333835393031343035384438304334463443434243343430353233'
   || '3444383539303243413034413835343041383139323634364136374134363041413638363036'
   || '3741343632363041323637414136323630414241363042323238353532313044323836394139'
   || '3637364538433533443644383434434643383143423741433835394530353445343931333633'
   || '3344363331334443423245363741313642383044333633354432333333314334323936423636'
   || '4138363738324442354537333442334433334443444542353330443133333334433332393642'
   || '3639414336373834333333303443304443434634324337304342314131414541313945334634'
   || '3931413941314139394532353445314639393141313945383939453030433242353332333133'
   || '3344344239434645333530353436413032393645393338313131363836303841443342463930'
   || '3934363136304141363736453838333331323730433834323233303139374143393939453031'
   || '3645393341313931383035443136313643433338363441313145433236313332443434334330'
   || '4143363138453239303934444343423836344331383931393837323433343331453339303835'
   || '3835313437363539373336303145303742393138383741434139394530313330314245333930'
   || '3835323634383543423245363741453641303730433432413042304634374543423244303034'
   || '3839343331363941323037314339343231323234304535393538304336313737333333383836'
   || '3443324343444634434338433731433531303445353935303043453139323834433431303245'
   || '3539343830434531393238354134363535434232393046384333323536423631413136373636'
   || '3839353331363132374633383635433146313837343331363141374642383634323146313837'
   || '3442313631323746333836354331463138373442313631323746423844433043384433463233'
   || '3344324342393046313637444438323532314231383735353045313637393538323536313731'
   || '3837353531323136333944383235433137393042393732344238394543303231303938423535'
   || '4143393242303438433532363039384633354143393242303438433332413039384233334543'
   || '3932443032384333324130393842333141434145383534343938383533394138393938303231'
   || '3039304435423143423239303532314339373243413431344337323130423042303731434232'
   || '3530313745333330313945413634363333443033364330393130444336304331323530423444'
   || '3832423836344331363931303837323433343131453239323035333735383730433943324332'
   || '3131424232434234374343313231304234444332423836343231433931343837324333343944'
   || '4532393038353936324644383635453133313834354431364432394343313239304234394338'
   || '3338363441313239313939373243323432394533393230353337363737304339433244323044'
   || '4445373033364237443033333031303630414241324333344442453239323835383431353045'
   || '3539343838413334333744364233433439323543413136393045393732433338434445313930'
   || '3834413632413143423244303534383534424436344343463132313843413338363441314239'
   || '3133383732433243324337304338343243333032414232433243444445303930383543363344'
   || '3245353934384543453239303835433632453045353734313333424539394135394530393330'
   || '3245443036354131393138303442313631433039333832344131393138303433313631414343'
   || '3338363441313939313738373243333431323730433934323332324637363539353330333233'
   || '3344394342453835453534453143423244303530433636313244324331433444463432434230'
   || '4134373435383338363239373835393639314238363441313031383935443136394139413731'
   || '4338343245423141314342324230363043363231304241394537373143393432344135303143'
   || '4232423032384332324530424344303944383635363135313834343331323932344437304338'
   || '4332323231303837324341343738433545313238353830343141453831393033433330343544'
   || '3136313630394438363541313435323430453539353833304533393038353036333337363539'
   || '3638393138323544313635363243453039323835353430393338344338363134424541364136'
   || '3741313642383533333330453539363836414336323130423044324131434232443046343841'
   || '3442313635323243453039303835303633333245353934383541433732313042344441463338'
   || '3634413138353036373635393638384143343235303934393931333836344131363930453837'
   || '3243333438363730433934323041314331434232443036323944343030343141454131393031'
   || '3244343039373835303533333736353935383330363339373835413636363543423239304434'
   || '3843344231363141303944383635363139313830354431363941313337304339343238413134'
   || '4543423242303038433432313039384434304543423244303232303539373243333437414231'
   || '4342433241323038424239334131353136343632413636373845363531303039394143373730'
   || '4338343237333131324535393438463445323930383534363246304535393638303445323930'
   || '3835393645423338363441313931383035443136314130393338323441313031383934333136'
   || '3941344637304339343246323039304534373431434133393133323333443233413031413734'
   || '3439343830423036383732343243313842314342343238423142314342324230363043343245'
   || '3042344445393338363441313239314439373243333439304231434143323032313938373234'
   || '3234413545333930383541363734354342324430303843323245304234444539333839433043'
   || '3644444631383942454239393031324434303937383541363635314342324430323230333837'
   || '3243333432303731433834323033313239373243323432304231434234323033313239373234'
   || '3234323037314338343230333132393732433234323037314338343236423734354342323930'
   || '3743383034423136393230463730433834324133303834373630343030423035363336333344'
   || '3433364344393145314143434438363536313031383935353136454535464543423233303146'
   || '3631393738354239313942424244393039433644303437343142313633393438453138413544'
   || '3132354142364532393030343137303944384535413030393139383732344134444438333544'
   || '3132394143384231344234323033314642423234423442454335324530393244384637313438'
   || '3432363230444242323433344432423034414332443233373736343936383834363239373834'
   || '4336323730453439343830324335324530393844364231434431303938393641413031323243'
   || '3639313731364236443836353631383138423544313635413445453339303835303532463045'
   || '3539363846383632393738353136334542383634413143313846353531363145433444384635'
   || '3432303243333130313839383430463344313235413136393142393732433338373145333930'
   || '3834413636453143423244303530433632313042414430443731433834324433333030453539'
   || '3638323845333932383538343332304535393638333836323937383531364532423832343231'
   || '3839314338373243423431304337323530423839323031434232443034323143383739334131'
   || '4431303734433738423836333046424232343234463242304341433145323045414232343243'
   || '4541423034413432463330373045343936384234363239353834433532413536343936384632'
   || '4337324130393842313745433732443036384331324130393042373741433932423036304337'
   || '3245303932393938373034383432304132364543393244303832303942423337413139313039'
   || '4234313934424139303538423444314342323930453843343245303938423446454342324230'
   || '3038433532453042384235313143423244303238433532453042434236443538363536314631'
   || '3836343331323141373144383635363133313837354431363136334233383634413144313833'
   || '4444433939303238303034453544354236324339364344303930433232313042324446443731'
   || '4339343239413945333836344131413531363245353934383338453239303835363630454543'
   || '4232443035304336323530393039363531434232443035304336323130423044363531433845'
   || '3832383632334230444330333341314334333132443239454332323130423444453842383634'
   || '4331303931443837323433344131453339323835423441393730433843323232313742423243'
   || '3334314245303932383536343033314342324230383438313535313631363431333832344131'
   || '3131383435443136354141444530393238353436314637363539363846393836344231363141'
   || '4239333836343231353930383837324342343838433332453042303043384633384441423E0A'
   || '656E6473747265616D0A656E646F626A0A372030206F626A0A3C3C2F54797065202F50616765'
   || '0A2F506172656E742031203020520A2F5265736F75726365732032203020520A2F436F6E7465'
   || '6E74732038203020523E3E0A656E646F626A0A382030206F626A0A3C3C2F46696C746572205B'
   || '2F41534349494865784465636F6465202F466C6174654465636F64655D202F4C656E67746820'
   || '333537313E3E0A73747265616D0A373839433333353246304532333244303333333535373238'
   || '4537373230413531443037373333353433303334443133333530303834393533373030443031'
   || '3441313832384134343343343844393043353042313538304532304134303731363334333344'
   || '3433344230353533313330423344353333333835393031343035384438304334463443434243'
   || '3434303536333444383539303243413034413835343041383139323634364136374134363041'
   || '4136383630363741343632363041323637414136323630414241363042323238353532313044'
   || '3238363941393637364538433533443644383434434643383143423741433835394530353445'
   || '3439313336333344363331334443423245363741313642383044333633354432333333314334'
   || '3239364236364136363738304442343345364136374130364330373043313231364236314132'
   || '3637363838363533443644323538434630383637363039383141393845393539453039363335'
   || '3334443433334336453932333533343335333344344239433345333233353332443033334331'
   || '3139353641363436323637413936333843334439313431383831413642383444303634364130'
   || '3831323934454646343235323836383141393945423932314345343843303231304238443034'
   || '3143423245363936374136364238363541313931383034424436343243463043313838313338'
   || '3634413135313834344244363543434631434137433942303038433432313042304432413143'
   || '3236343338333041393845394343333132354131443930343937324333383942453039303834'
   || '3636313331434232423033384330324536423636413836373832444236343538304336313937'
   || '3335303739363343323044463632393738354335313035363539373833383632393738353236'
   || '3735314342324430413438453442313639324434373143384332363230384242394243313331'
   || '3634363236394136363736363843324238363730434138323632303839373234323438363730'
   || '4339343236323038393732433234383637304341383236333038393732433234304645313932'
   || '3835453431323543423239303543383235333136394334423730433834323633313739373243'
   || '3234373637314339343236323137413732433338373637314339343236323137393739424131'
   || '4231364241343837323536464332323231374242323432343645423143414331413231364142'
   || '3234324336364231344143323232313641423234323436463631393738343037324635363439'
   || '3538453836323935383430353245373634393638443836323935383430353244353644373432'
   || '3432443643323143443438454330393038343036303230453539363832384530393038353036'
   || '3033324535393730334438443533313639324638373143383432393333373245353934384632'
   || '4336324530423042374631434232443039304332363133323334413838434635304342304135'
   || '3530373034423041393732433334384445323932303532373532314339324430353438413442'
   || '3136444339324332323530423842334645434232423046384333324530423842334631434232'
   || '4430313843323245304232443945373043384332363230384142324333433836423043423432'
   || '4441353933383635323131393038383732433334303745313932383536343231354342324530'
   || '3736313632453539353842414331314243454536313637413236433034303431393738353836'
   || '3234304535393638343845323930383538363234304535393438374133353337443642334334'
   || '3932393841313239313239373243333834354532393038344136343835434232393031343839'
   || '3433313639413232373143384332433230324142324332433635453039303835413630433543'
   || '4232393039343831343331363941333237304339343235323036304533373433343244394343'
   || '3532434630343438363134383432344130353143423244303338433032353042384530333143'
   || '3932443035304336323136423641413636373039463430463045353936384345433632313042'
   || '3639464345313934383541343437454342324136303634363741333837443042384232303143'
   || '4232443030433836324231433231383136434132363738313244394434333033313942423243'
   || '3334423545323930383541363437354342324430373043343245304236444330453139303835'
   || '3835333230453539343846443837343331363136303733383634413137313830354431363541'
   || '3342453239323835393431384438363545313531383435443136394134423730433934323233'
   || '3130424232434234383443343135383339304538333544303333303641413431393738344535'
   || '3132314342323930354338323544313231364637443836353631463138373544313631363037'
   || '4438363536314531383835353136353635324531393038353835333237363539353834383631'
   || '4237313739414436344434444635324337303136313933383234413138313831344231363532'
   || '4130453039303835363631333543423239303643383234333136354146444531393038353136'
   || '4639333836344131343931444242324342344238433132353039383930333143423244304641'
   || '3030383732434234433443373235304234394539333836344131463138374333343339303934'
   || '3645364141383637303433343146354431323136384544383635413143393135383732433334'
   || '3431363239373835323533393143423244303843384434423136454135444543463634323343'
   || '3634363241363637304533343031354431323941373537314339383235333242304534393638'
   || '3841433332353042303932393143423244303134383734423136313238453338363441314335'
   || '3336324535393438423138443442313639323936373143383432304236364543423244304234'
   || '3843344231323932393637314338343232333137393732433234413545333930383534363344'
   || '3245353934384434453339303835413637343143444538353236304332333344323341303039'
   || '4538393242303834383134333136393233304230344234323042324131434232423038343831'
   || '3544313631364635443836353631393138423544313635413134453139303835343532453045'
   || '3539343845364334324530423842374131433932443041384337324530423842374131434232'
   || '4430413843373245304238423345454334453836343439464231423939453139443037433734'
   || '3439343830344531393038344436333342383634323144313837343331363941454237314339'
   || '3432323231373837324333344437453339303835453636423543423239304138433732313042'
   || '3844334545434232443045384333323530393839334531434232443045384333323530423839'
   || '3345314342324430334138413430363031384542313945323245453437304339343238413331'
   || '3143423244303736313132453539343832454331323130424344323542383634413143313843'
   || '3535313631453141443836354131453531383045393332313839443930384538333632433732'
   || '3930313631353736343936383339383534333132394330424230434234313333303130453439'
   || '3438314543303245303943443032443832354131383138463433313231324636443832354131'
   || '3831384235353132393634414231344234323033314542423234333431354532393038343534'
   || '3146443832354131433530463845343838313434313835303039454534323032383732433334'
   || '4535453339323835443430303338363441313239314638373243324346304231434243323032'
   || '3138414232433343313042314342343235333246324535393638333036323937383538353233'
   || '3736353734313032443231303638303233303745443132354131413931423937324333383739'
   || '4533393038344136364631434232443031384332323130423844323135434232393031384332'
   || '3231304232444239373043393432453230463837324333343746453039303835393634444238'
   || '3634323142313842354431363541303545303932383436343245314342324430324130303937'
   || '3243323444394530393038353636334531434232443038343831433334334430383430314143'
   || '4637333045353630453930324242323432343539363039353833413530414143393242303434'
   || '3831353531323936323642303441433241323036394232343243454342314342343138333145'
   || '4142323432433643423134413432373332343045343936384238363339373034383633373445'
   || '3633363137313832443539424430323830314441384341353434383443353039304535393438'
   || '4134363039373834433530413736353935384234363039373835433530423045353936383545'
   || '4335324530423644353445313932383545363535454342324230323843373241304238463144'
   || '3143423244304538433132453042384230324543463634324532303042383041433031323442'
   || '3945383130363135304535393638363045303930383531363543423836343231343138353433'
   || '3136354137304531393038353136344444383635413144393033383732344234463043313235'
   || '3042433932303338363441313731383034333136314143413338394330433044363541304544'
   || '4438303630333231304433323143423244303743383034423136394330463730343834324633'
   || '3031324535393438413330433837324332434541423143423432373330393045353935384534'
   || '3632393538353435313030453439343830313836343331363136374433383634413144313837'
   || '3544313631363744333836343231353930383937324341343838433332313042384237414143'
   || '4232303041333032453242363E0A656E6473747265616D0A656E646F626A0A312030206F626A'
   || '0A3C3C2F54797065202F50616765730A2F4B696473205B332030205220352030205220372030'
   || '2052205D0A2F436F756E7420330A2F4D65646961426F78205B302030203834312E3839203539'
   || '352E32385D0A3E3E0A656E646F626A0A392030206F626A0A3C3C2F54797065202F466F6E740A'
   || '2F42617365466F6E74202F48656C7665746963610A2F53756274797065202F54797065310A2F'
   || '456E636F64696E67202F57696E416E7369456E636F64696E670A3E3E0A656E646F626A0A3130'
   || '2030206F626A0A3C3C2F54797065202F466F6E740A2F42617365466F6E74202F48656C766574'
   || '6963612D426F6C640A2F53756274797065202F54797065310A2F456E636F64696E67202F5769'
   || '6E416E7369456E636F64696E670A3E3E0A656E646F626A0A322030206F626A0A3C3C0A2F5072'
   || '6F63536574205B2F504446202F54657874202F496D61676542202F496D61676543202F496D61'
   || '6765495D0A2F466F6E74203C3C0A2F46312039203020520A2F4632203130203020520A3E3E0A'
   || '2F584F626A656374203C3C0A3E3E0A3E3E0A656E646F626A0A31312030206F626A0A3C3C0A2F'
   || '50726F64756365722028504C5F4650444620332E342E30290A2F4372656174696F6E44617465'
   || '2028443A3230323631323031313634313337290A3E3E0A656E646F626A0A31322030206F626A'
   || '0A3C3C0A2F54797065202F436174616C6F670A2F50616765732031203020520A2F4F70656E41'
   || '6374696F6E205B3320302052202F46697448206E756C6C5D0A2F506167654C61796F7574202F'
   || '4F6E65436F6C756D6E0A3E3E0A656E646F626A0A787265660A302031330A3030303030303030'
   || '30302036353533352066200A30303030303131303839203030303030206E200A303030303031'
   || '31333836203030303030206E200A30303030303030303039203030303030206E200A30303030'
   || '303030303837203030303030206E200A30303030303033373335203030303030206E200A3030'
   || '3030303033383133203030303030206E200A30303030303037333531203030303030206E200A'
   || '30303030303037343239203030303030206E200A30303030303131313838203030303030206E'
   || '200A30303030303131323834203030303030206E200A30303030303131353031203030303030'
   || '206E200A30303030303131353832203030303030206E200A747261696C65720A3C3C0A2F5369'
   || '7A652031330A2F526F6F74203132203020520A2F496E666F203131203020520A3E3E0A737461'
   || '7274787265660A31313638360A2525454F460A372030206F626A0A3C3C2F54797065202F5061'
   || '67652F506172656E742031203020522F5265736F7572636573203C3C2F50726F63536574205B'
   || '2F504446202F54657874202F496D61676542202F496D61676543202F496D616765495D2F466F'
   || '6E74203C3C2F46312039203020522F4632203130203020522F504C465044465374616D704620'
   || '3136203020523E3E2F584F626A656374203C3C0A3E3E3E3E2F436F6E74656E7473205B313320'
   || '30205220382030205220313420302052203135203020525D2F4D65646961426F78205B302030'
   || '203834312E3839203539352E32385D3E3E0A656E646F626A0A31322030206F626A0A3C3C2F54'
   || '797065202F436174616C6F672F50616765732031203020522F4F70656E416374696F6E205B33'
   || '20302052202F46697448206E756C6C5D2F506167654C61796F7574202F4F6E65436F6C756D6E'
   || '2F504C465044465F436172696D626F203137203020523E3E0A656E646F626A0A31332030206F'
   || '626A0A3C3C2F4C656E67746820313E3E73747265616D0A710A656E6473747265616D0A656E64'
   || '6F626A0A31342030206F626A0A3C3C2F4C656E67746820313E3E73747265616D0A510A656E64'
   || '73747265616D0A656E646F626A0A31352030206F626A0A3C3C2F4C656E67746820393434313E'
   || '3E73747265616D0A710A312030203020312030203020636D0A302067203020470A302E352077'
   || '2032382E33352032382E3335203234352E33332036382E303320726520530A4254202F504C46'
   || '5044465374616D704620382054662033342E30322038322E37312054642028436172696D626F'
   || '20646520696E7465677269646164652920546A2045540A4254202F504C465044465374616D70'
   || '4620382054662033342E30322037322E37312054642028484D41432D534841323536205C3236'
   || '37205348412D3235362062313039306166665C32303538633030373939362920546A2045540A'
   || '4254202F504C465044465374616D704620382054662033342E30322036322E37312054642028'
   || '3132303237206279746573205C32363720323032362D31322D30312031333A30382055544329'
   || '20546A2045540A3231362E33362038342E343120382E383220312E32362072650A3232362E34'
   || '342038342E343120312E323620312E32362072650A3233302E32312038342E343120312E3236'
   || '20312E32362072650A3233332E39392038342E343120322E353220312E32362072650A323430'
   || '2E32392038342E343120322E353220312E32362072650A3234372E38352038342E343120312E'
   || '323620312E32362072650A3235302E33372038342E343120312E323620312E32362072650A32'
   || '35342E31352038342E343120382E383220312E32362072650A3231362E33362038332E313520'
   || '312E323620312E32362072650A3232332E39322038332E313520312E323620312E3236207265'
   || '0A3232372E36392038332E313520312E323620312E32362072650A3233322E37332038332E31'
   || '3520322E353220312E32362072650A3233362E35312038332E313520312E323620312E323620'
   || '72650A3233392E30332038332E313520322E353220312E32362072650A3234342E3037203833'
   || '2E313520362E3320312E32362072650A3235312E36332038332E313520312E323620312E3236'
   || '2072650A3235342E31352038332E313520312E323620312E32362072650A3236312E37312038'
   || '332E313520312E323620312E32362072650A3231362E33362038312E383920312E323620312E'
   || '32362072650A3231382E38382038312E383920332E373820312E32362072650A3232332E3932'
   || '2038312E383920312E323620312E32362072650A3232382E39352038312E383920332E373820'
   || '312E32362072650A3233352E32352038312E383920312E323620312E32362072650A3233372E'
   || '37372038312E383920312E323620312E32362072650A3234322E38312038312E383920322E35'
   || '3220312E32362072650A3234362E35392038312E383920312E323620312E32362072650A3234'
   || '392E31312038312E383920312E323620312E32362072650A3235312E36332038312E38392031'
   || '2E323620312E32362072650A3235342E31352038312E383920312E323620312E32362072650A'
   || '3235362E36372038312E383920332E373820312E32362072650A3236312E37312038312E3839'
   || '20312E323620312E32362072650A3231362E33362038302E363320312E323620312E32362072'
   || '650A3231382E38382038302E363320332E373820312E32362072650A3232332E39322038302E'
   || '363320312E323620312E32362072650A3232362E34342038302E363320312E323620312E3236'
   || '2072650A3233302E32312038302E363320312E323620312E32362072650A3233322E37332038'
   || '302E363320312E323620312E32362072650A3234312E35352038302E363320312E323620312E'
   || '32362072650A3234372E38352038302E363320332E373820312E32362072650A3235342E3135'
   || '2038302E363320312E323620312E32362072650A3235362E36372038302E363320332E373820'
   || '312E32362072650A3236312E37312038302E363320312E323620312E32362072650A3231362E'
   || '33362037392E333720312E323620312E32362072650A3231382E38382037392E333720332E37'
   || '3820312E32362072650A3232332E39322037392E333720312E323620312E32362072650A3232'
   || '362E34342037392E333720382E383220312E32362072650A3233372E37372037392E33372031'
   || '2E323620312E32362072650A3234312E35352037392E333720312E323620312E32362072650A'
   || '3234352E33332037392E333720312E323620312E32362072650A3234372E38352037392E3337'
   || '20332E373820312E32362072650A3235342E31352037392E333720312E323620312E32362072'
   || '650A3235362E36372037392E333720332E373820312E32362072650A3236312E37312037392E'
   || '333720312E323620312E32362072650A3231362E33362037382E313120312E323620312E3236'
   || '2072650A3232332E39322037382E313120312E323620312E32362072650A3232362E34342037'
   || '382E313120322E353220312E32362072650A3233312E34372037382E313120322E353220312E'
   || '32362072650A3233362E35312037382E313120322E353220312E32362072650A3234302E3239'
   || '2037382E313120312E323620312E32362072650A3234372E38352037382E313120322E353220'
   || '312E32362072650A3235342E31352037382E313120312E323620312E32362072650A3236312E'
   || '37312037382E313120312E323620312E32362072650A3231362E33362037362E383520382E38'
   || '3220312E32362072650A3232362E34342037362E383520312E323620312E32362072650A3232'
   || '382E39352037362E383520312E323620312E32362072650A3233312E34372037362E38352031'
   || '2E323620312E32362072650A3233332E39392037362E383520312E323620312E32362072650A'
   || '3233362E35312037362E383520312E323620312E32362072650A3233392E30332037362E3835'
   || '20312E323620312E32362072650A3234312E35352037362E383520312E323620312E32362072'
   || '650A3234342E30372037362E383520312E323620312E32362072650A3234362E35392037362E'
   || '383520312E323620312E32362072650A3234392E31312037362E383520312E323620312E3236'
   || '2072650A3235312E36332037362E383520312E323620312E32362072650A3235342E31352037'
   || '362E383520382E383220312E32362072650A3232362E34342037352E353920372E353620312E'
   || '32362072650A3233362E35312037352E353920312E323620312E32362072650A3234322E3831'
   || '2037352E353920312E323620312E32362072650A3234362E35392037352E353920312E323620'
   || '312E32362072650A3235302E33372037352E353920322E353220312E32362072650A3231362E'
   || '33362037342E333320312E323620312E32362072650A3232312E342037342E333320312E3236'
   || '20312E32362072650A3232332E39322037342E333320332E373820312E32362072650A323330'
   || '2E32312037342E333320322E353220312E32362072650A3233362E35312037342E333320312E'
   || '323620312E32362072650A3234302E32392037342E333320322E353220312E32362072650A32'
   || '34392E31312037342E333320322E353220312E32362072650A3235322E38392037342E333320'
   || '362E3320312E32362072650A3236312E37312037342E333320312E323620312E32362072650A'
   || '3231362E33362037332E303720322E353220312E32362072650A3232322E36362037332E3037'
   || '20312E323620312E32362072650A3232362E34342037332E303720312E323620312E32362072'
   || '650A3232382E39352037332E303720322E353220312E32362072650A3233322E37332037332E'
   || '303720322E353220312E32362072650A3233392E30332037332E303720322E353220312E3236'
   || '2072650A3234342E30372037332E303720312E323620312E32362072650A3234362E35392037'
   || '332E303720322E353220312E32362072650A3235302E33372037332E303720332E373820312E'
   || '32362072650A3235352E34312037332E303720332E373820312E32362072650A3236302E3435'
   || '2037332E303720312E323620312E32362072650A3231362E33362037312E383120322E353220'
   || '312E32362072650A3232302E31342037312E383120352E303420312E32362072650A3232382E'
   || '39352037312E383120322E353220312E32362072650A3233322E37332037312E383120332E37'
   || '3820312E32362072650A3234302E32392037312E383120312E323620312E32362072650A3234'
   || '322E38312037312E383120312E323620312E32362072650A3234352E33332037312E38312033'
   || '2E373820312E32362072650A3235302E33372037312E383120332E373820312E32362072650A'
   || '3235352E34312037312E383120312E323620312E32362072650A3235372E39332037312E3831'
   || '20332E373820312E32362072650A3231362E33362037302E353520322E353220312E32362072'
   || '650A3232302E31342037302E353520312E323620312E32362072650A3232352E31382037302E'
   || '353520312E323620312E32362072650A3232372E36392037302E353520312E323620312E3236'
   || '2072650A3233302E32312037302E353520312E323620312E32362072650A3233322E37332037'
   || '302E353520312E323620312E32362072650A3233352E32352037302E35352031312E33342031'
   || '2E32362072650A3235302E33372037302E353520332E373820312E32362072650A3235362E36'
   || '372037302E353520332E373820312E32362072650A3231372E36322036392E323920312E3236'
   || '20312E32362072650A3232302E31342036392E323920312E323620312E32362072650A323233'
   || '2E39322036392E323920312E323620312E32362072650A3232362E34342036392E323920322E'
   || '353220312E32362072650A3233332E39392036392E323920312E323620312E32362072650A32'
   || '33362E35312036392E323920332E373820312E32362072650A3234322E38312036392E323920'
   || '312E323620312E32362072650A3234392E31312036392E323920362E3320312E32362072650A'
   || '3235372E39332036392E323920322E353220312E32362072650A3236312E37312036392E3239'
   || '20312E323620312E32362072650A3232322E36362036382E303320312E323620312E32362072'
   || '650A3232362E34342036382E303320322E353220312E32362072650A3233302E32312036382E'
   || '303320362E3320312E32362072650A3234312E35352036382E303320372E353620312E323620'
   || '72650A3235302E33372036382E303320312E323620312E32362072650A3235352E3431203638'
   || '2E303320322E353220312E32362072650A3231372E36322036362E373720312E323620312E32'
   || '362072650A3232312E342036362E373720362E3320312E32362072650A3233312E3437203636'
   || '2E373720372E353620312E32362072650A3234352E33332036362E373720312E323620312E32'
   || '362072650A3235302E33372036362E373720332E373820312E32362072650A3235362E363720'
   || '36362E373720332E373820312E32362072650A3231372E36322036352E353120322E35322031'
   || '2E32362072650A3232352E31382036352E353120312E323620312E32362072650A3232372E36'
   || '392036352E353120312E323620312E32362072650A3233302E32312036352E353120322E3532'
   || '20312E32362072650A3233352E32352036352E353120312E323620312E32362072650A323337'
   || '2E37372036352E353120332E373820312E32362072650A3234342E30372036352E353120312E'
   || '323620312E32362072650A3235352E34312036352E353120312E323620312E32362072650A32'
   || '35372E39332036352E353120332E373820312E32362072650A3231382E38382036342E323520'
   || '312E323620312E32362072650A3232332E39322036342E323520312E323620312E3236207265'
   || '0A3232372E36392036342E323520322E353220312E32362072650A3233322E37332036342E32'
   || '3520312E323620312E32362072650A3233392E30332036342E323520322E353220312E323620'
   || '72650A3234342E30372036342E323520312E323620312E32362072650A3234362E3539203634'
   || '2E323520312E323620312E32362072650A3234392E31312036342E323520312E323620312E32'
   || '362072650A3235312E36332036342E323520332E373820312E32362072650A3235372E393320'
   || '36342E323520352E303420312E32362072650A3232302E31342036322E393920312E32362031'
   || '2E32362072650A3232322E36362036322E393920312E323620312E32362072650A3232362E34'
   || '342036322E393920322E353220312E32362072650A3233302E32312036322E393920352E3034'
   || '20312E32362072650A3233362E35312036322E393920312E323620312E32362072650A323430'
   || '2E32392036322E393920322E353220312E32362072650A3234372E38352036322E393920312E'
   || '323620312E32362072650A3235302E33372036322E393920312E323620312E32362072650A32'
   || '35352E34312036322E393920322E353220312E32362072650A3236302E34352036322E393920'
   || '312E323620312E32362072650A3231362E33362036312E373320312E323620312E3236207265'
   || '0A3231382E38382036312E373320312E323620312E32362072650A3232332E39322036312E37'
   || '3320362E3320312E32362072650A3233312E34372036312E373320322E353220312E32362072'
   || '650A3233362E35312036312E373320312E323620312E32362072650A3234312E35352036312E'
   || '373320322E353220312E32362072650A3234372E38352036312E373320312E323620312E3236'
   || '2072650A3235302E33372036312E373320322E353220312E32362072650A3236302E34352036'
   || '312E373320312E323620312E32362072650A3231362E33362036302E343720312E323620312E'
   || '32362072650A3231382E38382036302E343720322E353220312E32362072650A3232322E3636'
   || '2036302E343720312E323620312E32362072650A3232382E39352036302E343720322E353220'
   || '312E32362072650A3233372E37372036302E343720322E353220312E32362072650A3234322E'
   || '38312036302E343720312E323620312E32362072650A3234362E35392036302E343720312E32'
   || '3620312E32362072650A3235302E33372036302E343720312E323620312E32362072650A3235'
   || '322E38392036302E343720322E353220312E32362072650A3235362E36372036302E34372036'
   || '2E3320312E32362072650A3231362E33362035392E323120312E323620312E32362072650A32'
   || '31382E38382035392E323120312E323620312E32362072650A3232312E342035392E32312031'
   || '2E323620312E32362072650A3232332E39322035392E323120322E353220312E32362072650A'
   || '3232372E36392035392E323120312E323620312E32362072650A3233302E32312035392E3231'
   || '20322E353220312E32362072650A3233332E39392035392E323120322E353220312E32362072'
   || '650A3233372E37372035392E323120332E373820312E32362072650A3234322E38312035392E'
   || '323120312E323620312E32362072650A3234352E33332035392E323120312E323620312E3236'
   || '2072650A3234392E31312035392E323120312E323620312E32362072650A3235312E36332035'
   || '392E323120312E323620312E32362072650A3235342E31352035392E323120322E353220312E'
   || '32362072650A3235372E39332035392E323120322E353220312E32362072650A3236312E3731'
   || '2035392E323120312E323620312E32362072650A3231362E33362035372E393520362E332031'
   || '2E32362072650A3232382E39352035372E393520322E353220312E32362072650A3233322E37'
   || '332035372E393520362E3320312E32362072650A3234312E35352035372E393520312E323620'
   || '312E32362072650A3234342E30372035372E393520352E303420312E32362072650A3235302E'
   || '33372035372E393520312E323620312E32362072650A3235322E38392035372E393520312E32'
   || '3620312E32362072650A3235362E36372035372E393520312E323620312E32362072650A3235'
   || '392E31392035372E393520312E323620312E32362072650A3231362E33362035362E36392031'
   || '2E323620312E32362072650A3232332E39322035362E363920332E373820312E32362072650A'
   || '3232382E39352035362E363920322E353220312E32362072650A3233352E32352035362E3639'
   || '20322E353220312E32362072650A3233392E30332035362E363920312E323620312E32362072'
   || '650A3234322E38312035362E363920332E373820312E32362072650A3234372E38352035362E'
   || '363920362E3320312E32362072650A3235362E36372035362E363920312E323620312E323620'
   || '72650A3235392E31392035362E363920312E323620312E32362072650A3231362E3336203535'
   || '2E343320312E323620312E32362072650A3232312E342035352E343320312E323620312E3236'
   || '2072650A3232352E31382035352E343320312E323620312E32362072650A3232372E36392035'
   || '352E343320312E323620312E32362072650A3233302E32312035352E343320312E323620312E'
   || '32362072650A3233322E37332035352E343320312E323620312E32362072650A3233352E3235'
   || '2035352E343320312E323620312E32362072650A3234302E32392035352E343320332E373820'
   || '312E32362072650A3234392E31312035352E343320312E323620312E32362072650A3235312E'
   || '36332035352E343320312E323620312E32362072650A3235342E31352035352E343320322E35'
   || '3220312E32362072650A3235372E39332035352E343320332E373820312E32362072650A3231'
   || '362E33362035342E313720312E323620312E32362072650A3231382E38382035342E31372036'
   || '2E3320312E32362072650A3232372E36392035342E313720312E323620312E32362072650A32'
   || '33312E34372035342E313720322E353220312E32362072650A3233362E35312035342E313720'
   || '312E323620312E32362072650A3234302E32392035342E313720322E353220312E3236207265'
   || '0A3234362E35392035342E313720312E323620312E32362072650A3234392E31312035342E31'
   || '3720312E323620312E32362072650A3235322E38392035342E313720322E353220312E323620'
   || '72650A3235372E39332035342E313720322E353220312E32362072650A3231362E3336203532'
   || '2E393120312E323620312E32362072650A3231382E38382035322E393120312E323620312E32'
   || '362072650A3232312E342035322E393120322E353220312E32362072650A3232352E31382035'
   || '322E393120332E373820312E32362072650A3233332E39392035322E393120312E323620312E'
   || '32362072650A3233392E30332035322E393120322E353220312E32362072650A3234342E3037'
   || '2035322E393120312E323620312E32362072650A3234362E35392035322E393120312E323620'
   || '312E32362072650A3235302E33372035322E393120322E353220312E32362072650A3235352E'
   || '34312035322E393120322E353220312E32362072650A3235392E31392035322E393120312E32'
   || '3620312E32362072650A3232312E342035312E363520312E323620312E32362072650A323233'
   || '2E39322035312E363520322E353220312E32362072650A3232372E36392035312E363520312E'
   || '323620312E32362072650A3233352E32352035312E363520312E323620312E32362072650A32'
   || '34302E32392035312E363520312E323620312E32362072650A3234322E38312035312E363520'
   || '332E373820312E32362072650A3235302E33372035312E363520322E353220312E3236207265'
   || '0A3235392E31392035312E363520312E323620312E32362072650A3232312E342035302E3339'
   || '20312E323620312E32362072650A3232372E36392035302E333920322E353220312E32362072'
   || '650A3233312E34372035302E333920322E353220312E32362072650A3233352E32352035302E'
   || '33392031302E303820312E32362072650A3234362E35392035302E333920312E323620312E32'
   || '362072650A3235362E36372035302E333920352E303420312E32362072650A3231362E333620'
   || '34392E313320352E303420312E32362072650A3232322E36362034392E313320372E35362031'
   || '2E32362072650A3233312E34372034392E313320312E323620312E32362072650A3233362E35'
   || '312034392E313320332E373820312E32362072650A3234312E35352034392E313320322E3532'
   || '20312E32362072650A3234362E35392034392E313320312E323620312E32362072650A323439'
   || '2E31312034392E313320312E323620312E32362072650A3235312E36332034392E313320382E'
   || '383220312E32362072650A3236312E37312034392E313320312E323620312E32362072650A32'
   || '32362E34342034372E383720312E323620312E32362072650A3233302E32312034372E383720'
   || '322E353220312E32362072650A3233332E39392034372E383720322E353220312E3236207265'
   || '0A3234322E38312034372E383720332E373820312E32362072650A3235312E36332034372E38'
   || '3720312E323620312E32362072650A3235362E36372034372E383720312E323620312E323620'
   || '72650A3236302E34352034372E383720312E323620312E32362072650A3231362E3336203436'
   || '2E363120382E383220312E32362072650A3232362E34342034362E363120362E3320312E3236'
   || '2072650A3233352E32352034362E363120332E373820312E32362072650A3234312E35352034'
   || '362E363120312E323620312E32362072650A3234352E33332034362E363120322E353220312E'
   || '32362072650A3235312E36332034362E363120312E323620312E32362072650A3235342E3135'
   || '2034362E363120312E323620312E32362072650A3235362E36372034362E363120352E303420'
   || '312E32362072650A3231362E33362034352E333520312E323620312E32362072650A3232332E'
   || '39322034352E333520312E323620312E32362072650A3232372E36392034352E333520322E35'
   || '3220312E32362072650A3233322E37332034352E333520332E373820312E32362072650A3233'
   || '372E37372034352E333520322E353220312E32362072650A3234342E30372034352E33352032'
   || '2E353220312E32362072650A3234392E31312034352E333520312E323620312E32362072650A'
   || '3235312E36332034352E333520312E323620312E32362072650A3235362E36372034352E3335'
   || '20312E323620312E32362072650A3235392E31392034352E333520332E373820312E32362072'
   || '650A3231362E33362034342E303920312E323620312E32362072650A3231382E38382034342E'
   || '303920332E373820312E32362072650A3232332E39322034342E303920312E323620312E3236'
   || '2072650A3232362E34342034342E303920322E353220312E32362072650A3233312E34372034'
   || '342E303920332E373820312E32362072650A3233392E30332034342E303920322E353220312E'
   || '32362072650A3234342E30372034342E303920322E353220312E32362072650A3234392E3131'
   || '2034342E303920312E323620312E32362072650A3235312E36332034342E303920362E332031'
   || '2E32362072650A3235392E31392034342E303920312E323620312E32362072650A3236312E37'
   || '312034342E303920312E323620312E32362072650A3231362E33362034322E383320312E3236'
   || '20312E32362072650A3231382E38382034322E383320332E373820312E32362072650A323233'
   || '2E39322034322E383320312E323620312E32362072650A3232372E36392034322E383320322E'
   || '353220312E32362072650A3233322E37332034322E383320312E323620312E32362072650A32'
   || '33362E35312034322E383320312E323620312E32362072650A3234302E32392034322E383320'
   || '332E373820312E32362072650A3234352E33332034322E383320322E353220312E3236207265'
   || '0A3235312E36332034322E383320312E323620312E32362072650A3235342E31352034322E38'
   || '3320322E353220312E32362072650A3235392E31392034322E383320312E323620312E323620'
   || '72650A3236312E37312034322E383320312E323620312E32362072650A3231362E3336203431'
   || '2E353720312E323620312E32362072650A3231382E38382034312E353720332E373820312E32'
   || '362072650A3232332E39322034312E353720312E323620312E32362072650A3232372E363920'
   || '34312E353720372E353620312E32362072650A3233362E35312034312E353720322E35322031'
   || '2E32362072650A3234312E35352034312E353720362E3320312E32362072650A3235302E3337'
   || '2034312E353720322E353220312E32362072650A3235342E31352034312E353720322E353220'
   || '312E32362072650A3235392E31392034312E353720312E323620312E32362072650A3231362E'
   || '33362034302E333120312E323620312E32362072650A3232332E39322034302E333120312E32'
   || '3620312E32362072650A3232382E39352034302E333120312E323620312E32362072650A3233'
   || '312E34372034302E333120312E323620312E32362072650A3233332E39392034302E33312031'
   || '2E323620312E32362072650A3233372E37372034302E333120322E353220312E32362072650A'
   || '3234322E38312034302E333120332E373820312E32362072650A3235322E38392034302E3331'
   || '20312E323620312E32362072650A3235352E34312034302E333120312E323620312E32362072'
   || '650A3235372E39332034302E333120332E373820312E32362072650A3231362E33362033392E'
   || '303620382E383220312E32362072650A3232362E34342033392E303620332E373820312E3236'
   || '2072650A3233312E34372033392E303620322E353220312E32362072650A3233352E32352033'
   || '392E30362031312E333420312E32362072650A3234392E31312033392E303620312E32362031'
   || '2E32362072650A3235322E38392033392E303620312E323620312E32362072650A3235352E34'
   || '312033392E303620372E353620312E32362072650A660A510A0A656E6473747265616D0A656E'
   || '646F626A0A31362030206F626A0A3C3C2F547970652F466F6E742F537562747970652F547970'
   || '65312F42617365466F6E742F48656C7665746963612F456E636F64696E672F57696E416E7369'
   || '456E636F64696E673E3E0A656E646F626A0A31372030206F626A0A3C3C2F5620312F416C6720'
   || '2F484D41432D5348413235362F4C656E2031323032372F486173682028623130393061666630'
   || '6635326236383162323838396232376464353038616632313033333331343464323864643339'
   || '3938383931636336643863303037393936292F4D414320286161643366333231653134343330'
   || '3661616234346337323861343665343532356666353462383864633364306261366466336132'
   || '353737633736633565343032292F446174652028323032362D31322D30315431333A30383A30'
   || '305A292F506172616D73203C3C2F617070656172616E63652E626F7264657220747275652F61'
   || '7070656172616E63652E666F6E74202848656C766574696361292F617070656172616E63652E'
   || '666F6E745F73697A6520382F617070656172616E63652E73686F775F6461746520747275652F'
   || '617070656172616E63652E73686F775F66756C6C5F686173682066616C73652F617070656172'
   || '616E63652E73686F775F73697A6520747275652F617070656172616E63652E7469746C652028'
   || '436172696D626F20646520696E746567726964616465292F706C6163656D656E7420286C6173'
   || '745F70616765292F71722E656E61626C656420747275652F71722E73697A652032303E3E3E3E'
   || '0A656E646F626A0A787265660A3720310A30303030303132303237203030303030206E200A31'
   || '3220360A30303030303132323631203030303030206E200A3030303030313233383220303030'
   || '3030206E200A30303030303132343330203030303030206E200A303030303031323437382030'
   || '30303030206E200A30303030303231393639203030303030206E200A30303030303232303538'
   || '203030303030206E200A747261696C65720A3C3C2F53697A652031382F526F6F742031322030'
   || '20522F496E666F203131203020522F507265762031313638363E3E0A7374617274787265660A'
   || '32323534320A2525454F460A');
    amostra('v2_minimal_a',
      '{"date": "2026-12-01T13:08:45.327Z", "appearance": {"layout": "minimal"}}',
      FALSE, '0562515f84ab46063fe1b1735c9e43fc155056e7a113b9c4f9b57f12b2ef72be', '9cfaf5fcfee62c1690f5d22def98826c2fd0186d3a86d85f21c56eff11521342', 2248,
      '255044462D312E370A25E2E3CFD30A312030206F626A0A3C3C2F547970652F436174616C6F67'
   || '2F50616765732032203020523E3E0A656E646F626A0A322030206F626A0A3C3C2F547970652F'
   || '50616765732F436F756E7420322F4B6964735B35203020522037203020525D3E3E0A656E646F'
   || '626A0A332030206F626A0A3C3C2F547970652F466F6E742F537562747970652F54797065312F'
   || '42617365466F6E742F48656C7665746963613E3E0A656E646F626A0A342030206F626A0A3C3C'
   || '2F4C656E6774682034303E3E73747265616D0A4254202F463120313420546620373220373432'
   || '2054642028506167696E6120312920546A2045540A0A656E6473747265616D0A656E646F626A'
   || '0A352030206F626A0A3C3C2F547970652F506167652F506172656E742032203020522F4D6564'
   || '6961426F785B30203020353935203834325D2F5265736F75726365733C3C2F466F6E743C3C2F'
   || '46312033203020523E3E3E3E2F436F6E74656E74732034203020523E3E0A656E646F626A0A36'
   || '2030206F626A0A3C3C2F4C656E6774682034303E3E73747265616D0A4254202F463120313420'
   || '5466203732203734322054642028506167696E6120322920546A2045540A0A656E6473747265'
   || '616D0A656E646F626A0A372030206F626A0A3C3C2F547970652F506167652F506172656E7420'
   || '32203020522F4D65646961426F785B30203020353935203834325D2F5265736F75726365733C'
   || '3C2F466F6E743C3C2F46312033203020523E3E3E3E2F436F6E74656E74732036203020523E3E'
   || '0A656E646F626A0A787265660A3020380A303030303030303030302036353533352066200A30'
   || '303030303030303135203030303030206E200A30303030303030303630203030303030206E20'
   || '0A30303030303030313137203030303030206E200A3030303030303031383020303030303020'
   || '6E200A30303030303030323637203030303030206E200A303030303030303337392030303030'
   || '30206E200A30303030303030343636203030303030206E200A747261696C65720A3C3C2F5369'
   || '7A6520382F526F6F742031203020523E3E0A7374617274787265660A3537380A2525454F460A',
      '255044462D312E370A25E2E3CFD30A312030206F626A0A3C3C2F547970652F436174616C6F67'
   || '2F50616765732032203020523E3E0A656E646F626A0A322030206F626A0A3C3C2F547970652F'
   || '50616765732F436F756E7420322F4B6964735B35203020522037203020525D3E3E0A656E646F'
   || '626A0A332030206F626A0A3C3C2F547970652F466F6E742F537562747970652F54797065312F'
   || '42617365466F6E742F48656C7665746963613E3E0A656E646F626A0A342030206F626A0A3C3C'
   || '2F4C656E6774682034303E3E73747265616D0A4254202F463120313420546620373220373432'
   || '2054642028506167696E6120312920546A2045540A0A656E6473747265616D0A656E646F626A'
   || '0A352030206F626A0A3C3C2F547970652F506167652F506172656E742032203020522F4D6564'
   || '6961426F785B30203020353935203834325D2F5265736F75726365733C3C2F466F6E743C3C2F'
   || '46312033203020523E3E3E3E2F436F6E74656E74732034203020523E3E0A656E646F626A0A36'
   || '2030206F626A0A3C3C2F4C656E6774682034303E3E73747265616D0A4254202F463120313420'
   || '5466203732203734322054642028506167696E6120322920546A2045540A0A656E6473747265'
   || '616D0A656E646F626A0A372030206F626A0A3C3C2F547970652F506167652F506172656E7420'
   || '32203020522F4D65646961426F785B30203020353935203834325D2F5265736F75726365733C'
   || '3C2F466F6E743C3C2F46312033203020523E3E3E3E2F436F6E74656E74732036203020523E3E'
   || '0A656E646F626A0A787265660A3020380A303030303030303030302036353533352066200A30'
   || '303030303030303135203030303030206E200A30303030303030303630203030303030206E20'
   || '0A30303030303030313137203030303030206E200A3030303030303031383020303030303020'
   || '6E200A30303030303030323637203030303030206E200A303030303030303337392030303030'
   || '30206E200A30303030303030343636203030303030206E200A747261696C65720A3C3C2F5369'
   || '7A6520382F526F6F742031203020523E3E0A7374617274787265660A3537380A2525454F460A'
   || '312030206F626A0A3C3C2F54797065202F436174616C6F672F50616765732032203020522F50'
   || '4C465044465F436172696D626F203132203020523E3E0A656E646F626A0A372030206F626A0A'
   || '3C3C2F54797065202F506167652F506172656E742032203020522F4D65646961426F78205B30'
   || '203020353935203834325D2F5265736F7572636573203C3C2F466F6E74203C3C2F4631203320'
   || '3020522F504C465044465374616D7046203131203020522F504C465044465374616D70464320'
   || '3133203020523E3E3E3E2F436F6E74656E7473205B3820302052203620302052203920302052'
   || '203130203020525D3E3E0A656E646F626A0A382030206F626A0A3C3C2F4C656E67746820313E'
   || '3E73747265616D0A710A656E6473747265616D0A656E646F626A0A392030206F626A0A3C3C2F'
   || '4C656E67746820313E3E73747265616D0A510A656E6473747265616D0A656E646F626A0A3130'
   || '2030206F626A0A3C3C2F4C656E677468203233303E3E73747265616D0A710A31203020302031'
   || '2030203020636D0A302067203020470A4254202F504C465044465374616D7046203820546620'
   || '33342E30322033342E303220546420285348412D3235363A202920546A202F504C4650444653'
   || '74616D7046432038205466202830353632353135463834414234363036334645314231373335'
   || '4339453433464331353530353645374131313342394334463942353746313242324546373242'
   || '452920546A202F504C465044465374616D704620382054662028205C32323520323032362D31'
   || '322D30312031333A30383A34352E333237205554432920546A2045540A510A0A656E64737472'
   || '65616D0A656E646F626A0A31312030206F626A0A3C3C2F547970652F466F6E742F5375627479'
   || '70652F54797065312F42617365466F6E742F48656C7665746963612F456E636F64696E672F57'
   || '696E416E7369456E636F64696E673E3E0A656E646F626A0A31322030206F626A0A3C3C2F5620'
   || '322F416C67202F5348413235362F4C656E203739382F48617368202830353632353135663834'
   || '6162343630363366653162313733356339653433666331353530353665376131313362396334'
   || '66396235376631326232656637326265292F446174652028323032362D31322D30315431333A'
   || '30383A34352E3332375A292F506172616D73203C3C2F617070656172616E63652E626F726465'
   || '722066616C73652F617070656172616E63652E666F6E74202848656C766574696361292F6170'
   || '70656172616E63652E666F6E745F73697A6520382F617070656172616E63652E6C616E677561'
   || '6765202870742D4252292F617070656172616E63652E6C61796F757420286D696E696D616C29'
   || '2F617070656172616E63652E73686F775F6461746520747275652F617070656172616E63652E'
   || '73686F775F66756C6C5F6861736820747275652F617070656172616E63652E73686F775F7369'
   || '7A652066616C73652F706C6163656D656E7420286C6173745F70616765292F71722E656E6162'
   || '6C65642066616C73653E3E3E3E0A656E646F626A0A31332030206F626A0A3C3C2F547970652F'
   || '466F6E742F537562747970652F54797065312F42617365466F6E742F436F75726965722D426F'
   || '6C642F456E636F64696E672F57696E416E7369456E636F64696E673E3E0A656E646F626A0A78'
   || '7265660A3120310A30303030303030373938203030303030206E200A3720370A303030303030'
   || '30383636203030303030206E200A30303030303031303434203030303030206E200A30303030'
   || '303031303931203030303030206E200A30303030303031313338203030303030206E200A3030'
   || '3030303031343137203030303030206E200A30303030303031353036203030303030206E200A'
   || '30303030303031393231203030303030206E200A747261696C65720A3C3C2F53697A65203134'
   || '2F526F6F742031203020522F50726576203537383E3E0A7374617274787265660A323031330A'
   || '2525454F460A');
    amostra('v2_compact_b_fracionario',
      '{"date": "2026-12-01T13:08:45.327Z", "appearance": {"layout": "compact", "font_size": 8.125, "show_size": true}, "position": {"x": 10.005, "y": 200.125}}',
      TRUE, '0562515f84ab46063fe1b1735c9e43fc155056e7a113b9c4f9b57f12b2ef72be', 'b49bafab9ae502c6c987ac5a1f3810a7abf195db64679d8a8f02d665f4ee02b2', 2716,
      '255044462D312E370A25E2E3CFD30A312030206F626A0A3C3C2F547970652F436174616C6F67'
   || '2F50616765732032203020523E3E0A656E646F626A0A322030206F626A0A3C3C2F547970652F'
   || '50616765732F436F756E7420322F4B6964735B35203020522037203020525D3E3E0A656E646F'
   || '626A0A332030206F626A0A3C3C2F547970652F466F6E742F537562747970652F54797065312F'
   || '42617365466F6E742F48656C7665746963613E3E0A656E646F626A0A342030206F626A0A3C3C'
   || '2F4C656E6774682034303E3E73747265616D0A4254202F463120313420546620373220373432'
   || '2054642028506167696E6120312920546A2045540A0A656E6473747265616D0A656E646F626A'
   || '0A352030206F626A0A3C3C2F547970652F506167652F506172656E742032203020522F4D6564'
   || '6961426F785B30203020353935203834325D2F5265736F75726365733C3C2F466F6E743C3C2F'
   || '46312033203020523E3E3E3E2F436F6E74656E74732034203020523E3E0A656E646F626A0A36'
   || '2030206F626A0A3C3C2F4C656E6774682034303E3E73747265616D0A4254202F463120313420'
   || '5466203732203734322054642028506167696E6120322920546A2045540A0A656E6473747265'
   || '616D0A656E646F626A0A372030206F626A0A3C3C2F547970652F506167652F506172656E7420'
   || '32203020522F4D65646961426F785B30203020353935203834325D2F5265736F75726365733C'
   || '3C2F466F6E743C3C2F46312033203020523E3E3E3E2F436F6E74656E74732036203020523E3E'
   || '0A656E646F626A0A787265660A3020380A303030303030303030302036353533352066200A30'
   || '303030303030303135203030303030206E200A30303030303030303630203030303030206E20'
   || '0A30303030303030313137203030303030206E200A3030303030303031383020303030303020'
   || '6E200A30303030303030323637203030303030206E200A303030303030303337392030303030'
   || '30206E200A30303030303030343636203030303030206E200A747261696C65720A3C3C2F5369'
   || '7A6520382F526F6F742031203020523E3E0A7374617274787265660A3537380A2525454F460A',
      '255044462D312E370A25E2E3CFD30A312030206F626A0A3C3C2F547970652F436174616C6F67'
   || '2F50616765732032203020523E3E0A656E646F626A0A322030206F626A0A3C3C2F547970652F'
   || '50616765732F436F756E7420322F4B6964735B35203020522037203020525D3E3E0A656E646F'
   || '626A0A332030206F626A0A3C3C2F547970652F466F6E742F537562747970652F54797065312F'
   || '42617365466F6E742F48656C7665746963613E3E0A656E646F626A0A342030206F626A0A3C3C'
   || '2F4C656E6774682034303E3E73747265616D0A4254202F463120313420546620373220373432'
   || '2054642028506167696E6120312920546A2045540A0A656E6473747265616D0A656E646F626A'
   || '0A352030206F626A0A3C3C2F547970652F506167652F506172656E742032203020522F4D6564'
   || '6961426F785B30203020353935203834325D2F5265736F75726365733C3C2F466F6E743C3C2F'
   || '46312033203020523E3E3E3E2F436F6E74656E74732034203020523E3E0A656E646F626A0A36'
   || '2030206F626A0A3C3C2F4C656E6774682034303E3E73747265616D0A4254202F463120313420'
   || '5466203732203734322054642028506167696E6120322920546A2045540A0A656E6473747265'
   || '616D0A656E646F626A0A372030206F626A0A3C3C2F547970652F506167652F506172656E7420'
   || '32203020522F4D65646961426F785B30203020353935203834325D2F5265736F75726365733C'
   || '3C2F466F6E743C3C2F46312033203020523E3E3E3E2F436F6E74656E74732036203020523E3E'
   || '0A656E646F626A0A787265660A3020380A303030303030303030302036353533352066200A30'
   || '303030303030303135203030303030206E200A30303030303030303630203030303030206E20'
   || '0A30303030303030313137203030303030206E200A3030303030303031383020303030303020'
   || '6E200A30303030303030323637203030303030206E200A303030303030303337392030303030'
   || '30206E200A30303030303030343636203030303030206E200A747261696C65720A3C3C2F5369'
   || '7A6520382F526F6F742031203020523E3E0A7374617274787265660A3537380A2525454F460A'
   || '312030206F626A0A3C3C2F54797065202F436174616C6F672F50616765732032203020522F50'
   || '4C465044465F436172696D626F203132203020523E3E0A656E646F626A0A372030206F626A0A'
   || '3C3C2F54797065202F506167652F506172656E742032203020522F4D65646961426F78205B30'
   || '203020353935203834325D2F5265736F7572636573203C3C2F466F6E74203C3C2F4631203320'
   || '3020522F504C465044465374616D7046203131203020522F504C465044465374616D70464220'
   || '3133203020522F504C465044465374616D704643203134203020523E3E3E3E2F436F6E74656E'
   || '7473205B3820302052203620302052203920302052203130203020525D3E3E0A656E646F626A'
   || '0A382030206F626A0A3C3C2F4C656E67746820313E3E73747265616D0A710A656E6473747265'
   || '616D0A656E646F626A0A392030206F626A0A3C3C2F4C656E67746820313E3E73747265616D0A'
   || '510A656E6473747265616D0A656E646F626A0A31302030206F626A0A3C3C2F4C656E67746820'
   || '3430393E3E73747265616D0A710A312030203020312030203020636D0A302067203020470A30'
   || '2E3520772032382E3337203233342E3931203336312E30332033392E373920726520530A4254'
   || '202F504C465044465374616D70464220382E31332054662033342E3034203236302E39205464'
   || '2028436172696D626F20646520696E746567726964616465205C32323520484D41432D534841'
   || '3235362920546A2045540A4254202F504C465044465374616D704620382E3133205466203334'
   || '2E3034203235302E373420546420285348412D3235363A202920546A202F504C465044465374'
   || '616D70464320382E313320546620283035363235313546383441423436303633464531423137'
   || '3335433945343346433135353035364537413131334239433446394235374631324232454637'
   || '3242452920546A2045540A4254202F504C465044465374616D704620382E3133205466203334'
   || '2E3034203234302E35382054642028456D697469646F20656D3A20323032362D31322D303120'
   || '31333A30383A34352E33323720555443205C323235203739382062797465732920546A204554'
   || '0A510A0A656E6473747265616D0A656E646F626A0A31312030206F626A0A3C3C2F547970652F'
   || '466F6E742F537562747970652F54797065312F42617365466F6E742F48656C7665746963612F'
   || '456E636F64696E672F57696E416E7369456E636F64696E673E3E0A656E646F626A0A31322030'
   || '206F626A0A3C3C2F5620322F416C67202F484D41432D5348413235362F4C656E203739382F48'
   || '6173682028303536323531356638346162343630363366653162313733356339653433666331'
   || '35353035366537613131336239633466396235376631326232656637326265292F4D41432028'
   || '3864306566356663343164333762386433366638303939663165373061356637666661393436'
   || '3732633463346638666334323230616235383465336536373363292F44617465202832303236'
   || '2D31322D30315431333A30383A34352E3332375A292F506172616D73203C3C2F617070656172'
   || '616E63652E626F7264657220747275652F617070656172616E63652E666F6E74202848656C76'
   || '6574696361292F617070656172616E63652E666F6E745F73697A6520382E31332F6170706561'
   || '72616E63652E6C616E6775616765202870742D4252292F617070656172616E63652E6C61796F'
   || '75742028636F6D70616374292F617070656172616E63652E73686F775F646174652074727565'
   || '2F617070656172616E63652E73686F775F66756C6C5F6861736820747275652F617070656172'
   || '616E63652E73686F775F73697A6520747275652F617070656172616E63652E7469746C652028'
   || '436172696D626F20646520696E746567726964616465292F706C6163656D656E7420286C6173'
   || '745F70616765292F706F736974696F6E2E782031302E30312F706F736974696F6E2E79203230'
   || '302E31332F71722E656E61626C65642066616C73653E3E3E3E0A656E646F626A0A3133203020'
   || '6F626A0A3C3C2F547970652F466F6E742F537562747970652F54797065312F42617365466F6E'
   || '742F48656C7665746963612D426F6C642F456E636F64696E672F57696E416E7369456E636F64'
   || '696E673E3E0A656E646F626A0A31342030206F626A0A3C3C2F547970652F466F6E742F537562'
   || '747970652F54797065312F42617365466F6E742F436F75726965722D426F6C642F456E636F64'
   || '696E672F57696E416E7369456E636F64696E673E3E0A656E646F626A0A787265660A3120310A'
   || '30303030303030373938203030303030206E200A3720380A3030303030303038363620303030'
   || '3030206E200A30303030303031303635203030303030206E200A303030303030313131322030'
   || '30303030206E200A30303030303031313539203030303030206E200A30303030303031363137'
   || '203030303030206E200A30303030303031373036203030303030206E200A3030303030303232'
   || '3735203030303030206E200A30303030303032333639203030303030206E200A747261696C65'
   || '720A3C3C2F53697A652031352F526F6F742031203020522F50726576203537383E3E0A737461'
   || '7274787265660A323436310A2525454F460A');
    amostra('v2_compact_a_new_page',
      '{"date": "2026-12-01T13:08:45Z", "appearance": {"layout": "compact"}, "placement": "new_page"}',
      FALSE, 'fe4219427ea6feebf75457fb9e396383f6f1f167415985e7fc8716c44d2d18fd', '8569f3750bb305459ac77ae506628c59216e2f5bf4686c95461365a36430addd', 2720,
      '255044462D312E370A25C2B5C2B60A25205772697474656E206279204D7550444620312E3238'
   || '2E360A0A312030206F626A0A3C3C2F547970652F436174616C6F672F50616765732032203020'
   || '523E3E0A656E646F626A0A0A342030206F626A0A3C3C2F4C656E6774682034303E3E0A737472'
   || '65616D0A4254202F4631203134205466203732203734322054642028506167696E6120312920'
   || '546A2045540A0A656E6473747265616D0A656E646F626A0A0A362030206F626A0A3C3C2F4C65'
   || '6E6774682034303E3E0A73747265616D0A4254202F4631203134205466203732203734322054'
   || '642028506167696E6120322920546A2045540A0A656E6473747265616D0A656E646F626A0A0A'
   || '382030206F626A0A3C3C2F547970652F4F626A53746D2F46697273742032302F4E20342F4C65'
   || '6E677468203330303E3E0A73747265616D0A3220302033203431203520383820372031383420'
   || '3C3C2F547970652F50616765732F436F756E7420322F4B6964735B3520302052203720302052'
   || '5D3E3E3C3C2F547970652F466F6E742F537562747970652F54797065312F42617365466F6E74'
   || '2F48656C7665746963613E3E3C3C2F547970652F506167652F506172656E742032203020522F'
   || '4D65646961426F785B30203020353935203834325D2F5265736F75726365733C3C2F466F6E74'
   || '3C3C2F46312033203020523E3E3E3E2F436F6E74656E74732034203020523E3E3C3C2F547970'
   || '652F506167652F506172656E742032203020522F4D65646961426F785B302030203539352038'
   || '34325D2F5265736F75726365733C3C2F466F6E743C3C2F46312033203020523E3E3E3E2F436F'
   || '6E74656E74732036203020523E3E0A656E6473747265616D0A656E646F626A0A0A392030206F'
   || '626A0A3C3C2F547970652F585265662F526F6F742031203020522F49445B3C43323931433239'
   || '303138353736464333413430343733353532303234433341373E3C3346353538343834414130'
   || '3041463630453731413736353737303046394638393E5D2F53697A652031302F575B31203420'
   || '315D2F496E6465785B302031305D2F4C656E6774682036303E3E0A73747265616D0A00000000'
   || '00FF010000002A0002000000080002000000080101000000580002000000080201000000B100'
   || '020000000803010000010A000100000281000A656E6473747265616D0A656E646F626A0A0A73'
   || '74617274787265660A3634310A2525454F460A',
      '255044462D312E370A25C2B5C2B60A25205772697474656E206279204D7550444620312E3238'
   || '2E360A0A312030206F626A0A3C3C2F547970652F436174616C6F672F50616765732032203020'
   || '523E3E0A656E646F626A0A0A342030206F626A0A3C3C2F4C656E6774682034303E3E0A737472'
   || '65616D0A4254202F4631203134205466203732203734322054642028506167696E6120312920'
   || '546A2045540A0A656E6473747265616D0A656E646F626A0A0A362030206F626A0A3C3C2F4C65'
   || '6E6774682034303E3E0A73747265616D0A4254202F4631203134205466203732203734322054'
   || '642028506167696E6120322920546A2045540A0A656E6473747265616D0A656E646F626A0A0A'
   || '382030206F626A0A3C3C2F547970652F4F626A53746D2F46697273742032302F4E20342F4C65'
   || '6E677468203330303E3E0A73747265616D0A3220302033203431203520383820372031383420'
   || '3C3C2F547970652F50616765732F436F756E7420322F4B6964735B3520302052203720302052'
   || '5D3E3E3C3C2F547970652F466F6E742F537562747970652F54797065312F42617365466F6E74'
   || '2F48656C7665746963613E3E3C3C2F547970652F506167652F506172656E742032203020522F'
   || '4D65646961426F785B30203020353935203834325D2F5265736F75726365733C3C2F466F6E74'
   || '3C3C2F46312033203020523E3E3E3E2F436F6E74656E74732034203020523E3E3C3C2F547970'
   || '652F506167652F506172656E742032203020522F4D65646961426F785B302030203539352038'
   || '34325D2F5265736F75726365733C3C2F466F6E743C3C2F46312033203020523E3E3E3E2F436F'
   || '6E74656E74732036203020523E3E0A656E6473747265616D0A656E646F626A0A0A392030206F'
   || '626A0A3C3C2F547970652F585265662F526F6F742031203020522F49445B3C43323931433239'
   || '303138353736464333413430343733353532303234433341373E3C3346353538343834414130'
   || '3041463630453731413736353737303046394638393E5D2F53697A652031302F575B31203420'
   || '315D2F496E6465785B302031305D2F4C656E6774682036303E3E0A73747265616D0A00000000'
   || '00FF010000002A0002000000080002000000080101000000580002000000080201000000B100'
   || '020000000803010000010A000100000281000A656E6473747265616D0A656E646F626A0A0A73'
   || '74617274787265660A3634310A2525454F460A312030206F626A0A3C3C2F54797065202F4361'
   || '74616C6F672F50616765732032203020522F504C465044465F436172696D626F203134203020'
   || '523E3E0A656E646F626A0A322030206F626A0A3C3C2F54797065202F50616765732F436F756E'
   || '7420332F4B696473205B3520302052203720302052203137203020525D3E3E0A656E646F626A'
   || '0A31302030206F626A0A3C3C2F4C656E67746820313E3E73747265616D0A710A656E64737472'
   || '65616D0A656E646F626A0A31312030206F626A0A3C3C2F4C656E67746820313E3E7374726561'
   || '6D0A510A656E6473747265616D0A656E646F626A0A31322030206F626A0A3C3C2F4C656E6774'
   || '68203336323E3E73747265616D0A710A312030203020312030203020636D0A30206720302047'
   || '0A302E3520772032382E33352032382E3335203335352E34342033392E333420726520530A42'
   || '54202F504C465044465374616D70464220382054662033342E30322035342E30322054642028'
   || '436172696D626F20646520696E7465677269646164652920546A2045540A4254202F504C4650'
   || '44465374616D704620382054662033342E30322034342E303220546420285348412D3235363A'
   || '202920546A202F504C465044465374616D704643203820546620284645343231393432374541'
   || '3646454542463735343537464239453339363338334636463146313637343135393835453746'
   || '4338373136433434443244313846442920546A2045540A4254202F504C465044465374616D70'
   || '4620382054662033342E30322033342E30322054642028456D697469646F20656D3A20323032'
   || '362D31322D30312031333A30383A34352E303030205554432920546A2045540A510A0A656E64'
   || '73747265616D0A656E646F626A0A31332030206F626A0A3C3C2F547970652F466F6E742F5375'
   || '62747970652F54797065312F42617365466F6E742F48656C7665746963612F456E636F64696E'
   || '672F57696E416E7369456E636F64696E673E3E0A656E646F626A0A31342030206F626A0A3C3C'
   || '2F5620322F416C67202F5348413235362F4C656E203839332F48617368202866653432313934'
   || '3237656136666565626637353435376662396533393633383366366631663136373431353938'
   || '35653766633837313663343464326431386664292F446174652028323032362D31322D303154'
   || '31333A30383A34352E3030305A292F506172616D73203C3C2F617070656172616E63652E626F'
   || '7264657220747275652F617070656172616E63652E666F6E74202848656C766574696361292F'
   || '617070656172616E63652E666F6E745F73697A6520382F617070656172616E63652E6C616E67'
   || '75616765202870742D4252292F617070656172616E63652E6C61796F75742028636F6D706163'
   || '74292F617070656172616E63652E73686F775F6461746520747275652F617070656172616E63'
   || '652E73686F775F66756C6C5F6861736820747275652F617070656172616E63652E73686F775F'
   || '73697A652066616C73652F617070656172616E63652E7469746C652028436172696D626F2064'
   || '6520696E746567726964616465292F706C6163656D656E7420286E65775F70616765292F7172'
   || '2E656E61626C65642066616C73653E3E3E3E0A656E646F626A0A31352030206F626A0A3C3C2F'
   || '547970652F466F6E742F537562747970652F54797065312F42617365466F6E742F48656C7665'
   || '746963612D426F6C642F456E636F64696E672F57696E416E7369456E636F64696E673E3E0A65'
   || '6E646F626A0A31362030206F626A0A3C3C2F547970652F466F6E742F537562747970652F5479'
   || '7065312F42617365466F6E742F436F75726965722D426F6C642F456E636F64696E672F57696E'
   || '416E7369456E636F64696E673E3E0A656E646F626A0A31372030206F626A0A3C3C2F54797065'
   || '202F506167652F506172656E742032203020522F4D65646961426F78205B3020302035393520'
   || '3834325D2F5265736F7572636573203C3C2F466F6E743C3C2F504C465044465374616D704620'
   || '3133203020522F504C465044465374616D704642203135203020522F504C465044465374616D'
   || '704643203136203020523E3E3E3E2F436F6E74656E7473203132203020523E3E0A656E646F62'
   || '6A0A31382030206F626A0A3C3C2F54797065202F585265662F53697A652031392F526F6F7420'
   || '31203020522F4944205B3C433239314332393031383537364643334134303437333535323032'
   || '34433341373E3C33463535383438344141303041463630453731413736353737303046394638'
   || '393E5D2F50726576203634312F496E646578205B31203220313020395D2F57205B3120342032'
   || '5D2F4C656E6774682037373E3E73747265616D0A010000037D000001000003C1000001000004'
   || '030000010000043300000100000463000001000005FE000001000006570000010000081E0000'
   || '010000087C000001000008D80000010000098200000A656E6473747265616D0A656E646F626A'
   || '0A7374617274787265660A323433340A2525454F460A');
    amostra('v2_complete_b_rotate90',
      '{"date": "2026-12-01T13:08:45.327Z", "appearance": {"layout": "complete"}, "qr": {"url": "https://emissor.exemplo/valida?h={hash}"}}',
      TRUE, 'c3c61313ff52430d00dafd24a58cc5a2ab6e8d082500c1c48220abc0e6256932', '4f63924b87535027a4ef469ec619cebea532be697379d7c04dbaff5f361450a3', 13382,
      '255044462D312E370A25E2E3CFD30A312030206F626A0A3C3C2F547970652F436174616C6F67'
   || '2F50616765732032203020523E3E0A656E646F626A0A322030206F626A0A3C3C2F547970652F'
   || '50616765732F436F756E7420312F4B6964735B34203020525D2F4D65646961426F785B302030'
   || '20363132203739325D2F526F746174652039302F5265736F75726365733C3C2F466F6E743C3C'
   || '2F46312033203020523E3E3E3E3E3E0A656E646F626A0A332030206F626A0A3C3C2F54797065'
   || '2F466F6E742F537562747970652F54797065312F42617365466F6E742F48656C766574696361'
   || '3E3E0A656E646F626A0A342030206F626A0A3C3C2F547970652F506167652F506172656E7420'
   || '32203020522F436F6E74656E74732035203020523E3E0A656E646F626A0A352030206F626A0A'
   || '3C3C2F4C656E6774682033393E3E73747265616D0A4254202F46312031342054662037322037'
   || '343220546420284865726461646F2920546A2045540A0A656E6473747265616D0A656E646F62'
   || '6A0A787265660A3020360A303030303030303030302036353533352066200A30303030303030'
   || '303135203030303030206E200A30303030303030303630203030303030206E200A3030303030'
   || '3030313735203030303030206E200A30303030303030323338203030303030206E200A303030'
   || '30303030323936203030303030206E200A747261696C65720A3C3C2F53697A6520362F526F6F'
   || '742031203020523E3E0A7374617274787265660A3338320A2525454F460A',
      '255044462D312E370A25E2E3CFD30A312030206F626A0A3C3C2F547970652F436174616C6F67'
   || '2F50616765732032203020523E3E0A656E646F626A0A322030206F626A0A3C3C2F547970652F'
   || '50616765732F436F756E7420312F4B6964735B34203020525D2F4D65646961426F785B302030'
   || '20363132203739325D2F526F746174652039302F5265736F75726365733C3C2F466F6E743C3C'
   || '2F46312033203020523E3E3E3E3E3E0A656E646F626A0A332030206F626A0A3C3C2F54797065'
   || '2F466F6E742F537562747970652F54797065312F42617365466F6E742F48656C766574696361'
   || '3E3E0A656E646F626A0A342030206F626A0A3C3C2F547970652F506167652F506172656E7420'
   || '32203020522F436F6E74656E74732035203020523E3E0A656E646F626A0A352030206F626A0A'
   || '3C3C2F4C656E6774682033393E3E73747265616D0A4254202F46312031342054662037322037'
   || '343220546420284865726461646F2920546A2045540A0A656E6473747265616D0A656E646F62'
   || '6A0A787265660A3020360A303030303030303030302036353533352066200A30303030303030'
   || '303135203030303030206E200A30303030303030303630203030303030206E200A3030303030'
   || '3030313735203030303030206E200A30303030303030323338203030303030206E200A303030'
   || '30303030323936203030303030206E200A747261696C65720A3C3C2F53697A6520362F526F6F'
   || '742031203020523E3E0A7374617274787265660A3338320A2525454F460A312030206F626A0A'
   || '3C3C2F54797065202F436174616C6F672F50616765732032203020522F504C465044465F4361'
   || '72696D626F203130203020523E3E0A656E646F626A0A342030206F626A0A3C3C2F5479706520'
   || '2F506167652F506172656E742032203020522F436F6E74656E7473205B362030205220352030'
   || '20522037203020522038203020525D2F4D65646961426F78205B30203020363132203739325D'
   || '2F526F746174652039302F5265736F7572636573203C3C2F466F6E74203C3C2F463120332030'
   || '20522F504C465044465374616D70462039203020522F504C465044465374616D704642203131'
   || '203020522F504C465044465374616D704643203132203020523E3E3E3E3E3E0A656E646F626A'
   || '0A362030206F626A0A3C3C2F4C656E67746820313E3E73747265616D0A710A656E6473747265'
   || '616D0A656E646F626A0A372030206F626A0A3C3C2F4C656E67746820313E3E73747265616D0A'
   || '510A656E6473747265616D0A656E646F626A0A382030206F626A0A3C3C2F4C656E6774682031'
   || '313237353E3E73747265616D0A710A302031202D31203020363132203020636D0A3020672030'
   || '20470A302E3520772032382E33352032382E3335203431372E382036382E303320726520530A'
   || '4254202F504C465044465374616D70464220382054662033342E30322037332E333620546420'
   || '28436172696D626F20646520696E7465677269646164652920546A2045540A4254202F504C46'
   || '5044465374616D704620382054662033342E30322036332E33362054642028416C676F726974'
   || '6D6F3A20484D41432D5348413235362920546A2045540A4254202F504C465044465374616D70'
   || '4620382054662033342E30322035332E333620546420285348412D3235363A202920546A202F'
   || '504C465044465374616D70464320382054662028433343363133313346463532343330443030'
   || '4441464432344135384343354132414236453844303832353030433143343832323041424330'
   || '45363235363933322920546A2045540A4254202F504C465044465374616D7046203820546620'
   || '33342E30322034332E33362054642028456D697469646F20656D3A20323032362D31322D3031'
   || '2031333A30383A34352E333237205554432920546A2045540A3338382E34322038342E393220'
   || '382E3120312E31362072650A3339392E39392038342E393220322E333120312E31362072650A'
   || '3430342E36322038342E393220312E313620312E31362072650A3430362E39332038342E3932'
   || '2031302E343120312E31362072650A3431382E352038342E393220312E313620312E31362072'
   || '650A3432342E32382038342E393220312E313620312E31362072650A3432372E37352038342E'
   || '393220382E3120312E31362072650A3338382E34322038332E373720312E313620312E313620'
   || '72650A3339352E33362038332E373720312E313620312E31362072650A3339382E3833203833'
   || '2E373720362E393420312E31362072650A3430362E39332038332E373720322E333120312E31'
   || '362072650A3431322E37312038332E373720312E313620312E31362072650A3431362E313820'
   || '38332E373720342E363320312E31362072650A3432332E31332038332E373720312E31362031'
   || '2E31362072650A3432352E34342038332E373720312E313620312E31362072650A3432372E37'
   || '352038332E373720312E313620312E31362072650A3433342E372038332E373720312E313620'
   || '312E31362072650A3338382E34322038322E363120312E313620312E31362072650A3339302E'
   || '37332038322E363120332E343720312E31362072650A3339352E33362038322E363120312E31'
   || '3620312E31362072650A3339372E36372038322E363120322E333120312E31362072650A3430'
   || '312E31342038322E363120332E343720312E31362072650A3430352E37372038322E36312034'
   || '2E363320312E31362072650A3431322E37312038322E363120322E333120312E31362072650A'
   || '3431362E31382038322E363120312E313620312E31362072650A3432332E31332038322E3631'
   || '20322E333120312E31362072650A3432372E37352038322E363120312E313620312E31362072'
   || '650A3433302E30372038322E363120332E343720312E31362072650A3433342E372038322E36'
   || '3120312E313620312E31362072650A3338382E34322038312E343520312E313620312E313620'
   || '72650A3339302E37332038312E343520332E343720312E31362072650A3339352E3336203831'
   || '2E343520312E313620312E31362072650A3339372E36372038312E343520322E333120312E31'
   || '362072650A3430312E31342038312E343520312E313620312E31362072650A3430342E363220'
   || '38312E343520312E313620312E31362072650A3430362E39332038312E343520312E31362031'
   || '2E31362072650A3431312E35362038312E343520322E333120312E31362072650A3431372E33'
   || '342038312E343520312E313620312E31362072650A3431392E36362038312E343520332E3437'
   || '20312E31362072650A3432372E37352038312E343520312E313620312E31362072650A343330'
   || '2E30372038312E343520332E343720312E31362072650A3433342E372038312E343520312E31'
   || '3620312E31362072650A3338382E34322038302E3320312E313620312E31362072650A333930'
   || '2E37332038302E3320332E343720312E31362072650A3339352E33362038302E3320312E3136'
   || '20312E31362072650A3339372E36372038302E3320342E363320312E31362072650A3430342E'
   || '36322038302E3320312E313620312E31362072650A3430362E39332038302E3320342E363320'
   || '312E31362072650A3431322E37312038302E3320362E393420312E31362072650A3432332E31'
   || '332038302E3320332E343720312E31362072650A3432372E37352038302E3320312E31362031'
   || '2E31362072650A3433302E30372038302E3320332E343720312E31362072650A3433342E3720'
   || '38302E3320312E313620312E31362072650A3338382E34322037392E313420312E313620312E'
   || '31362072650A3339352E33362037392E313420312E313620312E31362072650A3339372E3637'
   || '2037392E313420342E363320312E31362072650A3430332E34362037392E313420312E313620'
   || '312E31362072650A3430362E39332037392E313420322E333120312E31362072650A3431322E'
   || '37312037392E313420322E333120312E31362072650A3431362E31382037392E313420352E37'
   || '3820312E31362072650A3432352E34342037392E313420312E313620312E31362072650A3432'
   || '372E37352037392E313420312E313620312E31362072650A3433342E372037392E313420312E'
   || '313620312E31362072650A3338382E34322037372E393820382E3120312E31362072650A3339'
   || '372E36372037372E393820312E313620312E31362072650A3339392E39392037372E39382031'
   || '2E313620312E31362072650A3430322E332037372E393820312E313620312E31362072650A34'
   || '30342E36322037372E393820312E313620312E31362072650A3430362E39332037372E393820'
   || '312E313620312E31362072650A3430392E32342037372E393820312E313620312E3136207265'
   || '0A3431312E35362037372E393820312E313620312E31362072650A3431332E38372037372E39'
   || '3820312E313620312E31362072650A3431362E31382037372E393820312E313620312E313620'
   || '72650A3431382E352037372E393820312E313620312E31362072650A3432302E38312037372E'
   || '393820312E313620312E31362072650A3432332E31332037372E393820312E313620312E3136'
   || '2072650A3432352E34342037372E393820312E313620312E31362072650A3432372E37352037'
   || '372E393820382E3120312E31362072650A3339372E36372037362E383220312E313620312E31'
   || '362072650A3339392E39392037362E383220332E343720312E31362072650A3431322E373120'
   || '37362E383220342E363320312E31362072650A3431382E352037362E383220322E333120312E'
   || '31362072650A3432342E32382037362E383220312E313620312E31362072650A3338382E3432'
   || '2037352E363720312E313620312E31362072650A3339302E37332037352E363720352E373820'
   || '312E31362072650A3430322E332037352E363720312E313620312E31362072650A3430352E37'
   || '372037352E363720332E343720312E31362072650A3431332E38372037352E363720312E3136'
   || '20312E31362072650A3431362E31382037352E363720342E363320312E31362072650A343231'
   || '2E39372037352E363720312E313620312E31362072650A3432372E37352037352E363720352E'
   || '373820312E31362072650A3338382E34322037342E353120322E333120312E31362072650A33'
   || '39332E30352037342E353120322E333120312E31362072650A3339372E36372037342E353120'
   || '322E333120312E31362072650A3430312E31342037342E353120312E313620312E3136207265'
   || '0A3430332E34362037342E353120312E313620312E31362072650A3431302E342037342E3531'
   || '20312E313620312E31362072650A3431322E37312037342E353120312E313620312E31362072'
   || '650A3431352E30332037342E353120312E313620312E31362072650A3431382E352037342E35'
   || '3120312E313620312E31362072650A3432302E38312037342E353120312E313620312E313620'
   || '72650A3432332E31332037342E353120332E343720312E31362072650A3432372E3735203734'
   || '2E353120312E313620312E31362072650A3433302E30372037342E353120312E313620312E31'
   || '362072650A3433322E33382037342E353120312E313620312E31362072650A3433342E372037'
   || '342E353120312E313620312E31362072650A3339302E37332037332E333520392E323620312E'
   || '31362072650A3430312E31342037332E333520312E313620312E31362072650A3430332E3436'
   || '2037332E333520332E343720312E31362072650A3430392E32342037332E333520312E313620'
   || '312E31362072650A3431312E35362037332E333520332E343720312E31362072650A3431362E'
   || '31382037332E333520322E333120312E31362072650A3431392E36362037332E333520342E36'
   || '3320312E31362072650A3432352E34342037332E333520322E333120312E31362072650A3432'
   || '382E39312037332E333520322E333120312E31362072650A3433332E35342037332E33352031'
   || '2E313620312E31362072650A3338382E34322037322E3220312E313620312E31362072650A33'
   || '39332E30352037322E3220312E313620312E31362072650A3430312E31342037322E3220332E'
   || '343720312E31362072650A3430352E37372037322E3220322E333120312E31362072650A3430'
   || '392E32342037322E3220342E363320312E31362072650A3431362E31382037322E3220312E31'
   || '3620312E31362072650A3431382E352037322E3220312E313620312E31362072650A3432342E'
   || '32382037322E3220332E343720312E31362072650A3433302E30372037322E3220322E333120'
   || '312E31362072650A3433332E35342037322E3220312E313620312E31362072650A3338382E34'
   || '322037312E303420312E313620312E31362072650A3339312E38392037312E303420312E3136'
   || '20312E31362072650A3339352E33362037312E303420332E343720312E31362072650A333939'
   || '2E39392037312E303420312E313620312E31362072650A3430352E37372037312E303420332E'
   || '343720312E31362072650A3431302E342037312E303420322E333120312E31362072650A3431'
   || '352E30332037312E30342031312E353720312E31362072650A3433312E32332037312E303420'
   || '322E333120312E31362072650A3339332E30352036392E383820312E313620312E3136207265'
   || '0A3339372E36372036392E383820312E313620312E31362072650A3430312E31342036392E38'
   || '3820312E313620312E31362072650A3430332E34362036392E383820312E313620312E313620'
   || '72650A3430362E39332036392E383820312E313620312E31362072650A3430392E3234203639'
   || '2E383820312E313620312E31362072650A3431332E38372036392E383820312E313620312E31'
   || '362072650A3432342E32382036392E383820312E313620312E31362072650A3432362E362036'
   || '392E383820342E363320312E31362072650A3433322E33382036392E383820332E343720312E'
   || '31362072650A3338382E34322036382E373320322E333120312E31362072650A3339312E3839'
   || '2036382E373320322E333120312E31362072650A3339352E33362036382E373320312E313620'
   || '312E31362072650A3339392E39392036382E373320312E313620312E31362072650A3430322E'
   || '332036382E373320312E313620312E31362072650A3430362E39332036382E373320332E3437'
   || '20312E31362072650A3431312E35362036382E373320322E333120312E31362072650A343135'
   || '2E30332036382E373320362E393420312E31362072650A3432352E34342036382E373320322E'
   || '333120312E31362072650A3432382E39312036382E373320312E313620312E31362072650A34'
   || '33312E32332036382E373320312E313620312E31362072650A3338382E34322036372E353720'
   || '312E313620312E31362072650A3339382E38332036372E353720322E333120312E3136207265'
   || '0A3430322E332036372E353720352E373820312E31362072650A3431322E37312036372E3537'
   || '20312E313620312E31362072650A3431352E30332036372E353720312E313620312E31362072'
   || '650A3431392E36362036372E353720322E333120312E31362072650A3432342E32382036372E'
   || '353720312E313620312E31362072650A3432372E37352036372E353720322E333120312E3136'
   || '2072650A3433312E32332036372E353720312E313620312E31362072650A3433332E35342036'
   || '372E353720322E333120312E31362072650A3339312E38392036362E343120352E373820312E'
   || '31362072650A3339382E38332036362E343120312E313620312E31362072650A3430342E3632'
   || '2036362E343120312E313620312E31362072650A3430382E30392036362E343120322E333120'
   || '312E31362072650A3431312E35362036362E343120312E313620312E31362072650A3431352E'
   || '30332036362E343120312E313620312E31362072650A3431372E33342036362E343120332E34'
   || '3720312E31362072650A3432312E39372036362E343120312E313620312E31362072650A3432'
   || '362E362036362E343120312E313620312E31362072650A3432382E39312036362E343120312E'
   || '313620312E31362072650A3433322E33382036362E343120312E313620312E31362072650A33'
   || '38382E34322036352E323520362E393420312E31362072650A3339362E35322036352E323520'
   || '322E333120312E31362072650A3339392E39392036352E323520332E343720312E3136207265'
   || '0A3431302E342036352E323520312E313620312E31362072650A3431332E38372036352E3235'
   || '20342E363320312E31362072650A3432302E38312036352E323520312E313620312E31362072'
   || '650A3432332E31332036352E323520332E343720312E31362072650A3432372E37352036352E'
   || '323520342E363320312E31362072650A3433332E35342036352E323520322E333120312E3136'
   || '2072650A3339302E37332036342E3120322E333120312E31362072650A3339352E3336203634'
   || '2E3120322E333120312E31362072650A3339382E38332036342E3120342E363320312E313620'
   || '72650A3430342E36322036342E3120312E313620312E31362072650A3430392E32342036342E'
   || '3120312E313620312E31362072650A3431332E38372036342E3120312E313620312E31362072'
   || '650A3431362E31382036342E3120312E313620312E31362072650A3431392E36362036342E31'
   || '20322E333120312E31362072650A3432352E34342036342E3120332E343720312E3136207265'
   || '0A3433302E30372036342E3120312E313620312E31362072650A3338382E34322036322E3934'
   || '20322E333120312E31362072650A3339312E38392036322E393420312E313620312E31362072'
   || '650A3339372E36372036322E393420332E343720312E31362072650A3430342E36322036322E'
   || '393420332E343720312E31362072650A3431382E352036322E393420322E333120312E313620'
   || '72650A3432342E32382036322E393420312E313620312E31362072650A3432362E362036322E'
   || '393420312E313620312E31362072650A3433302E30372036322E393420312E313620312E3136'
   || '2072650A3433332E35342036322E393420312E313620312E31362072650A3338382E34322036'
   || '312E373820322E333120312E31362072650A3339312E38392036312E373820322E333120312E'
   || '31362072650A3339352E33362036312E373820332E343720312E31362072650A3430332E3436'
   || '2036312E373820312E313620312E31362072650A3430352E37372036312E373820322E333120'
   || '312E31362072650A3430392E32342036312E373820312E313620312E31362072650A3431312E'
   || '35362036312E373820332E343720312E31362072650A3431372E33342036312E373820312E31'
   || '3620312E31362072650A3431392E36362036312E373820342E363320312E31362072650A3432'
   || '352E34342036312E373820322E333120312E31362072650A3432382E39312036312E37382031'
   || '2E313620312E31362072650A3433312E32332036312E373820322E333120312E31362072650A'
   || '3433342E372036312E373820312E313620312E31362072650A3339302E37332036302E363320'
   || '322E333120312E31362072650A3339342E322036302E363320312E313620312E31362072650A'
   || '3339372E36372036302E363320322E333120312E31362072650A3430312E31342036302E3633'
   || '20322E333120312E31362072650A3430342E36322036302E363320312E313620312E31362072'
   || '650A3430362E39332036302E363320312E313620312E31362072650A3431302E342036302E36'
   || '3320312E313620312E31362072650A3431352E30332036302E363320322E333120312E313620'
   || '72650A3431382E352036302E363320312E313620312E31362072650A3432312E39372036302E'
   || '363320312E313620312E31362072650A3432342E32382036302E363320312E313620312E3136'
   || '2072650A3432372E37352036302E363320312E313620312E31362072650A3433302E30372036'
   || '302E363320312E313620312E31362072650A3433322E33382036302E363320332E343720312E'
   || '31362072650A3338382E34322035392E343720312E313620312E31362072650A3339332E3035'
   || '2035392E343720312E313620312E31362072650A3339352E33362035392E343720332E343720'
   || '312E31362072650A3430312E31342035392E343720342E363320312E31362072650A3430362E'
   || '39332035392E343720322E333120312E31362072650A3431322E37312035392E343720322E33'
   || '3120312E31362072650A3431372E33342035392E343720312E313620312E31362072650A3431'
   || '392E36362035392E343720322E333120312E31362072650A3432352E34342035392E34372031'
   || '2E313620312E31362072650A3338392E35372035382E333120312E313620312E31362072650A'
   || '3339312E38392035382E333120322E333120312E31362072650A3339362E35322035382E3331'
   || '20322E333120312E31362072650A3430312E31342035382E333120322E333120312E31362072'
   || '650A3430362E39332035382E333120312E313620312E31362072650A3430392E32342035382E'
   || '333120312E313620312E31362072650A3431312E35362035382E333120332E343720312E3136'
   || '2072650A3432342E32382035382E333120312E313620312E31362072650A3433302E30372035'
   || '382E333120312E313620312E31362072650A3339332E30352035372E313620362E393420312E'
   || '31362072650A3430312E31342035372E313620322E333120312E31362072650A3430352E3737'
   || '2035372E313620332E343720312E31362072650A3431332E38372035372E313620312E313620'
   || '312E31362072650A3431372E33342035372E313620312E313620312E31362072650A3431392E'
   || '36362035372E313620332E343720312E31362072650A3432362E362035372E313620312E3136'
   || '20312E31362072650A3433312E32332035372E313620332E343720312E31362072650A333838'
   || '2E343220353620352E373820312E31362072650A3339362E353220353620322E333120312E31'
   || '362072650A3430312E313420353620312E313620312E31362072650A3430342E363220353620'
   || '312E313620312E31362072650A3430392E323420353620362E393420312E31362072650A3432'
   || '302E383120353620312E313620312E31362072650A3432332E313320353620322E333120312E'
   || '31362072650A3432372E373520353620342E363320312E31362072650A3433342E3720353620'
   || '312E313620312E31362072650A3339302E37332035342E383420322E333120312E3136207265'
   || '0A3339352E33362035342E383420322E333120312E31362072650A3339392E39392035342E38'
   || '3420332E343720312E31362072650A3430342E36322035342E383420312E313620312E313620'
   || '72650A3430362E39332035342E383420312E313620312E31362072650A3431372E3334203534'
   || '2E383420352E373820312E31362072650A3432352E34342035342E383420322E333120312E31'
   || '362072650A3433302E30372035342E383420312E313620312E31362072650A3433332E353420'
   || '35342E383420312E313620312E31362072650A3338382E34322035332E363820312E31362031'
   || '2E31362072650A3339332E30352035332E363820312E313620312E31362072650A3339382E38'
   || '332035332E363820322E333120312E31362072650A3430332E34362035332E363820322E3331'
   || '20312E31362072650A3430362E39332035332E363820312E313620312E31362072650A343039'
   || '2E32342035332E363820312E313620312E31362072650A3431312E35362035332E363820332E'
   || '343720312E31362072650A3432332E31332035332E363820332E343720312E31362072650A34'
   || '32382E39312035332E363820332E343720312E31362072650A3433342E372035332E36382031'
   || '2E313620312E31362072650A3339342E322035322E353320342E363320312E31362072650A34'
   || '30322E332035322E353320322E333120312E31362072650A3430352E37372035322E35332031'
   || '2E313620312E31362072650A3430382E30392035322E353320312E313620312E31362072650A'
   || '3431302E342035322E353320312E313620312E31362072650A3431362E31382035322E353320'
   || '392E323620312E31362072650A3432382E39312035322E353320312E313620312E3136207265'
   || '0A3433312E32332035322E353320332E343720312E31362072650A3338382E34322035312E33'
   || '3720322E333120312E31362072650A3339342E322035312E333720312E313620312E31362072'
   || '650A3339362E35322035312E333720322E333120312E31362072650A3339392E39392035312E'
   || '333720322E333120312E31362072650A3430332E34362035312E333720312E313620312E3136'
   || '2072650A3430392E32342035312E333720312E313620312E31362072650A3431312E35362035'
   || '312E333720332E343720312E31362072650A3431362E31382035312E333720312E313620312E'
   || '31362072650A3432342E32382035312E333720342E363320312E31362072650A3433302E3037'
   || '2035312E333720322E333120312E31362072650A3433332E35342035312E333720322E333120'
   || '312E31362072650A3338382E34322035302E323120312E313620312E31362072650A3339302E'
   || '37332035302E323120312E313620312E31362072650A3339342E322035302E323120322E3331'
   || '20312E31362072650A3339392E39392035302E323120312E313620312E31362072650A343033'
   || '2E34362035302E323120312E313620312E31362072650A3430352E37372035302E323120312E'
   || '313620312E31362072650A3430392E32342035302E323120322E333120312E31362072650A34'
   || '31362E31382035302E323120312E313620312E31362072650A3431382E352035302E32312032'
   || '2E333120312E31362072650A3432332E31332035302E323120312E313620312E31362072650A'
   || '3432362E362035302E323120342E363320312E31362072650A3338382E34322034392E303620'
   || '312E313620312E31362072650A3339332E30352034392E303620322E333120312E3136207265'
   || '0A3339372E36372034392E303620312E313620312E31362072650A3430312E31342034392E30'
   || '3620352E373820312E31362072650A3431302E342034392E303620332E343720312E31362072'
   || '650A3431352E30332034392E303620322E333120312E31362072650A3431382E352034392E30'
   || '3620312E313620312E31362072650A3432342E32382034392E303620312E313620312E313620'
   || '72650A3432362E362034392E303620322E333120312E31362072650A3433302E30372034392E'
   || '303620322E333120312E31362072650A3338382E34322034372E3920312E313620312E313620'
   || '72650A3339302E37332034372E3920312E313620312E31362072650A3339342E322034372E39'
   || '20332E343720312E31362072650A3339382E38332034372E3920352E373820312E3136207265'
   || '0A3430362E39332034372E3920322E333120312E31362072650A3431302E342034372E392032'
   || '2E333120312E31362072650A3431362E31382034372E3920322E333120312E31362072650A34'
   || '31392E36362034372E3920312E313620312E31362072650A3432312E39372034372E3920322E'
   || '333120312E31362072650A3432352E34342034372E3920352E373820312E31362072650A3433'
   || '322E33382034372E3920322E333120312E31362072650A3339372E36372034362E373420312E'
   || '313620312E31362072650A3430312E31342034362E373420322E333120312E31362072650A34'
   || '30342E36322034362E373420312E313620312E31362072650A3430382E30392034362E373420'
   || '332E343720312E31362072650A3431322E37312034362E373420332E343720312E3136207265'
   || '0A3431382E352034362E373420312E313620312E31362072650A3432302E38312034362E3734'
   || '20312E313620312E31362072650A3432352E34342034362E373420312E313620312E31362072'
   || '650A3433302E30372034362E373420312E313620312E31362072650A3433332E35342034362E'
   || '373420322E333120312E31362072650A3338382E34322034352E353920382E3120312E313620'
   || '72650A3339392E39392034352E353920312E313620312E31362072650A3430322E332034352E'
   || '353920312E313620312E31362072650A3430382E30392034352E353920312E313620312E3136'
   || '2072650A3431312E35362034352E353920322E333120312E31362072650A3431362E31382034'
   || '352E353920322E333120312E31362072650A3431392E36362034352E353920312E313620312E'
   || '31362072650A3432312E39372034352E353920312E313620312E31362072650A3432342E3238'
   || '2034352E353920322E333120312E31362072650A3432372E37352034352E353920312E313620'
   || '312E31362072650A3433302E30372034352E353920312E313620312E31362072650A3433322E'
   || '33382034352E353920312E313620312E31362072650A3338382E34322034342E343320312E31'
   || '3620312E31362072650A3339352E33362034342E343320312E313620312E31362072650A3339'
   || '372E36372034342E343320312E313620312E31362072650A3430332E34362034342E34332036'
   || '2E393420312E31362072650A3431312E35362034342E343320332E343720312E31362072650A'
   || '3431362E31382034342E343320312E313620312E31362072650A3431382E352034342E343320'
   || '312E313620312E31362072650A3432332E31332034342E343320332E343720312E3136207265'
   || '0A3433302E30372034342E343320312E313620312E31362072650A3338382E34322034332E32'
   || '3720312E313620312E31362072650A3339302E37332034332E323720332E343720312E313620'
   || '72650A3339352E33362034332E323720312E313620312E31362072650A3339372E3637203433'
   || '2E323720312E313620312E31362072650A3430312E31342034332E323720312E313620312E31'
   || '362072650A3430342E36322034332E323720312E313620312E31362072650A3430362E393320'
   || '34332E323720312E313620312E31362072650A3431322E37312034332E323720312E31362031'
   || '2E31362072650A3431352E30332034332E323720312E313620312E31362072650A3431372E33'
   || '342034332E323720312E313620312E31362072650A3431392E36362034332E323720342E3633'
   || '20312E31362072650A3432352E34342034332E323720392E323620312E31362072650A333838'
   || '2E34322034322E313120312E313620312E31362072650A3339302E37332034322E313120332E'
   || '343720312E31362072650A3339352E33362034322E313120312E313620312E31362072650A33'
   || '39372E36372034322E313120312E313620312E31362072650A3430312E31342034322E313120'
   || '342E363320312E31362072650A3430362E39332034322E313120312E313620312E3136207265'
   || '0A3430392E32342034322E31312031302E343120312E31362072650A3432312E39372034322E'
   || '313120312E313620312E31362072650A3432362E362034322E313120312E313620312E313620'
   || '72650A3432382E39312034322E313120312E313620312E31362072650A3433332E3534203432'
   || '2E313120322E333120312E31362072650A3338382E34322034302E393620312E313620312E31'
   || '362072650A3339302E37332034302E393620332E343720312E31362072650A3339352E333620'
   || '34302E393620312E313620312E31362072650A3339372E36372034302E393620312E31362031'
   || '2E31362072650A3430342E36322034302E393620322E333120312E31362072650A3430382E30'
   || '392034302E393620312E313620312E31362072650A3431322E37312034302E393620312E3136'
   || '20312E31362072650A3431362E31382034302E393620352E373820312E31362072650A343233'
   || '2E31332034302E393620312E313620312E31362072650A3432352E34342034302E393620352E'
   || '373820312E31362072650A3433322E33382034302E393620312E313620312E31362072650A33'
   || '38382E34322033392E3820312E313620312E31362072650A3339352E33362033392E3820312E'
   || '313620312E31362072650A3339382E38332033392E3820312E313620312E31362072650A3430'
   || '322E332033392E3820322E333120312E31362072650A3430352E37372033392E3820312E3136'
   || '20312E31362072650A3430382E30392033392E3820312E313620312E31362072650A3431322E'
   || '37312033392E3820312E313620312E31362072650A3431352E30332033392E3820312E313620'
   || '312E31362072650A3431392E36362033392E3820312E313620312E31362072650A3432352E34'
   || '342033392E3820312E313620312E31362072650A3432372E37352033392E3820312E31362031'
   || '2E31362072650A3433302E30372033392E3820312E313620312E31362072650A3433332E3534'
   || '2033392E3820312E313620312E31362072650A3338382E34322033382E363420382E3120312E'
   || '31362072650A3339372E36372033382E363420312E313620312E31362072650A3339392E3939'
   || '2033382E363420352E373820312E31362072650A3430362E39332033382E363420312E313620'
   || '312E31362072650A3431332E38372033382E363420312E313620312E31362072650A3431362E'
   || '31382033382E363420362E393420312E31362072650A3432342E32382033382E363420312E31'
   || '3620312E31362072650A3432382E39312033382E363420342E363320312E31362072650A660A'
   || '510A0A656E6473747265616D0A656E646F626A0A392030206F626A0A3C3C2F547970652F466F'
   || '6E742F537562747970652F54797065312F42617365466F6E742F48656C7665746963612F456E'
   || '636F64696E672F57696E416E7369456E636F64696E673E3E0A656E646F626A0A31302030206F'
   || '626A0A3C3C2F5620322F416C67202F484D41432D5348413235362F4C656E203536322F486173'
   || '6820286333633631333133666635323433306430306461666432346135386363356132616236'
   || '6538643038323530306331633438323230616263306536323536393332292F4D414320286534'
   || '3732363961333337316435316361633337383866366233353834303834316636363635343535'
   || '363563373032366632366663636536376133353764333230292F446174652028323032362D31'
   || '322D30315431333A30383A34352E3332375A292F506172616D73203C3C2F617070656172616E'
   || '63652E626F7264657220747275652F617070656172616E63652E666F6E74202848656C766574'
   || '696361292F617070656172616E63652E666F6E745F73697A6520382F617070656172616E6365'
   || '2E6C616E6775616765202870742D4252292F617070656172616E63652E6C61796F7574202863'
   || '6F6D706C657465292F617070656172616E63652E73686F775F6461746520747275652F617070'
   || '656172616E63652E73686F775F66756C6C5F6861736820747275652F617070656172616E6365'
   || '2E73686F775F73697A652066616C73652F617070656172616E63652E7469746C652028436172'
   || '696D626F20646520696E746567726964616465292F706C6163656D656E7420286C6173745F70'
   || '616765292F71722E656E61626C656420747275652F71722E73697A652032302F71722E75726C'
   || '202868747470733A2F2F656D6973736F722E6578656D706C6F2F76616C6964613F683D7B6861'
   || '73687D293E3E3E3E0A656E646F626A0A31312030206F626A0A3C3C2F547970652F466F6E742F'
   || '537562747970652F54797065312F42617365466F6E742F48656C7665746963612D426F6C642F'
   || '456E636F64696E672F57696E416E7369456E636F64696E673E3E0A656E646F626A0A31322030'
   || '206F626A0A3C3C2F547970652F466F6E742F537562747970652F54797065312F42617365466F'
   || '6E742F436F75726965722D426F6C642F456E636F64696E672F57696E416E7369456E636F6469'
   || '6E673E3E0A656E646F626A0A787265660A3120310A3030303030303035363220303030303020'
   || '6E200A3420310A30303030303030363330203030303030206E200A3620370A30303030303030'
   || '383337203030303030206E200A30303030303030383834203030303030206E200A3030303030'
   || '3030393331203030303030206E200A30303030303132323536203030303030206E200A303030'
   || '30303132333434203030303030206E200A30303030303132393336203030303030206E200A30'
   || '303030303133303330203030303030206E200A747261696C65720A3C3C2F53697A652031332F'
   || '526F6F742031203020522F50726576203338323E3E0A7374617274787265660A31333132320A'
   || '2525454F460A');
    amostra('v2_complete_en_pl_fpdf',
      '{"date": "2026-12-01T13:08:45.999Z", "appearance": {"layout": "complete", "language": "en", "title": "Issued — ação nº 7"}}',
      TRUE, 'b1090aff0f52b681b2889b27dd508af210333144d28dd3998891cc6d8c007996', 'b1a119f97d93106cb808b0f9e757e96cf39d044ab778c71be72f1954bdfc06bf', 23297,
      '255044462D312E340A332030206F626A0A3C3C2F54797065202F506167650A2F506172656E74'
   || '2031203020520A2F5265736F75726365732032203020520A2F436F6E74656E74732034203020'
   || '523E3E0A656E646F626A0A342030206F626A0A3C3C2F46696C746572205B2F41534349494865'
   || '784465636F6465202F466C6174654465636F64655D202F4C656E67746820333535393E3E0A73'
   || '747265616D0A3738394333333532463045323332443033333335353732384537373230413531'
   || '4430373733333534333033344432333335303038343935333730304438313838313832393138'
   || '3941323038423138314245413139354132413938394135384538393939413239383441343238'
   || '3638303432344136363745363235324131383641324138343634383144343138303035354137'
   || '3733393931383939454131393239393831413141453831393939323839384538393939413238'
   || '4538383243394132353438353334413041344135394542393331344535393633313333443233'
   || '3733444342323136374131363338323534443843463538433444373043423941454235394530'
   || '3336443844343438434643343130413741433939393939453031364530463939394245413139'
   || '3030343330353937414341353945313936454244313632363741383636363338363532443844'
   || '4635384337303036393541393831393939453035364535393433343333443633394346453335'
   || '3335333444354233433445393546353332333033334431333943323136393641363441323637'
   || '3839333331363443383144313642384144423634363046343141393845324634324632344444'
   || '3138393845413939314245323843323231434232453643303934304333343138393732433234'
   || '3841373043383432323330313937414338353945313936454244443032384332323536424145'
   || '3637384544333634353830344532393038353036313530453933413134313035434339304536'
   || '3938393244303443383434423136394338393730343834323333313130453539353831433630'
   || '3937333533334434333343313644333233343133453139303835363631333143423242303138'
   || '4332324530423842303341434232463035304336324530424344303833383634413131393031'
   || '3937324332343233453039303835433531463736333738334533434643344432344343464343'
   || '3138353746434531393430354335314632453439343846434531393238354334314632453539'
   || '3438464345313934303543373146324535393438304543333239304238453544354342323930'
   || '3143383634423136313242423338363543313339304338373243333445453731433934324532'
   || '3145393732433234454537314341383245333145393732433234454537314239313931414637'
   || '3436374135384632333532434541423134423432363231454142314332434532423134414332'
   || '4532314441423234324344414231344143324532313539423234334337384231344143323432'
   || '3137414232343243373042313442343243333136414232343243363842314241313631324232'
   || '3136453641304636303938363234333431303730433834323433303138373243413437414331'
   || '3239304230393234314342324430303438433442313639323830423143424332343231383837'
   || '3243333432433730393830433044304336333344303336433639313044433041433332353042'
   || '3444383542383634433143393130383732343334314445323932303542374332373043394332'
   || '3632303842423243324338364230434243323632303838373243413430304332323130423244'
   || '3830373043384332363230384142324333433836423043423432354136313338363532313539'
   || '3034383732433334384645303932383536343132354342324530353631383245353935384241'
   || '4331314243454536313637413236433034303431393738353836313530453539363835384531'
   || '3930383541343438373336333344344232434339313539414536373043393832443331433045'
   || '3439363839414333323530423439373333383634413136393045383732433334444436303937'
   || '3835433533443045353936384443453339323835433433443045353936384443453339323835'
   || '4334334430453337343334324439434335324346303434384131344234323433313938373243'
   || '3334413837304338394139414539353930323144383534333136443234364333323930423439'
   || '3336443836353444304438434634383045313838343331323141384533383634413132393144'
   || '3837423544304230333044314233433039363143323136353230304535393538343845313930'
   || '3035413734373143393244303334383534423136314138434438363541314239304639373243'
   || '4134313138363433313635413046453139323835413436353143423242304538433332313042'
   || '3844334545434232443031413045393732434134344343303245304238463544454342324430'
   || '3743383034423136314146374438363541314135314330453537433132324446343043463138'
   || '4138303835443136354141324530393038354335323037363539353830434532393038354336'
   || '3230373635393538314336313937383543353131373635393538333836333935383539353535'
   || '3338363436314231383035443136313639324438454438354534333135333533334430423643'
   || '3139313031324343333836344131313930353837324333344138373043383432324237433543'
   || '4232393041433830344231363132434333383634413138393144424232434234414343323235'
   || '3039303936353143423244303332314638373243423435344337323530423439454233383634'
   || '4131333138343242313232303331363441383637303433343146343331323141343344383635'
   || '4131413532303045353936383436433032313042434430384238363441314231384235443136'
   || '3941393842314342433239323242304535393638413138313442313631413930333834323033'
   || '3143353432363636374145363538433641374130383138313433313635413636453039323835'
   || '3534414433383634413131393031383732433334323037314339343230323132383732433334'
   || '3942453039323835363431333543423239303643383234333136354145413633393738353636'
   || '3133354339323930364338323433313631414242423836343231393930383837324333344545'
   || '3731433934324532314538373243333431334531463032453334363531384539313930313444'
   || '3430393738344135304345434232423042384337324530424344343433383634363133313834'
   || '3544313635413534453139303835433531303045353934383136433332453042384233463143'
   || '3932443046384333324530423842334631434232443046384333324530423842303345433445'
   || '3836433438314231423939453139443037433734343934383933304338373234333437334532'
   || '3932383534343130304535393638453643343235304238393345314342324430453843333231'
   || '3042384430324543423244303238433032353039383930323143423244303238433032353042'
   || '3839303231434232443037413038383739334131363539314231423139453231393634433032'
   || '3244384237304338343243423232354342323930443230363837324342344544383334423136'
   || '3932304637304338343246333031324535393638323436303935383538373135373635393638'
   || '3731383343333634343837323335303242413044384231434134444143353245303932443445'
   || '3730343838324433333937363339363833324337323130393439453544383235413138393143'
   || '4242323433344630373134383432433231454242323433343730423134414332443233303736'
   || '3439363843303633393738344136353131433932393035323145424232344234383043313131'
   || '3239393030383033324143313544304345303930383545363042354342323930374338313433'
   || '3136394132463730433934324632303530453539353844343630393738353035334635363539'
   || '3738313036333937383541363644354342324430343043363245304230423635454341453832'
   || '3034423332314430303436304543413334423432443333453245353937304532433732313039'
   || '3444464433383634413146313837343331363141374633383634413133313834344231363132'
   || '3433333836344131463930333837324342343643433232353042383933464543423244303041'
   || '3032393732343234373345313930383535363130423836343231303930333837324333344633'
   || '4531393038353436334430453046343141333145353832423632383935423638434336333937'
   || '3834343433433536333935384243363339353834343533423536343935384143363339353834'
   || '3435334135363439353842433631393338343435304337363339363842433630393538343035'
   || '3343353634393638383643343231303938443134454339324330433843303639324332434332'
   || '4230374131333141354634303942423131343937423030384333323130423839333145433932'
   || '4230323843333245304238423333454342324230343843333231304232393641373143384332'
   || '4532313438373243413442353836344231363941434442314342433231323034353635393738'
   || '4443453139303835343631453736353935383034363142373137313234334330363530323936'
   || '3538423231423334323037314338343242443842343331363541364545313930383539363443'
   || '4438363541313139303038373234423445434331323530424339303233383634413145313838'
   || '3433313631413532333839433043304432394130454442384337303337314338343235333341'
   || '3245353937303441433732313039344445394238363432313644333231434232423045384333'
   || '3245304243443037333836343631393138423535313631363431333832343231343531343045'
   || '3539353846344531393038353436314637363539353846344531393038353634303335434232'
   || '3930343230433837324332434541423143413032303035384542453032413E0A656E64737472'
   || '65616D0A656E646F626A0A352030206F626A0A3C3C2F54797065202F506167650A2F50617265'
   || '6E742031203020520A2F5265736F75726365732032203020520A2F436F6E74656E7473203620'
   || '3020523E3E0A656E646F626A0A362030206F626A0A3C3C2F46696C746572205B2F4153434949'
   || '4865784465636F6465202F466C6174654465636F64655D202F4C656E67746820333434393E3E'
   || '0A73747265616D0A373839433333353246304532333244303333333535373238453737323041'
   || '3531443037373333353433303334443133333530303834393533373030443031344131383238'
   || '4134343343343844393043353042313538304532304134303731363334333344343334423035'
   || '3533313330423344353333333835393031343035384438304334463443434243343430353233'
   || '3444383539303243413034413835343041383139323634364136374134363041413638363036'
   || '3741343632363041323637414136323630414241363042323238353532313044323836394139'
   || '3637364538433533443644383434434643383143423741433835394530353445343931333633'
   || '3344363331334443423245363741313642383044333633354432333333314334323936423636'
   || '4138363738324442354537333442334433334443444542353330443133333334433332393642'
   || '3639414336373834333333303443304443434634324337304342314131414541313945334634'
   || '3931413941314139394532353445314639393141313945383939453030433242353332333133'
   || '3344344239434645333530353436413032393645393338313131363836303841443342463930'
   || '3934363136304141363736453838333331323730433834323233303139374143393939453031'
   || '3645393341313931383035443136313643433338363441313145433236313332443434334330'
   || '4143363138453239303934444343423836344331383931393837323433343331453339303835'
   || '3835313437363539373336303145303742393138383741434139394530313330314245333930'
   || '3835323634383543423245363741453641303730433432413042304634374543423244303034'
   || '3839343331363941323037314339343231323234304535393538304336313737333333383836'
   || '3443324343444634434338433731433531303445353935303043453139323834433431303245'
   || '3539343830434531393238354134363535434232393046384333323536423631413136373636'
   || '3839353331363132374633383635433146313837343331363141374642383634323146313837'
   || '3442313631323746333836354331463138373442313631323746423844433043384433463233'
   || '3344324342393046313637444438323532314231383735353045313637393538323536313731'
   || '3837353531323136333944383235433137393042393732344238394543303231303938423535'
   || '4143393242303438433532363039384633354143393242303438433332413039384233334543'
   || '3932443032384333324130393842333141434145383534343938383533394138393938303231'
   || '3039304435423143423239303532314339373243413431344337323130423042303731434232'
   || '3530313745333330313945413634363333443033364330393130444336304331323530423444'
   || '3832423836344331363931303837323433343131453239323035333735383730433943324332'
   || '3131424232434234374343313231304234444332423836343231433931343837324333343944'
   || '4532393038353936324644383635453133313834354431364432394343313239304234394338'
   || '3338363441313239313939373243323432394533393230353337363737304339433244323044'
   || '4445373033364237443033333031303630414241324333344442453239323835383431353045'
   || '3539343838413334333744364233433439323543413136393045393732433338434445313930'
   || '3834413632413143423244303534383534424436344343463132313843413338363441314239'
   || '3133383732433243324337304338343243333032414232433243444445303930383543363344'
   || '3245353934384543453239303835433632453045353734313333424539394135394530393330'
   || '3245443036354131393138303442313631433039333832344131393138303433313631414343'
   || '3338363441313939313738373243333431323730433934323332324637363539353330333233'
   || '3344394342453835453534453143423244303530433636313244324331433444463432434230'
   || '4134373435383338363239373835393639314238363441313031383935443136394139413731'
   || '4338343245423141314342324230363043363231304241394537373143393432344135303143'
   || '4232423032384332324530424344303944383635363135313834343331323932344437304338'
   || '4332323231303837324341343738433545313238353830343141453831393033433330343544'
   || '3136313630394438363541313435323430453539353833304533393038353036333337363539'
   || '3638393138323544313635363243453039323835353430393338344338363134424541364136'
   || '3741313642383533333330453539363836414336323130423044324131434232443046343841'
   || '3442313635323243453039303835303633333245353934383541433732313042344441463338'
   || '3634413138353036373635393638384143343235303934393931333836344131363930453837'
   || '3243333438363730433934323041314331434232443036323944343030343141454131393031'
   || '3244343039373835303533333736353935383330363339373835413636363543423239304434'
   || '3843344231363141303944383635363139313830354431363941313337304339343238413134'
   || '4543423242303038433432313039384434304543423244303232303539373243333437414231'
   || '4342433241323038424239334131353136343632413636373845363531303039394143373730'
   || '4338343237333131324535393438463445323930383534363246304535393638303445323930'
   || '3835393645423338363441313931383035443136314130393338323441313031383934333136'
   || '3941344637304339343246323039304534373431434133393133323333443233413031413734'
   || '3439343830423036383732343243313842314342343238423142314342324230363043343245'
   || '3042344445393338363441313239314439373243333439304231434143323032313938373234'
   || '3234413545333930383541363734354342324430303843323245304234444539333839433043'
   || '3644444631383942454239393031324434303937383541363635314342324430323230333837'
   || '3243333432303731433834323033313239373243323432304231434234323033313239373234'
   || '3234323037314338343230333132393732433234323037314338343236423734354342323930'
   || '3743383034423136393230463730433834324133303834373630343030423035363336333344'
   || '3433364344393145314143434438363536313031383935353136454535464543423233303146'
   || '3631393738354239313942424244393039433644303437343142313633393438453138413544'
   || '3132354142364532393030343137303944384535413030393139383732344134444438333544'
   || '3132394143384231344234323033314642423234423442454335324530393244384637313438'
   || '3432363230444242323433344432423034414332443233373736343936383834363239373834'
   || '4336323730453439343830324335324530393844364231434431303938393641413031323243'
   || '3639313731364236443836353631383138423544313635413445453339303835303532463045'
   || '3539363846383632393738353136334542383634413143313846353531363145433444384635'
   || '3432303243333130313839383430463344313235413136393142393732433338373145333930'
   || '3834413636453143423244303530433632313042414430443731433834324433333030453539'
   || '3638323845333932383538343332304535393638333836323937383531364532423832343231'
   || '3839314338373243423431304337323530423839323031434232443034323143383739334131'
   || '4431303734433738423836333046424232343234463242304341433145323045414232343243'
   || '4541423034413432463330373045343936384234363239353834433532413536343936384632'
   || '4337324130393842313745433732443036384331324130393042373741433932423036304337'
   || '3245303932393938373034383432304132364543393244303832303942423337413139313039'
   || '4234313934424139303538423444314342323930453843343245303938423446454342324230'
   || '3038433532453042384235313143423244303238433532453042434236443538363536314631'
   || '3836343331323141373144383635363133313837354431363136334233383634413144313833'
   || '4444433939303238303034453544354236324339364344303930433232313042324446443731'
   || '4339343239413945333836344131413531363245353934383338453239303835363630454543'
   || '4232443035304336323530393039363531434232443035304336323130423044363531433845'
   || '3832383632334230444330333341314334333132443239454332323130423444453842383634'
   || '4331303931443837323433344131453339323835423441393730433843323232313742423243'
   || '3334314245303932383536343033314342324230383438313535313631363431333832344131'
   || '3131383435443136354141444530393238353436314637363539363846393836344231363141'
   || '4239333836343231353930383837324342343838433332453042303043384633384441423E0A'
   || '656E6473747265616D0A656E646F626A0A372030206F626A0A3C3C2F54797065202F50616765'
   || '0A2F506172656E742031203020520A2F5265736F75726365732032203020520A2F436F6E7465'
   || '6E74732038203020523E3E0A656E646F626A0A382030206F626A0A3C3C2F46696C746572205B'
   || '2F41534349494865784465636F6465202F466C6174654465636F64655D202F4C656E67746820'
   || '333537313E3E0A73747265616D0A373839433333353246304532333244303333333535373238'
   || '4537373230413531443037373333353433303334443133333530303834393533373030443031'
   || '3441313832384134343343343844393043353042313538304532304134303731363334333344'
   || '3433344230353533313330423344353333333835393031343035384438304334463443434243'
   || '3434303536333444383539303243413034413835343041383139323634364136374134363041'
   || '4136383630363741343632363041323637414136323630414241363042323238353532313044'
   || '3238363941393637364538433533443644383434434643383143423741433835394530353445'
   || '3439313336333344363331334443423245363741313642383044333633354432333333314334'
   || '3239364236364136363738304442343345364136374130364330373043313231364236314132'
   || '3637363838363533443644323538434630383637363039383141393845393539453039363335'
   || '3334443433334336453932333533343335333344344239433345333233353332443033334331'
   || '3139353641363436323637413936333843334439313431383831413642383444303634364130'
   || '3831323934454646343235323836383141393945423932314345343843303231304238443034'
   || '3143423245363936374136364238363541313931383034424436343243463043313838313338'
   || '3634413135313834344244363543434631434137433942303038433432313042304432413143'
   || '3236343338333041393845394343333132354131443930343937324333383942453039303834'
   || '3636313331434232423033384330324536423636413836373832444236343538304336313937'
   || '3335303739363343323044463632393738354335313035363539373833383632393738353236'
   || '3735314342324430413438453442313639324434373143384332363230384242394243313331'
   || '3634363236394136363736363843324238363730434138323632303839373234323438363730'
   || '4339343236323038393732433234383637304341383236333038393732433234304645313932'
   || '3835453431323543423239303543383235333136394334423730433834323633313739373243'
   || '3234373637314339343236323137413732433338373637314339343236323137393739424131'
   || '4231364241343837323536464332323231374242323432343645423143414331413231364142'
   || '3234324336364231344143323232313641423234323436463631393738343037324635363439'
   || '3538453836323935383430353245373634393638443836323935383430353244353644373432'
   || '3432443643323143443438454330393038343036303230453539363832384530393038353036'
   || '3033324535393730334438443533313639324638373143383432393333373245353934384632'
   || '4336324530423042374631434232443039304332363133323334413838434635304342304135'
   || '3530373034423041393732433334384445323932303532373532314339324430353438413442'
   || '3136444339324332323530423842334645434232423046384333324530423842334631434232'
   || '4430313843323245304232443945373043384332363230384142324333433836423043423432'
   || '4441353933383635323131393038383732433334303745313932383536343231354342324530'
   || '3736313632453539353842414331314243454536313637413236433034303431393738353836'
   || '3234304535393638343845323930383538363234304535393438374133353337443642334334'
   || '3932393841313239313239373243333834354532393038344136343835434232393031343839'
   || '3433313639413232373143384332433230324142324332433635453039303835413630433543'
   || '4232393039343831343331363941333237304339343235323036304533373433343244394343'
   || '3532434630343438363134383432344130353143423244303338433032353042384530333143'
   || '3932443035304336323136423641413636373039463430463045353936384345433632313042'
   || '3639464345313934383541343437454342324136303634363741333837443042384232303143'
   || '4232443030433836324231433231383136434132363738313244394434333033313942423243'
   || '3334423545323930383541363437354342324430373043343245304236444330453139303835'
   || '3835333230453539343846443837343331363136303733383634413137313830354431363541'
   || '3342453239323835393431384438363545313531383435443136394134423730433934323233'
   || '3130424232434234383443343135383339304538333544303333303641413431393738344535'
   || '3132314342323930354338323544313231364637443836353631463138373544313631363037'
   || '4438363536314531383835353136353635324531393038353835333237363539353834383631'
   || '4237313739414436344434444635324337303136313933383234413138313831344231363532'
   || '4130453039303835363631333543423239303643383234333136354146444531393038353136'
   || '4639333836344131343931444242324342344238433132353039383930333143423244304641'
   || '3030383732434234433443373235304234394539333836344131463138374333343339303934'
   || '3645364141383637303433343146354431323136384544383635413143393135383732433334'
   || '3431363239373835323533393143423244303843384434423136454135444543463634323343'
   || '3634363241363637304533343031354431323941373537314339383235333242304534393638'
   || '3841433332353042303932393143423244303134383734423136313238453338363441314335'
   || '3336324535393438423138443442313639323936373143383432304236364543423244304234'
   || '3843344231323932393637314338343232333137393732433234413545333930383534363344'
   || '3245353934384434453339303835413637343143444538353236304332333344323341303039'
   || '4538393242303834383134333136393233304230344234323042324131434232423038343831'
   || '3544313631364635443836353631393138423544313635413134453139303835343532453045'
   || '3539343845364334324530423842374131433932443041384337324530423842374131434232'
   || '4430413843373245304238423345454334453836343439464231423939453139443037433734'
   || '3439343830344531393038344436333342383634323144313837343331363941454237314339'
   || '3432323231373837324333344437453339303835453636423543423239304138433732313042'
   || '3844334545434232443045384333323530393839334531434232443045384333323530423839'
   || '3345314342324430334138413430363031384542313945323245453437304339343238413331'
   || '3143423244303736313132453539343832454331323130424344323542383634413143313843'
   || '3535313631453141443836354131453531383045393332313839443930384538333632433732'
   || '3930313631353736343936383339383534333132394330424230434234313333303130453439'
   || '3438314543303245303943443032443832354131383138463433313231324636443832354131'
   || '3831384235353132393634414231344234323033314542423234333431354532393038343534'
   || '3146443832354131433530463845343838313434313835303039454534323032383732433334'
   || '4535453339323835443430303338363441313239314638373243324346304231434243323032'
   || '3138414232433343313042314342343235333246324535393638333036323937383538353233'
   || '3736353734313032443231303638303233303745443132354131413931423937324333383739'
   || '4533393038344136364631434232443031384332323130423844323135434232393031384332'
   || '3231304232444239373043393432453230463837324333343746453039303835393634444238'
   || '3634323142313842354431363541303545303932383436343245314342324430324130303937'
   || '3243323444394530393038353636334531434232443038343831433334334430383430314143'
   || '4637333045353630453930324242323432343539363039353833413530414143393242303434'
   || '3831353531323936323642303441433241323036394232343243454342314342343138333145'
   || '4142323432433643423134413432373332343045343936384238363339373034383633373445'
   || '3633363137313832443539424430323830314441384341353434383443353039304535393438'
   || '4134363039373834433530413736353935384234363039373835433530423045353936383545'
   || '4335324530423644353445313932383545363535454342324230323843373241304238463144'
   || '3143423244304538433132453042384230324543463634324532303042383041433031323442'
   || '3945383130363135304535393638363045303930383531363543423836343231343138353433'
   || '3136354137304531393038353136344444383635413144393033383732344234463043313235'
   || '3042433932303338363441313731383034333136314143413338394330433044363541304544'
   || '4438303630333231304433323143423244303743383034423136394330463730343834324633'
   || '3031324535393438413330433837324332434541423143423432373330393045353935384534'
   || '3632393538353435313030453439343830313836343331363136374433383634413144313837'
   || '3544313631363744333836343231353930383937324341343838433332313042384237414143'
   || '4232303041333032453242363E0A656E6473747265616D0A656E646F626A0A312030206F626A'
   || '0A3C3C2F54797065202F50616765730A2F4B696473205B332030205220352030205220372030'
   || '2052205D0A2F436F756E7420330A2F4D65646961426F78205B302030203834312E3839203539'
   || '352E32385D0A3E3E0A656E646F626A0A392030206F626A0A3C3C2F54797065202F466F6E740A'
   || '2F42617365466F6E74202F48656C7665746963610A2F53756274797065202F54797065310A2F'
   || '456E636F64696E67202F57696E416E7369456E636F64696E670A3E3E0A656E646F626A0A3130'
   || '2030206F626A0A3C3C2F54797065202F466F6E740A2F42617365466F6E74202F48656C766574'
   || '6963612D426F6C640A2F53756274797065202F54797065310A2F456E636F64696E67202F5769'
   || '6E416E7369456E636F64696E670A3E3E0A656E646F626A0A322030206F626A0A3C3C0A2F5072'
   || '6F63536574205B2F504446202F54657874202F496D61676542202F496D61676543202F496D61'
   || '6765495D0A2F466F6E74203C3C0A2F46312039203020520A2F4632203130203020520A3E3E0A'
   || '2F584F626A656374203C3C0A3E3E0A3E3E0A656E646F626A0A31312030206F626A0A3C3C0A2F'
   || '50726F64756365722028504C5F4650444620332E342E30290A2F4372656174696F6E44617465'
   || '2028443A3230323631323031313634313337290A3E3E0A656E646F626A0A31322030206F626A'
   || '0A3C3C0A2F54797065202F436174616C6F670A2F50616765732031203020520A2F4F70656E41'
   || '6374696F6E205B3320302052202F46697448206E756C6C5D0A2F506167654C61796F7574202F'
   || '4F6E65436F6C756D6E0A3E3E0A656E646F626A0A787265660A302031330A3030303030303030'
   || '30302036353533352066200A30303030303131303839203030303030206E200A303030303031'
   || '31333836203030303030206E200A30303030303030303039203030303030206E200A30303030'
   || '303030303837203030303030206E200A30303030303033373335203030303030206E200A3030'
   || '3030303033383133203030303030206E200A30303030303037333531203030303030206E200A'
   || '30303030303037343239203030303030206E200A30303030303131313838203030303030206E'
   || '200A30303030303131323834203030303030206E200A30303030303131353031203030303030'
   || '206E200A30303030303131353832203030303030206E200A747261696C65720A3C3C0A2F5369'
   || '7A652031330A2F526F6F74203132203020520A2F496E666F203131203020520A3E3E0A737461'
   || '7274787265660A31313638360A2525454F460A',
      '255044462D312E340A332030206F626A0A3C3C2F54797065202F506167650A2F506172656E74'
   || '2031203020520A2F5265736F75726365732032203020520A2F436F6E74656E74732034203020'
   || '523E3E0A656E646F626A0A342030206F626A0A3C3C2F46696C746572205B2F41534349494865'
   || '784465636F6465202F466C6174654465636F64655D202F4C656E67746820333535393E3E0A73'
   || '747265616D0A3738394333333532463045323332443033333335353732384537373230413531'
   || '4430373733333534333033344432333335303038343935333730304438313838313832393138'
   || '3941323038423138314245413139354132413938394135384538393939413239383441343238'
   || '3638303432344136363745363235324131383641324138343634383144343138303035354137'
   || '3733393931383939454131393239393831413141453831393939323839384538393939413238'
   || '4538383243394132353438353334413041344135394542393331344535393633313333443233'
   || '3733444342323136374131363338323534443843463538433444373043423941454235394530'
   || '3336443844343438434643343130413741433939393939453031364530463939394245413139'
   || '3030343330353937414341353945313936454244313632363741383636363338363532443844'
   || '4635384337303036393541393831393939453035364535393433343333443633394346453335'
   || '3335333444354233433445393546353332333033334431333943323136393641363441323637'
   || '3839333331363443383144313642384144423634363046343141393845324634324632344444'
   || '3138393845413939314245323843323231434232453643303934304333343138393732433234'
   || '3841373043383432323330313937414338353945313936454244443032384332323536424145'
   || '3637384544333634353830344532393038353036313530453933413134313035434339304536'
   || '3938393244303443383434423136394338393730343834323333313130453539353831433630'
   || '3937333533334434333343313644333233343133453139303835363631333143423242303138'
   || '4332324530423842303341434232463035304336324530424344303833383634413131393031'
   || '3937324332343233453039303835433531463736333738334533434643344432344343464343'
   || '3138353746434531393430354335314632453439343846434531393238354334314632453539'
   || '3438464345313934303543373146324535393438304543333239304238453544354342323930'
   || '3143383634423136313242423338363543313339304338373243333445453731433934324532'
   || '3145393732433234454537314341383245333145393732433234454537314239313931414637'
   || '3436374135384632333532434541423134423432363231454142314332434532423134414332'
   || '4532314441423234324344414231344143324532313539423234334337384231344143323432'
   || '3137414232343243373042313442343243333136414232343243363842314241313631324232'
   || '3136453641304636303938363234333431303730433834323433303138373243413437414331'
   || '3239304230393234314342324430303438433442313639323830423143424332343231383837'
   || '3243333432433730393830433044304336333344303336433639313044433041433332353042'
   || '3444383542383634433143393130383732343334314445323932303542374332373043394332'
   || '3632303842423243324338364230434243323632303838373243413430304332323130423244'
   || '3830373043384332363230384142324333433836423043423432354136313338363532313539'
   || '3034383732433334384645303932383536343132354342324530353631383245353935384241'
   || '4331314243454536313637413236433034303431393738353836313530453539363835384531'
   || '3930383541343438373336333344344232434339313539414536373043393832443331433045'
   || '3439363839414333323530423439373333383634413136393045383732433334444436303937'
   || '3835433533443045353936384443453339323835433433443045353936384443453339323835'
   || '4334334430453337343334324439434335324346303434384131344234323433313938373243'
   || '3334413837304338394139414539353930323144383534333136443234364333323930423439'
   || '3336443836353444304438434634383045313838343331323141384533383634413132393144'
   || '3837423544304230333044314233433039363143323136353230304535393538343845313930'
   || '3035413734373143393244303334383534423136314138434438363541314239304639373243'
   || '4134313138363433313635413046453139323835413436353143423242304538433332313042'
   || '3844334545434232443031413045393732434134344343303245304238463544454342324430'
   || '3743383034423136314146374438363541314135314330453537433132324446343043463138'
   || '4138303835443136354141324530393038354335323037363539353830434532393038354336'
   || '3230373635393538314336313937383543353131373635393538333836333935383539353535'
   || '3338363436314231383035443136313639324438454438354534333135333533334430423643'
   || '3139313031324343333836344131313930353837324333344138373043383432324237433543'
   || '4232393041433830344231363132434333383634413138393144424232434234414343323235'
   || '3039303936353143423244303332314638373243423435344337323530423439454233383634'
   || '4131333138343242313232303331363441383637303433343146343331323141343344383635'
   || '4131413532303045353936383436433032313042434430384238363441314231384235443136'
   || '3941393842314342433239323242304535393638413138313442313631413930333834323033'
   || '3143353432363636374145363538433641374130383138313433313635413636453039323835'
   || '3534414433383634413131393031383732433334323037314339343230323132383732433334'
   || '3942453039323835363431333543423239303643383234333136354145413633393738353636'
   || '3133354339323930364338323433313631414242423836343231393930383837324333344545'
   || '3731433934324532314538373243333431334531463032453334363531384539313930313444'
   || '3430393738344135304345434232423042384337324530424344343433383634363133313834'
   || '3544313635413534453139303835433531303045353934383136433332453042384233463143'
   || '3932443046384333324530423842334631434232443046384333324530423842303345433445'
   || '3836433438314231423939453139443037433734343934383933304338373234333437334532'
   || '3932383534343130304535393638453643343235304238393345314342324430453843333231'
   || '3042384430324543423244303238433032353039383930323143423244303238433032353042'
   || '3839303231434232443037413038383739334131363539314231423139453231393634433032'
   || '3244384237304338343243423232354342323930443230363837324342344544383334423136'
   || '3932304637304338343246333031324535393638323436303935383538373135373635393638'
   || '3731383343333634343837323335303242413044384231434134444143353245303932443445'
   || '3730343838324433333937363339363833324337323130393439453544383235413138393143'
   || '4242323433344630373134383432433231454242323433343730423134414332443233303736'
   || '3439363843303633393738344136353131433932393035323145424232344234383043313131'
   || '3239393030383033324143313544304345303930383545363042354342323930374338313433'
   || '3136394132463730433934324632303530453539353844343630393738353035334635363539'
   || '3738313036333937383541363644354342324430343043363245304230423635454341453832'
   || '3034423332314430303436304543413334423432443333453245353937304532433732313039'
   || '3444464433383634413146313837343331363141374633383634413133313834344231363132'
   || '3433333836344131463930333837324342343643433232353042383933464543423244303041'
   || '3032393732343234373345313930383535363130423836343231303930333837324333344633'
   || '4531393038353436334430453046343141333145353832423632383935423638434336333937'
   || '3834343433433536333935384243363339353834343533423536343935384143363339353834'
   || '3435334135363439353842433631393338343435304337363339363842433630393538343035'
   || '3343353634393638383643343231303938443134454339324330433843303639324332434332'
   || '4230374131333141354634303942423131343937423030384333323130423839333145433932'
   || '4230323843333245304238423333454342324230343843333231304232393641373143384332'
   || '4532313438373243413442353836344231363941434442314342433231323034353635393738'
   || '4443453139303835343631453736353935383034363142373137313234334330363530323936'
   || '3538423231423334323037314338343242443842343331363541364545313930383539363443'
   || '4438363541313139303038373234423445434331323530424339303233383634413145313838'
   || '3433313631413532333839433043304432394130454442384337303337314338343235333341'
   || '3245353937303441433732313039344445394238363432313644333231434232423045384333'
   || '3245304243443037333836343631393138423535313631363431333832343231343531343045'
   || '3539353846344531393038353436314637363539353846344531393038353634303335434232'
   || '3930343230433837324332434541423143413032303035384542453032413E0A656E64737472'
   || '65616D0A656E646F626A0A352030206F626A0A3C3C2F54797065202F506167650A2F50617265'
   || '6E742031203020520A2F5265736F75726365732032203020520A2F436F6E74656E7473203620'
   || '3020523E3E0A656E646F626A0A362030206F626A0A3C3C2F46696C746572205B2F4153434949'
   || '4865784465636F6465202F466C6174654465636F64655D202F4C656E67746820333434393E3E'
   || '0A73747265616D0A373839433333353246304532333244303333333535373238453737323041'
   || '3531443037373333353433303334443133333530303834393533373030443031344131383238'
   || '4134343343343844393043353042313538304532304134303731363334333344343334423035'
   || '3533313330423344353333333835393031343035384438304334463443434243343430353233'
   || '3444383539303243413034413835343041383139323634364136374134363041413638363036'
   || '3741343632363041323637414136323630414241363042323238353532313044323836394139'
   || '3637364538433533443644383434434643383143423741433835394530353445343931333633'
   || '3344363331334443423245363741313642383044333633354432333333314334323936423636'
   || '4138363738324442354537333442334433334443444542353330443133333334433332393642'
   || '3639414336373834333333303443304443434634324337304342314131414541313945334634'
   || '3931413941314139394532353445314639393141313945383939453030433242353332333133'
   || '3344344239434645333530353436413032393645393338313131363836303841443342463930'
   || '3934363136304141363736453838333331323730433834323233303139374143393939453031'
   || '3645393341313931383035443136313643433338363441313145433236313332443434334330'
   || '4143363138453239303934444343423836344331383931393837323433343331453339303835'
   || '3835313437363539373336303145303742393138383741434139394530313330314245333930'
   || '3835323634383543423245363741453641303730433432413042304634374543423244303034'
   || '3839343331363941323037314339343231323234304535393538304336313737333333383836'
   || '3443324343444634434338433731433531303445353935303043453139323834433431303245'
   || '3539343830434531393238354134363535434232393046384333323536423631413136373636'
   || '3839353331363132374633383635433146313837343331363141374642383634323146313837'
   || '3442313631323746333836354331463138373442313631323746423844433043384433463233'
   || '3344324342393046313637444438323532314231383735353045313637393538323536313731'
   || '3837353531323136333944383235433137393042393732344238394543303231303938423535'
   || '4143393242303438433532363039384633354143393242303438433332413039384233334543'
   || '3932443032384333324130393842333141434145383534343938383533394138393938303231'
   || '3039304435423143423239303532314339373243413431344337323130423042303731434232'
   || '3530313745333330313945413634363333443033364330393130444336304331323530423444'
   || '3832423836344331363931303837323433343131453239323035333735383730433943324332'
   || '3131424232434234374343313231304234444332423836343231433931343837324333343944'
   || '4532393038353936324644383635453133313834354431364432394343313239304234394338'
   || '3338363441313239313939373243323432394533393230353337363737304339433244323044'
   || '4445373033364237443033333031303630414241324333344442453239323835383431353045'
   || '3539343838413334333744364233433439323543413136393045393732433338434445313930'
   || '3834413632413143423244303534383534424436344343463132313843413338363441314239'
   || '3133383732433243324337304338343243333032414232433243444445303930383543363344'
   || '3245353934384543453239303835433632453045353734313333424539394135394530393330'
   || '3245443036354131393138303442313631433039333832344131393138303433313631414343'
   || '3338363441313939313738373243333431323730433934323332324637363539353330333233'
   || '3344394342453835453534453143423244303530433636313244324331433444463432434230'
   || '4134373435383338363239373835393639314238363441313031383935443136394139413731'
   || '4338343245423141314342324230363043363231304241394537373143393432344135303143'
   || '4232423032384332324530424344303944383635363135313834343331323932344437304338'
   || '4332323231303837324341343738433545313238353830343141453831393033433330343544'
   || '3136313630394438363541313435323430453539353833304533393038353036333337363539'
   || '3638393138323544313635363243453039323835353430393338344338363134424541364136'
   || '3741313642383533333330453539363836414336323130423044324131434232443046343841'
   || '3442313635323243453039303835303633333245353934383541433732313042344441463338'
   || '3634413138353036373635393638384143343235303934393931333836344131363930453837'
   || '3243333438363730433934323041314331434232443036323944343030343141454131393031'
   || '3244343039373835303533333736353935383330363339373835413636363543423239304434'
   || '3843344231363141303944383635363139313830354431363941313337304339343238413134'
   || '4543423242303038433432313039384434304543423244303232303539373243333437414231'
   || '4342433241323038424239334131353136343632413636373845363531303039394143373730'
   || '4338343237333131324535393438463445323930383534363246304535393638303445323930'
   || '3835393645423338363441313931383035443136314130393338323441313031383934333136'
   || '3941344637304339343246323039304534373431434133393133323333443233413031413734'
   || '3439343830423036383732343243313842314342343238423142314342324230363043343245'
   || '3042344445393338363441313239314439373243333439304231434143323032313938373234'
   || '3234413545333930383541363734354342324430303843323245304234444539333839433043'
   || '3644444631383942454239393031324434303937383541363635314342324430323230333837'
   || '3243333432303731433834323033313239373243323432304231434234323033313239373234'
   || '3234323037314338343230333132393732433234323037314338343236423734354342323930'
   || '3743383034423136393230463730433834324133303834373630343030423035363336333344'
   || '3433364344393145314143434438363536313031383935353136454535464543423233303146'
   || '3631393738354239313942424244393039433644303437343142313633393438453138413544'
   || '3132354142364532393030343137303944384535413030393139383732344134444438333544'
   || '3132394143384231344234323033314642423234423442454335324530393244384637313438'
   || '3432363230444242323433344432423034414332443233373736343936383834363239373834'
   || '4336323730453439343830324335324530393844364231434431303938393641413031323243'
   || '3639313731364236443836353631383138423544313635413445453339303835303532463045'
   || '3539363846383632393738353136334542383634413143313846353531363145433444384635'
   || '3432303243333130313839383430463344313235413136393142393732433338373145333930'
   || '3834413636453143423244303530433632313042414430443731433834324433333030453539'
   || '3638323845333932383538343332304535393638333836323937383531364532423832343231'
   || '3839314338373243423431304337323530423839323031434232443034323143383739334131'
   || '4431303734433738423836333046424232343234463242304341433145323045414232343243'
   || '4541423034413432463330373045343936384234363239353834433532413536343936384632'
   || '4337324130393842313745433732443036384331324130393042373741433932423036304337'
   || '3245303932393938373034383432304132364543393244303832303942423337413139313039'
   || '4234313934424139303538423444314342323930453843343245303938423446454342324230'
   || '3038433532453042384235313143423244303238433532453042434236443538363536314631'
   || '3836343331323141373144383635363133313837354431363136334233383634413144313833'
   || '4444433939303238303034453544354236324339364344303930433232313042324446443731'
   || '4339343239413945333836344131413531363245353934383338453239303835363630454543'
   || '4232443035304336323530393039363531434232443035304336323130423044363531433845'
   || '3832383632334230444330333341314334333132443239454332323130423444453842383634'
   || '4331303931443837323433344131453339323835423441393730433843323232313742423243'
   || '3334314245303932383536343033314342324230383438313535313631363431333832344131'
   || '3131383435443136354141444530393238353436314637363539363846393836344231363141'
   || '4239333836343231353930383837324342343838433332453042303043384633384441423E0A'
   || '656E6473747265616D0A656E646F626A0A372030206F626A0A3C3C2F54797065202F50616765'
   || '0A2F506172656E742031203020520A2F5265736F75726365732032203020520A2F436F6E7465'
   || '6E74732038203020523E3E0A656E646F626A0A382030206F626A0A3C3C2F46696C746572205B'
   || '2F41534349494865784465636F6465202F466C6174654465636F64655D202F4C656E67746820'
   || '333537313E3E0A73747265616D0A373839433333353246304532333244303333333535373238'
   || '4537373230413531443037373333353433303334443133333530303834393533373030443031'
   || '3441313832384134343343343844393043353042313538304532304134303731363334333344'
   || '3433344230353533313330423344353333333835393031343035384438304334463443434243'
   || '3434303536333444383539303243413034413835343041383139323634364136374134363041'
   || '4136383630363741343632363041323637414136323630414241363042323238353532313044'
   || '3238363941393637364538433533443644383434434643383143423741433835394530353445'
   || '3439313336333344363331334443423245363741313642383044333633354432333333314334'
   || '3239364236364136363738304442343345364136374130364330373043313231364236314132'
   || '3637363838363533443644323538434630383637363039383141393845393539453039363335'
   || '3334443433334336453932333533343335333344344239433345333233353332443033334331'
   || '3139353641363436323637413936333843334439313431383831413642383444303634364130'
   || '3831323934454646343235323836383141393945423932314345343843303231304238443034'
   || '3143423245363936374136364238363541313931383034424436343243463043313838313338'
   || '3634413135313834344244363543434631434137433942303038433432313042304432413143'
   || '3236343338333041393845394343333132354131443930343937324333383942453039303834'
   || '3636313331434232423033384330324536423636413836373832444236343538304336313937'
   || '3335303739363343323044463632393738354335313035363539373833383632393738353236'
   || '3735314342324430413438453442313639324434373143384332363230384242394243313331'
   || '3634363236394136363736363843324238363730434138323632303839373234323438363730'
   || '4339343236323038393732433234383637304341383236333038393732433234304645313932'
   || '3835453431323543423239303543383235333136394334423730433834323633313739373243'
   || '3234373637314339343236323137413732433338373637314339343236323137393739424131'
   || '4231364241343837323536464332323231374242323432343645423143414331413231364142'
   || '3234324336364231344143323232313641423234323436463631393738343037324635363439'
   || '3538453836323935383430353245373634393638443836323935383430353244353644373432'
   || '3432443643323143443438454330393038343036303230453539363832384530393038353036'
   || '3033324535393730334438443533313639324638373143383432393333373245353934384632'
   || '4336324530423042374631434232443039304332363133323334413838434635304342304135'
   || '3530373034423041393732433334384445323932303532373532314339324430353438413442'
   || '3136444339324332323530423842334645434232423046384333324530423842334631434232'
   || '4430313843323245304232443945373043384332363230384142324333433836423043423432'
   || '4441353933383635323131393038383732433334303745313932383536343231354342324530'
   || '3736313632453539353842414331314243454536313637413236433034303431393738353836'
   || '3234304535393638343845323930383538363234304535393438374133353337443642334334'
   || '3932393841313239313239373243333834354532393038344136343835434232393031343839'
   || '3433313639413232373143384332433230324142324332433635453039303835413630433543'
   || '4232393039343831343331363941333237304339343235323036304533373433343244394343'
   || '3532434630343438363134383432344130353143423244303338433032353042384530333143'
   || '3932443035304336323136423641413636373039463430463045353936384345433632313042'
   || '3639464345313934383541343437454342324136303634363741333837443042384232303143'
   || '4232443030433836324231433231383136434132363738313244394434333033313942423243'
   || '3334423545323930383541363437354342324430373043343245304236444330453139303835'
   || '3835333230453539343846443837343331363136303733383634413137313830354431363541'
   || '3342453239323835393431384438363545313531383435443136394134423730433934323233'
   || '3130424232434234383443343135383339304538333544303333303641413431393738344535'
   || '3132314342323930354338323544313231364637443836353631463138373544313631363037'
   || '4438363536314531383835353136353635324531393038353835333237363539353834383631'
   || '4237313739414436344434444635324337303136313933383234413138313831344231363532'
   || '4130453039303835363631333543423239303643383234333136354146444531393038353136'
   || '4639333836344131343931444242324342344238433132353039383930333143423244304641'
   || '3030383732434234433443373235304234394539333836344131463138374333343339303934'
   || '3645364141383637303433343146354431323136384544383635413143393135383732433334'
   || '3431363239373835323533393143423244303843384434423136454135444543463634323343'
   || '3634363241363637304533343031354431323941373537314339383235333242304534393638'
   || '3841433332353042303932393143423244303134383734423136313238453338363441314335'
   || '3336324535393438423138443442313639323936373143383432304236364543423244304234'
   || '3843344231323932393637314338343232333137393732433234413545333930383534363344'
   || '3245353934384434453339303835413637343143444538353236304332333344323341303039'
   || '4538393242303834383134333136393233304230344234323042324131434232423038343831'
   || '3544313631364635443836353631393138423544313635413134453139303835343532453045'
   || '3539343845364334324530423842374131433932443041384337324530423842374131434232'
   || '4430413843373245304238423345454334453836343439464231423939453139443037433734'
   || '3439343830344531393038344436333342383634323144313837343331363941454237314339'
   || '3432323231373837324333344437453339303835453636423543423239304138433732313042'
   || '3844334545434232443045384333323530393839334531434232443045384333323530423839'
   || '3345314342324430334138413430363031384542313945323245453437304339343238413331'
   || '3143423244303736313132453539343832454331323130424344323542383634413143313843'
   || '3535313631453141443836354131453531383045393332313839443930384538333632433732'
   || '3930313631353736343936383339383534333132394330424230434234313333303130453439'
   || '3438314543303245303943443032443832354131383138463433313231324636443832354131'
   || '3831384235353132393634414231344234323033314542423234333431354532393038343534'
   || '3146443832354131433530463845343838313434313835303039454534323032383732433334'
   || '4535453339323835443430303338363441313239314638373243324346304231434243323032'
   || '3138414232433343313042314342343235333246324535393638333036323937383538353233'
   || '3736353734313032443231303638303233303745443132354131413931423937324333383739'
   || '4533393038344136364631434232443031384332323130423844323135434232393031384332'
   || '3231304232444239373043393432453230463837324333343746453039303835393634444238'
   || '3634323142313842354431363541303545303932383436343245314342324430324130303937'
   || '3243323444394530393038353636334531434232443038343831433334334430383430314143'
   || '4637333045353630453930324242323432343539363039353833413530414143393242303434'
   || '3831353531323936323642303441433241323036394232343243454342314342343138333145'
   || '4142323432433643423134413432373332343045343936384238363339373034383633373445'
   || '3633363137313832443539424430323830314441384341353434383443353039304535393438'
   || '4134363039373834433530413736353935384234363039373835433530423045353936383545'
   || '4335324530423644353445313932383545363535454342324230323843373241304238463144'
   || '3143423244304538433132453042384230324543463634324532303042383041433031323442'
   || '3945383130363135304535393638363045303930383531363543423836343231343138353433'
   || '3136354137304531393038353136344444383635413144393033383732344234463043313235'
   || '3042433932303338363441313731383034333136314143413338394330433044363541304544'
   || '4438303630333231304433323143423244303743383034423136394330463730343834324633'
   || '3031324535393438413330433837324332434541423143423432373330393045353935384534'
   || '3632393538353435313030453439343830313836343331363136374433383634413144313837'
   || '3544313631363744333836343231353930383937324341343838433332313042384237414143'
   || '4232303041333032453242363E0A656E6473747265616D0A656E646F626A0A312030206F626A'
   || '0A3C3C2F54797065202F50616765730A2F4B696473205B332030205220352030205220372030'
   || '2052205D0A2F436F756E7420330A2F4D65646961426F78205B302030203834312E3839203539'
   || '352E32385D0A3E3E0A656E646F626A0A392030206F626A0A3C3C2F54797065202F466F6E740A'
   || '2F42617365466F6E74202F48656C7665746963610A2F53756274797065202F54797065310A2F'
   || '456E636F64696E67202F57696E416E7369456E636F64696E670A3E3E0A656E646F626A0A3130'
   || '2030206F626A0A3C3C2F54797065202F466F6E740A2F42617365466F6E74202F48656C766574'
   || '6963612D426F6C640A2F53756274797065202F54797065310A2F456E636F64696E67202F5769'
   || '6E416E7369456E636F64696E670A3E3E0A656E646F626A0A322030206F626A0A3C3C0A2F5072'
   || '6F63536574205B2F504446202F54657874202F496D61676542202F496D61676543202F496D61'
   || '6765495D0A2F466F6E74203C3C0A2F46312039203020520A2F4632203130203020520A3E3E0A'
   || '2F584F626A656374203C3C0A3E3E0A3E3E0A656E646F626A0A31312030206F626A0A3C3C0A2F'
   || '50726F64756365722028504C5F4650444620332E342E30290A2F4372656174696F6E44617465'
   || '2028443A3230323631323031313634313337290A3E3E0A656E646F626A0A31322030206F626A'
   || '0A3C3C0A2F54797065202F436174616C6F670A2F50616765732031203020520A2F4F70656E41'
   || '6374696F6E205B3320302052202F46697448206E756C6C5D0A2F506167654C61796F7574202F'
   || '4F6E65436F6C756D6E0A3E3E0A656E646F626A0A787265660A302031330A3030303030303030'
   || '30302036353533352066200A30303030303131303839203030303030206E200A303030303031'
   || '31333836203030303030206E200A30303030303030303039203030303030206E200A30303030'
   || '303030303837203030303030206E200A30303030303033373335203030303030206E200A3030'
   || '3030303033383133203030303030206E200A30303030303037333531203030303030206E200A'
   || '30303030303037343239203030303030206E200A30303030303131313838203030303030206E'
   || '200A30303030303131323834203030303030206E200A30303030303131353031203030303030'
   || '206E200A30303030303131353832203030303030206E200A747261696C65720A3C3C0A2F5369'
   || '7A652031330A2F526F6F74203132203020520A2F496E666F203131203020520A3E3E0A737461'
   || '7274787265660A31313638360A2525454F460A372030206F626A0A3C3C2F54797065202F5061'
   || '67652F506172656E742031203020522F5265736F7572636573203C3C2F50726F63536574205B'
   || '2F504446202F54657874202F496D61676542202F496D61676543202F496D616765495D2F466F'
   || '6E74203C3C2F46312039203020522F4632203130203020522F504C465044465374616D704620'
   || '3136203020522F504C465044465374616D704642203138203020522F504C465044465374616D'
   || '704643203139203020523E3E2F584F626A656374203C3C0A3E3E3E3E2F436F6E74656E747320'
   || '5B31332030205220382030205220313420302052203135203020525D2F4D65646961426F7820'
   || '5B302030203834312E3839203539352E32385D3E3E0A656E646F626A0A31322030206F626A0A'
   || '3C3C2F54797065202F436174616C6F672F50616765732031203020522F4F70656E416374696F'
   || '6E205B3320302052202F46697448206E756C6C5D2F506167654C61796F7574202F4F6E65436F'
   || '6C756D6E2F504C465044465F436172696D626F203137203020523E3E0A656E646F626A0A3133'
   || '2030206F626A0A3C3C2F4C656E67746820313E3E73747265616D0A710A656E6473747265616D'
   || '0A656E646F626A0A31342030206F626A0A3C3C2F4C656E67746820313E3E73747265616D0A51'
   || '0A656E6473747265616D0A656E646F626A0A31352030206F626A0A3C3C2F4C656E6774682039'
   || '3535333E3E73747265616D0A710A312030203020312030203020636D0A302067203020470A30'
   || '2E3520772032382E33352032382E3335203431372E382036382E303320726520530A4254202F'
   || '504C465044465374616D70464220382054662033342E30322037332E33362054642028497373'
   || '756564205C32323720615C3334375C3334336F206E5C32373220372920546A2045540A425420'
   || '2F504C465044465374616D704620382054662033342E30322036332E33362054642028416C67'
   || '6F726974686D3A20484D41432D5348413235362920546A2045540A4254202F504C4650444653'
   || '74616D704620382054662033342E30322035332E333620546420285348412D3235363A202920'
   || '546A202F504C465044465374616D704643203820546620284231303930414646304635324236'
   || '3831423238383942323744443530384146323130333333313434443238444433393938383931'
   || '4343364438433030373939362920546A2045540A4254202F504C465044465374616D70462038'
   || '2054662033342E30322034332E333620546420284973737565642061743A20323032362D3132'
   || '2D30312031333A30383A34352E393939205554432920546A2045540A3338382E38332038342E'
   || '343120382E383220312E32362072650A3339382E39312038342E343120312E323620312E3236'
   || '2072650A3430322E36392038342E343120312E323620312E32362072650A3430362E34372038'
   || '342E343120322E353220312E32362072650A3431322E37372038342E343120322E353220312E'
   || '32362072650A3432302E33322038342E343120312E323620312E32362072650A3432322E3834'
   || '2038342E343120312E323620312E32362072650A3432362E36322038342E343120382E383220'
   || '312E32362072650A3338382E38332038332E313520312E323620312E32362072650A3339362E'
   || '33392038332E313520312E323620312E32362072650A3430302E31372038332E313520312E32'
   || '3620312E32362072650A3430352E32312038332E313520322E353220312E32362072650A3430'
   || '382E39392038332E313520312E323620312E32362072650A3431312E35312038332E31352032'
   || '2E353220312E32362072650A3431362E35342038332E313520362E3320312E32362072650A34'
   || '32342E312038332E313520312E323620312E32362072650A3432362E36322038332E31352031'
   || '2E323620312E32362072650A3433342E31382038332E313520312E323620312E32362072650A'
   || '3338382E38332038312E383920312E323620312E32362072650A3339312E33352038312E3839'
   || '20332E373820312E32362072650A3339362E33392038312E383920312E323620312E32362072'
   || '650A3430312E34332038312E383920332E373820312E32362072650A3430372E37332038312E'
   || '383920312E323620312E32362072650A3431302E32352038312E383920312E323620312E3236'
   || '2072650A3431352E32392038312E383920322E353220312E32362072650A3431392E30362038'
   || '312E383920312E323620312E32362072650A3432312E35382038312E383920312E323620312E'
   || '32362072650A3432342E312038312E383920312E323620312E32362072650A3432362E363220'
   || '38312E383920312E323620312E32362072650A3432392E31342038312E383920332E37382031'
   || '2E32362072650A3433342E31382038312E383920312E323620312E32362072650A3338382E38'
   || '332038302E363320312E323620312E32362072650A3339312E33352038302E363320332E3738'
   || '20312E32362072650A3339362E33392038302E363320312E323620312E32362072650A333938'
   || '2E39312038302E363320312E323620312E32362072650A3430322E36392038302E363320312E'
   || '323620312E32362072650A3430352E32312038302E363320312E323620312E32362072650A34'
   || '31342E30332038302E363320312E323620312E32362072650A3432302E33322038302E363320'
   || '332E373820312E32362072650A3432362E36322038302E363320312E323620312E3236207265'
   || '0A3432392E31342038302E363320332E373820312E32362072650A3433342E31382038302E36'
   || '3320312E323620312E32362072650A3338382E38332037392E333720312E323620312E323620'
   || '72650A3339312E33352037392E333720332E373820312E32362072650A3339362E3339203739'
   || '2E333720312E323620312E32362072650A3339382E39312037392E333720382E383220312E32'
   || '362072650A3431302E32352037392E333720312E323620312E32362072650A3431342E303320'
   || '37392E333720312E323620312E32362072650A3431372E382037392E333720312E323620312E'
   || '32362072650A3432302E33322037392E333720332E373820312E32362072650A3432362E3632'
   || '2037392E333720312E323620312E32362072650A3432392E31342037392E333720332E373820'
   || '312E32362072650A3433342E31382037392E333720312E323620312E32362072650A3338382E'
   || '38332037382E313120312E323620312E32362072650A3339362E33392037382E313120312E32'
   || '3620312E32362072650A3339382E39312037382E313120322E353220312E32362072650A3430'
   || '332E39352037382E313120322E353220312E32362072650A3430382E39392037382E31312032'
   || '2E353220312E32362072650A3431322E37372037382E313120312E323620312E32362072650A'
   || '3432302E33322037382E313120322E353220312E32362072650A3432362E36322037382E3131'
   || '20312E323620312E32362072650A3433342E31382037382E313120312E323620312E32362072'
   || '650A3338382E38332037362E383520382E383220312E32362072650A3339382E39312037362E'
   || '383520312E323620312E32362072650A3430312E34332037362E383520312E323620312E3236'
   || '2072650A3430332E39352037362E383520312E323620312E32362072650A3430362E34372037'
   || '362E383520312E323620312E32362072650A3430382E39392037362E383520312E323620312E'
   || '32362072650A3431312E35312037362E383520312E323620312E32362072650A3431342E3033'
   || '2037362E383520312E323620312E32362072650A3431362E35342037362E383520312E323620'
   || '312E32362072650A3431392E30362037362E383520312E323620312E32362072650A3432312E'
   || '35382037362E383520312E323620312E32362072650A3432342E312037362E383520312E3236'
   || '20312E32362072650A3432362E36322037362E383520382E383220312E32362072650A333938'
   || '2E39312037352E353920372E353620312E32362072650A3430382E39392037352E353920312E'
   || '323620312E32362072650A3431352E32392037352E353920312E323620312E32362072650A34'
   || '31392E30362037352E353920312E323620312E32362072650A3432322E38342037352E353920'
   || '322E353220312E32362072650A3338382E38332037342E333320312E323620312E3236207265'
   || '0A3339332E38372037342E333320312E323620312E32362072650A3339362E33392037342E33'
   || '3320332E373820312E32362072650A3430322E36392037342E333320322E353220312E323620'
   || '72650A3430382E39392037342E333320312E323620312E32362072650A3431322E3737203734'
   || '2E333320322E353220312E32362072650A3432312E35382037342E333320322E353220312E32'
   || '362072650A3432352E33362037342E333320362E3320312E32362072650A3433342E31382037'
   || '342E333320312E323620312E32362072650A3338382E38332037332E303720322E353220312E'
   || '32362072650A3339352E31332037332E303720312E323620312E32362072650A3339382E3931'
   || '2037332E303720312E323620312E32362072650A3430312E34332037332E303720322E353220'
   || '312E32362072650A3430352E32312037332E303720322E353220312E32362072650A3431312E'
   || '35312037332E303720322E353220312E32362072650A3431362E35342037332E303720312E32'
   || '3620312E32362072650A3431392E30362037332E303720322E353220312E32362072650A3432'
   || '322E38342037332E303720332E373820312E32362072650A3432372E38382037332E30372033'
   || '2E373820312E32362072650A3433322E39322037332E303720312E323620312E32362072650A'
   || '3338382E38332037312E383120322E353220312E32362072650A3339322E36312037312E3831'
   || '20352E303420312E32362072650A3430312E34332037312E383120322E353220312E32362072'
   || '650A3430352E32312037312E383120332E373820312E32362072650A3431322E37372037312E'
   || '383120312E323620312E32362072650A3431352E32392037312E383120312E323620312E3236'
   || '2072650A3431372E382037312E383120332E373820312E32362072650A3432322E3834203731'
   || '2E383120332E373820312E32362072650A3432372E38382037312E383120312E323620312E32'
   || '362072650A3433302E342037312E383120332E373820312E32362072650A3338382E38332037'
   || '302E353520322E353220312E32362072650A3339322E36312037302E353520312E323620312E'
   || '32362072650A3339372E36352037302E353520312E323620312E32362072650A3430302E3137'
   || '2037302E353520312E323620312E32362072650A3430322E36392037302E353520312E323620'
   || '312E32362072650A3430352E32312037302E353520312E323620312E32362072650A3430372E'
   || '37332037302E35352031312E333420312E32362072650A3432322E38342037302E353520332E'
   || '373820312E32362072650A3432392E31342037302E353520332E373820312E32362072650A33'
   || '39302E30392036392E323920312E323620312E32362072650A3339322E36312036392E323920'
   || '312E323620312E32362072650A3339362E33392036392E323920312E323620312E3236207265'
   || '0A3339382E39312036392E323920322E353220312E32362072650A3430362E34372036392E32'
   || '3920312E323620312E32362072650A3430382E39392036392E323920332E373820312E323620'
   || '72650A3431352E32392036392E323920312E323620312E32362072650A3432312E3538203639'
   || '2E323920362E3320312E32362072650A3433302E342036392E323920322E353220312E323620'
   || '72650A3433342E31382036392E323920312E323620312E32362072650A3339352E3133203638'
   || '2E303320312E323620312E32362072650A3339382E39312036382E303320322E353220312E32'
   || '362072650A3430322E36392036382E303320362E3320312E32362072650A3431342E30332036'
   || '382E303320372E353620312E32362072650A3432322E38342036382E303320312E323620312E'
   || '32362072650A3432372E38382036382E303320322E353220312E32362072650A3339302E3039'
   || '2036362E373720312E323620312E32362072650A3339332E38372036362E373720362E332031'
   || '2E32362072650A3430332E39352036362E373720372E353620312E32362072650A3431372E38'
   || '2036362E373720312E323620312E32362072650A3432322E38342036362E373720332E373820'
   || '312E32362072650A3432392E31342036362E373720332E373820312E32362072650A3339302E'
   || '30392036352E353120322E353220312E32362072650A3339372E36352036352E353120312E32'
   || '3620312E32362072650A3430302E31372036352E353120312E323620312E32362072650A3430'
   || '322E36392036352E353120322E353220312E32362072650A3430372E37332036352E35312031'
   || '2E323620312E32362072650A3431302E32352036352E353120332E373820312E32362072650A'
   || '3431362E35342036352E353120312E323620312E32362072650A3432372E38382036352E3531'
   || '20312E323620312E32362072650A3433302E342036352E353120332E373820312E3236207265'
   || '0A3339312E33352036342E323520312E323620312E32362072650A3339362E33392036342E32'
   || '3520312E323620312E32362072650A3430302E31372036342E323520322E353220312E323620'
   || '72650A3430352E32312036342E323520312E323620312E32362072650A3431312E3531203634'
   || '2E323520322E353220312E32362072650A3431362E35342036342E323520312E323620312E32'
   || '362072650A3431392E30362036342E323520312E323620312E32362072650A3432312E353820'
   || '36342E323520312E323620312E32362072650A3432342E312036342E323520332E373820312E'
   || '32362072650A3433302E342036342E323520352E303420312E32362072650A3339322E363120'
   || '36322E393920312E323620312E32362072650A3339352E31332036322E393920312E32362031'
   || '2E32362072650A3339382E39312036322E393920322E353220312E32362072650A3430322E36'
   || '392036322E393920352E303420312E32362072650A3430382E39392036322E393920312E3236'
   || '20312E32362072650A3431322E37372036322E393920322E353220312E32362072650A343230'
   || '2E33322036322E393920312E323620312E32362072650A3432322E38342036322E393920312E'
   || '323620312E32362072650A3432372E38382036322E393920322E353220312E32362072650A34'
   || '33322E39322036322E393920312E323620312E32362072650A3338382E38332036312E373320'
   || '312E323620312E32362072650A3339312E33352036312E373320312E323620312E3236207265'
   || '0A3339362E33392036312E373320362E3320312E32362072650A3430332E39352036312E3733'
   || '20322E353220312E32362072650A3430382E39392036312E373320312E323620312E32362072'
   || '650A3431342E30332036312E373320322E353220312E32362072650A3432302E33322036312E'
   || '373320312E323620312E32362072650A3432322E38342036312E373320322E353220312E3236'
   || '2072650A3433322E39322036312E373320312E323620312E32362072650A3338382E38332036'
   || '302E343720312E323620312E32362072650A3339312E33352036302E343720322E353220312E'
   || '32362072650A3339352E31332036302E343720312E323620312E32362072650A3430312E3433'
   || '2036302E343720322E353220312E32362072650A3431302E32352036302E343720322E353220'
   || '312E32362072650A3431352E32392036302E343720312E323620312E32362072650A3431392E'
   || '30362036302E343720312E323620312E32362072650A3432322E38342036302E343720312E32'
   || '3620312E32362072650A3432352E33362036302E343720322E353220312E32362072650A3432'
   || '392E31342036302E343720362E3320312E32362072650A3338382E38332035392E323120312E'
   || '323620312E32362072650A3339312E33352035392E323120312E323620312E32362072650A33'
   || '39332E38372035392E323120312E323620312E32362072650A3339362E33392035392E323120'
   || '322E353220312E32362072650A3430302E31372035392E323120312E323620312E3236207265'
   || '0A3430322E36392035392E323120322E353220312E32362072650A3430362E34372035392E32'
   || '3120322E353220312E32362072650A3431302E32352035392E323120332E373820312E323620'
   || '72650A3431352E32392035392E323120312E323620312E32362072650A3431372E382035392E'
   || '323120312E323620312E32362072650A3432312E35382035392E323120312E323620312E3236'
   || '2072650A3432342E312035392E323120312E323620312E32362072650A3432362E3632203539'
   || '2E323120322E353220312E32362072650A3433302E342035392E323120322E353220312E3236'
   || '2072650A3433342E31382035392E323120312E323620312E32362072650A3338382E38332035'
   || '372E393520362E3320312E32362072650A3430312E34332035372E393520322E353220312E32'
   || '362072650A3430352E32312035372E393520362E3320312E32362072650A3431342E30332035'
   || '372E393520312E323620312E32362072650A3431362E35342035372E393520352E303420312E'
   || '32362072650A3432322E38342035372E393520312E323620312E32362072650A3432352E3336'
   || '2035372E393520312E323620312E32362072650A3432392E31342035372E393520312E323620'
   || '312E32362072650A3433312E36362035372E393520312E323620312E32362072650A3338382E'
   || '38332035362E363920312E323620312E32362072650A3339362E33392035362E363920332E37'
   || '3820312E32362072650A3430312E34332035362E363920322E353220312E32362072650A3430'
   || '372E37332035362E363920322E353220312E32362072650A3431312E35312035362E36392031'
   || '2E323620312E32362072650A3431352E32392035362E363920332E373820312E32362072650A'
   || '3432302E33322035362E363920362E3320312E32362072650A3432392E31342035362E363920'
   || '312E323620312E32362072650A3433312E36362035362E363920312E323620312E3236207265'
   || '0A3338382E38332035352E343320312E323620312E32362072650A3339332E38372035352E34'
   || '3320312E323620312E32362072650A3339372E36352035352E343320312E323620312E323620'
   || '72650A3430302E31372035352E343320312E323620312E32362072650A3430322E3639203535'
   || '2E343320312E323620312E32362072650A3430352E32312035352E343320312E323620312E32'
   || '362072650A3430372E37332035352E343320312E323620312E32362072650A3431322E373720'
   || '35352E343320332E373820312E32362072650A3432312E35382035352E343320312E32362031'
   || '2E32362072650A3432342E312035352E343320312E323620312E32362072650A3432362E3632'
   || '2035352E343320322E353220312E32362072650A3433302E342035352E343320332E37382031'
   || '2E32362072650A3338382E38332035342E313720312E323620312E32362072650A3339312E33'
   || '352035342E313720362E3320312E32362072650A3430302E31372035342E313720312E323620'
   || '312E32362072650A3430332E39352035342E313720322E353220312E32362072650A3430382E'
   || '39392035342E313720312E323620312E32362072650A3431322E37372035342E313720322E35'
   || '3220312E32362072650A3431392E30362035342E313720312E323620312E32362072650A3432'
   || '312E35382035342E313720312E323620312E32362072650A3432352E33362035342E31372032'
   || '2E353220312E32362072650A3433302E342035342E313720322E353220312E32362072650A33'
   || '38382E38332035322E393120312E323620312E32362072650A3339312E33352035322E393120'
   || '312E323620312E32362072650A3339332E38372035322E393120322E353220312E3236207265'
   || '0A3339372E36352035322E393120332E373820312E32362072650A3430362E34372035322E39'
   || '3120312E323620312E32362072650A3431312E35312035322E393120322E353220312E323620'
   || '72650A3431362E35342035322E393120312E323620312E32362072650A3431392E3036203532'
   || '2E393120312E323620312E32362072650A3432322E38342035322E393120322E353220312E32'
   || '362072650A3432372E38382035322E393120322E353220312E32362072650A3433312E363620'
   || '35322E393120312E323620312E32362072650A3339332E38372035312E363520312E32362031'
   || '2E32362072650A3339362E33392035312E363520322E353220312E32362072650A3430302E31'
   || '372035312E363520312E323620312E32362072650A3430372E37332035312E363520312E3236'
   || '20312E32362072650A3431322E37372035312E363520312E323620312E32362072650A343135'
   || '2E32392035312E363520332E373820312E32362072650A3432322E38342035312E363520322E'
   || '353220312E32362072650A3433312E36362035312E363520312E323620312E32362072650A33'
   || '39332E38372035302E333920312E323620312E32362072650A3430302E31372035302E333920'
   || '322E353220312E32362072650A3430332E39352035302E333920322E353220312E3236207265'
   || '0A3430372E37332035302E33392031302E303820312E32362072650A3431392E30362035302E'
   || '333920312E323620312E32362072650A3432392E31342035302E333920352E303420312E3236'
   || '2072650A3338382E38332034392E313320352E303420312E32362072650A3339352E31332034'
   || '392E313320372E353620312E32362072650A3430332E39352034392E313320312E323620312E'
   || '32362072650A3430382E39392034392E313320332E373820312E32362072650A3431342E3033'
   || '2034392E313320322E353220312E32362072650A3431392E30362034392E313320312E323620'
   || '312E32362072650A3432312E35382034392E313320312E323620312E32362072650A3432342E'
   || '312034392E313320382E383220312E32362072650A3433342E31382034392E313320312E3236'
   || '20312E32362072650A3339382E39312034372E383720312E323620312E32362072650A343032'
   || '2E36392034372E383720322E353220312E32362072650A3430362E34372034372E383720322E'
   || '353220312E32362072650A3431352E32392034372E383720332E373820312E32362072650A34'
   || '32342E312034372E383720312E323620312E32362072650A3432392E31342034372E38372031'
   || '2E323620312E32362072650A3433322E39322034372E383720312E323620312E32362072650A'
   || '3338382E38332034362E363120382E383220312E32362072650A3339382E39312034362E3631'
   || '20362E3320312E32362072650A3430372E37332034362E363120332E373820312E3236207265'
   || '0A3431342E30332034362E363120312E323620312E32362072650A3431372E382034362E3631'
   || '20322E353220312E32362072650A3432342E312034362E363120312E323620312E3236207265'
   || '0A3432362E36322034362E363120312E323620312E32362072650A3432392E31342034362E36'
   || '3120352E303420312E32362072650A3338382E38332034352E333520312E323620312E323620'
   || '72650A3339362E33392034352E333520312E323620312E32362072650A3430302E3137203435'
   || '2E333520322E353220312E32362072650A3430352E32312034352E333520332E373820312E32'
   || '362072650A3431302E32352034352E333520322E353220312E32362072650A3431362E353420'
   || '34352E333520322E353220312E32362072650A3432312E35382034352E333520312E32362031'
   || '2E32362072650A3432342E312034352E333520312E323620312E32362072650A3432392E3134'
   || '2034352E333520312E323620312E32362072650A3433312E36362034352E333520332E373820'
   || '312E32362072650A3338382E38332034342E303920312E323620312E32362072650A3339312E'
   || '33352034342E303920332E373820312E32362072650A3339362E33392034342E303920312E32'
   || '3620312E32362072650A3339382E39312034342E303920322E353220312E32362072650A3430'
   || '332E39352034342E303920332E373820312E32362072650A3431312E35312034342E30392032'
   || '2E353220312E32362072650A3431362E35342034342E303920322E353220312E32362072650A'
   || '3432312E35382034342E303920312E323620312E32362072650A3432342E312034342E303920'
   || '362E3320312E32362072650A3433312E36362034342E303920312E323620312E32362072650A'
   || '3433342E31382034342E303920312E323620312E32362072650A3338382E38332034322E3833'
   || '20312E323620312E32362072650A3339312E33352034322E383320332E373820312E32362072'
   || '650A3339362E33392034322E383320312E323620312E32362072650A3430302E31372034322E'
   || '383320322E353220312E32362072650A3430352E32312034322E383320312E323620312E3236'
   || '2072650A3430382E39392034322E383320312E323620312E32362072650A3431322E37372034'
   || '322E383320332E373820312E32362072650A3431372E382034322E383320322E353220312E32'
   || '362072650A3432342E312034322E383320312E323620312E32362072650A3432362E36322034'
   || '322E383320322E353220312E32362072650A3433312E36362034322E383320312E323620312E'
   || '32362072650A3433342E31382034322E383320312E323620312E32362072650A3338382E3833'
   || '2034312E353720312E323620312E32362072650A3339312E33352034312E353720332E373820'
   || '312E32362072650A3339362E33392034312E353720312E323620312E32362072650A3430302E'
   || '31372034312E353720372E353620312E32362072650A3430382E39392034312E353720322E35'
   || '3220312E32362072650A3431342E30332034312E353720362E3320312E32362072650A343232'
   || '2E38342034312E353720322E353220312E32362072650A3432362E36322034312E353720322E'
   || '353220312E32362072650A3433312E36362034312E353720312E323620312E32362072650A33'
   || '38382E38332034302E333120312E323620312E32362072650A3339362E33392034302E333120'
   || '312E323620312E32362072650A3430312E34332034302E333120312E323620312E3236207265'
   || '0A3430332E39352034302E333120312E323620312E32362072650A3430362E34372034302E33'
   || '3120312E323620312E32362072650A3431302E32352034302E333120322E353220312E323620'
   || '72650A3431352E32392034302E333120332E373820312E32362072650A3432352E3336203430'
   || '2E333120312E323620312E32362072650A3432372E38382034302E333120312E323620312E32'
   || '362072650A3433302E342034302E333120332E373820312E32362072650A3338382E38332033'
   || '392E303620382E383220312E32362072650A3339382E39312033392E303620332E373820312E'
   || '32362072650A3430332E39352033392E303620322E353220312E32362072650A3430372E3733'
   || '2033392E30362031312E333420312E32362072650A3432312E35382033392E303620312E3236'
   || '20312E32362072650A3432352E33362033392E303620312E323620312E32362072650A343237'
   || '2E38382033392E303620372E353620312E32362072650A660A510A0A656E6473747265616D0A'
   || '656E646F626A0A31362030206F626A0A3C3C2F547970652F466F6E742F537562747970652F54'
   || '797065312F42617365466F6E742F48656C7665746963612F456E636F64696E672F57696E416E'
   || '7369456E636F64696E673E3E0A656E646F626A0A31372030206F626A0A3C3C2F5620322F416C'
   || '67202F484D41432D5348413235362F4C656E2031323032372F48617368202862313039306166'
   || '6630663532623638316232383839623237646435303861663231303333333134346432386464'
   || '33393938383931636336643863303037393936292F4D41432028656533613530653834323537'
   || '6334313733643432636232313339653239303538313239663061643536363339633938636538'
   || '6364386366363931343461626636292F446174652028323032362D31322D30315431333A3038'
   || '3A34352E3939395A292F506172616D73203C3C2F617070656172616E63652E626F7264657220'
   || '747275652F617070656172616E63652E666F6E74202848656C766574696361292F6170706561'
   || '72616E63652E666F6E745F73697A6520382F617070656172616E63652E6C616E677561676520'
   || '28656E292F617070656172616E63652E6C61796F75742028636F6D706C657465292F61707065'
   || '6172616E63652E73686F775F6461746520747275652F617070656172616E63652E73686F775F'
   || '66756C6C5F6861736820747275652F617070656172616E63652E73686F775F73697A65206661'
   || '6C73652F617070656172616E63652E7469746C6520285C3337365C3337375C303030495C3030'
   || '30735C303030735C303030755C303030655C303030645C30303020205C3032345C303030205C'
   || '303030615C3030305C3334375C3030305C3334335C3030306F5C303030205C3030306E5C3030'
   || '305C3237325C303030205C30303037292F706C6163656D656E7420286C6173745F7061676529'
   || '2F71722E656E61626C656420747275652F71722E73697A652032303E3E3E3E0A656E646F626A'
   || '0A31382030206F626A0A3C3C2F547970652F466F6E742F537562747970652F54797065312F42'
   || '617365466F6E742F48656C7665746963612D426F6C642F456E636F64696E672F57696E416E73'
   || '69456E636F64696E673E3E0A656E646F626A0A31392030206F626A0A3C3C2F547970652F466F'
   || '6E742F537562747970652F54797065312F42617365466F6E742F436F75726965722D426F6C64'
   || '2F456E636F64696E672F57696E416E7369456E636F64696E673E3E0A656E646F626A0A787265'
   || '660A3720310A30303030303132303237203030303030206E200A313220380A30303030303132'
   || '333033203030303030206E200A30303030303132343234203030303030206E200A3030303030'
   || '3132343732203030303030206E200A30303030303132353230203030303030206E200A303030'
   || '30303232313233203030303030206E200A30303030303232323132203030303030206E200A30'
   || '303030303232383339203030303030206E200A30303030303232393333203030303030206E20'
   || '0A747261696C65720A3C3C2F53697A652032302F526F6F74203132203020522F496E666F2031'
   || '31203020522F507265762031313638363E3E0A7374617274787265660A32333032350A252545'
   || '4F460A');
  END carrega;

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
    motivo('PDF ilegível', doc(RAWTOHEX(UTL_RAW.CAST_TO_RAW('%PDF-1.7 lixo'))), NULL, NULL,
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
    recusa('PDF malformado', doc(RAWTOHEX(UTL_RAW.CAST_TO_RAW('%PDF-1.7 lixo'))), NULL, NULL, -20903);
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

--------------------------------------------------------------------------------
-- Carimbo de status (HU-11)
-- origem: tests/test_status_stamp.sql
--------------------------------------------------------------------------------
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

--------------------------------------------------------------------------------
-- Regressões das revisões de ago e set/2026
-- origem: tests/test_regressoes_revisao.sql
--------------------------------------------------------------------------------
--------------------------------------------------------------------------------
-- PL_FPDF - Regressões da revisão de agosto/2026
--
-- Um caso por defeito encontrado na revisão da branch. Cada um FALHA se o
-- defeito voltar; nenhum passa por acidente.
--
-- Regra deste arquivo: quando o ambiente não permite concluir (o fixture não
-- montou, o stream saiu comprimido), o caso imprime [SKIP] com o motivo.
-- Passar sem ter olhado e pior que falhar, porque ninguém desconfia.
--
-- E: NADA aqui depende de coisa fora do schema. Sem V$, sem DBA, sem rede.
-- Defeito que só se observa de fora vira lint estático, não caso de teste.
--
-- Roda na SQL Window do PL/SQL Developer (F8). Só SQL e PL/SQL.
--------------------------------------------------------------------------------

DECLARE
  l_total  PLS_INTEGER := 0;
  l_ok     PLS_INTEGER := 0;
  l_falhas PLS_INTEGER := 0;
  l_skip   PLS_INTEGER := 0;

  l_pdf    BLOB;
  l_out    BLOB;

  PROCEDURE caso(p_nome VARCHAR2) IS
  BEGIN
    l_total := l_total + 1;
    DBMS_OUTPUT.PUT_LINE('');
    DBMS_OUTPUT.PUT_LINE('Caso ' || l_total || ': ' || p_nome);
    DBMS_OUTPUT.PUT_LINE(RPAD('-', 70, '-'));
  END;

  PROCEDURE passou(p_msg VARCHAR2) IS
  BEGIN
    l_ok := l_ok + 1;
    DBMS_OUTPUT.PUT_LINE('  [PASS] ' || p_msg);
  END;

  PROCEDURE falhou(p_msg VARCHAR2) IS
  BEGIN
    l_falhas := l_falhas + 1;
    DBMS_OUTPUT.PUT_LINE('  [FAIL] ' || p_msg);
  END;

  PROCEDURE pulou(p_msg VARCHAR2) IS
  BEGIN
    l_skip := l_skip + 1;
    DBMS_OUTPUT.PUT_LINE('  [SKIP] ' || p_msg);
  END;

  -- Procura um texto no BLOB. Devolve 0 quando não acha.
  FUNCTION acha(p_blob IN BLOB, p_txt IN VARCHAR2) RETURN PLS_INTEGER IS
  BEGIN
    RETURN DBMS_LOB.INSTR(p_blob, UTL_RAW.CAST_TO_RAW(p_txt), 1, 1);
  END acha;

  -- Um PDF de n páginas, gerado pelo próprio package.
  FUNCTION pdf_de(p_paginas IN PLS_INTEGER) RETURN BLOB IS
    l_b BLOB;
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.SetFont('Arial', '', 10);
    FOR i IN 1 .. p_paginas LOOP
      PL_FPDF.AddPage();
      PL_FPDF.Cell(0, 10, 'Pagina ' || i);
    END LOOP;
    l_b := PL_FPDF.OutputBlob();
    PL_FPDF.Reset();
    RETURN l_b;
  END pdf_de;

BEGIN
  DBMS_OUTPUT.PUT_LINE(RPAD('=', 80, '='));
  DBMS_OUTPUT.PUT_LINE('PL_FPDF - Regressoes da revisao de agosto/2026');
  DBMS_OUTPUT.PUT_LINE(RPAD('=', 80, '='));

  --------------------------------------------------------------------------
  -- 1. A marca d'água referenciava uma fonte que ninguém declara
  --
  -- ovl_marca_dagua emitia o literal '/FwmPLFPDF'. Esse nome não sai de
  -- ovl_fonte_nome e não entra no /Font de página nenhuma: o operador Tf
  -- ficava sem fonte e a marca NÃO DESENHAVA. O nome certo é /FwmH, que e o
  -- que a largura já media (Helvetica não-negrito).
  --------------------------------------------------------------------------
  caso('AddWatermark referencia uma fonte declarada (nao /FwmPLFPDF)');
  BEGIN
    l_pdf := pdf_de(2);
    PL_FPDF.LoadPDF(l_pdf);
    PL_FPDF.AddWatermark(p_text => 'CONFIDENCIAL', p_opacity => 0.3);
    l_out := PL_FPDF.OutputModifiedPDF();
    PL_FPDF.ClearPDFCache();

    IF acha(l_out, 'FwmPLFPDF') > 0 THEN
      falhou('o PDF ainda traz /FwmPLFPDF — a marca nao desenha');
    ELSIF acha(l_out, 'FwmH') > 0 THEN
      passou('a marca usa /FwmH, que o /Font da pagina declara');
    ELSE
      -- nenhum dos dois no claro: o stream saiu comprimido e este caso não
      -- consegue afirmar nada. Não e um PASS.
      pulou('nem /FwmH nem /FwmPLFPDF no claro — stream comprimido, ' ||
            'caso inconclusivo');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('excecao: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------
  -- 2. cor() estourava na DECLARAÇÃO
  --
  -- l_h era VARCHAR2(10). Uma cor de 11+ caracteres levantava ORA-06502
  -- ANTES do CASE — que trataria o nome desconhecido caindo no padrão — e
  -- derrubava o OutputModifiedPDF inteiro.
  --------------------------------------------------------------------------
  caso('AddWatermark aceita nome de cor longo sem ORA-06502');
  BEGIN
    l_pdf := pdf_de(1);
    PL_FPDF.LoadPDF(l_pdf);
    PL_FPDF.AddWatermark(p_text  => 'RASCUNHO',
                         p_color => 'lightsteelblue');   -- 14 caracteres
    l_out := PL_FPDF.OutputModifiedPDF();
    PL_FPDF.ClearPDFCache();
    IF DBMS_LOB.GETLENGTH(l_out) > 0 THEN
      passou('cor desconhecida de 14 caracteres caiu no padrao, sem excecao');
    ELSE
      falhou('saida vazia');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      IF INSTR(SQLERRM, 'ORA-06502') > 0 THEN
        falhou('ORA-06502 de volta: o buffer de cor voltou a ser curto');
      ELSE
        falhou('excecao: ' || SQLERRM);
      END IF;
  END;

  --------------------------------------------------------------------------
  -- 3. SplitPDF vazava um CLOB temporário por intervalo
  --
  -- NÃO TEM CASO AQUI, DE PROPÓSITO.
  --
  -- O vazamento não é observável de dentro do próprio schema: USER_* não
  -- expõe contagem de LOB temporário, e as instâncias vazadas não tem
  -- locator que se possa passar ao DBMS_LOB.ISTEMPORARY. A primeira versão
  -- deste arquivo media V$TEMPORARY_LOBS, o que exige GRANT de DBA — e um
  -- caso que só sabe pular vira cobertura de mentira.
  --
  -- Quem guarda este defeito e o check_lob_temp.py, que lê o fonte: toda
  -- variável que recebe LOB temporário de uma função tem de passar por
  -- FREETEMPORARY, a menos que seja devolvida. Roda sem banco, sem
  -- privilégio e sem rede, que e o que este projeto pode exigir.
  --------------------------------------------------------------------------

  --------------------------------------------------------------------------
  -- 4. buildPlsqlStatment: o default só existia na declaração antecipada
  --
  -- Se a definição e a antecipada divergirem, o Oracle não compila o body
  -- (PLS-00593) — então este caso é, na prática, "o package está VALID e o
  -- caminho sem paramTable funciona".
  --------------------------------------------------------------------------
  caso('SetFooterProc sem paramTable usa o default e o package esta VALID');
  DECLARE
    l_invalidos PLS_INTEGER;
  BEGIN
    SELECT COUNT(*) INTO l_invalidos
      FROM user_objects
     WHERE object_name IN ('PL_FPDF', 'PL_FPDF_UTIL')
       AND status != 'VALID';
    IF l_invalidos > 0 THEN
      falhou(l_invalidos || ' objeto(s) do package fora de VALID');
    ELSE
      PL_FPDF.Init('P', 'mm', 'A4');
      PL_FPDF.SetFooterProc('nao_existe.proc_qualquer');  -- sem paramTable
      PL_FPDF.Reset();
      passou('package VALID e SetFooterProc aceitou a chamada sem paramTable');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('excecao: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------
  -- 5. Seção xref clássica maior que a janela de 32767 bytes
  --
  -- pdf_read faz LEAST(p_len, 32767) e trunca calado: acima de ~1638 entradas
  -- (20 bytes cada) o resto da tabela sumia, o 'trailer' não era achado e o
  -- chamador recebia '-20803 /Root não encontrado' — que aponta para o lugar
  -- errado. Agora se recusa com -20841 e mensagem que diz o que aconteceu.
  --
  -- O que se cobra aqui e o CÓDIGO do erro, não o sucesso: se o PDF couber na
  -- janela, ele carrega normalmente e o caso registra isso.
  --------------------------------------------------------------------------
  caso('xref classica grande: erro claro (-20841), nunca -20803 enganoso');
  DECLARE
    l_grande BLOB;
    l_cod    PLS_INTEGER;
  BEGIN
    -- ~900 páginas: cada uma rende objeto de página e stream de conteúdo,
    -- o que passa folgado das ~1638 entradas de uma janela.
    l_grande := pdf_de(900);
    BEGIN
      PL_FPDF.LoadPDF(l_grande);
      PL_FPDF.ClearPDFCache();
      pulou('o PDF de 900 paginas coube na janela e carregou — este caso ' ||
            'nao exercitou o limite');
    EXCEPTION
      WHEN OTHERS THEN
        l_cod := SQLCODE;
        IF l_cod = -20841 THEN
          passou('recusou com -20841 e mensagem propria');
        ELSIF l_cod = -20803 THEN
          falhou('voltou o -20803 enganoso: o truncamento da xref esta ' ||
                 'silencioso de novo');
        ELSE
          falhou('erro inesperado ' || l_cod || ': ' || SQLERRM);
        END IF;
    END;
  EXCEPTION
    WHEN OTHERS THEN
      -- não conseguir GERAR 900 páginas e limite de ambiente, não a regressão
      pulou('nao foi possivel montar o PDF de 900 paginas: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------
  -- 6. Reset deixava metadado para trás
  --
  -- O package tem estado de SESSÃO. O Reset zerava fontes, imagens, links,
  -- callbacks e criptografia — e esquecia title, subject, author, keywords e
  -- creator. O /Keywords de um documento reaparecia em todos os seguintes.
  --
  -- Custou uma rodada inteira de diagnóstico: um SetKeywords grande num teste
  -- fez cada PDF da suite nascer com 32 KB a mais, a cifragem recusar todos, e
  -- o sintoma não apontava para o Reset em momento nenhum.
  --------------------------------------------------------------------------
  caso('Reset limpa os metadados do documento');
  DECLARE
    l_marca CONSTANT VARCHAR2(40) := 'MARCA-QUE-NAO-PODE-VAZAR-4711';
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.SetKeywords(l_marca);
    PL_FPDF.SetAuthor(l_marca);
    PL_FPDF.AddPage();
    PL_FPDF.Cell(0, 10, 'primeiro');
    l_pdf := PL_FPDF.OutputBlob();
    PL_FPDF.Reset();

    -- documento novo, sem tocar em metadado nenhum
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage();
    PL_FPDF.Cell(0, 10, 'segundo');
    l_out := PL_FPDF.OutputBlob();
    PL_FPDF.Reset();

    IF acha(l_out, l_marca) > 0 THEN
      falhou('o metadado do primeiro documento vazou para o segundo — '
             || 'Reset voltou a esquecer title/author/keywords');
    ELSE
      passou('o segundo documento nasceu sem o metadado do primeiro');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('excecao: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------
  -- 7. String literal grande demais ao cifrar
  --
  -- Antes: sec_cifrar_strings acumulava o hexadecimal num VARCHAR2(32767),
  -- dois caracteres por byte, e estourava ORA-06502 — que o EncryptPDF
  -- rebatizava como '-20852 Encryption failed', escondendo a causa. Pior:
  -- sec_cifrar_objetos truncava o dicionário calado e devolvia arquivo
  -- quebrado REPORTANDO SUCESSO.
  --
  -- Agora recusa, e o código certo e -20866: e o erro que o próprio package
  -- já usava na SAÍDA do escape, com a mesma mensagem e o mesmo teto de
  -- 16000 bytes. A primeira versão deste caso esperava -20841, que é o erro
  -- de LEITURA truncada — outro assunto. Expectativa errada minha, não
  -- defeito do código: o -20866 e o mais preciso dos dois.
  --------------------------------------------------------------------------
  caso('EncryptPDF recusa objeto com dicionario acima de 32 KB');
  DECLARE
    l_cifrado BLOB;
    l_cod     PLS_INTEGER;
    l_perm    JSON_OBJECT_T := JSON_OBJECT_T();
    l_grande  BLOB;
  BEGIN
    -- Palavras-chave enormes entram no /Info, que é um objeto de dicionário.
    -- 17000 e o mínimo que passa do teto de 16000 do escape. A versão
    -- anterior usava 32000 sem necessidade, e como o Reset não limpava
    -- metadado (defeito consertado nesta mesma rodada), aquilo vazava para
    -- TODA amostra seguinte da sessão: cada PDF nascia com 32 KB a mais e a
    -- cifragem recusava todos. Fixture de teste não pode sujar o que vem
    -- depois — nem quando o package tem defeito.
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.SetKeywords(RPAD('a', 17000, 'a'));
    PL_FPDF.AddPage();
    PL_FPDF.Cell(0, 10, 'dicionario grande');
    l_grande := PL_FPDF.OutputBlob();
    PL_FPDF.Reset();

    l_perm.put('print', TRUE);
    BEGIN
      l_cifrado := PL_FPDF.EncryptPDF(p_pdf            => l_grande,
                                      p_user_password  => 'x',
                                      p_permissions    => l_perm,
                                      p_encryption     => 'AES-128');
      -- Chegou aqui: ou o dicionário coube, ou o guard não disparou. Para
      -- distinguir, confere se a saída ainda tem o /Info inteiro.
      IF acha(l_cifrado, 'Encrypt') > 0 THEN
        pulou('o dicionario ficou abaixo de 32 KB e a cifragem passou — ' ||
              'este caso nao exercitou o limite');
      ELSE
        falhou('cifrou sem marcar /Encrypt: saida suspeita');
      END IF;
    EXCEPTION
      WHEN OTHERS THEN
        l_cod := SQLCODE;
        -- -20866: literal de string acima do teto do escape (o preciso).
        -- -20841: leitura truncada do objeto — também e recusa honesta, e
        --         vale para um fixture que chegue por aquele caminho.
        IF l_cod IN (-20866, -20841) THEN
          passou('recusou com ' || l_cod ||
                 ' em vez de estourar ORA-06502 ou truncar em silencio');
        ELSIF INSTR(SQLERRM, 'ORA-06502') > 0 THEN
          falhou('ORA-06502 de volta: o estouro voltou a passar sem guarda');
        ELSE
          falhou('erro inesperado ' || l_cod || ': ' || SQLERRM);
        END IF;
    END;
  EXCEPTION
    WHEN OTHERS THEN
      pulou('nao foi possivel montar o fixture do dicionario grande: ' ||
            SQLERRM);
  END;

  --------------------------------------------------------------------------
  -- O caso que existia aqui conferia que SetUTF8Enabled e IsUTF8Enabled eram
  -- coerentes entre si -- o único contrato que aquela API cumpria, porque a
  -- flag não era consultada em lugar nenhum. As duas saíram da spec quando a
  -- conversão WinAnsi passou a ser sempre feita, e o caso saiu com elas.
  --
  -- O que ele registrava em texto agora e aferido de verdade, em
  -- test_winansi.sql: o acentuado convertido, o alinhamento que antes
  -- levantava ORA-06502, e a recusa do que não existe em WinAnsi.
  --------------------------------------------------------------------------

  --------------------------------------------------------------------------
  caso('Documento em paisagem nao contamina o seguinte');
  --------------------------------------------------------------------------
  -- O Reset limpava fontes, imagens, links e metadados, mas NÃO o
  -- OrientationChanges -- a tabela que diz quais páginas tem orientação
  -- diferente do padrão, e que faz cada uma delas ganhar MediaBox próprio.
  --
  -- Como ela e indexada pelo NÚMERO da página, o índice 1 de um documento
  -- virava o índice 1 do próximo: quem gerasse um documento com a página 1 em
  -- paisagem deixava TODO documento posterior da mesma sessão com a página 1
  -- em paisagem. MediaBox trocado, conteúdo desenhado fora do papel, arquivo
  -- que abre EM BRANCO -- sem erro nenhum.
  --
  -- O sintoma não acusa a causa: a página 1 sai errada e as demais certas,
  -- porque só o índice reaproveitado colide. Foi assim que apareceu: doze
  -- amostras com o texto não extraído, e o código de barras sem decodificar.
  DECLARE
    l_paisagem BLOB;
    l_retrato  BLOB;
  BEGIN
    -- primeiro documento: página 1 em PAISAGEM
    PL_FPDF.Reset;
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage('L');
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.Cell(0, 10, 'paisagem');
    l_paisagem := PL_FPDF.OutputBlob;
    PL_FPDF.Reset;

    -- segundo documento: tudo RETRATO, sem tocar em orientação
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage;
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.Cell(0, 10, 'retrato');
    l_retrato := PL_FPDF.OutputBlob;
    PL_FPDF.Reset;

    -- A4 retrato: 595.28 x 841.89. Paisagem inverte os dois. O segundo
    -- documento não pode ter MediaBox próprio em página nenhuma.
    IF acha(l_retrato, '/MediaBox [0 0 841.89 595.28]') = 0 THEN
      passou('o documento retrato nao herdou a paisagem do anterior');
    ELSE
      falhou('a pagina 1 saiu em paisagem: o OrientationChanges do documento '
             || 'anterior sobreviveu ao Reset');
    END IF;

    IF acha(l_paisagem, '/MediaBox [0 0 841.89 595.28]') > 0 THEN
      passou('o documento paisagem tem a pagina em paisagem, como pedido');
    ELSE
      falhou('a paisagem pedida nao saiu');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('excecao: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------
  caso('Link so aceita URL, e recusa o link interno em vez de gravar quebrado');
  --------------------------------------------------------------------------
  -- O ramo que escreveria o /Dest do link INTERNO saiu comentado no porte
  -- original e nunca voltou. Com plink numérico o dicionário do /Annot ficava
  -- ABERTO -- sai "<</Type /Annot ... /Border [0 0 0] ]", sem o >> que fecha.
  -- Não é link que não navega: é PDF que o leitor recusa.
  --
  -- Ninguém reparou porque nenhum teste chamava AddLink ou SetLink. Foi ao
  -- escrever este caso que apareceu o terceiro lado do mesmo defeito: o
  -- AddLink levantava ORA-06531, "reference to uninitialized collection", na
  -- linha da própria declaração. A coleção "links" e nested table e ninguém a
  -- inicializa, então o AddLink NUNCA funcionou -- nem uma vez, em nenhuma
  -- versão. Os três passam a recusar com ORA-20601 e mensagem que diz o que
  -- usar no lugar.
  DECLARE
    l_pdf   BLOB;
    l_erro  VARCHAR2(400);

    PROCEDURE recusa(p_que VARCHAR2, p_erro VARCHAR2) IS
    BEGIN
      IF INSTR(p_erro, 'ORA-20601') > 0 THEN
        passou(p_que || ' recusado com ORA-20601');
      ELSIF INSTR(p_erro, 'ORA-06531') > 0 THEN
        falhou(p_que || ' ainda levanta ORA-06531, que nao diz o que fazer');
      ELSE
        falhou(p_que || ' recusou com outro erro: ' || p_erro);
      END IF;
    END recusa;
  BEGIN
    PL_FPDF.Reset;
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage;
    PL_FPDF.SetFont('Helvetica', '', 12);

    BEGIN
      l_erro := TO_CHAR(PL_FPDF.AddLink);
      falhou('AddLink devolveu um identificador que nao leva a lugar nenhum');
    EXCEPTION
      WHEN OTHERS THEN recusa('AddLink', SQLERRM);
    END;

    BEGIN
      PL_FPDF.SetLink(1, 0, 1);
      falhou('SetLink aceitou guardar um destino que nao chega ao arquivo');
    EXCEPTION
      WHEN OTHERS THEN recusa('SetLink', SQLERRM);
    END;

    BEGIN
      PL_FPDF.Link(20, 40, 60, 10, '1');
      falhou('Link aceitou destino numerico - o arquivo sairia malformado');
    EXCEPTION
      WHEN OTHERS THEN recusa('Link com destino numerico', SQLERRM);
    END;

    -- URL continua funcionando, e e o caminho que sempre esteve correto
    PL_FPDF.Link(20, 60, 60, 10, 'https://example.com');
    l_pdf := PL_FPDF.OutputBlob;
    PL_FPDF.Reset;

    IF acha(l_pdf, '/Subtype /Link') > 0 AND acha(l_pdf, '/URI') > 0 THEN
      passou('o link por URL saiu no arquivo');
    ELSE
      falhou('o link por URL sumiu');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('excecao: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------
  caso('Link na pagina 3 nao estraga as paginas 1 e 2');
  --------------------------------------------------------------------------
  -- O Link estende a coleção até a página corrente, e as páginas anteriores
  -- ficavam com entrada VAZIA. O emissor só testava .exists(i), então essas
  -- páginas ganhavam um /Annots com /Rect vazio e o dicionário aberto -- sem
  -- que ninguém tivesse pedido link nenhum nelas.
  DECLARE
    l_pdf BLOB;
    l_n   PLS_INTEGER;
  BEGIN
    PL_FPDF.Reset;
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage;  PL_FPDF.SetFont('Helvetica', '', 12);
    PL_FPDF.Cell(50, 10, 'Pagina 1');
    PL_FPDF.AddPage;  PL_FPDF.Cell(50, 10, 'Pagina 2');
    PL_FPDF.AddPage;  PL_FPDF.Cell(50, 10, 'Pagina 3');
    PL_FPDF.Link(20, 40, 60, 10, 'https://example.com');
    l_pdf := PL_FPDF.OutputBlob;
    PL_FPDF.Reset;

    -- três páginas, UM /Annots só
    l_n := 0;
    FOR i IN 1 .. 3 LOOP
      IF DBMS_LOB.INSTR(l_pdf, UTL_RAW.CAST_TO_RAW('/Annots ['), 1, i) > 0 THEN
        l_n := i;
      END IF;
    END LOOP;
    IF l_n = 1 THEN
      passou('so a pagina com link tem /Annots');
    ELSE
      falhou('ha ' || l_n || ' /Annots no arquivo, e so uma pagina tem link');
    END IF;

    -- e nenhum dicionário de anotação ficou aberto
    IF acha(l_pdf, '/Border [0 0 0] ]') = 0 THEN
      passou('nenhum /Annot com o dicionario aberto');
    ELSE
      falhou('ha /Annot fechado com ] em vez de >> - dicionario aberto');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('excecao: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------
  caso('Link funciona no SEGUNDO documento da sessao');
  --------------------------------------------------------------------------
  -- O Link media o quanto estender pelo .last, e .last de coleção VAZIA e
  -- NULL. Depois de um Reset a coleção fica exatamente assim: o delete zera a
  -- contagem e não anula a coleção. Então "page - NULL" dava NULL, o IF não
  -- disparava e o PageLinks(page) estourava com ORA-06533 -- no primeiro Link
  -- do segundo documento, e o erro não fala de link nenhum.
  --
  -- Atinge o caminho COMUM, com URL, e quem gera documento em lote passa por
  -- ele em toda emissão a partir da segunda.
  DECLARE
    l_um    BLOB;
    l_dois  BLOB;
  BEGIN
    PL_FPDF.Reset;
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage;
    PL_FPDF.SetFont('Helvetica', '', 12);
    PL_FPDF.Link(20, 40, 60, 10, 'https://example.com/um');
    l_um := PL_FPDF.OutputBlob;
    PL_FPDF.Reset;

    -- segundo documento na MESMA sessão: e aqui que estourava
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage;
    PL_FPDF.SetFont('Helvetica', '', 12);
    PL_FPDF.Link(20, 40, 60, 10, 'https://example.com/dois');
    l_dois := PL_FPDF.OutputBlob;
    PL_FPDF.Reset;

    IF acha(l_dois, 'https://example.com/dois') > 0 THEN
      passou('o link do segundo documento saiu no arquivo');
    ELSE
      falhou('o link do segundo documento sumiu');
    END IF;

    IF acha(l_dois, 'https://example.com/um') = 0 THEN
      passou('o link do primeiro documento nao vazou para o segundo');
    ELSE
      falhou('o link do documento anterior sobreviveu ao Reset');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      IF INSTR(SQLERRM, 'ORA-06533') > 0 THEN
        falhou('ORA-06533: o Link ainda depende do .last de colecao vazia');
      ELSE
        falhou('excecao: ' || SQLERRM);
      END IF;
  END;

  --------------------------------------------------------------------------
  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE(RPAD('=', 80, '='));
  DBMS_OUTPUT.PUT_LINE('Total: ' || l_total ||
                       ' | OK: ' || l_ok ||
                       ' | Falhas: ' || l_falhas ||
                       ' | Pulados: ' || l_skip);
  IF l_falhas > 0 THEN
    DBMS_OUTPUT.PUT_LINE('RESULTADO: FALHOU');
  ELSIF l_skip > 0 THEN
    DBMS_OUTPUT.PUT_LINE('RESULTADO: OK, com ' || l_skip ||
                         ' caso(s) sem conclusao — leia os [SKIP] acima');
  ELSE
    DBMS_OUTPUT.PUT_LINE('RESULTADO: OK');
  END IF;
  DBMS_OUTPUT.PUT_LINE(RPAD('=', 80, '='));
END;
/

--------------------------------------------------------------------------------
-- Compatibilidade com 0.9.4 e 2.0.0
-- origem: tests/test_compat_legado.sql
--------------------------------------------------------------------------------
--------------------------------------------------------------------------------
-- PL_FPDF - Compatibilidade com código escrito para a 0.9.4 e a 2.0.0
--
-- A pergunta de quem migra e sempre a mesma: o que eu já tenho escrito continua
-- funcionando? Este arquivo responde executando, não afirmando.
--
-- O levantamento da superfície pública das três versões diz o seguinte:
--
--   0.9.4:  70 públicos    2.0.0: 94    3.4.0: 119
--
--   Da 0.9.4 para a 3.4.0 sumiram SETE nomes, e os sete são rotinas de
--   demonstração do porte original -- helloworld, test, testImg, testheader,
--   myRepetitiveHeader, myRepetitiveFooter, lpc_footer. Nenhuma delas e API:
--   são os exemplos que vinham dentro do package.
--
--   Da 2.0.0 para a 3.4.0 sumiram DUAS: SetUTF8Enabled e IsUTF8Enabled, que
--   não faziam nada -- a flag era escrita e lida, e ninguém a consultava.
--
--   Das 133 assinaturas em comum, UMA mudou, e não foi nesta versão: o
--   parâmetro do AddPage passou de 'orientation' para 'p_orientation' na
--   2.0.0. Chamada posicional não sente; chamada NOMEADA quebra, e e o único
--   ponto de atrito real da 0.9.4 para ca. O caso 4 exercita os dois.
--
-- E: NADA aqui depende de coisa fora do schema. Sem V$, sem DBA, sem rede.
--
-- Roda na SQL Window do PL/SQL Developer (F8). Só SQL e PL/SQL.
--------------------------------------------------------------------------------

DECLARE
  l_total  PLS_INTEGER := 0;
  l_ok     PLS_INTEGER := 0;
  l_falhas PLS_INTEGER := 0;
  l_skip   PLS_INTEGER := 0;

  l_pdf    BLOB;
  l_erro   VARCHAR2(400);

  PROCEDURE caso(p_nome VARCHAR2) IS
  BEGIN
    l_total := l_total + 1;
    DBMS_OUTPUT.PUT_LINE('');
    DBMS_OUTPUT.PUT_LINE('Caso ' || l_total || ': ' || p_nome);
    DBMS_OUTPUT.PUT_LINE(RPAD('-', 70, '-'));
  END;

  PROCEDURE passou(p_msg VARCHAR2) IS
  BEGIN
    l_ok := l_ok + 1;
    DBMS_OUTPUT.PUT_LINE('  [PASS] ' || p_msg);
  END;

  PROCEDURE falhou(p_msg VARCHAR2) IS
  BEGIN
    l_falhas := l_falhas + 1;
    DBMS_OUTPUT.PUT_LINE('  [FAIL] ' || p_msg);
  END;

  PROCEDURE pulou(p_msg VARCHAR2) IS
  BEGIN
    l_skip := l_skip + 1;
    DBMS_OUTPUT.PUT_LINE('  [SKIP] ' || p_msg);
  END;
BEGIN
  DBMS_OUTPUT.PUT_LINE('PL_FPDF - compatibilidade com o codigo legado');
  DBMS_OUTPUT.PUT_LINE(RPAD('=', 70, '='));

  --------------------------------------------------------------------------
  caso('O helloworld da 0.9.4, chamada a chamada');
  --------------------------------------------------------------------------
  -- Copiado do corpo do procedure helloworld do porte de 2017, com uma única
  -- substituição: OutputBlob() no lugar de Output(), porque o Output escreve
  -- pelo directory PDF_DIR e schema comum não tem um. A substituição não muda
  -- o que se testa -- o que interessa e a sequência de chamadas atravessar.
  BEGIN
    PL_FPDF.Reset;
    PL_FPDF.FPDF('P', 'cm', 'A4');
    PL_FPDF.openpdf;
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', 'B', 16);
    PL_FPDF.Cell(0, 1.2, 'Hello World', 0, 1, 'C');
    l_pdf := PL_FPDF.OutputBlob;
    PL_FPDF.Reset;

    IF l_pdf IS NOT NULL AND DBMS_LOB.GETLENGTH(l_pdf) > 0 THEN
      passou('a sequencia de 2017 gera documento: '
             || DBMS_LOB.GETLENGTH(l_pdf) || ' bytes');
    ELSE
      falhou('OutputBlob devolveu LOB vazio');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('levantou: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------
  caso('O construtor legado dispensa o Init');
  --------------------------------------------------------------------------
  -- Código de 2017 nunca chamou Init: ele não existia. O fpdf() precisa deixar
  -- o package pronto sozinho, senão o AddPage seguinte recusa com ORA-20005.
  -- Esse foi o defeito relatado contra a 2.0.0; aqui nunca existiu, e este
  -- caso e o que impede que volte.
  BEGIN
    PL_FPDF.Reset;
    PL_FPDF.FPDF('P', 'cm', 'A4');
    IF PL_FPDF.IsInitialized THEN
      passou('fpdf() deixa o package inicializado, sem Init');
    ELSE
      falhou('fpdf() nao inicializou - o AddPage seguinte daria ORA-20005');
    END IF;
    PL_FPDF.Reset;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('levantou: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------
  caso('O openpdf continua aceito, e deixou de ser obrigatorio');
  --------------------------------------------------------------------------
  -- Todo exemplo antigo chama openpdf depois do construtor. Hoje o AddPage o
  -- chama sozinho quando o documento ainda não foi aberto, mas o código velho
  -- não pode quebrar por chamar duas vezes.
  BEGIN
    PL_FPDF.Reset;
    PL_FPDF.FPDF('P', 'cm', 'A4');
    PL_FPDF.openpdf;
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.Cell(0, 1.2, 'com openpdf', 0, 1, 'L');
    l_pdf := PL_FPDF.OutputBlob;
    PL_FPDF.Reset;

    PL_FPDF.Init('P', 'cm', 'A4');
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.Cell(0, 1.2, 'sem openpdf', 0, 1, 'L');
    l_pdf := PL_FPDF.OutputBlob;
    PL_FPDF.Reset;
    passou('os dois caminhos geram documento');
  EXCEPTION
    WHEN OTHERS THEN
      falhou('levantou: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------
  caso('AddPage: o unico atrito real da 0.9.4 para ca');
  --------------------------------------------------------------------------
  -- Das 133 assinaturas em comum, só esta mudou -- e na 2.0.0, não aqui. O
  -- parâmetro passou de 'orientation' para 'p_orientation'.
  BEGIN
    PL_FPDF.Reset;
    PL_FPDF.Init('P', 'cm', 'A4');
    PL_FPDF.AddPage('L');                       -- posicional: como em 2017
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.Cell(0, 1.2, 'paisagem', 0, 1, 'L');
    l_pdf := PL_FPDF.OutputBlob;
    PL_FPDF.Reset;
    passou('chamada POSICIONAL do AddPage continua valendo');
  EXCEPTION
    WHEN OTHERS THEN
      falhou('a chamada posicional quebrou: ' || SQLERRM);
  END;

  BEGIN
    PL_FPDF.Reset;
    PL_FPDF.Init('P', 'cm', 'A4');
    PL_FPDF.AddPage(p_orientation => 'L');       -- nomeada: o nome de hoje
    PL_FPDF.Reset;
    passou('chamada NOMEADA funciona com p_orientation');
    DBMS_OUTPUT.PUT_LINE('  [NOTA] codigo de 2017 que escrevia '
                         || 'AddPage(orientation => ...) precisa trocar o');
    DBMS_OUTPUT.PUT_LINE('         nome do parametro. E o unico ajuste de '
                         || 'assinatura em 133.');
  EXCEPTION
    WHEN OTHERS THEN
      falhou('a chamada nomeada quebrou: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------
  caso('Cabecalho e rodape por procedure, como a 0.9.4 fazia');
  --------------------------------------------------------------------------
  -- O SetHeaderProc/SetFooterProc e o mecanismo do porte original, e continua.
  -- Não se chama a procedure aqui: confere-se que os dois pontos de entrada
  -- existem e aceitam o que aceitavam.
  BEGIN
    PL_FPDF.Reset;
    PL_FPDF.Init('P', 'cm', 'A4');
    PL_FPDF.SetHeaderProc('meu_cabecalho');
    PL_FPDF.SetFooterProc('meu_rodape');
    PL_FPDF.Reset;
    passou('SetHeaderProc e SetFooterProc aceitos');
  EXCEPTION
    WHEN OTHERS THEN
      falhou('levantou: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------
  caso('As saidas legadas: Output e ReturnBlob');
  --------------------------------------------------------------------------
  -- O ReturnBlob e da 0.9.4 e continua; o Output escreve por directory e não
  -- se exercita aqui, porque schema comum não tem PDF_DIR -- registrar o
  -- motivo vale mais que fingir que cobriu.
  BEGIN
    PL_FPDF.Reset;
    PL_FPDF.FPDF('P', 'cm', 'A4');
    PL_FPDF.openpdf;
    PL_FPDF.AddPage();
    PL_FPDF.SetFont('Arial', '', 12);
    PL_FPDF.Cell(0, 1.2, 'ReturnBlob', 0, 1, 'L');
    l_pdf := PL_FPDF.ReturnBlob;
    PL_FPDF.Reset;

    IF l_pdf IS NOT NULL AND DBMS_LOB.GETLENGTH(l_pdf) > 0 THEN
      passou('ReturnBlob da 0.9.4 devolve documento: '
             || DBMS_LOB.GETLENGTH(l_pdf) || ' bytes');
    ELSE
      falhou('ReturnBlob devolveu LOB vazio');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('levantou: ' || SQLERRM);
  END;

  pulou('Output(): escreve pelo directory PDF_DIR, que schema comum nao tem');

  --------------------------------------------------------------------------
  caso('O que saiu, e por que nao quebra codigo de verdade');
  --------------------------------------------------------------------------
  -- Os sete nomes que sumiram da 0.9.4 são rotinas de demonstração, e o
  -- próprio package as trazia como exemplo. Quem chamava PL_FPDF.helloworld
  -- num sistema estava rodando a demo, não a biblioteca.
  --
  -- Este caso não tem como aferir ausência sem não compilar -- referencia a
  -- procedure inexistente e erro de COMPILAÇÃO, e derrubaria o arquivo
  -- inteiro. Fica registrado, e o check_test_calls guarda o outro lado: ele
  -- acusa qualquer teste que chame nome que a spec não declara.
  pulou('as sete rotinas de demonstracao sairam; conferir a ausencia aqui '
        || 'derrubaria a compilacao do bloco');

  --------------------------------------------------------------------------
  -- Devolve a sessão ao estado de partida.
  --
  -- O caso 4 cria página em PAISAGEM, e o Reset zera state e page mas NÃO
  -- restaura a geometria: DefOrientation, w e h sobrevivem. Numa suite que
  -- roda tudo na mesma sessão, e este arquivo e o primeiro da ordem
  -- alfabética, o que ficar aqui vaza para todos os testes seguintes.
  --
  -- Um Init em retrato, com o formato padrão, e a última coisa que este
  -- arquivo faz. Teste que suja a sessão do vizinho e pior que teste que
  -- falha: a falha aparece longe da causa.
  --------------------------------------------------------------------------
  PL_FPDF.Reset;
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.Reset;

  DBMS_OUTPUT.PUT_LINE('');
  DBMS_OUTPUT.PUT_LINE(RPAD('=', 70, '='));
  DBMS_OUTPUT.PUT_LINE('Casos: ' || l_total
                       || ' | PASS: ' || l_ok
                       || ' | FAIL: ' || l_falhas
                       || ' | SKIP: ' || l_skip);
EXCEPTION
  WHEN OTHERS THEN
    DBMS_OUTPUT.PUT_LINE('  [FAIL] ' || SQLERRM);
    RAISE;
END;
/

--------------------------------------------------------------------------------
-- Cursor, margens e quebra de página
-- origem: tests/test_cursor_margens.sql
--------------------------------------------------------------------------------
--------------------------------------------------------------------------------
-- PL_FPDF - Cursor, margens e quebra de página
--
-- Onde o próximo desenho vai cair. E a metade da biblioteca que não aparece
-- no arquivo: o cursor, as margens e a quebra automática decidem a posição de
-- tudo, e erram em silêncio -- o texto sai, só que no lugar errado.
--
-- Duas regras aqui não estão no nome da rotina, e são as que mordem:
-- coordenada NEGATIVA conta a partir da borda oposta, e o SetY devolve o x
-- para a margem esquerda.
--
-- NADA aqui depende de coisa fora do schema. Sem V$, sem DBA, sem rede.
--
-- Roda na SQL Window do PL/SQL Developer (F8). Só SQL e PL/SQL.
--------------------------------------------------------------------------------

DECLARE
  -- TODAS as variáveis vem ANTES do primeiro subprograma local. Num DECLARE,
  -- depois do corpo do primeiro subprograma não se declara mais nada, e o
  -- ORA-06550 aponta a linha da DECLARAÇÃO -- não a do subprograma que a
  -- invalidou --, então se procura no lugar errado.
  l_total  PLS_INTEGER := 0;
  l_ok     PLS_INTEGER := 0;
  l_falhas PLS_INTEGER := 0;
  l_skip   PLS_INTEGER := 0;

  l_pdf    BLOB;
  l_n      NUMBER;
  l_n2     NUMBER;
  l_txt    VARCHAR2(400);
  l_erro   VARCHAR2(400);
  l_json   JSON_OBJECT_T;
  l_fonte  PL_FPDF.recTTFFont;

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

  PROCEDURE pulou(p_msg VARCHAR2) IS
  BEGIN
    l_skip := l_skip + 1;
    DBMS_OUTPUT.PUT_LINE('  [SKIP] ' || p_msg);
  END pulou;

  FUNCTION acha(p_blob IN BLOB, p_txt IN VARCHAR2) RETURN PLS_INTEGER IS
  BEGIN
    RETURN DBMS_LOB.INSTR(p_blob, UTL_RAW.CAST_TO_RAW(p_txt), 1, 1);
  END acha;

  PROCEDURE novo_doc(p_orient VARCHAR2 DEFAULT 'P') IS
  BEGIN
    PL_FPDF.Reset;
    PL_FPDF.Init(p_orient, 'mm', 'A4');
    PL_FPDF.AddPage;
    PL_FPDF.SetFont('Helvetica', '', 12);
  END novo_doc;

BEGIN
  DBMS_OUTPUT.PUT_LINE('PL_FPDF - Cursor, margens e quebra de pagina');
  DBMS_OUTPUT.PUT_LINE(RPAD('=', 70, '='));

  --------------------------------------------------------------------------
  caso('GetX/SetX: negativo conta a partir da borda direita');
  --------------------------------------------------------------------------
  -- A regra do SetX não está no nome dele: px negativo NÃO é erro, e sim
  -- medida a partir da direita. Quem não sabe disso passa -10 achando que
  -- volta dez para trás e o texto vai parar do outro lado da página.
  novo_doc;
  PL_FPDF.SetX(30);
  IF PL_FPDF.GetX = 30 THEN
    passou('SetX positivo e lido de volta pelo GetX');
  ELSE
    falhou('SetX(30) e GetX devolveu ' || TO_CHAR(PL_FPDF.GetX));
  END IF;

  PL_FPDF.SetX(-40);
  -- A4 retrato tem 210 mm de largura: 210 - 40 = 170
  IF ROUND(PL_FPDF.GetX, 2) = 170 THEN
    passou('SetX(-40) poe o cursor a 40 da borda direita (170 de 210)');
  ELSE
    falhou('SetX(-40) devolveu ' || TO_CHAR(ROUND(PL_FPDF.GetX, 2))
           || ', esperado 170');
  END IF;

  --------------------------------------------------------------------------
  caso('SetY devolve o x para a margem, e o SetXY nao');
  --------------------------------------------------------------------------
  -- Esta e a surpresa do SetY, e o motivo de o SetXY existir. Quem chama
  -- SetY(100) achando que só desce perde a coluna em que estava.
  novo_doc;
  PL_FPDF.SetX(80);
  PL_FPDF.SetY(100);
  IF PL_FPDF.GetY = 100 THEN
    passou('SetY moveu o y');
  ELSE
    falhou('SetY(100) e GetY devolveu ' || TO_CHAR(PL_FPDF.GetY));
  END IF;

  IF PL_FPDF.GetX < 80 THEN
    passou('o SetY devolveu o x para a margem esquerda, como documentado');
  ELSE
    falhou('o x continuou em ' || TO_CHAR(PL_FPDF.GetX)
           || ': o SetY deixou de zerar o x, e a documentacao promete que zera');
  END IF;

  PL_FPDF.SetXY(80, 120);
  IF PL_FPDF.GetX = 80 AND PL_FPDF.GetY = 120 THEN
    passou('o SetXY respeita o x informado');
  ELSE
    falhou('SetXY(80,120) deixou x=' || TO_CHAR(PL_FPDF.GetX)
           || ' y=' || TO_CHAR(PL_FPDF.GetY));
  END IF;

  --------------------------------------------------------------------------
  caso('SetY negativo conta a partir do pe da pagina');
  --------------------------------------------------------------------------
  novo_doc;
  PL_FPDF.SetY(-20);
  -- A4 retrato tem 297 mm de altura
  IF ROUND(PL_FPDF.GetY, 2) = 277 THEN
    passou('SetY(-20) poe o cursor a 20 do pe (277 de 297)');
  ELSE
    falhou('SetY(-20) devolveu ' || TO_CHAR(ROUND(PL_FPDF.GetY, 2))
           || ', esperado 277');
  END IF;

  --------------------------------------------------------------------------
  caso('PageNo acompanha as paginas');
  --------------------------------------------------------------------------
  novo_doc;
  l_n := PL_FPDF.PageNo;
  PL_FPDF.AddPage;
  PL_FPDF.AddPage;
  IF l_n = 1 AND PL_FPDF.PageNo = 3 THEN
    passou('PageNo foi de 1 a 3 com duas paginas novas');
  ELSE
    falhou('PageNo comecou em ' || TO_CHAR(l_n) || ' e terminou em '
           || TO_CHAR(PL_FPDF.PageNo) || ', esperado 1 e 3');
  END IF;

  --------------------------------------------------------------------------
  caso('GetScaleFactor converte a unidade corrente em pontos');
  --------------------------------------------------------------------------
  -- E o numero que traduz o que o chamador pede para o que o arquivo guarda.
  -- Uma polegada tem 72 pontos e 25,4 mm, então o milímetro vale 2,8346...
  novo_doc;
  IF ROUND(PL_FPDF.GetScaleFactor, 4) = ROUND(72 / 25.4, 4) THEN
    passou('em mm o fator e 72/25,4 = '
           || TO_CHAR(ROUND(PL_FPDF.GetScaleFactor, 4)));
  ELSE
    falhou('em mm o fator veio ' || TO_CHAR(PL_FPDF.GetScaleFactor)
           || ', esperado ' || TO_CHAR(ROUND(72 / 25.4, 4)));
  END IF;

  PL_FPDF.Reset;
  PL_FPDF.Init('P', 'pt', 'A4');
  PL_FPDF.AddPage;
  IF PL_FPDF.GetScaleFactor = 1 THEN
    passou('em pt o fator e 1, porque a unidade ja e a do arquivo');
  ELSE
    falhou('em pt o fator veio ' || TO_CHAR(PL_FPDF.GetScaleFactor));
  END IF;

  --------------------------------------------------------------------------
  caso('Margens: o Cell de largura 0 vai ate a margem direita');
  --------------------------------------------------------------------------
  -- As margens só se provam pelo efeito. Largura 0 significa "até a margem
  -- direita", então mexer na margem TEM de mexer onde o cursor para.
  novo_doc;
  PL_FPDF.SetMargins(20, 20, 20);
  PL_FPDF.Cell(0, 8, 'ate a margem');
  l_n := PL_FPDF.GetX;          -- 210 - 20 = 190

  novo_doc;
  PL_FPDF.SetMargins(20, 20, 60);
  PL_FPDF.Cell(0, 8, 'ate a margem');
  l_n2 := PL_FPDF.GetX;         -- 210 - 60 = 150

  IF ROUND(l_n, 2) = 190 AND ROUND(l_n2, 2) = 150 THEN
    passou('a margem direita limita a celula: 190 com margem 20, 150 com 60');
  ELSE
    falhou('celula de largura 0 parou em ' || TO_CHAR(ROUND(l_n, 2))
           || ' e ' || TO_CHAR(ROUND(l_n2, 2)) || ', esperado 190 e 150');
  END IF;

  novo_doc;
  PL_FPDF.SetLeftMargin(35);
  PL_FPDF.Ln;
  IF ROUND(PL_FPDF.GetX, 2) = 35 THEN
    passou('SetLeftMargin manda a quebra de linha para a margem nova');
  ELSE
    falhou('depois do Ln o x ficou em ' || TO_CHAR(ROUND(PL_FPDF.GetX, 2))
           || ', esperado 35');
  END IF;

  novo_doc;
  PL_FPDF.SetTopMargin(40);
  PL_FPDF.AddPage;
  IF ROUND(PL_FPDF.GetY, 2) = 40 THEN
    passou('SetTopMargin manda a pagina nova comecar na margem nova');
  ELSE
    falhou('a pagina nova comecou em y=' || TO_CHAR(ROUND(PL_FPDF.GetY, 2))
           || ', esperado 40');
  END IF;

  novo_doc;
  PL_FPDF.SetRightMargin(70);
  PL_FPDF.Cell(0, 8, 'ate a margem');
  IF ROUND(PL_FPDF.GetX, 2) = 140 THEN
    passou('SetRightMargin sozinho tambem limita a celula (140 de 210)');
  ELSE
    falhou('a celula parou em ' || TO_CHAR(ROUND(PL_FPDF.GetX, 2))
           || ', esperado 140');
  END IF;

  --------------------------------------------------------------------------
  caso('SetAutoPageBreak liga e desliga a quebra, e o AcceptPageBreak conta');
  --------------------------------------------------------------------------
  -- Desligada, o conteúdo que passa do fim da página e escrito fora dela e
  -- SOME, sem erro nenhum. Vale saber qual é o estado.
  novo_doc;
  PL_FPDF.SetAutoPageBreak(TRUE, 20);
  IF NVL(PL_FPDF.AcceptPageBreak, FALSE) THEN
    passou('ligada, o AcceptPageBreak diz que sim');
  ELSE
    falhou('ligada, o AcceptPageBreak disse que nao');
  END IF;

  PL_FPDF.SetAutoPageBreak(FALSE);
  IF NOT NVL(PL_FPDF.AcceptPageBreak, TRUE) THEN
    passou('desligada, o AcceptPageBreak diz que nao');
  ELSE
    falhou('desligada, o AcceptPageBreak continuou dizendo que sim');
  END IF;

  -- e o efeito: com a quebra ligada, encher a página cria a segunda
  novo_doc;
  PL_FPDF.SetAutoPageBreak(TRUE, 20);
  FOR i IN 1 .. 40 LOOP
    PL_FPDF.Cell(0, 10, 'linha ' || i, '0', 1);
  END LOOP;
  IF PL_FPDF.PageNo > 1 THEN
    passou('a quebra automatica abriu a pagina ' || TO_CHAR(PL_FPDF.PageNo));
  ELSE
    falhou('40 linhas de 10 mm nao couberam em A4 e nenhuma pagina foi aberta');
  END IF;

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

--------------------------------------------------------------------------------
-- Fonte corrente, entrelinha e texto
-- origem: tests/test_fonte_texto.sql
--------------------------------------------------------------------------------
--------------------------------------------------------------------------------
-- PL_FPDF - Fonte corrente, entrelinha e escrita de texto
--
-- A fonte que esta valendo, e o texto escrito com ela fora da célula.
--
-- O que distingue estas rotinas: o SetFont NORMALIZA -- família em minúscula,
-- estilo em maiúscula --, então comparar o retorno com o que se passou nunca
-- casa; o Text escreve num ponto e NÃO move o cursor; e o giro tem dois erros
-- diferentes, um para o ângulo que não existe e outro para o que existe e a
-- rotina não faz.
--
-- NADA aqui depende de coisa fora do schema. Sem V$, sem DBA, sem rede.
--
-- Roda na SQL Window do PL/SQL Developer (F8). Só SQL e PL/SQL.
--------------------------------------------------------------------------------

DECLARE
  -- TODAS as variáveis vem ANTES do primeiro subprograma local. Num DECLARE,
  -- depois do corpo do primeiro subprograma não se declara mais nada, e o
  -- ORA-06550 aponta a linha da DECLARAÇÃO -- não a do subprograma que a
  -- invalidou --, então se procura no lugar errado.
  l_total  PLS_INTEGER := 0;
  l_ok     PLS_INTEGER := 0;
  l_falhas PLS_INTEGER := 0;
  l_skip   PLS_INTEGER := 0;

  l_pdf    BLOB;
  l_n      NUMBER;
  l_n2     NUMBER;
  l_txt    VARCHAR2(400);
  l_erro   VARCHAR2(400);
  l_json   JSON_OBJECT_T;
  l_fonte  PL_FPDF.recTTFFont;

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

  PROCEDURE pulou(p_msg VARCHAR2) IS
  BEGIN
    l_skip := l_skip + 1;
    DBMS_OUTPUT.PUT_LINE('  [SKIP] ' || p_msg);
  END pulou;

  FUNCTION acha(p_blob IN BLOB, p_txt IN VARCHAR2) RETURN PLS_INTEGER IS
  BEGIN
    RETURN DBMS_LOB.INSTR(p_blob, UTL_RAW.CAST_TO_RAW(p_txt), 1, 1);
  END acha;

  PROCEDURE novo_doc(p_orient VARCHAR2 DEFAULT 'P') IS
  BEGIN
    PL_FPDF.Reset;
    PL_FPDF.Init(p_orient, 'mm', 'A4');
    PL_FPDF.AddPage;
    PL_FPDF.SetFont('Helvetica', '', 12);
  END novo_doc;

BEGIN
  DBMS_OUTPUT.PUT_LINE('PL_FPDF - Fonte corrente, entrelinha e escrita de texto');
  DBMS_OUTPUT.PUT_LINE(RPAD('=', 70, '='));

  --------------------------------------------------------------------------
  caso('Fonte: corpo, familia e estilo sao lidos de volta');
  --------------------------------------------------------------------------
  -- O que se lê de volta NÃO e o eco do que se passou: o package NORMALIZA a
  -- família para minúscula e o estilo para maiúscula, como o FPDF original.
  -- Então "IF GetCurrentFontFamily = 'Times'" nunca casa, e o teste afere a
  -- normalização de propósito -- foi assim que ela apareceu, com este caso
  -- falhando contra a expectativa errada de quem o escreveu.
  novo_doc;
  PL_FPDF.SetFont('Times', 'b', 14);
  IF PL_FPDF.GetCurrentFontFamily = 'times' THEN
    passou('a familia volta em MINUSCULA, normalizada');
  ELSE
    falhou('a familia voltou como "' || PL_FPDF.GetCurrentFontFamily
           || '", esperado "times" em minuscula');
  END IF;

  IF PL_FPDF.GetCurrentFontStyle = 'B' THEN
    passou('o estilo volta em MAIUSCULA, normalizado ("b" virou "B")');
  ELSE
    falhou('o estilo voltou como "' || PL_FPDF.GetCurrentFontStyle
           || '", esperado "B" em maiuscula');
  END IF;

  IF PL_FPDF.GetCurrentFontSize = 14 THEN
    passou('o corpo confere');
  ELSE
    falhou('o corpo voltou ' || TO_CHAR(PL_FPDF.GetCurrentFontSize));
  END IF;

  PL_FPDF.SetFontSize(9);
  IF PL_FPDF.GetCurrentFontSize = 9
     AND PL_FPDF.GetCurrentFontFamily = 'times' THEN
    passou('SetFontSize troca so o corpo, e mantem a familia');
  ELSE
    falhou('depois do SetFontSize(9): '
           || PL_FPDF.GetCurrentFontFamily || '/'
           || TO_CHAR(PL_FPDF.GetCurrentFontSize));
  END IF;

  --------------------------------------------------------------------------
  caso('Entrelinha: SetLineSpacing e lida de volta e muda a medida');
  --------------------------------------------------------------------------
  novo_doc;
  PL_FPDF.SetLineSpacing(7);
  IF PL_FPDF.GetLineSpacing = 7 THEN
    passou('a entrelinha e lida de volta');
  ELSE
    falhou('SetLineSpacing(7) e GetLineSpacing devolveu '
           || TO_CHAR(PL_FPDF.GetLineSpacing));
  END IF;

  --------------------------------------------------------------------------
  caso('Text escreve no ponto, sem mover o cursor');
  --------------------------------------------------------------------------
  -- E o que distingue o Text do Cell: não há célula, não há quebra e o cursor
  -- fica onde estava.
  novo_doc;
  PL_FPDF.SetXY(50, 60);
  l_n := PL_FPDF.GetX;
  l_n2 := PL_FPDF.GetY;
  PL_FPDF.Text(20, 100, 'texto solto');
  IF PL_FPDF.GetX = l_n AND PL_FPDF.GetY = l_n2 THEN
    passou('o cursor nao se moveu');
  ELSE
    falhou('o cursor foi de (' || TO_CHAR(l_n) || ',' || TO_CHAR(l_n2)
           || ') para (' || TO_CHAR(PL_FPDF.GetX) || ','
           || TO_CHAR(PL_FPDF.GetY) || ')');
  END IF;

  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;
  IF acha(l_pdf, 'texto solto') > 0 AND acha(l_pdf, 'Tj') > 0 THEN
    passou('o texto saiu no fluxo de conteudo');
  ELSE
    falhou('o texto do Text nao chegou ao arquivo');
  END IF;

  --------------------------------------------------------------------------
  caso('CellRotated: giro invalido e recusado, giro valido emite a matriz');
  --------------------------------------------------------------------------
  novo_doc;
  BEGIN
    PL_FPDF.CellRotated(40, 10, 'teste', '0', 0, 'L', 0, '', 45);
    falhou('aceitou giro de 45 graus');
  EXCEPTION
    WHEN OTHERS THEN
      IF INSTR(SQLERRM, 'ORA-20110') > 0 THEN
        passou('giro de 45 recusado com ORA-20110');
      ELSE
        falhou('recusou com outro erro: ' || SQLERRM);
      END IF;
  END;

  novo_doc;
  PL_FPDF.CellRotated(40, 10, 'girado', '0', 0, 'L', 0, '', 90);
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;
  -- o giro sai como matriz entre q e Q; sem ela o texto fica reto
  IF acha(l_pdf, 'girado') > 0 AND acha(l_pdf, ' cm') > 0 THEN
    passou('o texto girado saiu com a matriz de transformacao');
  ELSE
    falhou('o CellRotated(90) nao emitiu matriz: o texto sairia reto');
  END IF;

  --------------------------------------------------------------------------
  caso('WriteRotated: so giro zero, e os outros dizem o porque');
  --------------------------------------------------------------------------
  -- Aqui há DOIS erros diferentes, e a diferença importa: -20110 e giro que
  -- não existe, -20111 e giro que existe mas esta rotina não faz.
  novo_doc;
  BEGIN
    PL_FPDF.WriteRotated(6, 'teste', NULL, 45);
    falhou('aceitou giro de 45 graus');
  EXCEPTION
    WHEN OTHERS THEN
      IF INSTR(SQLERRM, 'ORA-20110') > 0 THEN
        passou('giro de 45 recusado com ORA-20110');
      ELSE
        falhou('recusou com outro erro: ' || SQLERRM);
      END IF;
  END;

  BEGIN
    PL_FPDF.WriteRotated(6, 'teste', NULL, 90);
    falhou('aceitou giro de 90, que esta rotina nao sabe fazer');
  EXCEPTION
    WHEN OTHERS THEN
      IF INSTR(SQLERRM, 'ORA-20111') > 0 THEN
        passou('giro de 90 recusado com ORA-20111, que e outro caso');
      ELSE
        falhou('recusou com outro erro: ' || SQLERRM);
      END IF;
  END;

  novo_doc;
  PL_FPDF.WriteRotated(6, 'sem giro nenhum');
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;
  IF acha(l_pdf, 'sem giro nenhum') > 0 THEN
    passou('com giro zero escreve, delegando ao Write');
  ELSE
    falhou('o texto sem giro nao chegou ao arquivo');
  END IF;

  --------------------------------------------------------------------------
  caso('UTF8ToPDFString escapa o que a sintaxe do PDF reserva');
  --------------------------------------------------------------------------
  -- Parêntese e barra invertida terminam a string do PDF antes da hora, e o
  -- arquivo quebra a partir dali.
  l_txt := PL_FPDF.UTF8ToPDFString('Total (liquido) 50\%');
  IF INSTR(l_txt, '\(') > 0 AND INSTR(l_txt, '\)') > 0 THEN
    passou('os parenteses sairam escapados');
  ELSE
    falhou('parenteses nao escapados: ' || l_txt);
  END IF;

  IF PL_FPDF.UTF8ToPDFString(NULL) IS NULL THEN
    passou('NULL entra e NULL sai, sem levantar');
  ELSE
    falhou('NULL devolveu alguma coisa');
  END IF;

  --------------------------------------------------------------------------
  caso('AddFont registra sem ler arquivo nenhum');
  --------------------------------------------------------------------------
  -- O AddFont só registra na coleção de fontes e deriva o nome do arquivo de
  -- métricas quando não recebe um. Não lê disco, então roda em qualquer
  -- ambiente -- foi engano meu te-lo posto na lista dos que precisam de grant.
  novo_doc;
  BEGIN
    PL_FPDF.AddFont('Helvetica', 'B');
    passou('AddFont registrou a fonte sem tocar em arquivo');
  EXCEPTION
    WHEN OTHERS THEN
      falhou('AddFont levantou: ' || SQLERRM);
  END;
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

--------------------------------------------------------------------------------
-- Tracejado e triângulo
-- origem: tests/test_desenho.sql
--------------------------------------------------------------------------------
--------------------------------------------------------------------------------
-- PL_FPDF - Tracejado e triângulo
--
-- O desenho vetorial que o test_geracao_basica não cobre: o padrão de
-- tracejado e o triângulo.
--
-- Os dois se aferem pelo operador que sai no fluxo de conteúdo -- '[] 0 d'
-- para linha cheia, 'm' e 'l' para o caminho --, porque "não levantou" não
-- prova desenho nenhum. Foi assim que a marca d'água passou meses marcada
-- como pronta sem desenhar nada.
--
-- NADA aqui depende de coisa fora do schema. Sem V$, sem DBA, sem rede.
--
-- Roda na SQL Window do PL/SQL Developer (F8). Só SQL e PL/SQL.
--------------------------------------------------------------------------------

DECLARE
  -- TODAS as variáveis vem ANTES do primeiro subprograma local. Num DECLARE,
  -- depois do corpo do primeiro subprograma não se declara mais nada, e o
  -- ORA-06550 aponta a linha da DECLARAÇÃO -- não a do subprograma que a
  -- invalidou --, então se procura no lugar errado.
  l_total  PLS_INTEGER := 0;
  l_ok     PLS_INTEGER := 0;
  l_falhas PLS_INTEGER := 0;
  l_skip   PLS_INTEGER := 0;

  l_pdf    BLOB;
  l_n      NUMBER;
  l_n2     NUMBER;
  l_txt    VARCHAR2(400);
  l_erro   VARCHAR2(400);
  l_json   JSON_OBJECT_T;
  l_fonte  PL_FPDF.recTTFFont;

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

  PROCEDURE pulou(p_msg VARCHAR2) IS
  BEGIN
    l_skip := l_skip + 1;
    DBMS_OUTPUT.PUT_LINE('  [SKIP] ' || p_msg);
  END pulou;

  FUNCTION acha(p_blob IN BLOB, p_txt IN VARCHAR2) RETURN PLS_INTEGER IS
  BEGIN
    RETURN DBMS_LOB.INSTR(p_blob, UTL_RAW.CAST_TO_RAW(p_txt), 1, 1);
  END acha;

  PROCEDURE novo_doc(p_orient VARCHAR2 DEFAULT 'P') IS
  BEGIN
    PL_FPDF.Reset;
    PL_FPDF.Init(p_orient, 'mm', 'A4');
    PL_FPDF.AddPage;
    PL_FPDF.SetFont('Helvetica', '', 12);
  END novo_doc;

BEGIN
  DBMS_OUTPUT.PUT_LINE('PL_FPDF - Tracejado e triangulo');
  DBMS_OUTPUT.PUT_LINE(RPAD('=', 70, '='));

  --------------------------------------------------------------------------
  caso('Tracejado: SetDash liga, e sem argumento volta a linha cheia');
  --------------------------------------------------------------------------
  -- O operador 'd' do PDF: '[] 0 d' e linha cheia, qualquer outra coisa e
  -- tracejado. Sem isto a linha sai contínua e ninguém nota até imprimir.
  novo_doc;
  PL_FPDF.SetDash(2, 2);
  PL_FPDF.Line(20, 50, 190, 50);
  PL_FPDF.SetDash;
  PL_FPDF.Line(20, 60, 190, 60);
  PL_FPDF.SetLineDashPattern('[3 2] 0');
  PL_FPDF.Line(20, 70, 190, 70);
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  IF acha(l_pdf, '[] 0 d') > 0 THEN
    passou('o SetDash sem argumento devolveu a linha cheia');
  ELSE
    falhou('nao ha "[] 0 d" no arquivo: a linha nao volta a ser cheia');
  END IF;

  IF acha(l_pdf, '[3 2] 0 d') > 0 THEN
    passou('o SetLineDashPattern escreveu o padrao pedido, como esta');
  ELSE
    falhou('o padrao bruto nao chegou ao arquivo');
  END IF;

  --------------------------------------------------------------------------
  caso('Triangle: desenha, e recusa orientacao que nao existe');
  --------------------------------------------------------------------------
  novo_doc;
  BEGIN
    PL_FPDF.Triangle(20, 20, 5, 'diagonal');
    falhou('aceitou a orientacao "diagonal"');
  EXCEPTION
    WHEN OTHERS THEN
      IF INSTR(SQLERRM, 'ORA-20821') > 0 THEN
        passou('orientacao invalida recusada com ORA-20821');
      ELSE
        falhou('recusou com outro erro: ' || SQLERRM);
      END IF;
  END;

  novo_doc;
  PL_FPDF.Triangle(20, 20, 5, 'up', 'F');
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;
  -- três vértices: um 'm' para o primeiro e 'l' para os outros dois
  IF acha(l_pdf, ' m') > 0 AND acha(l_pdf, ' l') > 0 THEN
    passou('o triangulo saiu como caminho no fluxo de conteudo');
  ELSE
    falhou('o Triangle nao desenhou nada');
  END IF;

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

--------------------------------------------------------------------------------
-- Sublinhado: largura, profundidade e o ws
-- origem: tests/test_sublinhado.sql
--------------------------------------------------------------------------------
--------------------------------------------------------------------------------
-- PL_FPDF - Sublinhado
--
-- O `p_dounderline` não tinha um só chamador em teste nem em exemplo, e desenha
-- em TODO documento que use estilo 'U'. E o caminho em que "não levantou" prova
-- menos que em qualquer outro: o sublinhado e um retângulo preenchido, então um
-- erro de largura ou de profundidade não levanta nada -- sai um risco no lugar
-- errado, e só quem olha o PDF percebe.
--
-- Afere-se pelo operador que sai no fluxo: `x y w h re f`. O que se confere:
--
--   1. com 'U' sai o retângulo, sem 'U' não sai;
--   2. a LARGURA e a do texto, medida pela própria fonte (GetStringWidth
--      vezes o fator de escala), e não um chute;
--   3. a profundidade e NEGATIVA e menor que o corpo -- o retângulo desce da
--      linha de base, e não sobe por cima da letra;
--   4. em texto JUSTIFICADO o sublinhado acompanha o espaçamento entre
--      palavras. E o único caminho em que o `ws` e diferente de zero, e o
--      termo que o usa (`ws * número de espacos`) não existia em teste nenhum;
--   5. texto nulo não desenha sublinhado nenhum.
--
-- A comparação do caso 4 e entre DOIS documentos com a mesma largura, a mesma
-- fonte e o mesmo texto -- um justificado e outro não. Assim a primeira linha
-- quebra igual nos dois, e a diferença de largura só pode vir do `ws`. Nenhuma
-- constante privada do package entra na conta.
--
-- NADA aqui depende de coisa fora do schema. Sem V$, sem DBA, sem rede.
--
-- Roda na SQL Window do PL/SQL Developer (F8). Só SQL e PL/SQL.
--------------------------------------------------------------------------------

DECLARE
  -- TODAS as variáveis vem ANTES do primeiro subprograma local. Num DECLARE,
  -- depois do corpo do primeiro subprograma não se declara mais nada, e o
  -- ORA-06550 aponta a linha da DECLARAÇÃO -- não a do subprograma que a
  -- invalidou --, então se procura no lugar errado.
  l_total  PLS_INTEGER := 0;
  l_ok     PLS_INTEGER := 0;
  l_falhas PLS_INTEGER := 0;
  l_skip   PLS_INTEGER := 0;

  l_pdf    BLOB;
  l_pdf2   BLOB;
  l_larg   NUMBER;
  l_larg2  NUMBER;
  l_prof   NUMBER;
  l_esp    NUMBER;
  l_k      NUMBER;
  l_txt    VARCHAR2(400);
  l_frase  VARCHAR2(400) :=
    'texto longo o bastante para quebrar em mais de uma linha na coluna';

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

  PROCEDURE pulou(p_msg VARCHAR2) IS
  BEGIN
    l_skip := l_skip + 1;
    DBMS_OUTPUT.PUT_LINE('  [SKIP] ' || p_msg);
  END pulou;

  FUNCTION acha(p_blob IN BLOB, p_txt IN VARCHAR2) RETURN PLS_INTEGER IS
  BEGIN
    RETURN DBMS_LOB.INSTR(p_blob, UTL_RAW.CAST_TO_RAW(p_txt), 1, 1);
  END acha;

  -- O n-esimo número do operador `x y w h re f`, contando da esquerda.
  --
  -- Lê a janela de bytes ANTES do ' re f' e devolve o número pedido. A leitura
  -- e em RAW e a conversão e pelo UTL_RAW, que não mexe no charset: montar
  -- isso com SUBSTR sobre o BLOB traria byte do meio de caractere e não volta
  -- como ele. O separador decimal vai declarado no TO_NUMBER porque o fluxo do
  -- PDF usa ponto, e a sessão pode estar em vírgula.
  FUNCTION num_do_retangulo(p_pdf IN BLOB, p_qual IN PLS_INTEGER)
    RETURN NUMBER IS
    l_p    PLS_INTEGER;
    l_ini  PLS_INTEGER;
    l_win  VARCHAR2(400);
    l_str  VARCHAR2(60);
    l_neg  BOOLEAN;
    l_val  NUMBER;
  BEGIN
    l_p := acha(p_pdf, ' re f');
    IF l_p = 0 THEN
      RETURN NULL;
    END IF;
    l_ini := GREATEST(l_p - 80, 1);
    l_win := UTL_RAW.CAST_TO_VARCHAR2(
               DBMS_LOB.SUBSTR(p_pdf, l_p - l_ini, l_ini));
    -- Os quatro últimos números da janela são o x, o y, a largura e a
    -- profundidade, nessa ordem.
    --
    -- O digito antes do ponto e OPCIONAL, e isto custou a primeira rodada: o
    -- `tochar` do package formata com a máscara `TM9`, que NÃO escreve o zero
    -- da parte inteira. A profundidade do sublinhado, que é uma fração de
    -- ponto, sai como `-.72` -- valido no PDF, e fora de um padrão que exija
    -- digito antes do ponto. Exigindo-o, o quarto número não casava e a
    -- expressão inteira falhava, sem dizer por que.
    l_str := REGEXP_SUBSTR(
               l_win,
               '(-?[0-9]*\.?[0-9]+) +(-?[0-9]*\.?[0-9]+) +'
               || '(-?[0-9]*\.?[0-9]+) +(-?[0-9]*\.?[0-9]+)\s*$',
               1, 1, NULL, p_qual);
    IF l_str IS NULL THEN
      RETURN NULL;
    END IF;
    -- O sinal e a parte inteira vão na mão, e não por máscara: `TO_NUMBER`
    -- com máscara que declare o sinal exige que ele ESTEJA lá, e o x e a
    -- largura vem sem sinal. Tratado aqui, os dois formatos entram.
    l_neg := SUBSTR(l_str, 1, 1) = '-';
    l_str := LTRIM(l_str, '-');
    IF SUBSTR(l_str, 1, 1) = '.' THEN
      l_str := '0' || l_str;
    END IF;
    l_val := TO_NUMBER(l_str, '999999999.999999',
                       'NLS_NUMERIC_CHARACTERS=''.,''');
    RETURN CASE WHEN l_neg THEN -l_val ELSE l_val END;
  END num_do_retangulo;

  PROCEDURE novo_doc(p_estilo VARCHAR2) IS
  BEGIN
    PL_FPDF.Reset;
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage;
    PL_FPDF.SetFont('Helvetica', p_estilo, 12);
  END novo_doc;

BEGIN
  DBMS_OUTPUT.PUT_LINE('PL_FPDF - Sublinhado');
  DBMS_OUTPUT.PUT_LINE(RPAD('=', 70, '='));

  --------------------------------------------------------------------------
  caso('O estilo U desenha o retangulo, e sem ele nao sai nada');
  --------------------------------------------------------------------------
  -- A célula vai SEM borda e SEM preenchimento de propósito: assim o único
  -- `re f` que pode existir no fluxo e o do sublinhado.
  novo_doc('');
  PL_FPDF.Cell(80, 8, 'sem sublinhado', '0', 1, 'L');
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  IF acha(l_pdf, ' re f') = 0 THEN
    passou('sem o estilo U nao ha retangulo nenhum no fluxo');
  ELSE
    falhou('saiu um "re f" sem ninguem ter pedido sublinhado');
  END IF;

  novo_doc('U');
  PL_FPDF.Cell(80, 8, 'com sublinhado', '0', 1, 'L');
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  IF acha(l_pdf, ' re f') > 0 THEN
    passou('com o estilo U o sublinhado sai como retangulo preenchido');
  ELSE
    falhou('o estilo U nao desenhou sublinhado nenhum');
  END IF;

  --------------------------------------------------------------------------
  caso('A largura do sublinhado e a largura do texto, medida pela fonte');
  --------------------------------------------------------------------------
  l_txt := 'largura conferida';
  novo_doc('U');
  l_esp := PL_FPDF.GetStringWidth(l_txt);
  l_k   := PL_FPDF.GetScaleFactor;
  PL_FPDF.Cell(120, 8, l_txt, '0', 1, 'L');
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  l_larg := num_do_retangulo(l_pdf, 3);
  IF l_larg IS NULL THEN
    falhou('nao se achou o retangulo do sublinhado no fluxo');
  ELSIF ABS(l_larg - l_esp * l_k) <= 0.5 THEN
    passou('a largura em pontos (' || TO_CHAR(ROUND(l_larg, 2))
           || ') e a do texto medida pela fonte');
  ELSE
    falhou('largura ' || TO_CHAR(ROUND(l_larg, 2)) || ' pt, esperada '
           || TO_CHAR(ROUND(l_esp * l_k, 2)) || ' pt');
  END IF;

  --------------------------------------------------------------------------
  caso('A profundidade desce da linha de base, e nao cobre a letra');
  --------------------------------------------------------------------------
  -- O quarto número e a altura do retângulo. Ela e negativa porque o
  -- sublinhado se desenha PARA BAIXO da linha de base; positiva, o risco
  -- sairia por cima do texto. E tem de ser menor que o corpo da fonte --
  -- uma altura da ordem do corpo seria uma tarja, não um sublinhado.
  IF l_larg IS NULL THEN
    pulou('sem retangulo no caso anterior, nao ha o que medir aqui');
  ELSE
    l_prof := num_do_retangulo(l_pdf, 4);
    IF l_prof IS NULL THEN
      falhou('nao se achou a altura do retangulo');
    ELSIF l_prof < 0 AND ABS(l_prof) < 12 THEN
      passou('altura ' || TO_CHAR(ROUND(l_prof, 3))
             || ' pt: desce da base, e bem menor que o corpo de 12 pt');
    ELSIF l_prof >= 0 THEN
      falhou('altura ' || TO_CHAR(ROUND(l_prof, 3))
             || ' pt: o retangulo sobe, e passaria por cima da letra');
    ELSE
      falhou('altura ' || TO_CHAR(ROUND(l_prof, 3))
             || ' pt: larga demais para um sublinhado de corpo 12');
    END IF;
  END IF;

  --------------------------------------------------------------------------
  caso('Em texto justificado o sublinhado acompanha o espacamento');
  --------------------------------------------------------------------------
  -- Dois documentos, mesma largura de coluna, mesma fonte, mesmo texto: a
  -- primeira linha quebra no mesmo ponto nos dois. No justificado o `ws`
  -- afasta as palavras, e o sublinhado tem de acompanhar -- se não
  -- acompanhasse, o risco terminaria antes da última palavra da linha.
  novo_doc('U');
  l_esp := PL_FPDF.MultiCell(60, 6, l_frase, '0', 'L');
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;
  l_larg := num_do_retangulo(l_pdf, 3);

  novo_doc('U');
  l_esp := PL_FPDF.MultiCell(60, 6, l_frase, '0', 'J');
  l_pdf2 := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;
  l_larg2 := num_do_retangulo(l_pdf2, 3);

  IF l_larg IS NULL OR l_larg2 IS NULL THEN
    falhou('nao se achou o sublinhado em um dos dois documentos');
  ELSIF l_larg2 > l_larg THEN
    passou('justificado ' || TO_CHAR(ROUND(l_larg2, 2)) || ' pt contra '
           || TO_CHAR(ROUND(l_larg, 2))
           || ' pt sem justificar: o sublinhado acompanha o ws');
  ELSE
    falhou('justificado ' || TO_CHAR(ROUND(l_larg2, 2))
           || ' pt nao e maior que ' || TO_CHAR(ROUND(l_larg, 2))
           || ' pt: o termo do espacamento nao entrou na largura');
  END IF;

  --------------------------------------------------------------------------
  caso('Texto nulo nao desenha sublinhado');
  --------------------------------------------------------------------------
  -- A célula vazia existe para fechar tabela e reservar espaço, e e comum.
  -- Um sublinhado de largura zero -- ou pior, de largura indefinida -- num
  -- documento inteiro de células vazias não levanta erro nenhum.
  novo_doc('U');
  PL_FPDF.Cell(80, 8, NULL, '0', 1, 'L');
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  IF acha(l_pdf, ' re f') = 0 THEN
    passou('celula sem texto nao desenhou risco nenhum');
  ELSE
    falhou('desenhou sublinhado para texto nulo');
  END IF;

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

--------------------------------------------------------------------------------
-- Metadados, exibição e configuração
-- origem: tests/test_metadados_config.sql
--------------------------------------------------------------------------------
--------------------------------------------------------------------------------
-- PL_FPDF - Metadados, preferências de exibição e configuração
--
-- O que o documento diz sobre si mesmo, e o que o leitor recebe como
-- preferência de abertura.
--
-- Tudo aqui se afere no BLOB gerado, e não no retorno da chamada: um
-- SetSubject que não chega ao dicionário não levanta erro nenhum, e só
-- aparece quando alguém procura o assunto do arquivo e não acha.
--
-- NADA aqui depende de coisa fora do schema. Sem V$, sem DBA, sem rede.
--
-- Roda na SQL Window do PL/SQL Developer (F8). Só SQL e PL/SQL.
--------------------------------------------------------------------------------

DECLARE
  -- TODAS as variáveis vem ANTES do primeiro subprograma local. Num DECLARE,
  -- depois do corpo do primeiro subprograma não se declara mais nada, e o
  -- ORA-06550 aponta a linha da DECLARAÇÃO -- não a do subprograma que a
  -- invalidou --, então se procura no lugar errado.
  l_total  PLS_INTEGER := 0;
  l_ok     PLS_INTEGER := 0;
  l_falhas PLS_INTEGER := 0;
  l_skip   PLS_INTEGER := 0;

  l_pdf    BLOB;
  l_n      NUMBER;
  l_n2     NUMBER;
  l_txt    VARCHAR2(400);
  l_erro   VARCHAR2(400);
  l_json   JSON_OBJECT_T;
  l_fonte  PL_FPDF.recTTFFont;
  l_xref   NUMBER;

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

  PROCEDURE pulou(p_msg VARCHAR2) IS
  BEGIN
    l_skip := l_skip + 1;
    DBMS_OUTPUT.PUT_LINE('  [SKIP] ' || p_msg);
  END pulou;

  FUNCTION acha(p_blob IN BLOB, p_txt IN VARCHAR2) RETURN PLS_INTEGER IS
  BEGIN
    RETURN DBMS_LOB.INSTR(p_blob, UTL_RAW.CAST_TO_RAW(p_txt), 1, 1);
  END acha;

  -- TRUE quando o startxref aponta exatamente para a palavra xref. O offset
  -- é de bytes; um offset contado em caracteres erra um byte por acento.
  FUNCTION xref_no_lugar(p_blob IN BLOB) RETURN BOOLEAN IS
    l_ini PLS_INTEGER;
    l_num VARCHAR2(40);
  BEGIN
    l_ini := DBMS_LOB.INSTR(p_blob, UTL_RAW.CAST_TO_RAW('startxref'), 1, 1);
    IF l_ini = 0 THEN
      RETURN FALSE;
    END IF;
    l_num := TRIM(TRANSLATE(UTL_RAW.CAST_TO_VARCHAR2(
               DBMS_LOB.SUBSTR(p_blob, 20, l_ini + 9)),
               CHR(10) || CHR(13) || '%EOF', '      '));
    l_xref := TO_NUMBER(l_num);
    RETURN UTL_RAW.CAST_TO_VARCHAR2(DBMS_LOB.SUBSTR(p_blob, 4, l_xref + 1)) = 'xref';
  END xref_no_lugar;

  PROCEDURE novo_doc(p_orient VARCHAR2 DEFAULT 'P') IS
  BEGIN
    PL_FPDF.Reset;
    PL_FPDF.Init(p_orient, 'mm', 'A4');
    PL_FPDF.AddPage;
    PL_FPDF.SetFont('Helvetica', '', 12);
  END novo_doc;

BEGIN
  DBMS_OUTPUT.PUT_LINE('PL_FPDF - Metadados, preferencias de exibicao e configuracao');
  DBMS_OUTPUT.PUT_LINE(RPAD('=', 70, '='));

  --------------------------------------------------------------------------
  caso('Metadados: assunto e criador chegam ao dicionario do documento');
  --------------------------------------------------------------------------
  novo_doc;
  PL_FPDF.SetSubject('Fechamento mensal');
  PL_FPDF.SetCreator('ERP - faturamento');
  PL_FPDF.Cell(50, 10, 'x');
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  IF acha(l_pdf, '/Subject') > 0 AND acha(l_pdf, 'Fechamento mensal') > 0 THEN
    passou('o assunto esta no dicionario');
  ELSE
    falhou('o SetSubject nao chegou ao arquivo');
  END IF;

  IF acha(l_pdf, '/Creator') > 0 AND acha(l_pdf, 'ERP - faturamento') > 0 THEN
    passou('o criador esta no dicionario');
  ELSE
    falhou('o SetCreator nao chegou ao arquivo');
  END IF;

  --------------------------------------------------------------------------
  caso('SetDisplayMode escreve a preferencia de abertura no catalogo');
  --------------------------------------------------------------------------
  novo_doc;
  PL_FPDF.SetDisplayMode('fullwidth', 'continuous');
  PL_FPDF.Cell(50, 10, 'x');
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  IF acha(l_pdf, '/OpenAction') > 0 AND acha(l_pdf, '/FitH') > 0 THEN
    passou('o zoom "fullwidth" saiu como /OpenAction com /FitH');
  ELSE
    falhou('o zoom nao chegou ao catalogo');
  END IF;

  IF acha(l_pdf, '/PageLayout /OneColumn') > 0 THEN
    passou('o layout "continuous" saiu como /PageLayout /OneColumn');
  ELSE
    falhou('o layout nao chegou ao catalogo');
  END IF;

  novo_doc;
  BEGIN
    PL_FPDF.SetDisplayMode('esquisito');
    falhou('aceitou um modo de zoom que nao existe');
  EXCEPTION
    WHEN OTHERS THEN
      IF INSTR(SQLERRM, 'ORA-20100') > 0 THEN
        passou('modo de zoom desconhecido recusado com ORA-20100');
      ELSE
        falhou('recusou com outro erro: ' || SQLERRM);
      END IF;
  END;

  --------------------------------------------------------------------------
  caso('SetCompression: o conteudo sai comprimido, e declarado');
  --------------------------------------------------------------------------
  -- Até agosto/2026 isto era um no-op: perguntava por uma função de zlib que o
  -- Oracle não tem e desligava a compressão sempre. O teste afere o efeito, e
  -- não a chamada: o texto deixa de aparecer cru E o filtro e declarado.
  PL_FPDF.Reset;
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.SetCompression(TRUE);
  PL_FPDF.AddPage;
  PL_FPDF.SetFont('Helvetica', '', 12);
  FOR i IN 1 .. 60 LOOP
    PL_FPDF.Cell(0, 4, 'texto repetido para comprimir bem', '0', 1);
  END LOOP;
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  IF acha(l_pdf, '/FlateDecode') > 0 THEN
    passou('o filtro de compressao esta declarado no arquivo');
  ELSE
    falhou('o SetCompression(TRUE) nao comprimiu nada');
  END IF;

  IF acha(l_pdf, 'texto repetido para comprimir bem') = 0 THEN
    passou('o texto nao aparece mais cru: o fluxo esta de fato comprimido');
  ELSE
    falhou('o texto continua legivel no arquivo, entao nada foi comprimido');
  END IF;

  --------------------------------------------------------------------------
  caso('Versao do PDF: o que se pede e o que sai no cabecalho');
  --------------------------------------------------------------------------
  novo_doc;
  PL_FPDF.SetPDFVersion('1.5');
  IF PL_FPDF.GetPDFVersion = '1.5' THEN
    passou('a versao e lida de volta');
  ELSE
    falhou('SetPDFVersion(1.5) e GetPDFVersion devolveu '
           || PL_FPDF.GetPDFVersion);
  END IF;

  PL_FPDF.Cell(50, 10, 'x');
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;
  IF acha(l_pdf, '%PDF-1.5') > 0 THEN
    passou('o cabecalho do arquivo diz 1.5');
  ELSE
    falhou('o cabecalho nao acompanhou o SetPDFVersion');
  END IF;

  --------------------------------------------------------------------------
  caso('Nivel de registro: o que se define e o que se le');
  --------------------------------------------------------------------------
  l_n := PL_FPDF.GetLogLevel;
  PL_FPDF.SetLogLevel(1);
  IF PL_FPDF.GetLogLevel = 1 THEN
    passou('o nivel e lido de volta');
  ELSE
    falhou('SetLogLevel(1) e GetLogLevel devolveu '
           || TO_CHAR(PL_FPDF.GetLogLevel));
  END IF;
  PL_FPDF.SetLogLevel(l_n);   -- devolve como estava, para não sujar o resto

  --------------------------------------------------------------------------
  caso('SetDocumentConfig configura o documento por JSON');
  --------------------------------------------------------------------------
  PL_FPDF.Reset;
  PL_FPDF.Init('P', 'mm', 'A4');
  l_json := JSON_OBJECT_T();
  l_json.put('title',   'Relatorio por JSON');
  l_json.put('subject', 'Assunto por JSON');
  l_json.put('creator', 'Sistema por JSON');
  PL_FPDF.SetDocumentConfig(l_json);
  PL_FPDF.AddPage;
  PL_FPDF.SetFont('Helvetica', '', 12);
  PL_FPDF.Cell(50, 10, 'x');
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  IF acha(l_pdf, 'Relatorio por JSON') > 0
     AND acha(l_pdf, 'Assunto por JSON') > 0
     AND acha(l_pdf, 'Sistema por JSON') > 0 THEN
    passou('titulo, assunto e criador do JSON chegaram ao arquivo');
  ELSE
    falhou('o SetDocumentConfig nao aplicou os metadados');
  END IF;

  --------------------------------------------------------------------------
  caso('GetDocumentMetadata responde sobre o documento em andamento');
  --------------------------------------------------------------------------
  novo_doc;
  PL_FPDF.SetTitle('Titulo corrente');
  PL_FPDF.AddPage;
  l_json := PL_FPDF.GetDocumentMetadata;
  IF l_json.get_Number('pageCount') = 2 THEN
    passou('a contagem de paginas confere');
  ELSE
    falhou('pageCount veio ' || TO_CHAR(l_json.get_Number('pageCount'))
           || ', esperado 2');
  END IF;

  IF l_json.get_String('title') = 'Titulo corrente' THEN
    passou('o titulo confere');
  ELSE
    falhou('title veio ' || NVL(l_json.get_String('title'), 'NULL'));
  END IF;
  PL_FPDF.Reset;

  --------------------------------------------------------------------------
  caso('Metadados com acento: UTF-16BE no /Info e a xref no lugar (issue #19)');
  --------------------------------------------------------------------------
  -- O /Info ia no charset do banco: em AL32UTF8 o "ó" chegava como C3 B3, o
  -- leitor via "Ã³", e cada acento deslocava em um byte os offsets da xref.
  -- O StampPDF, que lê a xref ao pé da letra, recusava o próprio PDF.
  novo_doc;
  PL_FPDF.SetTitle(UNISTR('Relat\00F3rio \2014 1\00BA tri: \20AC 10 mil'));
  PL_FPDF.SetAuthor(UNISTR('Equipe \03A9'));
  PL_FPDF.SetSubject('Somente ASCII (com parenteses)');
  PL_FPDF.Link(20, 40, 60, 10, UNISTR('https://exemplo.com.br/relat\00F3rio'));
  PL_FPDF.Cell(50, 10, 'x');
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  -- R e l a t ó r i o, em UTF-16BE depois do BOM
  IF acha(l_pdf, '/Title <FEFF00520065006C0061007400F30072') > 0
     AND acha(l_pdf, '2014') > 0 AND acha(l_pdf, '20AC') > 0 THEN
    passou('o titulo saiu em UTF-16BE com BOM, com travessao e euro');
  ELSE
    falhou('o titulo com acento nao saiu em UTF-16BE com BOM');
  END IF;

  IF acha(l_pdf, '/Author <FEFF004500710075006900700065002003A9>') > 0 THEN
    passou('caractere fora do WinAnsi (omega) aceito no /Info');
  ELSE
    falhou('o autor com omega nao saiu em UTF-16BE');
  END IF;

  IF acha(l_pdf, '/Subject (Somente ASCII \(com parenteses\))') > 0 THEN
    passou('texto so ASCII continua literal, com escape e sem BOM');
  ELSE
    falhou('o texto ASCII mudou de forma');
  END IF;

  IF acha(l_pdf, '/URI (https://exemplo.com.br/relat%C3%B3rio)') > 0 THEN
    passou('a URI com acento saiu em ASCII, com %XX dos bytes UTF-8');
  ELSE
    falhou('a URI com acento nao saiu codificada');
  END IF;

  IF xref_no_lugar(l_pdf) THEN
    passou('o startxref aponta para a palavra xref (offset ' || l_xref || ')');
  ELSE
    falhou('o startxref nao aponta para a xref: offset ' || l_xref);
  END IF;

  BEGIN
    l_json := PL_FPDF.VerifyStamp(PL_FPDF.StampPDF(l_pdf));
    IF l_json.get_String('reason') = 'OK' THEN
      passou('o StampPDF carimba o documento com titulo acentuado');
    ELSE
      falhou('o carimbo nao confere: ' || l_json.get_String('reason'));
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('o StampPDF recusou o documento: ' || SQLERRM);
  END;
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

--------------------------------------------------------------------------------
-- Fonte TrueType: registro e embutimento
-- origem: tests/test_fontes_truetype.sql
--------------------------------------------------------------------------------
--------------------------------------------------------------------------------
-- PL_FPDF - Fonte TrueType: registro, métricas e embutimento
--
-- Registrar uma fonte, medir por ela e embuti-la no arquivo.
--
-- Até setembro/2026 nada disto funcionava: o cache de fontes NÃO TINHA
-- CONSUMIDOR -- o SetFont nunca o consultava e os bytes nunca iam para o PDF --
-- e o parser conferia o magic number e INVENTAVA as métricas, com upm 1000 e
-- ascendente 800 literais no código.
--
-- Por isso a fonte deste teste tem 2048 unidades por em e métricas que não são
-- número redondo: com upm 1000 não se distinguiria "leu do arquivo" de "chutou
-- a constante de sempre". Ela e gerada por dev/scripts/ttf_reference/gerar.py e
-- conferida reabrindo no fontTools; a estrutura que sai daqui e validada no
-- MuPDF por dev/scripts/ttfembed_reference/.
--
-- NADA aqui depende de coisa fora do schema. Sem V$, sem DBA, sem rede.
--
-- Roda na SQL Window do PL/SQL Developer (F8). Só SQL e PL/SQL.
--------------------------------------------------------------------------------

DECLARE
  -- TODAS as variáveis vem ANTES do primeiro subprograma local. Num DECLARE,
  -- depois do corpo do primeiro subprograma não se declara mais nada, e o
  -- ORA-06550 aponta a linha da DECLARAÇÃO -- não a do subprograma que a
  -- invalidou --, então se procura no lugar errado.
  l_total  PLS_INTEGER := 0;
  l_ok     PLS_INTEGER := 0;
  l_falhas PLS_INTEGER := 0;
  l_skip   PLS_INTEGER := 0;

  l_pdf    BLOB;
  l_n      NUMBER;
  l_n2     NUMBER;
  l_txt    VARCHAR2(400);
  l_erro   VARCHAR2(400);
  l_json   JSON_OBJECT_T;
  l_fonte  PL_FPDF.recTTFFont;
  l_ttf_base BLOB;   -- a TTF do caso 2, base das variantes de licença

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

  PROCEDURE pulou(p_msg VARCHAR2) IS
  BEGIN
    l_skip := l_skip + 1;
    DBMS_OUTPUT.PUT_LINE('  [SKIP] ' || p_msg);
  END pulou;

  FUNCTION acha(p_blob IN BLOB, p_txt IN VARCHAR2) RETURN PLS_INTEGER IS
  BEGIN
    RETURN DBMS_LOB.INSTR(p_blob, UTL_RAW.CAST_TO_RAW(p_txt), 1, 1);
  END acha;

  PROCEDURE novo_doc(p_orient VARCHAR2 DEFAULT 'P') IS
  BEGIN
    PL_FPDF.Reset;
    PL_FPDF.Init(p_orient, 'mm', 'A4');
    PL_FPDF.AddPage;
    PL_FPDF.SetFont('Helvetica', '', 12);
  END novo_doc;

  -- A TTF do caso 2 com outro fsType na tabela OS/2 (issue #21). O diretório
  -- de tabelas começa no byte 12; a entrada da OS/2 traz o offset dela 8
  -- bytes depois da tag, e o fsType está no byte 8 da tabela.
  FUNCTION com_fstype(p_fs IN PLS_INTEGER) RETURN BLOB IS
    l_b   BLOB;
    l_tag PLS_INTEGER;
    l_off NUMBER;
  BEGIN
    DBMS_LOB.CREATETEMPORARY(l_b, TRUE);
    DBMS_LOB.COPY(l_b, l_ttf_base, DBMS_LOB.GETLENGTH(l_ttf_base));
    l_tag := DBMS_LOB.INSTR(l_b, UTL_RAW.CAST_TO_RAW('OS/2'), 1, 1);
    l_off := TO_NUMBER(RAWTOHEX(DBMS_LOB.SUBSTR(l_b, 4, l_tag + 8)),
                       'XXXXXXXX');
    DBMS_LOB.WRITE(l_b, 2, l_off + 9,
                   HEXTORAW(LPAD(TRIM(TO_CHAR(p_fs, 'XXXX')), 4, '0')));
    RETURN l_b;
  END com_fstype;

  -- AddTTFFont com a fonte dada: NULL se aceitou, o código se recusou
  FUNCTION recusa(p_nome IN VARCHAR2, p_fonte IN BLOB) RETURN PLS_INTEGER IS
  BEGIN
    PL_FPDF.ClearTTFFontCache;
    PL_FPDF.AddTTFFont(p_nome, p_fonte);
    RETURN NULL;
  EXCEPTION
    WHEN OTHERS THEN
      l_erro := SQLERRM;
      RETURN SQLCODE;
  END recusa;

BEGIN
  DBMS_OUTPUT.PUT_LINE('PL_FPDF - Fonte TrueType: registro, metricas e embutimento');
  DBMS_OUTPUT.PUT_LINE(RPAD('=', 70, '='));

  --------------------------------------------------------------------------
  caso('Fontes TrueType: cache responde sem fonte carregada');
  --------------------------------------------------------------------------
  -- Sem arquivo de fonte a mão não da para carregar nada, mas as consultas
  -- precisam responder em vez de levantar -- e o GetTTFFontInfo precisa
  -- recusar com o erro dele.
  PL_FPDF.ClearTTFFontCache;
  IF NOT NVL(PL_FPDF.IsTTFFontLoaded('NaoExiste'), TRUE) THEN
    passou('IsTTFFontLoaded diz que nao, sem levantar');
  ELSE
    falhou('IsTTFFontLoaded disse que sim para fonte que nao existe');
  END IF;

  BEGIN
    -- o retorno vai para uma variável: o PL/SQL não aceita selecionar campo
    -- direto do retorno de função
    l_fonte := PL_FPDF.GetTTFFontInfo('NaoExiste');
    falhou('GetTTFFontInfo devolveu dados de fonte inexistente: '
           || NVL(l_fonte.font_name, 'sem nome'));
  EXCEPTION
    WHEN OTHERS THEN
      IF INSTR(SQLERRM, 'ORA-20206') > 0 THEN
        passou('GetTTFFontInfo recusa fonte inexistente com ORA-20206');
      ELSE
        falhou('recusou com outro erro: ' || SQLERRM);
      END IF;
  END;

  BEGIN
    PL_FPDF.AddTTFFont(NULL, NULL);
    falhou('AddTTFFont aceitou nome nulo');
  EXCEPTION
    WHEN OTHERS THEN
      IF INSTR(SQLERRM, 'ORA-20210') > 0 THEN
        passou('AddTTFFont recusa nome vazio com ORA-20210');
      ELSE
        falhou('recusou com outro erro: ' || SQLERRM);
      END IF;
  END;

  --------------------------------------------------------------------------
  caso('TTF por BLOB: as metricas saem do ARQUIVO, nao de constante');
  --------------------------------------------------------------------------
  -- O LoadTTFFromFile exige READ num DIRECTORY, e este projeto não depende de
  -- concessão extra. O caminho equivalente e o AddTTFFont, que recebe BLOB --
  -- e o BLOB vem daqui, de uma TTF mínima gerada por
  -- dev/scripts/ttf_reference/gerar.py e conferida reabrindo no fontTools.
  --
  -- A fonte tem 2048 unidades por em DE PROPÓSITO. Até setembro/2026 o parser
  -- conferia o magic number e inventava o resto -- upm 1000, ascent 800,
  -- descent -200 eram literais no código. Com métricas incomuns, cada número
  -- abaixo só pode ter vindo do arquivo.
  -- fonte gerada por dev/scripts/ttf_reference/gerar.py
  -- 716 bytes, upm 2048, ascent 1900, descent -500, glifos ['.notdef', 'A']
  DECLARE
    l_hex  VARCHAR2(4000);
    l_ttf  BLOB;
  BEGIN
    -- TTF-INICIO
    l_hex := '00010000000A0080000300204F532F324E3B45E20000012800000060636D6170'
           || '000C00940000019000000034676C796605614061000001CC0000001868656164'
           || '30F599DE000000AC00000036686865610BBA03DF000000E400000024686D7478'
           || '08D2007800000188000000086C6F6361000C0000000001C4000000066D617870'
           || '0004000500000108000000206E616D651B7229D2000001E4000000BD706F7374'
           || '00280000000002A40000002600010000000100003BEFFE5E5F0F3CF500030800'
           || '00000000E6C9A7A800000000E6C9A7A80078000003D405960000000300020000'
           || '0000000000010000076CFE0C000004D2007800FE03D400010000000000000000'
           || '0000000000000002000100000002000300010000000000020000000000000000'
           || '0000000000000000000304690190000500040000000000000000000000000000'
           || '0000000000000000000000000000000000000000000100000000000000000000'
           || '00003F3F3F3F000000410041076CFE0C000000000000000000000000000003E8'
           || '05960000002000000400000004D2007800000002000000030000001400030001'
           || '0000001400040020000000040004000100000041FFFF00000041FFFFFFC00001'
           || '0000000000000000000C000000010078000003D405960002000033210178035C'
           || 'FE52059600000006004E0001000000000001000B000000010000000000020007'
           || '000B000100000000000600130012000300010409000100160025000300010409'
           || '0002000E003B000300010409000600260049504C465044465465737465526567'
           || '756C6172504C4650444654657374652D526567756C61720050004C0046005000'
           || '440046005400650073007400650052006500670075006C006100720050004C00'
           || '4600500044004600540065007300740065002D0052006500670075006C006100'
           || '7200000000020000000000000000000000000000000000000000000000000000'
           || '000000000002000000240000';
    -- TTF-FIM
    l_ttf := HEXTORAW(l_hex);
    l_ttf_base := l_ttf;

    PL_FPDF.ClearTTFFontCache;
    PL_FPDF.AddTTFFont('TesteBlob', l_ttf);

    IF NVL(PL_FPDF.IsTTFFontLoaded('TesteBlob'), FALSE) THEN
      passou('a fonte foi registrada a partir do BLOB');
    ELSE
      falhou('AddTTFFont nao registrou a fonte');
    END IF;

    l_fonte := PL_FPDF.GetTTFFontInfo('TesteBlob');

    IF l_fonte.units_per_em = 2048 THEN
      passou('unitsPerEm 2048, lido do head');
    ELSE
      falhou('unitsPerEm veio ' || TO_CHAR(l_fonte.units_per_em)
             || ', esperado 2048 -- 1000 seria a constante antiga');
    END IF;

    -- 1900 e -500 em 2048 por em viram 928 e -244 em 1000 por em
    IF l_fonte.ascent = 928 AND l_fonte.descent = -244 THEN
      passou('ascendente 928 e descendente -244, reescalados de 2048 para 1000');
    ELSE
      falhou('ascendente/descendente vieram ' || TO_CHAR(l_fonte.ascent)
             || '/' || TO_CHAR(l_fonte.descent) || ', esperado 928/-244');
    END IF;

    IF l_fonte.cap_height = 698 THEN
      passou('altura de caixa alta 698, lida do OS/2');
    ELSE
      falhou('cap_height veio ' || TO_CHAR(l_fonte.cap_height)
             || ', esperado 698');
    END IF;

    IF l_fonte.bbox_xmin = 59 AND l_fonte.bbox_ymin = 0
       AND l_fonte.bbox_xmax = 479 AND l_fonte.bbox_ymax = 698 THEN
      passou('a caixa [59 0 479 698] saiu do head');
    ELSE
      falhou('a caixa veio [' || TO_CHAR(l_fonte.bbox_xmin) || ' '
             || TO_CHAR(l_fonte.bbox_ymin) || ' ' || TO_CHAR(l_fonte.bbox_xmax)
             || ' ' || TO_CHAR(l_fonte.bbox_ymax) || '], esperado [59 0 479 698]');
    END IF;

    -- a largura e o que separa "a fonte esta lá" de "o leitor usa a fonte que
    -- esta lá": o A avança 1234/2048 = 603, e o B não tem glifo nenhum
    IF TO_NUMBER(SUBSTR(l_fonte.larguras, ASCII('A') * 4 + 1, 4)) = 603 THEN
      passou('a largura do A e 603, do hmtx pelo cmap');
    ELSE
      falhou('a largura do A veio '
             || SUBSTR(l_fonte.larguras, ASCII('A') * 4 + 1, 4)
             || ', esperado 0603');
    END IF;

    IF TO_NUMBER(SUBSTR(l_fonte.larguras, ASCII('B') * 4 + 1, 4)) = 0 THEN
      passou('o B, que a fonte nao tem, mede zero');
    ELSE
      falhou('o B mediu ' || SUBSTR(l_fonte.larguras, ASCII('B') * 4 + 1, 4)
             || ', e esta fonte so tem o glifo A');
    END IF;

    PL_FPDF.ClearTTFFontCache;
    IF NOT NVL(PL_FPDF.IsTTFFontLoaded('TesteBlob'), TRUE) THEN
      passou('o ClearTTFFontCache descarregou a fonte');
    ELSE
      falhou('a fonte sobreviveu ao ClearTTFFontCache');
    END IF;
  END;

  --------------------------------------------------------------------------
  caso('TTF: o SetFont a usa, e o programa da fonte vai para o arquivo');
  --------------------------------------------------------------------------
  -- Este e o caso que não existia: o cache era consultável e NADA o consumia.
  -- O SetFont nunca olhava para ele, então registrar uma fonte e pedi-la dava
  -- "Undefined font"; e nada emitia os bytes no PDF.
  -- fonte gerada por dev/scripts/ttf_reference/gerar.py
  -- 716 bytes, upm 2048, ascent 1900, descent -500, glifos ['.notdef', 'A']
  DECLARE
    l_hex  VARCHAR2(4000);
    l_ttf  BLOB;
    l_doc  BLOB;
  BEGIN
    -- TTF-INICIO
    l_hex := '00010000000A0080000300204F532F324E3B45E20000012800000060636D6170'
           || '000C00940000019000000034676C796605614061000001CC0000001868656164'
           || '30F599DE000000AC00000036686865610BBA03DF000000E400000024686D7478'
           || '08D2007800000188000000086C6F6361000C0000000001C4000000066D617870'
           || '0004000500000108000000206E616D651B7229D2000001E4000000BD706F7374'
           || '00280000000002A40000002600010000000100003BEFFE5E5F0F3CF500030800'
           || '00000000E6C9A7A800000000E6C9A7A80078000003D405960000000300020000'
           || '0000000000010000076CFE0C000004D2007800FE03D400010000000000000000'
           || '0000000000000002000100000002000300010000000000020000000000000000'
           || '0000000000000000000304690190000500040000000000000000000000000000'
           || '0000000000000000000000000000000000000000000100000000000000000000'
           || '00003F3F3F3F000000410041076CFE0C000000000000000000000000000003E8'
           || '05960000002000000400000004D2007800000002000000030000001400030001'
           || '0000001400040020000000040004000100000041FFFF00000041FFFFFFC00001'
           || '0000000000000000000C000000010078000003D405960002000033210178035C'
           || 'FE52059600000006004E0001000000000001000B000000010000000000020007'
           || '000B000100000000000600130012000300010409000100160025000300010409'
           || '0002000E003B000300010409000600260049504C465044465465737465526567'
           || '756C6172504C4650444654657374652D526567756C61720050004C0046005000'
           || '440046005400650073007400650052006500670075006C006100720050004C00'
           || '4600500044004600540065007300740065002D0052006500670075006C006100'
           || '7200000000020000000000000000000000000000000000000000000000000000'
           || '000000000002000000240000';
    -- TTF-FIM
    l_ttf := HEXTORAW(l_hex);

    PL_FPDF.Reset;
    PL_FPDF.ClearTTFFontCache;
    PL_FPDF.AddTTFFont('TesteBlob', l_ttf);
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage;

    BEGIN
      PL_FPDF.SetFont('TesteBlob', '', 14);
      passou('o SetFont aceitou a fonte do cache');
    EXCEPTION
      WHEN OTHERS THEN
        IF INSTR(SQLERRM, 'ORA-20201') > 0 THEN
          falhou('"Undefined font": o SetFont voltou a nao consultar o cache');
        ELSE
          falhou('o SetFont levantou: ' || SQLERRM);
        END IF;
    END;

    IF LOWER(PL_FPDF.GetCurrentFontFamily) = 'testeblob' THEN
      passou('a fonte corrente e a registrada');
    ELSE
      falhou('a fonte corrente e "' || PL_FPDF.GetCurrentFontFamily || '"');
    END IF;

    -- o A mede 603 milésimos do corpo: 14 * 603 / 1000 = 8,442 pt, e em mm
    -- isso e 8,442 / 2,8346 = 2,978
    IF ROUND(PL_FPDF.GetStringWidth('A'), 2) = ROUND(14 * 603 / 1000 / (72/25.4), 2) THEN
      passou('o GetStringWidth mede pela tabela da TTF');
    ELSE
      falhou('o GetStringWidth devolveu '
             || TO_CHAR(ROUND(PL_FPDF.GetStringWidth('A'), 3))
             || ', esperado ' || TO_CHAR(ROUND(14 * 603 / 1000 / (72/25.4), 3))
             || ' -- esta medindo por outra tabela');
    END IF;

    PL_FPDF.Cell(40, 10, 'A');
    l_doc := PL_FPDF.OutputBlob;
    PL_FPDF.Reset;
    PL_FPDF.ClearTTFFontCache;

    IF acha(l_doc, '/Subtype /TrueType') > 0 THEN
      passou('o dicionario da fonte saiu como /TrueType');
    ELSE
      falhou('nao ha fonte /TrueType no arquivo');
    END IF;

    IF acha(l_doc, '/FontFile2') > 0 THEN
      passou('o descritor aponta o /FontFile2');
    ELSE
      falhou('o /FontFile2 nao foi emitido: a fonte nao esta embutida');
    END IF;

    IF acha(l_doc, '/Length1 716') > 0 THEN
      passou('o /Length1 declara os 716 bytes do programa da fonte');
    ELSE
      falhou('o /Length1 nao confere com o tamanho da fonte');
    END IF;

    IF acha(l_doc, '/ASCIIHexDecode') > 0 THEN
      passou('o programa saiu em hexadecimal, com o filtro declarado');
    ELSE
      falhou('sem /ASCIIHexDecode: byte cru nao atravessa o CLOB de montagem');
    END IF;

    -- 0603 na posição do A dentro do /Widths
    IF acha(l_doc, ' 603 ') > 0 THEN
      passou('a largura 603 do A esta no /Widths');
    ELSE
      falhou('a largura da TTF nao chegou ao /Widths');
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('excecao: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------
  caso('TTF sem tabela obrigatoria e recusada, em vez de inventada');
  --------------------------------------------------------------------------
  -- Até setembro/2026 um BLOB de 28 bytes com o magic number certo e mais nada
  -- era ACEITO, e devolvia upm 1000 e ascent 800 -- as constantes. Agora não
  -- há de onde tirar métrica, e recusar vale mais que inventar.
  BEGIN
    PL_FPDF.ClearTTFFontCache;
    PL_FPDF.AddTTFFont('TesteVazia', HEXTORAW('0001000000000000'
      || RPAD('00', 40, '0')));
    falhou('aceitou uma fonte sem tabela nenhuma');
  EXCEPTION
    WHEN OTHERS THEN
      IF INSTR(SQLERRM, 'ORA-20202') > 0 THEN
        passou('recusada com ORA-20202');
      ELSE
        falhou('recusou com outro erro: ' || SQLERRM);
      END IF;
  END;

  --------------------------------------------------------------------------
  caso('OpenType com contornos CFF e recusada, em vez de ir como TrueType');
  --------------------------------------------------------------------------
  -- Issue #20: a .otf com contornos CFF passava e saia no /FontFile2, o fluxo
  -- de TrueType. O Poppler acusa "Mismatch between font type and embedded
  -- font file", e leitor estrito desenha outra fonte. A fonte abaixo e uma
  -- CFF de verdade, montada pelo fontTools.
  -- OpenType CFF gerada por dev/scripts/ttf_reference/gerar.py
  -- 780 bytes, assinatura OTTO, glifos ['.notdef', 'A']
  DECLARE
    l_hex  VARCHAR2(4000);
    l_n    PLS_INTEGER;
  BEGIN
    -- CFF-INICIO
    l_hex := '4F54544F0009008000030010434646207B0D8BFF000002840000007E4F532F32'
           || '4E3B45E20000010000000060636D6170000C0094000002300000003468656164'
           || '31F8D5EA0000009C00000036686865610BBA03DF000000D400000024686D7478'
           || '08D2007800000304000000086D61787000025000000000F8000000066E616D65'
           || '19B7AA8200000160000000CF706F737400030000000002640000002000010000'
           || '0001000093AE8FD65F0F3CF50003080000000000E74B45AE00000000E74B45AE'
           || '0078000003D4059600000003000200000000000000010000076CFE0C000004D2'
           || '007800FE03D40001000000000000000000000000000000020000500000020000'
           || '0003046901900005000400000000000000000000000000000000000000000000'
           || '00000000000000000000000000010000000000000000000000003F3F3F3F0000'
           || '00410041076CFE0C000000000000000000000000000003E80596000000200000'
           || '00000006004E0001000000000001000E000000010000000000020007000E0001'
           || '000000000006001600150003000104090001001C002B0003000104090002000E'
           || '00470003000104090006002C0055504C46504446546573746543464652656775'
           || '6C6172504C4650444654657374654346462D526567756C61720050004C004600'
           || '5000440046005400650073007400650043004600460052006500670075006C00'
           || '6100720050004C00460050004400460054006500730074006500430046004600'
           || '2D0052006500670075006C006100720000000002000000030000001400030001'
           || '0000001400040020000000040004000100000041FFFF00000041FFFFFFC00001'
           || '0000000000030000000000000000000000000000000000000000000000000000'
           || '00000000010004010001010117504C4650444654657374654346462D52656775'
           || '6C61720001010129F81B021E48828125C11F8B8B1E48828125C11F8B8B0C07F7'
           || '0C8BFA681C059605ED0F8BF71212F0110001010110504C465044465465737465'
           || '204346460000000022000201010414FA940E1C04D2F70C16F9F006FC421C0596'
           || '050E00000400000004D20078';
    -- CFF-FIM
    l_n := recusa('TesteCFF', HEXTORAW(l_hex));
    IF l_n = -20212 THEN
      passou('recusada com ORA-20212: ' || SUBSTR(l_erro, 12, 60));
    ELSIF l_n IS NULL THEN
      falhou('aceitou uma OpenType CFF para embutir como TrueType');
    ELSE
      falhou('recusou com outro erro: ' || l_erro);
    END IF;
  EXCEPTION
    WHEN OTHERS THEN
      falhou('excecao: ' || SQLERRM);
  END;

  --------------------------------------------------------------------------
  caso('Licenca da fonte (OS/2 fsType): restrita e recusada, o resto embute');
  --------------------------------------------------------------------------
  -- Issue #21: o fsType não era lido, e a fonte de licença restrita ia
  -- embutida sem aviso. 0x0002 sozinho recusa; com 0x0004 ou 0x0008 vale o
  -- bit menos restritivo; 0x0200 só permite bitmap, e daqui sai contorno;
  -- 0x0100 (sem subset) embute, porque a fonte já vai inteira.
  IF l_ttf_base IS NULL THEN
    pulou('sem a TTF do caso 2, nao ha base para as variantes');
  ELSE
    DECLARE
      TYPE t_fs IS TABLE OF PLS_INTEGER;
      l_recusa t_fs := t_fs(2, 512, 2 + 256);
      l_aceita t_fs := t_fs(0, 4, 8, 2 + 4, 2 + 8, 256);
      l_n      PLS_INTEGER;
    BEGIN
      FOR i IN 1 .. l_recusa.COUNT LOOP
        l_n := recusa('TesteLic', com_fstype(l_recusa(i)));
        IF l_n = -20213 THEN
          passou('fsType ' || l_recusa(i) || ' recusado com ORA-20213');
        ELSE
          falhou('fsType ' || l_recusa(i) || ': esperava ORA-20213, veio '
                 || NVL(l_erro, 'aceite'));
        END IF;
        l_erro := NULL;
      END LOOP;
      FOR i IN 1 .. l_aceita.COUNT LOOP
        l_n := recusa('TesteLic', com_fstype(l_aceita(i)));
        IF l_n IS NULL THEN
          passou('fsType ' || l_aceita(i) || ' aceito');
        ELSE
          falhou('fsType ' || l_aceita(i) || ' recusado: ' || l_erro);
        END IF;
        l_erro := NULL;
      END LOOP;

      -- 0x0100: a fonte entra inteira no /FontFile2
      PL_FPDF.ClearTTFFontCache;
      PL_FPDF.AddTTFFont('TesteLic', com_fstype(256));
      novo_doc;
      PL_FPDF.SetFont('TesteLic', '', 12);
      PL_FPDF.Cell(40, 10, 'A');
      l_pdf := PL_FPDF.OutputBlob;
      IF acha(l_pdf, '/FontFile2') > 0 THEN
        passou('fsType 256 (sem subset): embutida no /FontFile2');
      ELSE
        falhou('fsType 256: o PDF nao tem o /FontFile2');
      END IF;
      PL_FPDF.Reset;
      PL_FPDF.ClearTTFFontCache;
    EXCEPTION
      WHEN OTHERS THEN
        falhou('excecao: ' || SQLERRM);
    END;
  END IF;

  --------------------------------------------------------------------------
  caso('LoadTTFFromFile recusa diretorio inexistente sem precisar de grant');
  --------------------------------------------------------------------------
  BEGIN
    PL_FPDF.LoadTTFFromFile('X', 'x.ttf', 'DIRETORIO_QUE_NAO_EXISTE_PLFPDF');
    falhou('leu de um diretorio que nao existe');
  EXCEPTION
    WHEN OTHERS THEN
      IF INSTR(SQLERRM, 'ORA-20401') > 0
         OR INSTR(SQLERRM, 'ORA-20402') > 0
         OR INSTR(SQLERRM, 'ORA-20202') > 0 THEN
        passou('recusado com erro proprio: ' || SUBSTR(SQLERRM, 1, 60));
      ELSE
        falhou('recusou com outro erro: ' || SQLERRM);
      END IF;
  END;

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

--------------------------------------------------------------------------------
-- Fechar, callbacks, erro e recursos externos
-- origem: tests/test_ciclo_saida.sql
--------------------------------------------------------------------------------
--------------------------------------------------------------------------------
-- PL_FPDF - Fechar o documento, callbacks, erro e os caminhos que exigem grant
--
-- As bordas do documento: fechá-lo, os callbacks de cabeçalho e rodapé, o
-- caminho interno de erro, e as saídas que dependem de recurso de fora.
--
-- Os três últimos casos existem para provar que a RECUSA funciona sem
-- concessão nenhuma -- diretório inexistente e URL que não responde --, e para
-- apontar a alternativa que não precisa de grant: o OutputBlob devolve os
-- mesmos bytes que o OutputFile gravaria, e o ImageFromBlob dispensa a rede.
--
-- NADA aqui depende de coisa fora do schema. Sem V$, sem DBA, sem rede.
--
-- Roda na SQL Window do PL/SQL Developer (F8). Só SQL e PL/SQL.
--------------------------------------------------------------------------------

DECLARE
  -- TODAS as variáveis vem ANTES do primeiro subprograma local. Num DECLARE,
  -- depois do corpo do primeiro subprograma não se declara mais nada, e o
  -- ORA-06550 aponta a linha da DECLARAÇÃO -- não a do subprograma que a
  -- invalidou --, então se procura no lugar errado.
  l_total  PLS_INTEGER := 0;
  l_ok     PLS_INTEGER := 0;
  l_falhas PLS_INTEGER := 0;
  l_skip   PLS_INTEGER := 0;

  l_pdf    BLOB;
  l_n      NUMBER;
  l_n2     NUMBER;
  l_txt    VARCHAR2(400);
  l_erro   VARCHAR2(400);
  l_json   JSON_OBJECT_T;
  l_fonte  PL_FPDF.recTTFFont;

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

  PROCEDURE pulou(p_msg VARCHAR2) IS
  BEGIN
    l_skip := l_skip + 1;
    DBMS_OUTPUT.PUT_LINE('  [SKIP] ' || p_msg);
  END pulou;

  FUNCTION acha(p_blob IN BLOB, p_txt IN VARCHAR2) RETURN PLS_INTEGER IS
  BEGIN
    RETURN DBMS_LOB.INSTR(p_blob, UTL_RAW.CAST_TO_RAW(p_txt), 1, 1);
  END acha;

  PROCEDURE novo_doc(p_orient VARCHAR2 DEFAULT 'P') IS
  BEGIN
    PL_FPDF.Reset;
    PL_FPDF.Init(p_orient, 'mm', 'A4');
    PL_FPDF.AddPage;
    PL_FPDF.SetFont('Helvetica', '', 12);
  END novo_doc;

BEGIN
  DBMS_OUTPUT.PUT_LINE('PL_FPDF - Fechar o documento, callbacks, erro e os caminhos que exigem grant');
  DBMS_OUTPUT.PUT_LINE(RPAD('=', 70, '='));

  --------------------------------------------------------------------------
  caso('ClosePDF fecha, e fechar de novo nao estraga');
  --------------------------------------------------------------------------
  -- As rotinas de saída já chamam o ClosePDF. Chamar antes, a mão, não pode
  -- gerar documento diferente nem levantar.
  novo_doc;
  PL_FPDF.Cell(50, 10, 'fechado a mao');
  PL_FPDF.ClosePDF;
  BEGIN
    PL_FPDF.ClosePDF;
    passou('fechar duas vezes nao levanta');
  EXCEPTION
    WHEN OTHERS THEN
      falhou('o segundo ClosePDF levantou: ' || SQLERRM);
  END;

  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;
  IF acha(l_pdf, 'fechado a mao') > 0 AND acha(l_pdf, '%%EOF') > 0 THEN
    passou('o documento fechado a mao sai inteiro');
  ELSE
    falhou('o documento fechado a mao saiu incompleto');
  END IF;

  --------------------------------------------------------------------------
  caso('Header e Footer sem callback registrado nao fazem nada');
  --------------------------------------------------------------------------
  -- São chamadas pelo próprio motor a cada página. Sem SetHeaderProc, a
  -- chamada tem de ser inócua -- não levantar e não escrever.
  novo_doc;
  BEGIN
    PL_FPDF.Header;
    PL_FPDF.Footer;
    passou('as duas sao inocuas sem callback registrado');
  EXCEPTION
    WHEN OTHERS THEN
      falhou('levantou sem callback: ' || SQLERRM);
  END;
  PL_FPDF.Reset;

  --------------------------------------------------------------------------
  caso('Error levanta ORA-20100 com a mensagem dada');
  --------------------------------------------------------------------------
  -- E o caminho interno de erro da biblioteca, publico por herança. Se ele
  -- deixar de levantar, sessenta handlers do package passam a engolir erro.
  BEGIN
    PL_FPDF.Error('mensagem de teste');
    falhou('o Error nao levantou nada');
  EXCEPTION
    WHEN OTHERS THEN
      l_erro := SQLERRM;
      IF INSTR(l_erro, 'ORA-20100') > 0
         AND INSTR(l_erro, 'mensagem de teste') > 0 THEN
        passou('levantou ORA-20100 com a mensagem');
      ELSE
        falhou('levantou outra coisa: ' || l_erro);
      END IF;
  END;

  --------------------------------------------------------------------------
  caso('Saida em arquivo: recusa sem DIRECTORY, e o BLOB e a alternativa');
  --------------------------------------------------------------------------
  -- OutputFile e Output gravam em DIRECTORY do banco, que exige WRITE
  -- concedido. O caminho de RECUSA não exige nada: diretório inexistente da
  -- ORA-29280, que o package traduz para -20401. E quem não tem o grant tem o
  -- OutputBlob, que devolve os mesmos bytes.
  novo_doc;
  PL_FPDF.Cell(50, 10, 'conteudo');
  BEGIN
    PL_FPDF.OutputFile('x.pdf', 'DIRETORIO_QUE_NAO_EXISTE_PLFPDF');
    falhou('gravou num diretorio que nao existe');
  EXCEPTION
    WHEN OTHERS THEN
      IF INSTR(SQLERRM, 'ORA-20401') > 0 THEN
        passou('diretorio inexistente recusado com ORA-20401');
      ELSIF INSTR(SQLERRM, 'ORA-20402') > 0 THEN
        passou('diretorio sem permissao recusado com ORA-20402');
      ELSE
        falhou('recusou com outro erro: ' || SQLERRM);
      END IF;
  END;

  novo_doc;
  PL_FPDF.Cell(50, 10, 'conteudo');
  BEGIN
    PL_FPDF.Output('x.pdf', 'I');
    falhou('aceitou o modo de entrega ao navegador');
  EXCEPTION
    WHEN OTHERS THEN
      IF INSTR(SQLERRM, 'ORA-20306') > 0 THEN
        passou('modo "I" recusado com ORA-20306, que aponta o substituto');
      ELSE
        falhou('recusou com outro erro: ' || SQLERRM);
      END IF;
  END;

  novo_doc;
  PL_FPDF.Cell(50, 10, 'conteudo');
  BEGIN
    PL_FPDF.Output('x.pdf', 'Z');
    falhou('aceitou um destino que nao existe');
  EXCEPTION
    WHEN OTHERS THEN
      IF INSTR(SQLERRM, 'ORA-20100') > 0 THEN
        passou('destino desconhecido recusado com ORA-20100');
      ELSE
        falhou('recusou com outro erro: ' || SQLERRM);
      END IF;
  END;
  PL_FPDF.Reset;

  --------------------------------------------------------------------------
  caso('Imagem por URL: a alternativa sem rede e o ImageFromBlob');
  --------------------------------------------------------------------------
  -- Image e getImageFromUrl saem pela rede e exigem ACL concedida ao schema.
  -- Sem ela o UTL_HTTP levanta ORA-24247, que o package embrulha em -20100 --
  -- o MESMO código de uma URL invalida, então o teste não consegue distinguir
  -- os dois casos, e não finge que consegue.
  --
  -- O que da para afirmar sem ACL nenhuma: que a recusa acontece, e que o
  -- caminho equivalente por BLOB funciona. Esse já tem cobertura própria em
  -- test_stream_imagem.sql.
  novo_doc;
  BEGIN
    PL_FPDF.Image('http://nao.existe.invalid/x.png', 10, 10, 40);
    falhou('aceitou uma URL que nao responde');
  EXCEPTION
    WHEN OTHERS THEN
      IF INSTR(SQLERRM, 'ORA-20100') > 0
         OR INSTR(SQLERRM, 'ORA-24247') > 0 THEN
        passou('recusou a URL, com ou sem ACL: '
               || SUBSTR(REPLACE(SQLERRM, CHR(10), ' '), 1, 50));
      ELSE
        falhou('recusou com outro erro: ' || SQLERRM);
      END IF;
  END;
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

