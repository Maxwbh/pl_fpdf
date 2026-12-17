--------------------------------------------------------------------------------
-- PL_FPDF — exemplo: um relatório de uma página com CARIMBO DE INTEGRIDADE
--
-- O boleto prova grade, o ingresso prova cor e símbolos. Este prova o que vem
-- DEPOIS de gerar: o documento pronto recebe um carimbo que diz o SHA-256 do
-- original e o autentica com uma chave, sem mudar um byte do que foi gerado.
--
--   * a página: cabeçalho, emitente e destinatário, quatro indicadores, uma
--     tabela de notas com total e um gráfico de barras por região;
--   * StampPDF: nível B (HMAC-SHA256 com chave), layout 'complete', com QR
--     Code que leva o hash do original para a página de validação;
--   * VerifyStamp: confere o carimbado e diz o motivo quando não confere.
--
-- Como rodar: abra na SQL Window do PL/SQL Developer e execute com F8. O PDF
-- carimbado fica no BLOB `l_pdf`; grave numa tabela, devolva por uma função ou
-- escreva com UTL_FILE, conforme o seu caso.
--
-- A CHAVE: aqui ela está no código só para o exemplo rodar sozinho. Em
-- produção ela vem de onde as suas chaves já moram (wallet, cofre, tabela
-- protegida), nunca do fonte. O PL_FPDF não a grava no PDF nem a guarda.
--
-- Os números chegam prontos, como qualquer dado que o chamador passa: somar,
-- agrupar e conferir faturamento são regras de negócio, e não de uma
-- biblioteca de PDF. O exemplo soma só para montar o total do rodapé.
--------------------------------------------------------------------------------

DECLARE
  l_original BLOB;
  l_pdf      BLOB;
  l_chave    RAW(64) := UTL_RAW.CAST_TO_RAW('chave-de-demonstracao-com-32-bytes');
  l_res      JSON_OBJECT_T;

  -- Cores: o azul-marinho e o laranja do próprio projeto.
  co_az_r CONSTANT NUMBER := 13;   co_az_g CONSTANT NUMBER := 25;
  co_az_b CONSTANT NUMBER := 44;
  co_lj_r CONSTANT NUMBER := 232;  co_lj_g CONSTANT NUMBER := 80;
  co_lj_b CONSTANT NUMBER := 58;
  co_cinza   CONSTANT NUMBER := 216;
  co_zebra   CONSTANT NUMBER := 244;
  co_grafite CONSTANT NUMBER := 68;

  co_x0   CONSTANT NUMBER := 12;     -- margem esquerda
  co_larg CONSTANT NUMBER := 186;    -- largura útil

  TYPE t_nota IS RECORD (dia VARCHAR2(5), nota VARCHAR2(10),
                         cliente VARCHAR2(40), uf VARCHAR2(2),
                         qtde NUMBER, valor NUMBER);
  TYPE t_notas IS TABLE OF t_nota;
  l_notas t_notas := t_notas();
  l_total NUMBER := 0;
  l_qtde  NUMBER := 0;
  l_y     NUMBER;

  -- as larguras das colunas da tabela, somando a largura útil
  TYPE t_cols IS VARRAY(6) OF NUMBER;
  l_cols t_cols := t_cols(18, 24, 82, 12, 20, 30);

  PROCEDURE painel(px NUMBER, py NUMBER, pw NUMBER, ph NUMBER,
                   pr NUMBER, pg NUMBER := NULL, pb NUMBER := NULL) IS
  BEGIN
    PL_FPDF.SetFillColor(pr, NVL(pg, pr), NVL(pb, pr));
    PL_FPDF.Rect(px, py, pw, ph, 'F');
  END painel;

  -- Escreve uma linha. A Cell já tem margem interna de 1 mm dos dois lados,
  -- então a largura passada é a da caixa inteira.
  PROCEDURE linha(px NUMBER, py NUMBER, pw NUMBER, ph NUMBER, ptxt VARCHAR2,
                  pcorpo NUMBER, pest VARCHAR2 := NULL,
                  palin VARCHAR2 := 'L', pr NUMBER := 0,
                  pg NUMBER := NULL, pb NUMBER := NULL) IS
  BEGIN
    PL_FPDF.SetTextColor(pr, NVL(pg, pr), NVL(pb, pr));
    PL_FPDF.SetFont('Arial', pest, pcorpo);
    PL_FPDF.SetXY(px, py);
    PL_FPDF.Cell(pw, ph, ptxt, '0', 0, palin);
  END linha;

  FUNCTION reais(p NUMBER) RETURN VARCHAR2 IS
  BEGIN
    RETURN TO_CHAR(p, 'FM999G999G990D00', 'NLS_NUMERIC_CHARACTERS='',.''');
  END reais;

  PROCEDURE nota(pdia VARCHAR2, pnota VARCHAR2, pcliente VARCHAR2,
                 puf VARCHAR2, pqtde NUMBER, pvalor NUMBER) IS
  BEGIN
    l_notas.EXTEND;
    l_notas(l_notas.LAST).dia     := pdia;
    l_notas(l_notas.LAST).nota    := pnota;
    l_notas(l_notas.LAST).cliente := pcliente;
    l_notas(l_notas.LAST).uf      := puf;
    l_notas(l_notas.LAST).qtde    := pqtde;
    l_notas(l_notas.LAST).valor   := pvalor;
  END nota;

  -- um indicador: rótulo pequeno em cima, valor grande embaixo
  PROCEDURE indicador(px NUMBER, prot VARCHAR2, pval VARCHAR2) IS
  BEGIN
    painel(px, 72, 44, 18, co_zebra);
    painel(px, 72, 1.2, 18, co_lj_r, co_lj_g, co_lj_b);
    linha(px + 3, 74, 40, 4, prot, 7, NULL, 'L', co_grafite);
    linha(px + 3, 80, 40, 7, pval, 13, 'B', 'L', co_az_r, co_az_g, co_az_b);
  END indicador;

  -- uma barra do gráfico, com o rótulo à esquerda e o valor à direita
  PROCEDURE barra(py NUMBER, prot VARCHAR2, pval NUMBER, pmax NUMBER) IS
    l_w NUMBER := 120 * pval / pmax;
  BEGIN
    linha(co_x0, py, 30, 6, prot, 8, NULL, 'L', co_grafite);
    painel(co_x0 + 30, py + 1, l_w, 4, co_az_r, co_az_g, co_az_b);
    linha(co_x0 + 31 + l_w, py, 34, 6, 'R$ ' || reais(pval), 8, 'B');
  END barra;
BEGIN
  -- os dados do mês: chegam prontos de quem chama
  nota('03/11', '2026/4411', 'Comercial Horizonte Ltda',          'MG', 12,  8450.00);
  nota('05/11', '2026/4418', 'Distribuidora Serra Azul S.A.',     'SP', 40, 21300.50);
  nota('07/11', '2026/4425', 'Mercado Bom Preço Eireli',          'MG',  6,  2980.00);
  nota('10/11', '2026/4433', 'Atacadão Vale do Paraíba Ltda',     'SP', 25, 15720.00);
  nota('11/11', '2026/4437', 'Farmácia Central de Contagem',      'MG',  9,  4115.90);
  nota('13/11', '2026/4442', 'Construtora Três Marias Ltda',      'MG', 18, 12640.00);
  nota('14/11', '2026/4450', 'Papelaria Ipê Amarelo',             'GO',  4,  1385.40);
  nota('17/11', '2026/4458', 'Rede Sul de Supermercados S.A.',    'PR', 52, 33870.00);
  nota('18/11', '2026/4461', 'Clínica São Lucas',                 'RJ',  7,  5210.00);
  nota('20/11', '2026/4469', 'Hotel Pampulha Palace',             'MG', 11,  7980.75);
  nota('21/11', '2026/4474', 'Transportadora Rio Doce Ltda',      'ES', 15,  9445.00);
  nota('24/11', '2026/4480', 'Escola Monteiro Lobato',            'RJ',  5,  2760.00);
  nota('25/11', '2026/4486', 'Indústria Metalúrgica Betim S.A.',  'MG', 30, 24150.00);
  nota('27/11', '2026/4491', 'Cooperativa Agro Cerrado',          'GO', 22, 13305.60);
  nota('28/11', '2026/4497', 'Loja Virtual Casa & Cia',           'SC', 14,  6890.00);
  nota('30/11', '2026/4502', 'Prefeitura de Sete Lagoas',         'MG', 20, 11200.00);

  FOR i IN 1 .. l_notas.COUNT LOOP
    l_total := l_total + l_notas(i).valor;
    l_qtde  := l_qtde + l_notas(i).qtde;
  END LOOP;

  PL_FPDF.ClearPDFCache;
  PL_FPDF.Init('P', 'mm', 'A4');
  -- Título e autor SEM acento, por enquanto: o /Info ainda grava o texto em
  -- UTF-8 cru e desloca a xref, e o StampPDF recusa o arquivo (issue #19). O
  -- texto da PÁGINA pode ter acento: ele passa pela conversão WinAnsi.
  PL_FPDF.SetTitle('Relatorio de faturamento - novembro/2026');
  PL_FPDF.SetAuthor('M&S do Brasil Ltda');
  PL_FPDF.SetLineWidth(0.2);
  PL_FPDF.AddPage();

  -- cabeçalho: faixa azul com o título em branco e o número do documento
  painel(co_x0, 12, co_larg, 26, co_az_r, co_az_g, co_az_b);
  linha(16, 15, 130, 9, 'Relatório de faturamento', 18, 'B', 'L', 255);
  linha(16, 25, 130, 5, 'Competência: novembro de 2026 - todas as filiais', 9,
        NULL, 'L', 255);
  linha(16, 31, 130, 4, 'Emitido em 01/12/2026 pela controladoria', 7, NULL,
        'L', 255);
  linha(140, 17, 54, 4, 'Documento', 7, NULL, 'R', 255);
  linha(140, 22, 54, 7, 'FAT-2026/11', 13, 'B', 'R', co_lj_r, co_lj_g, co_lj_b);

  -- emitente e destinatário, lado a lado
  painel(co_x0, 42, 91, 26, co_zebra);
  linha(15, 44, 85, 4, 'EMITENTE', 7, 'B', 'L', co_grafite);
  linha(15, 49, 85, 5, 'M&S do Brasil Ltda', 10, 'B');
  linha(15, 55, 85, 4, 'CNPJ 00.000.000/0001-00 (fictício)', 8);
  linha(15, 60, 85, 4, 'Rua das Acácias, 120 - Sete Lagoas, MG', 8);
  painel(107, 42, 91, 26, co_zebra);
  linha(110, 44, 85, 4, 'DESTINATÁRIO', 7, 'B', 'L', co_grafite);
  linha(110, 49, 85, 5, 'Diretoria Financeira', 10, 'B');
  linha(110, 55, 85, 4, 'Centro de custo 4100 - Consolidação', 8);
  linha(110, 60, 85, 4, 'Uso interno - distribuição restrita', 8);

  -- quatro indicadores
  indicador(co_x0,   'Faturamento bruto', 'R$ ' || reais(l_total));
  indicador(co_x0 + 47.33, 'Notas emitidas', TO_CHAR(l_notas.COUNT));
  indicador(co_x0 + 94.67, 'Itens faturados', TO_CHAR(l_qtde));
  indicador(co_x0 + 142,   'Ticket médio',
            'R$ ' || reais(ROUND(l_total / l_notas.COUNT, 2)));

  -- a tabela: cabeçalho azul, linhas zebradas e o total no fim
  l_y := 96;
  linha(co_x0, l_y - 1, co_larg, 5, 'Notas fiscais emitidas no mês', 10, 'B',
        'L', co_az_r, co_az_g, co_az_b);
  l_y := l_y + 6;
  painel(co_x0, l_y, co_larg, 6.5, co_az_r, co_az_g, co_az_b);
  PL_FPDF.SetTextColor(255, 255, 255);
  PL_FPDF.SetFont('Arial', 'B', 8);
  PL_FPDF.SetXY(co_x0, l_y);
  PL_FPDF.Cell(l_cols(1), 6.5, 'Data',      '0', 0, 'C');
  PL_FPDF.Cell(l_cols(2), 6.5, 'Nota',      '0', 0, 'C');
  PL_FPDF.Cell(l_cols(3), 6.5, 'Cliente',   '0', 0, 'L');
  PL_FPDF.Cell(l_cols(4), 6.5, 'UF',        '0', 0, 'C');
  PL_FPDF.Cell(l_cols(5), 6.5, 'Itens',     '0', 0, 'R');
  PL_FPDF.Cell(l_cols(6), 6.5, 'Valor (R$)', '0', 0, 'R');
  l_y := l_y + 6.5;

  PL_FPDF.SetTextColor(0, 0, 0);
  PL_FPDF.SetFont('Arial', NULL, 8);
  FOR i IN 1 .. l_notas.COUNT LOOP
    IF MOD(i, 2) = 0 THEN
      painel(co_x0, l_y, co_larg, 5.5, co_zebra);
    END IF;
    PL_FPDF.SetXY(co_x0, l_y);
    PL_FPDF.Cell(l_cols(1), 5.5, l_notas(i).dia,     '0', 0, 'C');
    PL_FPDF.Cell(l_cols(2), 5.5, l_notas(i).nota,    '0', 0, 'C');
    PL_FPDF.Cell(l_cols(3), 5.5, l_notas(i).cliente, '0', 0, 'L');
    PL_FPDF.Cell(l_cols(4), 5.5, l_notas(i).uf,      '0', 0, 'C');
    PL_FPDF.Cell(l_cols(5), 5.5, TO_CHAR(l_notas(i).qtde), '0', 0, 'R');
    PL_FPDF.Cell(l_cols(6), 5.5, reais(l_notas(i).valor),  '0', 0, 'R');
    l_y := l_y + 5.5;
  END LOOP;

  PL_FPDF.SetDrawColor(co_az_r, co_az_g, co_az_b);
  PL_FPDF.SetLineWidth(0.4);
  PL_FPDF.Line(co_x0, l_y, co_x0 + co_larg, l_y);
  PL_FPDF.SetLineWidth(0.2);
  PL_FPDF.SetFont('Arial', 'B', 9);
  PL_FPDF.SetXY(co_x0, l_y + 0.5);
  PL_FPDF.Cell(l_cols(1) + l_cols(2) + l_cols(3) + l_cols(4), 6.5, 'Total',
               '0', 0, 'R');
  PL_FPDF.Cell(l_cols(5), 6.5, TO_CHAR(l_qtde),  '0', 0, 'R');
  PL_FPDF.Cell(l_cols(6), 6.5, reais(l_total),   '0', 0, 'R');

  -- o gráfico: faturamento por região, barras proporcionais ao maior valor.
  -- Os totais por região também chegam prontos.
  l_y := 212;
  linha(co_x0, l_y, co_larg, 5, 'Faturamento por região', 10, 'B', 'L',
        co_az_r, co_az_g, co_az_b);
  barra(l_y + 7,  'Minas Gerais',    71516.65, 71516.65);
  barra(l_y + 14, 'São Paulo',       37020.50, 71516.65);
  barra(l_y + 21, 'Sul (PR e SC)',   40760.00, 71516.65);
  barra(l_y + 28, 'Centro-Oeste',    14691.00, 71516.65);
  barra(l_y + 35, 'RJ e ES',         17415.00, 71516.65);

  -- o rodapé fica acima do carimbo, que vem na revisão incremental
  PL_FPDF.SetDrawColor(co_cinza, co_cinza, co_cinza);
  PL_FPDF.Line(co_x0, 255, co_x0 + co_larg, 255);
  linha(co_x0, 256, co_larg, 4,
        'Este relatório leva carimbo de integridade: o QR Code abaixo leva '
        || 'à validação do arquivo.', 7, NULL, 'L', co_grafite);

  l_original := PL_FPDF.OutputBlob();
  PL_FPDF.ClearPDFCache;
  PL_FPDF.Reset;

  -- o carimbo: nível B (com chave), quatro linhas e QR Code, alinhado à
  -- margem do relatório. O original continua byte a byte dentro do carimbado.
  l_pdf := PL_FPDF.StampPDF(
             l_original,
             JSON_OBJECT_T('{"appearance": {"layout": "complete",'
                        || ' "language": "pt-BR"},'
                        || ' "qr": {"enabled": true,'
                        || ' "url": "https://exemplo.com.br/valida?h={hash}"},'
                        || ' "position": {"x": 12, "y": 262, "unit": "mm"}}'),
             l_chave);
  DBMS_OUTPUT.PUT_LINE('SHA-256 do original: '
                       || PL_FPDF.GetStampInfo().get_string('original_sha256'));

  -- e a conferência: valid true, ou false com o motivo, sem levantar erro
  l_res := PL_FPDF.VerifyStamp(l_pdf, l_chave);
  DBMS_OUTPUT.PUT_LINE('conferência: ' || l_res.get_string('reason')
                       || ' (' || DBMS_LOB.GETLENGTH(l_pdf) || ' bytes)');
END;
/
