# PL_FPDF — Referência Completa de Uso

**Versão:** 3.4.0 | **Oracle:** 19c+ | **Licença:** MIT

> Guia oficial de todas as funcionalidades do PL_FPDF: o que cada API faz e como usá-la.
> Versão navegável no site: [maxwbh.github.io/pl_fpdf/api.html](https://maxwbh.github.io/pl_fpdf/api.html) ·
> English version: [DOCUMENTATION_EN.md](DOCUMENTATION_EN.md)

## Índice

1. [Instalação e ciclo de vida](#1-instalação-e-ciclo-de-vida)
2. [Páginas e posicionamento](#2-páginas-e-posicionamento)
3. [Fontes e UTF-8](#3-fontes-e-utf-8)
4. [Escrita de texto](#4-escrita-de-texto)
5. [Cores e desenho](#5-cores-e-desenho)
6. [Imagens](#6-imagens)
7. [Links](#7-links)
8. [Cabeçalho e rodapé](#8-cabeçalho-e-rodapé)
9. [QR Code e código de barras](#9-qr-code-e-código-de-barras)
10. [Metadados e configuração do documento](#10-metadados-e-configuração-do-documento)
11. [Saída (gerar o PDF)](#11-saída-gerar-o-pdf)
12. [Manipulação de PDF existente](#12-manipulação-de-pdf-existente)
13. [Overlays (texto/imagem sobre PDF existente)](#13-overlays)
14. [Multi-PDF: merge, split e extração](#14-multi-pdf-merge-split-e-extração)
15. [Segurança e criptografia](#15-segurança-e-criptografia)
16. [Carimbo de integridade](#16-carimbo-de-integridade)
17. [Carimbo de status](#17-carimbo-de-status)
18. [Diagnóstico e utilidades](#18-diagnóstico-e-utilidades)
19. [Migração entre versões](#19-migração-entre-versões)
20. [Códigos de erro](#20-códigos-de-erro)

---

## Como passar parâmetros

Todas as APIs aceitam as duas notações do PL/SQL:

```sql
-- Posicional (ordem da assinatura)
PL_FPDF.Cell(0, 10, 'Olá', '1', 1, 'C');

-- Nomeada (recomendada: legível e imune a mudanças de ordem)
PL_FPDF.Cell(
  pw      => 0,        -- largura; 0 = até a margem direita
  ph      => 10,       -- altura da célula
  ptxt    => 'Olá',
  pborder => '1',      -- '0' | '1' | combinação de 'L','T','R','B'
  pln     => 1,        -- 0 = cursor à direita | 1 = próxima linha | 2 = abaixo
  palign  => 'C'       -- 'L' | 'C' | 'R'
);

-- Misturada (posicionais primeiro, nomeados depois)
PL_FPDF.Cell(0, 10, 'Olá', palign => 'C');
```

Convenções recorrentes na biblioteca:

| Convenção | Significado | Exemplo |
|-----------|-------------|---------|
| Parâmetro com `DEFAULT` | Pode ser omitido | `AddPage()` = `AddPage(NULL, NULL, 0)` |
| Cores `r, g, b` | RGB 0–255; só `r` = tom de cinza | `SetFillColor(230, 230, 230)` |
| Medidas | Na unidade do `Init` (mm, cm, pt, in); largura/altura `0` = automático/proporcional | `Cell(0, 10, ...)`, `Image(..., pWidth => 40, pHeight => 0)` |
| Faixas de páginas `VARCHAR2` | Lista e intervalos; `'ALL'` = todas; `'21-'` = até o fim | `'1,3-5,10'` |
| Opções em `JSON_OBJECT_T` | Chaves opcionais; ausentes assumem o padrão | `l_op.put('opacity', 0.5)` |
| Coordenadas de overlay | Pontos PDF (1 pt = 1/72"), Y de baixo para cima | `OverlayText(1, 'OK', 400, 700)` |
| Booleanos | `TRUE`/`FALSE` do PL/SQL | `SetAutoPageBreak(TRUE, 15)` |

---

## 1. Instalação e ciclo de vida

Instalar, conferir a instalação, dar acesso a outros schemas, atualizar e
desinstalar: [INSTALLATION.md](INSTALLATION.md). Em resumo, baixe
`dist/pl_fpdf_install.sql` e execute — é um arquivo só, com os dois packages na
ordem de dependência, e só SQL.

```sql
-- Verificar: a versão sai na aba Output (no SQL*Plus, SET SERVEROUTPUT ON).
-- Em SELECT não dá: constante de package só se lê em PL/SQL (PLS-221)
BEGIN
  DBMS_OUTPUT.PUT_LINE(PL_FPDF.co_version);  -- 3.4.0
END;
/

-- Os dois objetos precisam sair VALID
SELECT object_name, object_type, status FROM user_objects
 WHERE object_name IN ('PL_FPDF', 'PL_FPDF_UTIL');
```

### Init — inicia um documento novo

```sql
PL_FPDF.Init(
  p_orientation => 'P',      -- 'P' portrait, retrato | 'L' landscape, paisagem
  p_unit        => 'mm',     -- 'mm', 'cm', 'pt', 'in'
  p_format      => 'A4',     -- 'A4', 'A3', 'A5', 'Letter', 'Legal'
  p_encoding    => 'UTF-8'
);
```

Toda geração começa por `Init`. O estado vive na sessão (package-only, sem tabelas).

### Reset — limpa tudo

```sql
PL_FPDF.Reset;  -- libera CLOBs temporários e zera o estado
```

Use ao final de jobs longos ou entre documentos em loop.

### IsInitialized

```sql
IF NOT PL_FPDF.IsInitialized THEN PL_FPDF.Init; END IF;
```

---

## 2. Páginas e posicionamento

| API | O que faz |
|-----|-----------|
| `AddPage(p_orientation, p_format, p_rotation)` | Nova página; parâmetros NULL herdam do `Init`. Rotação: 0/90/180/270 |
| `SetPage(p_page_number)` | Volta a uma página existente para escrever nela |
| `GetCurrentPage` / `PageNo` | Página ativa / total corrente |
| `SetMargins(left, top, right)` | Margens; também `SetLeftMargin`, `SetTopMargin`, `SetRightMargin` |
| `SetAutoPageBreak(pauto, pMargin)` | Quebra automática ao atingir a margem inferior |
| `Ln(h)` | Pula linha (altura `h`, ou a última usada) |
| `GetX`/`SetX`, `GetY`/`SetY`, `SetXY` | Cursor de escrita em unidades do documento |

```sql
PL_FPDF.Init(p_orientation => 'P', p_unit => 'mm', p_format => 'A4');

PL_FPDF.SetMargins(
  left  => 20,                 -- margem esquerda (mm, unidade do Init)
  top   => 15,                 -- margem superior
  right => 20                  -- omitido/-1 = igual à esquerda
);
PL_FPDF.SetAutoPageBreak(
  pauto   => TRUE,             -- quebra automática ao chegar ao fim
  pMargin => 15                -- distância da borda inferior que dispara a quebra
);

PL_FPDF.AddPage;                                 -- página 1 (herda tudo do Init)
PL_FPDF.AddPage(p_orientation => 'L');           -- página 2 em paisagem
PL_FPDF.AddPage(p_format => 'A5', p_rotation => 90);  -- página 3: A5 rotacionada

PL_FPDF.SetPage(1);            -- volta a escrever na página 1
PL_FPDF.SetXY(x => 20, y => 40);   -- posiciona o cursor
```

---

## 3. Fontes e UTF-8

### Fontes padrão

```sql
PL_FPDF.SetFont('Arial', 'B', 16);   -- família, estilo ('', 'B', 'I', 'BI', 'U'), tamanho pt
PL_FPDF.SetFontSize(11);             -- muda só o tamanho
```

Famílias core: `Arial/Helvetica`, `Times`, `Courier`, `Symbol`, `ZapfDingbats`.

### Fontes TrueType (acentuação completa, fontes corporativas)

```sql
-- Carregar TTF de um BLOB (ex.: tabela de assets)
PL_FPDF.AddTTFFont(
  p_font_name => 'Roboto',
  p_font_blob => l_ttf_blob,
  p_encoding  => 'UTF-8',
  p_embed     => TRUE        -- embutir no PDF
);

-- Ou direto de um DIRECTORY Oracle
PL_FPDF.LoadTTFFromFile('Roboto', 'Roboto-Regular.ttf', 'FONTS_DIR');

PL_FPDF.SetFont('Roboto', '', 12);
```

Auxiliares: `IsTTFFontLoaded(nome)`, `GetTTFFontInfo(nome)`, `ClearTTFFontCache`.

### Acentuação

Nas fontes padrão do PDF — Helvetica, Times, Courier — o texto acentuado sai
correto sem nenhuma chamada: a conversão para a codificação que o documento
declara é feita na saída.

```sql
PL_FPDF.SetFont('Helvetica', '', 12);
PL_FPDF.Cell(0, 10, 'Endereço de cobrança - São Paulo');
```

O alcance é o do WinAnsi: as escritas latinas ocidentais, mais euro, travessão,
aspas curvas e afins. Caractere fora dessa faixa — um ideograma, um emoji — é
**recusado** com `ORA-20203` e a posição, em vez de virar `?` em silêncio. Para
essas escritas, embuta uma fonte TrueType com [AddTTFFont](API_REFERENCE.md#addttffont).

---

## 4. Escrita de texto

### Cell — bloco retangular (a API mais usada)

```sql
PL_FPDF.Cell(
  pw      => 0,          -- largura (0 = até a margem direita)
  ph      => 10,         -- altura
  ptxt    => 'Olá!',
  pborder => '1',        -- '0' sem, '1' moldura, ou 'LTRB' combinados
  pln     => 1,          -- 0 = cursor à direita | 1 = próxima linha | 2 = abaixo
  palign  => 'C',        -- 'L', 'C', 'R'
  pfill   => 0,          -- 1 = preenche com a cor de SetFillColor
  plink   => ''          -- URL ou link interno
);
```

### MultiCell — parágrafo com quebra automática

```sql
l_linhas := PL_FPDF.MultiCell(0, 6, l_texto_longo, '1', 'J');  -- retorna nº de linhas
-- ou a versão procedure, sem retorno
```

### Write — texto fluido (estilo HTML inline)

```sql
PL_FPDF.Write(6, 'Texto que continua ');
PL_FPDF.SetFont('Arial','B');
PL_FPDF.Write(6, 'em negrito');
```

### Texto rotacionado

```sql
PL_FPDF.CellRotated(40, 10, 'VERTICAL', p_rotation => 90);   -- 0/90/180/270
PL_FPDF.WriteRotated(6, 'Diagonal não; apenas retos', p_rotation => 270);
```

### Outros

| API | Uso |
|-----|-----|
| `Text(px, py, ptxt)` | Texto em posição absoluta, sem mover o cursor |
| `GetStringWidth(pstr)` | Largura do texto na fonte atual (para centralizar/medir) |
| `SetLineSpacing(pls)` / `GetLineSpacing` | Espaçamento entre linhas |

---

## 5. Cores e desenho

```sql
PL_FPDF.SetDrawColor(200, 0, 0);      -- contorno (RGB 0-255)
PL_FPDF.SetFillColor(240, 240, 240);  -- preenchimento
PL_FPDF.SetTextColor(0, 0, 0);        -- texto
PL_FPDF.SetLineWidth(0.5);

PL_FPDF.Line(10, 30, 200, 30);
PL_FPDF.Rect(10, 40, 60, 25, 'DF');   -- '' contorno | 'F' preenchido | 'DF' ambos
PL_FPDF.Triangle(50, 100, 20, 'up', 'D');  -- ponta para cima, so contorno
                                      -- (o 4o argumento e a ORIENTACAO,
                                      --  o 5o e o estilo)
PL_FPDF.Poly(l_pontos, TRUE, 'D');    -- polígono por tabela de pontos

PL_FPDF.SetDash(2, 2);                       -- tracejado simples
PL_FPDF.SetLineDashPattern('[3 2] 0');       -- padrão PDF nativo
```

---

## 6. Imagens

```sql
PL_FPDF.Image(
  pFile   => 'logo.png',    -- nome do arquivo (DIRECTORY) ou URL registrada
  pX      => 10,            -- posição X na unidade do documento
  pY      => 10,            -- posição Y
  pWidth  => 40,            -- largura; 0 = calcula pela altura
  pHeight => 0,             -- altura; 0 = mantém a proporção da largura
  pType   => NULL,          -- 'PNG' | 'JPG' | NULL = autodetecta
  pLink   => NULL           -- URL/link interno opcional (imagem clicável)
);

-- Imagem vinda de URL (via UTL_HTTP)
l_img := PL_FPDF.getImageFromUrl('https://exemplo.com/logo.png');
```

Formatos: **PNG** e **JPEG**. Neste caminho, o de gerar o documento, o PNG tem
de ser sem canal alfa, sem entrelaçamento e de até 8 bits por componente; os
outros são recusados com `ORA-20100`. Para eles, regrave a imagem ou use o
overlay, abaixo, que os aceita.

### O que o overlay de imagem aceita

`OverlayImage` (seção 13) recebe o BLOB direto e cobre mais casos:

| Caso | Como sai |
|------|----------|
| JPEG | entra inteiro, `/DCTDecode` — quem decodifica é o leitor |
| PNG RGB, cinza ou indexado | passa direto, comprimido, de 1 a **16** bits |
| PNG com **canal alfa** | a transparência vira um `/SMask`, porque o PDF não a guarda dentro do pixel |
| PNG **entrelaçado** (Adam7) | as sete passagens são remontadas |

Os dois últimos exigem reprocessar os pixels, e a imagem sai **sem
compressão** — o arquivo fica maior. Esse caminho tem teto de **4 megapixels**;
acima disso `ORA-20823` pede que a imagem seja regravada sem alfa (ou achatada
sobre um fundo) e sem entrelaçar.

Seguem recusados: entrelaçado com menos de 8 bits por componente, e indexado
**e** entrelaçado ao mesmo tempo.

---

## 7. Links

```sql
PL_FPDF.Cell(60, 8, 'Site', plink => 'https://maxwbh.github.io/pl_fpdf/');
PL_FPDF.Link(10, 10, 50, 12, 'https://...');   -- área clicável arbitrária
```

**Só link por URL.** O link interno — que levaria a outra página do mesmo
documento — **não é suportado**: `AddLink`, `SetLink` e um `plink` numérico
levantam `ORA-20601`. O destino interno (`/Dest`) nunca chegou a ser escrito no
arquivo: o trecho que o escreveria saiu comentado no porte original e nunca
voltou, e emiti-lo como estava produzia um PDF malformado, que o leitor recusa.
O `AddLink`, por sua vez, falhava com `ORA-06531` desde a primeira versão,
porque a coleção interna nunca foi inicializada — ou seja, a função nunca
chegou a funcionar. Desde a 3.4.0 os três recusam com mensagem que diz o que
usar no lugar, em vez de gravar arquivo quebrado ou falhar sem explicação.

Uma observação sobre a área clicável: é **uma por página**. Uma segunda chamada
de `Link` na mesma página substitui a primeira.

---

## 8. Cabeçalho e rodapé

Registre procedures suas para rodarem a cada página:

```sql
-- No seu package:
PROCEDURE meu_header(p1 IN VARCHAR2, p2 IN VARCHAR2) IS ...
PROCEDURE meu_footer IS
BEGIN
  PL_FPDF.SetY(-15);
  PL_FPDF.SetFont('Arial','I',8);
  PL_FPDF.Cell(0, 10, 'Página ' || PL_FPDF.PageNo || '/{nb}', 0, 0, 'C');
END;

-- Na geração:
-- tv4000a é um associative array indexado pelo NOME do parâmetro:
-- declare uma variável e preencha por chave (não existe construtor tv4000a(...)).
--   l_p PL_FPDF.tv4000a;
--   l_p('p_titulo') := 'Título';
PL_FPDF.SetHeaderProc('meu_pkg.meu_header', l_p);
PL_FPDF.SetFooterProc('meu_pkg.meu_footer');
PL_FPDF.SetAliasNbPages;   -- habilita o placeholder {nb} = total de páginas
```

---

## 9. QR Code e código de barras

### AddQRCode

```sql
PL_FPDF.AddQRCode(
  p_x => 150, p_y => 20, p_size => 40,
  p_data             => 'https://msbrasil.inf.br',
  p_format           => 'URL',   -- 'TEXT', 'URL', 'PIX', 'VCARD', 'WIFI', 'EMAIL'
  p_error_correction => 'M'      -- 'L'(7%) 'M'(15%) 'Q'(25%) 'H'(30%)
);
```

### AddBarcode

```sql
PL_FPDF.AddBarcode(
  p_x => 30, p_y => 50, p_width => 150, p_height => 20,
  p_code      => 'ABC123456',
  p_type      => 'CODE128',      -- 'CODE128', 'CODE39', 'EAN13', 'EAN8', 'ITF', 'ITF14'
  p_show_text => TRUE
);
```

O `ITF` é o do **boleto bancário**: Interleaved 2 of 5 puro, qualquer quantidade
par de dígitos, sem dígito verificador de simbologia — o de controle do boleto
fica dentro dos 44, na posição 5. O `ITF14` é o caso particular de 14 dígitos,
com verificador próprio.

> **O `p_code` chega pronto.** O `AddBarcode` desenha os dígitos que você passa;
> ele não os calcula. Montar o código de barras de um boleto a partir de banco,
> vencimento, valor e campo livre é regra de cobrança, e fica fora desta
> biblioteca.

> **Exemplo completo:** [`examples/boleto.sql`](../examples/boleto.sql) desenha
> o layout de um boleto inteiro — duas vias, 50 caixas, três variantes de
> Helvetica e o código de barras de 44 dígitos —, tudo em PL/SQL e sem nenhuma
> imagem.

> **QR e código de barras juntos:** [`examples/ticket.sql`](../examples/ticket.sql)
> desenha um ingresso de evento com o mesmo código em duas simbologias — QR
> Code e Code 39 —, em duas páginas e com painéis coloridos.

---

## 10. Metadados e configuração do documento

```sql
PL_FPDF.SetTitle('Relatório Mensal');
PL_FPDF.SetSubject('Fechamento');
PL_FPDF.SetAuthor('M&S do Brasil');
PL_FPDF.SetKeywords('relatorio, oracle, pdf');
PL_FPDF.SetCreator('Meu ERP');

PL_FPDF.SetDisplayMode('fullpage', 'single');  -- zoom e layout iniciais no leitor
PL_FPDF.SetCompression(TRUE);                  -- comprime o conteúdo das páginas

-- Em lote, via JSON:
PL_FPDF.SetDocumentConfig(JSON_OBJECT_T('{"title":"Relatório","author":"M&S"}'));

l_meta := PL_FPDF.GetDocumentMetadata;         -- JSON com os metadados atuais
l_info := PL_FPDF.GetPageInfo(1);              -- dimensões/rotação da página
```

---

## 11. Saída (gerar o PDF)

| API | Quando usar |
|-----|-------------|
| `OutputBlob` / `OutputBlob` **RETURN BLOB** | Padrão: devolve o PDF para gravar em tabela, enviar por e-mail, APEX etc. |
| `OutputFile(p_filename, p_directory)` | Grava direto num DIRECTORY Oracle |
| `ReturnBlob(pname, pdest)` | Compatibilidade com código legado |
| `Output(pname, pdest)` | Compatibilidade FPDF clássica |

```sql
l_pdf := PL_FPDF.OutputBlob;
INSERT INTO documentos (pdf) VALUES (l_pdf);
-- ou
PL_FPDF.OutputFile('relatorio.pdf', 'PDF_DIR');
```

### Entregar o PDF a um navegador

O `Output` com `'I'`, `'D'` ou `'S'` **não existe mais** desde a 2.x: levanta
`ORA-20306`. Aqueles modos mandavam os cabeçalhos HTTP por você. Agora a
biblioteca devolve o BLOB e **quem entrega é a sua aplicação** — inclusive o
cabeçalho.

Isso importa mais do que parece. Sem `Content-Type: application/pdf`, o
navegador pode tratar a resposta como HTML e mostrar o **fonte do PDF na tela**
— `%PDF-1.3`, `3 0 obj`, `stream`. Parece corrupção de caracteres e não é: o
arquivo está perfeito, só chegou rotulado errado.

E o sintoma engana porque **pode depender do navegador**: quando o tipo falta
ou está errado, alguns farejam a assinatura `%PDF-` e corrigem sozinhos, outros
obedecem ao que foi declarado — e o comportamento muda de versão para versão.
O mesmo relatório pode abrir num e quebrar no outro, e o cabeçalho
`X-Content-Type-Options: nosniff` desliga o farejo. Não conte com ele: mande o
`Content-Type` certo.

**Pelo gateway PL/SQL (mod_plsql):**

<!-- exemplo-ilustrativo: precisa do gateway OWA e de um documento montado -->
```sql
DECLARE
  l_pdf BLOB;
BEGIN
  -- ... monta o documento ...
  l_pdf := PL_FPDF.OutputBlob();

  owa_util.mime_header('application/pdf', FALSE);
  htp.p('Content-Length: ' || DBMS_LOB.GETLENGTH(l_pdf));
  htp.p('Content-Disposition: inline; filename="relatorio.pdf"');
  owa_util.http_header_close();
  wpg_docload.download_file(l_pdf);
END;
```

`inline` abre no navegador; `attachment` força o download.

**Por ORDS:** declare o handler como recurso de mídia e devolva
`application/pdf` na coluna de content type.

**Pelo Oracle APEX:** veja a seção [Integração com o Oracle APEX](#integração-com-o-oracle-apex), logo abaixo.

Duas armadilhas que produzem exatamente o mesmo sintoma:

| | |
|---|---|
| **Escrita antes do cabeçalho** | Um `htp.p` de depuração, ou uma mensagem de um `EXCEPTION`, vai para o buffer **antes** dos cabeçalhos e corrompe a resposta inteira |
| **`Content-Length` errado** | Se não bater com o tamanho real, ou faltar, alguns navegadores voltam a adivinhar o tipo |

Para conferir em dez segundos: F12 → aba **Network** → recarregue → clique na
requisição → **Response Headers**. Se o `Content-Type` não for
`application/pdf`, é isso.

### Integração com o Oracle APEX

> **Como estes exemplos foram conferidos.** Homologados no Oracle APEX 24.2,
> com ORDS 24.4 e Oracle 19c Autonomous Database (HU-08): abrir e baixar o PDF, mandar por e-mail e guardar para
> depois, com o PDF, os cabeçalhos HTTP e o anexo certos. No CI eles rodam
> contra *stubs* com as mesmas assinaturas do APEX, que não precisa estar
> instalado.

Três padrões cobrem quase tudo: abrir ou baixar o PDF, mandar por e-mail, e
guardar para depois. Uma regra vale para os três:

> **O documento inteiro numa requisição só.** O estado do PL_FPDF vive na
> sessão do banco, e o APEX atende cada requisição com uma sessão do pool, que
> pode não ser a mesma da anterior. `Init`, o desenho, `OutputBlob` e `Reset`
> no mesmo processo — nunca um documento começado num clique e terminado em
> outro (o sintoma é `ORA-20005`).

Se o PL_FPDF está em outro schema, o *parsing schema* da aplicação precisa do
`GRANT EXECUTE` e de um sinônimo — ver [Instalação §6](INSTALLATION.md#6-usar-a-partir-de-outro-schema).

**1. Abrir ou baixar: um Application Process "On Demand".** Crie em *Shared
Components → Application Processes* um processo `GERAR_PDF`, ponto *Ajax
Callback*, com um item de aplicação `AI_PEDIDO_ID` para o parâmetro:

<!-- exemplo-ilustrativo: precisa do APEX instalado -->
```sql
DECLARE
  l_pdf     BLOB;
  l_arquivo VARCHAR2(200);
BEGIN
  -- Primeiro o documento inteiro. Se algo falhar aqui, nenhum cabeçalho foi
  -- escrito ainda, e o APEX mostra o erro normalmente.
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.AddPage;
  PL_FPDF.SetFont('Helvetica', 'B', 14);
  PL_FPDF.Cell(0, 10, 'Pedido ' || :AI_PEDIDO_ID);
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  -- O nome do arquivo não vem cru do cliente
  l_arquivo := 'pedido_' || REGEXP_REPLACE(:AI_PEDIDO_ID, '[^0-9A-Za-z_-]', '_') || '.pdf';

  sys.htp.init;                                   -- descarta o que já estava no buffer
  sys.owa_util.mime_header('application/pdf', FALSE);
  sys.htp.p('Content-Length: ' || DBMS_LOB.GETLENGTH(l_pdf));
  sys.htp.p('Content-Disposition: inline; filename="' || l_arquivo || '"');
  sys.owa_util.http_header_close;
  sys.wpg_docload.download_file(l_pdf);

  apex_application.stop_apex_engine;              -- o APEX não renderiza mais nada
EXCEPTION
  WHEN apex_application.e_stop_apex_engine THEN
    NULL;   -- é o fim normal: stop_apex_engine encerra levantando esta exceção
  WHEN OTHERS THEN
    PL_FPDF.Reset;
    RAISE;
END;
```

Chame pela URL — num botão (*Redirect to URL*), num link ou num `<iframe>`
para exibir dentro da página:

```
f?p=&APP_ID.:0:&APP_SESSION.:APPLICATION_PROCESS=GERAR_PDF:::AI_PEDIDO_ID:123
```

`inline` abre no navegador; `attachment` força o download. O processo On
Demand **não herda** a autorização da página que o chama: defina o
*Authorization Scheme* no próprio processo.

O mesmo código serve num processo de página disparado por um botão; o
`stop_apex_engine` impede que a página siga para o *branch*.

**2. Mandar por e-mail.** Num processo de página — sem cabeçalho HTTP nenhum:

<!-- exemplo-ilustrativo: precisa do APEX instalado -->
```sql
DECLARE
  l_pdf     BLOB;
  l_mail_id NUMBER;
BEGIN
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.AddPage;
  PL_FPDF.SetFont('Helvetica', '', 12);
  PL_FPDF.Cell(0, 10, 'Seu pedido ' || :P10_PEDIDO_ID);
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  l_mail_id := apex_mail.send(
    p_to   => :P10_EMAIL,
    p_from => 'nao-responda@empresa.com.br',
    p_subj => 'Pedido ' || :P10_PEDIDO_ID,
    p_body => 'O pedido segue em anexo.');

  apex_mail.add_attachment(
    p_mail_id    => l_mail_id,
    p_attachment => l_pdf,
    p_filename   => 'pedido.pdf',
    p_mime_type  => 'application/pdf');
END;
```

O `apex_mail` põe a mensagem numa fila, e ela sai depois que a transação da
página é confirmada — o processo não faz `COMMIT`; quem faz é o APEX.

**3. Guardar para depois.** Grave o BLOB numa tabela sua no próprio processo
(`INSERT ... VALUES (..., l_pdf)`) e sirva-o pelo padrão 1, lendo da tabela em
vez de gerar. É o caminho para documento que precisa ser reemitido igual —
uma nota, um contrato assinado à parte.

> As APIs usadas são as estáveis do APEX (`apex_application`, `apex_mail`) e do
> gateway (`owa_util`, `htp`, `wpg_docload`).

---

## 12. Manipulação de PDF existente

Fluxo: `LoadPDF` → inspecionar/modificar → `OutputModifiedPDF`.

Vale para PDF 1.0 a 1.4 e também para **PDF 1.5+** — onde a referência cruzada
é um stream comprimido e os objetos ficam dentro de *object streams*. O
conteúdo das páginas é copiado byte a byte, sem re-renderizar: fontes, imagens e
anotações chegam intactas. Há limites: PDF cifrado é recusado (`ORA-20867`), e
formulários e assinatura digital não são tratados — a lista completa está no
[guia de compatibilidade](COMPATIBILITY.md#5-o-pdf-lido-loadpdf-e-manipulação).

<!-- exemplo-ilustrativo: lê de uma tabela do usuário (documentos) -->
```sql
DECLARE
  l_pdf BLOB;
BEGIN
  SELECT pdf_blob INTO l_pdf FROM documentos WHERE id = 1;
  PL_FPDF.LoadPDF(l_pdf);

  DBMS_OUTPUT.PUT_LINE('Páginas: ' || PL_FPDF.GetPageCount);
  DBMS_OUTPUT.PUT_LINE(PL_FPDF.GetPDFInfo().to_string);   -- versão, metadados…

  PL_FPDF.RotatePage(1, 90);            -- 0/90/180/270
  PL_FPDF.RemovePage(3);                -- remoção lógica
  PL_FPDF.AddWatermark(
    p_text     => 'CONFIDENCIAL',
    p_opacity  => 0.3,
    p_rotation => 45,
    p_pages    => 'ALL',                -- ou '1,3-5'
    p_font     => 'Helvetica',
    p_size     => 48,
    p_color    => 'gray'
  );

  l_pdf := PL_FPDF.OutputModifiedPDF;   -- PDF final com as alterações
  PL_FPDF.ClearPDFCache;                -- libera memória
END;
```

Consultas de estado: `GetActivePageCount`, `IsPageRemoved(n)`, `IsPDFModified`,
`GetWatermarks` (JSON com todas as marcas aplicadas).

O `OutputModifiedPDF` mantém os metadados do original (título, autor, assunto,
datas): o documento modificado continua sendo o mesmo documento. Links e
marcadores seguem a regra da [seção 14](#14-multi-pdf-merge-split-e-extração).

---

## 13. Overlays

Sobrepõe conteúdo em posições exatas de um PDF carregado (carimbos, assinaturas, logos).
Coordenadas em **pontos PDF** (1 pt = 1/72"), com **Y a partir de baixo**.

### OverlayText

```sql
PL_FPDF.OverlayText(
  p_page_number => 1,
  p_text        => 'APROVADO',
  p_x => 400, p_y => 700,
  p_options     => JSON_OBJECT_T('{
    "font":"Helvetica", "fontSize":24, "color":"FF0000",
    "opacity":0.8, "rotation":0, "align":"left",
    "width":null, "bold":true, "zOrder":100
  }')
);
```

### OverlayImage

```sql
PL_FPDF.OverlayImage(
  p_page_number => 1,
  p_image_blob  => l_logo,        -- JPEG ou PNG
  p_x => 450, p_y => 750,
  p_width => 100, p_height => 50, -- NULL = tamanho original
  p_options => JSON_OBJECT_T('{"opacity":0.9,"maintainAspect":true}')
);
```

Gestão: `GetOverlays(pagina)` (lista em JSON), `RemoveOverlay(id)`, `ClearOverlays(pagina)`.
O resultado sai no mesmo `OutputModifiedPDF`.

---

## 14. Multi-PDF: merge, split e extração

Vários PDFs em memória simultaneamente, cada um com um ID:

```sql
PL_FPDF.LoadPDFWithID(l_capa,     'capa');
PL_FPDF.LoadPDFWithID(l_conteudo, 'conteudo');
PL_FPDF.LoadPDFWithID(l_anexos,   'anexos');

-- Mesclar na ordem desejada
l_final := PL_FPDF.MergePDFs(JSON_ARRAY_T('["capa","conteudo","anexos"]'));

-- Dividir por intervalos → array de BLOBs (JSON com os resultados)
l_partes := PL_FPDF.SplitPDF('conteudo', JSON_ARRAY_T('["1-10","11-20","21-"]'));

-- Extrair páginas específicas para um novo PDF
l_resumo := PL_FPDF.ExtractPages('conteudo', '1,5-10,15');

PL_FPDF.UnloadPDF('anexos');          -- libera um
l_lista := PL_FPDF.GetLoadedPDFs;     -- JSON com os IDs carregados
```

Metadados (título, autor, assunto, datas): cada parte do `SplitPDF` e o
resultado do `ExtractPages` levam os da origem; o `MergePDFs` leva os do
**primeiro** documento da lista.

Links e marcadores, em todas as operações sobre PDF carregado
(`OutputModifiedPDF`, `MergePDFs`, `SplitPDF`, `ExtractPages`):

| O que | O que acontece |
|-------|----------------|
| Link para página que está no resultado | fica, apontando para a mesma página |
| Link para página que ficou de fora (removida, não extraída) | é retirado da página |
| Link por nome (`/Dest (capitulo)`, destino nomeado do catálogo) | é retirado: o resultado não leva o `/Names` nem o `/Dests` da origem |
| Link para URL, para outro arquivo, nota e demais anotações | ficam |
| Marcadores (`/Outlines`) | não são levados: o resultado sai sem marcadores |

Nenhuma página fora da seleção entra no arquivo puxada por um link.

---

## 15. Segurança e criptografia

### Proteger um PDF pronto

```sql
DECLARE
  l_pdf    BLOB;
  l_seguro BLOB;
  l_perms  JSON_OBJECT_T := JSON_OBJECT_T();
BEGIN
  -- O PDF de entrada: aqui, gerado na hora; pode vir de uma tabela ou do LoadPDF
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.AddPage;
  PL_FPDF.SetFont('Helvetica', '', 12);
  PL_FPDF.Cell(0, 10, 'Contrato confidencial');
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  -- Chaves aceitas: print, modify, copy, annotate, fillForms, extract,
  -- assemble, printHighQuality. A que não for informada fica NEGADA.
  l_perms.put('print', TRUE);
  l_perms.put('copy',  FALSE);
  l_perms.put('modify',FALSE);

  l_seguro := PL_FPDF.EncryptPDF(
    p_pdf            => l_pdf,
    p_user_password  => 'senhaLeitura',
    p_owner_password => 'senhaAdmin',     -- NULL = igual à de usuário
    p_permissions    => l_perms,
    p_encryption     => 'AES-256'         -- ou 'AES-128', 'RC4-128', 'RC4-40'
  );

  IF NOT PL_FPDF.IsEncrypted(l_seguro) THEN
    RAISE_APPLICATION_ERROR(-20000, 'o PDF devia ter saído protegido');
  END IF;
  -- grave l_seguro onde precisar (tabela, e-mail, download) e libere os temporários
  IF DBMS_LOB.ISTEMPORARY(l_pdf) = 1 THEN DBMS_LOB.FREETEMPORARY(l_pdf); END IF;
  IF DBMS_LOB.ISTEMPORARY(l_seguro) = 1 THEN DBMS_LOB.FREETEMPORARY(l_seguro); END IF;
END;
/
```

> **Prefira AES.** O RC4 está quebrado há anos e o PDF 2.0 o removeu da
> especificação; leitores novos avisam ou recusam. `'RC4-128'` continua sendo o
> padrão do parâmetro apenas por compatibilidade com quem já chamava assim.
>
> Origem em **PDF 1.5+** é achatada: os objetos que moram dentro de *object
> streams* viram objetos de primeiro nível e a saída leva xref clássica. Vale
> para os dois sentidos — ao decifrar, o object stream é decifrado antes de ser
> descomprimido.

### Demais APIs

| API | O que faz |
|-----|-----------|
| `DecryptPDF(p_pdf, p_password)` | Remove a proteção (exige a senha) |
| `IsEncrypted(p_pdf)` | TRUE se o BLOB está criptografado |
| `GetSecurityInfo(p_pdf)` | JSON: algoritmo, tamanho de chave, permissões |
| `SetEncryption(p_encryption, p_user_password, p_owner_password)` | Define criptografia **antes** do `OutputBlob` (documento novo) |
| `SetPermissions(p_print, p_modify, p_copy, p_annotate, p_fill_forms, p_extract, p_assemble, p_print_high)` | Permissões do documento novo |
| `SetPDFVersion('1.7')` / `GetPDFVersion` | Versão do arquivo PDF gerado |

> **Senha não é assinatura.** A criptografia acima protege o arquivo — quem
> abre, quem imprime, quem copia. Ela não atesta autoria nem detecta
> adulteração. Assinatura digital está **fora do escopo** da biblioteca; a
> preparação do arquivo para um assinador externo está em análise no
> [roadmap](ROADMAP.md). Para detectar adulteração há o
> [carimbo de integridade](#16-carimbo-de-integridade).

---

## 16. Carimbo de integridade

O carimbo prova que o PDF entregue é o que foi emitido. `StampPDF` acrescenta
ao fim do arquivo uma **revisão incremental** com o carimbo visível — título,
algoritmo, hash, data e, se pedido, um QR Code — e um dicionário com o
tamanho e o SHA-256 do original. **Nenhum byte do original muda.**
`VerifyStamp` acha essa revisão, confere o hash e **gera a revisão de novo**,
comparando byte a byte: um retângulo branco por cima de um valor, escondido na
revisão do carimbo, é pego.

> **Exemplo completo:** [`examples/carimbo.sql`](../examples/carimbo.sql)
> gera um relatório de uma página, carimba no nível B com QR Code e confere
> com o `VerifyStamp`.

| Nível | Como | O que garante |
|-------|------|---------------|
| A | sem chave | o arquivo não mudou desde o carimbo — mas qualquer um recalcula o hash e regera o carimbo |
| B | chave de 32 bytes ou mais | só quem tem a chave produz um carimbo que confere: HMAC-SHA256 sobre o original e tudo que muda o carimbo |
| C | sistema de quem emite | o registro do hash do arquivo entregue, num banco seu; a biblioteca não grava nada |

As três funções:

| Função | Faz |
|--------|-----|
| `StampPDF(p_pdf, p_options, p_key)` | devolve o PDF carimbado: o original seguido da revisão do carimbo. Sem `p_key`, nível A; com ela, nível B |
| `GetStampInfo` | o que o último `StampPDF` da sessão produziu: hashes, tamanhos, data e nível, em JSON. É o que se guarda no registro do nível C |
| `VerifyStamp(p_pdf, p_key, p_require)` | confere e devolve `valid` e `reason` em JSON. Documento que não confere **não** levanta erro |

### Primeiros passos

```sql
DECLARE
  l_pdf   BLOB;
  l_doc   BLOB;
  -- em produção a chave vem de um cofre ou wallet, nunca escrita no código
  l_chave RAW(32) := HEXTORAW('000102030405060708090A0B0C0D0E0F'
                              || '101112131415161718191A1B1C1D1E1F');
  l_res   JSON_OBJECT_T;
BEGIN
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.AddPage;
  PL_FPDF.SetFont('Helvetica', '', 12);
  PL_FPDF.Cell(0, 10, 'Contrato 2026/0042');
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  -- nível B, com QR do hash do original no rodapé da última página
  l_doc := PL_FPDF.StampPDF(l_pdf, JSON_OBJECT_T('{"qr": {"enabled": true}}'), l_chave);
  DBMS_OUTPUT.PUT_LINE('original: '
    || PL_FPDF.GetStampInfo().get_string('original_sha256'));

  -- conferência, exigindo o nível B
  l_res := PL_FPDF.VerifyStamp(l_doc, l_chave, 'B');
  DBMS_OUTPUT.PUT_LINE(l_res.get_string('reason'));                 -- OK
END;
/
```

### Como implementar numa aplicação

**1. Escolha o nível.** O nível A basta quando a pergunta é "o arquivo mudou
desde que saiu daqui?" e quem confere é você mesmo, ou um terceiro que confia
no hash publicado. O nível B é para quando o documento circula e alguém
poderia gerar um PDF novo e carimbá-lo de novo: sem a chave, o carimbo dele
não confere. O nível C é o seu registro, e vale junto com qualquer dos dois.

**2. Guarde a chave fora do código.** A chave do nível B tem no mínimo 32
bytes (`-20902` abaixo disso), é a mesma para carimbar e para conferir, e
nunca vai para o PDF nem fica no estado do package. Leia-a, na hora, de onde
as suas chaves já moram: um wallet, um cofre, uma tabela protegida por grant.
Trocar a chave invalida a conferência dos documentos carimbados com a antiga;
para trocar, guarde junto do documento qual chave o carimbou.

**3. Emita, carimbe e registre.** O carimbo é o último passo da emissão:
qualquer mudança no PDF depois dele aparece na conferência.

```sql
DECLARE
  l_doc   BLOB;
  l_info  JSON_OBJECT_T;
  l_chave RAW(32) := HEXTORAW('000102030405060708090A0B0C0D0E0F'
                              || '101112131415161718191A1B1C1D1E1F');

  -- a emissão inteira numa função: gerar, carimbar e devolver o carimbado
  FUNCTION emitir(p_numero VARCHAR2, p_chave RAW) RETURN BLOB IS
    l_pdf BLOB;
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage;
    PL_FPDF.SetFont('Helvetica', 'B', 16);
    PL_FPDF.Cell(0, 10, 'Certidão nº ' || p_numero);
    l_pdf := PL_FPDF.OutputBlob;
    PL_FPDF.Reset;

    RETURN PL_FPDF.StampPDF(l_pdf, JSON_OBJECT_T(
      '{"appearance": {"layout": "complete"},'
      || ' "qr": {"enabled": true,'
      || ' "url": "https://emissor.exemplo/valida?h={hash}"}}'), p_chave);
  EXCEPTION
    WHEN OTHERS THEN
      PL_FPDF.Reset;
      RAISE;
  END emitir;
BEGIN
  l_doc  := emitir('2026/0042', l_chave);

  -- o que guardar no seu registro (nível C), logo depois do StampPDF
  l_info := PL_FPDF.GetStampInfo;
  DBMS_OUTPUT.PUT_LINE('original_sha256: ' || l_info.get_string('original_sha256'));
  DBMS_OUTPUT.PUT_LINE('final_sha256:    ' || l_info.get_string('final_sha256'));
  DBMS_OUTPUT.PUT_LINE('final_size:      ' || l_info.get_number('final_size'));
  DBMS_OUTPUT.PUT_LINE('issued_at:       ' || l_info.get_string('issued_at'));
END;
/
```

O registro é uma tabela sua. O `original_sha256` é o que o QR leva; o
`final_sha256` identifica o arquivo **entregue**:

<!-- exemplo-ilustrativo: grava numa tabela do usuário -->
```sql
-- CREATE TABLE documento_emitido (
--   numero          VARCHAR2(30) PRIMARY KEY,
--   original_sha256 VARCHAR2(64) NOT NULL,
--   final_sha256    VARCHAR2(64) NOT NULL,
--   final_size      NUMBER       NOT NULL,
--   emitido_em      VARCHAR2(30) NOT NULL,
--   arquivo         BLOB
-- );
DECLARE
  l_doc  BLOB;
  l_info JSON_OBJECT_T;
BEGIN
  l_doc  := emitir('2026/0042', minha_chave);    -- a função do exemplo acima
  l_info := PL_FPDF.GetStampInfo;
  INSERT INTO documento_emitido
  VALUES ('2026/0042', l_info.get_string('original_sha256'),
          l_info.get_string('final_sha256'), l_info.get_number('final_size'),
          l_info.get_string('issued_at'), l_doc);
END;
```

**4. Entregue o carimbado.** É um PDF como outro qualquer: baixe pelo APEX
(§11, [Integração com o Oracle APEX](#integração-com-o-oracle-apex)), mande por e-mail ou guarde. Entregue o arquivo
**como está**: um leitor que salva por cima, uma ferramenta que comprime ou
otimiza, um "imprimir como PDF" geram outro arquivo, e esse não confere mais.

**5. A página de validação do QR.** Com `qr.url`, o QR leva o endereço de
quem emite, com `{hash}` trocado pelo SHA-256 do original. Do lado do
servidor, a página só procura o hash no registro — num processo APEX, num
handler do ORDS:

<!-- exemplo-ilustrativo: lê de uma tabela do usuário e de um bind da página -->
```sql
SELECT numero, emitido_em, final_size
  FROM documento_emitido
 WHERE original_sha256 = LOWER(:h);
```

Achar o hash prova que você emitiu aquele documento; para provar que o
arquivo que a pessoa tem na mão é ele, ela envia o arquivo e você o confere
(ver "Arquivo recebido", abaixo).

**Lista de conferência da implementação:**

- [ ] O carimbo é o último passo: nada altera o PDF depois do `StampPDF`
- [ ] A chave do nível B tem 32 bytes ou mais e não está no código nem no PDF
- [ ] O `GetStampInfo` é lido logo depois do `StampPDF`, na mesma sessão
- [ ] O espaço do carimbo está livre na última página (ou `placement: new_page`)
- [ ] Documento acima de alguns MB é carimbado fora da requisição (ver *Tempo*)
- [ ] A conferência (`VerifyStamp`) roda num caso de teste da sua aplicação

### Como validar

**No banco.** `VerifyStamp` devolve um JSON com `valid` e `reason` e, quando
leu o dicionário do carimbo, `level`, `algorithm`, `original_sha256`,
`original_size`, `final_sha256`, `final_size` e `issued_at`. Para exigir o
nível B, passe `p_require => 'B'`: um carimbo de nível A não serve no lugar.
O bloco abaixo mostra os motivos que importam no dia a dia:

```sql
DECLARE
  l_pdf    BLOB;
  l_doc    BLOB;
  l_copia  BLOB;
  l_pos    INTEGER;
  -- em produção a chave vem de um cofre ou wallet, nunca escrita no código
  l_chave  RAW(32) := HEXTORAW('000102030405060708090A0B0C0D0E0F'
                               || '101112131415161718191A1B1C1D1E1F');
  l_outra  RAW(32) := HEXTORAW('FFFEFDFCFBFAF9F8F7F6F5F4F3F2F1F0'
                               || 'EFEEEDECEBEAE9E8E7E6E5E4E3E2E1E0');

  PROCEDURE mostra(p_caso VARCHAR2, p_res JSON_OBJECT_T) IS
  BEGIN
    DBMS_OUTPUT.PUT_LINE(RPAD(p_caso, 28) || p_res.get_string('reason'));
  END mostra;

  -- uma cópia do carimbado, para adulterar sem mexer no original
  FUNCTION copia(p_blob BLOB) RETURN BLOB IS
    l_c BLOB;
  BEGIN
    DBMS_LOB.CREATETEMPORARY(l_c, TRUE);
    DBMS_LOB.COPY(l_c, p_blob, DBMS_LOB.GETLENGTH(p_blob));
    RETURN l_c;
  END copia;
BEGIN
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.AddPage;
  PL_FPDF.SetFont('Helvetica', '', 12);
  PL_FPDF.Cell(0, 10, 'Valor do contrato: R$ 1.000,00');
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  l_doc := PL_FPDF.StampPDF(l_pdf, NULL, l_chave);

  mostra('íntegro, com a chave',  PL_FPDF.VerifyStamp(l_doc, l_chave));  -- OK
  mostra('sem a chave',           PL_FPDF.VerifyStamp(l_doc));           -- KEY_REQUIRED
  mostra('com outra chave',       PL_FPDF.VerifyStamp(l_doc, l_outra));  -- AUTHENTICATION_FAILED

  -- um valor trocado dentro do original: 1.000 vira 9.000
  l_copia := copia(l_doc);
  l_pos := DBMS_LOB.INSTR(l_copia, UTL_RAW.CAST_TO_RAW('1.000,00'));
  DBMS_LOB.WRITE(l_copia, 1, l_pos, UTL_RAW.CAST_TO_RAW('9'));
  mostra('valor adulterado',      PL_FPDF.VerifyStamp(l_copia, l_chave)); -- HASH_MISMATCH

  -- bytes acrescentados depois do carimbo
  l_copia := copia(l_doc);
  DBMS_LOB.APPEND(l_copia, UTL_RAW.CAST_TO_RAW('% revisao posterior' || CHR(10)));
  mostra('revisão depois do carimbo', PL_FPDF.VerifyStamp(l_copia, l_chave)); -- LATER_REVISION

  -- arquivo cortado no meio da revisão do carimbo
  l_copia := copia(l_doc);
  DBMS_LOB.TRIM(l_copia, DBMS_LOB.GETLENGTH(l_pdf) + 100);
  mostra('arquivo cortado',       PL_FPDF.VerifyStamp(l_copia, l_chave)); -- TRUNCATED

  -- o PDF sem carimbo
  mostra('PDF sem carimbo',       PL_FPDF.VerifyStamp(l_pdf));            -- NO_STAMP

  -- carimbo de nível A quando se exige o B
  mostra('nível A, exigindo B',
         PL_FPDF.VerifyStamp(PL_FPDF.StampPDF(l_pdf), NULL, 'B'));        -- INSUFFICIENT_LEVEL
END;
/
```

Os doze motivos:

| `reason` | Quer dizer | O que fazer |
|----------|------------|-------------|
| `OK` | o original e o carimbo são os emitidos | nada |
| `NO_STAMP` | o arquivo não tem carimbo | é outro documento, ou o carimbo foi retirado: confira pelo registro |
| `INVALID_PDF` | o arquivo não se lê como PDF, ou o original foi cortado | peça o arquivo de novo |
| `UNSUPPORTED_FORMAT` | o carimbo é de um formato mais novo que esta versão | atualize o PL_FPDF |
| `INVALID_STAMP` | o dicionário do carimbo tem campo fora do que o `StampPDF` escreve | adulterado: não aceite |
| `INSUFFICIENT_LEVEL` | carimbo de nível A, e foi passada chave ou exigido o B | não aceite como nível B |
| `KEY_REQUIRED` | carimbo de nível B conferido sem chave | passe a chave |
| `TRUNCATED` | o arquivo foi cortado na revisão do carimbo, ou é menor que o original declarado | peça o arquivo de novo |
| `HASH_MISMATCH` | o original mudou depois do carimbo | adulterado: não aceite |
| `AUTHENTICATION_FAILED` | a chave não é a que carimbou, ou a data, o tamanho ou as opções do carimbo foram mexidos | confira se a chave é a da época; se for, adulterado |
| `STAMP_MODIFIED` | a revisão do carimbo não é a que o `StampPDF` gera: algo foi desenhado ou trocado nela | adulterado: não aceite |
| `LATER_REVISION` | há bytes depois do carimbo: alguém salvou, anotou ou assinou o arquivo depois | o original confere, mas o arquivo não é o entregue: peça o que foi entregue |

**Por terceiros, sem o PL_FPDF.** O hash do original é SHA-256 comum, e o
original é o começo do arquivo: os primeiros `/Len` bytes, o tamanho que o
dicionário do carimbo declara. Qualquer um confere o nível A — e o hash que
o QR ou o carimbo mostra — com ferramentas do sistema:

```bash
N=$(grep -a -o '/Len [0-9]*' documento.pdf | tail -1 | cut -d' ' -f2)
head -c "$N" documento.pdf | sha256sum      # tem de ser o hash do carimbo
```

O nível B não se confere assim: o HMAC exige a chave, e a chave não sai de
quem emite. Para o B, a conferência é sempre `VerifyStamp`, no seu banco.

**Arquivo recebido.** Quem recebe um documento seu pode devolvê-lo para
conferência — num upload de página APEX, por exemplo:

<!-- exemplo-ilustrativo: precisa do APEX instalado -->
```sql
DECLARE
  l_arquivo BLOB;
  l_res     JSON_OBJECT_T;
BEGIN
  SELECT blob_content INTO l_arquivo
    FROM apex_application_temp_files
   WHERE name = :P20_ARQUIVO;

  l_res := PL_FPDF.VerifyStamp(l_arquivo, minha_chave, 'B');
  :P20_RESULTADO := CASE WHEN l_res.get_boolean('valid')
                         THEN 'Documento autêntico, emitido em '
                              || l_res.get_string('issued_at')
                         ELSE 'Não confere: ' || l_res.get_string('reason')
                    END;
END;
```

### Níveis visuais

Com `appearance.layout`, o carimbo escolhe uma de três apresentações — a
segurança é a mesma nas três, porque o nível criptográfico (A ou B) é outra
coisa:

| Layout | Aparência |
|--------|-----------|
| `minimal` | uma linha, sem quadro: `SHA-256: <hash> • 2026-12-01 13:08:45.327 UTC` |
| `compact` | quadro com o título, o SHA-256 e a emissão |
| `complete` | quadro com título, algoritmo, SHA-256 e emissão, e o QR Code à direita |

Nos três, o SHA-256 do original sai **inteiro**, em maiúsculas e em
Courier-Bold, como texto que se seleciona e copia (o `/Hash`, o JSON e o QR
ficam em minúsculas: compare sem distinguir caixa), e a data leva
**milissegundos**. `appearance.language` escolhe os rótulos, `pt-BR` (padrão)
ou `en`. Quadro e QR seguem o layout: pedir um `border` ou um `qr.enabled` que
o contradiga é `-20901`.

```sql
DECLARE
  l_pdf BLOB;
  l_doc BLOB;
BEGIN
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.AddPage;
  PL_FPDF.SetFont('Helvetica', '', 12);
  PL_FPDF.Cell(0, 10, 'Contrato 2026/0042');
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  l_doc := PL_FPDF.StampPDF(l_pdf, JSON_OBJECT_T(
    '{"appearance": {"layout": "compact"}}'));
  DBMS_OUTPUT.PUT_LINE(PL_FPDF.VerifyStamp(l_doc).get_string('reason'));   -- OK
END;
/
```

Sem `appearance.layout`, o carimbo sai como sempre saiu (formato 1).

As opções (`p_options`, em JSON) são validadas uma a uma — chave desconhecida,
tipo errado ou valor fora do domínio é `-20901`:

| Opção | Padrão |
|-------|--------|
| `placement` | `last_page`, o rodapé da última página; `new_page` acrescenta uma página só para o carimbo |
| `position` | `{x, y}` em mm, do canto superior esquerdo da página como o leitor a vê; sem ela, 10 mm da borda de baixo e da esquerda |
| `appearance` | `layout`, `language`, `title`, `font_size` (4 a 24), `show_date`, `show_size`, `show_full_hash`, `border` |
| `qr` | `{"enabled": true}` leva o SHA-256 do original; `url` com `{hash}` leva o endereço de conferência de quem emite |
| `date` | o instante da chamada, em UTC; fixar a data reproduz o mesmo arquivo, byte a byte |

O espaço do carimbo é de quem gera o documento: a biblioteca não procura área
livre, e um carimbo que não cabe na área visível é recusado. PDF cifrado ou
assinado (`-20904`) e já carimbado (`-20905`) também são recusados.

### Tempo e limites

O custo é o do SHA-256, escrito em PL/SQL, e o nível B lê o original duas
vezes (hash e HMAC). Medido com o PL/SQL interpretado:

| Banco | Nível A | Nível B | 50 MB, nível A | 50 MB, nível B |
|-------|---------|---------|----------------|----------------|
| Oracle 19c (Autonomous) | ~4,1 s/MB | ~8,2 s/MB | 3,5 min | 6,8 min |
| Oracle 26ai | ~3 s/MB | ~6 s/MB | 2,5 min | 4,8 min |

A memória da sessão fica em torno de 19 MB no 26ai: os LOBs vão para o
tablespace temporário. O limite é de 50 MB por documento (`-20907`).

| Documento | Tamanho típico | Sugestão |
|-----------|----------------|----------|
| Boleto, certificado | até 500 KB | na própria requisição |
| Relatório administrativo | até 2 MB | na própria requisição |
| Laudo, contrato | até 5 MB | conferir o tempo da requisição |
| Com muitas imagens | até 10 MB | de preferência num job |
| Extenso | até 50 MB | assíncrono, pela aplicação |

A biblioteca não cria job nem fila: rodar fora da requisição (um
`DBMS_SCHEDULER` da aplicação, por exemplo) é decisão de quem a usa.

> **Carimbo não é assinatura.** O nível B detecta adulteração por quem não tem
> a chave, mas não atesta autoria perante terceiros. Assinatura com certificado
> (PAdES, ICP-Brasil) é outra coisa, e o carimbo recusa PDF já assinado:
> acrescentar uma revisão depois da assinatura a invalidaria.

---

## 17. Carimbo de status

O carimbo de status marca o **estado** do documento: aprovado, pago,
cancelado, rascunho, confidencial. Fica desenhado no conteúdo da página, não
como anotação: aparece em qualquer leitor, sai na impressão e não some quando
alguém achata o PDF. Vale para o documento em geração (`StatusStamp`) e para
um PDF já emitido (`AddStatusStamp`).

<p align="center">
  <img src="../site/assets/exemplo-status.png" alt="Quatro páginas: pedido de compra com carimbo verde APROVADO, minuta com faixa diagonal cinza RASCUNHO, laudo com selo circular azul CONFERIDO e nota de débito com carimbo vermelho CANCELADO e um X de canto a canto" width="560">
</p>

> **Exemplo completo:** [`examples/carimbo_status.sql`](../examples/carimbo_status.sql)
> gera um pedido aprovado, uma minuta em rascunho e um laudo conferido, e
> cancela uma nota de débito depois de emitida.

| Função | Faz |
|--------|-----|
| `StatusStamp(p_status, p_options)` | desenha o carimbo na página atual do documento em geração. Não mexe na posição do cursor, na fonte nem nas cores de quem chama |
| `AddStatusStamp(p_status, p_options)` | pede o carimbo sobre o PDF carregado com `LoadPDF`; ele é desenhado no `OutputModifiedPDF`, nas páginas de `pages` (padrão: todas) |

### Primeiros passos

```sql
DECLARE
  l_pdf BLOB;
BEGIN
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.AddPage;
  PL_FPDF.SetFont('Helvetica', '', 12);
  PL_FPDF.Cell(0, 10, 'Pedido de compra 2026/4471', '0', 1);

  -- carimbo verde no canto, com data e quem aprovou
  PL_FPDF.StatusStamp('APROVADO', JSON_OBJECT_T(
    '{"position": "topo-direita",'
    || ' "lines": ["' || TO_CHAR(SYSDATE, 'DD/MM/YYYY HH24:MI') || '",'
    || ' "por Diretoria Financeira"]}'));

  -- o texto continua de onde estava, com a mesma fonte
  PL_FPDF.Cell(0, 10, 'Itens do pedido...', '0', 1);

  -- na página seguinte, a faixa diagonal de rascunho
  PL_FPDF.AddPage;
  PL_FPDF.Cell(0, 10, 'Minuta de contrato', '0', 1);
  PL_FPDF.StatusStamp('RASCUNHO');

  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;
END;
/
```

### Status prontos

Cada status traz cor, estilo e texto. O idioma do texto segue o nome passado:
`APROVADO` escreve "APROVADO", `APPROVED` escreve "APPROVED". A opção
`language` troca o idioma sem trocar o status.

| Status | Também aceito | Estilo | Cor | Texto (pt-BR / en) |
|--------|---------------|--------|-----|--------------------|
| `APROVADO` | `APPROVED` | carimbo | verde `1E7B34` | APROVADO / APPROVED |
| `PAGO` | `PAID` | carimbo | verde `1E7B34` | PAGO / PAID |
| `REPROVADO` | `REJECTED` | carimbo | vermelho `C62828` | REPROVADO / REJECTED |
| `CANCELADO` | `VOID`, `CANCELLED`, `CANCELED` | carimbo, com desgaste e X | vermelho `C62828` | CANCELADO / VOID |
| `VENCIDO` | `EXPIRED` | carimbo | vermelho `C62828` | VENCIDO / EXPIRED |
| `RASCUNHO` | `DRAFT` | faixa diagonal, opacidade 0,18 | cinza `6B7280` | RASCUNHO / DRAFT |
| `CONFIDENCIAL` | `CONFIDENTIAL` | carimbo | azul `1F4E9C` | CONFIDENCIAL / CONFIDENTIAL |
| `PERSONALIZADO` | `CUSTOM` | carimbo | azul `1F4E9C` | o de `text`, obrigatório |

### Opções

Tudo em `p_options` é opcional e sobrepõe o que o status traz. Chave que não
existe é recusada (`-20912`), para que um erro de digitação não passe calado.

| Opção | Valores | Padrão |
|-------|---------|--------|
| `text` | até 30 caracteres, WinAnsi | o do status |
| `language` | `pt-BR`, `en` | o do nome do status |
| `style` | `carimbo` (`stamp`), `selo` (`seal`, circular), `faixa` (`band`, diagonal) | o do status |
| `color` | `RRGGBB`, com ou sem `#` | o do status |
| `angle` | -90 a 90 graus, anti-horário | 12; na faixa, a diagonal da página |
| `border` | `dupla` (`double`), `simples` (`single`), `tracejada` (`dashed`), `nenhuma` (`none`) | `dupla`; na faixa, `simples` |
| `radius` | 0 a 40 pt, cantos da moldura | 8 |
| `opacity` | 0,05 a 1 | 0,85; no RASCUNHO, 0,18 |
| `size` | corpo do título em pt: carimbo 10–120, selo 8–60, faixa 20–300 | 30; selo 14; faixa ajustada a 62% da diagonal |
| `lines` | até 3 linhas abaixo do título (2 no selo), 60 caracteres cada | nenhuma |
| `texture` | `true`/`false`: falhas de tinta, como um carimbo de borracha | `true` só no CANCELADO |
| `seed` | inteiro: a mesma semente dá o mesmo desgaste, byte a byte | 1217 |
| `strike` | `true`/`false`: X de canto a canto da página | `true` só no CANCELADO |
| `background` | `true`/`false`: fundo branco translúcido atrás do carimbo | `false` |
| `position` | `centro`, `topo-direita`, `topo-esquerda`, `base-direita`, `base-esquerda` (em inglês: `center`, `top-right`...), ou `{"x": mm, "y": mm}` | `centro` |
| `pages` | só no `AddStatusStamp`: `"1"`, `"1,3"`, `"2-4"`, `"ALL"` | todas |

Os atalhos de canto deixam 12 mm de margem até a caixa do carimbo **já
inclinado**. Em `{"x", "y"}`, o ponto é o **centro** do carimbo, em mm a partir
do canto superior esquerdo, como no resto da biblioteca. Numa página com
`/Rotate`, tudo é contado na orientação de leitura: o carimbo sai de pé para
quem lê.

### Sobre um PDF já emitido

```sql
DECLARE
  l_original BLOB;
  l_pdf      BLOB;
BEGIN
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.AddPage;
  PL_FPDF.SetFont('Helvetica', '', 12);
  PL_FPDF.Cell(0, 10, 'Nota de débito 2026/0007', '0', 1);
  l_original := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  -- dias depois: a nota foi emitida em duplicidade
  PL_FPDF.LoadPDF(l_original);
  PL_FPDF.AddStatusStamp('CANCELADO', JSON_OBJECT_T(
    '{"pages": "1", "lines": ["emitida em duplicidade"]}'));
  l_pdf := PL_FPDF.OutputModifiedPDF();
  PL_FPDF.ClearPDFCache;
END;
/
```

### Com o carimbo de integridade

O status muda o conteúdo da página; o carimbo de integridade prova que o
conteúdo não mudou. Por isso o status vem **antes**, e o `StampPDF` é o último
passo:

<!-- exemplo-ilustrativo: trecho; l_pdf, l_doc e l_chave vêm do contexto -->
```sql
PL_FPDF.StatusStamp('APROVADO');                -- durante a geração
l_pdf := PL_FPDF.OutputBlob;
l_doc := PL_FPDF.StampPDF(l_pdf, NULL, l_chave); -- por último
```

Um status aplicado **depois** do `StampPDF` produz um documento novo: o
`VerifyStamp` dele não confere mais com o carimbo antigo, e é assim que deve
ser.

### Limites

- **Texto WinAnsi**: acentos do português passam; caracteres fora do WinAnsi
  são recusados (`-20911`, `-20915`). O carimbo usa a Helvetica das fontes
  core, sem embutir fonte.
- **Título** de até 30 caracteres e até 3 linhas de 60 (2 no selo).
- **32 KB de operadores** por página no `AddStatusStamp`, somados todos os
  carimbos da página (`-20917`). Um carimbo com desgaste ocupa cerca de 7 KB.
- **Um documento por vez**: o `AddStatusStamp` vale para o PDF carregado no
  momento; carregar outro com `LoadPDF` descarta o pedido que ainda não saiu.

---

## 18. Diagnóstico e utilidades

```sql
PL_FPDF.SetLogLevel(3);              -- 0=off … níveis de verbosidade
PL_FPDF.DebugEnabled;                -- atalhos
PL_FPDF.DebugDisabled;
```

---

## 19. Migração entre versões

O que muda de uma versão para outra — o que deixa de compilar, o que passa a
levantar erro e o que muda no PDF sem erro nenhum, da 0.9.4 até a 3.4.0, e o que já mudou na
branch para a próxima versão — está
em [MIGRATION.md](MIGRATION.md).

---

## 20. Códigos de erro

| Faixa | Área | Exemplos |
|-------|------|----------|
| -20005 | Ciclo de vida | uso antes do `Init` |
| -20101…-20107 | Páginas | formato desconhecido, orientação, rotação, página inexistente |
| -20110/-20111 | Texto | rotação inválida (só 0/90/180/270) |
| -20301…-20303 | Imagens | header inválido, falha ao buscar da URL, formato não suportado |
| -20800…-20810 | LoadPDF | PDF inválido, header/xref/trailer corrompidos; nenhum PDF carregado |
| -20821…-20825 | Overlays | coordenadas, opacidade, imagem ou dimensões inválidas |
| -20831…-20844 | Multi-PDF | ID não encontrado; especificação de páginas inválida |
| -20843/-20847/-20848 | PDF 1.5+ | xref em stream, object stream ou predictor que não dá para ler |
| -20850…-20867 | Segurança | senha, método de criptografia, PDF já protegido, PDF cifrado passado ao `LoadPDF` |
| -20870…-20879 | QR Code | conteúdo vazio, tamanho, nível de correção, capacidade |
| -20880…-20889 | Código de barras | código vazio, dimensões, simbologia, dígitos |
| -20890…-20894 | `FlateDecode` | stream inválido ou saída acima do teto |
| -20900…-20909 | Carimbo de integridade | opções inválidas, chave curta, PDF cifrado, assinado ou já carimbado, estrutura não suportada, limite operacional |
| -20910…-20918 | Carimbo de status | status desconhecido, texto, opção, cor, valor fora da faixa, linhas, sem página ou PDF, 32 KB por página, centro fora da página |

A lista completa, erro a erro e por API, está em
[API_REFERENCE.md](API_REFERENCE.md).

---

## Suporte

- **Autor:** Maxwell da Silva Oliveira ([@maxwbh](https://github.com/maxwbh))
- **Apoio:** [M&S do Brasil](https://msbrasil.inf.br)
- **Issues:** [GitHub Issues](https://github.com/Maxwbh/pl_fpdf/issues) · **Dúvidas:** [Discussions](https://github.com/Maxwbh/pl_fpdf/discussions)
- **E-mail:** contato@msbrasil.inf.br
