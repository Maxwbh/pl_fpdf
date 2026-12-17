--------------------------------------------------------------------------------
-- PL_FPDF — exemplo: CARIMBO DE STATUS (Aprovado, Rascunho, Conferido, Cancelado)
--
-- Quatro documentos curtos, um por página, cada um com o carimbo do seu
-- estado, como sairiam de um sistema de compras:
--
--   1. pedido de compra APROVADO: carimbo verde logo abaixo dos itens, com
--      data e quem aprovou (StatusStamp, no documento em geração);
--   2. minuta de contrato em RASCUNHO: faixa diagonal cinza, quase
--      transparente, que não esconde o texto;
--   3. laudo de recebimento CONFERIDO: selo circular azul, com texto curvo;
--   4. nota de débito CANCELADA depois de emitida: o PDF pronto é carregado e
--      recebe o carimbo vermelho, desgastado e riscado (AddStatusStamp).
--
-- Como rodar: abra na SQL Window do PL/SQL Developer e execute com F8. O PDF
-- fica no BLOB `l_pdf`; grave numa tabela, devolva por uma função ou escreva
-- com UTL_FILE, conforme o seu caso.
--
-- Se o documento também leva o carimbo de integridade (StampPDF), o status
-- vem ANTES: o carimbo de integridade é o último passo.
--------------------------------------------------------------------------------

DECLARE
  l_gerado BLOB;
  l_pdf    BLOB;

  -- Cabeçalho e corpo comuns aos quatro documentos: uma faixa azul-marinho
  -- com o título, o número no canto e algumas linhas de conteúdo.
  PROCEDURE documento(p_titulo IN VARCHAR2, p_numero IN VARCHAR2,
                      p_linhas IN VARCHAR2) IS
    l_resto VARCHAR2(4000) := p_linhas;
    l_p     PLS_INTEGER;
  BEGIN
    PL_FPDF.AddPage;
    PL_FPDF.SetFillColor(13, 25, 44);
    PL_FPDF.Rect(0, 0, 210, 32, 'F');
    PL_FPDF.SetTextColor(255, 255, 255);
    PL_FPDF.SetFont('Helvetica', 'B', 18);
    PL_FPDF.SetXY(15, 10);
    PL_FPDF.Cell(120, 9, p_titulo);
    PL_FPDF.SetFont('Helvetica', '', 10);
    PL_FPDF.SetXY(15, 19);
    PL_FPDF.Cell(120, 6, 'M&S do Brasil Ltda - Sete Lagoas, MG');
    PL_FPDF.SetTextColor(232, 80, 58);
    PL_FPDF.SetFont('Helvetica', 'B', 12);
    PL_FPDF.SetXY(140, 13);
    PL_FPDF.Cell(55, 8, p_numero, '0', 0, 'R');

    PL_FPDF.SetTextColor(40, 40, 40);
    PL_FPDF.SetFont('Helvetica', '', 11);
    PL_FPDF.SetXY(15, 45);
    -- as linhas chegam separadas por '|'
    LOOP
      l_p := INSTR(l_resto, '|');
      PL_FPDF.SetX(15);
      PL_FPDF.Cell(180, 8, CASE WHEN l_p = 0 THEN l_resto
                                ELSE SUBSTR(l_resto, 1, l_p - 1) END,
                   'B', 1);
      EXIT WHEN l_p = 0;
      l_resto := SUBSTR(l_resto, l_p + 1);
    END LOOP;
  END documento;
BEGIN
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.SetTitle('Carimbo de status - exemplos');

  -- 1. aprovado: verde, inclinado, abaixo dos itens. O centro é dado em mm a
  --    partir do canto superior esquerdo; "topo-direita" cairia sobre a faixa
  --    escura do cabeçalho.
  documento('Pedido de compra', 'PC-2026/4471',
            'Fornecedor: Distribuidora Serra Azul S.A.'
            || '|Centro de custo: 4100 - Consolidação'
            || '|Itens: 12 - papel A4, toner, pastas suspensas'
            || '|Valor total: R$ 8.450,00'
            || '|Entrega: até 22/12/2026');
  PL_FPDF.StatusStamp('APROVADO', JSON_OBJECT_T(
    '{"position": {"x": 150, "y": 108},'
    || ' "lines": ["17/12/2026 14:32", "por Diretoria Financeira"]}'));

  -- 2. rascunho: a faixa diagonal é o padrão do RASCUNHO
  documento('Minuta de contrato', 'CT-2026/0042',
            'Contratante: M&S do Brasil Ltda'
            || '|Contratada: Transportadora Rio Doce Ltda'
            || '|Objeto: transporte de cargas entre as filiais'
            || '|Vigência: 12 meses'
            || '|Cláusulas em revisão pelo jurídico');
  PL_FPDF.StatusStamp('RASCUNHO');

  -- 3. conferido: selo circular azul, com texto curvo em cima e embaixo
  documento('Laudo de recebimento', 'LR-2026/0310',
            'Pedido: PC-2026/4471'
            || '|Volumes recebidos: 12 de 12'
            || '|Avarias: nenhuma'
            || '|Conferente: almoxarifado central');
  PL_FPDF.StatusStamp('PERSONALIZADO', JSON_OBJECT_T(
    '{"text": "CONFERIDO", "style": "selo", "color": "1F4E9C",'
    || ' "position": {"x": 160, "y": 95}, "angle": -10,'
    || ' "lines": ["ALMOXARIFADO", "17 DEZ 2026"]}'));

  -- 4. a nota de débito sai sem status...
  documento('Nota de débito', 'ND-2026/0007',
            'Cliente: Cooperativa Agro Cerrado'
            || '|Referência: frete de novembro/2026'
            || '|Valor: R$ 1.385,40'
            || '|Vencimento: 05/01/2027');
  l_gerado := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  -- ... e é cancelada depois: o PDF pronto recebe o carimbo. CANCELADO já vem
  -- vermelho, com desgaste de tinta e o X de canto a canto.
  PL_FPDF.LoadPDF(l_gerado);
  PL_FPDF.AddStatusStamp('CANCELADO', JSON_OBJECT_T(
    '{"pages": "4", "lines": ["17/12/2026 - emitida em duplicidade"]}'));
  l_pdf := PL_FPDF.OutputModifiedPDF();
  PL_FPDF.ClearPDFCache;
END;
/
