CREATE OR REPLACE PACKAGE BODY PL_FPDF AS
/**
 * Corpo do PL_FPDF. A documentação da API está na spec; aqui se registra o
 * PORQUE de o código estar como esta -- o sintoma, a causa e o conserto --,
 * que e o que não cabe na assinatura e some quando ninguém escreve.
 *
 * Créditos: FPDF original (PHP) de Olivier PLATHEY (http://www.fpdf.org/);
 * porte para PL/SQL de Pierre-Gilles Levallois, Anton Scheffer e Marcel
 * Amman; modernização e manipulação de PDF de Maxwell Oliveira (@maxwbh).
 *
 * O histórico de versões fica no CHANGELOG.md. Já esteve copiado aqui, e a
 * cópia envelheceu: anunciava v3.2.0 num package 3.4.0. Uma fonte só.
 */

-- =============================================================================
-- Tipos privados
-- =============================================================================
subtype flag is boolean;
subtype car is varchar2(1);
subtype phrase is varchar2(255);
subtype txt is varchar2(32767); -- valor antigo: 2000, causava ORA-20100
subtype bigtext is varchar2(32767);
subtype margin is number;

type tbool is table of boolean index by pls_integer;
type tn is table of number index by pls_integer;
type tv4000 is table of varchar2(4000) index by pls_integer;
type tv32k is table of varchar2(32767) index by pls_integer;
type tclob is table of clob index by pls_integer;
type tblob is table of blob index by pls_integer;
type tpi is table of pls_integer index by pls_integer;

-- Número de objeto por nome de fonte TrueType, para o /FontFile2.
type tTTFObjs is table of pls_integer index by varchar2(100);
type tpi2 is table of tpi index by pls_integer;

-- Limite da porção ASCII de um objeto PDF na cópia entre documentos
-- (o payload do stream não entra na conta). Ver "Copiador de objetos PDF".
co_pdf_dict_limit constant pls_integer := 32000;
-- Teto do caminho que REPROCESSA pixels (PNG com alfa ou entrelaçado). Esse
-- caminho e O(pixels) em PL/SQL: separar o alfa e remontar as sete passagens do
-- Adam7 são laços por pixel, sem vetorização. Uma imagem de 4 megapixels já
-- leva dezenas de segundos; acima disso a sessão trava e ninguém entende por
-- que. Recusar com mensagem clara custa menos.
co_img_max_px constant pls_integer := 4000000;
--------------------------------------------------------------------------------
-- Codificador QR Code (ISO/IEC 18004) — modo byte, versões 1..20, níveis L/M/Q/H
--
-- Implementação portada de uma referência validada contra o decodificador
-- zxing-cpp: 25 de 25 símbolos gerados foram lidos corretamente, cobrindo
-- v1..v11, os quatro níveis de correção, acentuação UTF-8 e payload PIX.
--
-- Substitui o desenho decorativo anterior, que preenchia a área de dados com um
-- padrão derivado de dbms_utility.get_hash_value e não codificava o conteúdo.
--------------------------------------------------------------------------------

--------------------------------------------------------------------------------
-- Criptografia do PDF (revisão 2/3): MD5 e RC4, ambos implementados aqui.
--
-- MD5 vem de STANDARD_HASH (função SQL nativa, sem GRANT) e RC4 esta em
-- PL_FPDF_UTIL.crypto_rc4. Não há dependência de DBMS_CRYPTO: antes era preciso EXECUTE em
-- SYS.DBMS_CRYPTO, e quem não tinha acabava criando um substituto no próprio
-- schema — um substituto que não cifre de verdade faz o PDF sair marcado como
-- protegido com /O em texto claro e qualquer senha ser aceita, em silêncio.
--------------------------------------------------------------------------------

-- Conversão numérica do PDF: sempre ponto decimal, independente da sessão.
-- Usada por tochar/tonumber. A biblioteca não altera NLS da sessão do chamador.
co_nls_num constant varchar2(40) := 'NLS_NUMERIC_CHARACTERS=''.,''';

/*******************************************************************************
* Modelo de buffers de escrita
*
* Toda saída passa por p_out, que grava em um de dois destinos conforme o estado:
*
*   state = 2  -> conteúdo de página  : acumulador g_page_buf  -> pages(n) CLOB
*   state <> 2 -> estrutura do arquivo: acumulador g_doc_buf   -> pdfDoc    CLOB
*
* Em ambos os casos as instruções são concatenadas num VARCHAR2 e só descarregadas
* no CLOB quando o acumulador enche (co_page_buf_limit, avaliado em BYTES para ser
* seguro em UTF-8). Isso evita:
*   - o teto de 32 KB por página que existia quando a página era um VARCHAR2;
*   - a recopia O(n^2) da página a cada instrução emitida;
*   - uma chamada DBMS_LOB por instrução (agora uma a cada ~32 KB).
*
* Regra de ouro: quem LE um dos CLOBs precisa descarregar o acumulador antes.
*   - p_flush_doc_buf  : antes de medir/ler pdfDoc. getPDFDocLength faz isso, e os
*                        offsets da tabela xref dependem dessa medida estar correta.
*   - p_flush_page_buf : antes de ler pages(n) e ao trocar de página.
* Os CLOBs de página são temporários e liberados por p_free_pages (Reset e nas
* duas rotas de inicialização), evitando vazamento de LOB entre documentos.
*******************************************************************************/

-- A tabela de larguras e indexada pelo BYTE WinAnsi, não pelo caractere.
--
-- Era `index by car` -- VARCHAR2(1) -- e a chave vinha de `chr(byte)`. As duas
-- pontas dessa escolha custam caro fora do WE8MSWIN1252: `CHR` de 192 para
-- cima abre em AL32UTF8 uma sequência multibyte que nunca se completa
-- (`ORA-29275`), e um caractere acentuado ocupa dois bytes, que não cabem num
-- VARCHAR2(1 BYTE) (`ORA-06502`). Quem consulta já parte do caractere e
-- converte com p_winansi_byte; guardar o byte fecha o circuito sem passar por
-- texto nenhum.
type charSet is table of pls_integer index by pls_integer;

type recFont is record ( i    word, 
	 		 		   	 n pls_integer, 
	 		 		   	 type word,
						 name word,
						 dsc  tv4000,
						 up   word,
						 ut   word,
						 cw   charSet,
						 enc  word,
						 file word,
						 diff word,
						 length1 word,
						 length2 word);

type fontsArray is table of recFont index by phrase;

type recImage is record ( n number,  	 	  	 		-- ordem de inserção no documento
	 		  	 		  i number,
	 		  	 		  w number,   -- largura em pixels, como vem do arquivo
	 		  	 		  h number,   -- altura em pixels, como vem do arquivo
						  cs txt,				    -- espaço de cor: DeviceRGB, DeviceGray ou Indexed
						  bpc txt,				 	-- bits por componente de cor
	 		  	 		  f txt,  	 			 	-- formato de origem: PNG ou JPEG
						  parms txt,			 	-- o /DecodeParms deste objeto de imagem
						  pal raw(8192),			-- paleta em RAW. O PLTE valido tem no máximo
												-- 768 bytes (256 cores x 3), mas o tamanho vem
												-- do arquivo: dimensionar no limite teórico
												-- faria um PNG corrompido estourar ORA-06502.
						  trns tn,			 	 	-- índices transparentes, para montar o /Mask
						  data blob   -- os bytes já no formato que o stream espera
 );

type imagesArray is table of recImage index by txt;

type recFormat is record ( largeur number, 
	 		 		       hauteur number);
						 
type rec2chp is record ( zero txt, 
	 		 		   	 un txt); 

type rec5 is record ( zero txt, 
	 		 		  un txt,
					  deux txt,
					  trois txt,
					  quatre txt);
					  
type LinksArray is table of rec5;

type Array2dim is table of rec2chp;

type ArrayCharWidths is table of charSet index by word;

-- =============================================================================
-- Variáveis globais
--
-- O package TEM ESTADO de sessão: estas variáveis sobrevivem entre chamadas e
-- só voltam ao início em Reset. Quem gera documentos em lote na mesma sessão
-- depende disso -- e e por isso que recompilar o package derruba a sessão com
-- ORA-04068.
-- =============================================================================
 page number;               -- página corrente
 n number;                  -- ultimo número de objeto PDF emitido
 offsets tv4000;            -- offset de cada objeto no arquivo, para a xref
 -- Buffer do documento final: CLOB temporário, sem limite de tamanho
 pdfDoc CLOB;               -- o documento montado									   
 imgBlob blob;              -- BLOB de apoio na leitura de imagem
 pages tclob;               -- conteúdo de cada página (CLOB temporário, sem limite de 32k)
 -- Acumulador de escrita: p_out concatena aqui e só descarrega no CLOB quando enche.
 -- Evita uma chamada LOB por instrução e a recopia O(n^2) da página inteira.
 g_page_buf varchar2(32767);
 g_doc_buf varchar2(32767);            -- mesmo acumulador para o buffer do documento
 g_page_buf_page pls_integer;          -- página a que o acumulador pertence
 co_page_buf_limit constant pls_integer := 32000;
 state word;                -- estado do documento: 2 = dentro de uma página
 b_compress flag := false;  -- compressão dos fluxos de conteúdo ligada
 DefOrientation car;        -- orientação padrão do documento
 CurOrientation car;        -- orientação da página corrente
 OrientationChanges tbool;    -- páginas em que a orientação mudou
 k number;                  -- pontos PDF por unidade corrente (o fator de escala)
 fwPt number;               -- largura do formato, em pontos
 fhPt number;               -- altura do formato, em pontos
 fw number;                 -- largura do formato, na unidade corrente
 fh number;                 -- altura do formato, na unidade corrente
 wPt number;                -- largura da página corrente, em pontos
 hPt number;                -- altura da página corrente, em pontos
 w number;                  -- largura da página corrente, na unidade corrente
 h number;                  -- altura da página corrente, na unidade corrente
 lMargin margin;            -- margem esquerda, na unidade corrente
 tMargin margin;            -- margem superior, na unidade corrente
 rMargin margin;            -- margem direita, na unidade corrente
 bMargin margin;            -- margem inferior que dispara a quebra de página
 cMargin margin;            -- respiro interno da célula, na unidade corrente
 x number;                  -- cursor: abscissa, na unidade corrente
 y number;                  -- cursor: ordenada, na unidade corrente
 lasth number;              -- altura da última célula escrita, base do Ln sem argumento
 LineWidth number;          -- espessura do traço, na unidade corrente
 CoreFonts tv4000a;          	-- as 14 fontes padrão do PDF
 fonts fontsArray;            -- fontes já registradas neste documento
 FontFiles fontsArray;          	-- arquivos de fonte a embutir
 diffs tv4000;              	-- entradas /Differences de codificação
 images imagesArray;             	-- imagens já emitidas, pela chave do cache
 PageLinks LinksArray;          -- áreas clicáveis, por página
 links Array2dim;              -- destinos de link interno
 FontFamily word;         	-- família da fonte corrente, sempre em minúscula
 FontStyle word;          	-- estilo da fonte corrente, sempre em maiúscula
 underline flag;          	-- sublinhado ligado
 CurrentFont recFont;        -- a fonte corrente já resolvida
 FontSizePt number;         -- corpo da fonte, em pontos
 FontSize number;           -- corpo da fonte, na unidade corrente
 DrawColor phrase;          -- operador PDF já montado da cor de traço
 FillColor phrase;          -- operador PDF já montado da cor de preenchimento
 TextColor phrase;          -- operador PDF já montado da cor de texto
 ColorFlag flag;          	-- preenchimento e texto tem cores diferentes, e a de texto precisa ser reposta
 ws word;                 	-- espaçamento entre palavras, usado no alinhamento justificado
 AutoPageBreak flag;      	-- quebra de página automática ligada
 PageBreakTrigger number;   -- ordenada a partir da qual a página quebra
 InFooter flag;           	-- estamos dentro do rodapé (evita quebra recursiva)
 ZoomMode word;           	-- modo de zoom sugerido ao leitor
 LayoutMode word;         	-- modo de disposição das páginas sugerido ao leitor
 title txt;              	-- title
 subject txt;            	-- subject
 author txt;             	-- author
 keywords txt;           	-- keywords
 creator txt;            	-- creator
 AliasNbPages word;       	-- marcador trocado pelo total de páginas no fecho
 PDFVersion word;         	-- versão declarada no cabeçalho do arquivo
 
 -- Acrescentadas no porte para PL/SQL.
 fpdf_charwidths ArrayCharWidths;		-- larguras de caractere das fontes padrão
 MyHeader_Proc txt;						-- rotina de cabeçalho registrada pelo chamador
 MyHeader_ProcParam tv4000a;            -- parâmetros da rotina de cabeçalho
 MyHeader_Stmt txt;                     -- bloco PL/SQL do header, montado uma vez
 MyFooter_Stmt txt;                     -- bloco PL/SQL do footer, montado uma vez
 MyFooter_Proc txt;						-- rotina de rodapé registrada pelo chamador
 MyFooter_ProcParam tv4000a;            -- parâmetros da rotina de rodapé
 formatArray recFormat;					-- dimensões do formato corrente
 gb_mode_debug boolean := false;
 Linespacing number;
 
 -- Herdadas do porte original. O uso nunca foi esclarecido e nenhuma rotina
 -- desta base as lê; ficam para não mudar a assinatura do que já existia.
 originalsize word;
 size1 word;
 size2 word;

-- Estado da sessão e diagnóstico
 g_initialized boolean := false;       -- Init já rodou nesta sessão
 g_encoding varchar2(20) := 'UTF-8';   -- codificação de entrada declarada
 g_log_level pls_integer := 2;         -- 0=OFF, 1=ERROR, 2=WARN, 3=INFO, 4=DEBUG
 -- Buffers de escrita: documento e páginas usam CLOB temporário, alimentados
 -- pelos acumuladores g_doc_buf / g_page_buf (ver "Modelo de buffers" abaixo).
--------------------------------------------------------------------------------

-- Páginas e formatos
 type tPageFormats is table of recPageFormat index by varchar2(20);

 g_pages tPages;                           -- Modern page collection with CLOB content
 g_current_page pls_integer := 0;          -- Current page number
 g_page_formats tPageFormats;              -- Standard page format definitions
 g_default_format recPageFormat;           -- Default page format
 g_default_orientation varchar2(1) := 'P'; -- Default page orientation ('P' or 'L')
 g_formats_initialized boolean := false;  -- Flag indicating if page formats are initialized

-- guarda no cache de fontes TrueType
 g_ttf_fonts tTTFFonts;                     -- TrueType font cache
 g_ttf_fonts_count pls_integer := 0;        -- Number of loaded TTF fonts
 -- Número do objeto /FontFile2 de cada TTF já emitida neste documento. Fica
 -- fora do recTTFFont de propósito: o tipo e publico e descreve a FONTE, não
 -- a numeração interna de um documento em particular.
 g_ttf_obj tTTFObjs;

-- Limites e constantes da especificação
 -- Versão declarada no cabeçalho do arquivo
 c_PDF_VERSION CONSTANT VARCHAR2(10) := '1.4'; -- versão gravada no cabeçalho

 -- Corpo da fonte, em pontos
 c_MIN_FONT_SIZE CONSTANT NUMBER := 1;
 c_MAX_FONT_SIZE CONSTANT NUMBER := 999;

 -- Tamanho máximo do nome de fonte
 c_MAX_FONT_NAME_LENGTH CONSTANT NUMBER := 80;

 -- Faixa de cada componente RGB
 c_MIN_COLOR_VALUE CONSTANT NUMBER := 0;
 c_MAX_COLOR_VALUE CONSTANT NUMBER := 255;

 -- Níveis de registro
 c_LOG_OFF CONSTANT PLS_INTEGER := 0;
 c_LOG_ERROR CONSTANT PLS_INTEGER := 1;
 c_LOG_WARN CONSTANT PLS_INTEGER := 2;
 c_LOG_INFO CONSTANT PLS_INTEGER := 3;
 c_LOG_DEBUG CONSTANT PLS_INTEGER := 4;

 -- Pontos PDF por unidade
 c_SCALE_PT CONSTANT NUMBER := 1;          -- ponto
 c_SCALE_MM CONSTANT NUMBER := 72/25.4;    -- milímetro
 c_SCALE_CM CONSTANT NUMBER := 72/2.54;    -- centímetro
 c_SCALE_IN CONSTANT NUMBER := 72;         -- polegada

 -- Assinatura dos formatos de imagem aceitos
 c_PNG_SIGNATURE CONSTANT RAW(8) := HEXTORAW('89504E470D0A1A0A');
 c_JPEG_SOI CONSTANT RAW(2) := HEXTORAW('FFD8');

-- =============================================================================
-- Leitura e edição de PDF: estado do documento carregado
-- =============================================================================

-- O PDF carregado, em memória
g_loaded_pdf BLOB;

-- Dados lidos do arquivo
g_pdf_version VARCHAR2(10);
g_xref_offset PLS_INTEGER;
g_root_obj_id PLS_INTEGER;
g_pages_obj_id PLS_INTEGER;  -- no /Pages pai, de onde vem o que a página herda
g_loaded_page_count PLS_INTEGER := 0;

-- Tabela xref: id do objeto => offset, geração e uso
TYPE xref_entry_rec IS RECORD (
  offset PLS_INTEGER,
  generation PLS_INTEGER,
  in_use BOOLEAN
);
TYPE xref_table_type IS TABLE OF xref_entry_rec INDEX BY PLS_INTEGER;
g_xref_table xref_table_type;
-- Corpo dos objetos que moram dentro de um object stream (PDF 1.5+): eles não
-- tem offset no arquivo, então get_pdf_object não teria onde lê-los. Preenchido
-- por parse_xref_table quando a xref e um stream.
g_objstm_body tv32k;

-- guarda no cache de objetos já lidos
TYPE object_cache_type IS TABLE OF CLOB INDEX BY PLS_INTEGER;
g_object_cache object_cache_type;

-- Dados de cada página
TYPE page_info_rec IS RECORD (
  page_obj_id PLS_INTEGER,
  media_box VARCHAR2(100),
  crop_box VARCHAR2(100),
  rotate NUMBER,
  -- rotação pedida por RotatePage: a única que o OutputModifiedPDF impõe. A
  -- lida (rotate) só informa; impô-la desgirava a página que herda o /Rotate
  -- do /Pages quando o leitor não o via (issue #28)
  rotate_pedido NUMBER,
  resources_id PLS_INTEGER,
  contents_id PLS_INTEGER
);
TYPE page_info_table IS TABLE OF page_info_rec INDEX BY PLS_INTEGER;
g_page_info_table page_info_table;

-- O que foi pedido e ainda não foi aplicado
g_pdf_modified BOOLEAN := FALSE;
TYPE page_removal_list IS TABLE OF BOOLEAN INDEX BY PLS_INTEGER;
g_removed_pages page_removal_list;

-- Marcas d'água pedidas
TYPE watermark_rec IS RECORD (
  text VARCHAR2(200),
  opacity NUMBER,
  rotation NUMBER,
  page_range VARCHAR2(100),
  font_name VARCHAR2(50),
  font_size NUMBER,
  color VARCHAR2(20)
);
TYPE watermark_list IS TABLE OF watermark_rec INDEX BY PLS_INTEGER;
g_watermarks watermark_list;
g_watermark_count PLS_INTEGER := 0;

-- =============================================================================
-- Sobreposição de texto e de imagem
-- =============================================================================

TYPE overlay_rec IS RECORD (
  overlay_id VARCHAR2(50),
  overlay_type VARCHAR2(20),  -- 'TEXT' ou 'IMAGE'
  page_number PLS_INTEGER,
  x NUMBER,
  y NUMBER,
  width NUMBER,
  height NUMBER,
  content CLOB,              -- o texto, ou a referência da imagem
  image_blob BLOB,           -- só para sobreposição de imagem
  opacity NUMBER,
  rotation NUMBER,
  font_name VARCHAR2(100),
  font_size NUMBER,
  color VARCHAR2(50),
  align VARCHAR2(20),
  bold BOOLEAN,              -- só para overlay de TEXTO
  z_order PLS_INTEGER,
  maintain_aspect BOOLEAN,
  scale_to_fit BOOLEAN,
  created_date TIMESTAMP
);
TYPE overlay_list IS TABLE OF overlay_rec INDEX BY VARCHAR2(50);
g_overlays overlay_list;
g_overlay_count PLS_INTEGER := 0;

-- =============================================================================
-- Carimbo de status (HU-11): Aprovado, Cancelado, Rascunho...
-- =============================================================================
-- A configuração já validada e normalizada: StatusStamp a desenha na hora,
-- AddStatusStamp a guarda para o OutputModifiedPDF. Validar no pedido, e não
-- na hora de desenhar, faz o erro aparecer na linha de quem errou.
TYPE sts_cfg IS RECORD (
  status  VARCHAR2(20),      -- o status normalizado, em português
  texto   VARCHAR2(200),     -- o título que sai no carimbo
  estilo  VARCHAR2(10),      -- carimbo, selo ou faixa
  r       NUMBER,            -- cor, de 0 a 1
  g       NUMBER,
  b       NUMBER,
  angulo  NUMBER,            -- NULL na faixa: a diagonal da página
  borda   VARCHAR2(10),      -- simples, dupla, tracejada ou nenhuma
  raio    NUMBER,            -- canto do carimbo, em pontos
  opac    NUMBER,
  tamanho NUMBER,            -- corpo do título; NULL na faixa: ajusta à página
  linhas  tv4000,            -- linhas de apoio: data, usuário, motivo
  textura BOOLEAN,
  semente NUMBER,
  riscado BOOLEAN,
  fundo   BOOLEAN,
  pos     VARCHAR2(20),      -- centro, topo-direita... ou XY
  pos_x   NUMBER,            -- XY: centro do carimbo, em mm do canto superior
  pos_y   NUMBER,            --     esquerdo da página
  paginas VARCHAR2(4000)     -- só no PDF carregado: a faixa já interpretada
);
TYPE sts_lista IS TABLE OF sts_cfg INDEX BY PLS_INTEGER;
g_sts    sts_lista;          -- carimbos pedidos sobre o PDF carregado
g_sts_gs tbool;              -- opacidades (x100) usadas no documento em geração

-- =============================================================================
-- Vários documentos abertos ao mesmo tempo: mesclar, dividir e extrair
-- =============================================================================

TYPE pdf_document_rec IS RECORD (
  pdf_id VARCHAR2(50),
  pdf_blob BLOB,
  page_count PLS_INTEGER,
  file_size NUMBER,
  pdf_version VARCHAR2(10),
  xref_offset PLS_INTEGER,
  root_obj_id PLS_INTEGER,
  -- O que já foi interpretado, guardado para não reler
  pages JSON_ARRAY_T,
  objects JSON_OBJECT_T,
  xref_table JSON_OBJECT_T,
  trailer JSON_OBJECT_T,
  loaded_date TIMESTAMP
);

TYPE pdf_collection IS TABLE OF pdf_document_rec INDEX BY VARCHAR2(50);
g_loaded_pdfs pdf_collection;
g_loaded_pdf_count PLS_INTEGER := 0;

-- Teto de PDFs abertos ao mesmo tempo
c_max_loaded_pdfs CONSTANT PLS_INTEGER := 10;

--------------------------------------------------------------------------------
-- Copiador de objetos em nível de bytes
--
-- MergePDFs, SplitPDF, ExtractPages e OutputModifiedPDF compartilham a mesma
-- raiz: copiar objetos de um PDF de origem para um novo documento, renumerando
-- as referências indiretas. O payload dos streams e copiado byte a byte
-- (DBMS_LOB.COPY), nunca por VARCHAR2, para não corromper dado binário; só a
-- porção ASCII do dicionário e reescrita.
--
-- O algoritmo foi validado contra o MuPDF: o decodificador abre o documento
-- mesclado e devolve as páginas e o texto de cada origem.
--------------------------------------------------------------------------------
-- Uma origem já indexada: xref + árvore de páginas achatada com herança resolvida
TYPE pdf_source_rec IS RECORD (
  doc       BLOB,
  xref      xref_table_type,   -- id do objeto => offset/geracao/em uso
  -- Objetos que moram DENTRO de um object stream (PDF 1.5+): eles não tem
  -- offset no arquivo, então o corpo e materializado na carga e guardado aqui.
  -- A especificação proíbe que um objeto de dentro tenha stream, então texto
  -- basta — o copiador não precisa de um segundo caminho de bytes. O id
  -- continua aparecendo em `xref` (com offset NULL) para que todo
  -- `xref.EXISTS(...)` espalhado pelo copiador siga valendo.
  objstm    tv32k,
  -- /Root e /Info lidos do trailer de verdade. A cifragem precisava deles e os
  -- procurava com uma regex nos últimos 4000 bytes do arquivo, o que funciona
  -- por acidente e falha numa atualização incremental.
  root      PLS_INTEGER,
  info      PLS_INTEGER,
  startxref PLS_INTEGER,       -- offset da seção xref mais recente (o trailer que vale)
  pages     tpi,               -- 1..n => id do objeto /Type /Page, em ordem
  media     tv32k,             -- herança resolvida, indexada pelo id da página
  resources tv32k,
  cropbox   tv32k,
  rotate    tv32k,
  rot_force tv32k,             -- /Rotate imposto pelo chamador (RotatePage)
  -- Desenho a sobrepor, indexado pelo id do objeto da página. ovl_ops são os
  -- operadores do fluxo de conteúdo; ovl_res, as entradas que precisam entrar
  -- no /Resources dela (fonte, ExtGState da opacidade, XObject da imagem).
  ovl_ops   tv32k,
  ovl_res   tv32k,
  -- Imagens a sobrepor. Uma página pode ter várias, então a lista e própria e
  -- ovl_img_pag diz de qual pagina cada uma e; os ids dos objetos só existem
  -- na montagem, e e lá que /XObject entra no /Resources.
  ovl_img_dic tv32k,
  ovl_img_dat tblob,
  -- O /SMask de cada imagem, quando o PNG tem canal alfa: e um objeto de
  -- imagem SEPARADO, porque o PDF não guarda a transparência dentro do pixel.
  ovl_msk_dic tv32k,
  ovl_msk_dat tblob,
  ovl_img_pag tpi
);
TYPE pdf_source_list IS TABLE OF pdf_source_rec INDEX BY PLS_INTEGER;

-- =============================================================================
-- Carimbo de integridade (HU-06): estado e tipos
--
-- O carimbo lê e reescreve dicionários de um PDF que a biblioteca não gerou, e
-- precisa devolver os bytes EXATOS: a verificação reconstrói a revisão e
-- compara byte a byte. Por isso tudo aqui é RAW, e não VARCHAR2: num banco
-- AL32UTF8 um byte alto solto (de uma string literal do dicionário) não é
-- caractere, e SUBSTRB no meio dele devolve espaço. A varredura é feita numa
-- SOMBRA em ASCII (bytes 0x80-0xFF trocados por '?', ver cb_sombra), em que a
-- posição de cada caractere é a do byte; os valores saem recortados do RAW.
-- =============================================================================
TYPE t_cb_raws IS TABLE OF RAW(32767) INDEX BY PLS_INTEGER;
-- Dicionário PDF como lista ordenada de entradas: a ordem do arquivo é mantida,
-- porque a reescrita tem de produzir os mesmos bytes que a referência.
TYPE t_cb_ents IS RECORD (k t_cb_raws, v t_cb_raws, n PLS_INTEGER := 0);

-- O dicionário /Encrypt lido (sec_ler_encrypt), direto no trailer ou em
-- objeto próprio (issue #18). Strings como bytes: /O e /U podem vir binárias.
TYPE t_sec_enc IS RECORD (
  obj PLS_INTEGER,      -- objeto que carrega o dicionário; NULL se direto
  v   NUMBER,
  r   NUMBER,
  len NUMBER,           -- /Length de topo, em bits
  p   NUMBER,
  o   RAW(64),
  u   RAW(64),
  oe  RAW(64),
  ue  RAW(64),
  id  RAW(64),          -- primeiro elemento do /ID do trailer
  cfm VARCHAR2(30)      -- /CFM do filtro que o /StmF nomeia; NULL = RC4
);
-- Uma revisão do arquivo, pela cadeia de /Prev
TYPE t_cb_sec IS RECORD (
  off     NUMBER,             -- offset da xref (base 0)
  tabela  BOOLEAN,            -- xref clássica (TRUE) ou em stream
  trailer t_cb_ents,
  fim     NUMBER              -- offset logo depois do %%EOF dela (base 0)
);
TYPE t_cb_secs IS TABLE OF t_cb_sec INDEX BY PLS_INTEGER;
-- As opções do p_options, validadas e com os números já arredondados
TYPE t_cb_opc IS RECORD (
  placement VARCHAR2(10)  := 'last_page',
  tem_pos   BOOLEAN       := FALSE,
  pos_x     NUMBER,
  pos_y     NUMBER,
  titulo    VARCHAR2(4000) := 'Carimbo de integridade',
  fonte     VARCHAR2(30)  := 'Helvetica',
  corpo     NUMBER        := 8,
  mostra_data BOOLEAN     := TRUE,
  mostra_tam  BOOLEAN     := TRUE,
  hash_todo   BOOLEAN     := FALSE,
  borda       BOOLEAN     := TRUE,
  qr          BOOLEAN     := FALSE,
  qr_tam      NUMBER      := 20,
  qr_url      VARCHAR2(4000),
  data        VARCHAR2(30),
  -- formato 2 (níveis visuais): layout, idioma, e o que veio explícito --
  -- o layout decide quadro e QR, e o explícito que o contradiz é recusado
  layout      VARCHAR2(4000),
  idioma      VARCHAR2(4000),
  tem_titulo  BOOLEAN := FALSE,
  tem_borda   BOOLEAN := FALSE,
  tem_qr      BOOLEAN := FALSE,
  tem_qrtam   BOOLEAN := FALSE,
  tem_qrurl   BOOLEAN := FALSE,
  tem_tam     BOOLEAN := FALSE,
  tem_hash    BOOLEAN := FALSE,
  tem_idioma  BOOLEAN := FALSE
);
-- O documento de origem, como o carimbo precisa dele
TYPE t_cb_doc IS RECORD (
  src      pdf_source_rec,
  secs     t_cb_secs,         -- 1 = a revisão mais nova
  tam      NUMBER
);
g_cb_info    VARCHAR2(4000);  -- GetStampInfo: o último StampPDF bem-sucedido
g_cb_altos   RAW(128);        -- bytes 0x80..0xFF, para a sombra ASCII
g_cb_interr  RAW(128);        -- e 128 '?'
g_cb_larg    tpi;             -- larguras da Helvetica, pelo byte WinAnsi
-- Janela de leitura do fluxo de conteúdo (ver cb_c)
g_cb_jan     VARCHAR2(32767);
g_cb_jan_ini NUMBER := 0;
g_cb_jan_tam PLS_INTEGER := 0;
g_cb_fluxo   BLOB;

-- =============================================================================
-- Criptografia do documento
--
-- Estas declarações ficavam no meio do corpo do package, depois de dezenas de
-- subprogramas -- o que o PL/SQL não aceita (PLS-00103): uma vez que um corpo
-- de subprograma aparece na parte declarativa, não se declara mais nada. Foram
-- trazidas para junto das demais globais, e o check_declarations.py guarda a
-- regra.
-- =============================================================================
g_encrypt_method VARCHAR2(20) := NULL;
g_user_password VARCHAR2(100) := NULL;
g_owner_password VARCHAR2(100) := NULL;
g_sec_permissions PLS_INTEGER := -1;
g_encrypt_obj_num PLS_INTEGER := NULL;  -- número do objeto do dicionário /Encrypt
g_file_id RAW(16) := NULL;              -- /ID do documento
g_o_value RAW(32) := NULL;              -- entrada /O do dicionário de cifragem
g_u_value RAW(32) := NULL;              -- entrada /U do dicionário de cifragem
g_encryption_key RAW(16) := NULL;       -- chave derivada da senha

-- Cadeia de enchimento da cifragem, 32 bytes fixados pela especificação
c_PDF_PADDING CONSTANT RAW(32) := HEXTORAW(
  '28BF4E5E4E758A4164004E56FFFA0108' ||
  '2E2E00B6D0683E802F0CA9FE6453697A'
);

-- =============================================================================
-- Declarações antecipadas
--
-- Só para subprograma PRIVADO chamado antes de ser definido; repetir aqui um
-- publico, que a spec já declara, da PLS-00305. Os buffers de escrita são
-- descarregados por rotinas definidas mais adiante e usadas antes:
-- getPDFDocLength precisa descarregar o acumulador do documento para medir o
-- offset correto da xref.
-- =============================================================================
procedure p_flush_doc_buf;
procedure p_flush_page_buf;
procedure p_ensure_page_clob(p_page in pls_integer);
procedure p_free_pages;

-- Callbacks de header/footer: validados e montados em SetHeaderProc/SetFooterProc,
-- que aparecem antes destas rotinas no corpo do package.
function p_assert_callback_name(p_name in varchar2) return varchar2;
function buildPlsqlStatment(callbackProc in varchar2,
                            tParam in tv4000a default noParam) return varchar2;

-- Leitura de dicionário pelas entradas de topo (issue #16): definida junto do
-- copiador, mas o leitor do LoadPDF e o DecryptPDF, que aparecem antes, também
-- a usam.
function pdf_key_pos(p_dict in varchar2, p_key in varchar2) return pls_integer;
function pdf_dict_value(p_dict in varchar2, p_key in varchar2) return varchar2;
function pdf_ref_id(p_val in varchar2) return pls_integer;
function pdf_obj_body(p_src in pdf_source_rec, p_oid in pls_integer) return varchar2;

-- Leitura de dicionário byte a byte, sobre RAW: definida com o carimbo, mas o
-- /Encrypt (DecryptPDF, GetSecurityInfo), que aparece antes, também a usa.
-- Sobre texto, o SUBSTRB devolve espaço no lugar de byte não-ASCII, e uma
-- string binária (/O, /U) desalinha a leitura (issue #18).
function carimbo_sombra(p in raw) return varchar2;
function carimbo_entradas(p_dic in raw) return t_cb_ents;
function carimbo_valor(p in t_cb_ents, p_nome in varchar2) return raw;
function carimbo_ref_exata(p in raw) return pls_integer;

-- Tabela de páginas do LoadPDF: a leitura plana é a reserva do percurso pela
-- árvore, que vem antes dela no corpo (issue #28).
procedure parse_page_tree_plana;

-- Copiador de objetos PDF: implementado junto de MergePDFs/SplitPDF/ExtractPages,
-- mas OutputModifiedPDF, que aparece antes no corpo, também o usa.
function pdf_src_load(p_doc in blob,
                     p_chave in raw default null,
                     p_aes in boolean default false,
                     p_r6 in boolean default false,
                     p_materializar in boolean default true,
                     p_paginas in boolean default true)
  return pdf_source_rec;
function pdf_parse_pages(p_spec in varchar2, p_total in pls_integer) return tpi;
function pdf_assemble(p_srcs in out nocopy pdf_source_list,
                      p_sel  in out nocopy tpi2,
                      p_info in pls_integer default null) return blob;

function compute_object_key(p_enc_key raw, p_obj_num pls_integer,
                            p_gen_num pls_integer default 0,
                            p_key_length pls_integer default 128) return raw;

-- Geradores dos operadores de marca d'água e overlay: ficam junto do copiador,
-- porque dependem de pdf_dict_value e companhia, mas quem os chama e
-- OutputModifiedPDF, que aparece antes.
function ovl_marca_dagua(p_texto in varchar2, p_larg in number, p_alt in number,
                         p_rot in number, p_corpo in number, p_opac in number,
                         p_r in number, p_g in number, p_b in number)
  return varchar2;
function ovl_largura(p_txt in varchar2, p_corpo in number,
                     p_fonte in varchar2 default null,
                     p_bold in boolean default false) return number;
function ovl_texto(p_x in number, p_y in number, p_texto in varchar2,
                   p_corpo in number, p_rot in number, p_opac in number,
                   p_r in number, p_g in number, p_b in number,
                   p_fonte in varchar2 default null,
                   p_bold in boolean default false,
                   p_align in varchar2 default 'left',
                   p_larg in number default null) return varchar2;
function ovl_imagem(p_x in number, p_y in number, p_larg in number,
                    p_alt in number, p_nome in varchar2, p_rot in number,
                    p_opac in number) return varchar2;
function ovl_recursos_texto(p_gs in varchar2, p_fontes in varchar2)
  return varchar2;
function ovl_gs_entrada(p_opac in number) return varchar2;
function ovl_fonte_nome(p_fonte in varchar2, p_bold in boolean) return varchar2;
function ovl_fonte_entrada(p_fonte in varchar2, p_bold in boolean)
  return varchar2;
-- Carimbo de status: o desenho mora no fim do body, junto da API; quem o chama
-- antes são o OutputModifiedPDF e o dicionário de recursos da geração.
function sts_desenho(p_c in sts_cfg, p_lv in number, p_av in number,
                     p_rot in number, p_w in number, p_h in number,
                     p_fb in varchar2, p_fr in varchar2) return varchar2;
function sts_opacidades(p_c in sts_cfg) return tn;
procedure sts_acrescentar(p_ops in out nocopy varchar2, p_novo in varchar2);
procedure ovl_img_xobject(p_img in blob, o_dic out varchar2,
                          o_dados in out nocopy blob,
                          o_larg out number, o_alt out number,
                          o_msk_dic out varchar2,
                          o_msk_dat in out nocopy blob);

-- print: saída bruta do modo de depuração. Não participa da geração do PDF.
procedure print (pstr in varchar2) is
begin
  -- escolhe o destino da saída
  htp.p(pstr);
  -- o método de saída desta base
  end print;

----------------------------------------------------------------------------------
-- Se existe, neste package, a rotina que emite as fontes adicionais
-- lv_existing_methods PRECISA listar todas as rotinas "p_put..." do package.
----------------------------------------------------------------------------------
function methode_exists(pMethodName in varchar2) return boolean is
lv_existing_methods varchar2(200) := 'p_putstream,p_putxobjectdict,p_putresourcedict,p_putfonts,p_putimages,p_putresources,p_putinfo,p_putcatalog,p_putheader,p_puttrailer,p_putpages';
begin
   if (instr(lv_existing_methods, lower(pMethodName) ) > 0 ) then
     return true;
   end if;
   return false;
exception 
  when others then
   return false;
end methode_exists;

----------------------------------------------------------------------------------
-- Mede o documento já montado no CLOB pdfDoc.
----------------------------------------------------------------------------------
-- O comprimento alimenta os offsets da tabela xref (p_newobj): o acumulador
-- precisa estar descarregado antes de medir, ou os offsets saem errados.
function getPDFDocLength return pls_integer is
begin
  p_flush_doc_buf;
  return nvl(dbms_lob.getlength(pdfDoc), 0);
exception
  when others then
   error('getPDFDocLength : '||sqlerrm);
   return -1;
end getPDFDocLength;

----------------------------------------------------------------------------------
-- larguras da família Courier
----------------------------------------------------------------------------------
-- <larguras-das-fontes: gerado, nao edite>
----------------------------------------------------------------------------------------
-- Larguras das 14 fontes padrão do PDF, em milésimos de em.
--
-- GERADA a partir das fontes primárias: os AFM da Adobe, as tabelas do
-- reportlab -- que se conferem entre si, glifo a glifo -- e a
-- WinAnsiEncoding. NÃO EDITE À MÃO daqui até o fecho do bloco, NEM O
-- COMENTÁRIO: a edição se perde na geração seguinte, e até lá o CI acusa o
-- bloco como desatualizado. Para mudar este texto, mude o gerador.
--
-- Cada família é uma sequência de 256 campos de 4 dígitos, um por posição da
-- codificação. A chave da tabela indexada é O BYTE WinAnsi, não o caractere.
--
-- Era `chr(i)`, e não podia ser: CHR devolve o caractere cujo BYTE é i no
-- charset do banco, e em AL32UTF8 os valores de 128 a 191 dão caractere
-- inválido enquanto os de 192 para cima abrem uma sequência multibyte que
-- nunca se completa -- `ORA-29275`. O relato que expôs isso é a issue 16 do
-- projeto de origem: em AL32UTF8 o erro estourava na PRIMEIRA chamada que
-- carregasse uma métrica, com a pilha apontando para a linha da tabela onde
-- aparece o `chr(192)`. Em WE8MSWIN1252 todo valor de 0 a 255 é caractere
-- válido de um byte, e por isso o mesmo código sempre funcionou lá.
--
-- O byte já era o que a tabela guardava: quem consulta parte do caractere,
-- converte para WinAnsi com p_winansi_byte e só então mede. Indexar por
-- PLS_INTEGER tira o CHR do caminho e acaba com a conversão de ida e volta.
----------------------------------------------------------------------------------------
function p_larguras_de(p_tabela in varchar2) return charSet is
  mySet charSet;
begin
  for i in 0..255 loop
    mySet(i) := to_number(substr(p_tabela, i * 4 + 1, 4));
  end loop;
  return mySet;
end p_larguras_de;

-- p_digitos_da_familia: a tabela de larguras de uma das 14 fontes padrão,
-- 256 entradas de 4 dígitos na ordem do WinAnsi. Fica em código, e não em
-- tabela do banco, porque a biblioteca não cria objeto no schema.
function p_digitos_da_familia(p_familia in varchar2) return varchar2 is
begin
  case p_familia
    when 'Courier' then return
      '0600060006000600060006000600060006000600060006000600060006000600060006000600' ||
      '0600060006000600060006000600060006000600060006000600060006000600060006000600' ||
      '0600060006000600060006000600060006000600060006000600060006000600060006000600' ||
      '0600060006000600060006000600060006000600060006000600060006000600060006000600' ||
      '0600060006000600060006000600060006000600060006000600060006000600060006000600' ||
      '0600060006000600060006000600060006000600060006000600060006000600060006000600' ||
      '0600060006000600060006000600060006000600060006000600060006000600060006000600' ||
      '0600060006000600060006000600060006000600060006000600060006000600060006000600' ||
      '0600060006000600060006000600060006000600060006000600060006000600060006000600' ||
      '0600060006000600060006000600060006000600060006000600060006000600060006000600' ||
      '0600060006000600060006000600060006000600060006000600060006000600060006000600' ||
      '0600060006000600060006000600060006000600060006000600060006000600060006000600' ||
      '0600060006000600060006000600060006000600060006000600060006000600060006000600' ||
      '060006000600060006000600060006000600';
    when 'Helvetica' then return
      '0278027802780278027802780278027802780278027802780278027802780278027802780278' ||
      '0278027802780278027802780278027802780278027802780278027802780355055605560889' ||
      '0667019103330333038905840278033302780278055605560556055605560556055605560556' ||
      '0556027802780584058405840556101506670667072207220667061107780722027805000667' ||
      '0556083307220778066707780722066706110722066709440667066706110278027802780469' ||
      '0556033305560556050005560556027805560556022202220500022208330556055605560556' ||
      '0333050002780556050007220500050005000334026003340584035005560350022205560333' ||
      '1000055605560333100006670333100003500611035003500222022203330333035005561000' ||
      '0333100005000333094403500500066702780333055605560556055602600556033307370370' ||
      '0556058403330737033304000584033303330333055605370278033303330365055608340834' ||
      '0834061106670667066706670667066710000722066706670667066702780278027802780722' ||
      '0722077807780778077807780584077807220722072207220667066706110556055605560556' ||
      '0556055608890500055605560556055602780278027802780556055605560556055605560556' ||
      '058406110556055605560556050005560500';
    when 'Helveticab' then return
      '0278027802780278027802780278027802780278027802780278027802780278027802780278' ||
      '0278027802780278027802780278027802780278027802780278027803330474055605560889' ||
      '0722023803330333038905840278033302780278055605560556055605560556055605560556' ||
      '0556033303330584058405840611097507220722072207220667061107780722027805560722' ||
      '0611083307220778066707780722066706110722066709440667066706110333027803330584' ||
      '0556033305560611055606110556033306110611027802780556027808890611061106110611' ||
      '0389055603330611055607780556055605000389028003890584035005560350027805560500' ||
      '1000055605560333100006670333100003500611035003500278027805000500035005561000' ||
      '0333100005560333094403500500066702780333055605560556055602800556033307370370' ||
      '0556058403330737033304000584033303330333061105560278033303330365055608340834' ||
      '0834061107220722072207220722072210000722066706670667066702780278027802780722' ||
      '0722077807780778077807780584077807220722072207220667066706110556055605560556' ||
      '0556055608890556055605560556055602780278027802780611061106110611061106110611' ||
      '058406110611061106110611055606110556';
    when 'Helveticai' then return
      '0278027802780278027802780278027802780278027802780278027802780278027802780278' ||
      '0278027802780278027802780278027802780278027802780278027802780355055605560889' ||
      '0667019103330333038905840278033302780278055605560556055605560556055605560556' ||
      '0556027802780584058405840556101506670667072207220667061107780722027805000667' ||
      '0556083307220778066707780722066706110722066709440667066706110278027802780469' ||
      '0556033305560556050005560556027805560556022202220500022208330556055605560556' ||
      '0333050002780556050007220500050005000334026003340584035005560350022205560333' ||
      '1000055605560333100006670333100003500611035003500222022203330333035005561000' ||
      '0333100005000333094403500500066702780333055605560556055602600556033307370370' ||
      '0556058403330737033304000584033303330333055605370278033303330365055608340834' ||
      '0834061106670667066706670667066710000722066706670667066702780278027802780722' ||
      '0722077807780778077807780584077807220722072207220667066706110556055605560556' ||
      '0556055608890500055605560556055602780278027802780556055605560556055605560556' ||
      '058406110556055605560556050005560500';
    when 'Helveticabi' then return
      '0278027802780278027802780278027802780278027802780278027802780278027802780278' ||
      '0278027802780278027802780278027802780278027802780278027803330474055605560889' ||
      '0722023803330333038905840278033302780278055605560556055605560556055605560556' ||
      '0556033303330584058405840611097507220722072207220667061107780722027805560722' ||
      '0611083307220778066707780722066706110722066709440667066706110333027803330584' ||
      '0556033305560611055606110556033306110611027802780556027808890611061106110611' ||
      '0389055603330611055607780556055605000389028003890584035005560350027805560500' ||
      '1000055605560333100006670333100003500611035003500278027805000500035005561000' ||
      '0333100005560333094403500500066702780333055605560556055602800556033307370370' ||
      '0556058403330737033304000584033303330333061105560278033303330365055608340834' ||
      '0834061107220722072207220722072210000722066706670667066702780278027802780722' ||
      '0722077807780778077807780584077807220722072207220667066706110556055605560556' ||
      '0556055608890556055605560556055602780278027802780611061106110611061106110611' ||
      '058406110611061106110611055606110556';
    when 'Times' then return
      '0250025002500250025002500250025002500250025002500250025002500250025002500250' ||
      '0250025002500250025002500250025002500250025002500250025003330408050005000833' ||
      '0778018003330333050005640250033302500278050005000500050005000500050005000500' ||
      '0500027802780564056405640444092107220667066707220611055607220722033303890722' ||
      '0611088907220722055607220667055606110722072209440722072206110333027803330469' ||
      '0500033304440500044405000444033305000500027802780500027807780500050005000500' ||
      '0333038902780500050007220500050004440480020004800541035005000350033305000444' ||
      '1000050005000333100005560333088903500611035003500333033304440444035005001000' ||
      '0333098003890333072203500444072202500333050005000500050002000500033307600276' ||
      '0500056403330760033304000564030003000333050004530250033303000310050007500750' ||
      '0750044407220722072207220722072208890667061106110611061103330333033303330722' ||
      '0722072207220722072207220564072207220722072207220722055605000444044404440444' ||
      '0444044406670444044404440444044402780278027802780500050005000500050005000500' ||
      '056405000500050005000500050005000500';
    when 'Timesb' then return
      '0250025002500250025002500250025002500250025002500250025002500250025002500250' ||
      '0250025002500250025002500250025002500250025002500250025003330555050005001000' ||
      '0833027803330333050005700250033302500278050005000500050005000500050005000500' ||
      '0500033303330570057005700500093007220667072207220667061107780778038905000778' ||
      '0667094407220778061107780722055606670722072210000722072206670333027803330581' ||
      '0500033305000556044405560444033305000556027803330556027808330556050005560556' ||
      '0444038903330556050007220500050004440394022003940520035005000350033305000500' ||
      '1000050005000333100005560333100003500667035003500333033305000500035005001000' ||
      '0333100003890333072203500444072202500333050005000500050002200500033307470300' ||
      '0500057003330747033304000570030003000333055605400250033303000330050007500750' ||
      '0750050007220722072207220722072210000722066706670667066703890389038903890722' ||
      '0722077807780778077807780570077807220722072207220722061105560500050005000500' ||
      '0500050007220444044404440444044402780278027802780500055605000500050005000500' ||
      '057005000556055605560556050005560500';
    when 'Timesi' then return
      '0250025002500250025002500250025002500250025002500250025002500250025002500250' ||
      '0250025002500250025002500250025002500250025002500250025003330420050005000833' ||
      '0778021403330333050006750250033302500278050005000500050005000500050005000500' ||
      '0500033303330675067506750500092006110611066707220611061107220722033304440667' ||
      '0556083306670722061107220611050005560722061108330611055605560389027803890422' ||
      '0500033305000500044405000444027805000500027802780444027807220500050005000500' ||
      '0389038902780500044406670444044403890400027504000541035005000350033305000556' ||
      '0889050005000333100005000333094403500556035003500333033305560556035005000889' ||
      '0333098003890333066703500389055602500389050005000500050002750500033307600276' ||
      '0500067503330760033304000675030003000333050005230250033303000310050007500750' ||
      '0750050006110611061106110611061108890667061106110611061103330333033303330722' ||
      '0667072207220722072207220675072207220722072207220556061105000500050005000500' ||
      '0500050006670444044404440444044402780278027802780500050005000500050005000500' ||
      '067505000500050005000500044405000444';
    when 'Timesbi' then return
      '0250025002500250025002500250025002500250025002500250025002500250025002500250' ||
      '0250025002500250025002500250025002500250025002500250025003890555050005000833' ||
      '0778027803330333050005700250033302500278050005000500050005000500050005000500' ||
      '0500033303330570057005700500083206670667066707220667066707220778038905000667' ||
      '0611088907220722061107220667055606110722066708890667061106110333027803330570' ||
      '0500033305000500044405000444033305000556027802780500027807780556050005000500' ||
      '0389038902780556044406670500044403890348022003480570035005000350033305000500' ||
      '1000050005000333100005560333094403500611035003500333033305000500035005001000' ||
      '0333100003890333072203500389061102500389050005000500050002200500033307470266' ||
      '0500060603330747033304000570030003000333057605000250033303000300050007500750' ||
      '0750050006670667066706670667066709440667066706670667066703890389038903890722' ||
      '0722072207220722072207220570072207220722072207220611061105000500050005000500' ||
      '0500050007220444044404440444044402780278027802780500055605000500050005000500' ||
      '057005000556055605560556044405000444';
    when 'Symbol' then return
      '0250025002500250025002500250025002500250025002500250025002500250025002500250' ||
      '0250025002500250025002500250025002500250025002500250025003330713050005490833' ||
      '0778043903330333050005490250054902500278050005000500050005000500050005000500' ||
      '0500027802780549054905490444054907220667072206120611076306030722033306310722' ||
      '0686088907220722076807410556059206110690043907680645079506110333086303330658' ||
      '0500050006310549054904940439052104110603032906030549054905760521054905490521' ||
      '0549060304390576071306860493068604940480020004800549000000000000000000000000' ||
      '0000000000000000000000000000000000000000000000000000000000000000000000000000' ||
      '0000000000000000000000000000000007500620024705490167071305000753075307530753' ||
      '1042098706030987060304000549041105490549071304940460054905490549054910000603' ||
      '1000065808230686079509870768076808230768076807130713071307130713071307130768' ||
      '0713079007900890082305490250071306030603104209870603098706030494032907900790' ||
      '0786071303840384038403840384038404940494049404940000032902740686068606860384' ||
      '038403840384038403840494049404940000';
    when 'Zapfdingbats' then return
      '0000000000000000000000000000000000000000000000000000000000000000000000000000' ||
      '0000000000000000000000000000000000000000000000000000027809740961097409800719' ||
      '0789079007910690096009390549085509110933091109450974075508460762076105710677' ||
      '0763076007590754049405520537057706920786078807880790079307940816082307890841' ||
      '0823083308160831092307440723074907900792069507760768079207590707070806820701' ||
      '0826081507890789070706870696068907860787071307910785079108730761076207620759' ||
      '0759089208920788078404380138027704150392039206680668000003900390031703170276' ||
      '0276050905090410041002340234033403340000000000000000000000000000000000000000' ||
      '0000000000000000000000000000000000000732054405440910066707600760077605950694' ||
      '0626078807880788078807880788078807880788078807880788078807880788078807880788' ||
      '0788078807880788078807880788078807880788078807880788078807880788078807880788' ||
      '0788078807880894083810160458074809240748091809270928092808340873082809240924' ||
      '0917093009310463088308360836086708670696069608740000087407600946077108650771' ||
      '088809670888083108730927097009180000';
  else return null;
  end case;
end p_digitos_da_familia;

----------------------------------------------------------------------------------------
-- A métrica de uma chave 'família+estilo'. Devolve tabela VAZIA para chave
-- desconhecida — quem chama decide o que fazer com isso, e precisa checar
-- ANTES de percorrer: sobre tabela vazia, .first e .last são nulos.
----------------------------------------------------------------------------------------
function p_larguras_da_fonte(p_chave in varchar2) return charSet is
  l_digitos varchar2(1100);
  l_vazia   charSet;
begin
  l_digitos := p_digitos_da_familia(
    case lower(p_chave)
      when 'courier' then 'Courier'
      when 'courierb' then 'Courier'
      when 'courieri' then 'Courier'
      when 'courierbi' then 'Courier'
      when 'helvetica' then 'Helvetica'
      when 'helveticab' then 'Helveticab'
      when 'helveticai' then 'Helveticai'
      when 'helveticabi' then 'Helveticabi'
      when 'times' then 'Times'
      when 'timesb' then 'Timesb'
      when 'timesi' then 'Timesi'
      when 'timesbi' then 'Timesbi'
      when 'symbol' then 'Symbol'
      when 'zapfdingbats' then 'Zapfdingbats'
    end);
  if l_digitos is null then
    return l_vazia;
  end if;
  return p_larguras_de(l_digitos);
end p_larguras_da_fonte;
-- </larguras-das-fontes>

----------------------------------------------------------------------------------
-- p_includeFont: carrega no cache as larguras de caractere de uma fonte padrão.
----------------------------------------------------------------------------------
procedure p_includeFont (pfontname in varchar2) is
  mySet charSet;
begin
  if pfontname is null then
    return;
  end if;
  mySet := p_larguras_da_fonte(pfontname);
  -- Chave desconhecida devolve tabela vazia. NÃO se registra vazia: quem chama
  -- (SetFont) testa fpdf_charwidths.exists e levanta a mensagem
  -- 'Could not include font metric file'. Registrar vazia faria o exists
  -- passar e o erro só aparecer depois, na medida do texto, com a fonte
  -- medindo zero.
  if mySet.count > 0 then
    fpdf_charwidths(pfontname) := mySet;
  end if;
end p_includeFont;

----------------------------------------------------------------------------------
-- p_getFontMetrics: as larguras de caractere de uma fonte já carregada.
----------------------------------------------------------------------------------
function p_getFontMetrics(pFontName in varchar2) return charSet is
begin
  return p_larguras_da_fonte(pFontName);
end p_getFontMetrics;

----------------------------------------------------------------------------------
-- imageExists: se a imagem já foi emitida neste documento, pela chave do cache.
----------------------------------------------------------------------------------
function imageExists(pFile in varchar2) return boolean is
begin
  if (images.exists(lower(pFile))) then
     return true;
  end if;
  return false;
exception 
  when others then
   error('imageExists : '||sqlerrm);
   return false;
end imageExists;

----------------------------------------------------------------------------------
-- charwidthsExists: se as larguras de caractere desta fonte já estão no cache.
----------------------------------------------------------------------------------
function fpdf_charwidthsExists(pFontName in varchar2) return boolean is
chTab charSet;
begin
  if (fpdf_charwidths.exists(pFontName)) then
     chTab := fpdf_charwidths(pFontName);
	 if (nvl(chTab.count, 0) > 0) then
       return true;
	 end if;
  end if;
  return false;
exception
  when others then
    return false;
end fpdf_charwidthsExists;

----------------------------------------------------------------------------------
-- fontsExists: se a fonte já foi registrada neste documento.
----------------------------------------------------------------------------------

/*******************************************************************************
* log_message (privada): registro no DBMS_APPLICATION_INFO e no DBMS_OUTPUT
*******************************************************************************/
procedure log_message(
  p_level pls_integer,
  p_message varchar2
) is
  l_log_text varchar2(4000);
  l_level_name varchar2(10);
begin
  if p_level <= g_log_level and gb_mode_debug then
    l_level_name := case p_level
      when 1 then 'ERROR'
      when 2 then 'WARN'
      when 3 then 'INFO'
      when 4 then 'DEBUG'
      else 'UNKNOWN'
    end;

    l_log_text := to_char(sysdate, 'YYYY-MM-DD HH24:MI:SS') || ' [' ||
                  l_level_name || '] ' || substr(p_message, 1, 3900);

    -- escreve no DBMS_OUTPUT, para a sessão interativa
    dbms_output.put_line(l_log_text);

    -- e também no DBMS_APPLICATION_INFO, que o acompanhamento lê
    begin
      dbms_application_info.set_client_info(substr(l_log_text, 1, 64));
    exception
      when others then
        null;  -- Silently ignore if DBMS_APPLICATION_INFO fails
    end;
  end if;
end log_message;

procedure SetLogLevel(p_level pls_integer) is
begin
  if p_level < c_LOG_OFF or p_level > c_LOG_DEBUG then
    raise_application_error(-20100,
      'Invalid log level: ' || p_level || '. Must be ' || c_LOG_OFF || '-' || c_LOG_DEBUG ||
      ' (' || c_LOG_OFF || '=OFF, ' || c_LOG_ERROR || '=ERROR, ' || c_LOG_WARN || '=WARN, ' ||
      c_LOG_INFO || '=INFO, ' || c_LOG_DEBUG || '=DEBUG)');
  end if;

  g_log_level := p_level;
  log_message(c_LOG_INFO, 'Log level changed to: ' || p_level || ' (' ||
    case p_level
      when c_LOG_OFF then 'OFF'
      when c_LOG_ERROR then 'ERROR'
      when c_LOG_WARN then 'WARN'
      when c_LOG_INFO then 'INFO'
      when c_LOG_DEBUG then 'DEBUG'
    end || ')');
end SetLogLevel;

function GetLogLevel return pls_integer is
begin
  return g_log_level;
end GetLogLevel;

-- init_page_formats: monta a tabela dos formatos de página padrão, em
-- milímetros. Roda uma vez por sessão, na primeira página.
procedure init_page_formats is
begin
  if g_formats_initialized then
    return;  -- Already initialized
  end if;

  -- ISO A séries (in mm)
  g_page_formats('A3').width := 297;
  g_page_formats('A3').height := 420;

  g_page_formats('A4').width := 210;
  g_page_formats('A4').height := 297;

  g_page_formats('A5').width := 148;
  g_page_formats('A5').height := 210;

  -- formatos norte-americanos
  g_page_formats('LETTER').width := 215.9;
  g_page_formats('LETTER').height := 279.4;

  g_page_formats('LEGAL').width := 215.9;
  g_page_formats('LEGAL').height := 355.6;

  g_page_formats('LEDGER').width := 279.4;
  g_page_formats('LEDGER').height := 431.8;

  g_page_formats('TABLOID').width := 279.4;
  g_page_formats('TABLOID').height := 431.8;

  -- demais formatos
  g_page_formats('EXECUTIVE').width := 184.15;
  g_page_formats('EXECUTIVE').height := 266.7;

  g_page_formats('FOLIO').width := 210;
  g_page_formats('FOLIO').height := 330;

  g_page_formats('B5').width := 176;
  g_page_formats('B5').height := 250;

  g_formats_initialized := true;

  log_message(4, 'Page formats initialized: ' || g_page_formats.count || ' formats');

exception
  when others then
    log_message(1, 'Error initializing page formats: ' || sqlerrm);
    raise;
end init_page_formats;

/*******************************************************************************
* get_page_format: as medidas de um formato de página pelo nome
*******************************************************************************/
function get_page_format(p_format_name varchar2) return recPageFormat is
  l_format recPageFormat;
  l_format_upper varchar2(20) := upper(p_format_name);
begin
  -- garante que a tabela de formatos já foi montada
  if not g_formats_initialized then
    init_page_formats();
  end if;

  -- procura o formato
  if g_page_formats.exists(l_format_upper) then
    l_format := g_page_formats(l_format_upper);
  else
    -- formato desconhecido: recusa, em vez de inventar uma medida
    raise_application_error(-20103,
      'Unknown page format: ' || p_format_name || '. Use A3, A4, A5, Letter, Legal, Ledger, Executive, Folio, B5, or custom format like "100,200"');
  end if;

  return l_format;
end get_page_format;

--------------------------------------------------------------------------------
-- parse_png_header: lê largura, altura e cor do IHDR de um PNG
--------------------------------------------------------------------------------
function parse_png_header(p_blob blob, p_img in out recImageBlob) return boolean is
  l_signature raw(8);
  l_chunk_length raw(4);
  l_chunk_type raw(4);
  l_ihdr_data raw(13);
  l_pos integer := 1;
  c_png_signature constant raw(8) := hextoraw('89504E470D0A1A0A');
begin
  -- confere a assinatura do PNG
  if dbms_lob.getlength(p_blob) < 33 then
    return false;
  end if;

  l_signature := dbms_lob.substr(p_blob, 8, 1);
  if l_signature != c_png_signature then
    return false;
  end if;

  -- o IHDR vem sempre logo depois da assinatura
  l_pos := 9;
  l_chunk_length := dbms_lob.substr(p_blob, 4, l_pos); -- tem de ser 0x0000000D (13 bytes)
  l_pos := l_pos + 4;
  l_chunk_type := dbms_lob.substr(p_blob, 4, l_pos);   -- tem de ser 'IHDR'
  l_pos := l_pos + 4;

  if l_chunk_type != hextoraw('49484452') then -- 'IHDR'
    return false;
  end if;

  -- o IHDR: largura(4) altura(4) profundidade(1) tipo de cor(1) ...
  l_ihdr_data := dbms_lob.substr(p_blob, 13, l_pos);

  -- Extract width (bytes 0-3, big-endian)
  p_img.width := utl_raw.cast_to_binary_integer(utl_raw.substr(l_ihdr_data, 1, 4), utl_raw.big_endian);

  -- Extract height (bytes 4-7, big-endian)
  p_img.height := utl_raw.cast_to_binary_integer(utl_raw.substr(l_ihdr_data, 5, 4), utl_raw.big_endian);

  -- Extract bit depth (byte 8)
  p_img.bit_depth := utl_raw.cast_to_binary_integer(utl_raw.substr(l_ihdr_data, 9, 1));

  -- Extract color type (byte 9)
  -- 0=grayscale, 2=RGB, 3=indexed, 4=grayscale+alpha, 6=RGBA
  p_img.color_type := utl_raw.cast_to_binary_integer(utl_raw.substr(l_ihdr_data, 10, 1));

  -- procura transparência
  p_img.has_transparency := (p_img.color_type = 4 or p_img.color_type = 6);

  p_img.file_format := 'PNG';
  p_img.mime_type := 'image/png';

  log_message(4, 'PNG parsed: ' || p_img.width || 'x' || p_img.height ||
              ', bit_depth=' || p_img.bit_depth || ', color_type=' || p_img.color_type);

  return true;
exception
  when others then
    log_message(1, 'Error parsing PNG header: ' || sqlerrm);
    return false;
end parse_png_header;

--------------------------------------------------------------------------------
-- parse_jpeg_header: lê largura, altura e componentes do SOF de um JPEG
--------------------------------------------------------------------------------
function parse_jpeg_header(p_blob blob, p_img in out recImageBlob) return boolean is
  l_marker raw(2);
  l_pos integer := 1;
  l_length integer;
  l_seg_length raw(2);
  l_seg_len integer;
  l_data raw(32767);
  c_soi constant raw(2) := hextoraw('FFD8'); -- Start of Image
  c_sof0 constant raw(2) := hextoraw('FFC0'); -- Start of Frame (baseline)
  c_sof2 constant raw(2) := hextoraw('FFC2'); -- Start of Frame (progressive)
begin
  l_length := dbms_lob.getlength(p_blob);

  if l_length < 4 then
    return false;
  end if;

  -- confere a assinatura do JPEG (marcador SOI)
  l_marker := dbms_lob.substr(p_blob, 2, 1);
  if l_marker != c_soi then
    return false;
  end if;

  l_pos := 3;

  -- varre até o marcador SOF, que traz as medidas
  while l_pos < l_length - 10 loop
    l_marker := dbms_lob.substr(p_blob, 2, l_pos);

    -- e um marcador SOF0 ou SOF2?
    if l_marker = c_sof0 or l_marker = c_sof2 then
      -- lê o tamanho do segmento
      l_seg_length := dbms_lob.substr(p_blob, 2, l_pos + 2);
      l_seg_len := utl_raw.cast_to_binary_integer(l_seg_length, utl_raw.big_endian);

      -- o SOF: tamanho(2) precisao(1) altura(2) largura(2) ...
      l_data := dbms_lob.substr(p_blob, 9, l_pos + 2);

      -- Precision (byte 2)
      p_img.bit_depth := utl_raw.cast_to_binary_integer(utl_raw.substr(l_data, 3, 1));

      -- Height (bytes 3-4, big-endian)
      p_img.height := utl_raw.cast_to_binary_integer(utl_raw.substr(l_data, 4, 2), utl_raw.big_endian);

      -- Width (bytes 5-6, big-endian)
      p_img.width := utl_raw.cast_to_binary_integer(utl_raw.substr(l_data, 6, 2), utl_raw.big_endian);

      -- Number of components (byte 7) - 1=grayscale, 3=RGB, 4=CMYK
      p_img.color_type := utl_raw.cast_to_binary_integer(utl_raw.substr(l_data, 8, 1));

      p_img.has_transparency := false; -- JPEG doesn't support transparency
      p_img.file_format := 'JPEG';
      p_img.mime_type := 'image/jpeg';

      log_message(4, 'JPEG parsed: ' || p_img.width || 'x' || p_img.height ||
                  ', bit_depth=' || p_img.bit_depth || ', components=' || p_img.color_type);

      return true;
    end if;

    -- avança para o próximo marcador
    if utl_raw.substr(l_marker, 1, 1) = hextoraw('FF') then
      -- lê o tamanho do segmento and skip
      l_seg_length := dbms_lob.substr(p_blob, 2, l_pos + 2);
      l_seg_len := utl_raw.cast_to_binary_integer(l_seg_length, utl_raw.big_endian);
      l_pos := l_pos + 2 + l_seg_len;
    else
      l_pos := l_pos + 1;
    end if;
  end loop;

  return false;
exception
  when others then
    log_message(1, 'Error parsing JPEG header: ' || sqlerrm);
    return false;
end parse_jpeg_header;

--------------------------------------------------------------------------------
-- Busca a imagem por URL direto em BLOB; substituiu o OrdImage, que exigia
-- o ORDSYS instalado
--------------------------------------------------------------------------------
function getImageFromUrl(p_Url in varchar2) return recImageBlob is
  l_img recImageBlob;
  lv_url varchar2(2000) := p_Url;
  urityp URIType;
  l_parsed boolean := false;
begin
  -- prepara o BLOB da imagem
  dbms_lob.createtemporary(l_img.image_blob, true, dbms_lob.session);

  -- normaliza a URL
  if instr(lv_url, 'http') = 0 then
    lv_url := 'http://' || owa_util.get_cgi_env('SERVER_NAME') || '/' || lv_url;
  end if;

  log_message(4, 'Fetching image from URL: ' || lv_url);

  begin
    -- busca a imagem pela URL
    urityp := URIFactory.getURI(lv_url);
    l_img.image_blob := urityp.getBlob();
    l_img.mime_type := urityp.getContentType();

    log_message(4, 'Image fetched, MIME type: ' || l_img.mime_type ||
                ', size: ' || dbms_lob.getlength(l_img.image_blob) || ' bytes');

  exception
    when others then
      raise_application_error(-20302, 'Unable to fetch image from URL: ' || p_Url || ' - ' || sqlerrm);
  end;

  -- escolhe o leitor de cabeçalho conforme o formato
  if l_img.mime_type like '%png%' or dbms_lob.substr(l_img.image_blob, 8, 1) = hextoraw('89504E470D0A1A0A') then
    l_parsed := parse_png_header(l_img.image_blob, l_img);
    if not l_parsed then
      raise_application_error(-20301, 'Invalid PNG header in image: ' || p_Url);
    end if;

  elsif l_img.mime_type like '%jpeg%' or l_img.mime_type like '%jpg%' or
        dbms_lob.substr(l_img.image_blob, 2, 1) = hextoraw('FFD8') then
    l_parsed := parse_jpeg_header(l_img.image_blob, l_img);
    if not l_parsed then
      raise_application_error(-20301, 'Invalid JPEG header in image: ' || p_Url);
    end if;

  else
    raise_application_error(-20303, 'Unsupported image format (only PNG and JPEG supported): ' ||
                           nvl(l_img.mime_type, 'unknown') || ' for URL: ' || p_Url);
  end if;

  return l_img;
exception
  when others then
    if dbms_lob.istemporary(l_img.image_blob) = 1 then
      dbms_lob.freetemporary(l_img.image_blob);
    end if;
    raise;
end getImageFromUrl;

--------------------------------------------------------------------------------
-- Lê uma imagem de tabela do banco. OBSOLETA: use ImageFromBlob
--------------------------------------------------------------------------------

procedure DebugEnabled is
begin
  gb_mode_debug := true;
end DebugEnabled;

procedure DebugDisabled is
begin
  gb_mode_debug := false;
end DebugDisabled;

function GetScaleFactor return number is
begin
	-- o fator de escala
	return k;
end GetScaleFactor;

function GetLineSpacing return number is
begin
	-- a entrelinha
	return LineSpacing;
end GetLineSpacing;

Procedure SetLineSpacing (pls in number) is
begin
    -- define a entrelinha
    LineSpacing := pls;
end SetLineSpacing;

----------------------------------------------------------------------------------
-- Rotinas que não existem no FPDF original: entraram no porte de PHP para
-- PL/SQL, onde a linguagem não oferece equivalente.
----------------------------------------------------------------------------------

-- Responde a mesma pergunta que o is_string do porte fazia: "este VARCHAR2 NÃO
-- contem um número?". Lá a resposta vinha de provocar exceção no to_number e
-- capturá-la com WHEN OTHERS; aqui vem do TO_NUMBER ... DEFAULT NULL ON
-- CONVERSION ERROR, que responde sem exceção.
-- NULO continua contando como número, porque era o comportamento antigo:
-- to_number(NULL) devolve NULL e não levanta nada.
-- Não se usa VALIDATE_CONVERSION: e função de SQL, e em expressão PL/SQL da
-- PLS-00201.
function nao_e_numero(p_txt in varchar2) return boolean is
begin
  return p_txt is not null
     and to_number(p_txt default null on conversion error) is null;
end nao_e_numero;

-- tonumber: lê um número do PDF, que usa SEMPRE ponto decimal, sem depender
-- do NLS da sessão de quem chamou.
function tonumber(v_str in varchar2) return number is
   v_num number;
   v_str2 varchar2(255);
begin
   -- Números do PDF usam ponto como separador decimal. Se a sessão estiver com
   -- vírgula (NLS_NUMERIC_CHARACTERS = ',.'), to_number(v_str) falha; nesse caso
   -- converte o ponto para o separador da sessão antes de tentar de novo.
   begin
      v_num := to_number(v_str);
   exception
      when others then
         v_num := null;
   end;
   if v_num is null then
      v_str2 := replace(v_str, '.', ',');
      begin
         v_num := to_number(v_str2);
      exception
         when others then
            v_num := null;
      end;
   end if;
   return v_num;
end;

-- tochar: escreve um número na sintaxe do PDF -- ponto decimal e sem sinal de
-- milhar --, também sem depender do NLS da sessão.
function tochar(pnum in number, pprecision in number default 2) return varchar2 is
-- O PDF exige ponto como separador decimal. A conversão usa NLS explicito para não
-- depender de (nem alterar) a configuração da sessão do chamador.
-- round antes de formatar: truncar fazia 10.999 virar 10.99 na saída
mynum word := replace(to_char(round(pnum, pprecision), 'TM9', co_nls_num), ',', '.');
ceilnum word;
decnum word;
begin
  if (instr(mynum,'.') = 0) then
    mynum := mynum || '.0';
  end if;
  ceilnum := nvl(substr(mynum,1,instr(mynum,'.')-1), '0');
  decnum := nvl(substr(mynum,instr(mynum,'.')+1), '0');
  decnum := substr(decnum,1, pprecision);
  if (pprecision = 0 ) then 
  	 mynum := ceilnum;
  else
  	 mynum := ceilnum || '.' ||decnum;
  end if; 
  return mynum;
end tochar;

-- Parâmetro IN (não IN OUT): as funções só leem o argumento. Com IN OUT, o
-- PL/SQL copiava o valor na entrada e na saída a cada chamada, e o chamador
-- era obrigado a passar uma variável — nunca uma expressão ou literal.

----------------------------------------------------------------------------------------
-- Rotinas equivalentes as do FPDF original em PHP.
----------------------------------------------------------------------------------------
procedure p_dochecks is
begin
  -- Não altera mais NLS_NUMERIC_CHARACTERS da sessão do chamador: a conversão
  -- numérica passou a ser explicita em tochar/tonumber (co_nls_num).
  -- O valor antigo (',.') ainda quebrava tonumber('10.5'), usada nas coordenadas
  -- de links, além de vazar para o código do usuário depois da geração.
  null;
end p_dochecks;

----------------------------------------------------------------------------------------
-- p_ensure_page_clob : garante que a página possui um CLOB temporário alocado.
----------------------------------------------------------------------------------------
procedure p_ensure_page_clob(p_page in pls_integer) is
begin
  if not pages.exists(p_page) then
    pages(p_page) := null;              -- cria a entrada; só então pode ir como OUT
  end if;
  if pages(p_page) is null then
    dbms_lob.createtemporary(pages(p_page), true, dbms_lob.session);
  end if;
end p_ensure_page_clob;

----------------------------------------------------------------------------------------
-- p_free_pages : libera os CLOBs temporários de todas as páginas e zera o acumulador.
--                Evita vazamento de LOB de sessão entre documentos.
----------------------------------------------------------------------------------------
procedure p_free_pages is
  i pls_integer := pages.first;
begin
  while i is not null loop
    if pages(i) is not null and dbms_lob.istemporary(pages(i)) = 1 then
      dbms_lob.freetemporary(pages(i));
    end if;
    i := pages.next(i);
  end loop;
  pages.delete;
  g_page_buf := null;
  g_page_buf_page := null;
end p_free_pages;

----------------------------------------------------------------------------------------
-- p_flush_doc_buf : descarrega o acumulador do documento no CLOB final.
--                   Chamar antes de qualquer leitura de pdfDoc (tamanho ou conteúdo).
----------------------------------------------------------------------------------------
procedure p_flush_doc_buf is
  l_len pls_integer;
begin
  l_len := nvl(length(g_doc_buf), 0);
  if l_len > 0 then
    dbms_lob.writeappend(pdfDoc, l_len, g_doc_buf);
  end if;
  g_doc_buf := null;
end p_flush_doc_buf;

----------------------------------------------------------------------------------------
-- p_flush_page_buf : descarrega o acumulador VARCHAR2 no CLOB da página correspondente.
--                    Chamar antes de trocar de página e antes de ler o conteúdo.
----------------------------------------------------------------------------------------
procedure p_flush_page_buf is
  l_len pls_integer;
begin
  if g_page_buf is null or g_page_buf_page is null then
    g_page_buf := null;
    return;
  end if;
  l_len := length(g_page_buf);
  if l_len > 0 then
    p_ensure_page_clob(g_page_buf_page);
    dbms_lob.writeappend(pages(g_page_buf_page), l_len, g_page_buf);
  end if;
  g_page_buf := null;
end p_flush_page_buf;

-- p_out: TODA saída do documento passa por aqui.
--
-- Escreve no acumulador de página quando o estado e 2 (dentro de uma página)
-- e no do documento nos demais. Concatena em VARCHAR2 e só descarrega no
-- CLOB quando enche: sem isso seria uma chamada DBMS_LOB por instrução
-- emitida, e a página inteira seria recopiada a cada vez.
procedure p_out(pstr in varchar2 default null, pCRLF in boolean default true) is 
lv_CRLF varchar2(2);
  lv_output varchar2(32767);
begin
  -- Passou a escrever em CLOB com DBMS_LOB.WRITEAPPEND: em VARCHAR2 a página
-- tinha teto de 32 KB
  if (pCRLF) then
    lv_CRLF := chr(10);
  end if;

  lv_output := pstr || lv_CRLF;

  -- Acrescenta uma linha ao documento
  if(state = 2) then
    -- Conteúdo de página: acumula em VARCHAR2 e descarrega no CLOB quando enche.
    -- Sem teto de 32k por página e sem recopiar a página a cada instrução.
    if g_page_buf_page is not null and g_page_buf_page != page then
      p_flush_page_buf;                      -- trocou de página: fecha a anterior
    end if;
    if nvl(lengthb(g_page_buf), 0) + nvl(lengthb(lv_output), 0) > co_page_buf_limit then
      p_flush_page_buf;
    end if;
    g_page_buf_page := page;
    g_page_buf := g_page_buf || lv_output;
  else
    -- Documento: mesmo acumulador, uma chamada LOB a cada ~32 KB em vez de
    -- uma por instrução emitida.
    if lv_output is not null then
      if nvl(lengthb(g_doc_buf), 0) + lengthb(lv_output) > co_page_buf_limit then
        p_flush_doc_buf;
      end if;
      g_doc_buf := g_doc_buf || lv_output;
    end if;
  end if;
exception
  when others then
    error('p_out : '||sqlerrm);
end p_out;

-- p_newobj: abre um objeto PDF novo, numera e guarda o offset para a xref.
procedure p_newobj is
begin
	-- Begin a new object
	n := n + 1;
	offsets(n) := getPDFDocLength();
	p_out(n || ' 0 obj');
exception 
  when others then
   error('p_newobj : '||sqlerrm);
end p_newobj;

----------------------------------------------------------------------------------------
-- Escapa uma string literal do PDF: dentro de (...) a barra invertida inicia
-- sequência de escape, então ela e os dois parênteses precisam de barra na
-- frente. A ORDEM importa: a barra vem PRIMEIRO, senão as barras que o próprio
-- escape dos parênteses introduz seriam escapadas de novo.
--
-- Esta e a ÚNICA implementação. Existiam cinco, e TRÊS estavam erradas:
-- procuravam por '\\' e trocavam por '\\\\'. Em PL/SQL não há escape em
-- literal, então aquilo procura DUAS barras e troca por QUATRO — e uma barra
-- sozinha, que é o caso comum, passava intacta para o arquivo. O comentário
-- original dizia "Add \ before \, ( and )": a intenção estava certa, a
-- implementação não. Pegava PL_FPDF.Text e os metadados do documento (título,
-- autor, assunto, palavras-chave, criador), que passam pelo p_textstring.
----------------------------------------------------------------------------------------
-- p_winansi_byte : o byte WinAnsi de um caractere, ou NULL se ele não existe lá.
--
-- A tabela e gerada do codec cp1252 e conferida contra o MuPDF: das 217
-- posições desenháveis o leitor devolve
-- todas com o caractere previsto, exceto 0xA0 e 0xAD, que o Anexo D do PDF
-- manda tratar como espaço e hífen.
--
-- Ela colapsa em duas partes. Para 224 posições o byte E o próprio ponto de
-- código, porque de 0xA0 a 0xFF o cp1252 coincide com o Latin-1. Sobram 27
-- exceções, todas entre 0x80 e 0x9F, que e onde a Microsoft pos símbolos no
-- lugar dos controles C1 -- são as do CASE abaixo.
--
-- O ponto de código sai do ASCIISTR, que devolve '\XXXX' para o que não e
-- ASCII. E o caminho que não depende de adivinhar charset de origem.
--
-- Devolve NULL para o que não existe em WinAnsi: ideograma, emoji, aspas de
-- outras escritas. Quem chama decide o que fazer com isso.
----------------------------------------------------------------------------------------
function p_winansi_byte(p_car in varchar2) return pls_integer is
  l_asc varchar2(24);
  l_cp  pls_integer;
begin
  if p_car is null then
    return null;
  end if;

  l_asc := asciistr(p_car);
  if l_asc = '\\' then
    l_cp := 92;                       -- o ASCIISTR escapa a própria barra
  elsif substr(l_asc, 1, 1) = '\' then
    l_cp := to_number(substr(l_asc, 2, 4), 'XXXX');
  else
    l_cp := ascii(p_car);
  end if;

  case l_cp
    when 8364 then return 128;    -- U+20AC  0x80
    when 8218 then return 130;    -- U+201A  0x82
    when 402 then return 131;     -- U+0192  0x83
    when 8222 then return 132;    -- U+201E  0x84
    when 8230 then return 133;    -- U+2026  0x85
    when 8224 then return 134;    -- U+2020  0x86
    when 8225 then return 135;    -- U+2021  0x87
    when 710 then return 136;     -- U+02C6  0x88
    when 8240 then return 137;    -- U+2030  0x89
    when 352 then return 138;     -- U+0160  0x8A
    when 8249 then return 139;    -- U+2039  0x8B
    when 338 then return 140;     -- U+0152  0x8C
    when 381 then return 142;     -- U+017D  0x8E
    when 8216 then return 145;    -- U+2018  0x91
    when 8217 then return 146;    -- U+2019  0x92
    when 8220 then return 147;    -- U+201C  0x93
    when 8221 then return 148;    -- U+201D  0x94
    when 8226 then return 149;    -- U+2022  0x95
    when 8211 then return 150;    -- U+2013  0x96
    when 8212 then return 151;    -- U+2014  0x97
    when 732 then return 152;     -- U+02DC  0x98
    when 8482 then return 153;    -- U+2122  0x99
    when 353 then return 154;     -- U+0161  0x9A
    when 8250 then return 155;    -- U+203A  0x9B
    when 339 then return 156;     -- U+0153  0x9C
    when 382 then return 158;     -- U+017E  0x9E
    when 376 then return 159;     -- U+0178  0x9F
    else
      if l_cp between 0 and 127 or l_cp between 160 and 255 then
        return l_cp;                  -- identidade
      end if;
      return null;
  end case;
end p_winansi_byte;

----------------------------------------------------------------------------------------
-- p_largura_do_car : a largura de UM caractere na tabela de uma fonte padrão.
--
-- A tabela e indexada pelo BYTE WinAnsi, e quem mede texto tem o CARACTERE em
-- mãos. A conversão e esta, e ela estava faltando: o MultiCell, o Write e o
-- ovl_largura consultavam a tabela com o caractere cru, o que só casa enquanto
-- o texto for ASCII -- o primeiro acentuado dava NO_DATA_FOUND, ou ORA-06502
-- quando a variável era VARCHAR2(1 BYTE). O GetStringWidth já convertia.
--
-- Devolve 0 para o que não existe em WinAnsi, em vez de levantar: quem esta
-- MEDINDO ainda não decidiu escrever, e quem escreve (Cell, p_texto_pdf) já
-- recusa o caractere com ORA-20203 e a posição. Levantar aqui trocaria essa
-- mensagem por outra, mais pobre, num ponto anterior.
----------------------------------------------------------------------------------------
function p_largura_do_car(p_cw in charSet, p_car in varchar2)
return pls_integer is
  l_byte pls_integer := p_winansi_byte(p_car);
begin
  if l_byte is null or not p_cw.exists(l_byte) then
    return 0;
  end if;
  return p_cw(l_byte);
end p_largura_do_car;

----------------------------------------------------------------------------------------
-- p_texto_pdf : texto de conteúdo pronto para entrar entre parênteses.
--
-- Duas coisas ao mesmo tempo, e as duas precisam acontecer aqui.
--
-- 1. A conversão para WinAnsi. O dicionário da fonte declara
--    /Encoding /WinAnsiEncoding e o texto sai do banco em AL32UTF8: sem
--    traduzir, cada acentuado chega ao leitor como DOIS bytes e ele desenha
--    dois glifos -- o 'c' cedilha vira 'A' til seguido de parágrafo.
--
-- 2. O escape OCTAL do que passa de 0x7F. O byte convertido não pode ser
--    escrito cru: o documento e montado num CLOB e convertido no fim por
--    DBMS_LOB.CONVERTTOBLOB, que recodifica pelo charset do banco. Medido:
--    256 bytes entram e 422 saem. A forma '\ddd' e ASCII, atravessa intacta, e
--    o leitor a resolve como o byte. Mesma solução do stream de imagem, pelo
--    mesmo motivo.
--
-- Caractere fora do WinAnsi levanta erro com a posição, em vez de virar '?'.
-- Um boleto com o nome do sacado furado e entregue como se estivesse certo.
----------------------------------------------------------------------------------------
function p_texto_pdf(p_txt in varchar2) return varchar2 is
  l_saida varchar2(32767);
  l_car   varchar2(4);
  l_byte  pls_integer;
begin
  if p_txt is null then
    return null;
  end if;

  for i in 1 .. length(p_txt) loop
    l_car  := substr(p_txt, i, 1);
    l_byte := p_winansi_byte(l_car);

    if l_byte is null then
      raise_application_error(-20203,
        'Caractere fora de WinAnsi na posicao ' || i || ': ' || l_car
        || '. As fontes padrao do PDF so alcancam WinAnsi; para outras '
        || 'escritas, embuta uma fonte TrueType.');
    end if;

    if l_byte in (40, 41, 92) then            -- ( ) e barra: escape do PDF
      l_saida := l_saida || '\' || chr(l_byte);
    elsif l_byte between 32 and 126 then
      l_saida := l_saida || chr(l_byte);
    else
      -- Octal de TRÊS dígitos, sempre. Com menos, '\7' seguido de um dígito do
      -- texto seria lido como um número maior. O Oracle não formata em octal,
      -- então a conta e explicita.
      l_saida := l_saida
                 || '\' || to_char(trunc(l_byte / 64))
                 || to_char(trunc(mod(l_byte, 64) / 8))
                 || to_char(mod(l_byte, 8));
    end if;
  end loop;

  return l_saida;
end p_texto_pdf;

-- p_escapa_pdf: escapa o que a sintaxe de string do PDF reserva -- a barra
-- invertida e os dois parênteses. E a ÚNICA implementação do escape; escrever
-- o mesmo em outro lugar e o que o check_escape_pdf.py recusa.
function p_escapa_pdf(p_txt in varchar2) return varchar2 is
begin
  return replace(replace(replace(p_txt, '\', '\\'), '(', '\('), ')', '\)');
end p_escapa_pdf;

-- p_so_ascii: TRUE quando todo caractere do texto é ASCII (0 a 127). O ASCII()
-- de um caractere multibyte devolve o código dele inteiro no charset do banco,
-- sempre acima de 127; num banco de um byte, o acento também passa de 127.
function p_so_ascii(pstr in varchar2) return boolean is
begin
  for i in 1 .. nvl(length(pstr), 0) loop
    if ascii(substr(pstr, i, 1)) > 127 then
      return false;
    end if;
  end loop;
  return true;
end p_so_ascii;

-- p_textstring: uma text string do PDF (ISO 32000-1, 7.9.2.2), como o /Info a
-- guarda. Texto todo ASCII vai literal, entre parênteses e com escape. Com
-- qualquer outro caractere, vai em UTF-16BE com o BOM FE FF, numa string
-- hexadecimal.
--
-- Antes ia sempre literal, no charset do banco: em AL32UTF8 o "ó" chegava ao
-- arquivo como os dois bytes C3 B3, que o leitor lê em PDFDocEncoding como
-- "Ã³". E pior: o documento é montado num CLOB, e o offset de cada objeto é
-- contado em CARACTERES; cada acento no /Info deslocava em um byte todos os
-- objetos seguintes e o startxref. Leitor tolerante reconstrói a xref em
-- silêncio; o StampPDF recusava o arquivo (issue #19). A string hexadecimal é
-- ASCII: um caractere por byte, e o offset volta a valer.
function p_textstring(pstr in varchar2) return varchar2 is
begin
  if p_so_ascii(pstr) then
    -- passa pelo UTF8ToPDFString: e ele que escapa parêntese e barra invertida
    return '(' || UTF8ToPDFString(pstr, true) || ')';
  end if;
  return '<FEFF' || rawtohex(utl_i18n.string_to_raw(pstr, 'AL16UTF16')) || '>';
end p_textstring;

-- p_uristring: a URI de um link. A /URI é string ASCII (ISO 32000-1, 12.6.4.7),
-- não text string: o que não for ASCII vai como %XX dos bytes UTF-8, como o
-- RFC 3986 manda para um IRI. Um "ó" no caminho vira %C3%B3; o resto do texto
-- não muda, inclusive um %XX que já venha codificado.
function p_uristring(pstr in varchar2) return varchar2 is
  l_saida varchar2(32767);
  l_c     varchar2(8 char);
  l_hex   varchar2(32);
begin
  if p_so_ascii(pstr) then
    return p_textstring(pstr);
  end if;
  for i in 1 .. length(pstr) loop
    l_c := substr(pstr, i, 1);
    if ascii(l_c) > 127 then
      l_hex := rawtohex(utl_i18n.string_to_raw(l_c, 'AL32UTF8'));
      for j in 0 .. length(l_hex) / 2 - 1 loop
        l_saida := l_saida || '%' || substr(l_hex, 2 * j + 1, 2);
      end loop;
    else
      l_saida := l_saida || l_c;
    end if;
  end loop;
  return p_textstring(l_saida);
end p_uristring;

----------------------------------------------------------------------------------------
-- p_putstream_clob : escreve o conteúdo de uma página (CLOB) no documento em blocos,
--                    sem materializar a página inteira em VARCHAR2.
----------------------------------------------------------------------------------------
procedure p_putstream_clob(pdata in clob) is
  l_off   pls_integer := 1;
  l_size  pls_integer := 8000;    -- chars; <= 32767 bytes em UTF-8
  l_total number := dbms_lob.getlength(pdata);
  l_part  varchar2(32767);
begin
  p_out('stream');
  while l_off <= l_total loop
    l_part := dbms_lob.substr(pdata, l_size, l_off);
    if l_part is not null then
      p_out(l_part, false);
    end if;
    l_off := l_off + l_size;
  end loop;
  p_out('');
  p_out('endstream');
exception
  when others then
    error('p_putstream_clob : '||sqlerrm);
end p_putstream_clob;

-- p_putstream: escreve um stream de texto, entre os marcadores da sintaxe.
procedure p_putstream(pstr in varchar2) is 
begin
	p_out('stream');
	p_out(pstr);
	p_out('endstream');
exception 
  when others then
   error('p_putstream : '||sqlerrm);
end p_putstream;

-- p_putstream (BLOB): a mesma coisa para dado binário, copiado por
-- DBMS_LOB em pedaços -- por VARCHAR2 o byte acima de 0x7F não sobreviveria.
procedure p_putstream(pData in out NOCOPY blob) is 
	lv_content_length number := dbms_lob.getlength(pdata);
	offset integer := 1;
	buf_size integer;
	buf raw(2000);
begin
	p_out('stream');
	-- Lê o BLOB em pedaços RAW e escreve em hexadecimal.
	--
	-- O buffer era varchar2, que a sobrecarga de BLOB do dbms_lob.read enchia
	-- com RAW: a conversão implícita produzia hexadecimal por acidente, e 2000
	-- bytes viravam 4000 caracteres, mais do que o buffer comportava.
	--
	-- Hexadecimal, ainda assim, e a codificação certa aqui, e a razão está no
	-- buffer do documento. O documento e montado como CLOB e convertido no fim
	-- por dbms_lob.convertToBlob, então tudo o que se escreve nele faz um
	-- percurso de ida e volta pelo charset do banco. Medido em AL32UTF8: 256
	-- bytes escritos por utl_raw.cast_to_varchar2 voltam como 422 -- o percurso
	-- não é fiel para nada acima de 0x7F. Hexadecimal e ASCII e atravessa
	-- intacto.
	--
	-- Quem chama declara o /ASCIIHexDecode e dimensiona o /Length; este
	-- procedimento controla só o que fica entre stream e endstream.
	while offset <= lv_content_length loop
	  -- buf_size e IN OUT: o dbms_lob.read devolve nele o que leu de fato,
	  -- então precisa ser atribuído a cada passagem, não uma vez só.
	  buf_size := 2000;
	  dbms_lob.read(pData,buf_size,offset,buf);
	  p_out(rawtohex(buf), false);
	  offset := offset + buf_size;
	end loop;
	-- '>' encerra o dado do /ASCIIHexDecode; o p_out acrescenta a quebra de
	-- linha que o separa do endstream.
	p_out('>');
	p_out('endstream');
exception 
  when others then
   error('p_putstream : '||sqlerrm);
end p_putstream;

-- p_putxobjectdict: o /XObject do dicionário de recursos, com uma entrada
-- por imagem já emitida.
procedure p_putxobjectdict is
v txt;
begin
   v := images.first;
   while (v is not null) loop
	 p_out('/I' || images(v).i || ' ' || images(v).n || ' 0 R');
	 v := images.next(v);
   end loop;
exception
  when others then
  error('p_putxobjectdict : '||sqlerrm);
end p_putxobjectdict;

-- p_putresourcedict: o dicionário de recursos -- /ProcSet, /Font e /XObject.
procedure p_putresourcedict is
v varchar2(200);
l_o pls_integer;
begin
	p_out('/ProcSet [/PDF /Text /ImageB /ImageC /ImageI]');
	p_out('/Font <<');
	v := fonts.first;
	while (v is not null) 
	loop
	    p_out('/F' || fonts(v).i || ' ' || fonts(v).n  ||' 0 R');
	    v := fonts.next(v);
	end loop;
	p_out('>>');
	p_out('/XObject <<');
	p_putxobjectdict();
	p_out('>>');
	-- Opacidades do carimbo de status (HU-11). O dicionário de recursos da
	-- geração é um só para todas as páginas, então entra toda opacidade usada
	-- no documento; sem carimbo, nada muda no arquivo.
	if g_sts_gs.count > 0 then
		p_out('/ExtGState <<');
		l_o := g_sts_gs.first;
		while l_o is not null loop
			p_out(ovl_gs_entrada(l_o / 100));
			l_o := g_sts_gs.next(l_o);
		end loop;
		p_out('>>');
	end if;
exception 
  when others then
   error('p_putresourcedict : '||sqlerrm);
end p_putresourcedict;

-- p_putfonts: emite um objeto por fonte usada. Para a TrueType embutida sai
-- também o programa da fonte em hexadecimal, no /FontFile2, e o descritor.
procedure p_putfonts is 
nf number := n;
i pls_integer;
l_chave pls_integer;   -- charSet e indexado pelo BYTE; percorre-se com .next
k varchar2(200);
v varchar2(200);
myFont varchar2(2000);
mySet charSet;
myHeader boolean;
myType word;
myName word;
myFile word;
s varchar2(2000);
cw charSet;
theType word;
methode word;
begin
    null;
	i := diffs.first;
	while (i is not null) 
	loop
		-- codificações
		p_newobj();
		p_out('<</Type /Encoding /BaseEncoding /WinAnsiEncoding /Differences ['|| diffs(i) ||']>>');
		p_out('endobj');
	    i:= diffs.next(i);
	end loop;
		
	--------------------------------------------------------------------------
	-- Programa das fontes TrueType vindas do cache (AddTTFFont/LoadTTFFromFile)
	--
	-- Vai em HEXADECIMAL, com /ASCIIHexDecode declarado, pela mesma razão da
	-- imagem: o documento e montado num CLOB e convertido no fim por
	-- CONVERTTOBLOB, que recodifica qualquer byte acima de 0x7F. Byte cru não
	-- atravessa -- sairia um arquivo maior e diferente.
	--
	-- /Length e o tamanho do hexadecimal mais o '>' que o fecha; /Length1 e o
	-- tamanho do programa DESCOMPRIMIDO, que é o da fonte. Sem subset: a fonte
	-- inteira entra, e dobra de tamanho aqui dentro. Ver a HU-02.
	--------------------------------------------------------------------------
	g_ttf_obj.delete;
	k := fonts.first;
	while k is not null loop
	  if lower(fonts(k).type) = 'truetype'
	     and fonts(k).file is not null
	     and g_ttf_fonts.exists(fonts(k).file)
	     and not g_ttf_obj.exists(fonts(k).file) then
	    declare
	      l_prog blob := g_ttf_fonts(fonts(k).file).font_blob;
	      l_tam  number := dbms_lob.getlength(l_prog);
	      l_off  number := 1;
	    begin
	      p_newobj();
	      g_ttf_obj(fonts(k).file) := n;
	      p_out('<</Filter /ASCIIHexDecode /Length ' || (l_tam * 2 + 1)
	            || ' /Length1 ' || l_tam || '>>');
	      p_out('stream');
	      while l_off <= l_tam loop
	        p_out(rawtohex(dbms_lob.substr(l_prog, 2000, l_off)), false);
	        l_off := l_off + 2000;
	      end loop;
	      p_out('>');
	      p_out('endstream');
	      p_out('endobj');
	    end;
	  end if;
	  k := fonts.next(k);
	end loop;

	-- foreach($this->FontFiles as $file=>$info)
	v := FontFiles.first;
	while (v is not null) 
	loop
		-- embutir o arquivo da fonte
		p_newobj();
		FontFiles(v).n:= n;
		myFont := null;
		
		mySet := p_getFontMetrics(FontFiles(v).file);

		-- A checagem vem ANTES do laço, e por dois motivos que já custaram uma
		-- rodada: sobre tabela vazia .first e .last são NULOS, e um FOR
		-- numérico com limite nulo levanta ORA-06502 — antes desta mensagem,
		-- que existe justamente para explicar o caso. E charSet e indexado por
		-- VARCHAR2: percorrer com FOR numérico tentaria converter a chave.
		if mySet.count = 0 then
		  Error('Font file not found: ' || FontFiles(v).file);
		end if;

		l_chave := mySet.first;
		while l_chave is not null loop
		  myFont := myFont || mySet(l_chave);
		  l_chave := mySet.next(l_chave);
		end loop;
		
		if(FontFiles(v).length2 is not null) then
		    
			myHeader := false;
			if ( ascii(myFont) = 128) then
			  myHeader := true;
			end if;
			
			if(myHeader) then
				-- descarta o primeiro cabeçalho binário
				myFont := substr(myFont,6);
			end if; 
			
			if(myHeader and ascii(substr(myFont,(FontFiles(v).length1), 1)) = 128) then
				-- descarta o segundo cabeçalho binário
				myFont := substr(myFont, 1, FontFiles(v).length1) || substr(myFont, FontFiles(v).length1 + 6);
			end if; 
		end if; 
		p_out('<</Length ' || length(myFont));

		p_out('/Length1 ' || FontFiles(v).length1);
		if(FontFiles(v).length2 is not null) then
			p_out('/Length2 '|| FontFiles(v).length2 ||' /Length3 0');
		end if; 
		p_out('>>');
		p_putstream(myFont);
		p_out('endobj');
		
		v := FontFiles.next(v);
	end loop;

	k := fonts.first;
	while (k is not null) loop

	--foreach(fonts as $k=>myFont)
	--{ 
		-- objetos de fonte
		fonts(k).n := n+1;
		myType := fonts(k).type;
		myName := fonts(k).name;
		if(myType = 'core') then
			-- fonte padrão
			p_newobj();
			p_out('<</Type /Font');
			p_out('/BaseFont /' || myName);
			p_out('/Subtype /Type1');
			if(lower(myName) != 'symbol' and lower(myName) != 'zapfdingbats') then
				p_out('/Encoding /WinAnsiEncoding');
			end if;
			p_out('>>');
			p_out('endobj');
		elsif(lower(myType) = 'type1' or lower(myType) = 'truetype') then
			-- fonte Type1 ou TrueType acrescentada
			p_newobj();
			p_out('<</Type /Font');
			p_out('/BaseFont /' || myName);
			p_out('/Subtype /' || myType);
			p_out('/FirstChar 32 /LastChar 255');
			p_out('/Widths ' || (n+1) || ' 0 R');
			p_out('/FontDescriptor ' || (n+2) || ' 0 R');
			if(fonts(k).enc is not null) then 			
				if(fonts(k).diff is not null) then
					p_out('/Encoding ' || (nf + fonts(k).diff) || ' 0 R');
				else
					p_out('/Encoding /WinAnsiEncoding');
			    end if;
			end if;
			p_out('>>');
			p_out('endobj');
			-- larguras
			p_newobj();
			
			cw := fonts(k).cw;
			s := '[';
			for i in 32..255 loop
				s := s || cw(i) || ' ';
		    end loop;
			p_out(s || ']');
			p_out('endobj');
			-- descritor
			p_newobj();
			s := '<</Type /FontDescriptor /FontName /' || myName;
			
			-- O dsc só tem conteúdo no caminho legado, e mesmo lá e indexado
			-- por PLS_INTEGER -- o que esta abaixo escreve "/1 valor". A
			-- guarda existe porque .first e .last de tabela VAZIA são NULOS, e
			-- um FOR numérico com limite nulo levanta ORA-06502: a fonte vinda
			-- do cache de TTF não preenche o dsc, e sem isto estouraria aqui.
			if fonts(k).dsc.count > 0 then
			  for l in fonts(k).dsc.first..fonts(k).dsc.last loop
				s := s || ' /' || l || ' ' || fonts(k).dsc(l);
			  end loop;
			end if;
			
			myFile := fonts(k).file;
			if (myFile is not null and g_ttf_obj.exists(myFile)) then
			  -- Fonte do cache: as métricas saem do arquivo que foi lido, e o
			  -- programa e o objeto emitido acima. O .dsc não serve aqui --
			  -- e indexado por PLS_INTEGER, e o laço acima escreveria "/1".
			  s := s || ' /Flags ' || g_ttf_fonts(myFile).flags
			        || ' /FontBBox [' || tochar(g_ttf_fonts(myFile).bbox_xmin)
			        || ' ' || tochar(g_ttf_fonts(myFile).bbox_ymin)
			        || ' ' || tochar(g_ttf_fonts(myFile).bbox_xmax)
			        || ' ' || tochar(g_ttf_fonts(myFile).bbox_ymax) || ']'
			        || ' /ItalicAngle ' || tochar(g_ttf_fonts(myFile).italic_angle)
			        || ' /Ascent ' || tochar(g_ttf_fonts(myFile).ascent)
			        || ' /Descent ' || tochar(g_ttf_fonts(myFile).descent)
			        || ' /CapHeight ' || tochar(g_ttf_fonts(myFile).cap_height)
			        -- StemV não está no arquivo. A especificação o exige, e ele
			        -- só pesa na substituição de fonte, que não acontece com a
			        -- fonte embutida; 80 e o valor da referência em Python.
			        || ' /StemV 80'
			        || ' /FontFile2 ' || g_ttf_obj(myFile) || ' 0 R';
			elsif (myFile is not null) then
			    if (lower(myType) = 'type1') then
				  theType := '';
				 else 
				  theType := '2';
				 end if;
				 s := s || ' /FontFile' || theType || ' ' || FontFiles(myFile).n || ' 0 R';
			end if;
			p_out(s || '>>');
			p_out('endobj');
		else
			-- abre espaço para outros tipos
			methode := 'p_put' || lower(myType);
			
			if(not methode_exists(methode)) then
				Error('Unsupported font type: ' || myType);
-- 			  plsqlmethode := 'begin pl_fpdf.'|| methode ||'(''' || fonts(k) || '''); end';
			end if;
		end if;
		
		k := fonts.next(k);
	end loop;
exception 
  when others then
   error('p_putfonts : '||sqlerrm);
end p_putfonts;

-- p_putimages: emite um objeto de imagem por entrada do cache, com a paleta
-- e a máscara de transparência quando o PNG as tem.
procedure p_putimages is
  info recImage;
  v txt;
  trns txt;
  pal  raw(8192);
begin
  -- Não há filtro a declarar aqui: a imagem traz o seu próprio (info.f, o
  -- /DCTDecode do JPEG por exemplo) e a paleta sai crua. O ramo que punha
  -- '/FlateDecode' quando b_compress estava ligado não comprimia nada.
		v := images.first;
	while (v is not null)  loop
		p_newobj();
		images(v).n := n;
	    info := images(v);
		p_out('<</Type /XObject');
		p_out('/Subtype /Image');
		p_out('/Width ' || info.w);
		p_out('/Height ' || info.h);
		if(info.cs = 'Indexed') then
			p_out('/ColorSpace [/Indexed /DeviceRGB ' || to_char(utl_raw.length(info.pal) / 3 - 1) || ' ' || to_char(n+1) || ' 0 R]');
		else
			p_out('/ColorSpace /' || info.cs);
			if(info.cs = 'DeviceCMYK') then
				p_out('/Decode (1 0 1 0 1 0 1 0)');
			end if;
		end if;

		p_out('/BitsPerComponent ' || info.bpc);
		-- O stream sai em hexadecimal, então o /ASCIIHexDecode vem sempre, e
		-- primeiro: os filtros se aplicam na ordem em que aparecem.
		if(info.f is not null) then
			p_out('/Filter [/ASCIIHexDecode /' || info.f || ']');
		else
			p_out('/Filter /ASCIIHexDecode');
		end if;
		if(info.parms is not null) then
			-- Com /Filter em vetor, o /DecodeParms tem de ser vetor também: um por
			-- filtro, na mesma ordem. null para o /ASCIIHexDecode, que não tem
			-- parâmetro. Com um dicionário solto, o leitor aplica o /Predictor ao
			-- filtro errado e a imagem decodifica desalinhada -- abre sem erro e
			-- desenha as cores trocadas de lugar.
			if(info.f is not null) then
				p_out(replace(info.parms, '/DecodeParms ', '/DecodeParms [null ')
				      || ']');
			else
				p_out(info.parms);
			end if;
		end if;
		
		if(info.trns.first is not null ) then
			 trns := '';
			for i in info.trns.first..info.trns.count  loop
				 trns := trns || info.trns(i) || ' ' || info.trns(i) || ' ';
			end loop;
			p_out('/Mask (' || trns || ')');
		end if;

		-- /Length conta o hexadecimal escrito: dois dígitos por byte, mais o '>'
		-- que encerra o /ASCIIHexDecode.
		p_out('/Length ' || (dbms_lob.getlength(info.data) * 2 + 1) || '>>');
		p_putstream(info.data);
		images(v).data := null;
		p_out('endobj');

		-- paleta
		if(info.cs = 'Indexed') then
			p_newobj();
			 -- a paleta sai crua: o ramo com b_compress declarava /FlateDecode e
			 -- deixava o dado VAZIO, o que produz PDF quebrado assim que alguém
			 -- ligasse a compressão
			 pal := info.pal;
			-- A paleta viaja em RAW e só vira hexadecimal aqui, na saída, pelo
			-- mesmo motivo do stream da imagem: o documento e montado num CLOB.
			p_out('<</Filter /ASCIIHexDecode /Length '
			      || (utl_raw.length(pal) * 2 + 1) || '>>');
			p_out('stream');
			p_out(rawtohex(pal), false);
			p_out('>');
			p_out('endstream');
			p_out('endobj');
		end if;
		v := images.next(v);
	end loop;
exception
  when others then
    error('p_putimages : '||sqlerrm);
end p_putimages;

-- p_putresources: fontes, imagens e o dicionário que aponta para as duas.
procedure p_putresources is
begin
	p_putfonts();
	p_putimages();
	-- dicionário de recursos
	offsets(2):= getPDFDocLength();
	p_out('2 0 obj');
	p_out('<<');
	p_putresourcedict();
	p_out('>>');
	p_out('endobj');
exception
  when others then
    error('p_putresources : '||sqlerrm);
end p_putresources;

-- p_putinfo: o dicionário /Info com os metadados do documento.
procedure p_putinfo is
begin
	p_out('/Producer ' || p_textstring('PL_FPDF ' || co_version ));
	if(title is not null) then
		p_out('/Title ' || p_textstring(title));
	end if; 
	if(subject is not null) then
		p_out('/Subject ' || p_textstring(subject));
	end if; 
	if(author is not null) then
		p_out('/Author ' || p_textstring(author));
	end if; 
	if(keywords is not null) then
		p_out('/Keywords ' || p_textstring(keywords));
	end if; 
	if(creator is not null) then
		p_out('/Creator ' || p_textstring(creator));
	end if; 
	p_out('/CreationDate ' || p_textstring('D:' || to_char(sysdate, 'YYYYMMDDHH24MISS')));
exception
  when others then
    error('p_putinfo : '||sqlerrm);
end p_putinfo;

-- p_putcatalog: o /Catalog, raiz do documento, com o modo de exibição.
procedure p_putcatalog is
begin
	p_out('/Type /Catalog');
	p_out('/Pages 1 0 R');
	if(ZoomMode='fullpage') then
		p_out('/OpenAction [3 0 R /Fit]');
	elsif(ZoomMode='fullwidth') then
		p_out('/OpenAction [3 0 R /FitH null]');
	elsif(ZoomMode='real') then
		p_out('/OpenAction [3 0 R /XYZ null null 1]');
	elsif(not nao_e_numero(ZoomMode)) then
		p_out('/OpenAction [3 0 R /XYZ null null ' || (ZoomMode/100) || ']');
    end if; 
	if(LayoutMode='single') then
		p_out('/PageLayout /SinglePage');
	elsif(LayoutMode='continuous') then
		p_out('/PageLayout /OneColumn');
	elsif(LayoutMode='two') then
		p_out('/PageLayout /TwoColumnLeft');
    end if; 
exception
  when others then
    error('p_putcatalog : '||sqlerrm);
end p_putcatalog;

-- p_putheader: a primeira linha do arquivo, que declara a versão.
procedure p_putheader is
begin
	p_out('%PDF-' || PDFVersion);
end p_putheader;

-- p_puttrailer: o trailer, com /Size, /Root, /Info e o /ID do documento.
procedure p_puttrailer is
  l_id_hex VARCHAR2(100);
begin
  p_out('/Size ' || (n+1));
  p_out('/Root ' || n || ' 0 R');
  p_out('/Info ' || (n-1) || ' 0 R');

  -- referência de cifragem, quando ligada
  IF g_encrypt_obj_num IS NOT NULL THEN
    p_out('/Encrypt ' || g_encrypt_obj_num || ' 0 R');
  END IF;

  -- o /ID do arquivo: obrigatório com cifragem, opcional sem ela
  IF g_file_id IS NOT NULL THEN
    l_id_hex := RAWTOHEX(g_file_id);
    p_out('/ID [<' || l_id_hex || '><' || l_id_hex || '>]');
  END IF;
end p_puttrailer;

----------------------------------------------------------------------------------------
-- declarações antecipadas das rotinas de cifragem, definidas mais abaixo
----------------------------------------------------------------------------------------
FUNCTION generate_file_id RETURN RAW;
FUNCTION compute_owner_key(p_owner_pwd VARCHAR2, p_user_pwd VARCHAR2, p_key_length PLS_INTEGER) RETURN RAW;
FUNCTION compute_owner_value(p_owner_pwd VARCHAR2, p_user_pwd VARCHAR2, p_key_length PLS_INTEGER) RETURN RAW;
FUNCTION compute_encryption_key(p_user_pwd VARCHAR2, p_o_value RAW, p_permissions PLS_INTEGER, p_file_id RAW, p_key_length PLS_INTEGER) RETURN RAW;
FUNCTION compute_user_value(p_encryption_key RAW, p_file_id RAW, p_key_length PLS_INTEGER) RETURN RAW;

----------------------------------------------------------------------------------------
-- p_putencrypt: emite o dicionário /Encrypt
----------------------------------------------------------------------------------------
procedure p_putencrypt is
  l_v_value PLS_INTEGER;
  l_r_value PLS_INTEGER;
  l_key_length PLS_INTEGER;
begin
  IF g_encrypt_method IS NULL THEN
    RETURN;
  END IF;

  -- decide /V, /R e o tamanho da chave
  CASE g_encrypt_method
    WHEN 'RC4-40' THEN
      l_v_value := 1; l_r_value := 2; l_key_length := 40;
    WHEN 'RC4-128' THEN
      l_v_value := 2; l_r_value := 3; l_key_length := 128;
    WHEN 'AES-128' THEN
      l_v_value := 4; l_r_value := 4; l_key_length := 128;
    WHEN 'AES-256' THEN
      l_v_value := 5; l_r_value := 5; l_key_length := 256;
    ELSE
      l_v_value := 2; l_r_value := 3; l_key_length := 128;
  END CASE;

  -- gera o /ID se ainda não houver
  IF g_file_id IS NULL THEN
    g_file_id := generate_file_id();
  END IF;

  -- calcula os valores da cifragem
  g_o_value := compute_owner_value(g_owner_password, g_user_password, l_key_length);
  g_encryption_key := compute_encryption_key(g_user_password, g_o_value, g_sec_permissions, g_file_id, l_key_length);
  g_u_value := compute_user_value(g_encryption_key, g_file_id, l_key_length);

  -- emite o dicionário
  p_newobj();
  g_encrypt_obj_num := n;

  p_out('<<');
  p_out('/Filter /Standard');
  p_out('/V ' || l_v_value);
  p_out('/R ' || l_r_value);
  p_out('/Length ' || l_key_length);
  p_out('/P ' || g_sec_permissions);
  p_out('/O <' || RAWTOHEX(g_o_value) || '>');
  p_out('/U <' || RAWTOHEX(g_u_value) || '>');
  p_out('>>');
  p_out('endobj');

  log_message(2, 'Encryption dictionary written: V=' || l_v_value || ', R=' || l_r_value);
end p_putencrypt;

-- p_endpage: fecha a página corrente, devolvendo o estado a 1.
procedure p_endpage is
begin
	-- fim do conteúdo da página
	state:=1;
end p_endpage;

-- p_putpages: emite um objeto por página -- o conteúdo, as áreas clicáveis
-- e o no /Pages que as reúne --, comprimindo o fluxo quando a compressão
-- esta ligada.
procedure p_putpages is
   nb number := page;
   filter varchar2(200);
   -- compressão do fluxo de conteúdo
   l_bin blob;
   l_z   blob;
   l_tam pls_integer;
   l_off pls_integer;
   l_in  pls_integer;
   l_out pls_integer;
   l_lang pls_integer;
   l_warn pls_integer;
   annots bigtext;
   rect txt;
   kids txt;
   v_0 varchar2(255);
   v_1 varchar2(255);
   v_2 varchar2(255);
   v_3 varchar2(255);
   v_4 varchar2(255);
   v_0n number;
   v_1n number;
   v_2n number;
   v_3n number;
begin
   -- Garante que todo conteúdo acumulado já está nos CLOBs das páginas
   p_flush_page_buf;

   -- troca o marcador pelo total de páginas
	 if AliasNbPages is not null then
		   for i in 1..nb loop
		      if pages.exists(i) and dbms_lob.getlength(pages(i)) > 0 then
		         declare
		           l_new    clob;
		           l_off    pls_integer := 1;
		           l_size   pls_integer := 8000;   -- chars; <= 32767 bytes em UTF-8
		           l_carry  varchar2(32767);   -- cauda retida: o alias pode cruzar blocos
		           l_keep   pls_integer := nvl(length(AliasNbPages), 0) - 1;
		           l_part   varchar2(32767);
		           l_total  number := dbms_lob.getlength(pages(i));
		           l_emit   varchar2(32767);
		         begin
		           dbms_lob.createtemporary(l_new, true, dbms_lob.session);
		           while l_off <= l_total loop
		             l_part := l_carry || dbms_lob.substr(pages(i), l_size, l_off);
		             l_part := replace(l_part, AliasNbPages, nb);
		             l_off  := l_off + l_size;
		             if l_off <= l_total and l_keep > 0 and length(l_part) > l_keep then
		               -- retém o final que pode conter um alias partido
		               l_carry := substr(l_part, length(l_part) - l_keep + 1);
		               l_emit  := substr(l_part, 1, length(l_part) - l_keep);
		             else
		               l_carry := null;
		               l_emit  := l_part;
		             end if;
		             if l_emit is not null then
		               dbms_lob.writeappend(l_new, length(l_emit), l_emit);
		             end if;
		           end loop;
		           if l_carry is not null then
		             dbms_lob.writeappend(l_new, length(l_carry), l_carry);
		           end if;
		           dbms_lob.freetemporary(pages(i));
		           pages(i) := l_new;
		         end;
		      end if;
		   end loop;
	 end if; 
	 
	 if DefOrientation = 'P' then
		  wPt:=fwPt;
		  hPt:=fhPt;
	 else
		  wPt:=fhPt;
		  hPt:=fwPt;
   end if; 
	 
	 -- o filtro do conteúdo e decidido pagina a página, mais abaixo: depende
	 -- de a compressão ter compensado naquele fluxo
	 filter := ''; 
	 
   for i in 1..nb loop
		  -- página
		  p_newobj();
		  p_out('<</Type /Page');
		  p_out('/Parent 1 0 R');
		  if(OrientationChanges.exists(i)) then
			   p_out('/MediaBox [0 0 '||tochar(hPt)||' '||tochar(wPt)||']');
	    end if; 
		  p_out('/Resources 2 0 R');
		
      -- A entrada precisa EXISTIR e ter destino. O Link estende a coleção até a
      -- página corrente, e as páginas anteriores ficam com entrada vazia: sem o
      -- teste de quatre, elas emitiam um /Annots com o dicionário aberto e um
      -- /Rect vazio, só por existirem. Um Link na página 3 estragava as duas
      -- primeiras.
      if(PageLinks.exists(i) and PageLinks(i).quatre is not null) then
			   -- áreas clicáveis, uma lista por página
			   annots := '/Annots [';
			            v_0 := PageLinks(i).zero;
         v_0n := tonumber(v_0);
         v_1 := PageLinks(i).un;
         v_1n := tonumber(v_1);
         v_2 := PageLinks(i).deux;
         v_2n := tonumber(v_2);
         v_3 := PageLinks(i).trois;
         v_3n := tonumber(v_3);
         v_4 := PageLinks(i).quatre; 
			   rect := tochar(v_0) || ' ' || tochar(v_1) || ' ' || tochar(v_0n + v_2n) 
            || ' ' || tochar(v_1n - v_3n);
			   annots := annots || '<</Type /Annot /Subtype /Link /Rect [' || rect || 
            '] /Border [0 0 0] ';
         if nao_e_numero(PageLinks(i).quatre) then
					  annots := annots ||'/A <</S /URI /URI '||p_uristring(PageLinks(i).quatre) 
               || '>>>>';
             -- Não há ramo /Dest aqui, e e de propósito. O porte original
             -- deixou um comentado; emiti-lo como estava produzia um /Annot
             -- com o dicionário ABERTO -- arquivo malformado, que alguns
             -- leitores abrem e outros recusam. Desde setembro/2026 Link e
             -- AddLink levantam -20601 antes de chegar aqui, então todo
             -- PageLinks que sobrevive até este ponto e URL. O código morto
             -- saiu: o histórico está no Git, e ele só fazia parecer que
             -- link interno estava meio implementado.
         end if;
			   p_out(annots || ']');
      end if; 

		  p_out('/Contents ' || to_char(n+1) || ' 0 R>>');
		  p_out('endobj');
		  -- conteúdo da página
      --
      -- Com SetCompression(TRUE) o fluxo sai deflatado e em HEXADECIMAL, com
      -- os dois filtros: /ASCIIHexDecode desfaz o hexadecimal e /FlateDecode
      -- descomprime, nessa ordem. O hexadecimal não e enfeite — o documento e
      -- montado num CLOB e só vira BLOB no fim, com conversão de charset, e
      -- byte binário não sobrevive a isso (em AL32UTF8 todo valor de 128 a 255
      -- vira DOIS bytes). E a mesma armadilha do CHR(n) já paga nesta base.
      --
      -- O hexadecimal dobra o tamanho do comprimido, então a compressão só e
      -- usada quando AINDA ASSIM fica menor que o conteúdo cru. Texto de
      -- página comprime para uns 5%, e 10% continua sendo dez vezes menor.
	    p_newobj();
      l_tam := 0;
      if b_compress and dbms_lob.getlength(pages(i)) > 0 then
        dbms_lob.createtemporary(l_bin, true);
        dbms_lob.createtemporary(l_z, true);
        l_in := 1; l_out := 1; l_lang := 0; l_warn := 0;
        dbms_lob.convertToBlob(l_bin, pages(i), dbms_lob.getlength(pages(i)),
                               l_in, l_out, dbms_lob.default_csid,
                               l_lang, l_warn);
        PL_FPDF_UTIL.deflate(l_bin, l_z);
        l_tam := dbms_lob.getlength(l_z) * 2 + 1;      -- hexadecimal mais o '>'
        if l_tam >= dbms_lob.getlength(pages(i)) then
          l_tam := 0;                                  -- não compensou
        end if;
      end if;

      if l_tam > 0 then
        p_out('<</Filter [/ASCIIHexDecode /FlateDecode] /Length '
              || l_tam || '>>');
        p_out('stream');
        l_off := 1;
        while l_off <= dbms_lob.getlength(l_z) loop
          p_out(rawtohex(dbms_lob.substr(l_z, 2000, l_off)), false);
          l_off := l_off + 2000;
        end loop;
        p_out('>');
        p_out('endstream');
      else
	      p_out('<<' || filter || '/Length ' || dbms_lob.getlength(pages(i))
              || '>>');
	      p_putstream_clob(pages(i));
      end if;
      if l_bin is not null then
        dbms_lob.freetemporary(l_bin);
        l_bin := null;
      end if;
      if l_z is not null then
        dbms_lob.freetemporary(l_z);
        l_z := null;
      end if;
	    p_out('endobj');
   end loop;

	 -- raiz das páginas
	 offsets(1):=getPDFDocLength();
	 p_out('1 0 obj');
	 p_out('<</Type /Pages');
	 kids := '/Kids [';
     
      	      for i in 0..nb-1 loop
	    kids := kids || to_char(3+2*i) || ' 0 R ';
	 end loop;

	 p_out( kids || ']');
	 p_out('/Count '|| nb);
	 p_out('/MediaBox [0 0 '||tochar(wPt)||' '||tochar(hPt)||']');
	 p_out('>>');
	 p_out('endobj');
exception
   when others then
      error('p_putpages : '||sqlerrm);
end p_putpages;

-- p_enddoc: fecha o documento: recursos, catálogo, xref e trailer, nessa
-- ordem, que e a que a especificação exige.
procedure p_enddoc is
o number;
begin

	p_putheader();

	p_putpages();

	p_putresources();

	-- dicionário /Info
	p_newobj();
	p_out('<<');
	p_putinfo();
	p_out('>>');
	p_out('endobj');

	-- catálogo
	p_newobj();
	p_out('<<');
	p_putcatalog();
	p_out('>>');
	p_out('endobj');

	-- dicionário de cifragem, quando ligada
	IF g_encrypt_method IS NOT NULL THEN
	  p_putencrypt();
	END IF;

    -- tabela xref
	o := getPDFDocLength();
	p_out('xref');
	p_out('0 ' || (n+1));
	p_out('0000000000 65535 f ');

	for i in 1..n
	loop
	  p_out(substr('0000000000', 1, 10 - length(offsets(i)) ) ||offsets(i) || ' 00000 n ');
	end loop;
	-- trailer
	p_out('trailer');
	p_out('<<');
	p_puttrailer();
	p_out('>>');
	p_out('startxref');
	p_out(o);
	p_out('%%EOF');
	state := 3;

exception
  when others then
    error('p_enddoc : '||sqlerrm);
end p_enddoc;

-- p_beginpage: abre uma página, fixando orientação, medidas e a margem que
-- dispara a quebra automática.
procedure p_beginpage(orientation in varchar2) is
Myorientation word := orientation;
begin
	p_flush_page_buf;            -- fecha o acumulador da página anterior
	page := page + 1;
	p_ensure_page_clob(page);    -- CLOB temporário da nova página
	dbms_lob.trim(pages(page), 0);
	state:=2;
	x:=lMargin;
	y:=tMargin;
	FontFamily:='';
	-- orientação da página
	if(Myorientation is null) then
		Myorientation:=DefOrientation;
	else
	    Myorientation := substr(Myorientation, 1, 1);
		Myorientation:=upper(Myorientation);
		if(Myorientation!=DefOrientation) then
			OrientationChanges(page):=true;
		end if; 
	end if; 
	if(Myorientation!=CurOrientation) then
		-- troca a orientação
		if(orientation='P') then
			wPt:=fwPt;
			hPt:=fhPt;
			w:=fw;
			h:=fh;
		else
			wPt:=fhPt;
			hPt:=fwPt;
			w:=fh;
			h:=fw;
		end if; 
		pageBreakTrigger:=h-bMargin;
		CurOrientation:=Myorientation;
	end if; 
exception
  when others then
    error('p_beginpage : '||sqlerrm);
end p_beginpage;

-- p_dounderline: o retângulo que desenha o sublinhado, na espessura e na
-- profundidade que a fonte corrente declara.
function p_dounderline(px in number, py in number, ptxt in varchar2) return varchar2 is
up word := CurrentFont.up;
ut word := CurrentFont.ut;
w number := 0;
begin
	w:=GetStringWidth(ptxt) + ws * regexp_count(ptxt, ' ');
	return tochar(px*k,2)||' '||tochar((h-(py-up/1000*fontsize))*k,2)||' '||tochar(w*k,2)||' '||tochar(-ut/1000*fontsizePt,2)||' re f';
exception
  when others then
    error('p_dounderline : '||sqlerrm);
end p_dounderline;

--------------------------------------------------------------------------------
-- Lê o cabeçalho de uma imagem direto do BLOB, sem ORDSYS
--------------------------------------------------------------------------------
function p_parseImage(pFile in varchar2,
                      p_blob in blob default null) return recImage is
  myImg recImageBlob;  -- era ordsys.ordImage; hoje e recImageBlob, sem dependência externa
  myImgInfo recImage;
  myblob blob;
  chunk_content blob;
  -- A assinatura vem do RAW já declarado no package. Montá-la com CHR não
  -- produz os bytes: produz os caracteres daqueles pontos de código, e em
  -- AL32UTF8 a comparação nunca casa -- o PNG era recusado com "Not a PNG
  -- file", que manda procurar defeito no arquivo em vez de no parser.
  signature_len integer := 8;
  chunklength_len integer := 4;
  chunktype_len integer := 4;
  chunkdata_len integer;
  widthheight_len integer := 8;
  hdrflag_len integer := 1;
  crc_len integer := 4;
  chunk_num integer := 0;
  f number default 1;
  f_chunk number default 1;
  bufRaw raw(32000);
  ct word;
  colors pls_integer;
  myType word;
  -- freadb: lê pLength bytes do BLOB a partir de pHandle, em RAW, e avança o
  -- cursor. E a base do fread e do fread_blob.
  function freadb(pBlob in out nocopy blob, pHandle in out number, pLength in out number) return raw is
    l_data_raw  raw(8192);
  begin
    dbms_lob.read(pBlob, pLength, pHandle, l_data_raw);
    pHandle := pHandle + pLength;
    return l_data_raw;
  end freadb;

  -- fread: lê pLength bytes a partir de pHandle e devolve como VARCHAR2,
  -- avançando o cursor. Para dado binário use fread_blob: VARCHAR2 passa por
  -- conversão de charset e corrompe byte acima de 0x7F.
  function fread(pBlob in out nocopy blob, pHandle in out number, pLength in out number) return varchar2 is
  begin
    return utl_raw.cast_to_varchar2(freadb(pBlob, pHandle, pLength));
  end fread;

  -- fread_blob: o mesmo que fread, mas o destino e um BLOB e a cópia e feita por
  -- DBMS_LOB.COPY -- sem conversão nenhuma, que e o que dado binário exige.
  procedure fread_blob(pBlob in out nocopy blob, pHandle in out number,
                       pLength in out number, pDestBlob in out nocopy blob ) is
  begin
    dbms_lob.trim( pDestBlob, 0);
    dbms_lob.copy( pDestBlob, pBlob, pLength, 1, pHandle );
    pHandle := pHandle + pLength;
  end fread_blob;

begin
  dbms_lob.createtemporary(chunk_content, true );
  dbms_lob.open(chunk_content,dbms_lob.LOB_READWRITE);
  -- o imgBlob e global de propósito: o BLOB temporário precisa sobreviver a
  -- montagem inteira do documento, e um local morreria ao sair daqui
  dbms_lob.createtemporary(imgBlob, true );
  myImgInfo.data := imgBlob;
  dbms_lob.open(myImgInfo.data,dbms_lob.LOB_READWRITE);

  -- busca e interpreta a imagem direto em BLOB
  if p_blob is null then
    myImg := getImageFromUrl(pFile);
  else
    -- Recebe o PNG pronto: sem HTTP, e portanto sem ACL de rede. O
    -- parse_png_header lê largura, altura é tipo de cor em RAW, que e o único
    -- dado que o getImageFromUrl fornecia além do próprio BLOB.
    myImg.image_blob := p_blob;
    if not parse_png_header(p_blob, myImg) then
      raise_application_error(-20301, 'Invalid PNG header in image: ' || pFile);
    end if;
  end if;
  myblob := myImg.image_blob;  -- Use BLOB field directly
  myImgInfo.i := 1;
    -- lê o BLOB

    -- confere a assinatura
    if(utl_raw.compare(freadb(myblob, f, signature_len), c_PNG_SIGNATURE) != 0) then
        Error('Not a PNG file: ' || pFile);
    end if;

  -- usa a largura e a altura lidas do cabeçalho do arquivo
  myImgInfo.w := myImg.width;
  myImgInfo.h := myImg.height;

    -- varre os blocos atrás da paleta, da transparência e dos dados
    loop
    
        chunkdata_len := utl_raw.cast_to_binary_integer(freadb(myblob, f, chunklength_len));
        myType := fread(myblob, f, chunktype_len);
    -- lê o conteúdo do bloco num BLOB próprio
    if( chunkdata_len > 0 ) then
      fread_blob(myblob,f,chunkdata_len,chunk_content);
      f_chunk := 1;
    end if;
    chunk_num := chunk_num + 1;
    -- descarta o CRC
    bufRaw := freadb(myblob, f, crc_len);
    if( chunk_num = 1 and myType != 'IHDR' ) then
      Error('Incorrect PNG file: ' || pFile);
    elsif(myType = 'IHDR') then
      -- largura e altura já foram lidas; avança 4 bytes duas vezes
      bufRaw := freadb(chunk_content, f_chunk, widthheight_len);

      myImgInfo.bpc := to_number(rawtohex(freadb(chunk_content, f_chunk, hdrflag_len)), 'XX');    
      if( myImgInfo.bpc > 8) then
        Error('16-bit depth not supported: ' || pFile);    
      end if;  
      
      ct := to_number(rawtohex(freadb(chunk_content, f_chunk, hdrflag_len)), 'XX');    
      if( ct = 0 ) then
        myImgInfo.cs := 'DeviceGray';
      elsif( ct = 2 ) then
        myImgInfo.cs := 'DeviceRGB';
      elsif( ct = 3 ) then
        myImgInfo.cs := 'Indexed';
      else
        Error('Alpha channel not supported: ' || pFile);
        end if;
      if( to_number(rawtohex(freadb(chunk_content, f_chunk, hdrflag_len)), 'XX') != 0 ) then
        Error('Unknown compression method: ' || pFile);
      end if;
      if( to_number(rawtohex(freadb(chunk_content, f_chunk, hdrflag_len)), 'XX') != 0 ) then
        Error('Unknown filter method: ' || pFile);
      end if;
      if( to_number(rawtohex(freadb(chunk_content, f_chunk, hdrflag_len)), 'XX') != 0 ) then
        Error('Interlacing not supported: ' || pFile);
      end if;
      if (ct = 2 ) then
        colors := 3;
      else
        colors := 1;
      end if;
      
      myImgInfo.parms := '/DecodeParms <</Predictor 15 /Colors ' || to_char(colors) || ' /BitsPerComponent ' || myImgInfo.bpc || ' /Columns ' || myImgInfo.w || '>>';
          
        elsif(myType = 'PLTE') then
            -- lê a paleta
            myImgInfo.pal := freadb(chunk_content, f_chunk, chunkdata_len);
        elsif(myType = 'tRNS') then
            -- lê a informação de transparência
            bufRaw := freadb(chunk_content, f_chunk, chunkdata_len);
            if(ct = 0) then
                myImgInfo.trns(1) := to_number(rawtohex(utl_raw.substr(bufRaw,1,1)),'XX');
            elsif( ct = 2) then
               myImgInfo.trns(1) := to_number(rawtohex(utl_raw.substr(bufRaw,1,1)),'XX');
               myImgInfo.trns(2) := to_number(rawtohex(utl_raw.substr(bufRaw,3,1)),'XX');
               myImgInfo.trns(3) := to_number(rawtohex(utl_raw.substr(bufRaw,5,1)),'XX');
            else
                -- procura o índice transparente byte a byte, em RAW: o INSTR
                -- sobre VARCHAR2 dependia de CHR(0) e do charset
                for k in 1..utl_raw.length(bufRaw) loop
                  if utl_raw.substr(bufRaw,k,1) = hextoraw('00') then
                    myImgInfo.trns(1) := k;
                    exit;
                  end if;
                end loop;
            end if;
        elsif(myType = 'IDAT') then
            -- o bloco de dados e lido depois do laço; aqui só se marca onde ele começa
            dbms_lob.append(myImgInfo.data,chunk_content);
        elsif(myType = 'IEND') then
            exit;
        end if;
    end loop;
    
    if( myImgInfo.cs = 'Indexed' and myImgInfo.pal is null) then
        Error('Missing palette in '|| pFile);
    end if;
  myImgInfo.f := 'FlateDecode';
  dbms_lob.close(chunk_content);
  dbms_lob.close(myImgInfo.data);
  dbms_lob.freetemporary(chunk_content);
  return myImgInfo;
exception
  when others then
    Error('p_parseImage : '||SQLERRM);
    return myImgInfo;
end p_parseImage;

/*******************************************************************************
*                                                                              *
*                            Rotinas públicas                                  *
*                                                                              *
********************************************************************************/

----------------------------------------------------------------------------------------
-- rotinas acrescentadas a classe principal do FPDF
----------------------------------------------------------------------------------------
-- SetDash: liga o tracejado da linha
----------------------------------------------------------------------------------------
procedure SetDash(pblack in number default 0, pwhite in number default 0) is
  s txt;
begin
    if(pblack != 0 or pwhite != 0) then
        s := '['||tochar(pblack*k, 3)||' '||tochar( pwhite*k, 3)||'] 0 d';
    else
        s := '[] 0 d';
	end if;
    p_out(s);
end SetDash;
  
procedure Error(pmsg in varchar2) is
  v_clob_content varchar2(32767);
begin
    if gb_mode_debug then
	  print('<pre>');
	  -- despeja o CLOB para diagnóstico, até 32 KB
	  -- flush protegido: aqui já estamos tratando um erro, não pode máscara-lo
	  begin
	    p_flush_doc_buf;
	  exception
	    when others then null;
	  end;
	  if pdfDoc is not null and dbms_lob.getlength(pdfDoc) > 0 then
	    v_clob_content := dbms_lob.substr(pdfDoc, 32767, 1);
	    -- '&' seguido de letra e variável de substituição no SQL*Plus: um
	    -- script com a entidade HTML literal PARA e pede um valor, e o
	    -- fonte inteiro vira entrada interativa. Partindo a string, o
	    -- texto que sai e o mesmo. Vale para comentário também: o
	    -- SQL*Plus varre o arquivo antes de o PL/SQL ver.
	    print(replace(replace(v_clob_content,'>','&' || 'gt;'),
	                  '<','&' || 'lt;'));
	  end if;
	  print('</pre>');
	end if;
	-- Erro fatal.
	--
	-- Há 60+ handlers 'when others then error(...)' no package. Sem o backtrace,
	-- o erro chegava ao chamador como texto solto, sem a linha de origem; e sem
	-- keeperrorstack a pilha original era descartada. Com os dois, o erro real
	-- (ex.: ORA-06502 numa fonte específica) continua rastreavel.
	declare
	  l_backtrace varchar2(4000);
	  l_msg       varchar2(2000);
	begin
	  begin
	    l_backtrace := dbms_utility.format_error_backtrace;
	  exception
	    when others then l_backtrace := null;   -- diagnóstico nunca mascara o erro
	  end;

	  l_msg := 'PL_FPDF: ' || pmsg;
	  if l_backtrace is not null then
	    l_msg := l_msg || chr(10) || '== origem ==' || chr(10) || l_backtrace;
	  end if;

	  -- 2048 e o limite da mensagem; keeperrorstack preserva a pilha original
	  raise_application_error(-20100, substr(l_msg, 1, 1900), true);
	end;
end Error;

function GetCurrentFontSize return number is
begin
	-- devolve o corpo em pontos
	return fontsizePt;
end GetCurrentFontSize;

function GetCurrentFontStyle return varchar2 is
begin
	-- devolve o estilo
	return fontStyle;
end GetCurrentFontStyle;

function GetCurrentFontFamily return varchar2 is
begin
	-- devolve o estilo
	return FontFamily;
end GetCurrentFontFamily;

procedure Ln(h number default null) is
begin
	-- quebra de linha; por padrão desce a altura da última célula
	x :=lMargin;
	if(nao_e_numero(h)) then
		y:= y + lasth;
	else
		y:= y + h;
    end if; 
end Ln;

function GetX return number is
begin
	-- a abscissa corrente
	return x;
end GetX;

procedure SetX(px in number) is
begin
	-- define a abscissa
	if(px>=0) then 
		x:=px;
	else
		x:=w+px;
	end if; 
end SetX;

function GetY return number is
begin
	-- a ordenada corrente
	return y;
end GetY;

procedure SetY(py in number) is 
begin
	-- define a ordenada e devolve o x a margem
	x:=lMargin;
	if(py>=0) then
		y:=py;
	else
		y:=h+py;
	end if; 
end SetY;

procedure SetXY(x in number,y in number) is 
begin
	-- define as duas coordenadas
	SetY(y);
	SetX(x);
end SetXY;

procedure SetHeaderProc(headerprocname in varchar2, paramTable tv4000a default noParam) is
begin
   -- Válida agora (erro aparece na configuração, não no meio do relatório) e
   -- monta o bloco uma única vez, em vez de remontá-lo a cada página.
   MyHeader_Proc := p_assert_callback_name(headerprocname);
   MyHeader_ProcParam := paramTable;
   if MyHeader_Proc is not null then
     MyHeader_Stmt := buildPlsqlStatment(MyHeader_Proc, MyHeader_ProcParam);
   else
     MyHeader_Stmt := null;
   end if;
end;

procedure SetFooterProc(footerprocname in varchar2, paramTable tv4000a default noParam) is
begin
   MyFooter_Proc := p_assert_callback_name(footerprocname);
   MyFooter_ProcParam := paramTable;
   if MyFooter_Proc is not null then
     MyFooter_Stmt := buildPlsqlStatment(MyFooter_Proc, MyFooter_ProcParam);
   else
     MyFooter_Stmt := null;
   end if;
end;

procedure SetMargins(left in number, top in number, right in number default -1) is 
myright margin := right;
begin
	-- define as margens esquerda, superior e direita
	lMargin:=left;
	tMargin:=top;
	if(myright=-1) then
		myright:=left;
	end if; 
	rMargin:=myright;
end SetMargins;

procedure SetLeftMargin(pMargin in number) is
begin
	-- define a margem esquerda
	lMargin:=pMargin;
	if(page > 0 and  x < pMargin) then
		x:= pMargin;
	end if; 
end SetLeftMargin;

procedure SetTopMargin(pMargin in number) is
begin
	-- define a margem superior
	tMargin := pMargin;
end SetTopMargin;

procedure SetRightMargin(pMargin in number) is 
begin
	-- define a margem direita
	rMargin := pMargin;
end SetRightMargin;

procedure SetAutoPageBreak(pauto in boolean, pMargin in number default 0) is  
begin
	-- liga a quebra automática e fixa a margem que a dispara
	AutoPageBreak := pauto;
	bMargin := pMargin;
	pageBreakTrigger:=h-pMargin;
end SetAutoPageBreak;

procedure SetDisplayMode(zoom in varchar2, layout in varchar2 default 'continuous') is
begin
	-- modo de exibição sugerido ao leitor
	if(zoom in ('fullpage', 'fullwidth', 'real', 'default') or not nao_e_numero(zoom)) then
		ZoomMode:= zoom;
	else
		Error('Incorrect zoom display mode: ' || zoom);
	end if; 
	if(layout in ('single', 'continuous', 'two', 'default')) then
		LayoutMode := layout;
	else
		Error('Incorrect layout display mode: ' || layout);
	end if; 
end SetDisplayMode;

procedure SetCompression(p_compress in boolean default false) is
begin
	-- Até agosto/2026 isto era um no-op: perguntava por uma função de zlib que
	-- o Oracle não tem e desligava a compressão sempre. Agora o deflate esta
	-- escrito no próprio package (PL_FPDF_UTIL.deflate), então a opção vale.
	b_compress := nvl(p_compress, false);
end SetCompression;

procedure SetTitle(ptitle in varchar2) is
begin
	-- título do documento
	title:=ptitle;
end SetTitle;

procedure SetSubject(psubject in varchar2) is
begin
	-- assunto do documento
	subject:= psubject;
end SetSubject;

procedure SetAuthor(pauthor in varchar2) is
begin
	-- autor do documento
	author:=pauthor;
end SetAuthor;

procedure SetKeywords(pkeywords in varchar2) is
begin
	-- palavras-chave do documento
	keywords:=pkeywords;
end SetKeywords;

procedure SetCreator(pcreator in varchar2) is
begin
	-- criador do documento
	creator:=pcreator;
end SetCreator;

procedure SetAliasNbPages(palias in varchar2 default '{nb}') is
begin
	-- marcador a ser trocado pelo total de páginas
	AliasNbPages:=palias;
end SetAliasNbPages;

----------------------------------------------------------------------------------------
-- p_assert_callback_name: confere que o nome da rotina de cabeçalho ou de
-- rodapé e um identificador SQL valido antes de entrar no bloco dinâmico.
-- E o único ponto onde um nome vindo de fora e concatenado em código.
----------------------------------------------------------------------------------------
-- p_assert_callback_name : valida o nome de uma rotina de callback.
--
-- O nome vai concatenado num bloco PL/SQL executado dinamicamente. Cada parte
-- ('esquema', 'pacote', 'procedure') e validada como identificador SQL simples,
-- o que barra espaços, aspas, ';' e qualquer tentativa de injeção. A validação
-- acontece em SetHeaderProc/SetFooterProc, ou seja, o erro aparece na configuração
-- e não no meio da geração de um relatório.
----------------------------------------------------------------------------------------
function p_assert_callback_name(p_name in varchar2) return varchar2 is
  l_rest  varchar2(4000) := trim(p_name);
  l_pos   pls_integer;
  l_part  varchar2(4000);
  l_out   varchar2(4000);
begin
  if l_rest is null then
    return null;
  end if;
  loop
    l_pos := instr(l_rest, '.');
    if l_pos = 0 then
      l_part := l_rest;
      l_rest := null;
    else
      l_part := substr(l_rest, 1, l_pos - 1);
      l_rest := substr(l_rest, l_pos + 1);
    end if;
    -- levanta ORA-44003 se não for um identificador SQL valido
    l_out := l_out || case when l_out is null then '' else '.' end
                   || sys.dbms_assert.simple_sql_name(l_part);
    exit when l_rest is null;
  end loop;
  return l_out;
exception
  when others then
    error('Nome de callback invalido: ' || p_name);
    return null;
end p_assert_callback_name;

-- buildPlsqlStatment: monta o bloco anônimo que chama a rotina de cabeçalho
-- ou de rodapé registrada pelo chamador, com os parâmetros ligados por bind.
-- O nome passa antes pelo p_assert_callback_name.
function buildPlsqlStatment(callbackProc in varchar2,
                            tParam in tv4000a default noParam) return varchar2 is
    plsqStmt bigtext;
    paramName word;
begin
    if (tParam.first is not null) then
        -- lê os valores dos parâmetros para montar o bloco PL/SQL
        plsqStmt := 'Begin '||callbackProc||'(';
        paramName := tParam.first;
        while (paramName is not null) loop
            if (paramName != tParam.first) then
                plsqStmt := plsqStmt || ', ';
            end if;
            -- nome do parâmetro validado como identificador; valor escapado
            plsqStmt := plsqStmt || sys.dbms_assert.simple_sql_name(paramName) ||'=>'''||
                                    replace(tParam(paramName), '''', '''''')||'''';
            paramName := tParam.next(paramName);
        end loop;
        plsqStmt := plsqStmt||'); end;';
    else
        plsqStmt := 'Begin '||callbackProc||'; end;';
    end if;
    return plsqStmt;
end buildPlsqlStatment;

procedure Header is
    plsqStmt bigtext;
begin
	-- MyHeader_Proc esta entre as globais
	if (MyHeader_Stmt is not null) then
        -- bloco já montado e validado em SetHeaderProc
        plsqStmt := MyHeader_Stmt;
        execute immediate plsqStmt;
	end if; 
exception
    when others then
        error('Header : '||sqlerrm||' statment : '||plsqStmt);
end Header;

procedure Footer is
    plsqStmt bigtext;
begin
	-- MyFooter_Proc esta entre as globais
	if (MyFooter_Stmt is not null) then
        -- bloco já montado e validado em SetFooterProc
        plsqStmt := MyFooter_Stmt;
	   execute immediate plsqStmt;
	end if; 
exception
    when others then
        error('Footer : '||sqlerrm||' statment : '||plsqStmt);
end Footer;

function PageNo return number is 
begin
	-- o número da página corrente
	return page;
end PageNo;

procedure SetDrawColor(r in number, g in number default -1, b in number default -1) is
begin
	--------------------------------------------------------------------------------
	-- confere cada componente RGB na faixa 0..255
	if r < c_MIN_COLOR_VALUE or r > c_MAX_COLOR_VALUE then
		raise_application_error(-20501, 'Invalid red value: ' || r || '. Must be ' || c_MIN_COLOR_VALUE || '-' || c_MAX_COLOR_VALUE);
	end if;

	if g <> -1 and (g < c_MIN_COLOR_VALUE or g > c_MAX_COLOR_VALUE) then
		raise_application_error(-20501, 'Invalid green value: ' || g || '. Must be ' || c_MIN_COLOR_VALUE || '-' || c_MAX_COLOR_VALUE);
	end if;

	if b <> -1 and (b < c_MIN_COLOR_VALUE or b > c_MAX_COLOR_VALUE) then
		raise_application_error(-20501, 'Invalid blue value: ' || b || '. Must be ' || c_MIN_COLOR_VALUE || '-' || c_MAX_COLOR_VALUE);
	end if;

	-- cor de todo traçado seguinte
	if((r=0 and g=0 and b=0) or g=-1)  then
		DrawColor:=tochar(r/255,3)||' G';
	else
		DrawColor:=tochar(r/255,3) || ' ' || tochar(g/255,3) || ' ' || tochar(b/255,3) || ' RG';
	end if;
	if(page>0) then
		p_out(DrawColor);
	end if;
end SetDrawColor;

procedure SetFillColor (r in number, g in number default -1, b in number default -1) is
begin
	--------------------------------------------------------------------------------
	-- confere cada componente RGB na faixa 0..255
	if r < c_MIN_COLOR_VALUE or r > c_MAX_COLOR_VALUE then
		raise_application_error(-20501, 'Invalid red value: ' || r || '. Must be ' || c_MIN_COLOR_VALUE || '-' || c_MAX_COLOR_VALUE);
	end if;

	if g <> -1 and (g < c_MIN_COLOR_VALUE or g > c_MAX_COLOR_VALUE) then
		raise_application_error(-20501, 'Invalid green value: ' || g || '. Must be ' || c_MIN_COLOR_VALUE || '-' || c_MAX_COLOR_VALUE);
	end if;

	if b <> -1 and (b < c_MIN_COLOR_VALUE or b > c_MAX_COLOR_VALUE) then
		raise_application_error(-20501, 'Invalid blue value: ' || b || '. Must be ' || c_MIN_COLOR_VALUE || '-' || c_MAX_COLOR_VALUE);
	end if;

	-- cor de todo preenchimento seguinte
	if((r=0 and g=0 and b=0) or g=-1) then
		FillColor:=tochar(r/255,3) || ' g';
	else
		FillColor:=tochar(r/255,3) ||' '|| tochar(g/255,3) ||' '|| tochar(b/255,3) || ' rg';
	end if;
	if (FillColor!=TextColor) then
	  ColorFlag:=true;
	else
	  ColorFlag:=false;
	end if;
	if(page>0) then
		p_out(FillColor);
	end if;
end SetFillColor;

procedure SetTextColor (r in number, g in number default -1, b in number default -1) is
begin
	--------------------------------------------------------------------------------
	-- confere cada componente RGB na faixa 0..255
	if r < c_MIN_COLOR_VALUE or r > c_MAX_COLOR_VALUE then
		raise_application_error(-20501, 'Invalid red value: ' || r || '. Must be ' || c_MIN_COLOR_VALUE || '-' || c_MAX_COLOR_VALUE);
	end if;

	if g <> -1 and (g < c_MIN_COLOR_VALUE or g > c_MAX_COLOR_VALUE) then
		raise_application_error(-20501, 'Invalid green value: ' || g || '. Must be ' || c_MIN_COLOR_VALUE || '-' || c_MAX_COLOR_VALUE);
	end if;

	if b <> -1 and (b < c_MIN_COLOR_VALUE or b > c_MAX_COLOR_VALUE) then
		raise_application_error(-20501, 'Invalid blue value: ' || b || '. Must be ' || c_MIN_COLOR_VALUE || '-' || c_MAX_COLOR_VALUE);
	end if;

	-- cor do texto
	if((r=0 and g=0 and b=0) or g=-1) then
		TextColor:=tochar(r/255,3) || ' g';
	else
		TextColor:=tochar(r/255,3) ||' '|| tochar(g/255,3) ||' '|| tochar(b/255,3) || ' rg';
	end if;
	if (FillColor!=TextColor) then
	  ColorFlag:=true;
	else
	  ColorFlag:=false;
	end if;
end SetTextColor;

procedure SetLineWidth(width in number) is
begin
	--------------------------------------------------------------------------------
	-- a espessura tem de ser positiva
	if width <= 0 then
		raise_application_error(-20502, 'Invalid line width: ' || width || '. Must be positive');
	end if;

	-- espessura do traço
	LineWidth:=width;
	if(page>0) then
		p_out(tochar(width*k,2) ||' w');
	end if;
end SetLineWidth;

procedure Line(x1 in number, y1 in number, x2 in number, y2 in number) is 
begin
	-- Draw a line
	p_out( tochar(x1*k,2) || 
		   ' ' || tochar((h-y1)*k,2) || 
		   ' m ' || tochar(x2*k,2) || 
		   ' ' || tochar((h-y2)*k,2) || ' l S');
end Line;

procedure Rect(px in number, py in number, pw in number, ph in number, pstyle in varchar2 default '') is
op word;
begin
	-- Draw a rectangle
	if(pstyle='F') then
		op:='f';
	elsif(pstyle='FD' or pstyle='DF') then
		op:='B';
	else
		op:='S';
	end if; 
	p_out(tochar(px*k,2) || ' ' || tochar((h-py)*k,2) || ' ' || tochar(pw*k,2) || ' ' || tochar(-ph*k,2) || ' re ' || op);
end Rect;

----------------------------------------------------------------------------------------
-- O porientation era ACEITO E IGNORADO: qualquer valor desenhava a mesma forma,
-- com a ponta para a direita. A spec já prometia as quatro direções, então quem
-- passasse 'up' recebia um triângulo apontando para a direita, sem erro nenhum.
-- Aceita a palavra inteira ou a inicial, em qualquer caixa.
procedure Triangle(px in number, py in number, psize in number,
                   porientation in varchar2 default 'left', pstyle varchar2 default '') is
point_1 point;
point_2 point;
point_3 point;
points tab_points;
myOri varchar2(10) := lower(nvl(porientation, 'left'));
begin
    if(myOri in ('r', 'right')) then
        point_1.x := px;              point_1.y := py;
        point_2.x := px + psize;      point_2.y := py + psize;
        point_3.x := px;              point_3.y := py + 2 * psize;
    elsif(myOri in ('l', 'left')) then
        point_1.x := px + psize;      point_1.y := py;
        point_2.x := px;              point_2.y := py + psize;
        point_3.x := px + psize;      point_3.y := py + 2 * psize;
    elsif(myOri in ('d', 'down')) then
        point_1.x := px;              point_1.y := py;
        point_2.x := px + 2 * psize;  point_2.y := py;
        point_3.x := px + psize;      point_3.y := py + psize;
    elsif(myOri in ('u', 'up')) then
        point_1.x := px;              point_1.y := py + psize;
        point_2.x := px + 2 * psize;  point_2.y := py + psize;
        point_3.x := px + psize;      point_3.y := py;
    else
        raise_application_error(-20821,
          'Triangle: orientacao ' || porientation || ' invalida. Use '
          || '''up'', ''down'', ''left'' ou ''right'' (ou U, D, L, R)');
    end if;

    points(0) := point_1;
    points(1) := point_2;
    points(2) := point_3;

    Poly(points, true, pstyle);
end;

procedure Poly(points in tab_points, pclose in boolean, pstyle in varchar2 default '') is
op word;
pdf_cmd varchar2(1000);
begin
	if(pstyle='F') then
		op:='f';
	elsif(pstyle='FD' or pstyle='DF') then
		op:='B';
	else
		op:='S';
	end if;
    
    pdf_cmd := tochar(points(0).x *k, 2) || ' ' || tochar((h - points(0).y) *k, 2) || ' m' || CHR(10);
    
    for i in 1..points.last loop
        pdf_cmd := pdf_cmd || tochar(points(i).x*k, 2) || ' ' || tochar((h - points(i).y) * k, 2) || ' l' || CHR(10);
    end loop;
    
    if(pclose) then
        pdf_cmd := pdf_cmd || ' h' || CHR(10);
    end if;
    
    pdf_cmd := pdf_cmd || ' ' || op || CHR(10);
    
        p_out(pdf_cmd);
end;

procedure SetLineDashPattern(pdash in varchar2 default '[] 0') is
begin
    p_out(pdash || ' d');
end;

function AddLink return number is
begin
  -- Nunca funcionou, e falhava sem dizer o que era. A "links" e nested table e
  -- ninguém a inicializa; a própria declaração desta função chamava
  -- links.count e levantava ORA-06531 -- "reference to uninitialized
  -- collection" --, que não diz ao chamador o que fazer. O Reset tem a guarda
  -- "if links is not null" que faltava aqui.
  --
  -- Inicializar a coleção devolveria um identificador que não leva a lugar
  -- nenhum: o Link recusa destino que não seja URL, porque o /Dest nunca chegou
  -- a ser escrito. Então a recusa e aqui, com o mesmo código e a mesma
  -- mensagem do Link, em vez de um erro do Oracle.
  raise_application_error(-20601,
    'AddLink: link interno NAO esta implementado. O /Dest nunca e escrito no ' ||
    'arquivo, e o Link recusa o identificador que esta funcao devolveria. ' ||
    'Use Link(x, y, w, h, ''https://...'') ou o parametro plink das rotinas ' ||
    'de texto com uma URL.');
  return null;
end AddLink;

procedure SetLink(plink in number, py in number default 0, ppage in number default -1) is
begin
  -- Mesmo caso do AddLink: a "links" nunca e inicializada, então a atribuição
  -- abaixo levantava ORA-06531. E guardar o destino não adiantaria nada --
  -- ninguém o lê, porque o /Dest não e emitido. Recusa com o erro próprio.
  raise_application_error(-20601,
    'SetLink: link interno NAO esta implementado. O destino nao chega ao ' ||
    'arquivo: o /Dest nunca e escrito e o Link recusa o identificador. ' ||
    'Use uma URL.');
end SetLink;

procedure Link(px in number, py in number, pw in number, ph in number, plink in varchar2) is
begin
  -- Só URL. O destino INTERNO nunca chegou a ser escrito: o ramo que emitiria
  -- o /Dest saiu comentado no porte original -- esta logo abaixo, no
  -- p_putpages, com um "????" por título -- e sem ele o dicionário do /Annot
  -- ficava ABERTO: arquivo malformado, não apenas link que não navega.
  -- Recusar aqui, na chamada, vale mais que entregar o arquivo quebrado.
  -- O NVL e a armadilha já paga desta base: função BOOLEAN pode devolver NULL,
  -- e IF NOT f() não dispara.
  if not nvl(nao_e_numero(plink), false) then
    raise_application_error(-20601,
      'Link: destino invalido (' ||
      nvl(plink, 'NULL') ||
      '). So URL e suportada. O link interno de AddLink/SetLink NAO esta ' ||
      'implementado: o /Dest nunca e escrito e o PDF sairia malformado. ' ||
      'Use Link(x, y, w, h, ''https://...'').');
  end if;

	-- Marca uma área clicável na página
  -- A coleção precisa existir e alcançar a página corrente.
  --
  -- Media pelo .last, e .last de coleção VAZIA e NULL. Depois de um Reset ela
  -- fica exatamente assim: o delete zera a contagem e NÃO anula a coleção,
  -- então o .count não levanta, o init não acontece, o "page - NULL" da NULL,
  -- o IF não dispara (comparação com NULL não e TRUE) e o PageLinks(page)
  -- estoura com ORA-06533. Na prática: o primeiro Link do SEGUNDO documento da
  -- sessão falhava, e o erro não fala de link nenhum.
  --
  -- O .count não tem esse buraco: coleção vazia conta zero.
  if PageLinks is null then
     PageLinks := linksArray();
  end if;
  if PageLinks.count < page then
     PageLinks.extend(page - PageLinks.count);
  end if;
  -- atribui os valores
	PageLinks(page).zero:=px*k;
	PageLinks(page).un:=hPt-py*k;
	PageLinks(page).deux:=pw*k;
	PageLinks(page).trois:=ph*k;
	PageLinks(page).quatre:=plink;
end Link;

procedure Text(px in number, py in number, ptxt in varchar2) is
s varchar2(2000);
begin
	-- Output a string
	s:='BT '|| tochar(px*k,2) ||' '|| tochar((h-py)*k,2) ||' Td ('||p_texto_pdf(ptxt)||') Tj ET';
	if(underline and ptxt is not null) then
		s := s || ' ' || p_dounderline(px,py,ptxt);
	end if; 
	if(ColorFlag) then
		s := 'q '|| TextColor ||' ' || s || ' Q';
	end if; 
	p_out(s);
end Text;

function AcceptPageBreak return boolean is
begin
	-- Liga ou desliga a quebra de página automática
	return AutoPageBreak;
end AcceptPageBreak;

procedure OpenPDF is
begin
	-- abre o documento
	state:=1;
end OpenPDF;

procedure ClosePDF is
begin

	-- encerra o documento
	if(state=3) then
		return;
	end if; 
    
	if(page=0) then
		AddPage();
	end if; 
    
	-- rodapé da página
	InFooter:=true;
	Footer();
	InFooter:=false;
    
	-- fecha a página
	p_endpage();
    
	-- fecha o documento
	p_enddoc();
    
end ClosePDF;

----------------------------------------------------------------------------------------
-- o AddPage legado, renomeado para não criar sobrecarga ambígua
-- Chamada pelo AddPage(), que é a rotina pública
--------------------------------------------------------------------------------
procedure p_addpage_internal(orientation in varchar2 default '') is
myFamily txt;
myStyle txt;
mySize number := fontsizePt;
lw phrase := LineWidth;
dc phrase := DrawColor;
fc phrase := FillColor;
tc phrase := TextColor;
cf flag := ColorFlag;

begin
	-- Start a new page
	if(state=0) then
		OpenPDF();
	end if;
	myFamily:= FontFamily;
	if (underline) then
	   myStyle := FontStyle || 'U';
	end if;
	if(page>0) then
		-- rodapé da página
		InFooter:=true;
		Footer();
		InFooter:=false;
		-- fecha a página
		p_endpage();
	end if;
	-- abre página nova
	p_beginpage(orientation);
	-- ponta de linha quadrada
	p_out('2 J');
	-- espessura do traço
	LineWidth:=lw;
	p_out(tochar(lw*k)||' w');
	-- define a fonte
	if(myFamily is not null) then
		SetFont(myFamily,myStyle,mySize);
	end if;
	-- define as cores
	DrawColor:=dc;
	if(dc!='0 G') then
		p_out(dc);
	end if;
	FillColor:=fc;
	if(fc!='0 g') then
		p_out(fc);
	end if;
	TextColor:= tc;
	ColorFlag:= cf;
	-- cabeçalho da página
	header();
	-- devolve a espessura anterior
	if(LineWidth!=lw) then
		LineWidth:=lw;
		p_out(tochar(lw*k)||' w');
	end if;
	-- devolve a fonte anterior

	if myFamily is null then
		SetFont(myFamily,myStyle,mySize);
	end if;
	-- devolve as cores anteriores
	if(DrawColor!=dc) then
		DrawColor:=dc;
		p_out(dc);
	end if;
	if(FillColor!=fc) then
		FillColor:=fc;
		p_out(fc);
	end if;
	TextColor:=tc;
	ColorFlag:=cf;
end p_addpage_internal;

-- update_line_spacing: reajusta a entrelinha mínima do MultiCell quando o
-- corpo da fonte muda.
procedure update_line_spacing is
begin
	Linespacing := (fontsizePt / k);	-- minimum line spacing in multicell
end;

procedure Init(
  p_orientation varchar2 default 'P',
  p_unit varchar2 default 'mm',
  p_format varchar2 default 'A4',
  p_encoding varchar2 default 'UTF-8'
) is
  l_orientation varchar2(1);
  l_unit varchar2(10);
  l_format varchar2(20);
begin
  -- o número vem do co_version. Estava escrito a mão, e dizia 'v2.0' num
  -- package 3.4.0 -- o log mentia a versão para quem o estava lendo
  -- justamente para saber qual versão respondeu.
  log_message(3, 'Initializing PL_FPDF v' || co_version || '...');

  -- ========================================================================
  -- 1. confere os argumentos
  -- ========================================================================

  -- confere a orientação; NULL assume a padrão
  l_orientation := upper(substr(nvl(p_orientation, 'P'), 1, 1));
  if l_orientation not in ('P', 'L') then
    raise_application_error(
      -20001,
      'Invalid orientation: ' || p_orientation || '. Must be P or L.'
    );
  end if;

  -- confere a unidade ANTES de atribuir, para não estourar o destino; NULL
  -- assume a padrão
  if lower(nvl(p_unit, 'mm')) not in ('mm', 'cm', 'in', 'pt') then
    raise_application_error(
      -20002,
      'Invalid unit: ' || p_unit || '. Must be mm, cm, in, or pt.'
    );
  end if;
  l_unit := lower(nvl(p_unit, 'mm'));

  -- confere a codificação; NULL assume a padrão
  if upper(nvl(p_encoding, 'UTF-8')) not in ('UTF-8', 'UTF8', 'AL32UTF8', 'ISO-8859-1', 'WINDOWS-1252') then
    raise_application_error(
      -20003,
      'Unsupported encoding: ' || p_encoding
    );
  end if;

  -- ========================================================================
  -- 2. se já estava inicializado, limpa antes
  -- ========================================================================

  if g_initialized then
    log_message(3, 'Re-initializing - resetting existing state...');
    Reset();
  end if;

  -- ========================================================================
  -- 3. orientação e formato padrão
  -- ========================================================================

  g_default_orientation := l_orientation;
  g_default_format := get_page_format(upper(nvl(p_format, 'A4')));
  log_message(4, 'Defaults: orientation=' || g_default_orientation ||
    ', format=' || upper(nvl(p_format, 'A4')) || ' (' ||
    g_default_format.width || 'x' || g_default_format.height || 'mm)');

  -- ========================================================================
  -- 4. fixa a codificação
  -- ========================================================================

  g_encoding := upper(nvl(p_encoding, 'UTF-8'));
  log_message(4, 'Encoding set to: ' || g_encoding);

  -- ========================================================================
  -- 5. tenta acertar a sessão para UTF-8
  -- ========================================================================

  -- A sessão do chamador não é mais alterada: tochar/tonumber convertem com NLS
  -- explicito (co_nls_num), o que torna a saída independente da configuração.
  log_message(4, 'Numeric conversion uses explicit NLS (session untouched)');

  -- ========================================================================
  -- 6. chama o construtor legado fpdf()
  --    (mantém o código antigo funcionando)
  -- ========================================================================

  l_format := upper(p_format);
  fpdf(l_orientation, l_unit, l_format);

  -- ========================================================================
  -- 7. MARK AS INITIALIZED
  -- ========================================================================

  g_initialized := true;

  log_message(3,
    'PL_FPDF initialized successfully: ' ||
    'orientation=' || l_orientation ||
    ', unit=' || l_unit ||
    ', format=' || l_format ||
    ', encoding=' || g_encoding
  );

exception
  when others then
    g_initialized := false;
    log_message(1, 'Initialization failed: ' || sqlerrm);
    raise;
end Init;

procedure Reset is
begin
  log_message(3, 'Resetting PL_FPDF engine...');
  -- GetStampInfo: o carimbo do documento anterior não vale para o próximo
  g_cb_info := NULL;
  -- carimbo de status: as opacidades do documento anterior e os pedidos
  -- pendentes sobre o PDF carregado
  g_sts_gs.DELETE;
  g_sts.DELETE;

  -- esvazia as tabelas e libera os CLOBs
  begin
    -- libera o CLOB do documento
    if dbms_lob.istemporary(pdfDoc) = 1 then
      dbms_lob.freetemporary(pdfDoc);
    end if;

    p_free_pages;   -- libera CLOBs temporários e descarta a coleção
    fonts.delete;
    FontFiles.delete;
    images.delete;
    -- orientacaoChanges guarda quais páginas tem orientação diferente do
    -- padrão, e ganha MediaBox próprio por causa dele. Ficava de fora daqui, e
    -- por ser tabela indexada por NÚMERO da página o índice 1 do documento
    -- anterior virava o índice 1 do seguinte: quem gerasse um documento com a
    -- página 1 em paisagem deixava TODO documento posterior da mesma sessão
    -- com a página 1 em paisagem -- MediaBox trocado, conteúdo desenhado fora
    -- do papel, arquivo que abre em branco.
    --
    -- O sintoma não acusa a causa: a página 1 sai errada e as demais certas,
    -- porque só o índice reaproveitado colide.
    OrientationChanges.delete;
    if PageLinks is not null then
      PageLinks.delete;
    end if;
    if links is not null then
      links.delete;
    end if;
    -- Numeração de objeto e por DOCUMENTO: mantida entre um e outro, o
    -- descritor da fonte apontaria para um /FontFile2 que não existe mais.
    -- E o mesmo defeito que o OrientationChanges pagou em setembro.
    g_ttf_obj.delete;
  exception
    when others then
      log_message(2, 'Warning during cleanup: ' || sqlerrm);
  end;

  -- devolve as variáveis de estado ao início
  g_initialized := false;
  state := 0;
  page := 0;
  n := 2;

  -- Callbacks de header/rodape: sem isso um callback configurado sobrevivia ao
  -- Reset (e ao Init, que chama Reset), e um nome inválido deixava a sessão
  -- inutilizável — todo AddPage seguinte falhava ao executar o bloco dinâmico.
  MyHeader_Proc := NULL;
  MyHeader_Stmt := NULL;
  MyHeader_ProcParam.delete;
  MyFooter_Proc := NULL;
  MyFooter_Stmt := NULL;
  MyFooter_ProcParam.delete;

  -- devolve as variáveis de cifragem ao início
  g_encrypt_method := NULL;
  g_user_password := NULL;
  g_owner_password := NULL;
  g_sec_permissions := -1;
  g_encrypt_obj_num := NULL;
  g_file_id := NULL;
  g_o_value := NULL;
  g_u_value := NULL;
  g_encryption_key := NULL;

  -- Metadados do documento.
  --
  -- Ficavam de fora, e o package tem estado de SESSÃO: o /Keywords de um
  -- documento reaparecia em TODOS os seguintes, até a sessão morrer. Não e
  -- só inchaço — e metadado de um PDF vazando para outro, que num sistema
  -- que gera documento de clientes diferentes na mesma sessão e pior que
  -- desperdício.
  --
  -- Apareceu com um SetKeywords de 32.000 caracteres num teste: dali em
  -- diante todo PDF da rodada nasceu com 32 KB a mais, e a cifragem passou a
  -- recusar todos eles, porque o literal do /Info estourava o teto do escape.
  -- O sintoma não apontava para ca em momento nenhum.
  title    := NULL;
  subject  := NULL;
  author   := NULL;
  keywords := NULL;
  creator  := NULL;

  log_message(3, 'PL_FPDF reset complete');

exception
  when others then
    log_message(1, 'Error during reset: ' || sqlerrm);
    raise;
end Reset;

function IsInitialized return boolean is
begin
  return g_initialized;
end IsInitialized;

--------------------------------------------------------------------------------
-- init_page_formats() e get_page_format() subiram no arquivo (para logo
-- depois de log_message) porque o Init() as chama: chamada a subprograma
-- definido mais abaixo da PLS-00313.

function GetCurrentPage return pls_integer is
begin
  return g_current_page;
end GetCurrentPage;

procedure SetPage(p_page_number pls_integer) is
begin
  -- confere que já foi inicializado
  if not g_initialized then
    raise_application_error(-20005,
      'PL_FPDF not initialized. Call Init() first.');
  end if;

  -- confere que a página existe
  if not g_pages.exists(p_page_number) then
    raise_application_error(-20106,
      'Page ' || p_page_number || ' does not exist. Total pages: ' || g_current_page);
  end if;

  -- fecha a página corrente, se for outra
  if g_current_page > 0 and g_current_page != p_page_number then
    -- o p_endpage() e chamado pelo caminho legado, quando preciso
    null;
  end if;

  -- passa para a página pedida
  g_current_page := p_page_number;
  page := p_page_number;  -- Update legacy variable for compatibility

  -- acerta as medidas globais para as desta página
  w := g_pages(p_page_number).format.width;
  h := g_pages(p_page_number).format.height;

  log_message(4, 'Switched to page ' || p_page_number ||
    ' (' || w || 'x' || h || 'mm)');

exception
  when others then
    log_message(1, 'Error in SetPage: ' || sqlerrm);
    raise;
end SetPage;

/*******************************************************************************
* AddPage: abre uma página nova com orientação, formato e giro.
* E a versão declarada na spec; por dentro ela chama o AddPage legado, para
* que o código escrito para as versões antigas siga funcionando.
*******************************************************************************/
procedure AddPage(
  p_orientation varchar2 default null,
  p_format varchar2 default null,
  p_rotation pls_integer default 0
) is
  l_orientation varchar2(1);
  l_format recPageFormat;
begin
  -- confere que já foi inicializado
  if not g_initialized then
    raise_application_error(-20005,
      'PL_FPDF not initialized. Call Init() first.');
  end if;

  -- decide a orientação
  if p_orientation is null then
    l_orientation := g_default_orientation;  -- Use default from Init
  else
    l_orientation := upper(substr(p_orientation, 1, 1));
    if l_orientation not in ('P', 'L') then
      raise_application_error(-20107,
        'Invalid orientation: ' || p_orientation || '. Use P (Portrait) or L (Landscape)');
    end if;
  end if;

  -- o formato da página
  if p_format is not null then
    -- Check for custom format (e.g., "100,200" or "100x200")
    -- Try to parse as custom format if it contains separators
    if instr(p_format, ',') > 0 or instr(p_format, 'x') > 0 or instr(p_format, 'X') > 0 then
      -- tenta ler o formato livre: "largura,altura" ou "larguraxaltura"
      declare
        l_separator varchar2(1);
        l_pos pls_integer;
        l_width varchar2(20);
        l_height varchar2(20);
        l_is_custom boolean := false;
      begin
        -- acha o separador
        if instr(p_format, ',') > 0 then
          l_separator := ',';
          l_pos := instr(p_format, ',');
        elsif instr(p_format, 'x') > 0 then
          l_separator := 'x';
          l_pos := instr(p_format, 'x');
        else
          l_separator := 'X';
          l_pos := instr(p_format, 'X');
        end if;

        -- separa largura e altura
        l_width := trim(substr(p_format, 1, l_pos - 1));
        l_height := trim(substr(p_format, l_pos + 1));

        -- tenta converter para número
        begin
          l_format.width := to_number(l_width);
          l_format.height := to_number(l_height);

          -- confere as medidas
          if l_format.width <= 0 or l_format.height <= 0 then
            raise_application_error(-20101,
              'Invalid custom format dimensions: ' || p_format || '. Width and height must be positive.');
          end if;

          l_is_custom := true;
          log_message(4, 'Custom page format: ' || l_format.width || 'x' || l_format.height || 'mm');

        exception
          when value_error then
            -- Not a valid custom format, try as named format
            l_is_custom := false;
        end;

        -- If not parsed as custom, try named format lookup
        if not l_is_custom then
          l_format := get_page_format(p_format);
        end if;
      end;
    else
      -- Named format (A4, Letter, etc.)
      l_format := get_page_format(p_format);
    end if;
  else
    l_format := g_default_format;  -- Use default from Init
  end if;

  -- confere o giro
  if p_rotation not in (0, 90, 180, 270) then
    raise_application_error(-20104,
      'Invalid rotation: ' || p_rotation || '. Must be 0, 90, 180, or 270 degrees.');
  end if;

  -- chama o AddPage legado, que e quem monta a página
  -- isto incrementa a variável 'page' do caminho legado
  p_addpage_internal(l_orientation);

  -- sincroniza o contador de páginas com o do caminho legado
  g_current_page := page;

  -- guarda os dados da página DEPOIS de criá-la
  g_pages(g_current_page).number_val := g_current_page;
  g_pages(g_current_page).orientation := l_orientation;
  g_pages(g_current_page).format := l_format;
  g_pages(g_current_page).rotation := p_rotation;

  dbms_lob.createtemporary(g_pages(g_current_page).content_clob, true, dbms_lob.session);

  log_message(4, 'AddPage (modern): page ' || g_current_page ||
    ', orientation=' || l_orientation || ', format=' || p_format ||
    ', rotation=' || p_rotation);

exception
  when others then
    log_message(1, 'Error in AddPage (modern): ' || sqlerrm);
    raise;
end AddPage;

--------------------------------------------------------------------------------
-- Leitura das tabelas da fonte TrueType
--
-- Validado no MuPDF em três pontos, e o terceiro e o que pega erro AQUI: o
-- texto sai, a fonte está embutida, e a largura que o leitor MEDE bate com a
-- que o /Widths declara.
-- Ler o hmtx com o numberOfHMetrics errado, ou esquecer de reescalar de
-- unitsPerEm para as 1000 unidades por em que o PDF quer, desenha o texto com
-- o espaçamento de outra fonte -- num arquivo que abre perfeitamente.
--
-- Tudo big-endian. As posições destes auxiliares são as da especificação, que
-- começam em ZERO; o DBMS_LOB.SUBSTR começa em um, e o +1 fica aqui dentro.
--------------------------------------------------------------------------------
function ttf_u16(p_b in blob, p_pos in number) return pls_integer is
begin
  return to_number(rawtohex(dbms_lob.substr(p_b, 2, p_pos + 1)), 'XXXX');
end ttf_u16;

-- ttf_s16: inteiro de 16 bits COM sinal, big-endian, de dentro da fonte.
function ttf_s16(p_b in blob, p_pos in number) return pls_integer is
  l_v pls_integer := ttf_u16(p_b, p_pos);
begin
  -- complemento de dois: métrica de fonte e negativa com frequência (o
  -- descendente, o yMin da caixa), e ler como sem sinal daria 65336 no lugar
  -- de -200.
  return case when l_v > 32767 then l_v - 65536 else l_v end;
end ttf_s16;

-- ttf_u32: inteiro de 32 bits SEM sinal, big-endian, de dentro da fonte.
function ttf_u32(p_b in blob, p_pos in number) return number is
begin
  -- NUMBER, e não PLS_INTEGER: 32 bits SEM sinal passa de 2147483647, e o
  -- ORA-01426 chega em execução, sem nome de variável. E a armadilha que o
  -- /P das permissões e o Adler-32 do deflate já pagaram nesta base.
  return to_number(rawtohex(dbms_lob.substr(p_b, 4, p_pos + 1)), 'XXXXXXXX');
end ttf_u32;

--------------------------------------------------------------------------------
-- ttf_tabela : onde começa a tabela de quatro letras, e quanto mede.
--
-- A comparação e em RAW de propósito. Converter o tag para VARCHAR2 passaria
-- pelo charset do banco, que é a confusão entre byte e caractere já paga aqui
-- três vezes; o tag e ASCII, então cast_to_raw do lado do literal e exato.
--------------------------------------------------------------------------------
procedure ttf_tabela(p_b   in  blob,
                     p_tag in  varchar2,
                     o_off out number,
                     o_len out number) is
  l_qtd pls_integer;
  l_p   number;
begin
  o_off := null;
  o_len := null;
  l_qtd := ttf_u16(p_b, 4);                      -- numTables
  for i in 0 .. l_qtd - 1 loop
    l_p := 12 + i * 16;                          -- o diretório começa em 12
    if dbms_lob.substr(p_b, 4, l_p + 1) = utl_raw.cast_to_raw(p_tag) then
      o_off := ttf_u32(p_b, l_p + 8);
      o_len := ttf_u32(p_b, l_p + 12);
      return;
    end if;
  end loop;
end ttf_tabela;

--------------------------------------------------------------------------------
-- ttf_cmap_sub : o início da sub-tabela de mapeamento, em posição absoluta.
--
-- Preferência: (3,1) Windows Unicode BMP, depois (3,0) Windows Symbol, depois
-- (0,x) Unicode. Devolve NULL quando não há nenhuma que sirva -- o chamador
-- recusa a fonte, em vez de mapear tudo para o glifo zero e desenhar uma linha
-- de caixinhas.
--------------------------------------------------------------------------------
function ttf_cmap_sub(p_b in blob, p_cmap in number) return number is
  l_qtd  pls_integer;
  l_p    number;
  l_pid  pls_integer;
  l_eid  pls_integer;
  l_off  number;
  l_esc  number := null;
  l_peso pls_integer := 0;
  l_p2   pls_integer;
begin
  l_qtd := ttf_u16(p_b, p_cmap + 2);
  for i in 0 .. l_qtd - 1 loop
    l_p   := p_cmap + 4 + i * 8;
    l_pid := ttf_u16(p_b, l_p);
    l_eid := ttf_u16(p_b, l_p + 2);
    l_off := ttf_u32(p_b, l_p + 4);
    l_p2  := case when l_pid = 3 and l_eid = 1 then 3
                  when l_pid = 3 and l_eid = 0 then 2
                  when l_pid = 0               then 1
                  else 0 end;
    if l_p2 > l_peso and ttf_u16(p_b, p_cmap + l_off) = 4 then
      l_peso := l_p2;
      l_esc  := p_cmap + l_off;
    end if;
  end loop;
  return l_esc;
end ttf_cmap_sub;

--------------------------------------------------------------------------------
-- ttf_glifo : ponto de código -> número do glifo, pelo formato 4 do cmap.
--
-- O formato 4 e uma lista de segmentos ordenados por endCode. Achado o
-- segmento, há DOIS caminhos: idRangeOffset zero soma o idDelta direto, e
-- diferente de zero aponta, a partir da PRÓPRIA POSIÇÃO do idRangeOffset, para
-- dentro do glyphIdArray. Essa aritmética relativa a posição do campo e a
-- parte que se erra ao portar, e o sintoma e um texto de caixinhas.
--------------------------------------------------------------------------------
function ttf_glifo(p_b in blob, p_sub in number, p_cp in pls_integer)
  return pls_integer is
  l_seg   pls_integer;
  l_fim   pls_integer;
  l_ini   pls_integer;
  l_delta pls_integer;
  l_ro    pls_integer;
  l_pos   number;
  l_g     pls_integer;
begin
  if p_sub is null or p_cp is null then
    return 0;
  end if;
  l_seg := ttf_u16(p_b, p_sub + 6) / 2;          -- segCountX2
  for i in 0 .. l_seg - 1 loop
    l_fim := ttf_u16(p_b, p_sub + 14 + i * 2);
    if l_fim >= p_cp then
      l_ini := ttf_u16(p_b, p_sub + 16 + l_seg * 2 + i * 2);
      if l_ini > p_cp then
        return 0;                                -- cai num vão entre segmentos
      end if;
      l_delta := ttf_s16(p_b, p_sub + 16 + l_seg * 4 + i * 2);
      l_ro    := ttf_u16(p_b, p_sub + 16 + l_seg * 6 + i * 2);
      if l_ro = 0 then
        return mod(p_cp + l_delta + 65536, 65536);
      end if;
      l_pos := p_sub + 16 + l_seg * 6 + i * 2 + l_ro + (p_cp - l_ini) * 2;
      l_g := ttf_u16(p_b, l_pos);
      if l_g = 0 then
        return 0;
      end if;
      return mod(l_g + l_delta + 65536, 65536);
    end if;
  end loop;
  return 0;
end ttf_glifo;

--------------------------------------------------------------------------------
-- ttf_avanco : a largura de avanço de um glifo, em unidades da fonte.
--
-- O hmtx tem numberOfHMetrics pares (avanço, lsb) e DEPOIS só lsb: as fontes
-- monoespacadas, e a cauda das proporcionais, repetem o ultimo avanço. Ler
-- além do numberOfHMetrics como se ainda houvesse par produz largura de lixo
-- para os últimos glifos -- que costumam ser os acentuados.
--------------------------------------------------------------------------------
function ttf_avanco(p_b in blob, p_hmtx in number, p_nhm in pls_integer,
                    p_glifo in pls_integer) return pls_integer is
begin
  if p_glifo < p_nhm then
    return ttf_u16(p_b, p_hmtx + p_glifo * 4);
  end if;
  return ttf_u16(p_b, p_hmtx + (p_nhm - 1) * 4);
end ttf_avanco;

--------------------------------------------------------------------------------
-- p_winansi_cp : o inverso do p_winansi_byte -- byte WinAnsi -> ponto de
-- código. De 0xA0 a 0xFF o cp1252 e o Latin-1 e o byte E o ponto de código;
-- só as 27 posições de 0x80 a 0x9F precisam de tabela, e cinco não existem.
--------------------------------------------------------------------------------
function p_winansi_cp(p_byte in pls_integer) return pls_integer is
begin
  case p_byte
    when 128 then return 8364;   -- 0x80  U+20AC
    when 130 then return 8218;
    when 131 then return 402;
    when 132 then return 8222;
    when 133 then return 8230;
    when 134 then return 8224;
    when 135 then return 8225;
    when 136 then return 710;
    when 137 then return 8240;
    when 138 then return 352;
    when 139 then return 8249;
    when 140 then return 338;
    when 142 then return 381;
    when 145 then return 8216;
    when 146 then return 8217;
    when 147 then return 8220;
    when 148 then return 8221;
    when 149 then return 8226;
    when 150 then return 8211;
    when 151 then return 8212;
    when 152 then return 732;
    when 153 then return 8482;
    when 154 then return 353;
    when 155 then return 8250;
    when 156 then return 339;
    when 158 then return 382;
    when 159 then return 376;
    when 129 then return null;   -- as cinco indefinidas do cp1252
    when 141 then return null;
    when 143 then return null;
    when 144 then return null;
    when 157 then return null;
    else return p_byte;
  end case;
end p_winansi_cp;

/*******************************************************************************
* parse_ttf_header: lê o cabeçalho e as tabelas de métrica de uma TTF ou OTF
*******************************************************************************/
function parse_ttf_header(p_font_blob blob, p_font_name varchar2) return recTTFFont is
  l_font recTTFFont;
  l_magic_number raw(4);
  c_ttf_magic constant raw(4) := hextoraw('00010000');
  c_otf_magic constant raw(4) := hextoraw('4F54544F');
  c_ttc_magic constant raw(4) := hextoraw('74746366');
  c_true      constant raw(4) := hextoraw('74727565');   -- 'true', do OS X

  l_head number;  l_head_len number;
  l_hhea number;  l_hhea_len number;
  l_hmtx number;  l_hmtx_len number;
  l_cmap number;  l_cmap_len number;
  l_os2  number;  l_os2_len  number;
  l_post number;  l_post_len number;
  l_glyf number;  l_glyf_len number;
  l_cff  number;  l_cff_len  number;
  l_fst   pls_integer;

  l_upm   pls_integer;
  l_nhm   pls_integer;
  l_sub   number;
  l_cp    pls_integer;
  l_glifo pls_integer;
  l_larg  pls_integer;
  l_lista varchar2(1024);
  l_ang   number;
  l_sel   pls_integer;

  -- unidades da fonte -> as 1000 por em que o PDF quer. E a conta que, se
  -- esquecida, desenha o texto com o espaçamento de outra fonte.
  function mil(p_v in number) return pls_integer is
  begin
    return round(p_v * 1000 / l_upm);
  end mil;
begin
  if p_font_blob is null or dbms_lob.getlength(p_font_blob) < 12 then
    raise_application_error(-20202, 'Invalid font BLOB: NULL or too small (<12 bytes)');
  end if;

  l_magic_number := dbms_lob.substr(p_font_blob, 4, 1);
  if l_magic_number = c_ttc_magic then
    raise_application_error(-20202, 'TrueType Collections (.ttc) not yet supported');
  elsif l_magic_number not in (c_ttf_magic, c_otf_magic, c_true) then
    raise_application_error(-20202,
      'Invalid TTF/OTF magic number: ' || rawtohex(l_magic_number));
  end if;

  l_font.font_name := upper(p_font_name);
  l_font.font_blob := p_font_blob;
  l_font.encoding := 'UTF-8';
  l_font.loaded_at := systimestamp;
  l_font.is_embedded := true;

  ttf_tabela(p_font_blob, 'head', l_head, l_head_len);
  ttf_tabela(p_font_blob, 'hhea', l_hhea, l_hhea_len);
  ttf_tabela(p_font_blob, 'hmtx', l_hmtx, l_hmtx_len);
  ttf_tabela(p_font_blob, 'cmap', l_cmap, l_cmap_len);
  ttf_tabela(p_font_blob, 'OS/2', l_os2,  l_os2_len);
  ttf_tabela(p_font_blob, 'post', l_post, l_post_len);

  -- As quatro primeiras são obrigatórias na especificação, e sem qualquer uma
  -- delas não há como medir nem mapear. Recusar aqui vale mais que emitir uma
  -- fonte que o leitor desenha como caixinhas.
  if l_head is null or l_hhea is null or l_hmtx is null or l_cmap is null then
    raise_application_error(-20202,
      'Fonte sem tabela obrigatoria (head/hhea/hmtx/cmap): ' || p_font_name);
  end if;

  -- O programa vai no /FontFile2, que é o de TrueType: contornos em glyf e
  -- loca. Uma .otf com contornos CFF (assinatura OTTO, tabela 'CFF ') passava
  -- e saía declarada como TrueType; o Poppler acusa "Mismatch between font
  -- type and embedded font file", e leitor estrito desenha outra fonte ou nada
  -- (issue #20). Até haver o /FontFile3 /OpenType, a recusa é explícita.
  ttf_tabela(p_font_blob, 'glyf', l_glyf, l_glyf_len);
  if l_glyf is null or l_magic_number = c_otf_magic then
    ttf_tabela(p_font_blob, 'CFF ', l_cff, l_cff_len);
    if l_cff is null then
      ttf_tabela(p_font_blob, 'CFF2', l_cff, l_cff_len);
    end if;
    raise_application_error(-20212,
      case when l_cff is not null or l_magic_number = c_otf_magic
           then 'Fonte OpenType com contornos CFF ainda nao suportada: '
                || p_font_name || '. Use a versao TrueType (.ttf, contornos glyf)'
           else 'Fonte sem contornos TrueType (tabela glyf): ' || p_font_name
      end);
  end if;

  -- O que a licença da fonte permite (OS/2 fsType, issue #21). 0x0002 sozinho
  -- é "Restricted License": não pode ser embutida. Fonte antiga com 0x0002 e
  -- também 0x0004 ou 0x0008 vale pelo bit menos restritivo. 0x0200 só permite
  -- embutir bitmaps, e daqui sai o contorno. 0x0100 (sem subset) não pede
  -- nada: a fonte já vai inteira.
  if l_os2 is not null and l_os2_len >= 10 then
    l_fst := ttf_u16(p_font_blob, l_os2 + 8);
    if bitand(l_fst, 2) = 2 and bitand(l_fst, 12) = 0 then
      raise_application_error(-20213,
        'A licenca da fonte nao permite embuti-la (OS/2 fsType 0x'
        || lpad(trim(to_char(l_fst, 'XXXX')), 4, '0') || ', Restricted License): '
        || p_font_name);
    elsif bitand(l_fst, 512) = 512 then
      raise_application_error(-20213,
        'A licenca da fonte so permite embutir bitmaps (OS/2 fsType 0x'
        || lpad(trim(to_char(l_fst, 'XXXX')), 4, '0') || '): ' || p_font_name);
    end if;
  end if;

  l_upm := ttf_u16(p_font_blob, l_head + 18);
  if l_upm is null or l_upm = 0 then
    raise_application_error(-20202, 'unitsPerEm invalido em ' || p_font_name);
  end if;
  l_font.units_per_em := l_upm;

  l_font.bbox_xmin := mil(ttf_s16(p_font_blob, l_head + 36));
  l_font.bbox_ymin := mil(ttf_s16(p_font_blob, l_head + 38));
  l_font.bbox_xmax := mil(ttf_s16(p_font_blob, l_head + 40));
  l_font.bbox_ymax := mil(ttf_s16(p_font_blob, l_head + 42));

  l_font.ascent   := mil(ttf_s16(p_font_blob, l_hhea + 4));
  l_font.descent  := mil(ttf_s16(p_font_blob, l_hhea + 6));
  l_font.line_gap := mil(ttf_s16(p_font_blob, l_hhea + 8));
  l_nhm := ttf_u16(p_font_blob, l_hhea + 34);
  if l_nhm is null or l_nhm = 0 then
    raise_application_error(-20202,
      'numberOfHMetrics zerado em ' || p_font_name);
  end if;

  -- OS/2 e post são opcionais: sem eles ficam os valores derivados do hhea,
  -- que e o que a especificação manda usar como substituto.
  l_font.cap_height := l_font.ascent;
  l_font.x_height   := 0;
  l_font.is_bold    := false;
  l_font.is_italic  := false;
  l_font.italic_angle := 0;
  if l_os2 is not null and l_os2_len >= 64 then
    l_sel := ttf_u16(p_font_blob, l_os2 + 62);
    l_font.is_italic := bitand(l_sel, 1) = 1;
    l_font.is_bold   := bitand(l_sel, 32) = 32;
    if ttf_u16(p_font_blob, l_os2) >= 2 and l_os2_len >= 90 then
      l_font.cap_height := mil(ttf_s16(p_font_blob, l_os2 + 88));
      l_font.x_height   := mil(ttf_s16(p_font_blob, l_os2 + 86));
    end if;
  end if;
  if l_post is not null and l_post_len >= 8 then
    -- italicAngle e Fixed 16.16 com sinal: a parte inteira e um s16.
    l_ang := ttf_s16(p_font_blob, l_post + 4)
             + ttf_u16(p_font_blob, l_post + 6) / 65536;
    l_font.italic_angle := round(l_ang, 2);
  end if;

  -- /Flags do FontDescriptor (ISO 32000, tabela 123): bit 6 não-simbolica,
  -- bit 1 largura fixa, bit 7 itálico. Serif não se decide pelo arquivo sem
  -- heurística, e errar nele não muda o desenho: fica de fora.
  l_font.flags := 32;
  if l_post is not null and l_post_len >= 20
     and ttf_u32(p_font_blob, l_post + 16) != 0 then
    l_font.flags := l_font.flags + 1;
  end if;
  if l_font.is_italic then
    l_font.flags := l_font.flags + 64;
  end if;

  -- A tabela de larguras, na mesma forma das fontes padrão: 256 posições de
  -- quatro dígitos, indexadas pelo BYTE WinAnsi -- que é a codificação com que
  -- o texto sai deste package desde a 3.4.0. Posição sem glifo fica zero.
  l_sub := ttf_cmap_sub(p_font_blob, l_cmap);
  if l_sub is null then
    raise_application_error(-20202,
      'Fonte sem cmap no formato 4 (Unicode BMP): ' || p_font_name);
  end if;

  l_lista := null;
  for b in 0 .. 255 loop
    l_larg := 0;
    if b >= 32 then
      l_cp := p_winansi_cp(b);
      if l_cp is not null then
        l_glifo := ttf_glifo(p_font_blob, l_sub, l_cp);
        if l_glifo > 0 then
          l_larg := mil(ttf_avanco(p_font_blob, l_hmtx, l_nhm, l_glifo));
        end if;
      end if;
    end if;
    l_lista := l_lista || lpad(to_char(least(greatest(l_larg, 0), 9999)), 4, '0');
  end loop;
  l_font.larguras := l_lista;

  log_message(4, 'TTF lida: ' || p_font_name || ', upm ' || l_upm
              || ', ascent ' || l_font.ascent || ', descent ' || l_font.descent
              || ', ' || dbms_lob.getlength(p_font_blob) || ' bytes');
  return l_font;
exception
  when others then
    -- as recusas próprias (CFF, licença) chegam com o código delas
    if sqlcode in (-20202, -20212, -20213) then
      raise;
    end if;
    log_message(1, 'Error parsing TTF header for ' || p_font_name || ': ' || sqlerrm);
    raise_application_error(-20202, 'Error parsing TTF header: ' || sqlerrm);
end parse_ttf_header;

function IsTTFFontLoaded(p_font_name varchar2) return boolean is
  l_font_name_upper varchar2(100) := upper(p_font_name);
begin
  return g_ttf_fonts.exists(l_font_name_upper);
exception
  when others then
    log_message(1, 'Error in IsTTFFontLoaded: ' || sqlerrm);
    return false;
end IsTTFFontLoaded;

procedure AddTTFFont(p_font_name varchar2, p_font_blob blob, p_encoding varchar2 default 'UTF-8', p_embed boolean default true) is
  l_font recTTFFont;
  l_font_name_upper varchar2(100);
begin
  if p_font_name is null or length(trim(p_font_name)) = 0 then
    raise_application_error(-20210, 'Font name cannot be NULL or empty');
  end if;
  if p_font_blob is null then
    raise_application_error(-20211, 'Font BLOB cannot be NULL');
  end if;
  l_font_name_upper := upper(trim(p_font_name));
  if IsTTFFontLoaded(l_font_name_upper) then
    log_message(2, 'WARNING: Font ' || l_font_name_upper || ' already loaded. Replacing with new version.');
  end if;
  log_message(3, 'Loading TrueType font: ' || l_font_name_upper || ', size: ' || dbms_lob.getlength(p_font_blob) || ' bytes');
  l_font := parse_ttf_header(p_font_blob, l_font_name_upper);
  if p_encoding is not null then
    l_font.encoding := upper(p_encoding);
  end if;
  l_font.is_embedded := p_embed;
  g_ttf_fonts(l_font_name_upper) := l_font;
  g_ttf_fonts_count := g_ttf_fonts.count;
  log_message(3, 'TrueType font loaded successfully: ' || l_font_name_upper || ', encoding: ' || l_font.encoding || ', embedded: ' || case when p_embed then 'YES' else 'NO' end);
exception
  when others then
    log_message(1, 'Error in AddTTFFont for ' || p_font_name || ': ' || sqlerrm);
    raise;
end AddTTFFont;

procedure LoadTTFFromFile(p_font_name varchar2, p_file_path varchar2, p_directory varchar2 default 'FONTS_DIR', p_encoding varchar2 default 'UTF-8') is
  l_font_blob blob;
  l_file utl_file.file_type;
  l_buffer raw(32767);
  l_amount pls_integer := 32767;
  l_file_exists boolean;
  l_file_length number;
  l_block_size number;
begin
  log_message(3, 'Loading TTF from file: ' || p_file_path || ' in directory: ' || p_directory);
  begin
    utl_file.fgetattr(p_directory, p_file_path, l_file_exists, l_file_length, l_block_size);
    if not l_file_exists then
      raise_application_error(-20202, 'File not found: ' || p_file_path || ' in directory ' || p_directory);
    end if;
    log_message(4, 'File found: ' || p_file_path || ', size: ' || l_file_length || ' bytes');
  exception
    when others then
      if sqlcode = -29280 then
        raise_application_error(-20401, 'Invalid or non-existent directory: ' || p_directory);
      elsif sqlcode = -29283 then
        raise_application_error(-20402, 'Permission denied accessing: ' || p_directory);
      else
        raise;
      end if;
  end;
  dbms_lob.createtemporary(l_font_blob, true, dbms_lob.session);
  begin
    l_file := utl_file.fopen(p_directory, p_file_path, 'rb', 32767);
    loop
      begin
        utl_file.get_raw(l_file, l_buffer, l_amount);
        dbms_lob.writeappend(l_font_blob, utl_raw.length(l_buffer), l_buffer);
      exception
        when no_data_found then
          exit;
      end;
    end loop;
    utl_file.fclose(l_file);
    log_message(4, 'File read successfully: ' || dbms_lob.getlength(l_font_blob) || ' bytes');
  exception
    when others then
      if utl_file.is_open(l_file) then
        utl_file.fclose(l_file);
      end if;
      if dbms_lob.istemporary(l_font_blob) = 1 then
        dbms_lob.freetemporary(l_font_blob);
      end if;
      log_message(1, 'Error reading file: ' || sqlerrm);
      raise;
  end;
  AddTTFFont(p_font_name, l_font_blob, p_encoding, true);
  log_message(3, 'TrueType font loaded from file: ' || p_file_path);
exception
  when others then
    log_message(1, 'Error in LoadTTFFromFile: ' || sqlerrm);
    raise;
end LoadTTFFromFile;

function GetTTFFontInfo(p_font_name varchar2) return recTTFFont is
  l_font_name_upper varchar2(100) := upper(trim(p_font_name));
begin
  if not g_ttf_fonts.exists(l_font_name_upper) then
    raise_application_error(-20206, 'Font not found: ' || p_font_name || '. Call AddTTFFont() or LoadTTFFromFile() first.');
  end if;
  return g_ttf_fonts(l_font_name_upper);
exception
  when others then
    log_message(1, 'Error in GetTTFFontInfo: ' || sqlerrm);
    raise;
end GetTTFFontInfo;

procedure ClearTTFFontCache is
  l_font_name varchar2(100);
begin
  log_message(3, 'Clearing TTF font cache (' || g_ttf_fonts_count || ' fonts)');
  l_font_name := g_ttf_fonts.first;
  while l_font_name is not null loop
    if dbms_lob.istemporary(g_ttf_fonts(l_font_name).font_blob) = 1 then
      dbms_lob.freetemporary(g_ttf_fonts(l_font_name).font_blob);
    end if;
    l_font_name := g_ttf_fonts.next(l_font_name);
  end loop;
  g_ttf_fonts.delete;
  g_ttf_fonts_count := 0;
  log_message(3, 'TTF font cache cleared');
exception
  when others then
    log_message(1, 'Error in ClearTTFFontCache: ' || sqlerrm);
    raise;
end ClearTTFFontCache;

function UTF8ToPDFString(p_text varchar2, p_escape boolean default true) return varchar2 is
  l_result varchar2(32767);
begin
  if p_text is null then
    return null;
  end if;

  -- o VARCHAR2 guarda no charset do banco, normalmente AL32UTF8
  -- na saída: fonte padrão segue o caminho interno, TrueType vai em Unicode
  l_result := p_text;

  -- escapa o que a sintaxe do PDF reserva: a barra invertida e os parênteses
  if p_escape then
    l_result := p_escapa_pdf(l_result);
  end if;

  -- Unicode completo, com mapa de glifos, exige a TrueType embutida
  -- deixa o texto UTF-8 passar direto para o PDF
  
  return l_result;

exception
  when others then
    log_message(1, 'Error in UTF8ToPDFString: ' || sqlerrm);
    -- na dúvida, devolve o texto só com o escape básico
    if p_escape then
      return p_escapa_pdf(p_text);
    else
      return p_text;
    end if;
end UTF8ToPDFString;

procedure fpdf
  (orientation varchar2 default 'P',
   unit varchar2 default 'mm',
   format varchar2 default 'A4') is
   myorientation word := orientation;
   myformat word := format;
   mymargin margin;
begin
	-- algumas conferências
	p_dochecks();
	-- valores iniciais
	page:=0;
	n:=2;
	-- abre a estrutura final do documento
  -- o buffer do documento e um CLOB temporário; era uma tabela de VARCHAR2,
  -- que tinha teto de 32 KB por elemento
  if dbms_lob.istemporary(pdfDoc) = 1 then
    dbms_lob.freetemporary(pdfDoc);
  end if;
  dbms_lob.createtemporary(pdfDoc, true, dbms_lob.session);
  p_free_pages;   -- libera CLOBs de páginas de um documento anterior
	state:=0;
	InFooter:=false;
	lasth:=0;
		FontFamily:='helvetica';
	fontstyle:='';
	fontsizePt:=12;
	underline:=false;
	DrawColor:='0 G';
	FillColor:='0 g';
	TextColor:='0 g';
	ColorFlag:=false;
	ws:=0;

	-- fonte padraos
	CoreFonts('courier') := 'Courier';
	CoreFonts('courierB') := 'Courier-Bold';
	CoreFonts('courierI') := 'Courier-Oblique';
	CoreFonts('courierBI') := 'Courier-BoldOblique';
	CoreFonts('helvetica') := 'Helvetica';
	CoreFonts('helveticaB') := 'Helvetica-Bold';
	CoreFonts('helveticaI') := 'Helvetica-Oblique';
	CoreFonts('helveticaBI') := 'Helvetica-BoldOblique';
	CoreFonts('times') := 'Times-Roman';
	CoreFonts('timesB') := 'Times-Bold';
	CoreFonts('timesI') := 'Times-Italic';
	CoreFonts('timesBI') := 'Times-BoldItalic';
	CoreFonts('symbol') := 'Symbol';
	CoreFonts('zapfdingbats') := 'ZapfDingbats';
	
	-- fator de escala 
	if(unit='pt') then
		k:=1;
	elsif(unit='mm') then
		k:=72/25.4;
	elsif(unit='cm') then
		k:=72/2.54;
	elsif(unit='in') then
		k:=72;
	else
		Error('Incorrect unit: ' || unit);
	end if; 
	
	-- demais propriedades acrescentadas no porte
    update_line_spacing;
	
	-- formato da página
	if(nao_e_numero(myformat)) then
		myformat:=lower(myformat);
		if(myformat='a3') then
			formatArray.largeur := 841.89;
			formatArray.hauteur := 1190.55;
		elsif(myformat='a4') then
			formatArray.largeur := 595.28;
			formatArray.hauteur := 841.89;
		elsif(myformat='a5') then
			formatArray.largeur := 420.94;
			formatArray.hauteur := 595.28;
		elsif(myformat='letter') then
			formatArray.largeur := 612;
			formatArray.hauteur := 792;
		elsif(myformat='legal') then
			formatArray.largeur := 612;
			formatArray.hauteur := 1008;
		else
			Error('Unknown page format: '|| myformat);
		end if; 
		fwPt:=formatArray.largeur;
		fhPt:=formatArray.hauteur;
	else
		fwPt:=formatArray.largeur*k;
		fhPt:=formatArray.hauteur*k;
	end if; 
	fw:=fwPt/k;
	fh:=fhPt/k;
	-- orientação da página
	myorientation:=lower(myorientation);
	if(myorientation='p' or  myorientation='portrait') then
		DefOrientation:='P';
		wPt:=fwPt;
		hPt:=fhPt;
	elsif(myorientation='l' or myorientation='landscape') then
		DefOrientation:='L';
		wPt:=fhPt;
		hPt:=fwPt;
	else
		Error('Incorrect orientation: ' || myorientation);
	end if; 
	CurOrientation:=DefOrientation;
	w:=wPt/k;
	h:=hPt/k;
	-- margens da página (1 cm) 
	mymargin:=28.35/k;
	SetMargins(mymargin,mymargin);
	-- respiro interno da célula (1 mm) 
	cMargin:=mymargin/10;
	-- espessura do traço (0,2 mm)
	LineWidth:=.567/k;
	-- quebra de página automática
	SetAutoPageBreak(true,2*mymargin);
	-- exibição em largura cheia
	SetDisplayMode('fullwidth');
	-- desliga a compressão
	SetCompression(false);
	-- versão de PDF padrão
	PDFVersion:='1.4';
	-- fpdf() e o construtor legado (Init() o chama por dentro): depois dele o
	-- package está pronto. Sem marcar aqui, quem chamasse fpdf() direto ficava
	-- com g_initialized = false e as validações de uso davam falso negativo.
	g_initialized := true;
end fpdf;

procedure AddFont (family in varchar2, style in varchar2 default '', filename in varchar2 default '') is
  myfamily word := family;
  mystyle  word := style;
  myfile   word := filename;
  fontkey word;
  fontCount number;
  i pls_integer;
  d pls_integer;
  nb pls_integer;
  myDiff varchar2(2000);
  myType varchar2(256); -- ????????? Cette variable est peut-être globale ????????????
  begin
	-- Add a TrueType or Type1 font
	myfamily:=lower(myfamily);
	if myfile is null then
		myfile:=replace(myfamily, ' ', '') || lower(mystyle) || '.php';
	end if; 
	if(myfamily='arial') then
		myfamily:='helvetica';
	end if; 
	mystyle:=upper(mystyle);
	if(mystyle='IB')  then
		mystyle:='BI';
	end if; 
	
	fontkey:=myfamily || mystyle;
	if(fonts.exists(fontkey)) then
		Error('Font already added: ' || myfamily || ' ' || mystyle);
	end if; 

	p_includeFont(fontkey);

	fontCount:=nvl(fonts.count, 0) + 1;

	fonts(fontkey).i := fontCount;
	fonts(fontkey).type := 'core';
	fonts(fontkey).name := coreFonts(fontkey);
	fonts(fontkey).up := -100;
	fonts(fontkey).ut := 50;
	fonts(fontkey).cw := fpdf_charWidths(fontkey);
	fonts(fontkey).file := myfile;
	
	if(myDiff is not null) then
		-- procura entre as codificações já registradas
		d:=0;
		nb:=diffs.count;
		for i in 1..nb
		loop
			if(diffs(i) = myDiff) then
				d:=i;
				exit;
			end if; 
		end loop;
		if(d=0) then
			d:=nb+1;
			diffs(d):=myDiff;
		end if; 
		fonts(fontkey).diff:=d;
	end if; 

	if(myfile is not null) then
		if(myType = 'TrueType') then
		    FontFiles(myfile).length1 := originalsize;
		else
		    FontFiles(myfile).length1 := size1;
		    FontFiles(myfile).length2 := size2;
		end if; 
	end if; 
end AddFont;

procedure SetFont(pfamily in varchar2, pstyle in varchar2 default '', psize in number default 0) is
myfamily word;
mystyle	 word;
mysize	 number;
FontCount number := 0;
myFontFile word;
fontkey  word;
l_clean_style varchar2(10);  -- For validation
begin
	--------------------------------------------------------------------------------
	-- Válida ANTES de atribuir qualquer variável: uma atribuição que estoure
	-- deixaria o estado pela metade
	--------------------------------------------------------------------------------
	-- confere a família antes de atribuir, para não estourar o destino
	if pfamily is not null and length(pfamily) > c_MAX_FONT_NAME_LENGTH then
		raise_application_error(-20100, 'Font family name too long (max ' || c_MAX_FONT_NAME_LENGTH || ' characters)');
	end if;

	-- confere o estilo: vazio, N, B, I, BI, IB, U ou combinação
	-- primeiro sobe para maiúscula, DEPOIS tira o 'U' (Underline, sublinhado):
	-- na ordem inversa um 'u' minúsculo escaparia da remoção
	if pstyle is not null and length(pstyle) > 0 then
		-- sobe para maiúscula primeiro, só então tira o U
		l_clean_style := replace(upper(pstyle), 'U', '');

		-- N normal, B negrito (Bold), I itálico (Italic), BI ou IB os dois
		-- tirado o U, só estes valem (ou a cadeia vazia)
		-- aninhado para garantir a ordem de avaliação
		if length(l_clean_style) > 0 then
			if l_clean_style not in ('N', 'B', 'I', 'BI', 'IB') then
				raise_application_error(-20100, 'Invalid font style: ''' || pstyle || '''. Valid: N, B, I, BI, IB (with optional U)');
			end if;
		end if;
	end if;

	-- confere o corpo da fonte
	if psize is not null and (psize < c_MIN_FONT_SIZE or psize > c_MAX_FONT_SIZE) then
		raise_application_error(-20100, 'Invalid font size: ' || psize || '. Must be ' || c_MIN_FONT_SIZE || '-' || c_MAX_FONT_SIZE || ' points');
	end if;

	-- só agora e seguro atribuir as variáveis locais
	myfamily := pfamily;
	mystyle := pstyle;
	mysize := psize;

	-- Select a font; size given in points
	myfamily:=lower(myfamily);

	if myfamily is null then
		myfamily:=FontFamily;
	end if;

	if(myfamily='arial') then
		myfamily:='helvetica';
	elsif(myfamily='symbol' or  myfamily='zapfdingbats') then
		mystyle:='';
	end if;
	mystyle:=upper(mystyle);

	-- 'N' (Normal) vira cadeia vazia para formar a chave da fonte
	if mystyle = 'N' then
		mystyle := '';
	end if;
	
	if(instr(mystyle,'U') > 0) then
		underline:=true;
		mystyle:=replace(mystyle, 'U', '');
	else
		underline:=false;
	end if; 
	if(mystyle='IB') then
		mystyle:='BI';
	end if; 
	if(mysize=0) then
		mysize:=fontsizePt;
	end if; 

	-- a fonte já esta selecionada?
	if(FontFamily=myfamily and fontstyle=mystyle and fontsizePt=mysize) then
		return;
	end if; 
	
	-- Uso antes de Init: AddPage e SetPage já recusavam com -20005; SetFont
	-- seguia em frente e o erro só aparecia depois, longe da causa.
	if not g_initialized then
	  raise_application_error(-20005,
	    'PL_FPDF not initialized. Call Init() first.');
	end if;

	-- primeira vez que esta fonte e usada?	
	fontkey:=nvl(myfamily || mystyle, '');

		if(not fonts.exists(fontkey)) then
		-- e uma das fontes padrão?
		
		if(CoreFonts.exists(fontkey)) then
						if(not fpdf_charwidths.exists(fontkey)) then
				-- carrega as larguras de caractere
				
				myFontFile:=myfamily;
				if(myfamily='times' or myfamily='helvetica') then
					myFontFile:=myFontFile || lower(mystyle);
				end if; 
				-- 
				p_includeFont(fontkey);
				-- 
				if(not fpdf_charwidthsExists(fontkey)) then
					Error('Could not include font metric file');
				end if; 
			end if; 
			FontCount:=nvl(fonts.count,0) + 1;
			fonts(fontkey).i := FontCount;
	 		fonts(fontkey).type := 'core';
			fonts(fontkey).name := CoreFonts(fontkey); 
			fonts(fontkey).up  := -100;  
			fonts(fontkey).ut := 50;   
			fonts(fontkey).cw  := fpdf_charwidths(fontkey);  
		elsif g_ttf_fonts.exists(upper(myfamily)) then
			-- Fonte TrueType registrada por AddTTFFont ou LoadTTFFromFile.
			--
			-- Até setembro/2026 este ramo não existia: o cache era consultável
			-- e nada mais, então registrar uma fonte e chamar SetFont com o
			-- nome dela dava "Undefined font". O cache não tinha consumidor.
			--
			-- O estilo NÃO escolhe arquivo aqui. Uma TTF e um arquivo por
			-- estilo, e o chamador registra cada um com o nome que quiser --
			-- pedir negrito de uma fonte registrada sem negrito devolveria a
			-- regular fingindo ser negrito. A chave da coleção leva o estilo
			-- para não colidir com o core, mas a fonte e a mesma.
			FontCount := nvl(fonts.count, 0) + 1;
			fonts(fontkey).i    := FontCount;
			fonts(fontkey).type := 'TrueType';
			fonts(fontkey).name := replace(upper(myfamily), ' ', '');
			fonts(fontkey).up   := -100;
			fonts(fontkey).ut   := 50;
			fonts(fontkey).cw   := p_larguras_de(
			                         g_ttf_fonts(upper(myfamily)).larguras);
			fonts(fontkey).enc  := 'WinAnsiEncoding';
			-- O .file guarda a CHAVE no cache de TTF, e não um nome de
			-- arquivo: e por ela que o p_putfonts acha as métricas e os bytes
			-- na hora de emitir. O .dsc fica vazio de propósito -- ele e
			-- indexado por PLS_INTEGER, então o laço que o emite escreveria
			-- "/1 valor" no lugar de "/Ascent valor".
			fonts(fontkey).file := upper(myfamily);
		else
			raise_application_error(-20201, 'Undefined font: ' || myfamily || ' ' || mystyle);
		end if; 
	end if; 
	-- seleciona
	FontFamily:=myfamily;
	fontstyle:=mystyle;
	fontsizePt:=mysize;
	fontsize:=mysize/k;
	    CurrentFont:= fonts(fontkey);
	if(page>0) then
		p_out('BT /F'||CurrentFont.i||' '||tochar(fontsizePt,2)||' Tf ET');
	end if; 
    
    --We'vê change the font size só we need to update line spacing
    update_line_spacing;
end SetFont;

function GetStringWidth(pstr in varchar2) return number is
charSetWidth CharSet;
w number;
lg number;
wdth number;
l_byte pls_integer;
begin
	-- Largura de um texto na fonte corrente
	-- A tabela e indexada pelo BYTE WinAnsi -- que é a codificação que o
	-- dicionário da fonte declara. Consultar com o caractere cru não funciona
	-- em AL32UTF8: 'c' cedilha tem dois bytes e o subtipo car tem um, então a
	-- consulta estourava ORA-06502 ANTES de chegar na tabela. Passar pelo
	-- CHR do byte, como se fazia aqui, trocava esse erro por outro: em
	-- AL32UTF8 o CHR de 192 para cima levanta ORA-29275.
	-- Medido: 'São Paulo' devolvia 19.5326 e 'São Paulo' com til levantava.
	charSetWidth := CurrentFont.cw;
	w:=0;
	lg := length(pstr);
	for i in 1..lg
	loop
		l_byte := p_winansi_byte(substr(pstr,i,1));
		if l_byte is null then
			raise_application_error(-20203,
				'Caractere fora de WinAnsi na posicao ' || i
				|| ' ao medir a largura: ' || substr(pstr,i,1));
		end if;
		if charSetWidth.exists(l_byte) then
			wdth := charSetWidth(l_byte);
		else
			wdth := 0;
		end if;
		w:= w + wdth;
	end loop;
	return w * fontsize/1000;
end GetStringWidth;

procedure SetFontSize(psize in number) is
begin
	-- corpo da fonte, em pontos
	if(fontsizePt=psize) then
		return;
	end if; 
	fontsizePt:=psize;
	fontsize:=psize/k;
	if(page>0) then
		p_out('BT /F'||CurrentFont.i||' '||tochar(fontsizePt,2)||' Tf ET');
	end if; 
end SetFontSize;

procedure Cell
		 (pw in number,
		  ph in number default 0,
		  ptxt in varchar2 default '',
		  pborder in varchar2 default '0',
		  pln in number default 0,
		  palign in varchar2 default '',
		  pfill in number default 0,
		  plink in varchar2 default '') is
 myPW number := pw;
 myK k%type := k;
 myX x%type := x;
 myY y%type := y;
 myWS ws%type := ws;
 myS txt;
 myOP txt;
 myDX number;
 myTXT2 txt;
begin
  null;
	-- DUAS CONVENÇÕES GOVERNAM TODO O CALCULO ABAIXO, e sem elas nada aqui
	-- faz sentido:
	--
	-- 1. O PDF tem origem no canto INFERIOR esquerdo e esta biblioteca, como
	--    a FPDF, no superior. Por isso toda coordenada vertical sai como
	--    `h - y`: `h` e a altura da página. Uma conta que esqueça a inversão
	--    desenha espelhado no eixo vertical, e o erro não aparece em página
	--    simétrica.
	-- 2. `myK` é o fator de escala da unidade do documento para PONTO, que é
	--    a unidade do PDF. Em mm ele vale 72/25,4; em pt, 1. Coordenada que
	--    vá para o fluxo sem multiplicar por ele sai na escala errada.
	--
	-- `myX`, `myY`, `myWS` são cópias do estado no momento da entrada: a
	-- quebra de página abaixo mexe em `x` e `y`, e o desenho tem de usar o
	-- valor de antes.

	if( ( y + ph > pageBreakTrigger) and  not InFooter and AcceptPageBreak()) then
		-- quebra de página automática
		--
		-- O espaçamento entre palavras (`Tw`) e ZERADO antes de virar a página
		-- e restaurado depois. O valor corrente foi calculado pela MultiCell
		-- para justificar UMA linha; deixá-lo ligado faria o cabeçalho e o
		-- rodapé da página nova saírem com as palavras afastadas -- o estado
		-- do `Tw` e do documento, não da célula.
		if(myWS > 0) then
			ws:=0;
			p_out('0 Tw');
		end if;
		AddPage(CurOrientation);
		x:=myX;
		if(myWS > 0) then
			ws := myWS;
			p_out(tochar(myWS * myK,3) ||' Tw');
		end if;
	end if;

	if(myPW = 0) then
		myPW := w - rMargin - x;
	end if; 
	myS := '';
	-- O retângulo da célula sai num operador só, e qual deles depende do que
	-- se pediu: `f` pinta o fundo, `S` contorna, `B` faz os dois. E por isso
	-- que fundo COM moldura inteira não vira dois comandos -- seriam duas
	-- passagens sobre a mesma geometria, e a segunda cobriria metade da
	-- espessura da primeira.
	if(pfill = 1 or pborder = '1') then
		if(pfill = 1) then
		  if (pborder = '1') then
		    myOP :=  'B';
		  else
		    myOP := 'f';
		  end if;
		else
			myOP := 'S';
		end if;
		myS := tochar(x*myK,2)||' '||tochar((h-y)*myK,2)||' '||tochar(myPW*myK,2)||' '||tochar(-ph*myK,2)||' re '||myOP||' ';
	end if; 
	
	-- Borda por LADO. O `pborder` só chega aqui com letra ('L', 'TB', 'LRB'):
	-- '0' e '1' são número e já foram tratados acima -- o '1' pelo retângulo
	-- inteiro. Cada lado vira um segmento `m ... l S` próprio, porque o que se
	-- quer e traço em três lados, não um retângulo com um lado apagado.
	if(nao_e_numero(pborder)) then
		myX := x;
		myY := y;
		if(instr(pborder,'L') > 0) then
			myS := myS || tochar(myX*myK,2) ||' '||tochar((h-myY)*myK,2)||' m '||tochar(myX*myK,2)||' '||tochar((h-(myY+ph))*myK,2)||' l S ';
		end if; 
		if(instr(pborder,'T') > 0) then
			myS := myS || tochar(myX*myK,2)||' '||tochar((h-myY)*myK,2)||' m '||tochar((myX+myPW)*myK,2)||' '||tochar((h-myY)*myK,2)||' l S ';
		end if; 
		if(instr(pborder,'R') > 0) then
			myS := myS || tochar((myX+myPW)*myK,2)||' '||tochar((h-myY)*myK,2)||' m '||tochar((myX+myPW)*myK,2)||' '||tochar((h-(myY+ph))*myK,2)||' l S ';
		end if; 
		if(instr(pborder,'B') > 0) then
			myS := myS || tochar(myX*myK,2)||' '||tochar((h-(myY+ph))*myK,2)||' m '||tochar((myX+myPW)*myK,2)||' '||tochar((h-(myY+ph))*myK,2)||' l S ';
		end if; 
	end if; 
	if ptxt is not null then
		-- Alinhamento: o deslocamento horizontal e sempre em relação a
		-- ESQUERDA da célula, porque o PDF não tem alinhamento -- ele tem
		-- posição. 'R' e 'C' descontam a largura do texto, que sai das
		-- métricas da fonte corrente (GetStringWidth); `cMargin` e a margem
		-- interna, para o texto não encostar na borda.
		if(palign='R') then
			myDX := myPW - cMargin - GetStringWidth(ptxt);
		elsif(palign='C') then
			myDX := (myPW - GetStringWidth(ptxt))/2;
		else
			myDX := cMargin;
		end if;
		-- `q`/`Q` salvam e restauram o estado gráfico em volta do texto: a cor
		-- de texto vale só para esta célula, e sem o par ela vazaria para todo
		-- o resto da página.
		if(ColorFlag) then
			myS := myS || 'q ' || TextColor || ' ';
	    end if;

        myTXT2 := p_texto_pdf(ptxt);
	-- A LINHA DE BASE, que é o ponto que o PDF posiciona -- não o topo nem o
	-- centro do texto. `y + 0,5*ph` desce ao meio da célula, e `+ 0,3*fontsize`
	-- compensa que o desenho da letra cresce PARA CIMA da linha de base: sem
	-- essa parcela o texto sai visivelmente alto dentro da caixa. O 0,3 e a
	-- aproximação da FPDF para a metade da altura de x da fonte -- não sai de
	-- métrica lida do arquivo, e por isso a régua de geometria dos testes afere
	-- a linha de base campo a campo em vez de confiar na fórmula.
    myS := myS || 'BT '||tochar((x+myDX)*myK,2)||' '||tochar((h-(y+.5*ph+.3*fontsize))*myK,2)||' Td ('||myTXT2||') Tj ET';
		if(underline) then
			myS := myS || ' ' || p_dounderline(x+myDX,y+.5*ph+.3*fontsize,ptxt);
		end if; 
		if(ColorFlag) then
			myS := myS || ' Q';
		end if; 
		-- A área clicável e a do TEXTO, não a da célula: altura de um corpo de
		-- fonte, centrada na mesma linha de base calculada acima. Uma célula
		-- larga com uma palavra curta não vira um retângulo clicável inteiro.
		if(plink is not null) then
			Link(x + myDX,y + .5*ph - .5*fontsize, GetStringWidth(ptxt), fontsize, plink);
	    end if;
	end if;
	if(myS is not null) then
		p_out(myS);
	end if; 

	-- Onde o cursor fica, que e o que encadeia uma célula na outra: `pln` = 0
	-- segue a direita (mesma linha), 1 volta a margem esquerda da linha de
	-- baixo, 2 desce sem voltar -- e e esse 2 que a MultiCell usa para empilhar
	-- as linhas de um parágrafo na mesma coluna. `lasth` guarda a altura desta
	-- célula para o `Ln` sem argumento saber quanto descer.
	lasth := ph;
	if( pln>0 ) then
		-- passa para a próxima linha
		y := y + ph;
		if(pln=1) then
			x := lMargin;
		end if;
	else
		x := x + myPW;
	end if;
exception 
  when others then
   error('Cell : '||sqlerrm);
end Cell;
    
----------------------------------------------------------------------------------------
-- phMax: altura máxima da MultiCell; 0 quando não se aplica
-- com ph nulo, a altura mínima e a entrelinha corrente
----------------------------------------------------------------------------------------
function MultiCell
  ( pw in number,
    ph in number default 0,
	ptxt in varchar2,
	pborder in varchar2 default '0',
	palign in varchar2 default 'J',
	pfill in number default 0,
	phMax in number default 0) return number is
	
  charSetWidth CharSet;
  myPW number := pw;
  myBorder word := pborder;
  myS txt;
  myNB number;
  wmax number;
  myB txt;
  myB2 txt;
  sep number := -1;
  i number := 1;
  j number := 1;
  l number := 0;
  ns number := 0;
  nl number := 1;
  carac word;
  lb_skip boolean := false;
  ls number;
  cumulativeHeight number := 0;
  myH number := pH;
begin
	-- escreve o texto quebrando linha sozinho, ou onde o texto mandar
	
	-- a altura precisa subir para a entrelinha mínima?
	if (myH = 0) then
	  myH := getLineSpacing;
	end if;
	
	charSetWidth := CurrentFont.cw;
	if(myPW = 0) then
		myPW:=w - rMargin - x;
	end if;
	-- `wmax` NÃO está na unidade do documento: está em MILÉSIMOS DE EM, que é
	-- a unidade da tabela de larguras da fonte (`CurrentFont.cw`). Converter a
	-- largura util uma vez, aqui, permite somar caractere a caractere dentro do
	-- laço sem multiplicação nenhuma -- e e por isso que a comparação lá
	-- embaixo e `l > wmax` com `l` cru, sem escala.
	wmax := (myPW - 2 * cMargin) * 1000 / fontsize;
	myS := replace(ptxt, CHR(13), '');
	myNB := length(myS);
	if(myNB > 0 and substr(myS,-1) = CHR(10) ) then
		myNB := myNB - 1;
	end if; 
	myB := 0;

	-- DUAS BORDAS, e não uma: `myB` vale para a PRIMEIRA linha e `myB2` para as
	-- demais. O topo só pode ser desenhado uma vez, na primeira; se todas as
	-- linhas levassem 'T', o parágrafo sairia com um traço entre cada par de
	-- linhas. A base entra só na última, mais abaixo, pelo mesmo motivo. O
	-- laço troca `myB` por `myB2` quando `nl` chega a 2.
	if (myBorder is not null) then
		if(myBorder = '1') then
			myBorder :='LTRB';
			myB := 'LRT';
			myB2 := 'LR';
		else
			myB2 := '';
			if(instr(myBorder,'L') > 0) then
				myB2 := myB2 || 'L';
			end if; 
			if(instr(myBorder,'R') > 0) then
				myB2 := myB2 || 'R';
			end if; 
			if (instr(myBorder,'T') > 0) then 
			  myB := myB2 || 'T';
			else
			  myB := myB2;
			end if; 
		end if; 
	end if; 

	-- O LAÇO E UMA VARREDURA DE UMA PASSAGEM, e o estado que ele carrega e o
	-- que resolve a quebra de linha:
	--   `j`   início da linha corrente dentro do texto
	--   `i`   caractere sob exame
	--   `l`   largura acumulada de `j` até aqui, em milésimos de em
	--   `sep` posição do ULTIMO espaço visto (-1 se nenhum) -- e ali que a
	--         linha quebra quando `l` passa de `wmax`
	--   `ls`  largura acumulada ATÉ aquele espaço, que e o que sobra para
	--         distribuir na justificação
	--   `ns`  quantos espaços há na linha
	-- Sem `sep`/`ls` a quebra cairia no meio da palavra; e sem `ns` não há como
	-- justificar, porque a sobra se reparte entre os espaços.
	while(i <= myNB)
	loop
	    lb_skip := false;
		-- pega o próximo caractere
		carac := substr(myS,i,1);
		if(carac = CHR(10)) then
			-- quebra de linha pedida pelo texto
			if(ws > 0) then
				ws := 0;
				p_out('0 Tw');
			end if; 
			Cell(myPW,myH,substr(myS,j,i-j),myB,2,palign,pfill);
			cumulativeHeight := cumulativeHeight + myH;
			i := i + 1;
			sep := -1;
			j := i;
			l := 0;
			ns := 0;
			nl := nl + 1;
			if(myBorder is not null and nl = 2) then
				myB := myB2;
			end if; 
			-- chegando aqui, segue para a próxima volta do laço 
			-- no PHP havia o comando "continue"
			lb_skip := true;
		end if; 
		
		if (not lb_skip) then 
			if(carac =' ') then
				sep := i;
				ls := l;
				ns := ns + 1;
			end if; 
			l := l + p_largura_do_car(charSetWidth, carac);
			if( l > wmax) then
				-- quebra de linha automática
				-- Sem espaço na linha (`sep = -1`): palavra única mais larga que
				-- a coluna. Quebra-se no caractere, que é feio mas termina; o
				-- `i := i + 1` do caso `i = j` existe para o laço ANDAR quando
				-- o primeiro caractere já estoura a largura -- sem ele a linha
				-- sairia vazia e a varredura não sairia do lugar.
				if(sep=-1) then
					if(i=j) then
						i := i + 1;
					end if;
					if(ws > 0) then
						ws := 0;
						p_out('0 Tw');
					end if;

                    Cell(myPW,myH,substr(myS,j,i-j),myB,2,palign,pfill);
				else
					-- JUSTIFICAÇÃO. O PDF não estica texto: ele aumenta o
					-- espaço ENTRE PALAVRAS, pelo operador `Tw`. A sobra da
					-- linha -- `wmax - ls`, em milésimos de em -- volta para a
					-- unidade do documento (`/1000*fontsize`) e se reparte
					-- entre os `ns-1` intervalos, que são os espaços internos:
					-- o espaço depois da última palavra não conta, senão a
					-- linha terminaria antes da margem.
					--
					-- Com uma palavra só (`ns <= 1`) não há intervalo para
					-- esticar, e dividir por `ns-1` seria divisão por zero.
					if(palign = 'J') then
					    if (ns > 1) then
						  ws := (wmax - ls)/1000*fontsize/(ns-1);
						else
						  ws := 0;
						end if;
						p_out(''|| tochar(ws*k,3) ||' Tw');
					end if;
                    
                    Cell(myPW,myH,substr(myS,j,sep-j),myB,2,palign,pfill);
					i := sep + 1;
				end if; 
				cumulativeHeight := cumulativeHeight + myH;
				sep := -1;
				j := i;
				l := 0;
				ns := 0;
				nl := nl + 1;
				if(myBorder is not null and nl = 2) then
					myB := myB2;
				end if; 
			else
			  i := i + 1;
			end if; 
		end if; 
	end loop;

	-- ultimo pedaço
	if(ws > 0) then
		ws := 0;
		p_out('0 Tw');
	end if; 
	
	if(myBorder is not null and instr(myBorder,'B') > 0) then
	  if (phMax > 0) then
	    if (cumulativeHeight >= phMax) then
		  myB := myB || 'B';
		end if;
	  else
	    myB := myB || 'B';
	  end if;
	end if; 
	Cell(myPW,myH,substr(myS,j,i-j),myB,2,palign,pfill);
	cumulativeHeight := cumulativeHeight + myH;
	
    -- completa com célula vazia enquanto não alcança phMax
	if (phMax > 0) then
	    if ( cumulativeHeight < phMax ) then
		    -- trata a borda de baixo
			if(myBorder is not null and instr(myBorder,'B') > 0) then
				myB := myB || 'B';
			end if; 
	        Cell(myPW,phMax-cumulativeHeight,null,myB,2,palign,pfill);
	    end if;
	end if;

	x := lMargin;
    
    return nl;

exception 
  when others then
   error('MultiCell : '||sqlerrm);
end MultiCell;

----------------------------------------------------------------------------------------
-- phMax: altura máxima da MultiCell; 0 quando não se aplica
-- com ph nulo, a altura mínima e a entrelinha corrente
----------------------------------------------------------------------------------------
procedure MultiCell
  ( pwidth in number,
    pheight in number default 0,
    ptext in varchar2,
    pbrdr in varchar2 default '0',
    palignment in varchar2 default 'J',
    pfillin in number default 0,
    phMaximum in number default 0) is
    
   ln_ignore number;
begin
    ln_ignore := MultiCell  ( pw => pwidth, ph => pheight, ptxt => ptext, pborder => pbrdr,
                              palign => palignment, pfill => pfillin, phMax => phMaximum);
end multicell;

----------------------------------------------------------------------------------------
-- p_jpegImage : monta o objeto de imagem de um JPEG recebido como BLOB.
--
-- JPEG não tem chunks para percorrer como o PNG: o próprio arquivo já e o
-- stream que o PDF carrega, sob /DCTDecode. Do cabeçalho saem largura, altura,
-- precisão e o número de componentes, que e o que determina o espaço de cor.
----------------------------------------------------------------------------------------
function p_jpegImage(p_blob in blob, p_name in varchar2) return recImage is
  l_img  recImageBlob;
  l_info recImage;
begin
  if not parse_jpeg_header(p_blob, l_img) then
    raise_application_error(-20301, 'Invalid JPEG header in image: ' || p_name);
  end if;

  l_info.i   := 1;
  l_info.w   := l_img.width;
  l_info.h   := l_img.height;
  l_info.bpc := nvl(l_img.bit_depth, 8);
  l_info.f   := 'DCTDecode';

  -- color_type traz o número de componentes do SOF: 1 cinza, 3 RGB, 4 CMYK.
  if l_img.color_type = 1 then
    l_info.cs := 'DeviceGray';
  elsif l_img.color_type = 3 then
    l_info.cs := 'DeviceRGB';
  elsif l_img.color_type = 4 then
    l_info.cs := 'DeviceCMYK';
  else
    raise_application_error(-20303,
      'Unsupported JPEG component count (' || l_img.color_type || '): ' || p_name);
  end if;

  -- O BLOB precisa sobreviver até a hora de escrever o documento, então vai
  -- para um temporário do package, como faz o caminho do PNG.
  dbms_lob.createtemporary(imgBlob, true);
  dbms_lob.copy(imgBlob, p_blob, dbms_lob.getlength(p_blob), 1, 1);
  l_info.data := imgBlob;

  return l_info;
end p_jpegImage;

procedure image ( pFile in varchar2, 
		  		  pX in number, 
				  pY in number, 
				  pWidth in number default 0,
				  pHeight in number default 0,
				  pType in varchar2 default null,
				  pLink in varchar2 default null) is
				  
   myFile varchar2(2000) := pFile;
   myW number := pWidth;
   myH number := pHeight;
   info recImage;
begin
    -- Coloca uma imagem na página
	if ( not imageExists(myFile) ) then
		-- primeira vez desta imagem: lê o cabeçalho
		info := p_parseImage(myFile);
		info.i := nvl(images.count, 0) + 1;
		images(lower(myFile)) := info;
	else
		info := images(lower(myFile));
	end if;
	-- calcula largura e altura quando não vierem
	if(myW = 0 and myH = 0) then
		-- coloca a imagem a 72 dpi
		myW := info.w / k;
		myH := info.h / k;
	end if;
	if (myW = 0) then
		myW := myH * info.w / info.h;
    end if;
	if (myH = 0) then
		myH := myW * info.h / info.w;
	end if;
	p_out('q '||tochar(myW * k, 2)||' 0 0 '||tochar(myH * k, 2)||' '||tochar(pX * k, 2)||' '||tochar((h - ( pY + myH)) * k, 2)||' cm /I'||to_char(info.i)||' Do Q');
	if(pLink is not null) then
		Link(pX,pY,myW,myH,pLink);
	end if;
exception 
  when others then
   error('image : '||sqlerrm);
end image;

----------------------------------------------------------------------------------------
-- O Image() busca por URL, através do URIFactory, e isso exige ACL de rede
-- concedida ao schema. Quando a imagem já está numa tabela, num BFILE ou numa
-- variável, a ida até a rede não serve a nada e ainda pede uma permissão que
-- boa parte dos ambientes não da.
--
-- O formato e reconhecido pelos primeiros bytes do próprio arquivo, não por
-- extensão: assinatura PNG ou marcador SOI do JPEG. Qualquer outra coisa e
-- recusada com o código de formato não suportado, em vez de virar um objeto
-- de imagem que o leitor não desenha.
--
-- p_name e a chave do cache de imagens, que é indexado por nome. Um BLOB não
-- tem nome, então o chamador escolhe: nomes distintos para imagens distintas,
-- e o mesmo nome reaproveita o objeto já emitido no documento, em vez de
-- gravar os mesmos bytes outra vez.
----------------------------------------------------------------------------------------
procedure ImageFromBlob( p_blob  in blob,
                         p_name  in varchar2,
                         pX      in number,
                         pY      in number,
                         pWidth  in number default 0,
                         pHeight in number default 0,
                         pLink   in varchar2 default null) is
  myW  number := pWidth;
  myH  number := pHeight;
  info recImage;
  l_sig raw(8);
begin
  if p_blob is null or dbms_lob.getlength(p_blob) = 0 then
    raise_application_error(-20301, 'Empty image blob: ' || nvl(p_name, '(sem nome)'));
  end if;
  if p_name is null then
    raise_application_error(-20301,
      'ImageFromBlob requires a name: it is the key of the image cache');
  end if;

  if ( not imageExists(p_name) ) then
    l_sig := dbms_lob.substr(p_blob, 8, 1);
    if utl_raw.compare(l_sig, c_PNG_SIGNATURE) = 0 then
      info := p_parseImage(p_name, p_blob);
    elsif utl_raw.compare(utl_raw.substr(l_sig, 1, 2), c_JPEG_SOI) = 0 then
      info := p_jpegImage(p_blob, p_name);
    else
      raise_application_error(-20303,
        'Unsupported image format (only PNG and JPEG supported): ' || p_name);
    end if;
    info.i := nvl(images.count, 0) + 1;
    images(lower(p_name)) := info;
  else
    info := images(lower(p_name));
  end if;

  -- daqui para baixo e o mesmo posicionamento do Image()
  if (myW = 0 and myH = 0) then
    myW := info.w / k;
    myH := info.h / k;
  end if;
  if (myW = 0) then
    myW := myH * info.w / info.h;
  end if;
  if (myH = 0) then
    myH := myW * info.h / info.w;
  end if;

  p_out('q '||tochar(myW * k, 2)||' 0 0 '||tochar(myH * k, 2)||' '
        ||tochar(pX * k, 2)||' '||tochar((h - ( pY + myH)) * k, 2)
        ||' cm /I'||to_char(info.i)||' Do Q');
  if (pLink is not null) then
    Link(pX, pY, myW, myH, pLink);
  end if;
end ImageFromBlob;

-- O porte original trazia aqui um aviso solto: "THIS PROCEDURE HANGS UP".
-- Não se reproduz: o test_geracao_basica chama Write e a rodada passa. O
-- aviso ficou registrado em vez de apagado porque um "não mexa" sem prova
-- e pior que nada -- ele congela o código sem dizer o que temer.
procedure Write(pH varchar2,ptxt varchar2,plink varchar2 default null) is
   charSetWidth CharSet;
   myW number;     -- largura que resta da posição corrente, na unidade do chamador
   myWmax number;  -- remaining cellspace
   s bigtext;
   c word;
   nb pls_integer;
   sep pls_integer;
   i pls_integer;
   j pls_integer;
   l pls_integer;
   lsep pls_integer;
   lastl pls_integer;
begin
	-- escreve o texto corrido
	charSetWidth := CurrentFont.cw;
	myW := w - rMargin - x;
	myWmax := (myW - 2 * cMargin) * 1000 / FontSize;
	s := replace(ptxt, chr(13), '');
	nb := length(s);
	sep := -1;   -- no blank space encountered, position of last blank
  i := 1;      -- running position
  j := 1;      -- last remembered position , start for next output
	l := 0;      -- string length since last written
  lsep := 0;   -- position of last blank
  lastl := 0;  -- length till that blank
  -- percorre todos os caracteres
	while i <= nb  loop
		-- pega o próximo caractere
		c := substr(s, i, 1);
    
    -- quebra de linha pedida pelo texto
		if(c = chr(10)) then
			Cell(myW, pH, substr(s,j,i-j), 0, 1, '', 0, plink);   
      -- posicionado no início da linha nova
			i := i + 1;
			sep := -1;
			j := i;
			l := 0;
      myW := w - rMargin - x;
			myWmax := (myW - 2 * cMargin) * 1000 / FontSize;  -- whole line
		
    else 
			if c = ' ' then
				 sep := i;
         lsep := 0;
         lastl := l;
      else
         lsep := lsep + p_largura_do_car(charSetWidth, c);
			end if; 
			l := l + p_largura_do_car(charSetWidth, c);
			if l > myWmax then
				-- quebra de linha automática
				if sep = -1 then  -- forced
          Cell(myW, pH, substr(s,j,i-j+1), 0, 1, '', 0, plink);
					i := i + 1;
          j := i;
          l := 0;
				else  -- wrap at last blank
					Cell(myW, pH, substr(s,j,sep-j), 0, 1, '', 0, plink);
					i := sep + 1;
          j := i;
          sep := -1;
          l := lsep-(myWmax-lastl);  -- rest remaining space from previous line
                                     -- por que assim: herdado do porte, nunca esclarecido   
				end if;
        myW := w - rMargin - x;
				myWmax := (myW - 2 * cMargin) * 1000 / FontSize;
			else
				i := i + 1;
			end if;
		end if;
	end loop;
	-- ultimo pedaço
	if( i != j ) then
		 Cell((l+2*cMargin) / 1000 * FontSize, pH, substr(s,j), 0, 0, '', 0, plink);
  end if;
exception 
   when others then
      error('write : '||sqlerrm);
end write;

function OutputBlob return blob is
  v_doc blob;
  -- usadas em dbms_lob.convertToBlob logo abaixo; os avisos de "declarada e
  -- nunca usada" com estes nomes eram de ReturnBlob, não daqui
  v_in pls_integer;
  v_out pls_integer;
  v_lang pls_integer;
  v_warning pls_integer;
  v_len pls_integer;
begin
  -- Uso antes de Init: AddPage, SetPage e SetFont já recusavam com -20005.
  -- OutputBlob seguia em frente e devolvia um PDF vazio, sem apontar a causa.
  if not g_initialized then
    raise_application_error(-20005,
      'PL_FPDF not initialized. Call Init() first.');
  end if;

  -- fecha o documento, se ainda estiver aberto
  if state < 3 then
    ClosePDF();
  end if;

  -- cria o BLOB temporário
  dbms_lob.createtemporary(v_doc, false, dbms_lob.session);

  -- Descarrega o que restou no acumulador antes de converter para BLOB
  p_flush_doc_buf;

  if pdfDoc is not null and dbms_lob.getlength(pdfDoc) > 0 then
    v_in := 1;
    v_out := 1;
    v_lang := 0;
    v_warning := 0;
    v_len := dbms_lob.getlength(pdfDoc);
    dbms_lob.convertToBlob(v_doc, pdfDoc, v_len,
      v_in, v_out, dbms_lob.default_csid, v_lang, v_warning);
  end if;

  log_message(3, 'OutputBlob: Generated BLOB of ' || dbms_lob.getlength(v_doc) || ' bytes');

  return v_doc;
exception
  when others then
    -- erros do próprio package (-20000..-20999) já tem código e mensagem
    -- próprios; envolvê-los em -20100 escondia a causa, como o -20005 de
    -- 'não inicializado' que este mesmo handler engolia
    if sqlcode between -20999 and -20000 then
      raise;
    end if;
    log_message(1, 'Error in OutputBlob: ' || sqlerrm);
    error('OutputBlob: ' || sqlerrm);
    return null;
end OutputBlob;

procedure OutputFile(p_filename varchar2, p_directory varchar2 default 'PDF_DIR') is
  v_pdf_blob blob;
  v_file utl_file.file_type;
  v_buffer raw(32767);
  v_amount pls_integer := 32767;
  v_pos pls_integer := 1;
  v_blob_len pls_integer;
begin
  -- Get PDF as BLOB
  v_pdf_blob := OutputBlob();
  v_blob_len := dbms_lob.getlength(v_pdf_blob);

  log_message(3, 'OutputFile: Saving ' || v_blob_len || ' bytes to ' || p_filename ||
              ' in directory ' || p_directory);

  -- abre o arquivo para escrita
  begin
    v_file := utl_file.fopen(p_directory, p_filename, 'wb', 32767);
  exception
    when others then
      if sqlcode = -29280 then
        raise_application_error(-20401,
          'Invalid or non-existent directory: ' || p_directory);
      elsif sqlcode = -29283 then
        raise_application_error(-20402,
          'Permission denied accessing directory: ' || p_directory);
      else
        raise_application_error(-20403,
          'Error opening file: ' || sqlerrm);
      end if;
  end;

  -- grava o BLOB em pedaços
  begin
    while v_pos < v_blob_len loop
      v_amount := least(32767, v_blob_len - v_pos + 1);
      v_buffer := dbms_lob.substr(v_pdf_blob, v_amount, v_pos);
      utl_file.put_raw(v_file, v_buffer, true);
      v_pos := v_pos + v_amount;
    end loop;

    utl_file.fclose(v_file);

    log_message(3, 'OutputFile: Successfully saved ' || p_filename);
  exception
    when others then
      if utl_file.is_open(v_file) then
        utl_file.fclose(v_file);
      end if;
      log_message(1, 'Error writing file: ' || sqlerrm);
      raise_application_error(-20403, 'Error writing file: ' || sqlerrm);
  end;

  -- libera o BLOB temporário
  if dbms_lob.istemporary(v_pdf_blob) = 1 then
    dbms_lob.freetemporary(v_pdf_blob);
  end if;

exception
  when others then
    log_message(1, 'Error in OutputFile: ' || sqlerrm);
    error('OutputFile: ' || sqlerrm);
    raise;
end OutputFile;

procedure Output(pname varchar2 default null, pdest varchar2 default null) is
  myName word := pname;
  myDest word := pdest;
begin
  -- fecha o documento, se ainda estiver aberto
  if state < 3 then
    ClosePDF();
  end if;

  myDest := upper(myDest);

  -- o destino padrão e 'F' (File, arquivo)
  if myDest is null then
    if myName is null then
      myName := 'doc.pdf';
    end if;
    myDest := 'F';
  end if;

  -- só o destino 'F' (File, arquivo) e suportado
  if myDest = 'F' then
    if myName is null then
      raise_application_error(-20100,
        'Filename required for Output with pdest=''F''. Example: Output(''report.pdf'', ''F'')');
    end if;

    -- delega ao OutputFile
    OutputFile(myName, 'PDF_DIR');
    log_message(3, 'Output: Saved to file ' || myName);

  elsif myDest in ('I', 'D', 'S') then
    -- Estes modos mandavam os cabeçalhos HTTP por conta própria. Sem eles, a
    -- entrega passou a ser da aplicação — e esquecer o Content-Type produz um
    -- sintoma que não parece o que é: o navegador trata a resposta como HTML e
    -- mostra o FONTE do PDF na tela. Parece corrupção de caracteres, e o
    -- arquivo está perfeito. Por isso a mensagem aponta o cabeçalho, e não só
    -- a API substituta.
    raise_application_error(-20306,
      'Output mode ''' || myDest || ''' is no longer supported (OWA/HTP removed). ' ||
      'Use OutputBlob() to get the PDF as a BLOB, then deliver it yourself ' ||
      'with owa_util.mime_header(''application/pdf'', FALSE) and ' ||
      'wpg_docload.download_file() — without the Content-Type header the ' ||
      'browser may render the PDF source as a web page. Or use OutputFile() to ' ||
      'save to the filesystem.');

  else
    raise_application_error(-20100,
      'Invalid output destination: ' || myDest || '. Use ''F'' for file output, ' ||
      'or call OutputBlob()/OutputFile() directly.');
  end if;

exception
  when others then
    log_message(1, 'Error in Output: ' || sqlerrm);
    error('Output: ' || sqlerrm);
end Output;

function ReturnBlob(pname in varchar2 default null, pdest in varchar2 default null)
return blob is
myName word := pname;
myDest word := pdest;
v_doc blob; -- finally complete document
v_blob blob;
v_clob clob;
v_in pls_integer;
v_out pls_integer;
v_lang pls_integer;
v_warning pls_integer;
v_len pls_integer;
begin
dbms_lob.createtemporary(v_blob, false, dbms_lob.session);
dbms_lob.createtemporary(v_doc, false, dbms_lob.session);
-- entrega o PDF ao destino pedido
-- fecha o documento, se ainda estiver aberto
if state < 3 then
ClosePDF();
end if;
myDest := upper(myDest);
if(myDest is null) then
if(myName is null) then
myName := 'doc.pdf';
myDest := 'I';
else
myDest := 'D';
end if;
end if;

  -- Delega ao OutputBlob. O laço sobre a antiga tabela pdfDoc nunca chegou a
  -- ser usado, e o caminho de entrega ao navegador saiu com o OWA.
  return OutputBlob();
exception
  when others then
    log_message(1, 'Error in ReturnBlob: ' || sqlerrm);
    error('ReturnBlob: ' || sqlerrm);
    return null;
end ReturnBlob;
 
procedure CellRotated(
  p_width number,
  p_height number default 0,
  p_text varchar2 default '',
  p_border varchar2 default '0',
  p_ln number default 0,
  p_align varchar2 default '',
  p_fill number default 0,
  p_link varchar2 default '',
  p_rotation pls_integer default 0
) is
  l_angle number;
  l_x number;
  l_y number;
  l_cos number;
  l_sin number;
begin
  -- confere o giro
  if p_rotation not in (0, 90, 180, 270) then
    raise_application_error(-20110,
      'Invalid text rotation: ' || p_rotation || '. Must be 0, 90, 180, or 270 degrees.');
  end if;

  -- If no rotation, use legacy Cell implementation
  if p_rotation = 0 then
    Cell(p_width, p_height, p_text, p_border, p_ln, p_align, p_fill, p_link);
    return;
  end if;

  -- aplica a matriz de rotação
  l_x := x;
  l_y := y;
  l_angle := p_rotation * 3.14159265359 / 180;  -- Convert to radians
  l_cos := cos(l_angle);
  l_sin := sin(l_angle);

  -- guarda o estado gráfico e aplica a rotação combinada
  -- uma matriz só, girando em torno de (l_x, l_y)
  p_out('q');  -- Save graphics state
  p_out(tochar(l_cos, 5) || ' ' || tochar(l_sin, 5) || ' ' ||
        tochar(-l_sin, 5) || ' ' || tochar(l_cos, 5) || ' ' ||
        tochar(l_x * k * (1 - l_cos) + (h - l_y) * k * l_sin, 2) || ' ' ||
        tochar((h - l_y) * k * (1 - l_cos) - l_x * k * l_sin, 2) || ' cm');

  -- chama o Cell legado
  Cell(p_width, p_height, p_text, p_border, p_ln, p_align, p_fill, p_link);

  -- devolve o estado gráfico
  p_out('Q');

  log_message(4, 'CellRotated: text="' || substr(p_text, 1, 50) || '", rotation=' || p_rotation);

exception
  when others then
    log_message(1, 'Error in CellRotated: ' || sqlerrm);
    raise;
end CellRotated;

/*******************************************************************************
* WriteRotated: o Write com giro do texto.
*
* Só o giro de 0 grau funciona por inteiro: o Write legado calcula a posição
* por dentro, e essa conta não acompanha a rotação. Para girar de verdade use
* o CellRotated().
*******************************************************************************/
procedure WriteRotated(
  p_height number,
  p_text varchar2,
  p_link varchar2 default null,
  p_rotation pls_integer default 0
) is
begin
  -- confere o giro
  if p_rotation not in (0, 90, 180, 270) then
    raise_application_error(-20110,
      'Invalid text rotation: ' || p_rotation || '. Must be 0, 90, 180, or 270 degrees.');
  end if;

  -- por ora o Write só gira 0 grau
  -- para texto girado, use o CellRotated
  if p_rotation <> 0 then
    raise_application_error(-20111,
      'WriteRotated currently only supports 0° rotation. ' ||
      'Use CellRotated() for rotated text output.');
  end if;

  -- chama o Write legado
  Write(p_height, p_text, p_link);

  log_message(4, 'WriteRotated: text="' || substr(p_text, 1, 50) || '", rotation=' || p_rotation);

exception
  when others then
    log_message(1, 'Error in WriteRotated: ' || sqlerrm);
    raise;
end WriteRotated;

procedure SetDocumentConfig(p_config JSON_OBJECT_T) is
  l_keys JSON_KEY_LIST;
  l_key VARCHAR2(100);
  l_value VARCHAR2(4000);
begin
  -- configuração nula não e erro: nada a fazer
  if p_config is null then
    log_message(c_LOG_WARN, 'SetDocumentConfig: NULL config provided, ignoring');
    return;
  end if;

  log_message(c_LOG_INFO, 'SetDocumentConfig: Processing JSON configuration');

  l_keys := p_config.get_keys;

  -- percorre cada chave da configuração
  for i in 1..l_keys.count loop
    l_key := l_keys(i);

    begin
      case upper(l_key)
        -- metadados do documento
        when 'TITLE' then
          title := p_config.get_String(l_key);
          log_message(c_LOG_DEBUG, 'Set title: ' || title);

        when 'AUTHOR' then
          author := p_config.get_String(l_key);
          log_message(c_LOG_DEBUG, 'Set author: ' || author);

        when 'SUBJECT' then
          subject := p_config.get_String(l_key);
          log_message(c_LOG_DEBUG, 'Set subject: ' || subject);

        when 'KEYWORDS' then
          keywords := p_config.get_String(l_key);
          log_message(c_LOG_DEBUG, 'Set keywords: ' || keywords);

        when 'CREATOR' then
          creator := p_config.get_String(l_key);
          log_message(c_LOG_DEBUG, 'Set creator: ' || creator);

        -- configuração da página
        when 'ORIENTATION' then
          l_value := p_config.get_String(l_key);
          -- confere a orientação SEMPRE
          if upper(substr(l_value, 1, 1)) not in ('P', 'L') then
            raise_application_error(-20001,
              'Invalid orientation: ' || l_value || '. Must be P or L.');
          end if;
          -- decide conforme já estar inicializado ou não
          if not g_initialized then
            g_default_orientation := upper(substr(l_value, 1, 1));
          else
            -- já inicializado: a orientação padrão não muda mais
            log_message(c_LOG_WARN, 'Cannot change orientation after initialization');
          end if;
          log_message(c_LOG_DEBUG, 'Set orientation: ' || l_value);

        when 'UNIT' then
          l_value := lower(p_config.get_String(l_key));
          -- confere a unidade SEMPRE
          if l_value not in ('mm', 'cm', 'in', 'pt') then
            raise_application_error(-20002,
              'Invalid unit: ' || l_value || '. Must be mm, cm, in, or pt.');
          end if;
          -- a unidade só se define no Init()
          if not g_initialized then
            log_message(c_LOG_INFO, 'Unit will be set during Init() call');
          else
            log_message(c_LOG_WARN, 'Cannot change unit after initialization');
          end if;

        when 'FORMAT' then
          l_value := upper(p_config.get_String(l_key));
          if not g_initialized then
            g_default_format := get_page_format(l_value);
          end if;
          log_message(c_LOG_DEBUG, 'Set format: ' || l_value);

        -- configuração da fonte
        when 'FONTFAMILY' then
          l_value := p_config.get_String(l_key);
          if g_initialized then
            SetFont(l_value, fontstyle, fontsizePt);
          end if;
          log_message(c_LOG_DEBUG, 'Set font family: ' || l_value);

        when 'FONTSIZE' then
          if g_initialized then
            SetFont(FontFamily, fontstyle, p_config.get_Number(l_key));
          end if;
          log_message(c_LOG_DEBUG, 'Set font size: ' || p_config.get_Number(l_key));

        when 'FONTSTYLE' then
          l_value := p_config.get_String(l_key);
          if g_initialized then
            SetFont(FontFamily, l_value, fontsizePt);
          end if;
          log_message(c_LOG_DEBUG, 'Set font style: ' || l_value);

        -- configuração das margens
        when 'LEFTMARGIN' then
          SetLeftMargin(p_config.get_Number(l_key));
          log_message(c_LOG_DEBUG, 'Set left margin: ' || p_config.get_Number(l_key));

        when 'TOPMARGIN' then
          SetTopMargin(p_config.get_Number(l_key));
          log_message(c_LOG_DEBUG, 'Set top margin: ' || p_config.get_Number(l_key));

        when 'RIGHTMARGIN' then
          rMargin := p_config.get_Number(l_key);
          log_message(c_LOG_DEBUG, 'Set right margin: ' || p_config.get_Number(l_key));

        else
          log_message(c_LOG_WARN, 'Unknown configuration key: ' || l_key);
      end case;

    exception
      when others then
        log_message(c_LOG_ERROR, 'Error processing key "' || l_key || '": ' || sqlerrm);
        raise;
    end;
  end loop;

  log_message(c_LOG_INFO, 'SetDocumentConfig: Configuration applied successfully');

exception
  when others then
    log_message(c_LOG_ERROR, 'Error in SetDocumentConfig: ' || sqlerrm);
    raise;
end SetDocumentConfig;

function GetDocumentMetadata return JSON_OBJECT_T is
  l_metadata JSON_OBJECT_T;
  l_unit VARCHAR2(10);
begin
  l_metadata := JSON_OBJECT_T();

  -- dados do documento
  l_metadata.put('initialized', g_initialized);
  l_metadata.put('pageCount', g_current_page);

  -- metadados do documento
  if title is not null then
    l_metadata.put('title', title);
  end if;

  if author is not null then
    l_metadata.put('author', author);
  end if;

  if subject is not null then
    l_metadata.put('subject', subject);
  end if;

  if keywords is not null then
    l_metadata.put('keywords', keywords);
  end if;

  if creator is not null then
    l_metadata.put('creator', creator);
  end if;

  -- configuração da página
  l_metadata.put('orientation', case g_default_orientation
    when 'P' then 'Portrait'
    when 'L' then 'Landscape'
    else 'Unknown'
  end);

  -- deduz a unidade a partir do fator de escala
  if k = c_SCALE_PT then
    l_unit := 'pt';
  elsif k = c_SCALE_MM then
    l_unit := 'mm';
  elsif k = c_SCALE_CM then
    l_unit := 'cm';
  elsif k = c_SCALE_IN then
    l_unit := 'in';
  else
    l_unit := 'unknown';
  end if;
  l_metadata.put('unit', l_unit);

  -- tenta deduzir o formato a partir do formato padrão
  if g_formats_initialized and g_default_format.width is not null then
    -- compara com os formatos conhecidos
    if g_default_format.width = 210 and g_default_format.height = 297 then
      l_metadata.put('format', 'A4');
    elsif g_default_format.width = 216 and g_default_format.height = 279 then
      l_metadata.put('format', 'Letter');
    elsif g_default_format.width = 216 and g_default_format.height = 356 then
      l_metadata.put('format', 'Legal');
    elsif g_default_format.width = 297 and g_default_format.height = 420 then
      l_metadata.put('format', 'A3');
    elsif g_default_format.width = 148 and g_default_format.height = 210 then
      l_metadata.put('format', 'A5');
    else
      l_metadata.put('format', 'Custom');
      l_metadata.put('formatWidth', g_default_format.width);
      l_metadata.put('formatHeight', g_default_format.height);
    end if;
  end if;

  -- versão do PDF
  l_metadata.put('pdfVersion', c_PDF_VERSION);
  l_metadata.put('fpdfVersion', co_version);

  log_message(c_LOG_DEBUG, 'GetDocumentMetadata: Returned metadata for ' || g_current_page || ' pages');

  return l_metadata;

exception
  when others then
    log_message(c_LOG_ERROR, 'Error in GetDocumentMetadata: ' || sqlerrm);
    raise;
end GetDocumentMetadata;

--------------------------------------------------------------------------------
-- read_blob_chunk: um pedaço do BLOB como texto
--------------------------------------------------------------------------------
FUNCTION read_blob_chunk(
  p_blob BLOB,
  p_offset PLS_INTEGER,
  p_length PLS_INTEGER
) RETURN VARCHAR2 IS
  l_raw RAW(32767);
BEGIN
  l_raw := DBMS_LOB.SUBSTR(p_blob, LEAST(p_length, 32767), p_offset);
  RETURN UTL_RAW.CAST_TO_VARCHAR2(l_raw);
EXCEPTION
  WHEN OTHERS THEN
    RETURN NULL;
END read_blob_chunk;

--------------------------------------------------------------------------------
-- get_pdf_object: carrega um objeto pelo número
--------------------------------------------------------------------------------
FUNCTION get_pdf_object(p_obj_id PLS_INTEGER) RETURN CLOB IS
  l_offset PLS_INTEGER;
  l_obj_text VARCHAR2(32767);
  l_end_pos PLS_INTEGER;
  l_obj_content CLOB;
BEGIN
  -- olha o cache
  IF g_object_cache.EXISTS(p_obj_id) THEN
    RETURN g_object_cache(p_obj_id);
  END IF;

  -- Objeto de dentro de um object stream: não há offset no arquivo, o corpo
  -- já foi materializado na carga da xref.
  IF g_objstm_body.EXISTS(p_obj_id) THEN
    g_object_cache(p_obj_id) := g_objstm_body(p_obj_id);
    RETURN g_object_cache(p_obj_id);
  END IF;

  -- o objeto existe?
  IF NOT g_xref_table.EXISTS(p_obj_id) THEN
    raise_application_error(-20805, 'Object ' || p_obj_id || ' not in xref table');
  END IF;

  l_offset := g_xref_table(p_obj_id).offset;
  IF l_offset IS NULL THEN
    raise_application_error(-20847,
      'Objeto ' || p_obj_id || ' esta num object stream que nao foi carregado.');
  END IF;
  log_message(4, 'get_pdf_object(' || p_obj_id || '): offset=' || l_offset);

  -- lê o objeto
  l_obj_text := read_blob_chunk(g_loaded_pdf, l_offset + 1, 32767);
  log_message(4, 'get_pdf_object(' || p_obj_id || '): raw text (first 200)=' ||
              SUBSTR(l_obj_text, 1, 200));

  -- acha onde o objeto termina
  l_end_pos := INSTR(l_obj_text, 'endobj');

  IF l_end_pos = 0 THEN
    raise_application_error(-20806, 'endobj not found for object ' || p_obj_id);
  END IF;

  -- separa o conteúdo
  l_obj_content := SUBSTR(l_obj_text, 1, l_end_pos + 5);

  -- guarda no cache
  g_object_cache(p_obj_id) := l_obj_content;

  RETURN l_obj_content;
END get_pdf_object;

--------------------------------------------------------------------------------
-- parse_page_tree: a tabela de páginas vem do mesmo percurso que o
-- OutputModifiedPDF e o copiador usam (pdf_walk_pages): árvore aninhada em
-- qualquer profundidade, e /MediaBox, /CropBox, /Resources e /Rotate já
-- herdados (issue #28). Se esse leitor recusar o arquivo, fica a leitura
-- plana de antes, para não recusar no LoadPDF o que antes carregava.
--------------------------------------------------------------------------------
PROCEDURE parse_page_tree IS
  l_src pdf_source_rec;
  l_oid PLS_INTEGER;
  l_v   VARCHAR2(32767);
BEGIN
  g_page_info_table.DELETE;
  BEGIN
    l_src := pdf_src_load(g_loaded_pdf);
  EXCEPTION
    WHEN OTHERS THEN
      log_message(2, 'Arvore de paginas pela leitura plana: ' || SQLERRM);
      parse_page_tree_plana;
      RETURN;
  END;

  FOR i IN 1 .. l_src.pages.COUNT LOOP
    l_oid := l_src.pages(i);
    g_page_info_table(i).page_obj_id := l_oid;

    l_v := CASE WHEN l_src.media.EXISTS(l_oid) THEN TRIM(l_src.media(l_oid)) END;
    IF SUBSTR(l_v, 1, 1) = '[' AND LENGTH(l_v) <= 102 THEN
      g_page_info_table(i).media_box := TRIM(SUBSTR(l_v, 2, LENGTH(l_v) - 2));
    ELSE
      g_page_info_table(i).media_box := '0 0 612 792';   -- o padrão de antes
    END IF;

    l_v := CASE WHEN l_src.cropbox.EXISTS(l_oid) THEN TRIM(l_src.cropbox(l_oid)) END;
    IF SUBSTR(l_v, 1, 1) = '[' AND LENGTH(l_v) <= 102 THEN
      g_page_info_table(i).crop_box := TRIM(SUBSTR(l_v, 2, LENGTH(l_v) - 2));
    END IF;

    l_v := CASE WHEN l_src.rotate.EXISTS(l_oid) THEN TRIM(l_src.rotate(l_oid)) END;
    g_page_info_table(i).rotate :=
      CASE WHEN REGEXP_LIKE(l_v, '^-?[0-9]{1,5}$')
           THEN MOD(MOD(TO_NUMBER(l_v), 360) + 360, 360) ELSE 0 END;

    g_page_info_table(i).resources_id :=
      CASE WHEN l_src.resources.EXISTS(l_oid)
           THEN pdf_ref_id(TRIM(l_src.resources(l_oid))) END;
    g_page_info_table(i).contents_id :=
      pdf_ref_id(TRIM(pdf_dict_value(pdf_obj_body(l_src, l_oid), '/Contents')));
  END LOOP;

  log_message(3, 'Parsed page tree: ' || g_page_info_table.COUNT || ' pages');
END parse_page_tree;

--------------------------------------------------------------------------------
-- parse_page_tree_plana: a leitura de antes, só dos filhos diretos do /Pages
-- raiz; reserva para o arquivo que o pdf_src_load recusa
--------------------------------------------------------------------------------
PROCEDURE parse_page_tree_plana IS
  l_catalog CLOB;
  l_pages_id PLS_INTEGER;
  l_pages_obj CLOB;
  l_kids_array VARCHAR2(4000);
  l_page_obj_id PLS_INTEGER;
  l_page_num PLS_INTEGER := 1;
  l_pos PLS_INTEGER;
  l_end_pos PLS_INTEGER;
BEGIN
  g_page_info_table.DELETE;

  -- pega o catálogo
  l_catalog := get_pdf_object(g_root_obj_id);
  log_message(3, 'Catalog (Root=' || g_root_obj_id || '): ' || SUBSTR(l_catalog, 1, 300));

  -- o número do objeto /Pages, lido no nível de topo do catálogo
  l_pages_id := pdf_ref_id(pdf_dict_value(l_catalog, '/Pages'));

  IF l_pages_id IS NULL THEN
    log_message(1, 'Catalog object: ' || SUBSTR(l_catalog, 1, 500));
    raise_application_error(-20810, 'Pages not found in Catalog');
  END IF;

  -- guarda o /Pages: e de lá que vem o que a página herda
  g_pages_obj_id := l_pages_id;
  log_message(3, 'Pages object ID: ' || l_pages_id);

  -- pega o objeto /Pages
  l_pages_obj := get_pdf_object(l_pages_id);
  log_message(3, 'Pages object content (first 300 chars): ' || SUBSTR(l_pages_obj, 1, 300));

  -- lê o /Kids: /Kids [4 0 R 5 0 R 6 0 R], no nível de topo do /Pages
  l_kids_array := pdf_dict_value(l_pages_obj, '/Kids');
  IF SUBSTR(l_kids_array, 1, 1) = '[' THEN
    l_kids_array := SUBSTR(l_kids_array, 2, LENGTH(l_kids_array) - 2);
  ELSE
    l_kids_array := NULL;
  END IF;

  -- não achou: levanta erro
  IF l_kids_array IS NULL THEN
    log_message(1, 'ERROR: Kids array not found. Pages object content:');
    log_message(1, SUBSTR(l_pages_obj, 1, 500));
    log_message(1, 'Object length: ' || LENGTH(l_pages_obj));
    raise_application_error(-20811, 'Kids array not found in Pages object');
  END IF;

  log_message(3, 'Kids array extracted: ' || l_kids_array);

  -- lê cada referência de objeto de página
  l_pos := 1;
  LOOP
    -- o próximo número dentro do /Kids
    l_page_obj_id := TO_NUMBER(
      REGEXP_SUBSTR(l_kids_array, '([0-9]+)\s+0\s+R', 1, l_pos, NULL, 1)
    );

    EXIT WHEN l_page_obj_id IS NULL;

    -- guarda o número do objeto da página
    g_page_info_table(l_page_num).page_obj_id := l_page_obj_id;

    l_page_num := l_page_num + 1;
    l_pos := l_pos + 1;
  END LOOP;

  log_message(3, 'Parsed page tree: ' || g_page_info_table.COUNT || ' pages');
END parse_page_tree_plana;

--------------------------------------------------------------------------------
-- get_page_object_id: o número do objeto de uma página
--------------------------------------------------------------------------------
FUNCTION get_page_object_id(p_page_number PLS_INTEGER) RETURN PLS_INTEGER IS
BEGIN
  -- garante que a árvore de páginas já foi lida
  IF g_page_info_table.COUNT = 0 THEN
    parse_page_tree();
  END IF;

  -- confere o número da página
  IF p_page_number < 1 OR p_page_number > g_page_info_table.COUNT THEN
    raise_application_error(-20812,
      'Invalid page number: ' || p_page_number ||
      '. Valid range: 1-' || g_page_info_table.COUNT);
  END IF;

  RETURN g_page_info_table(p_page_number).page_obj_id;
END get_page_object_id;

--------------------------------------------------------------------------------
-- extract_page_info: os dados de uma página, com a herança já resolvida
--------------------------------------------------------------------------------
PROCEDURE extract_page_info(p_page_number PLS_INTEGER) IS
  l_page_obj_id PLS_INTEGER;
  l_page_obj CLOB;
  l_media_box VARCHAR2(100);
  l_rotate NUMBER;
  l_resources_id PLS_INTEGER;
  l_contents_id PLS_INTEGER;
BEGIN
  l_page_obj_id := get_page_object_id(p_page_number);

  -- já foi lido?
  IF g_page_info_table(p_page_number).media_box IS NOT NULL THEN
    RETURN;  -- Already parsed
  END IF;

  -- pega o objeto da página
  l_page_obj := get_pdf_object(l_page_obj_id);

  -- /MediaBox, /Rotate, /Resources e /Contents no nível de topo da página: a
  -- chave homônima de um dicionário aninhado não conta (issue #16)
  DECLARE
    l_v VARCHAR2(32767);
  BEGIN
    l_v := pdf_dict_value(l_page_obj, '/MediaBox');
    IF SUBSTR(l_v, 1, 1) = '[' THEN
      l_media_box := TRIM(SUBSTR(l_v, 2, LENGTH(l_v) - 2));
    END IF;

    l_v := TRIM(pdf_dict_value(l_page_obj, '/Rotate'));
    IF REGEXP_LIKE(l_v, '^[0-9]{1,5}$') THEN
      l_rotate := TO_NUMBER(l_v);
    END IF;

    l_resources_id := pdf_ref_id(pdf_dict_value(l_page_obj, '/Resources'));
    l_contents_id  := pdf_ref_id(pdf_dict_value(l_page_obj, '/Contents'));
  END;

  -- sem /MediaBox na página, procura no /Pages pai: e herdado
  IF l_media_box IS NULL AND g_pages_obj_id IS NOT NULL THEN
    DECLARE
      l_v VARCHAR2(32767);
    BEGIN
      l_v := pdf_dict_value(get_pdf_object(g_pages_obj_id), '/MediaBox');
      IF SUBSTR(l_v, 1, 1) = '[' THEN
        l_media_box := TRIM(SUBSTR(l_v, 2, LENGTH(l_v) - 2));
        log_message(3, 'MediaBox inherited from parent Pages: ' || l_media_box);
      END IF;
    END;
  END IF;

  -- sem /MediaBox em lugar nenhum, assume Letter
  IF l_media_box IS NULL THEN
    l_media_box := '0 0 612 792';
    log_message(3, 'MediaBox defaulting to Letter size: ' || l_media_box);
  END IF;

  IF l_rotate IS NULL THEN
    l_rotate := 0;  -- Default: no rotation
  END IF;

  -- guarda o que foi lido
  g_page_info_table(p_page_number).media_box := l_media_box;
  g_page_info_table(p_page_number).rotate := l_rotate;
  g_page_info_table(p_page_number).resources_id := l_resources_id;
  g_page_info_table(p_page_number).contents_id := l_contents_id;

  log_message(3, 'Extracted page ' || p_page_number || ' info: MediaBox=' || l_media_box);
END extract_page_info;
function GetPageInfo(p_page_number pls_integer default null) return JSON_OBJECT_T is
  l_page_info JSON_OBJECT_T;
  l_page_num pls_integer;
  l_unit VARCHAR2(10);
begin
  l_page_info := JSON_OBJECT_T();

  -- If a PDF is loaded (Phase 4 parser mode), return loaded PDF page info
  IF g_loaded_pdf IS NOT NULL AND DBMS_LOB.GETLENGTH(g_loaded_pdf) > 0 THEN
    l_page_num := NVL(p_page_number, 1);

    -- confere o número da página for loaded PDF
    IF l_page_num < 1 OR l_page_num > g_loaded_page_count THEN
      raise_application_error(-20812,
        'Invalid page number: ' || l_page_num || '. Valid range: 1-' || g_loaded_page_count);
    END IF;

    -- lê os dados da página, se ainda não foram
    extract_page_info(l_page_num);

    -- monta o JSON de resposta
    l_page_info.put('pageNumber', l_page_num);
    l_page_info.put('pageObjectId', g_page_info_table(l_page_num).page_obj_id);
    l_page_info.put('mediaBox', g_page_info_table(l_page_num).media_box);
    l_page_info.put('rotation', NVL(g_page_info_table(l_page_num).rotate, 0));
    l_page_info.put('resourcesObjectId', g_page_info_table(l_page_num).resources_id);
    l_page_info.put('contentsObjectId', g_page_info_table(l_page_num).contents_id);

    log_message(c_LOG_DEBUG, 'GetPageInfo: Returned loaded PDF info for page ' || l_page_num);
    RETURN l_page_info;
  END IF;

  -- em geração: devolve os dados da página que está sendo montada
  -- decide de que pagina se esta falando
  if p_page_number is null then
    l_page_num := g_current_page;
  else
    l_page_num := p_page_number;
  end if;

  -- confere o número da página
  if l_page_num < 1 or l_page_num > g_current_page then
    raise_application_error(-20106,
      'Invalid page number: ' || l_page_num || '. Must be between 1 and ' || g_current_page);
  end if;

  -- a página existe na coleção?
  if not g_pages.exists(l_page_num) then
    raise_application_error(-20106,
      'Page ' || l_page_num || ' not found in page collection');
  end if;

  -- número da página
  l_page_info.put('number', l_page_num);

  -- formato da página
  l_page_info.put('width', g_pages(l_page_num).format.width);
  l_page_info.put('height', g_pages(l_page_num).format.height);

  -- orientação
  l_page_info.put('orientation', case g_pages(l_page_num).orientation
    when 'P' then 'Portrait'
    when 'L' then 'Landscape'
    else 'Unknown'
  end);

  -- giro
  l_page_info.put('rotation', g_pages(l_page_num).rotation);

  -- nome do formato, quando for um dos padrões
  if g_pages(l_page_num).format.width = 210 and g_pages(l_page_num).format.height = 297 then
    l_page_info.put('format', 'A4');
  elsif g_pages(l_page_num).format.width = 216 and g_pages(l_page_num).format.height = 279 then
    l_page_info.put('format', 'Letter');
  elsif g_pages(l_page_num).format.width = 216 and g_pages(l_page_num).format.height = 356 then
    l_page_info.put('format', 'Legal');
  elsif g_pages(l_page_num).format.width = 297 and g_pages(l_page_num).format.height = 420 then
    l_page_info.put('format', 'A3');
  elsif g_pages(l_page_num).format.width = 148 and g_pages(l_page_num).format.height = 210 then
    l_page_info.put('format', 'A5');
  else
    l_page_info.put('format', 'Custom');
  end if;

  -- unidade
  if k = c_SCALE_PT then
    l_unit := 'pt';
  elsif k = c_SCALE_MM then
    l_unit := 'mm';
  elsif k = c_SCALE_CM then
    l_unit := 'cm';
  elsif k = c_SCALE_IN then
    l_unit := 'in';
  else
    l_unit := 'unknown';
  end if;
  l_page_info.put('unit', l_unit);

  log_message(c_LOG_DEBUG, 'GetPageInfo: Returned info for page ' || l_page_num);

  return l_page_info;

exception
  when others then
    log_message(c_LOG_ERROR, 'Error in GetPageInfo: ' || sqlerrm);
    raise;
end GetPageInfo;
procedure AddQRCode(
  p_x number,
  p_y number,
  p_size number,
  p_data varchar2,
  p_format varchar2 default 'TEXT',
  p_error_correction varchar2 default 'M'
) is
  -- A construção da matriz mora em PL_FPDF_UTIL.qr_matriz: lá não se desenha
  -- nada, e o que sai e uma matriz de 0 e 1. Aqui só se pinta o quadradinho.
  l_mat  PL_FPDF_UTIL.tqr;
  l_n    pls_integer;
  l_ver  pls_integer;
  l_mask pls_integer;
  l_mod  number;
begin
  if p_size is null or p_size <= 0 then
    raise_application_error(-20871, 'AddQRCode: tamanho deve ser maior que zero.');
  end if;

  -- p_format não altera a codificação (todo conteúdo vai em modo byte); serve
  -- para documentar a intenção e e registrado no log.
  PL_FPDF_UTIL.qr_matriz(p_data, p_error_correction, l_mat, l_n, l_ver, l_mask);

  -- desenha: um retângulo preenchido por módulo escuro
  l_mod := p_size / l_n;
  SetFillColor(0, 0, 0);
  for r in 0..l_n-1 loop
    for c in 0..l_n-1 loop
      if l_mat(r * l_n + c) = 1 then
        Rect(p_x + c * l_mod, p_y + r * l_mod, l_mod, l_mod, 'F');
      end if;
    end loop;
  end loop;

  log_message(c_LOG_INFO,
    'QR Code ' || upper(nvl(p_format,'TEXT')) || ' v' || l_ver ||
    ' mascara ' || l_mask || ' (' || l_n || 'x' || l_n || ' modulos) em (' ||
    p_x || ',' || p_y || ')');
exception
  when others then
    log_message(c_LOG_ERROR, 'Erro ao gerar QR Code: ' || sqlerrm);
    raise;
end AddQRCode;
procedure AddBarcode(
  p_x number,
  p_y number,
  p_width number,
  p_height number,
  p_code varchar2,
  p_type varchar2 default 'CODE128',
  p_show_text boolean default true
) is
  l_type varchar2(20) := upper(trim(nvl(p_type, 'CODE128')));
  l_mods varchar2(32767);
  l_n    pls_integer;
  l_mw   number;
  l_ini  pls_integer;
  l_i    pls_integer;
  l_old_family word;
  l_old_style  word;
  l_old_size   number;
begin
  if p_code is null then
    raise_application_error(-20880, 'AddBarcode: codigo vazio.');
  end if;
  if nvl(p_width, 0) <= 0 or nvl(p_height, 0) <= 0 then
    raise_application_error(-20881, 'AddBarcode: largura e altura devem ser positivas.');
  end if;

  -- o padrão vem pronto do utilitário; aqui só se desenha
  l_mods := PL_FPDF_UTIL.bc_padrao(p_code, l_type);

  l_n  := length(l_mods);
  l_mw := p_width / l_n;

  SetFillColor(0, 0, 0);
  -- agrupa módulos escuros consecutivos num único retângulo
  l_i := 1;
  while l_i <= l_n loop
    if substr(l_mods, l_i, 1) = '1' then
      l_ini := l_i;
      while l_i <= l_n and substr(l_mods, l_i, 1) = '1' loop
        l_i := l_i + 1;
      end loop;
      Rect(p_x + (l_ini - 1) * l_mw, p_y, (l_i - l_ini) * l_mw, p_height, 'F');
    else
      l_i := l_i + 1;
    end if;
  end loop;

  if p_show_text then
    l_old_family := FontFamily;
    l_old_style  := FontStyle;
    l_old_size   := FontSizePt;
    SetFont('Arial', '', 8);
    Text(p_x, p_y + p_height + 3, p_code);
    if l_old_family is not null then
      SetFont(l_old_family, l_old_style, l_old_size);
    end if;
  end if;

  log_message(c_LOG_INFO,
    'Codigo de barras ' || l_type || ' (' || l_n || ' modulos) em (' ||
    p_x || ',' || p_y || ')');
exception
  when others then
    log_message(c_LOG_ERROR, 'Erro ao gerar codigo de barras: ' || sqlerrm);
    raise;
end AddBarcode;

--------------------------------------------------------------------------------
-- Leitura de PDF: rotinas de apoio e o núcleo
--------------------------------------------------------------------------------

/*******************************************************************************
 * Rotinas de apoio a leitura de PDF
 ******************************************************************************/

--------------------------------------------------------------------------------
-- extract_number_after_pattern: o numero que vem logo depois de um padrão
--------------------------------------------------------------------------------
FUNCTION extract_number_after_pattern(
  p_text VARCHAR2,
  p_pattern VARCHAR2
) RETURN PLS_INTEGER IS
  l_pos PLS_INTEGER;
  l_num_str VARCHAR2(20);
BEGIN
  l_pos := INSTR(p_text, p_pattern);

  IF l_pos = 0 THEN
    RETURN NULL;
  END IF;

  -- pega os dígitos depois do padrão
  l_num_str := REGEXP_SUBSTR(
    SUBSTR(p_text, l_pos + LENGTH(p_pattern)),
    '^\s*([0-9]+)',
    1, 1, NULL, 1
  );

  RETURN TO_NUMBER(l_num_str);
EXCEPTION
  WHEN OTHERS THEN
    RETURN NULL;
END extract_number_after_pattern;

/*******************************************************************************
 * Leitura de PDF: interpretação básica
 ******************************************************************************/

--------------------------------------------------------------------------------
-- parse_pdf_header: a versão declarada no cabeçalho do arquivo
--------------------------------------------------------------------------------
FUNCTION parse_pdf_header(p_pdf BLOB) RETURN VARCHAR2 IS
  l_header VARCHAR2(50);
  l_pos PLS_INTEGER;
  l_version VARCHAR2(10);
BEGIN
  l_header := read_blob_chunk(p_pdf, 1, 50);

  -- confere o cabeçalho %PDF-
  IF NOT l_header LIKE '%PDF-%' THEN
    raise_application_error(-20801,
      'Invalid PDF header. Expected %PDF-x.x, got: ' || SUBSTR(l_header, 1, 20));
  END IF;

  -- a versão: "1.7" de "%PDF-1.7"
  -- INSTR/SUBSTR em vez de REGEXP: o REGEXP_SUBSTR falha em algumas versões
  l_pos := INSTR(l_header, '%PDF-');
  IF l_pos > 0 THEN
    l_version := SUBSTR(l_header, l_pos + 5, 3);  -- Extract "1.7" after "%PDF-"
    -- confere o formato da versão (digito.digito)
    IF SUBSTR(l_version, 1, 1) BETWEEN '0' AND '9'
       AND SUBSTR(l_version, 2, 1) = '.'
       AND SUBSTR(l_version, 3, 1) BETWEEN '0' AND '9' THEN
      RETURN l_version;
    END IF;
  END IF;

  -- sem conseguir ler, devolve a versão padrão
  RETURN '1.4';
END parse_pdf_header;

--------------------------------------------------------------------------------
-- find_startxref: onde o arquivo diz que a xref começa
--------------------------------------------------------------------------------
FUNCTION find_startxref(p_pdf BLOB) RETURN PLS_INTEGER IS
  l_file_size PLS_INTEGER;
  l_tail VARCHAR2(2048);
  l_offset PLS_INTEGER;
BEGIN
  l_file_size := DBMS_LOB.GETLENGTH(p_pdf);

  -- lê os últimos 2 KB do arquivo
  l_tail := read_blob_chunk(p_pdf, GREATEST(1, l_file_size - 2047), 2048);

  -- o numero que vem depois de "startxref"
  l_offset := extract_number_after_pattern(l_tail, 'startxref');

  IF l_offset IS NULL THEN
    raise_application_error(-20802, 'startxref not found in PDF');
  END IF;

  RETURN l_offset;
END find_startxref;

--------------------------------------------------------------------------------
-- parse_xref_table: lê a tabela xref, em texto ou em stream
--------------------------------------------------------------------------------
PROCEDURE parse_xref_table(p_pdf BLOB, p_xref_offset PLS_INTEGER) IS
  l_xref_section VARCHAR2(32767);
  l_line VARCHAR2(100);
  l_obj_start PLS_INTEGER;
  l_obj_count PLS_INTEGER;
  l_obj_id PLS_INTEGER;
  l_offset PLS_INTEGER;
  l_generation PLS_INTEGER;
  l_flag CHAR(1);
  l_pos PLS_INTEGER := 1;
  l_line_end PLS_INTEGER;
  l_actual_offset PLS_INTEGER := p_xref_offset;
  l_search_chunk VARCHAR2(32767);
  l_xref_pos PLS_INTEGER;
BEGIN
  g_xref_table.DELETE;
  g_objstm_body.DELETE;

  -- lê a xref no offset anunciado
  l_xref_section := read_blob_chunk(p_pdf, p_xref_offset + 1, 32767);

  -- PDF 1.5+: o que startxref aponta não e a tabela de texto, e um objeto
  -- /Type /XRef comprimido. Este parser — o antigo, que lê UMA subseção e não
  -- segue /Prev — não tem como ler isso. Quem sabe e o pdf_src_load, que já
  -- percorre a cadeia inteira, entende o híbrido e materializa os objetos de
  -- dentro dos object streams. Delegar evita uma segunda implementação do mesmo
  -- formato, que e como as duas acabariam divergindo.
  IF l_xref_section IS NULL OR NOT l_xref_section LIKE 'xref%' THEN
    DECLARE
      l_src pdf_source_rec;
    BEGIN
      l_src := pdf_src_load(p_pdf);
      g_xref_table  := l_src.xref;
      g_objstm_body := l_src.objstm;
      log_message(3, 'xref em stream: ' || g_xref_table.COUNT
                     || ' objetos, ' || g_objstm_body.COUNT
                     || ' vindos de object stream');
      RETURN;
    EXCEPTION
      WHEN OTHERS THEN
        -- Malformado de verdade sobe: a mensagem diz o que está errado, e
        -- deixar cair no caminho antigo trocaria isso por 'Invalid xref table'.
        IF SQLCODE IN (-20843, -20847, -20848) THEN
          RAISE;
        END IF;
        -- Não era xref em stream (startxref errado, arquivo truncado): segue
        -- para a busca do 'xref' logo abaixo, que e o que existia antes.
        g_xref_table.DELETE;
        g_objstm_body.DELETE;
        log_message(3, 'nao e xref em stream (' || SQLERRM
                       || '); tentando achar a tabela classica');
    END;
  END IF;

  -- não estando ali, procura em volta
  IF l_xref_section IS NULL OR NOT l_xref_section LIKE 'xref%' THEN
    -- procura 'xref' de trás para frente, a partir do fim do arquivo
    DECLARE
      l_file_size PLS_INTEGER := DBMS_LOB.GETLENGTH(p_pdf);
      l_search_start PLS_INTEGER;
      l_chunk_size PLS_INTEGER := LEAST(l_file_size, 32767);
    BEGIN
      l_search_start := GREATEST(1, l_file_size - l_chunk_size + 1);
      l_search_chunk := read_blob_chunk(p_pdf, l_search_start, l_chunk_size);

      -- a última ocorrência de 'xref' seguida de fim de linha
      l_xref_pos := 0;
      DECLARE
        l_tmp PLS_INTEGER;
      BEGIN
        l_tmp := INSTR(l_search_chunk, 'xref' || CHR(10));
        WHILE l_tmp > 0 LOOP
          -- garante que e o 'xref' sozinho, é não o fim de 'startxref'
          IF l_tmp = 1 OR SUBSTR(l_search_chunk, l_tmp - 1, 1) = CHR(10) THEN
            l_xref_pos := l_tmp;
          END IF;
          l_tmp := INSTR(l_search_chunk, 'xref' || CHR(10), l_tmp + 1);
        END LOOP;
      END;

      IF l_xref_pos > 0 THEN
        l_actual_offset := l_search_start + l_xref_pos - 2; -- passa para base 0
        l_xref_section := read_blob_chunk(p_pdf, l_actual_offset + 1, 32767);
        -- corrige o offset global para o parse_trailer partir do lugar certo
        g_xref_offset := l_actual_offset;
        log_message(2, 'xref found at offset ' || l_actual_offset ||
                       ' (startxref said ' || p_xref_offset || ')');
      END IF;
    END;

    IF l_xref_section IS NULL OR NOT l_xref_section LIKE 'xref%' THEN
      raise_application_error(-20803, 'Invalid xref table at offset ' || p_xref_offset);
    END IF;
  END IF;

  -- A seção xref clássica cabe na janela?
  --
  -- read_blob_chunk entrega no máximo 32767 bytes e TRUNCA calado. Cada
  -- entrada ocupa 20 bytes, então acima de ~1638 objetos o resto da tabela
  -- sumia: os objetos que faltavam nunca entravam no g_xref_table, e o erro
  -- que chegava ao chamador era '-20804 Root object not found in trailer' —
  -- que manda procurar defeito no Catalog de um PDF intacto.
  --
  -- A guarda fica AQUI, e não junto de cada leitura, porque este e o ponto
  -- onde os dois caminhos (offset do startxref e busca para trás) convergem
  -- com a seção já em mãos. A primeira tentativa de conserto ficou só no
  -- caminho de busca, que num PDF bem formado nunca e alcançado — e o teste
  -- de regressão continuou falhando com o mesmo -20804.
  --
  -- Num arquivo bem formado o 'trailer' vem logo depois da tabela. Não
  -- encontrá-lo, havendo mais bytes no arquivo do que a janela leu, só pode
  -- ser truncamento.
  IF INSTR(l_xref_section, 'trailer') = 0
     AND DBMS_LOB.GETLENGTH(p_pdf) - l_actual_offset > 32767 THEN
    raise_application_error(-20841,
      'Secao xref classica em ' || l_actual_offset || ': o trailer nao cabe ' ||
      'nos 32767 bytes que se le de uma vez (mais de ~1638 entradas, ' ||
      (DBMS_LOB.GETLENGTH(p_pdf) - l_actual_offset) || ' bytes ate o fim do ' ||
      'arquivo). Este PDF nao e suportado pela leitura de xref classica.');
  END IF;

  -- normaliza o fim de linha: tira o CR, fica só o LF
  l_xref_section := REPLACE(l_xref_section, CHR(13), '');

  -- pula a linha "xref"
  l_pos := INSTR(l_xref_section, CHR(10)) + 1;

  -- a segunda linha e o cabeçalho da subseção: "0 N", com N objetos
  l_line_end := INSTR(l_xref_section, CHR(10), l_pos);
  l_line := TRIM(SUBSTR(l_xref_section, l_pos, l_line_end - l_pos));
  l_obj_start := TO_NUMBER(REGEXP_SUBSTR(l_line, '^[0-9]+'));
  l_obj_count := TO_NUMBER(REGEXP_SUBSTR(l_line, '[0-9]+$'));
  l_pos := l_line_end + 1;

  -- percorre as entradas
  l_obj_id := l_obj_start;

  FOR idx IN 1..l_obj_count LOOP
    EXIT WHEN l_pos > LENGTH(l_xref_section);

    l_line_end := INSTR(l_xref_section, CHR(10), l_pos);
    IF l_line_end = 0 THEN
      l_line_end := LENGTH(l_xref_section) + 1;
    END IF;

    l_line := SUBSTR(l_xref_section, l_pos, l_line_end - l_pos);
    EXIT WHEN l_line LIKE 'trailer%';

    -- formato: "NNNNNNNNNN GGGGG f/n"
    -- exemplo: "0000000015 00000 n"
    IF LENGTH(l_line) >= 18 THEN
      l_offset := TO_NUMBER(TRIM(SUBSTR(l_line, 1, 10)));
      l_generation := TO_NUMBER(TRIM(SUBSTR(l_line, 12, 5)));
      l_flag := SUBSTR(l_line, 18, 1);

      -- guarda só os objetos em uso ('n')
      IF l_flag = 'n' THEN
        g_xref_table(l_obj_id).offset := l_offset;
        g_xref_table(l_obj_id).generation := l_generation;
        g_xref_table(l_obj_id).in_use := TRUE;
      END IF;
    END IF;

    l_obj_id := l_obj_id + 1;
    l_pos := l_line_end + 1;
  END LOOP;

  log_message(3, 'Parsed xref table: ' || g_xref_table.COUNT || ' objects');
END parse_xref_table;

--------------------------------------------------------------------------------
-- parse_trailer: lê o trailer e guarda /Root e /Info
--------------------------------------------------------------------------------
PROCEDURE parse_trailer(p_pdf BLOB, p_xref_offset PLS_INTEGER) IS
  l_trailer VARCHAR2(4000);
  l_root_id PLS_INTEGER;
BEGIN
  -- lê o trailer, que vem depois da xref
  l_trailer := read_blob_chunk(p_pdf, p_xref_offset + 1, 4000);

  -- lê o número do /Root, no nível de topo do trailer (ou do dicionário da
  -- xref em stream): o primeiro '<<' do trecho é o dele
  l_root_id := pdf_ref_id(pdf_dict_value(l_trailer, '/Root'));

  IF l_root_id IS NULL THEN
    raise_application_error(-20804, 'Root object not found in trailer');
  END IF;

  g_root_obj_id := l_root_id;

  -- PDF cifrado: este leitor interpreta a estrutura, mas não decifra os
  -- streams. Seguir adiante dava, no OutputModifiedPDF, páginas EM BRANCO e
  -- nenhum erro -- medido no 26ai com AES-256 e RC4-128. A chave /Encrypt fica
  -- no trailer, ou no dicionário da xref em stream, e os dois estão neste
  -- trecho. A chave casa inteira e só no nível de topo: /EncryptMetadata, que
  -- mora dentro do dicionário de cifra, não conta.
  IF pdf_key_pos(l_trailer, '/Encrypt') > 0 THEN
    raise_application_error(-20867,
      'PDF is encrypted: call DecryptPDF with the password before loading it. '
      || 'LoadPDF reads the structure but does not decrypt the content, and the '
      || 'pages would come out blank.');
  END IF;

  log_message(3, 'Trailer parsed: Root=' || g_root_obj_id);
END parse_trailer;

--------------------------------------------------------------------------------
-- count_pages: quantas páginas o PDF tem
--------------------------------------------------------------------------------
FUNCTION count_pages RETURN PLS_INTEGER IS
  l_catalog CLOB;
  l_pages_id PLS_INTEGER;
  l_pages_obj CLOB;
  l_count PLS_INTEGER;
BEGIN
  -- 1. pega o catálogo
  l_catalog := get_pdf_object(g_root_obj_id);

  -- 2. lê o número do /Pages, no nível de topo do catálogo
  l_pages_id := pdf_ref_id(pdf_dict_value(l_catalog, '/Pages'));

  IF l_pages_id IS NULL THEN
    raise_application_error(-20807, 'Pages not found in Catalog');
  END IF;

  -- 3. pega o objeto /Pages
  l_pages_obj := get_pdf_object(l_pages_id);

  -- 4. lê o /Count, no nível de topo do /Pages
  l_count := CASE WHEN REGEXP_LIKE(TRIM(pdf_dict_value(l_pages_obj, '/Count')),
                                   '^[0-9]{1,9}$')
                  THEN TO_NUMBER(TRIM(pdf_dict_value(l_pages_obj, '/Count'))) END;

  IF l_count IS NULL THEN
    raise_application_error(-20808, 'Count not found in Pages object');
  END IF;

  RETURN l_count;
END count_pages;

/*******************************************************************************
 * Rotinas públicas de leitura e manipulação de PDF
 ******************************************************************************/

--------------------------------------------------------------------------------
-- pdf_descartar_pedidos: esquece o que foi pedido sobre o PDF carregado
--
-- Marca d'água, overlays, carimbo de status, páginas removidas e o indicador
-- de modificado são do documento em que foram pedidos. LoadPDF e ClearPDFCache
-- chamam isto; até a issue #26 só o ClearPDFCache chamava, e o documento
-- seguinte saía com a marca d'água e as remoções do anterior. As rotações
-- moram na árvore de páginas, que o parse_page_tree refaz a cada carga.
--------------------------------------------------------------------------------
PROCEDURE pdf_descartar_pedidos IS
BEGIN
  g_removed_pages.DELETE;
  g_watermarks.DELETE;
  g_overlays.DELETE;
  g_sts.DELETE;
  g_watermark_count := 0;
  g_overlay_count := 0;
  g_pdf_modified := FALSE;
END pdf_descartar_pedidos;

PROCEDURE LoadPDF(p_pdf_blob BLOB) IS
BEGIN
  log_message(3, 'Loading PDF...');

  -- confere
  IF p_pdf_blob IS NULL OR DBMS_LOB.GETLENGTH(p_pdf_blob) < 100 THEN
    raise_application_error(-20800, 'Invalid PDF: NULL or too small');
  END IF;

  -- limpa o estado anterior, inclusive o que foi pedido sobre o PDF anterior
  g_loaded_pdf := p_pdf_blob;
  g_object_cache.DELETE;
  g_xref_table.DELETE;
  pdf_descartar_pedidos;

  -- lê o cabeçalho
  g_pdf_version := parse_pdf_header(p_pdf_blob);
  log_message(3, 'PDF version: ' || g_pdf_version);

  -- acha a xref
  g_xref_offset := find_startxref(p_pdf_blob);
  log_message(3, 'startxref value: ' || g_xref_offset);

  -- lê a xref; pode corrigir g_xref_offset se o startxref estiver errado
  parse_xref_table(p_pdf_blob, g_xref_offset);

  -- lê o trailer, procurando a partir da posição real da xref
  parse_trailer(p_pdf_blob, g_xref_offset);

  -- conta as páginas
  g_loaded_page_count := count_pages();

  -- lê a árvore de páginas
  parse_page_tree();

  log_message(2, 'PDF loaded successfully: ' || g_loaded_page_count || ' pages, version ' || g_pdf_version);

EXCEPTION
  WHEN OTHERS THEN
    log_message(1, 'Error loading PDF: ' || SQLERRM);
    -- Recusado por estar cifrado: nada fica meio carregado. Sem isto, o BLOB
    -- recusado continuava em g_loaded_pdf, com a contagem de páginas do
    -- documento ANTERIOR, e a chamada seguinte trabalhava sobre essa mistura.
    IF SQLCODE = -20867 THEN
      ClearPDFCache;
    END IF;
    RAISE;
END LoadPDF;

FUNCTION GetPageCount RETURN PLS_INTEGER IS
BEGIN
  IF g_loaded_pdf IS NULL THEN
    raise_application_error(-20809, 'No PDF loaded. Call LoadPDF() first.');
  END IF;

  RETURN g_loaded_page_count;
END GetPageCount;

FUNCTION GetPDFInfo RETURN JSON_OBJECT_T IS
  l_info JSON_OBJECT_T := JSON_OBJECT_T();
BEGIN
  IF g_loaded_pdf IS NULL THEN
    raise_application_error(-20809, 'No PDF loaded. Call LoadPDF() first.');
  END IF;

  l_info.put('version', g_pdf_version);
  l_info.put('pageCount', g_loaded_page_count);
  l_info.put('fileSize', DBMS_LOB.GETLENGTH(g_loaded_pdf));
  l_info.put('objectCount', g_xref_table.COUNT);
  l_info.put('rootObjectId', g_root_obj_id);

  RETURN l_info;
END GetPDFInfo;

PROCEDURE RotatePage(p_page_number PLS_INTEGER, p_rotation NUMBER) IS
  l_valid_rotations VARCHAR2(20) := '0,90,180,270';
BEGIN
  IF g_loaded_pdf IS NULL THEN
    raise_application_error(-20809, 'No PDF loaded. Call LoadPDF() first.');
  END IF;

  -- confere o valor do giro
  IF INSTR(l_valid_rotations, TO_CHAR(p_rotation)) = 0 THEN
    raise_application_error(-20813,
      'Invalid rotation: ' || p_rotation || '. Valid values: 0, 90, 180, 270');
  END IF;

  -- lê os dados da página, se ainda não foram
  extract_page_info(p_page_number);

  -- atualiza o giro no cache
  g_page_info_table(p_page_number).rotate := p_rotation;
  g_page_info_table(p_page_number).rotate_pedido := p_rotation;

  log_message(3, 'Page ' || p_page_number || ' rotation set to ' || p_rotation || ' degrees');

  -- Mark PDF as modified
  g_pdf_modified := TRUE;
END RotatePage;

PROCEDURE RemovePage(p_page_number PLS_INTEGER) IS
BEGIN
  IF g_loaded_pdf IS NULL THEN
    raise_application_error(-20809, 'No PDF loaded. Call LoadPDF() first.');
  END IF;

  -- confere o número da página
  IF p_page_number < 1 OR p_page_number > g_loaded_page_count THEN
    raise_application_error(-20812,
      'Invalid page number: ' || p_page_number ||
      '. Valid range: 1-' || g_loaded_page_count);
  END IF;

  -- já estava marcada para remoção?
  IF g_removed_pages.EXISTS(p_page_number) AND g_removed_pages(p_page_number) THEN
    raise_application_error(-20814,
      'Page ' || p_page_number || ' is already marked for removal');
  END IF;

  -- Mark page as removed
  g_removed_pages(p_page_number) := TRUE;
  g_pdf_modified := TRUE;

  log_message(3, 'Page ' || p_page_number || ' marked for removal');
END RemovePage;

FUNCTION GetActivePageCount RETURN PLS_INTEGER IS
  l_count PLS_INTEGER := 0;
BEGIN
  IF g_loaded_pdf IS NULL THEN
    raise_application_error(-20809, 'No PDF loaded. Call LoadPDF() first.');
  END IF;

  -- conta as páginas que não foram marcadas para remoção
  FOR i IN 1..g_loaded_page_count LOOP
    IF NOT (g_removed_pages.EXISTS(i) AND g_removed_pages(i)) THEN
      l_count := l_count + 1;
    END IF;
  END LOOP;

  RETURN l_count;
END GetActivePageCount;

FUNCTION IsPageRemoved(p_page_number PLS_INTEGER) RETURN BOOLEAN IS
BEGIN
  IF g_removed_pages.EXISTS(p_page_number) THEN
    RETURN g_removed_pages(p_page_number);
  END IF;
  RETURN FALSE;
END IsPageRemoved;

FUNCTION IsPDFModified RETURN BOOLEAN IS
BEGIN
  RETURN g_pdf_modified;
END IsPDFModified;

--------------------------------------------------------------------------------
-- split_string: parte um texto pelo separador e devolve a coleção
-- substitui o apex_string.split: esta base não depende do APEX
--------------------------------------------------------------------------------
FUNCTION split_string(
  p_string VARCHAR2,
  p_delimiter VARCHAR2 DEFAULT ','
) RETURN tv4000 IS
  l_result tv4000;
  l_str VARCHAR2(4000);
  l_idx PLS_INTEGER := 1;
  l_delim_pos PLS_INTEGER;
BEGIN
  IF p_string IS NULL THEN
    RETURN l_result;
  END IF;

  l_str := p_string;

  LOOP
    l_delim_pos := INSTR(l_str, p_delimiter);

    IF l_delim_pos > 0 THEN
      l_result(l_idx) := SUBSTR(l_str, 1, l_delim_pos - 1);
      l_str := SUBSTR(l_str, l_delim_pos + LENGTH(p_delimiter));
      l_idx := l_idx + 1;
    ELSE
      l_result(l_idx) := l_str;
      EXIT;
    END IF;
  END LOOP;

  RETURN l_result;
END split_string;

--------------------------------------------------------------------------------
-- parse_page_range: interpreta a faixa de páginas e diz quais valem
--------------------------------------------------------------------------------
FUNCTION parse_page_range(
  p_range VARCHAR2,
  p_total_pages PLS_INTEGER
) RETURN VARCHAR2 IS
  l_result VARCHAR2(4000);
  l_range VARCHAR2(100);
  l_parts tv4000;
  l_item VARCHAR2(50);
  l_from PLS_INTEGER;
  l_to PLS_INTEGER;
  l_dash_pos PLS_INTEGER;
BEGIN
  l_range := UPPER(TRIM(p_range));

  -- trata o 'ALL'
  IF l_range = 'ALL' THEN
    FOR i IN 1..p_total_pages LOOP
      l_result := l_result || i || ',';
    END LOOP;
    RETURN RTRIM(l_result, ',');
  END IF;

  -- aceita lista '1,3,5' e faixas '1-5,7,9-12'
  l_parts := split_string(l_range, ',');

  FOR i IN 1..l_parts.COUNT LOOP
    l_item := TRIM(l_parts(i));
    l_dash_pos := INSTR(l_item, '-');

    IF l_dash_pos > 0 THEN
      -- faixa: '1-5'
      l_from := TO_NUMBER(SUBSTR(l_item, 1, l_dash_pos - 1));
      l_to := TO_NUMBER(SUBSTR(l_item, l_dash_pos + 1));

      -- confere a faixa
      IF l_from < 1 OR l_to > p_total_pages OR l_from > l_to THEN
        raise_application_error(-20815,
          'Invalid page range: ' || l_item || '. Valid pages: 1-' || p_total_pages);
      END IF;

      -- acrescenta todas as páginas da faixa
      FOR j IN l_from..l_to LOOP
        l_result := l_result || j || ',';
      END LOOP;
    ELSE
      -- página única: '3'
      l_from := TO_NUMBER(l_item);

      IF l_from < 1 OR l_from > p_total_pages THEN
        raise_application_error(-20815,
          'Invalid page number: ' || l_from || '. Valid pages: 1-' || p_total_pages);
      END IF;

      l_result := l_result || l_from || ',';
    END IF;
  END LOOP;

  RETURN RTRIM(l_result, ',');
EXCEPTION
  WHEN VALUE_ERROR THEN
    raise_application_error(-20815,
      'Invalid page range format: ' || p_range);
END parse_page_range;

--------------------------------------------------------------------------------
-- is_page_in_range: a pagina esta na faixa já interpretada?
--------------------------------------------------------------------------------
FUNCTION is_page_in_range(
  p_page_number PLS_INTEGER,
  p_parsed_range VARCHAR2
) RETURN BOOLEAN IS
  l_page_str VARCHAR2(20);
BEGIN
  l_page_str := ',' || p_parsed_range || ',';
  RETURN INSTR(l_page_str, ',' || p_page_number || ',') > 0;
END is_page_in_range;

PROCEDURE AddWatermark(
  p_text VARCHAR2,
  p_opacity NUMBER DEFAULT 0.3,
  p_rotation NUMBER DEFAULT 45,
  p_pages VARCHAR2 DEFAULT 'ALL',
  p_font VARCHAR2 DEFAULT 'Helvetica',
  p_size NUMBER DEFAULT 48,
  p_color VARCHAR2 DEFAULT 'gray'
) IS
  l_watermark watermark_rec;
  l_parsed_range VARCHAR2(4000);
BEGIN
  IF g_loaded_pdf IS NULL THEN
    raise_application_error(-20809, 'No PDF loaded. Call LoadPDF() first.');
  END IF;

  -- confere os argumentos
  IF p_text IS NULL OR LENGTH(TRIM(p_text)) = 0 THEN
    raise_application_error(-20816, 'Watermark text cannot be empty');
  END IF;

  IF p_opacity < 0 OR p_opacity > 1 THEN
    raise_application_error(-20817,
      'Opacity must be between 0 and 1. Got: ' || p_opacity);
  END IF;

  IF p_rotation NOT IN (0, 45, 90, 135, 180, 225, 270, 315) THEN
    raise_application_error(-20818,
      'Rotation must be 0, 45, 90, 135, 180, 225, 270, or 315 degrees');
  END IF;

  -- interpreta a faixa de páginas
  l_parsed_range := parse_page_range(p_pages, g_loaded_page_count);

  -- monta o registro da marca d'água
  g_watermark_count := g_watermark_count + 1;
  l_watermark.text := p_text;
  l_watermark.opacity := p_opacity;
  l_watermark.rotation := p_rotation;
  l_watermark.page_range := l_parsed_range;
  l_watermark.font_name := p_font;
  l_watermark.font_size := p_size;
  l_watermark.color := p_color;

  -- guarda a marca d'água
  g_watermarks(g_watermark_count) := l_watermark;

  -- Mark PDF as modified
  g_pdf_modified := TRUE;

  log_message(3, 'Watermark added: "' || p_text || '" on pages: ' || p_pages);
END AddWatermark;

FUNCTION GetWatermarks RETURN JSON_ARRAY_T IS
  l_result JSON_ARRAY_T := JSON_ARRAY_T();
  l_watermark JSON_OBJECT_T;
  l_idx PLS_INTEGER;
BEGIN
  IF g_loaded_pdf IS NULL THEN
    raise_application_error(-20809, 'No PDF loaded. Call LoadPDF() first.');
  END IF;

  -- monta o array JSON das marcas d'água
  l_idx := g_watermarks.FIRST;
  WHILE l_idx IS NOT NULL LOOP
    l_watermark := JSON_OBJECT_T();
    l_watermark.put('id', l_idx);
    l_watermark.put('text', g_watermarks(l_idx).text);
    l_watermark.put('opacity', g_watermarks(l_idx).opacity);
    l_watermark.put('rotation', g_watermarks(l_idx).rotation);
    l_watermark.put('pageRange', g_watermarks(l_idx).page_range);
    l_watermark.put('font', g_watermarks(l_idx).font_name);
    l_watermark.put('fontSize', g_watermarks(l_idx).font_size);
    l_watermark.put('color', g_watermarks(l_idx).color);

    l_result.append(l_watermark);
    l_idx := g_watermarks.NEXT(l_idx);
  END LOOP;

  RETURN l_result;
END GetWatermarks;

--------------------------------------------------------------------------------
-- OutputModifiedPDF: gera o PDF com as alterações aplicadas
--
-- Usa o copiador de objetos: as páginas mantidas chegam intactas (conteúdo,
-- fontes, imagens, anotações), sem re-renderizacao. Aplica remoção de páginas
-- (RemovePage) e rotação (RotatePage).
--
-- Marcas d'água e overlays são desenhados no fluxo de conteúdo: cada pagina que
-- os tem ganha um objeto de stream com os operadores e um /Resources próprio.
-- Quem monta os operadores são as rotinas ovl_*, logo abaixo. Validado contra
-- o MuPDF, que redesenha a página e mostra a sobreposição no lugar certo.
--------------------------------------------------------------------------------
FUNCTION OutputModifiedPDF RETURN BLOB IS
  l_srcs   pdf_source_list;
  l_sel    tpi2;
  l_sel1   tpi;
  l_result BLOB;
  l_oid    PLS_INTEGER;
  l_kept   PLS_INTEGER := 0;
  l_ops    VARCHAR2(32767);
  l_gs     VARCHAR2(4000);
  l_fontes VARCHAR2(4000);
  l_vistos tbool;                  -- opacidades já declaradas nesta página
  TYPE tbool_v IS TABLE OF BOOLEAN INDEX BY VARCHAR2(20);
  l_fontes_vistas tbool_v;         -- fontes já declaradas nesta página
  l_larg   NUMBER;
  l_alt    NUMBER;
  l_idx    PLS_INTEGER;
  l_chave  VARCHAR2(50);
  l_r      NUMBER;
  l_g      NUMBER;
  l_b      NUMBER;

  -- Converte a cor pedida em RGB de 0 a 1. AddWatermark aceita nome ('gray'),
  -- OverlayText aceita hexadecimal ('FF0000'); os dois passam por aqui.
  -- O buffer acompanha o parâmetro. Era VARCHAR2(10), e uma cor de 11
  -- caracteres ('lightsteelblue', qualquer nome que o chamador invente)
  -- estourava ORA-06502 NA DECLARAÇÃO — antes do CASE, que trataria o
  -- desconhecido caindo no padrão. Derrubava o OutputModifiedPDF inteiro.
  PROCEDURE cor(p_cor IN VARCHAR2, p_pad IN NUMBER DEFAULT 0.5) IS
    l_h VARCHAR2(32767) := UPPER(TRIM(p_cor));
  BEGIN
    l_r := p_pad; l_g := p_pad; l_b := p_pad;
    CASE l_h
      WHEN 'BLACK'  THEN l_r := 0;   l_g := 0;   l_b := 0;
      WHEN 'GRAY'   THEN l_r := 0.5; l_g := 0.5; l_b := 0.5;
      WHEN 'GREY'   THEN l_r := 0.5; l_g := 0.5; l_b := 0.5;
      WHEN 'RED'    THEN l_r := 1;   l_g := 0;   l_b := 0;
      WHEN 'GREEN'  THEN l_r := 0;   l_g := 0.5; l_b := 0;
      WHEN 'BLUE'   THEN l_r := 0;   l_g := 0;   l_b := 1;
      ELSE
        IF REGEXP_LIKE(l_h, '^[0-9A-F]{6}$') THEN
          l_r := TO_NUMBER(SUBSTR(l_h, 1, 2), 'XX') / 255;
          l_g := TO_NUMBER(SUBSTR(l_h, 3, 2), 'XX') / 255;
          l_b := TO_NUMBER(SUBSTR(l_h, 5, 2), 'XX') / 255;
        END IF;
    END CASE;
  END cor;

  -- Largura e altura a partir do /MediaBox.
  --
  -- Não usa get_page_dimensions de propósito: aquela faz TO_NUMBER sem
  -- co_nls_num — numa sessão com vírgula decimal, '595.28' rebentaria — e toma
  -- os elementos 3 e 4 como se a caixa começasse sempre em 0 0, o que não vale
  -- para PDFs com caixa deslocada.
  PROCEDURE medidas(p_mb IN VARCHAR2) IS
    l_p tv4000;
    -- 'TM9' só existe no TO_CHAR: no TO_NUMBER ele levanta ORA-01722, o
    -- WHEN OTHERS devolvia NULL e TODA página caía no Letter de baixo — a
    -- marca d'água de uma página A4 saía 8,4 pt à direita e 25 pt abaixo do
    -- centro (issue #25). O tonumber do package lê o ponto decimal em qualquer NLS.
    FUNCTION n(p IN VARCHAR2) RETURN NUMBER IS
    BEGIN
      RETURN tonumber(TRIM(p));
    EXCEPTION
      WHEN OTHERS THEN RETURN NULL;
    END;
  BEGIN
    l_larg := 612; l_alt := 792;                     -- Letter, como ultimo caso
    l_p := split_string(TRIM(REGEXP_REPLACE(
             REPLACE(REPLACE(NVL(p_mb, ''), '['), ']'), '\s+', ' ')), ' ');
    IF l_p.COUNT >= 4 AND n(l_p(1)) IS NOT NULL AND n(l_p(3)) IS NOT NULL THEN
      l_larg := ABS(n(l_p(3)) - n(l_p(1)));
      l_alt  := ABS(n(l_p(4)) - n(l_p(2)));
    END IF;
    IF NVL(l_larg, 0) <= 0 THEN l_larg := 612; END IF;
    IF NVL(l_alt, 0)  <= 0 THEN l_alt  := 792; END IF;
  END medidas;

  -- Cada opacidade distinta vira um /ExtGState próprio; sem isso o carimbo
  -- opaco herdaria a transparência da marca d'água desenhada antes dele.
  PROCEDURE usar_opacidade(p_opac IN NUMBER) IS
    l_k PLS_INTEGER := ROUND(LEAST(GREATEST(NVL(p_opac, 1), 0), 1) * 100);
  BEGIN
    IF NOT l_vistos.EXISTS(l_k) THEN
      l_vistos(l_k) := TRUE;
      l_gs := l_gs || ' ' || ovl_gs_entrada(p_opac);
    END IF;
  END usar_opacidade;

  -- O /Font da página declara só as fontes que a página realmente usa. Declarar
  -- as seis combinações sempre funcionaria, mas encheria o /Resources de fontes
  -- mortas em todo documento com um carimbo.
  PROCEDURE usar_fonte(p_fonte IN VARCHAR2, p_bold IN BOOLEAN) IS
    l_n VARCHAR2(20) := ovl_fonte_nome(p_fonte, p_bold);
  BEGIN
    IF NOT l_fontes_vistas.EXISTS(l_n) THEN
      l_fontes_vistas(l_n) := TRUE;
      l_fontes := l_fontes || ' ' || ovl_fonte_entrada(p_fonte, p_bold);
    END IF;
  END usar_fonte;
BEGIN
  IF g_loaded_pdf IS NULL THEN
    raise_application_error(-20809, 'No PDF loaded. Call LoadPDF() first.');
  END IF;

  IF NOT g_pdf_modified THEN
    raise_application_error(-20819,
      'PDF has not been modified. No changes to output.');
  END IF;

  log_message(2, 'Generating modified PDF...');

  l_srcs(1) := pdf_src_load(g_loaded_pdf);

  IF l_srcs(1).pages.COUNT != g_loaded_page_count THEN
    log_message(3, 'Recontagem de paginas: ' || l_srcs(1).pages.COUNT ||
                ' (cache: ' || g_loaded_page_count || ')');
  END IF;

  -- páginas mantidas, na ordem original
  FOR i IN 1 .. l_srcs(1).pages.COUNT LOOP
    IF NOT IsPageRemoved(i) THEN
      l_kept := l_kept + 1;
      l_sel1(l_kept) := i;
    END IF;
  END LOOP;

  IF l_kept = 0 THEN
    raise_application_error(-20820,
      'Cannot generate PDF: All pages have been removed');
  END IF;
  l_sel(1) := l_sel1;

  -- rotações pedidas por RotatePage
  FOR i IN 1 .. l_srcs(1).pages.COUNT LOOP
    -- só a pedida: a que o GetPageInfo leu não se impõe (issue #28)
    IF g_page_info_table.EXISTS(i) AND g_page_info_table(i).rotate_pedido IS NOT NULL THEN
      l_oid := l_srcs(1).pages(i);
      l_srcs(1).rot_force(l_oid) :=
        TO_CHAR(MOD(g_page_info_table(i).rotate_pedido, 360), 'TM9', co_nls_num);
    END IF;
  END LOOP;

  -- ── marcas d'água e overlays ───────────────────────────────────────────────
  -- Os operadores são montados por página e entregues ao pdf_assemble, que cria
  -- o objeto do fluxo e o /Resources próprio da página.
  FOR i IN 1 .. l_srcs(1).pages.COUNT LOOP
    IF NOT IsPageRemoved(i) THEN
      l_oid := l_srcs(1).pages(i);
      l_ops := NULL;
      l_gs  := NULL;
      l_fontes := NULL;
      l_vistos.DELETE;
      l_fontes_vistas.DELETE;
      medidas(CASE WHEN l_srcs(1).media.EXISTS(l_oid)
                   THEN l_srcs(1).media(l_oid) END);

      l_idx := g_watermarks.FIRST;
      WHILE l_idx IS NOT NULL LOOP
        IF is_page_in_range(i, g_watermarks(l_idx).page_range) THEN
          cor(g_watermarks(l_idx).color, 0.5);
          usar_opacidade(g_watermarks(l_idx).opacity);
          l_ops := l_ops || ovl_marca_dagua(
                     g_watermarks(l_idx).text, l_larg, l_alt,
                     NVL(g_watermarks(l_idx).rotation, 45),
                     NVL(g_watermarks(l_idx).font_size, 48),
                     NVL(g_watermarks(l_idx).opacity, 0.3), l_r, l_g, l_b);
          usar_fonte('Helvetica', FALSE);   -- a marca d'água sai sempre nela
        END IF;
        l_idx := g_watermarks.NEXT(l_idx);
      END LOOP;

      -- zOrder: quem tem valor maior fica POR CIMA, e no PDF isso significa
      -- ser desenhado por ULTIMO. Antes a ordem era a da tabela indexada por
      -- VARCHAR2, ou seja, alfabética pelo id gerado — o zOrder era aceito e
      -- ignorado. Ordenação por inserção: são poucos overlays por página.
      DECLARE
        l_ord tv32k;
        l_tmp VARCHAR2(50);
      BEGIN
        l_chave := g_overlays.FIRST;
        WHILE l_chave IS NOT NULL LOOP
          IF g_overlays(l_chave).page_number = i THEN
            l_ord(l_ord.COUNT + 1) := l_chave;
          END IF;
          l_chave := g_overlays.NEXT(l_chave);
        END LOOP;
        FOR a IN 1 .. l_ord.COUNT - 1 LOOP
          FOR b IN 1 .. l_ord.COUNT - a LOOP
            IF NVL(g_overlays(l_ord(b)).z_order, 100)
               > NVL(g_overlays(l_ord(b + 1)).z_order, 100) THEN
              l_tmp := l_ord(b);
              l_ord(b) := l_ord(b + 1);
              l_ord(b + 1) := l_tmp;
            END IF;
          END LOOP;
        END LOOP;

        FOR k IN 1 .. l_ord.COUNT LOOP
          l_chave := l_ord(k);
          usar_opacidade(g_overlays(l_chave).opacity);
          IF g_overlays(l_chave).overlay_type = 'TEXT' THEN
            cor(g_overlays(l_chave).color, 0);
            l_ops := l_ops || ovl_texto(
                       g_overlays(l_chave).x, g_overlays(l_chave).y,
                       -- content e CLOB: SUBSTRB nele da ORA-22998 num banco
                       -- com charset multibyte (AL32UTF8, o caso normal).
                       -- DBMS_LOB.SUBSTR trabalha em caracteres e devolve
                       -- VARCHAR2, que e o que os operadores precisam.
                       DBMS_LOB.SUBSTR(g_overlays(l_chave).content, 3000, 1),
                       NVL(g_overlays(l_chave).font_size, 12),
                       NVL(g_overlays(l_chave).rotation, 0),
                       NVL(g_overlays(l_chave).opacity, 1), l_r, l_g, l_b,
                       g_overlays(l_chave).font_name,
                       NVL(g_overlays(l_chave).bold, FALSE),
                       g_overlays(l_chave).align,
                       g_overlays(l_chave).width);
            usar_fonte(g_overlays(l_chave).font_name,
                       NVL(g_overlays(l_chave).bold, FALSE));
          ELSE
            DECLARE
              l_i    PLS_INTEGER := NVL(l_srcs(1).ovl_img_dic.LAST, 0) + 1;
              l_dic  VARCHAR2(32767);
              l_dat  BLOB;
              l_mdic VARCHAR2(32767);
              l_mdat BLOB;
              l_pw   NUMBER;
              l_ph   NUMBER;
              l_w    NUMBER := g_overlays(l_chave).width;
              l_h    NUMBER := g_overlays(l_chave).height;
            BEGIN
              DBMS_LOB.CREATETEMPORARY(l_dat, TRUE);
              ovl_img_xobject(g_overlays(l_chave).image_blob,
                              l_dic, l_dat, l_pw, l_ph, l_mdic, l_mdat);

              -- Sem largura/altura vale o tamanho em pixels a 72 dpi; com uma
              -- só, a outra sai da proporção — desenhar 100x100 fixo, como
              -- fazia o gerador antigo, deformava qualquer imagem.
              IF l_w IS NULL AND l_h IS NULL THEN
                l_w := l_pw; l_h := l_ph;
              ELSIF l_w IS NULL THEN
                l_w := l_h * l_pw / GREATEST(l_ph, 1);
              ELSIF l_h IS NULL THEN
                l_h := l_w * l_ph / GREATEST(l_pw, 1);
              ELSIF NVL(g_overlays(l_chave).maintain_aspect, FALSE) THEN
                -- cabe na caixa pedida sem distorcer
                DECLARE
                  l_f NUMBER := LEAST(l_w / GREATEST(l_pw, 1),
                                      l_h / GREATEST(l_ph, 1));
                BEGIN
                  l_w := l_pw * l_f; l_h := l_ph * l_f;
                END;
              END IF;

              l_srcs(1).ovl_img_dic(l_i) := l_dic;
              l_srcs(1).ovl_img_dat(l_i) := l_dat;
              l_srcs(1).ovl_img_pag(l_i) := l_oid;
              IF l_mdic IS NOT NULL THEN
                l_srcs(1).ovl_msk_dic(l_i) := l_mdic;
                l_srcs(1).ovl_msk_dat(l_i) := l_mdat;
              END IF;
              l_ops := l_ops || ovl_imagem(
                         g_overlays(l_chave).x, g_overlays(l_chave).y,
                         l_w, l_h, 'ImgPLFPDF' || l_i,
                         NVL(g_overlays(l_chave).rotation, 0),
                         NVL(g_overlays(l_chave).opacity, 1));
            END;
          END IF;
        END LOOP;
      END;

      -- Carimbo de status (HU-11): por cima de tudo, na orientação de leitura.
      -- O /Rotate que vale é o que o arquivo final terá: o do RotatePage, se
      -- houver, senão o herdado da árvore de páginas.
      DECLARE
        l_rot  NUMBER;
        l_txt  VARCHAR2(100);
        l_opcs tn;
      BEGIN
        l_idx := g_sts.FIRST;
        WHILE l_idx IS NOT NULL LOOP
          IF is_page_in_range(i, g_sts(l_idx).paginas) THEN
            l_txt := CASE WHEN l_srcs(1).rot_force.EXISTS(l_oid)
                          THEN l_srcs(1).rot_force(l_oid)
                          WHEN l_srcs(1).rotate.EXISTS(l_oid)
                          THEN l_srcs(1).rotate(l_oid) END;
            -- /Rotate é inteiro múltiplo de 90 pela especificação; o que não
            -- for número conta como 0, como o leitor faria
            l_rot := TO_NUMBER(REGEXP_SUBSTR(l_txt, '-?[0-9]+'));
            sts_acrescentar(l_ops, sts_desenho(g_sts(l_idx), NULL, NULL,
                              NVL(l_rot, 0), l_larg, l_alt,
                              ovl_fonte_nome('Helvetica', TRUE),
                              ovl_fonte_nome('Helvetica', FALSE)));
            usar_fonte('Helvetica', TRUE);
            usar_fonte('Helvetica', FALSE);
            l_opcs := sts_opacidades(g_sts(l_idx));
            FOR o IN 1 .. l_opcs.COUNT LOOP
              usar_opacidade(l_opcs(o));
            END LOOP;
          END IF;
          l_idx := g_sts.NEXT(l_idx);
        END LOOP;
      END;

      IF l_ops IS NOT NULL THEN
        l_srcs(1).ovl_ops(l_oid) := l_ops;
        l_srcs(1).ovl_res(l_oid) := ovl_recursos_texto(l_gs, l_fontes);
      END IF;
    END IF;
  END LOOP;

  log_message(3, 'Active pages: ' || l_kept || ' of ' || l_srcs(1).pages.COUNT);

  -- o documento modificado é o mesmo documento: título, autor e datas ficam
  l_result := pdf_assemble(l_srcs, l_sel, 1);

  log_message(2, 'Modified PDF generated: ' || DBMS_LOB.GETLENGTH(l_result) || ' bytes');
  RETURN l_result;
EXCEPTION
  WHEN OTHERS THEN
    log_message(1, 'Error generating modified PDF: ' || SQLERRM);
    RAISE;
END OutputModifiedPDF;

/*******************************************************************************
* FlateDecode: descomprime um stream /FlateDecode do PDF
*
* Pública porque é util por si — quem tem um stream comprimido de qualquer
* origem consegue lê-lo — e porque torna o inflate testavel sem gancho de
* teste na API.
*******************************************************************************/
FUNCTION FlateDecode(
  p_stream    IN BLOB,
  p_max_bytes IN PLS_INTEGER DEFAULT 8388608
) RETURN BLOB IS
  l_out BLOB;
BEGIN
  DBMS_LOB.CREATETEMPORARY(l_out, TRUE);
  PL_FPDF_UTIL.inflate(p_stream, l_out, p_max_bytes);
  RETURN l_out;
EXCEPTION
  WHEN OTHERS THEN
    IF l_out IS NOT NULL THEN
      BEGIN DBMS_LOB.FREETEMPORARY(l_out); EXCEPTION WHEN OTHERS THEN NULL; END;
    END IF;
    RAISE;
END FlateDecode;

--------------------------------------------------------------------------------
-- FlateEncode: o outro lado do FlateDecode
--
-- Chega aqui um BLOB e sai um fluxo zlib que qualquer leitor de PDF aceita.
-- Quem faz o trabalho e PL_FPDF_UTIL.deflate, junto do inflate; esta e só a porta.
--------------------------------------------------------------------------------
FUNCTION FlateEncode(
  p_data IN BLOB
) RETURN BLOB IS
  l_saida BLOB;
  l_ent   BLOB := p_data;
  l_vazio BOOLEAN := p_data IS NULL;
BEGIN
  -- NVL(p_data, EMPTY_BLOB()) NÃO compila: o NVL do PL/SQL não tem sobrecarga
  -- para LOB (PLS-00306). Entrada nula vira um LOB temporário vazio na mão.
  IF l_vazio THEN
    DBMS_LOB.CREATETEMPORARY(l_ent, TRUE);
  END IF;
  DBMS_LOB.CREATETEMPORARY(l_saida, TRUE);
  PL_FPDF_UTIL.deflate(l_ent, l_saida);
  IF l_vazio THEN
    DBMS_LOB.FREETEMPORARY(l_ent);
  END IF;
  RETURN l_saida;
END FlateEncode;

PROCEDURE ClearPDFCache IS
BEGIN
  g_loaded_pdf := NULL;
  g_object_cache.DELETE;
  g_xref_table.DELETE;
  -- Junto com a xref, sempre: um corpo materializado que sobrevivesse ao
  -- documento faria get_pdf_object devolver o objeto do PDF ANTERIOR, com um
  -- dicionário perfeitamente valido e nenhum erro.
  g_objstm_body.DELETE;
  g_page_info_table.DELETE;
  pdf_descartar_pedidos;
  g_pdf_version := NULL;
  g_xref_offset := NULL;
  g_root_obj_id := NULL;
  g_loaded_page_count := 0;

  -- Documentos carregados por LoadPDFWithID: sem isto, ClearPDFCache limpava o
  -- PDF único (LoadPDF) mas deixava a coleção multi-documento intacta, e
  -- GetLoadedPDFs continuava listando tudo depois de "limpar o cache".
  g_loaded_pdfs.DELETE;
  g_loaded_pdf_count := 0;

  log_message(3, 'PDF cache cleared (including overlays and loaded PDFs)');
END ClearPDFCache;

--------------------------------------------------------------------------------
-- Sobreposição de texto e de imagem
--------------------------------------------------------------------------------

PROCEDURE OverlayText(
  p_page_number IN PLS_INTEGER,
  p_text IN VARCHAR2,
  p_x IN NUMBER,
  p_y IN NUMBER,
  p_options IN JSON_OBJECT_T DEFAULT NULL
) IS
  l_overlay overlay_rec;
  l_overlay_id VARCHAR2(50);
  l_page_height NUMBER;
  l_page_info JSON_OBJECT_T;
BEGIN
  -- confere que há PDF carregado
  IF g_loaded_pdf IS NULL OR DBMS_LOB.GETLENGTH(g_loaded_pdf) = 0 THEN
    
    RAISE_APPLICATION_ERROR(-20809, 'No PDF loaded. Call LoadPDF() first.');
  END IF;

  -- confere o número da página
  IF p_page_number < 1 OR p_page_number > g_loaded_page_count THEN
    RAISE_APPLICATION_ERROR(-20810, 'Invalid page number: ' || p_page_number ||
                        '. PDF has ' || g_loaded_page_count || ' pages.');
  END IF;

  -- confere as coordenadas
  IF p_x < 0 OR p_y < 0 THEN
    RAISE_APPLICATION_ERROR(-20821, 'Invalid position coordinates. X and Y must be >= 0.');
  END IF;

  -- gera o identificador da sobreposição
  g_overlay_count := g_overlay_count + 1;
  l_overlay_id := 'OVL_TEXT_' || LPAD(g_overlay_count, 5, '0');

  -- monta o registro da sobreposição
  l_overlay.overlay_id := l_overlay_id;
  l_overlay.overlay_type := 'TEXT';
  l_overlay.page_number := p_page_number;
  l_overlay.x := p_x;
  l_overlay.y := p_y;
  l_overlay.content := p_text;
  l_overlay.created_date := SYSTIMESTAMP;

  -- lê as opções, ou assume os padrões
  IF p_options IS NOT NULL THEN
    l_overlay.font_name := NVL(p_options.get_string('font'), 'Helvetica');
    l_overlay.font_size := NVL(p_options.get_number('fontSize'), 12);
    l_overlay.color := NVL(p_options.get_string('color'), '000000');
    l_overlay.opacity := NVL(p_options.get_number('opacity'), 1.0);
    l_overlay.rotation := NVL(p_options.get_number('rotation'), 0);
    l_overlay.align := NVL(p_options.get_string('align'), 'left');
    l_overlay.bold := NVL(p_options.get_boolean('bold'), FALSE);
    l_overlay.z_order := NVL(p_options.get_number('zOrder'), 100);
    l_overlay.width := p_options.get_number('width'); -- pode vir NULL
  ELSE
    l_overlay.font_name := 'Helvetica';
    l_overlay.font_size := 12;
    l_overlay.color := '000000';
    l_overlay.opacity := 1.0;
    l_overlay.rotation := 0;
    l_overlay.align := 'left';
    l_overlay.bold := FALSE;
    l_overlay.z_order := 100;
    l_overlay.width := NULL;
  END IF;

  -- confere a opacidade
  IF l_overlay.opacity < 0 OR l_overlay.opacity > 1 THEN
    RAISE_APPLICATION_ERROR(-20821, 'Invalid opacity. Must be between 0.0 and 1.0.');
  END IF;

  -- guarda a sobreposição
  g_overlays(l_overlay_id) := l_overlay;
  g_pdf_modified := TRUE;

  log_message(3, 'Text overlay added: ' || l_overlay_id || ' on page ' || p_page_number);
END OverlayText;

PROCEDURE OverlayImage(
  p_page_number IN PLS_INTEGER,
  p_image_blob IN BLOB,
  p_x IN NUMBER,
  p_y IN NUMBER,
  p_width IN NUMBER DEFAULT NULL,
  p_height IN NUMBER DEFAULT NULL,
  p_options IN JSON_OBJECT_T DEFAULT NULL
) IS
  l_overlay overlay_rec;
  l_overlay_id VARCHAR2(50);
  l_img_signature RAW(8);
BEGIN
  -- confere que há PDF carregado
  IF g_loaded_pdf IS NULL OR DBMS_LOB.GETLENGTH(g_loaded_pdf) = 0 THEN
    RAISE_APPLICATION_ERROR(-20809, 'No PDF loaded. Call LoadPDF() first.');
  END IF;

  -- confere o número da página
  IF p_page_number < 1 OR p_page_number > g_loaded_page_count THEN
    RAISE_APPLICATION_ERROR(-20810, 'Invalid page number: ' || p_page_number);
  END IF;

  -- confere as coordenadas
  IF p_x < 0 OR p_y < 0 THEN
    RAISE_APPLICATION_ERROR(-20821, 'Invalid position coordinates. X and Y must be >= 0.');
  END IF;

  -- confere o BLOB da imagem
  IF p_image_blob IS NULL OR DBMS_LOB.GETLENGTH(p_image_blob) = 0 THEN
    RAISE_APPLICATION_ERROR(-20823, 'Invalid image: image blob is empty or NULL.');
  END IF;

  -- confere o formato: só JPEG ou PNG
  l_img_signature := DBMS_LOB.SUBSTR(p_image_blob, 8, 1);
  IF l_img_signature != c_PNG_SIGNATURE AND
     DBMS_LOB.SUBSTR(p_image_blob, 2, 1) != c_JPEG_SOI THEN
    RAISE_APPLICATION_ERROR(-20823, 'Invalid image format. Only JPEG and PNG are supported.');
  END IF;

  -- confere as medidas
  IF p_width IS NOT NULL AND p_width <= 0 THEN
    RAISE_APPLICATION_ERROR(-20824, 'Invalid width. Must be > 0 or NULL for original size.');
  END IF;
  IF p_height IS NOT NULL AND p_height <= 0 THEN
    RAISE_APPLICATION_ERROR(-20824, 'Invalid height. Must be > 0 or NULL for original size.');
  END IF;

  -- gera o identificador da sobreposição
  g_overlay_count := g_overlay_count + 1;
  l_overlay_id := 'OVL_IMG_' || LPAD(g_overlay_count, 5, '0');

  -- monta o registro da sobreposição
  l_overlay.overlay_id := l_overlay_id;
  l_overlay.overlay_type := 'IMAGE';
  l_overlay.page_number := p_page_number;
  l_overlay.x := p_x;
  l_overlay.y := p_y;
  l_overlay.width := p_width;
  l_overlay.height := p_height;
  l_overlay.image_blob := p_image_blob;
  l_overlay.created_date := SYSTIMESTAMP;

  -- lê as opções, ou assume os padrões
  IF p_options IS NOT NULL THEN
    l_overlay.opacity := NVL(p_options.get_number('opacity'), 1.0);
    l_overlay.rotation := NVL(p_options.get_number('rotation'), 0);
    l_overlay.maintain_aspect := NVL(p_options.get_boolean('maintainAspect'), TRUE);
    l_overlay.scale_to_fit := NVL(p_options.get_boolean('scaleToFit'), FALSE);
    l_overlay.z_order := NVL(p_options.get_number('zOrder'), 100);
  ELSE
    l_overlay.opacity := 1.0;
    l_overlay.rotation := 0;
    l_overlay.maintain_aspect := TRUE;
    l_overlay.scale_to_fit := FALSE;
    l_overlay.z_order := 100;
  END IF;

  -- confere a opacidade
  IF l_overlay.opacity < 0 OR l_overlay.opacity > 1 THEN
    RAISE_APPLICATION_ERROR(-20821, 'Invalid opacity. Must be between 0.0 and 1.0.');
  END IF;

  -- guarda a sobreposição
  g_overlays(l_overlay_id) := l_overlay;
  g_pdf_modified := TRUE;

  log_message(3, 'Image overlay added: ' || l_overlay_id || ' on page ' || p_page_number);
END OverlayImage;

FUNCTION GetOverlays(p_page_number IN PLS_INTEGER DEFAULT NULL)
  RETURN JSON_ARRAY_T
IS
  l_result JSON_ARRAY_T := JSON_ARRAY_T();
  l_overlay_obj JSON_OBJECT_T;
  l_overlay overlay_rec;
  l_key VARCHAR2(50);
BEGIN
  -- confere que há PDF carregado
  IF g_loaded_pdf IS NULL OR DBMS_LOB.GETLENGTH(g_loaded_pdf) = 0 THEN
    RAISE_APPLICATION_ERROR(-20809, 'No PDF loaded. Call LoadPDF() first.');
  END IF;

  -- percorre as sobreposições
  l_key := g_overlays.FIRST;
  WHILE l_key IS NOT NULL LOOP
    l_overlay := g_overlays(l_key);

    -- filtra por página, quando pedida
    IF p_page_number IS NULL OR l_overlay.page_number = p_page_number THEN
      l_overlay_obj := JSON_OBJECT_T();
      l_overlay_obj.put('overlayId', l_overlay.overlay_id);
      l_overlay_obj.put('overlayType', l_overlay.overlay_type);
      l_overlay_obj.put('pageNumber', l_overlay.page_number);
      l_overlay_obj.put('x', l_overlay.x);
      l_overlay_obj.put('y', l_overlay.y);
      l_overlay_obj.put('opacity', l_overlay.opacity);
      l_overlay_obj.put('rotation', l_overlay.rotation);
      l_overlay_obj.put('zOrder', l_overlay.z_order);

      IF l_overlay.overlay_type = 'TEXT' THEN
        l_overlay_obj.put('content', l_overlay.content);
        l_overlay_obj.put('fontName', l_overlay.font_name);
        l_overlay_obj.put('fontSize', l_overlay.font_size);
        l_overlay_obj.put('color', l_overlay.color);
        l_overlay_obj.put('align', l_overlay.align);
        IF l_overlay.width IS NOT NULL THEN
          l_overlay_obj.put('width', l_overlay.width);
        END IF;
      ELSIF l_overlay.overlay_type = 'IMAGE' THEN
        IF l_overlay.width IS NOT NULL THEN
          l_overlay_obj.put('width', l_overlay.width);
        END IF;
        IF l_overlay.height IS NOT NULL THEN
          l_overlay_obj.put('height', l_overlay.height);
        END IF;
        l_overlay_obj.put('maintainAspect', l_overlay.maintain_aspect);
        l_overlay_obj.put('scaleToFit', l_overlay.scale_to_fit);
        l_overlay_obj.put('imageSize', DBMS_LOB.GETLENGTH(l_overlay.image_blob));
      END IF;

      l_result.append(l_overlay_obj);
    END IF;

    l_key := g_overlays.NEXT(l_key);
  END LOOP;

  RETURN l_result;
END GetOverlays;

PROCEDURE RemoveOverlay(p_overlay_id IN VARCHAR2) IS
BEGIN
  IF NOT g_overlays.EXISTS(p_overlay_id) THEN
    RAISE_APPLICATION_ERROR(-20825, 'Overlay not found: ' || p_overlay_id);
  END IF;

  g_overlays.DELETE(p_overlay_id);
  log_message(3, 'Overlay removed: ' || p_overlay_id);
END RemoveOverlay;

PROCEDURE ClearOverlays(p_page_number IN PLS_INTEGER DEFAULT NULL) IS
  l_key VARCHAR2(50);
  l_overlay overlay_rec;
  TYPE key_list IS TABLE OF VARCHAR2(50);
  l_keys_to_delete key_list := key_list();
BEGIN
  IF p_page_number IS NULL THEN
    -- remove todas
    g_overlays.DELETE;
    g_overlay_count := 0;
    log_message(3, 'All overlays cleared');
  ELSE
    -- remove só as da página
    l_key := g_overlays.FIRST;
    WHILE l_key IS NOT NULL LOOP
      l_overlay := g_overlays(l_key);
      IF l_overlay.page_number = p_page_number THEN
        l_keys_to_delete.EXTEND;
        l_keys_to_delete(l_keys_to_delete.COUNT) := l_key;
      END IF;
      l_key := g_overlays.NEXT(l_key);
    END LOOP;

    -- apaga as chaves recolhidas
    FOR i IN 1..l_keys_to_delete.COUNT LOOP
      g_overlays.DELETE(l_keys_to_delete(i));
    END LOOP;

    log_message(3, 'Overlays cleared for page ' || p_page_number ||
                   ': ' || l_keys_to_delete.COUNT || ' overlays removed');
  END IF;
END ClearOverlays;

--------------------------------------------------------------------------------
-- Mesclar e dividir PDF
--------------------------------------------------------------------------------

PROCEDURE LoadPDFWithID(
  p_pdf_id IN VARCHAR2,
  p_pdf_blob IN BLOB
) IS
  l_doc pdf_document_rec;
BEGIN
  -- confere o identificador
  IF p_pdf_id IS NULL OR LENGTH(TRIM(p_pdf_id)) = 0 THEN
    RAISE_APPLICATION_ERROR(-20830, 'Invalid PDF ID: cannot be empty or NULL');
  END IF;

  IF LENGTH(p_pdf_id) > 50 THEN
    RAISE_APPLICATION_ERROR(-20830, 'Invalid PDF ID: maximum length is 50 characters');
  END IF;

  -- já esta carregado?
  IF g_loaded_pdfs.EXISTS(p_pdf_id) THEN
    RAISE_APPLICATION_ERROR(-20828, 'PDF ID already loaded: ' || p_pdf_id);
  END IF;

  -- confere o teto de PDFs abertos
  IF g_loaded_pdf_count >= c_max_loaded_pdfs THEN
    RAISE_APPLICATION_ERROR(-20829, 'Maximum loaded PDFs exceeded. Limit is ' ||
                c_max_loaded_pdfs || ' PDFs. Unload some PDFs first.');
  END IF;

  -- confere o BLOB
  IF p_pdf_blob IS NULL OR DBMS_LOB.GETLENGTH(p_pdf_blob) = 0 THEN
    RAISE_APPLICATION_ERROR(-20830, 'Invalid PDF: blob is empty or NULL');
  END IF;

  -- monta o registro do documento
  l_doc.pdf_id := p_pdf_id;
  l_doc.pdf_blob := p_pdf_blob;
  l_doc.file_size := DBMS_LOB.GETLENGTH(p_pdf_blob);
  l_doc.loaded_date := SYSTIMESTAMP;

  -- lê o PDF para saber quantas páginas tem
  DECLARE
    -- guarda o estado corrente, para devolvê-lo nos dois caminhos
    l_saved_blob BLOB := g_loaded_pdf;
    l_saved_count PLS_INTEGER := g_loaded_page_count;
  BEGIN
    BEGIN
      -- interpreta este PDF
      LoadPDF(p_pdf_blob);
      l_doc.page_count := g_loaded_page_count;
      l_doc.pdf_version := g_pdf_version;
    EXCEPTION
      WHEN OTHERS THEN
        -- PDF cifrado não e "não consegui contar as páginas": e um documento
        -- que entraria no merge com as páginas em branco. Recusa, como o
        -- LoadPDF, e não registra o ID.
        IF SQLCODE = -20867 THEN
          g_loaded_pdf := l_saved_blob;
          g_loaded_page_count := l_saved_count;
          RAISE;
        END IF;
        log_message(2, 'Warning: Could not parse PDF ' || p_pdf_id || ': ' || SQLERRM);
        l_doc.page_count := 0;
    END;

    -- devolve o estado anterior, se preciso
    IF l_saved_blob IS NOT NULL THEN
      g_loaded_pdf := l_saved_blob;
      g_loaded_page_count := l_saved_count;
    END IF;
  END;

  -- guarda o documento
  g_loaded_pdfs(p_pdf_id) := l_doc;
  g_loaded_pdf_count := g_loaded_pdf_count + 1;

  log_message(3, 'PDF loaded with ID: ' || p_pdf_id ||
              ' (' || l_doc.page_count || ' pages, ' ||
              ROUND(l_doc.file_size/1024, 1) || ' KB)');
END LoadPDFWithID;

FUNCTION GetLoadedPDFs RETURN JSON_ARRAY_T IS
  l_result JSON_ARRAY_T := JSON_ARRAY_T();
  l_pdf_obj JSON_OBJECT_T;
  l_doc pdf_document_rec;
  l_key VARCHAR2(50);
BEGIN
  -- percorre os PDFs carregados
  l_key := g_loaded_pdfs.FIRST;
  WHILE l_key IS NOT NULL LOOP
    l_doc := g_loaded_pdfs(l_key);

    l_pdf_obj := JSON_OBJECT_T();
    l_pdf_obj.put('pdfId', l_doc.pdf_id);
    l_pdf_obj.put('pageCount', l_doc.page_count);
    l_pdf_obj.put('fileSize', l_doc.file_size);
    l_pdf_obj.put('loadedDate', TO_CHAR(l_doc.loaded_date, 'YYYY-MM-DD"T"HH24:MI:SS'));

    IF l_doc.pdf_version IS NOT NULL THEN
      l_pdf_obj.put('pdfVersion', l_doc.pdf_version);
    END IF;

    l_result.append(l_pdf_obj);
    l_key := g_loaded_pdfs.NEXT(l_key);
  END LOOP;

  RETURN l_result;
END GetLoadedPDFs;

PROCEDURE UnloadPDF(p_pdf_id IN VARCHAR2) IS
BEGIN
  IF NOT g_loaded_pdfs.EXISTS(p_pdf_id) THEN
    RAISE_APPLICATION_ERROR(-20831, 'PDF ID not found: ' || p_pdf_id);
  END IF;

  g_loaded_pdfs.DELETE(p_pdf_id);
  g_loaded_pdf_count := g_loaded_pdf_count - 1;

  log_message(3, 'PDF unloaded: ' || p_pdf_id);
END UnloadPDF;

--------------------------------------------------------------------------------
--                    COPIADOR DE OBJETOS PDF (nível de bytes)                 --
--                                                                             --
-- Base comum de MergePDFs, SplitPDF, ExtractPages e OutputModifiedPDF.        --
-- Validado contra o MuPDF, que abre o resultado e lê todas as páginas.      --
--------------------------------------------------------------------------------

-- Declaração antecipada: a varredura da árvore de páginas e recursiva
PROCEDURE pdf_walk_pages(
  p_src   IN OUT NOCOPY pdf_source_rec,
  p_oid   IN PLS_INTEGER,
  p_media IN VARCHAR2,
  p_res   IN VARCHAR2,
  p_crop  IN VARCHAR2,
  p_rot   IN VARCHAR2,
  p_depth IN PLS_INTEGER
);

--------------------------------------------------------------------------------
-- pdf_is_ws / pdf_is_alnum: classificação de um único byte ASCII
--------------------------------------------------------------------------------
FUNCTION pdf_is_ws(p_c IN VARCHAR2) RETURN BOOLEAN IS
BEGIN
  RETURN p_c IN (' ', CHR(9), CHR(10), CHR(13), CHR(12), CHR(0));
END pdf_is_ws;

-- pdf_is_alnum: ASCII alfanumérico. Escrito com BETWEEN e não com REGEXP nem
-- com uma lista de caracteres: assim não depende do charset nem do NLS da
-- sessão, que e o que decide onde um token do PDF termina.
FUNCTION pdf_is_alnum(p_c IN VARCHAR2) RETURN BOOLEAN IS
BEGIN
  RETURN p_c BETWEEN '0' AND '9'
      OR p_c BETWEEN 'A' AND 'Z'
      OR p_c BETWEEN 'a' AND 'z';
END pdf_is_alnum;

--------------------------------------------------------------------------------
-- pdf_app: acrescenta texto ASCII ao BLOB de saída
--------------------------------------------------------------------------------
PROCEDURE pdf_app(p_out IN OUT NOCOPY BLOB, p_txt IN VARCHAR2) IS
  l_raw RAW(32767);
BEGIN
  IF p_txt IS NULL OR LENGTHB(p_txt) = 0 THEN
    RETURN;
  END IF;
  l_raw := UTL_RAW.CAST_TO_RAW(p_txt);
  DBMS_LOB.WRITEAPPEND(p_out, UTL_RAW.LENGTH(l_raw), l_raw);
END pdf_app;

--------------------------------------------------------------------------------
-- pdf_app_clob: acrescenta um CLOB ASCII ao BLOB de saída, em blocos
--------------------------------------------------------------------------------
PROCEDURE pdf_app_clob(p_out IN OUT NOCOPY BLOB, p_src IN CLOB) IS
  l_len PLS_INTEGER := NVL(DBMS_LOB.GETLENGTH(p_src), 0);
  l_pos PLS_INTEGER := 1;
  l_amt PLS_INTEGER;
BEGIN
  WHILE l_pos <= l_len LOOP
    l_amt := LEAST(16000, l_len - l_pos + 1);
    pdf_app(p_out, DBMS_LOB.SUBSTR(p_src, l_amt, l_pos));
    l_pos := l_pos + l_amt;
  END LOOP;
END pdf_app_clob;

--------------------------------------------------------------------------------
-- pdf_read: lê bytes do PDF de origem preservando-os 1:1 no VARCHAR2
--
-- p_off e um offset de 0 (como na xref); DBMS_LOB conta a partir de 1.
-- UTL_RAW.CAST_TO_VARCHAR2 não converte charset: os bytes ficam intactos.
-- Por isso toda a análise usa SUBSTRB/INSTRB/LENGTHB (semântica de bytes).
--------------------------------------------------------------------------------
FUNCTION pdf_read(p_doc IN BLOB, p_off IN PLS_INTEGER, p_len IN PLS_INTEGER)
  RETURN VARCHAR2 IS
BEGIN
  IF p_len <= 0 THEN
    RETURN NULL;
  END IF;
  RETURN UTL_RAW.CAST_TO_VARCHAR2(
           DBMS_LOB.SUBSTR(p_doc, LEAST(p_len, 32767), p_off + 1));
EXCEPTION
  WHEN OTHERS THEN
    RETURN NULL;
END pdf_read;

--------------------------------------------------------------------------------
-- pdf_scan_refs: percorre o texto ASCII procurando referências indiretas 'N G R'
--
-- p_collect = TRUE  -> apenas coleta os ids em p_ids (na ordem de ocorrência)
-- p_collect = FALSE -> devolve o texto com todo id somado de p_shift
--
-- A varredura e feita byte a byte (e não por REGEXP) para não depender do
-- charset da sessão: bytes altos vindos de strings literais no dicionário nunca
-- casam com ASCII e são repassados intactos.
--------------------------------------------------------------------------------
FUNCTION pdf_scan_refs(
  p_text    IN VARCHAR2,
  p_shift   IN PLS_INTEGER,
  p_ids     IN OUT NOCOPY tpi,
  p_collect IN BOOLEAN
) RETURN VARCHAR2 IS
  l_out  VARCHAR2(32767);
  l_n    PLS_INTEGER := NVL(LENGTHB(p_text), 0);
  l_i    PLS_INTEGER := 1;
  l_keep PLS_INTEGER := 1;   -- início do trecho ainda não copiado para l_out
  l_j    PLS_INTEGER;
  l_k    PLS_INTEGER;
  l_d1e  PLS_INTEGER;        -- fim do 1o número (id)
  l_d2s  PLS_INTEGER;        -- início do 2o número (geração)
  l_d2e  PLS_INTEGER;
  l_id   PLS_INTEGER;
BEGIN
  -- A forma procurada e `N G R` -- id, geração e a letra R, separados por
  -- branco. Renumerar de menos e copiar objeto que aponta para o vazio;
  -- renumerar de MAIS e pior, porque estraga dado que não era referência:
  -- `/Width 12` num dicionário, um número dentro de um nome (`/F12`), a
  -- geração de uma entrada da xref. Daí as duas guardas seguintes.
  WHILE l_i <= l_n LOOP
    -- o digito só abre uma referência se NÃO vier colado em letra ou digito
    -- anterior: sem isto, o `12` de `/F12 0 R` viraria um id próprio
    IF SUBSTRB(p_text, l_i, 1) BETWEEN '0' AND '9'
       AND (l_i = 1 OR NOT pdf_is_alnum(SUBSTRB(p_text, l_i - 1, 1))) THEN

      -- 1o número
      l_j := l_i;
      WHILE l_j <= l_n AND SUBSTRB(p_text, l_j, 1) BETWEEN '0' AND '9' LOOP
        l_j := l_j + 1;
      END LOOP;
      l_d1e := l_j - 1;

      -- brancos, 2o número, brancos, 'R' e um delimitador
      l_d2s := l_j;
      WHILE l_d2s <= l_n AND pdf_is_ws(SUBSTRB(p_text, l_d2s, 1)) LOOP
        l_d2s := l_d2s + 1;
      END LOOP;
      -- o teto de 9 dígitos no id não e do PDF, e do PLS_INTEGER: `TO_NUMBER`
      -- de dez dígitos já pode passar de 2147483647, e o ORA-01426 chegaria
      -- sem dizer de onde. Número maior que isso não é id de objeto: é dado.
      IF l_d2s > l_j AND l_d1e - l_i + 1 <= 9 THEN
        l_j := l_d2s;
        WHILE l_j <= l_n AND SUBSTRB(p_text, l_j, 1) BETWEEN '0' AND '9' LOOP
          l_j := l_j + 1;
        END LOOP;
        l_d2e := l_j - 1;
        IF l_d2e >= l_d2s THEN
          l_k := l_j;
          WHILE l_k <= l_n AND pdf_is_ws(SUBSTRB(p_text, l_k, 1)) LOOP
            l_k := l_k + 1;
          END LOOP;
          IF l_k > l_j AND SUBSTRB(p_text, l_k, 1) = 'R'
             AND (l_k = l_n OR NOT pdf_is_alnum(SUBSTRB(p_text, l_k + 1, 1))) THEN
            l_id := TO_NUMBER(SUBSTRB(p_text, l_i, l_d1e - l_i + 1));
            IF p_collect THEN
              p_ids(p_ids.COUNT + 1) := l_id;
            ELSE
              l_out := l_out
                    || SUBSTRB(p_text, l_keep, l_i - l_keep)
                    || TO_CHAR(l_id + p_shift)
                    || ' ' || SUBSTRB(p_text, l_d2s, l_d2e - l_d2s + 1) || ' R';
            END IF;
            l_keep := l_k + 1;   -- o WHILE volta ao topo usando l_keep como l_i
            l_i    := l_keep;
            CONTINUE;
          END IF;
        END IF;
      END IF;

      l_i := l_d1e + 1;   -- não era referência: pula o número inteiro
    ELSE
      l_i := l_i + 1;
    END IF;
  END LOOP;

  IF p_collect THEN
    RETURN NULL;
  END IF;
  RETURN l_out || SUBSTRB(p_text, l_keep);
END pdf_scan_refs;

--------------------------------------------------------------------------------
-- pdf_collect_refs: só coleta os ids referenciados em p_text (ordem de ocorrência)
--------------------------------------------------------------------------------
PROCEDURE pdf_collect_refs(p_text IN VARCHAR2, p_ids IN OUT NOCOPY tpi) IS
BEGIN
  -- pdf_scan_refs devolve NULL no modo coleta; o resultado util sai em p_ids
  IF pdf_scan_refs(p_text, 0, p_ids, TRUE) IS NOT NULL THEN
    NULL;
  END IF;
END pdf_collect_refs;

--------------------------------------------------------------------------------
-- pdf_pula_ws: primeira posição a partir de p_i que não é espaço nem
--              comentário ('%' até o fim da linha)
--------------------------------------------------------------------------------
FUNCTION pdf_pula_ws(p_txt IN VARCHAR2, p_i IN PLS_INTEGER) RETURN PLS_INTEGER IS
  l_n PLS_INTEGER := NVL(LENGTHB(p_txt), 0);
  l_i PLS_INTEGER := p_i;
BEGIN
  WHILE l_i <= l_n LOOP
    IF pdf_is_ws(SUBSTRB(p_txt, l_i, 1)) THEN
      l_i := l_i + 1;
    ELSIF SUBSTRB(p_txt, l_i, 1) = '%' THEN
      WHILE l_i <= l_n AND SUBSTRB(p_txt, l_i, 1) NOT IN (CHR(10), CHR(13)) LOOP
        l_i := l_i + 1;
      END LOOP;
    ELSE
      EXIT;
    END IF;
  END LOOP;
  RETURN l_i;
END pdf_pula_ws;

--------------------------------------------------------------------------------
-- pdf_fim_valor: posição logo depois do valor que começa em p_i (dicionário,
--   array, string literal, string hexadecimal, nome, referência 'N G R',
--   número ou palavra reservada). Strings são puladas inteiras: um '>>' ou um
--   ']' dentro delas não fecha nada. Valor sem fim devolve LENGTHB + 1.
--------------------------------------------------------------------------------
FUNCTION pdf_fim_valor(p_txt IN VARCHAR2, p_i IN PLS_INTEGER) RETURN PLS_INTEGER IS
  l_n     PLS_INTEGER := NVL(LENGTHB(p_txt), 0);
  l_i     PLS_INTEGER := p_i;
  l_nivel PLS_INTEGER := 0;
  l_c     VARCHAR2(4 BYTE);
  l_j     PLS_INTEGER;
  l_k     PLS_INTEGER;
BEGIN
  IF SUBSTRB(p_txt, l_i, 2) = '<<' OR SUBSTRB(p_txt, l_i, 1) = '[' THEN
    WHILE l_i <= l_n LOOP
      l_c := SUBSTRB(p_txt, l_i, 1);
      IF SUBSTRB(p_txt, l_i, 2) IN ('<<', '>>') THEN
        l_nivel := l_nivel + CASE WHEN l_c = '<' THEN 1 ELSE -1 END;
        l_i := l_i + 2;
      ELSIF l_c IN ('[', ']') THEN
        l_nivel := l_nivel + CASE WHEN l_c = '[' THEN 1 ELSE -1 END;
        l_i := l_i + 1;
      ELSIF l_c IN ('(', '<') THEN
        l_i := pdf_fim_valor(p_txt, l_i);
      ELSIF l_c = '%' THEN
        l_i := pdf_pula_ws(p_txt, l_i);
      ELSE
        l_i := l_i + 1;
      END IF;
      IF l_nivel = 0 THEN
        RETURN l_i;
      END IF;
    END LOOP;
    RETURN l_n + 1;
  END IF;

  l_c := SUBSTRB(p_txt, l_i, 1);
  IF l_c = '(' THEN
    WHILE l_i <= l_n LOOP
      l_c := SUBSTRB(p_txt, l_i, 1);
      IF l_c = '\' THEN
        l_i := l_i + 2;
      ELSE
        IF l_c = '(' THEN
          l_nivel := l_nivel + 1;
        ELSIF l_c = ')' THEN
          l_nivel := l_nivel - 1;
          IF l_nivel = 0 THEN
            RETURN l_i + 1;
          END IF;
        END IF;
        l_i := l_i + 1;
      END IF;
    END LOOP;
    RETURN l_n + 1;
  END IF;
  IF l_c = '<' THEN
    l_j := INSTRB(p_txt, '>', l_i);
    RETURN CASE WHEN l_j = 0 THEN l_n + 1 ELSE l_j + 1 END;
  END IF;
  IF l_c = '/' THEN
    l_i := l_i + 1;
    WHILE l_i <= l_n AND NOT pdf_is_ws(SUBSTRB(p_txt, l_i, 1))
          AND INSTRB('/[]<>()%', SUBSTRB(p_txt, l_i, 1)) = 0 LOOP
      l_i := l_i + 1;
    END LOOP;
    RETURN l_i;
  END IF;

  -- referência 'N G R'
  l_j := l_i;
  WHILE l_j <= l_n AND SUBSTRB(p_txt, l_j, 1) BETWEEN '0' AND '9' LOOP
    l_j := l_j + 1;
  END LOOP;
  IF l_j > l_i AND l_j <= l_n AND pdf_is_ws(SUBSTRB(p_txt, l_j, 1)) THEN
    l_k := l_j;
    WHILE l_k <= l_n AND pdf_is_ws(SUBSTRB(p_txt, l_k, 1)) LOOP l_k := l_k + 1; END LOOP;
    l_j := l_k;
    WHILE l_k <= l_n AND SUBSTRB(p_txt, l_k, 1) BETWEEN '0' AND '9' LOOP l_k := l_k + 1; END LOOP;
    IF l_k > l_j AND l_k <= l_n AND pdf_is_ws(SUBSTRB(p_txt, l_k, 1)) THEN
      WHILE l_k <= l_n AND pdf_is_ws(SUBSTRB(p_txt, l_k, 1)) LOOP l_k := l_k + 1; END LOOP;
      IF SUBSTRB(p_txt, l_k, 1) = 'R'
         AND (l_k = l_n OR NOT pdf_is_alnum(SUBSTRB(p_txt, l_k + 1, 1))) THEN
        RETURN l_k + 1;
      END IF;
    END IF;
  END IF;

  -- número, true, false, null: até espaço ou delimitador
  l_j := l_i;
  WHILE l_j <= l_n AND NOT pdf_is_ws(SUBSTRB(p_txt, l_j, 1))
        AND INSTRB('/[]<>()%', SUBSTRB(p_txt, l_j, 1)) = 0 LOOP
    l_j := l_j + 1;
  END LOOP;
  RETURN CASE WHEN l_j > l_i THEN l_j ELSE l_i + 1 END;
END pdf_fim_valor;

--------------------------------------------------------------------------------
-- pdf_key_pos: posição da chave NO NÍVEL DE TOPO do dicionário, ou 0.
--
-- Percorre as entradas (nome, valor) uma a uma; um valor é pulado inteiro,
-- então a chave homônima de um dicionário aninhado (o /CropBox dentro do
-- /BoxColorInfo, issue #17) ou um nome em posição de valor (/Type /Pages)
-- nunca casa. O nome casa inteiro: '/Type' não casa '/TypeX'.
--
-- O texto pode ser: o dicionário ('<< ... >>'), o objeto com cabeçalho
-- ('N G obj << ... >> stream...') ou o trailer ('trailer << ... >>') — a
-- leitura começa no primeiro '<<' e para no '>>' dele, sem entrar no fluxo; um
-- array de dicionários ('[<< ... >> null]', o /DecodeParms de vários filtros)
-- — vale o primeiro dicionário; ou uma lista de entradas soltas ('/Font <<
-- ... >> /XObject << ... >>'), lida no nível zero.
--------------------------------------------------------------------------------
FUNCTION pdf_key_pos(p_dict IN VARCHAR2, p_key IN VARCHAR2) RETURN PLS_INTEGER IS
  l_n   PLS_INTEGER := NVL(LENGTHB(p_dict), 0);
  l_i   PLS_INTEGER;
  l_fim PLS_INTEGER;
  l_c   VARCHAR2(4 BYTE);
BEGIN
  IF NVL(INSTRB(p_dict, p_key), 0) = 0 THEN
    RETURN 0;                              -- o caso comum, sem percorrer nada
  END IF;

  l_i := pdf_pula_ws(p_dict, 1);
  l_c := SUBSTRB(p_dict, l_i, 1);
  IF l_c = '[' THEN
    l_i := pdf_pula_ws(p_dict, l_i + 1);
    WHILE SUBSTRB(p_dict, l_i, 4) = 'null' LOOP
      l_i := pdf_pula_ws(p_dict, l_i + 4);
    END LOOP;
    IF SUBSTRB(p_dict, l_i, 2) != '<<' OR l_i > l_n THEN
      RETURN 0;
    END IF;
    l_i := l_i + 2;
  ELSIF l_c = '<' AND SUBSTRB(p_dict, l_i, 2) = '<<' THEN
    l_i := l_i + 2;
  ELSIF l_c != '/' OR l_c IS NULL THEN
    -- 'N G obj', 'trailer': o dicionário começa no primeiro '<<'
    l_i := INSTRB(p_dict, '<<');
    IF NVL(l_i, 0) = 0 THEN
      RETURN 0;
    END IF;
    l_i := l_i + 2;
  END IF;

  LOOP
    l_i := pdf_pula_ws(p_dict, l_i);
    EXIT WHEN l_i > l_n OR SUBSTRB(p_dict, l_i, 2) = '>>';
    IF SUBSTRB(p_dict, l_i, 1) != '/' THEN
      -- fora de sincronia (dicionário malformado): pula o valor e segue
      l_i := pdf_fim_valor(p_dict, l_i);
    ELSE
      l_fim := pdf_fim_valor(p_dict, l_i);
      IF SUBSTRB(p_dict, l_i, l_fim - l_i) = p_key THEN
        RETURN l_i;
      END IF;
      l_i := pdf_pula_ws(p_dict, l_fim);
      EXIT WHEN l_i > l_n OR SUBSTRB(p_dict, l_i, 2) = '>>';
      l_i := pdf_fim_valor(p_dict, l_i);
    END IF;
  END LOOP;
  RETURN 0;
END pdf_key_pos;

--------------------------------------------------------------------------------
-- pdf_dict_value: valor bruto de uma chave (array, sub-dicionario, referência,
--                 nome, número ou palavra reservada). NULL se ausente.
--------------------------------------------------------------------------------
FUNCTION pdf_dict_value(p_dict IN VARCHAR2, p_key IN VARCHAR2) RETURN VARCHAR2 IS
  l_n     PLS_INTEGER := NVL(LENGTHB(p_dict), 0);
  l_i     PLS_INTEGER := pdf_key_pos(p_dict, p_key);
  l_j     PLS_INTEGER;
  l_k     PLS_INTEGER;
  l_end   PLS_INTEGER;
  l_ini   PLS_INTEGER;
BEGIN
  IF l_i = 0 THEN
    RETURN NULL;
  END IF;

  l_j := pdf_pula_ws(p_dict, l_i + LENGTHB(p_key));
  l_ini := l_j;

  -- array ou sub-dicionário: até o fechamento do mesmo nível, com as
  -- strings de dentro puladas inteiras
  IF SUBSTRB(p_dict, l_j, 1) = '[' OR SUBSTRB(p_dict, l_j, 2) = '<<' THEN
    l_k := pdf_fim_valor(p_dict, l_j);
    IF (SUBSTRB(p_dict, l_j, 1) = '[' AND SUBSTRB(p_dict, l_k - 1, 1) = ']')
       OR (SUBSTRB(p_dict, l_j, 2) = '<<' AND l_k - l_j >= 4
           AND SUBSTRB(p_dict, l_k - 2, 2) = '>>') THEN
      RETURN SUBSTRB(p_dict, l_j, l_k - l_j);
    END IF;
    RETURN NULL;                           -- sem fechamento
  END IF;

  -- nome
  IF SUBSTRB(p_dict, l_j, 1) = '/' THEN
    l_k := l_j + 1;
    WHILE l_k <= l_n
          AND NOT pdf_is_ws(SUBSTRB(p_dict, l_k, 1))
          AND SUBSTRB(p_dict, l_k, 1) NOT IN ('/', '[', ']', '<', '>', '(', ')') LOOP
      l_k := l_k + 1;
    END LOOP;
    RETURN SUBSTRB(p_dict, l_j, l_k - l_j);
  END IF;

  -- número, possivelmente o início de uma referência 'N G R'
  l_k := l_j;
  WHILE l_k <= l_n
        AND (SUBSTRB(p_dict, l_k, 1) BETWEEN '0' AND '9'
             OR SUBSTRB(p_dict, l_k, 1) IN ('+', '-', '.')) LOOP
    l_k := l_k + 1;
  END LOOP;
  IF l_k > l_j THEN
    l_end := l_k - 1;
    l_i := l_k;
    WHILE l_i <= l_n AND pdf_is_ws(SUBSTRB(p_dict, l_i, 1)) LOOP
      l_i := l_i + 1;
    END LOOP;
    l_k := l_i;
    WHILE l_k <= l_n AND SUBSTRB(p_dict, l_k, 1) BETWEEN '0' AND '9' LOOP
      l_k := l_k + 1;
    END LOOP;
    IF l_k > l_i THEN
      l_j := l_k;
      WHILE l_k <= l_n AND pdf_is_ws(SUBSTRB(p_dict, l_k, 1)) LOOP
        l_k := l_k + 1;
      END LOOP;
      IF l_k > l_j AND SUBSTRB(p_dict, l_k, 1) = 'R' THEN
        l_end := l_k;
      END IF;
    END IF;
    RETURN SUBSTRB(p_dict, l_ini, l_end - l_ini + 1);
  END IF;

  -- true / false / null
  l_k := l_j;
  WHILE l_k <= l_n AND pdf_is_alnum(SUBSTRB(p_dict, l_k, 1)) LOOP
    l_k := l_k + 1;
  END LOOP;
  IF l_k > l_j THEN
    RETURN SUBSTRB(p_dict, l_j, l_k - l_j);
  END IF;
  RETURN NULL;
END pdf_dict_value;

--------------------------------------------------------------------------------
-- pdf_ref_id: o número do objeto de um valor 'N G R'; NULL se não for
--             referência (array, dicionário direto, nome, ausente)
--------------------------------------------------------------------------------
FUNCTION pdf_ref_id(p_val IN VARCHAR2) RETURN PLS_INTEGER IS
BEGIN
  IF REGEXP_LIKE(p_val, '^[0-9]{1,9}[[:space:]]+[0-9]{1,5}[[:space:]]+R$') THEN
    RETURN TO_NUMBER(REGEXP_SUBSTR(p_val, '^[0-9]+'));
  END IF;
  RETURN NULL;
END pdf_ref_id;

--------------------------------------------------------------------------------
-- pdf_strip_key: remove a chave e seu valor do dicionário
--------------------------------------------------------------------------------
FUNCTION pdf_strip_key(p_dict IN VARCHAR2, p_key IN VARCHAR2) RETURN VARCHAR2 IS
  l_val VARCHAR2(32767) := pdf_dict_value(p_dict, p_key);
  l_i   PLS_INTEGER;
  l_j   PLS_INTEGER;
BEGIN
  IF l_val IS NULL THEN
    RETURN p_dict;
  END IF;
  l_i := pdf_key_pos(p_dict, p_key);
  l_j := INSTRB(p_dict, l_val, l_i + LENGTHB(p_key));
  IF l_j = 0 THEN
    RETURN p_dict;
  END IF;
  RETURN SUBSTRB(p_dict, 1, l_i - 1) || SUBSTRB(p_dict, l_j + LENGTHB(l_val));
END pdf_strip_key;

--------------------------------------------------------------------------------
-- pdf_obj_extent: limites do objeto em bytes (offsets de base 0)
--
--   o_start    início do objeto ('N G obj')
--   o_dict_end fim da porção ASCII = início do payload do stream (== o_end
--              quando o objeto não tem stream)
--   o_end      fim do objeto (logo após 'endobj')
--
-- O tamanho do stream vem de /Length, que pode ser uma referência indireta;
-- e só então 'endobj' e procurado, para nunca casar dentro de dados binários.
--------------------------------------------------------------------------------
PROCEDURE pdf_obj_extent(
  p_src      IN pdf_source_rec,
  p_oid      IN PLS_INTEGER,
  o_start    OUT PLS_INTEGER,
  o_end      OUT PLS_INTEGER,
  o_dict_end OUT PLS_INTEGER,
  o_len      OUT PLS_INTEGER   -- bytes do payload (0 se não houver stream)
) IS
  l_off    PLS_INTEGER;
  l_head   VARCHAR2(32767);
  l_ps     PLS_INTEGER;
  l_pe     PLS_INTEGER;
  l_len    PLS_INTEGER;
  l_lenval VARCHAR2(200);
  l_lid    PLS_INTEGER;
  l_ls     PLS_INTEGER;
  l_le     PLS_INTEGER;
  l_ld     PLS_INTEGER;
  l_data   PLS_INTEGER;
  l_after  PLS_INTEGER;
  l_lz     PLS_INTEGER;   -- tamanho do stream do objeto de /Length indireto
  l_ids    tpi;
BEGIN
  -- Objeto que mora dentro de um object stream: não tem posição no arquivo, e
  -- nem pode ter stream (a especificação proíbe). Os quatro limites zerados
  -- dizem ao copiador "nada a copiar byte a byte"; o corpo sai de
  -- pdf_obj_body, que lê p_src.objstm.
  IF p_src.objstm.EXISTS(p_oid) THEN
    o_start := 0; o_end := 0; o_dict_end := 0; o_len := 0;
    RETURN;
  END IF;
  IF NOT p_src.xref.EXISTS(p_oid) THEN
    RAISE_APPLICATION_ERROR(-20805, 'Objeto ' || p_oid || ' ausente na xref');
  END IF;

  l_off  := p_src.xref(p_oid).offset;
  IF l_off IS NULL THEN
    RAISE_APPLICATION_ERROR(-20847,
      'Objeto ' || p_oid || ' esta num object stream que nao foi carregado.');
  END IF;
  o_start := l_off;
  l_head := pdf_read(p_src.doc, l_off, 32767);
  l_ps   := INSTRB(l_head, 'stream');
  l_pe   := INSTRB(l_head, 'endobj');

  -- objeto sem stream: termina no 'endobj'
  IF l_ps = 0 OR (l_pe > 0 AND l_pe < l_ps) THEN
    IF l_pe = 0 THEN
      RAISE_APPLICATION_ERROR(-20806, 'endobj nao encontrado no objeto ' || p_oid);
    END IF;
    o_end      := l_off + l_pe + 5;
    o_dict_end := o_end;
    o_len      := 0;
    RETURN;
  END IF;

  -- objeto com stream: pula o payload usando /Length
  l_lenval := pdf_dict_value(SUBSTRB(l_head, 1, l_ps - 1), '/Length');
  IF l_lenval IS NULL THEN
    RAISE_APPLICATION_ERROR(-20840, '/Length ausente no objeto ' || p_oid);
  END IF;
  IF INSTRB(l_lenval, 'R') > 0 THEN                 -- /Length indireto
    l_ids.DELETE;
    pdf_collect_refs(l_lenval, l_ids);
    l_lid := l_ids(1);
    IF NOT p_src.xref.EXISTS(l_lid) THEN
      RAISE_APPLICATION_ERROR(-20840,
        '/Length indireto aponta para objeto ausente (' || l_lid || ')');
    END IF;
    IF p_src.objstm.EXISTS(l_lid) THEN
      l_lenval := p_src.objstm(l_lid);      -- /Length dentro de um ObjStm
    ELSE
      pdf_obj_extent(p_src, l_lid, l_ls, l_le, l_ld, l_lz);
      l_lenval := pdf_read(p_src.doc, l_ls, l_ld - l_ls);
      l_lenval := SUBSTRB(l_lenval, INSTRB(l_lenval, 'obj') + 3);
    END IF;
    l_len := TO_NUMBER(TRIM(TRANSLATE(l_lenval, CHR(10) || CHR(13) || CHR(9) || 'endobj',
                                      '   ')));
  ELSE
    l_len := TO_NUMBER(TRIM(l_lenval));
  END IF;

  l_data := l_off + l_ps + 5;                        -- logo após 'stream'
  IF pdf_read(p_src.doc, l_data, 2) = CHR(13) || CHR(10) THEN
    l_data := l_data + 2;
  ELSIF pdf_read(p_src.doc, l_data, 1) IN (CHR(10), CHR(13)) THEN
    l_data := l_data + 1;
  END IF;

  l_after := DBMS_LOB.INSTR(p_src.doc, UTL_RAW.CAST_TO_RAW('endobj'),
                            l_data + l_len + 1, 1);
  IF l_after = 0 THEN
    RAISE_APPLICATION_ERROR(-20806,
      'endobj nao encontrado apos o stream do objeto ' || p_oid);
  END IF;
  o_end      := l_after + 5;
  -- INÍCIO do payload, não o fim: o copiador lê [start, dict_end) como texto e
  -- cópia [dict_end, end) byte a byte. Com o fim aqui, o payload entrava no
  -- VARCHAR2 e passava por pdf_scan_refs — corrompendo stream binário (imagem,
  -- Flate) e fazendo pdf_obj_body recusar qualquer objeto com stream acima de
  -- co_pdf_dict_limit. Os testes não pegaram porque usam PDFs pequenos, de
  -- texto e sem compressão.
  o_dict_end := l_data;
  o_len      := l_len;
END pdf_obj_extent;

--------------------------------------------------------------------------------
-- pdf_obj_body: porção ASCII do objeto, já sem o cabeçalho 'N G obj'
--------------------------------------------------------------------------------
FUNCTION pdf_obj_body(p_src IN pdf_source_rec, p_oid IN PLS_INTEGER)
  RETURN VARCHAR2 IS
  l_start PLS_INTEGER;
  l_end   PLS_INTEGER;
  l_dend  PLS_INTEGER;
  l_slen  PLS_INTEGER;
  l_raw   VARCHAR2(32767);
  l_i     PLS_INTEGER := 1;
  l_n     PLS_INTEGER;
BEGIN
  -- Objeto de object stream: o corpo já foi materializado na carga, e não há
  -- cabeçalho 'N G obj' a pular — a especificação proíbe que ele apareça lá
  -- dentro.
  IF p_src.objstm.EXISTS(p_oid) THEN
    RETURN p_src.objstm(p_oid);
  END IF;
  pdf_obj_extent(p_src, p_oid, l_start, l_end, l_dend, l_slen);
  IF l_dend - l_start > co_pdf_dict_limit THEN
    RAISE_APPLICATION_ERROR(-20841,
      'Dicionario do objeto ' || p_oid || ' excede ' || co_pdf_dict_limit ||
      ' bytes; nao e possivel renumerar as referencias.');
  END IF;
  l_raw := pdf_read(p_src.doc, l_start, l_dend - l_start);
  l_n   := NVL(LENGTHB(l_raw), 0);

  -- pula '\s* N \s+ G \s+ obj'
  WHILE l_i <= l_n AND pdf_is_ws(SUBSTRB(l_raw, l_i, 1)) LOOP l_i := l_i + 1; END LOOP;
  WHILE l_i <= l_n AND SUBSTRB(l_raw, l_i, 1) BETWEEN '0' AND '9' LOOP l_i := l_i + 1; END LOOP;
  WHILE l_i <= l_n AND pdf_is_ws(SUBSTRB(l_raw, l_i, 1)) LOOP l_i := l_i + 1; END LOOP;
  WHILE l_i <= l_n AND SUBSTRB(l_raw, l_i, 1) BETWEEN '0' AND '9' LOOP l_i := l_i + 1; END LOOP;
  WHILE l_i <= l_n AND pdf_is_ws(SUBSTRB(l_raw, l_i, 1)) LOOP l_i := l_i + 1; END LOOP;
  IF SUBSTRB(l_raw, l_i, 3) = 'obj' THEN
    l_i := l_i + 3;
  ELSE
    l_i := 1;                                        -- cabeçalho inesperado
  END IF;
  RETURN SUBSTRB(l_raw, l_i);
END pdf_obj_body;

--------------------------------------------------------------------------------
-- pdf_resolver: o valor, ou o corpo do objeto quando ele é uma referência
-- 'N G R' a um objeto que existe na origem. Destino e /Annots podem vir
-- indiretos, e é o conteúdo que interessa. Sai sem o branco das pontas (o
-- corpo de um objeto começa com a quebra de linha depois do 'obj').
--------------------------------------------------------------------------------
FUNCTION pdf_resolver(p_src IN pdf_source_rec, p_val IN VARCHAR2)
  RETURN VARCHAR2 IS
  l_id PLS_INTEGER;
  l_v  VARCHAR2(32767) := p_val;
BEGIN
  IF REGEXP_LIKE(l_v, '^\s*[0-9]+\s+[0-9]+\s+R\s*$') THEN
    l_id := TO_NUMBER(REGEXP_SUBSTR(l_v, '[0-9]+'));
    IF p_src.xref.EXISTS(l_id) THEN
      l_v := REGEXP_REPLACE(pdf_obj_body(p_src, l_id), 'endobj\s*$', '');
    END IF;
  END IF;
  RETURN REGEXP_REPLACE(l_v, '^\s+|\s+$', '');
END pdf_resolver;

--------------------------------------------------------------------------------
-- pdf_link_fora: a anotação leva para uma página que não está no resultado?
--
-- Lê o destino do /Dest, ou do /D de uma ação /GoTo. Destino explícito
-- ('[N 0 R /XYZ ...]') vale enquanto a página dele estiver entre as
-- escolhidas. Destino por nome depende do /Dests ou do /Names do catálogo, que
-- o resultado não leva: fica sem alvo, e também conta como fora. Anotação sem
-- destino interno (URI, GoToR, nota) não é link para página: fica.
--------------------------------------------------------------------------------
FUNCTION pdf_link_fora(
  p_src   IN pdf_source_rec,
  p_oid   IN PLS_INTEGER,
  p_sel   IN tbool,
  p_todas IN tbool
) RETURN BOOLEAN IS
  l_b  VARCHAR2(32767);
  l_a  VARCHAR2(32767);
  l_v  VARCHAR2(32767);
  l_id PLS_INTEGER;
BEGIN
  IF NOT p_src.xref.EXISTS(p_oid) THEN
    RETURN FALSE;
  END IF;
  l_b := pdf_obj_body(p_src, p_oid);
  l_v := pdf_dict_value(l_b, '/Dest');
  -- o pdf_dict_value não lê string: chave presente sem valor lido é um
  -- destino por nome em string, '(capitulo)' ou '<...>'
  IF l_v IS NULL AND pdf_key_pos(l_b, '/Dest') > 0 THEN
    RETURN TRUE;
  END IF;
  IF l_v IS NULL THEN
    l_a := pdf_dict_value(l_b, '/A');
    IF l_a IS NULL THEN
      RETURN FALSE;
    END IF;
    l_a := pdf_resolver(p_src, l_a);
    IF NVL(pdf_dict_value(l_a, '/S'), '-') <> '/GoTo' THEN
      RETURN FALSE;
    END IF;
    l_v := pdf_dict_value(l_a, '/D');
    IF l_v IS NULL THEN
      RETURN pdf_key_pos(l_a, '/D') > 0;          -- nome em string, ou nada
    END IF;
  END IF;
  l_v := pdf_resolver(p_src, l_v);
  IF SUBSTRB(l_v, 1, 1) <> '[' THEN
    RETURN TRUE;                                  -- destino por nome
  END IF;
  l_id := TO_NUMBER(REGEXP_SUBSTR(l_v, '^\[\s*([0-9]+)\s+[0-9]+\s+R', 1, 1, NULL, 1));
  RETURN l_id IS NOT NULL AND p_todas.EXISTS(l_id) AND NOT p_sel.EXISTS(l_id);
END pdf_link_fora;

--------------------------------------------------------------------------------
-- pdf_annots_filtrar: a página sem os links que ficariam pendurados (#22)
--
-- Tira do /Annots as anotações que pdf_link_fora aponta. Sem nada a tirar, o
-- dicionário volta como veio, byte a byte; com algo, o /Annots passa a ser um
-- array direto só com as que ficam (e some, se nenhuma ficar). Um /Annots com
-- anotação direta ('<< ... >>' dentro do array) não é mexido: é raro, e
-- reescrevê-lo pediria um analisador de array que a base não tem.
--------------------------------------------------------------------------------
FUNCTION pdf_annots_filtrar(
  p_src   IN pdf_source_rec,
  p_d     IN VARCHAR2,
  p_sel   IN tbool,
  p_todas IN tbool
) RETURN VARCHAR2 IS
  l_arr   VARCHAR2(32767);
  l_ref   VARCHAR2(40);
  l_ficam VARCHAR2(32767);
  l_tirou BOOLEAN := FALSE;
  l_i     PLS_INTEGER := 1;
  l_d     VARCHAR2(32767);
  l_p     PLS_INTEGER;
BEGIN
  l_arr := pdf_dict_value(p_d, '/Annots');
  IF l_arr IS NULL THEN
    RETURN p_d;
  END IF;
  l_arr := pdf_resolver(p_src, l_arr);
  IF SUBSTRB(l_arr, 1, 1) <> '[' OR INSTRB(l_arr, '<<') > 0 THEN
    RETURN p_d;
  END IF;
  LOOP
    l_ref := REGEXP_SUBSTR(l_arr, '[0-9]+\s+[0-9]+\s+R', 1, l_i);
    EXIT WHEN l_ref IS NULL;
    IF pdf_link_fora(p_src, TO_NUMBER(REGEXP_SUBSTR(l_ref, '[0-9]+')), p_sel, p_todas) THEN
      l_tirou := TRUE;
    ELSE
      l_ficam := l_ficam || ' ' || l_ref;
    END IF;
    l_i := l_i + 1;
  END LOOP;
  IF NOT l_tirou THEN
    RETURN p_d;
  END IF;
  l_d := pdf_strip_key(p_d, '/Annots');
  IF l_ficam IS NOT NULL THEN
    l_p := INSTRB(l_d, '<<');
    l_d := SUBSTRB(l_d, 1, l_p + 1) || '/Annots [' || LTRIM(l_ficam) || '] '
        || SUBSTRB(l_d, l_p + 2);
  END IF;
  RETURN l_d;
END pdf_annots_filtrar;

--------------------------------------------------------------------------------
-- pdf_page_body: dicionário final da página
--
-- /Parent e removido (a árvore será reconstruida) e a herança de /MediaBox,
-- /Resources, /CropBox e /Rotate e materializada. A referência ao novo no
-- /Pages não entra aqui: ela e inserida DEPOIS da renumeração, senão o próprio
-- '2 0 R' seria deslocado junto. p_sel e p_todas são as páginas escolhidas e
-- todas as da origem: com elas, os links para página fora do resultado saem.
--------------------------------------------------------------------------------
FUNCTION pdf_page_body(
  p_src   IN pdf_source_rec,
  p_oid   IN PLS_INTEGER,
  p_sel   IN tbool,
  p_todas IN tbool
) RETURN VARCHAR2 IS
  l_d VARCHAR2(32767);

  -- inject: acrescenta uma entrada ao dicionário l_d, e só se ela ainda não
  -- existir -- sobrescrever uma entrada do arquivo de origem mudaria o
  -- documento, e aqui só se completa o que falta.
  PROCEDURE inject(p_key IN VARCHAR2, p_val IN VARCHAR2) IS
    l_p PLS_INTEGER;
  BEGIN
    IF p_val IS NULL OR pdf_dict_value(l_d, p_key) IS NOT NULL THEN
      RETURN;
    END IF;
    l_p := INSTRB(l_d, '<<');
    IF l_p > 0 THEN
      l_d := SUBSTRB(l_d, 1, l_p + 1) || p_key || ' ' || p_val || ' '
          || SUBSTRB(l_d, l_p + 2);
    END IF;
  END inject;
BEGIN
  l_d := pdf_strip_key(pdf_obj_body(p_src, p_oid), '/Parent');
  l_d := pdf_annots_filtrar(p_src, l_d, p_sel, p_todas);
  IF p_src.rot_force.EXISTS(p_oid) AND p_src.rot_force(p_oid) IS NOT NULL THEN
    l_d := pdf_strip_key(l_d, '/Rotate');
    inject('/Rotate', p_src.rot_force(p_oid));
  END IF;
  inject('/MediaBox',  p_src.media(p_oid));
  inject('/Resources', p_src.resources(p_oid));
  inject('/CropBox',   p_src.cropbox(p_oid));
  inject('/Rotate',    p_src.rotate(p_oid));
  RETURN l_d;
END pdf_page_body;

--------------------------------------------------------------------------------
-- pdf_walk_pages: achata a árvore de páginas resolvendo os atributos herdados
--------------------------------------------------------------------------------
PROCEDURE pdf_walk_pages(
  p_src   IN OUT NOCOPY pdf_source_rec,
  p_oid   IN PLS_INTEGER,
  p_media IN VARCHAR2,
  p_res   IN VARCHAR2,
  p_crop  IN VARCHAR2,
  p_rot   IN VARCHAR2,
  p_depth IN PLS_INTEGER
) IS
  l_d     VARCHAR2(32767);
  l_kids  VARCHAR2(32767);
  l_media VARCHAR2(32767);
  l_res   VARCHAR2(32767);
  l_crop  VARCHAR2(32767);
  l_rot   VARCHAR2(32767);
  l_ids   tpi;
  l_n     PLS_INTEGER;
BEGIN
  IF p_depth > 32 THEN
    RAISE_APPLICATION_ERROR(-20842, 'Arvore de paginas profunda demais (>32)');
  END IF;
  IF NOT p_src.xref.EXISTS(p_oid) THEN
    RAISE_APPLICATION_ERROR(-20805, 'No da arvore de paginas ausente: ' || p_oid);
  END IF;

  l_d     := pdf_obj_body(p_src, p_oid);
  l_media := NVL(pdf_dict_value(l_d, '/MediaBox'),  p_media);
  l_res   := NVL(pdf_dict_value(l_d, '/Resources'), p_res);
  l_crop  := NVL(pdf_dict_value(l_d, '/CropBox'),   p_crop);
  l_rot   := NVL(pdf_dict_value(l_d, '/Rotate'),    p_rot);

  l_kids := pdf_dict_value(l_d, '/Kids');

  -- folha: sem /Kids e uma página (mais confiável que confiar na ordem de /Type)
  IF l_kids IS NULL THEN
    l_n := p_src.pages.COUNT + 1;
    p_src.pages(l_n)         := p_oid;
    p_src.media(p_oid)       := l_media;
    p_src.resources(p_oid)   := l_res;
    p_src.cropbox(p_oid)     := l_crop;
    p_src.rotate(p_oid)      := l_rot;
    RETURN;
  END IF;

  pdf_collect_refs(l_kids, l_ids);
  FOR i IN 1 .. l_ids.COUNT LOOP
    pdf_walk_pages(p_src, l_ids(i), l_media, l_res, l_crop, l_rot, p_depth + 1);
  END LOOP;
END pdf_walk_pages;

--------------------------------------------------------------------------------
-- xref em stream e object streams (PDF 1.5+)
--
-- Validado contra o MuPDF: 43 de 43 arquivos com xref em stream abriram e
-- devolveram as páginas certas.
--
-- A partir do PDF 1.5 a xref deixou de ser tabela de texto e virou um objeto
-- com stream (/Type /XRef), comprimido; e os objetos sem stream foram para
-- dentro de object streams (/Type /ObjStm), também comprimidos. Nesses
-- arquivos um objeto não fica num offset do arquivo: fica dentro do stream de
-- outro objeto. Era o que o ORA-20843 recusava, e com ele iam merge, extract,
-- marca d'água e overlay sobre documento de terceiro.
--------------------------------------------------------------------------------

--------------------------------------------------------------------------------
-- pdf_be: inteiro big-endian de p_len bytes lidos de p_dados (offset base 0)
--
-- NUMBER, e não PLS_INTEGER: /W admite campo de 8 bytes, e mesmo o offset de um
-- arquivo grande passa de 2147483647 em teoria.
--------------------------------------------------------------------------------
FUNCTION pdf_be(p_dados IN BLOB, p_off IN PLS_INTEGER, p_len IN PLS_INTEGER)
  RETURN NUMBER IS
BEGIN
  IF p_len <= 0 THEN
    RETURN 0;
  END IF;
  RETURN TO_NUMBER(RAWTOHEX(DBMS_LOB.SUBSTR(p_dados, p_len, p_off + 1)),
                   RPAD('X', p_len * 2, 'X'));
END pdf_be;

--------------------------------------------------------------------------------
-- pdf_ints: todos os inteiros de um texto ('[0 11 20 3]', '5 0 8 42')
--------------------------------------------------------------------------------
PROCEDURE pdf_ints(p_txt IN VARCHAR2, o_out IN OUT NOCOPY tpi) IS
  l_n PLS_INTEGER := NVL(LENGTHB(p_txt), 0);
  l_i PLS_INTEGER := 1;
  l_j PLS_INTEGER;
BEGIN
  o_out.DELETE;
  WHILE l_i <= l_n LOOP
    IF SUBSTRB(p_txt, l_i, 1) BETWEEN '0' AND '9' THEN
      l_j := l_i;
      WHILE l_j <= l_n AND SUBSTRB(p_txt, l_j, 1) BETWEEN '0' AND '9' LOOP
        l_j := l_j + 1;
      END LOOP;
      o_out(o_out.COUNT + 1) := TO_NUMBER(SUBSTRB(p_txt, l_i, l_j - l_i));
      l_i := l_j;
    ELSE
      l_i := l_i + 1;
    END IF;
  END LOOP;
END pdf_ints;

--------------------------------------------------------------------------------
-- pdf_undo_pred: desfaz o predictor do /DecodeParms
--
-- O predictor NÃO é compressão: é uma transformação aplicada antes do deflate
-- para que colunas parecidas virem zeros. Sem desfazê-la o inflate devolve
-- bytes limpos e ERRADOS — offsets plausíveis apontando para o lugar errado.
-- Mesmo gênero do inflate com os bits ao contrário: não quebra, mente.
--
-- O número no dicionário (12, quase sempre) e só o padrão que o compressor
-- usou; quem manda e o byte de filtro no início de CADA linha. Por isso os
-- cinco filtros do PNG precisam existir aqui.
--------------------------------------------------------------------------------
PROCEDURE pdf_undo_pred(
  p_dados IN OUT NOCOPY BLOB,
  p_pred  IN            PLS_INTEGER,
  p_cores IN            PLS_INTEGER,
  p_bpc   IN            PLS_INTEGER,
  p_cols  IN            PLS_INTEGER
) IS
  l_linha PLS_INTEGER;
  l_bpp   PLS_INTEGER;
  l_tot   PLS_INTEGER := NVL(DBMS_LOB.GETLENGTH(p_dados), 0);
  l_p     PLS_INTEGER := 1;          -- base 1, para DBMS_LOB
  l_hex   VARCHAR2(32767);
  l_filtro PLS_INTEGER;
  l_cur   tpi;
  l_ant   tpi;
  l_esq   PLS_INTEGER;
  l_cima  PLS_INTEGER;
  l_diag  PLS_INTEGER;
  l_pp    PLS_INTEGER;
  l_pa    PLS_INTEGER;
  l_pb    PLS_INTEGER;
  l_pc    PLS_INTEGER;
  l_pred  PLS_INTEGER;
  l_out   BLOB;
  l_saida VARCHAR2(32767);
BEGIN
  IF p_pred IS NULL OR p_pred = 1 THEN
    RETURN;
  END IF;
  IF p_pred < 10 THEN
    -- 2 e o preditor TIFF, definido para imagem. Tratá-lo como 1 devolveria
    -- offsets errados sem nenhum sinal; recusar sai mais barato.
    RAISE_APPLICATION_ERROR(-20848,
      'xref em stream: /Predictor ' || p_pred || ' (TIFF) nao suportado.');
  END IF;

  l_bpp   := GREATEST(1, CEIL(p_cores * p_bpc / 8));
  l_linha := CEIL(p_cols * p_cores * p_bpc / 8);
  IF l_linha < 1 OR l_linha > 16000 THEN
    -- Serve a xref em stream E ao PNG: a linha vira hexadecimal num VARCHAR2,
    -- que só tem 32767 caracteres.
    RAISE_APPLICATION_ERROR(-20848,
      'Linha de predictor de ' || l_linha || ' bytes (teto 16000).');
  END IF;
  IF MOD(l_tot, l_linha + 1) != 0 THEN
    RAISE_APPLICATION_ERROR(-20848,
      'xref em stream: ' || l_tot || ' bytes nao dividem pela linha de '
      || (l_linha + 1) || ' do predictor.');
  END IF;

  FOR i IN 1 .. l_linha LOOP
    l_ant(i) := 0;
  END LOOP;

  DBMS_LOB.CREATETEMPORARY(l_out, TRUE);
  WHILE l_p <= l_tot LOOP
    l_hex := RAWTOHEX(DBMS_LOB.SUBSTR(p_dados, l_linha + 1, l_p));
    l_p   := l_p + l_linha + 1;
    l_filtro := TO_NUMBER(SUBSTR(l_hex, 1, 2), 'XX');
    FOR i IN 1 .. l_linha LOOP
      l_cur(i) := TO_NUMBER(SUBSTR(l_hex, i * 2 + 1, 2), 'XX');
    END LOOP;

    FOR i IN 1 .. l_linha LOOP
      l_esq  := CASE WHEN i > l_bpp THEN l_cur(i - l_bpp) ELSE 0 END;
      l_cima := l_ant(i);
      l_diag := CASE WHEN i > l_bpp THEN l_ant(i - l_bpp) ELSE 0 END;
      CASE l_filtro
        WHEN 0 THEN l_pred := 0;                          -- None
        WHEN 1 THEN l_pred := l_esq;                      -- Sub
        WHEN 2 THEN l_pred := l_cima;                     -- Up
        WHEN 3 THEN l_pred := FLOOR((l_esq + l_cima) / 2); -- Average
        WHEN 4 THEN                                       -- Paeth
          l_pp := l_esq + l_cima - l_diag;
          l_pa := ABS(l_pp - l_esq);
          l_pb := ABS(l_pp - l_cima);
          l_pc := ABS(l_pp - l_diag);
          IF l_pa <= l_pb AND l_pa <= l_pc THEN
            l_pred := l_esq;
          ELSIF l_pb <= l_pc THEN
            l_pred := l_cima;
          ELSE
            l_pred := l_diag;
          END IF;
        ELSE
          RAISE_APPLICATION_ERROR(-20848,
            'xref em stream: filtro PNG ' || l_filtro || ' invalido.');
      END CASE;
      l_cur(i) := MOD(l_cur(i) + l_pred, 256);
    END LOOP;

    l_saida := NULL;
    FOR i IN 1 .. l_linha LOOP
      l_saida := l_saida || PL_FPDF_UTIL.hex_do_byte(l_cur(i));
      l_ant(i) := l_cur(i);
    END LOOP;
    DBMS_LOB.WRITEAPPEND(l_out, l_linha, HEXTORAW(l_saida));
  END LOOP;

  IF NVL(DBMS_LOB.GETLENGTH(p_dados), 0) > 0 THEN
    DBMS_LOB.TRIM(p_dados, 0);
  END IF;
  IF DBMS_LOB.GETLENGTH(l_out) > 0 THEN
    DBMS_LOB.COPY(p_dados, l_out, DBMS_LOB.GETLENGTH(l_out), 1, 1);
  END IF;
  DBMS_LOB.FREETEMPORARY(l_out);
END pdf_undo_pred;

--------------------------------------------------------------------------------
-- pdf_stream_data: dicionário e payload JA descomprimido do objeto em p_off
--
-- Espelha pdf_obj_extent, mas para um offset conhecido e sem consultar a xref:
-- aqui ela ainda não existe — e justamente o que se esta montando. Por isso
-- /Length indireto e recusado: o leitor precisaria da xref para achar o
-- /Length que da a xref. Nenhum produtor grava assim.
--------------------------------------------------------------------------------
PROCEDURE pdf_stream_data(
  p_doc   IN            BLOB,
  p_off   IN            PLS_INTEGER,
  o_dic   OUT           VARCHAR2,
  o_dados IN OUT NOCOPY BLOB,
  -- Decifragem opcional do payload. Vale só para o object stream: num PDF
  -- cifrado ele vem cifrado, e inflar sem decifrar devolve erro ou lixo. A
  -- ordem importa e e esta — decifrar, depois inflar, depois o predictor —
  -- porque a cifra e aplicada por ultimo na gravação.
  p_chave IN            RAW DEFAULT NULL,
  p_aes   IN            BOOLEAN DEFAULT FALSE,
  p_r6    IN            BOOLEAN DEFAULT FALSE,
  p_oid   IN            PLS_INTEGER DEFAULT NULL
) IS
  l_head VARCHAR2(32767);
  l_ps   PLS_INTEGER;
  l_len  PLS_INTEGER;
  l_val  VARCHAR2(200);
  l_ini  PLS_INTEGER;
  l_cru  BLOB;
  l_filt VARCHAR2(200);
  l_parm VARCHAR2(4000);
  l_pred VARCHAR2(50);
  l_ok   RAW(32);
  l_lim  BLOB;
BEGIN
  l_head := pdf_read(p_doc, p_off, 32767);
  l_ps   := INSTRB(l_head, 'stream');
  IF l_ps = 0 THEN
    RAISE_APPLICATION_ERROR(-20843,
      'xref em stream: objeto em ' || p_off || ' nao tem stream.');
  END IF;
  o_dic := SUBSTRB(l_head, 1, l_ps - 1);

  l_val := pdf_dict_value(o_dic, '/Length');
  IF l_val IS NULL THEN
    RAISE_APPLICATION_ERROR(-20843,
      'xref em stream: /Length ausente no objeto em ' || p_off || '.');
  END IF;
  IF INSTRB(l_val, 'R') > 0 THEN
    RAISE_APPLICATION_ERROR(-20843,
      'xref em stream: /Length indireto no objeto em ' || p_off
      || ' — seria preciso a xref para ler a propria xref.');
  END IF;
  l_len := TO_NUMBER(TRIM(l_val));

  l_ini := p_off + l_ps + 5;                     -- logo após 'stream'
  IF pdf_read(p_doc, l_ini, 2) = CHR(13) || CHR(10) THEN
    l_ini := l_ini + 2;
  ELSIF pdf_read(p_doc, l_ini, 1) IN (CHR(10), CHR(13)) THEN
    l_ini := l_ini + 1;
  END IF;

  IF NVL(DBMS_LOB.GETLENGTH(o_dados), 0) > 0 THEN
    DBMS_LOB.TRIM(o_dados, 0);
  END IF;

  -- payload cru, já decifrado se for o caso
  DBMS_LOB.CREATETEMPORARY(l_cru, TRUE);
  IF l_len > 0 THEN
    IF p_chave IS NULL THEN
      DBMS_LOB.COPY(l_cru, p_doc, l_len, 1, l_ini + 1);
    ELSE
      -- No R6 (AES-256) NÃO há chave por objeto: a do arquivo e usada direto.
      l_ok := CASE WHEN p_r6 THEN p_chave
                   WHEN p_aes THEN PL_FPDF_UTIL.aes_chave_objeto(p_chave, p_oid, 0)
                   ELSE compute_object_key(p_chave, p_oid, 0,
                                           UTL_RAW.LENGTH(p_chave) * 8) END;
      DBMS_LOB.CREATETEMPORARY(l_lim, TRUE);
      DBMS_LOB.COPY(l_lim, p_doc, l_len, 1, l_ini + 1);
      IF p_aes OR p_r6 THEN
        PL_FPDF_UTIL.aes_cbc_decifrar(l_ok, l_lim, l_cru);
      ELSE
        PL_FPDF_UTIL.crypto_rc4_blob(l_lim, l_ok, l_cru);
      END IF;
      DBMS_LOB.FREETEMPORARY(l_lim);
    END IF;
  END IF;

  l_filt := pdf_dict_value(o_dic, '/Filter');
  IF l_filt IS NULL THEN
    IF DBMS_LOB.GETLENGTH(l_cru) > 0 THEN
      DBMS_LOB.COPY(o_dados, l_cru, DBMS_LOB.GETLENGTH(l_cru), 1, 1);
    END IF;
    DBMS_LOB.FREETEMPORARY(l_cru);
  ELSIF INSTRB(l_filt, '/FlateDecode') > 0 AND INSTRB(l_filt, '/', 1, 2) = 0 THEN
    PL_FPDF_UTIL.inflate(l_cru, o_dados);
    DBMS_LOB.FREETEMPORARY(l_cru);
  ELSE
    DBMS_LOB.FREETEMPORARY(l_cru);
    RAISE_APPLICATION_ERROR(-20843,
      'xref em stream: /Filter ' || l_filt || ' nao suportado (so FlateDecode).');
  END IF;

  l_parm := pdf_dict_value(o_dic, '/DecodeParms');
  IF l_parm IS NOT NULL AND l_parm != 'null' THEN
    l_pred := pdf_dict_value(l_parm, '/Predictor');
    IF l_pred IS NOT NULL THEN
      pdf_undo_pred(o_dados, TO_NUMBER(TRIM(l_pred)),
        NVL(TO_NUMBER(TRIM(pdf_dict_value(l_parm, '/Colors'))), 1),
        NVL(TO_NUMBER(TRIM(pdf_dict_value(l_parm, '/BitsPerComponent'))), 8),
        NVL(TO_NUMBER(TRIM(pdf_dict_value(l_parm, '/Columns'))), 1));
    END IF;
  END IF;
END pdf_stream_data;

--------------------------------------------------------------------------------
-- pdf_xref_stream: lê uma seção de xref que é um objeto /Type /XRef
--
-- Os três tipos de entrada:
--   0  objeto livre — ignorado
--   1  objeto no arquivo: campo2 = offset, campo3 = geração
--   2  objeto DENTRO de um object stream: campo2 = id do stream,
--      campo3 = índice dentro dele
--
-- O trailer devolvido e o próprio dicionário do objeto: e lá que estão /Root,
-- /Prev e /Encrypt.
--------------------------------------------------------------------------------
PROCEDURE pdf_xref_stream(
  p_doc     IN            BLOB,
  p_off     IN            PLS_INTEGER,
  p_src     IN OUT NOCOPY pdf_source_rec,
  p_stm     IN OUT NOCOPY tpi,       -- id do objeto => id do object stream
  o_trailer OUT           VARCHAR2
) IS
  l_dados BLOB;
  l_w     tpi;
  l_ind   tpi;
  l_larg  PLS_INTEGER;
  l_tot   PLS_INTEGER;
  l_p     PLS_INTEGER := 0;          -- base 0, dentro do stream já aberto
  l_ini   PLS_INTEGER;
  l_qtd   PLS_INTEGER;
  l_oid   PLS_INTEGER;
  l_tipo  PLS_INTEGER;
  l_a     NUMBER;
  l_b     NUMBER;
  l_ent   xref_entry_rec;
  l_size  VARCHAR2(50);
BEGIN
  DBMS_LOB.CREATETEMPORARY(l_dados, TRUE);
  pdf_stream_data(p_doc, p_off, o_trailer, l_dados);

  -- NVL de propósito: /Type ausente devolve NULL, `NULL != '/XRef'` e NULL, e
  -- um IF com NULL não dispara — a verificação passaria em branco.
  IF NVL(pdf_dict_value(o_trailer, '/Type'), 'x') != '/XRef' THEN
    RAISE_APPLICATION_ERROR(-20843,
      'xref em stream: objeto em ' || p_off || ' nao e /Type /XRef.');
  END IF;

  pdf_ints(pdf_dict_value(o_trailer, '/W'), l_w);
  IF l_w.COUNT < 3 THEN
    RAISE_APPLICATION_ERROR(-20843, 'xref em stream: /W invalido.');
  END IF;
  IF l_w(1) > 8 OR l_w(2) > 8 OR l_w(3) > 8 THEN
    RAISE_APPLICATION_ERROR(-20843,
      'xref em stream: campo de /W acima de 8 bytes.');
  END IF;
  l_larg := l_w(1) + l_w(2) + l_w(3);
  IF l_larg = 0 THEN
    RAISE_APPLICATION_ERROR(-20843, 'xref em stream: /W todo zerado.');
  END IF;
  l_tot := NVL(DBMS_LOB.GETLENGTH(l_dados), 0);
  IF MOD(l_tot, l_larg) != 0 THEN
    RAISE_APPLICATION_ERROR(-20843,
      'xref em stream: ' || l_tot || ' bytes nao dividem por /W = ' || l_larg
      || '. Predictor nao desfeito, ou stream truncado.');
  END IF;

  pdf_ints(pdf_dict_value(o_trailer, '/Index'), l_ind);
  IF l_ind.COUNT = 0 THEN
    l_size := pdf_dict_value(o_trailer, '/Size');
    IF l_size IS NULL THEN
      RAISE_APPLICATION_ERROR(-20843,
        'xref em stream: nem /Index nem /Size.');
    END IF;
    l_ind(1) := 0;
    l_ind(2) := TO_NUMBER(TRIM(l_size));
  END IF;

  l_ent.in_use := TRUE;
  FOR f IN 1 .. FLOOR(l_ind.COUNT / 2) LOOP
    l_ini := l_ind(f * 2 - 1);
    l_qtd := l_ind(f * 2);
    FOR i IN 0 .. l_qtd - 1 LOOP
      IF l_p + l_larg > l_tot THEN
        RAISE_APPLICATION_ERROR(-20843,
          'xref em stream: mais curta que o /Index declara.');
      END IF;
      -- Campo de largura zero não ocupa espaço: vale o default. Para o campo
      -- do TIPO o default e 1, não 0 — trocar isso faz o arquivo inteiro virar
      -- "objetos livres" em silêncio.
      IF l_w(1) = 0 THEN
        l_tipo := 1;
      ELSE
        l_tipo := pdf_be(l_dados, l_p, l_w(1));
      END IF;
      l_a := CASE WHEN l_w(2) = 0 THEN 0
                  ELSE pdf_be(l_dados, l_p + l_w(1), l_w(2)) END;
      l_b := CASE WHEN l_w(3) = 0 THEN 0
                  ELSE pdf_be(l_dados, l_p + l_w(1) + l_w(2), l_w(3)) END;
      l_p := l_p + l_larg;
      l_oid := l_ini + i;

      -- a seção mais recente vence: não sobrescreve o que já foi lido
      IF NOT p_src.xref.EXISTS(l_oid) THEN
        IF l_tipo = 1 THEN
          l_ent.offset     := l_a;
          l_ent.generation := l_b;
          p_src.xref(l_oid) := l_ent;
        ELSIF l_tipo = 2 THEN
          -- Sem offset no arquivo: o corpo será materializado depois, quando o
          -- object stream for aberto. O id entra na xref assim mesmo para que
          -- os xref.EXISTS() do copiador continuem valendo.
          l_ent.offset     := NULL;
          l_ent.generation := 0;
          p_src.xref(l_oid) := l_ent;
          p_stm(l_oid) := l_a;
        END IF;
      END IF;
    END LOOP;
  END LOOP;
  DBMS_LOB.FREETEMPORARY(l_dados);
END pdf_xref_stream;

--------------------------------------------------------------------------------
-- pdf_objstm_load: materializa os objetos de um /Type /ObjStm
--
-- /N pares de inteiros (id offset) no início, corpo a partir de /First, offsets
-- relativos a ele. Nenhum objeto de dentro pode ter stream — a especificação
-- proíbe —, então o que sai daqui e texto, exatamente o que pdf_obj_body
-- devolveria se ele estivesse solto no arquivo.
--
-- Um ObjStm e aberto UMA vez, mesmo guardando cinquenta objetos:
-- descomprimir por objeto seria o custo dominante da carga em PL/SQL.
--------------------------------------------------------------------------------
PROCEDURE pdf_objstm_load(
  p_src     IN OUT NOCOPY pdf_source_rec,
  p_stm_oid IN            PLS_INTEGER,
  p_stm     IN            tpi,
  p_chave   IN            RAW DEFAULT NULL,
  p_aes     IN            BOOLEAN DEFAULT FALSE,
  p_r6      IN            BOOLEAN DEFAULT FALSE
) IS
  l_dic   VARCHAR2(32767);
  l_dados BLOB;
  l_n     PLS_INTEGER;
  l_first PLS_INTEGER;
  l_tot   PLS_INTEGER;
  l_pares tpi;
  l_oid   PLS_INTEGER;
  l_ini   PLS_INTEGER;
  l_fim   PLS_INTEGER;
BEGIN
  IF NOT p_src.xref.EXISTS(p_stm_oid)
     OR p_src.xref(p_stm_oid).offset IS NULL THEN
    RAISE_APPLICATION_ERROR(-20847,
      'object stream ' || p_stm_oid || ' ausente da xref.');
  END IF;

  DBMS_LOB.CREATETEMPORARY(l_dados, TRUE);
  pdf_stream_data(p_src.doc, p_src.xref(p_stm_oid).offset, l_dic, l_dados,
                  p_chave, p_aes, p_r6, p_stm_oid);
  IF NVL(pdf_dict_value(l_dic, '/Type'), 'x') != '/ObjStm' THEN
    RAISE_APPLICATION_ERROR(-20847,
      'objeto ' || p_stm_oid || ' nao e /Type /ObjStm.');
  END IF;

  l_n     := TO_NUMBER(TRIM(pdf_dict_value(l_dic, '/N')));
  l_first := TO_NUMBER(TRIM(pdf_dict_value(l_dic, '/First')));
  IF l_n IS NULL OR l_first IS NULL THEN
    RAISE_APPLICATION_ERROR(-20847,
      'object stream ' || p_stm_oid || ' sem /N ou /First.');
  END IF;
  l_tot := NVL(DBMS_LOB.GETLENGTH(l_dados), 0);
  IF l_first > 32767 THEN
    RAISE_APPLICATION_ERROR(-20847,
      'object stream ' || p_stm_oid || ': tabela de ' || l_first
      || ' bytes nao cabe num VARCHAR2.');
  END IF;

  pdf_ints(pdf_read(l_dados, 0, l_first), l_pares);
  IF l_pares.COUNT < l_n * 2 THEN
    RAISE_APPLICATION_ERROR(-20847,
      'object stream ' || p_stm_oid || ': ' || FLOOR(l_pares.COUNT / 2)
      || ' pares, esperado ' || l_n || '.');
  END IF;

  FOR i IN 1 .. l_n LOOP
    l_oid := l_pares(i * 2 - 1);
    l_ini := l_first + l_pares(i * 2);
    l_fim := CASE WHEN i < l_n THEN l_first + l_pares(i * 2 + 2) ELSE l_tot END;
    IF l_ini > l_tot OR l_fim > l_tot OR l_fim < l_ini THEN
      RAISE_APPLICATION_ERROR(-20847,
        'object stream ' || p_stm_oid || ': offset fora do stream (objeto '
        || l_oid || ').');
    END IF;
    IF l_fim - l_ini > co_pdf_dict_limit THEN
      RAISE_APPLICATION_ERROR(-20841,
        'Dicionario do objeto ' || l_oid || ' excede ' || co_pdf_dict_limit
        || ' bytes; nao e possivel renumerar as referencias.');
    END IF;
    -- só materializa o que a xref realmente aponta para ESTE stream: um ObjStm
    -- de uma revisão antiga pode conter um objeto que já foi substituído
    IF p_stm.EXISTS(l_oid) AND p_stm(l_oid) = p_stm_oid THEN
      -- O 'endobj' entra aqui de propósito: para um objeto solto no arquivo,
      -- pdf_obj_body devolve o texto ATÉ o endobj (o extent vai até depois
      -- dele), e o copiador conta com isso — ele escreve 'N 0 obj', o corpo, e
      -- mais nada. Sem esta linha todo objeto vindo de ObjStm sairia sem
      -- fechamento, e o PDF montado não abriria.
      -- LTRIM/RTRIM com conjunto, e não TRANSLATE: os objetos dentro do stream
      -- são separados por brancos que sobram nas pontas, mas trocar CHR(10) por
      -- espaço no corpo inteiro estragaria uma string literal com quebra de
      -- linha dentro.
      p_src.objstm(l_oid) :=
        LTRIM(RTRIM(pdf_read(l_dados, l_ini, l_fim - l_ini),
                    ' ' || CHR(10) || CHR(13) || CHR(9)),
              ' ' || CHR(10) || CHR(13) || CHR(9))
        || CHR(10) || 'endobj';
    END IF;
  END LOOP;
  DBMS_LOB.FREETEMPORARY(l_dados);
END pdf_objstm_load;

--------------------------------------------------------------------------------
-- pdf_src_load: indexa um PDF de origem (xref encadeada + árvore de páginas)
--------------------------------------------------------------------------------
FUNCTION pdf_src_load(
  p_doc          IN BLOB,
  -- Chave do documento, quando a origem está CIFRADA. Só o object stream
  -- precisa dela: a xref em stream nunca e cifrada.
  p_chave        IN RAW     DEFAULT NULL,
  p_aes          IN BOOLEAN DEFAULT FALSE,
  p_r6           IN BOOLEAN DEFAULT FALSE,
  -- FALSE para a xref e NÃO abrir os object streams. Existe por causa de um
  -- ovo-e-galinha: num PDF cifrado a chave sai do /Encrypt, que sai do
  -- trailer — mas abrir os object streams para chegar lá exigiria a chave que
  -- ainda não se tem.
  p_materializar IN BOOLEAN DEFAULT TRUE,
  -- FALSE para abrir os object streams mas NÃO andar a árvore de páginas. O
  -- carimbo (HU-06) anda a árvore do jeito dele, e precisa recusar "sem
  -- páginas" só DEPOIS das outras recusas, na ordem que a referência fixa.
  p_paginas      IN BOOLEAN DEFAULT TRUE
) RETURN pdf_source_rec IS
  l_src     pdf_source_rec;
  l_size    PLS_INTEGER;
  l_tail    VARCHAR2(32767);
  l_sec     VARCHAR2(32767);
  l_off     PLS_INTEGER;
  l_pos     PLS_INTEGER;
  l_n       PLS_INTEGER;
  l_start   PLS_INTEGER;
  l_count   PLS_INTEGER;
  l_eoff    PLS_INTEGER;
  l_gen     PLS_INTEGER;
  l_type    VARCHAR2(1 BYTE);
  l_t       PLS_INTEGER;
  l_trailer VARCHAR2(32767);   -- o dicionário de uma xref em stream passa de 4000
  l_prev    VARCHAR2(200);
  l_root    PLS_INTEGER;
  l_rootval VARCHAR2(200);
  l_ent     xref_entry_rec;
  l_pages   PLS_INTEGER;
  l_ids     tpi;
  l_seen    tbool;
  l_guard   PLS_INTEGER := 0;
  l_stm     tpi;      -- objeto => object stream em que ele mora
  l_quais   tbool;    -- object streams distintos, para abrir cada um uma vez
  l_hib     VARCHAR2(200);
  l_lixo    VARCHAR2(32767);

  -- lê o próximo inteiro de l_sec a partir de l_pos, avançando l_pos
  FUNCTION nx RETURN PLS_INTEGER IS
    l_a PLS_INTEGER;
  BEGIN
    WHILE l_pos <= l_n AND pdf_is_ws(SUBSTRB(l_sec, l_pos, 1)) LOOP
      l_pos := l_pos + 1;
    END LOOP;
    l_a := l_pos;
    WHILE l_pos <= l_n AND SUBSTRB(l_sec, l_pos, 1) BETWEEN '0' AND '9' LOOP
      l_pos := l_pos + 1;
    END LOOP;
    IF l_pos = l_a THEN
      RETURN NULL;
    END IF;
    RETURN TO_NUMBER(SUBSTRB(l_sec, l_a, l_pos - l_a));
  END nx;
BEGIN
  l_src.doc := p_doc;
  l_size := NVL(DBMS_LOB.GETLENGTH(p_doc), 0);
  IF l_size = 0 THEN
    RAISE_APPLICATION_ERROR(-20801, 'PDF vazio');
  END IF;
  IF pdf_read(p_doc, 0, 5) != '%PDF-' THEN
    RAISE_APPLICATION_ERROR(-20801, 'Cabecalho %PDF- ausente');
  END IF;

  -- ultimo 'startxref' do arquivo
  l_tail := pdf_read(p_doc, GREATEST(0, l_size - 2048), 2048);
  l_n    := NVL(LENGTHB(l_tail), 0);
  l_pos  := 0;
  l_t    := INSTRB(l_tail, 'startxref');
  WHILE l_t > 0 LOOP
    l_pos := l_t;
    l_t   := INSTRB(l_tail, 'startxref', l_t + 1);
  END LOOP;
  IF l_pos = 0 THEN
    RAISE_APPLICATION_ERROR(-20802, 'startxref nao encontrado');
  END IF;
  l_sec := l_tail;
  l_pos := l_pos + 9;
  l_off := nx;
  IF l_off IS NULL THEN
    RAISE_APPLICATION_ERROR(-20802, 'startxref sem offset');
  END IF;
  l_src.startxref := l_off;

  -- percorre a cadeia de seções xref (/Prev)
  WHILE l_off IS NOT NULL AND NOT l_seen.EXISTS(l_off) LOOP
    l_seen(l_off) := TRUE;
    l_guard := l_guard + 1;
    EXIT WHEN l_guard > 64;

    l_sec := pdf_read(p_doc, l_off, 32767);
    l_n   := NVL(LENGTHB(l_sec), 0);

    -- Uma seção que não começa em 'xref' e um objeto /Type /XRef: a xref em
    -- stream do PDF 1.5+. O trailer dela e o próprio dicionário do objeto.
    IF SUBSTRB(l_sec, 1, 4) != 'xref' THEN
      pdf_xref_stream(p_doc, l_off, l_src, l_stm, l_trailer);
      IF l_rootval IS NULL THEN
        l_rootval := pdf_dict_value(l_trailer, '/Root');
      END IF;
      l_prev := pdf_dict_value(l_trailer, '/Prev');
      EXIT WHEN l_prev IS NULL;
      l_off := TO_NUMBER(TRIM(l_prev));
      CONTINUE;
    END IF;
    l_pos := 5;

    LOOP
      WHILE l_pos <= l_n AND pdf_is_ws(SUBSTRB(l_sec, l_pos, 1)) LOOP
        l_pos := l_pos + 1;
      END LOOP;
      EXIT WHEN l_pos > l_n OR SUBSTRB(l_sec, l_pos, 7) = 'trailer';
      l_start := nx;
      l_count := nx;
      EXIT WHEN l_start IS NULL OR l_count IS NULL;
      FOR i IN 0 .. l_count - 1 LOOP
        l_eoff := nx;
        l_gen  := nx;
        WHILE l_pos <= l_n AND pdf_is_ws(SUBSTRB(l_sec, l_pos, 1)) LOOP
          l_pos := l_pos + 1;
        END LOOP;
        l_type := SUBSTRB(l_sec, l_pos, 1);
        l_pos  := l_pos + 1;
        EXIT WHEN l_eoff IS NULL;
        -- a seção mais recente vence: não sobrescreve o que já foi lido
        IF l_type = 'n' AND NOT l_src.xref.EXISTS(l_start + i) THEN
          l_ent.offset     := l_eoff;
          l_ent.generation := l_gen;
          l_ent.in_use     := TRUE;
          l_src.xref(l_start + i) := l_ent;   -- atribuição do registro inteiro
        END IF;
      END LOOP;
    END LOOP;

    l_t := INSTRB(l_sec, 'trailer');
    -- Sem 'trailer' na janela E com a janela cheia, a seção xref não coube nos
    -- 32767 bytes que o pdf_read entrega: acima de ~1638 entradas (20 bytes
    -- cada) o resto da tabela foi cortado calado. Antes disto o laço saia aqui,
    -- l_rootval ficava NULL e o erro que chegava ao chamador era um
    -- '-20803 /Root não encontrado no trailer' — que aponta para o lugar
    -- errado e manda procurar defeito num PDF que está intacto.
    IF l_t = 0 AND l_n >= 32767 THEN
      RAISE_APPLICATION_ERROR(-20841,
        'Secao xref classica em ' || l_off || ' excede os 32767 bytes que se ' ||
        'consegue ler de uma vez (mais de ~1638 entradas). Este PDF nao e ' ||
        'suportado pela leitura de xref classica.');
    END IF;
    EXIT WHEN l_t = 0;
    l_trailer := SUBSTRB(l_sec, l_t, 4000);

    -- Híbrido: o trailer clássico traz /XRefStm apontando para uma xref em
    -- stream com o que o leitor antigo não enxerga. E raro, mas o Acrobat
    -- gera, e ignorá-lo perde objetos EM SILÊNCIO — a tabela clássica marca
    -- como livres justamente os que só o /XRefStm tem. Lido depois da tabela,
    -- como manda a especificação, e antes do /Prev; a regra "quem chegou
    -- primeiro vence" cuida do resto.
    l_hib := pdf_dict_value(l_trailer, '/XRefStm');
    IF l_hib IS NOT NULL THEN
      pdf_xref_stream(p_doc, TO_NUMBER(TRIM(l_hib)), l_src, l_stm, l_lixo);
    END IF;

    IF l_rootval IS NULL THEN
      l_rootval := pdf_dict_value(l_trailer, '/Root');
    END IF;
    l_prev := pdf_dict_value(l_trailer, '/Prev');
    EXIT WHEN l_prev IS NULL;
    l_off := TO_NUMBER(TRIM(l_prev));
  END LOOP;

  -- Materializa os objetos que moram dentro de object streams. Cada ObjStm e
  -- aberto uma vez só, mesmo guardando dezenas de objetos: descomprimir por
  -- objeto seria o custo dominante da carga.
  l_pos := l_stm.FIRST;
  WHILE l_pos IS NOT NULL LOOP
    l_quais(l_stm(l_pos)) := TRUE;
    l_pos := l_stm.NEXT(l_pos);
  END LOOP;
  IF p_materializar THEN
    l_pos := l_quais.FIRST;
    WHILE l_pos IS NOT NULL LOOP
      pdf_objstm_load(l_src, l_pos, l_stm, p_chave, p_aes, p_r6);
      l_pos := l_quais.NEXT(l_pos);
    END LOOP;
  END IF;

  IF l_rootval IS NULL THEN
    RAISE_APPLICATION_ERROR(-20803, '/Root nao encontrado no trailer');
  END IF;
  l_ids.DELETE;
  pdf_collect_refs(l_rootval, l_ids);
  IF l_ids.COUNT = 0 THEN
    RAISE_APPLICATION_ERROR(-20803, '/Root nao e uma referencia indireta');
  END IF;
  l_root := l_ids(1);
  l_src.root := l_root;

  l_ids.DELETE;
  pdf_collect_refs(pdf_dict_value(l_trailer, '/Info'), l_ids);
  IF l_ids.COUNT > 0 THEN
    l_src.info := l_ids(1);
  END IF;

  -- Sem materializar não há como andar a árvore de páginas: o Catalog e as
  -- próprias páginas costumam morar dentro do object stream. Quem pediu isso
  -- queria a xref e o trailer, e e o que leva.
  IF NOT p_materializar OR NOT p_paginas THEN
    RETURN l_src;
  END IF;

  l_ids.DELETE;
  pdf_collect_refs(pdf_dict_value(pdf_obj_body(l_src, l_root), '/Pages'), l_ids);
  IF l_ids.COUNT = 0 THEN
    RAISE_APPLICATION_ERROR(-20804, '/Pages nao encontrado no Catalog');
  END IF;
  l_pages := l_ids(1);

  pdf_walk_pages(l_src, l_pages, NULL, NULL, NULL, NULL, 0);
  IF l_src.pages.COUNT = 0 THEN
    RAISE_APPLICATION_ERROR(-20804, 'Nenhuma pagina encontrada no PDF');
  END IF;
  RETURN l_src;
END pdf_src_load;

--------------------------------------------------------------------------------
-- pdf_parse_pages: '1,3,5-7' ou 'ALL' => índices de página, na ordem pedida
--------------------------------------------------------------------------------
FUNCTION pdf_parse_pages(p_spec IN VARCHAR2, p_total IN PLS_INTEGER) RETURN tpi IS
  l_out  tpi;
  l_spec VARCHAR2(32767) := TRIM(p_spec);
  l_part VARCHAR2(200);
  l_dash PLS_INTEGER;
  l_a    PLS_INTEGER;
  l_b    PLS_INTEGER;
  l_i    PLS_INTEGER := 1;
  l_c    PLS_INTEGER;

  -- as_int: converte um pedaço da especificação de páginas em inteiro, recusando
  -- com -20838 o que não for só digito. TO_NUMBER sozinho aceitaria sinal,
  -- expoente e espaço, e uma faixa como 1e2-5 passaria calada.
  FUNCTION as_int(p_t IN VARCHAR2) RETURN PLS_INTEGER IS
  BEGIN
    IF p_t IS NULL OR LTRIM(p_t, '0123456789') IS NOT NULL THEN
      RAISE_APPLICATION_ERROR(-20838,
        'Especificacao de paginas invalida: ' || p_spec);
    END IF;
    RETURN TO_NUMBER(p_t);
  END as_int;
BEGIN
  IF l_spec IS NULL THEN
    RAISE_APPLICATION_ERROR(-20838, 'Especificacao de paginas vazia');
  END IF;
  IF UPPER(l_spec) = 'ALL' THEN
    FOR i IN 1 .. p_total LOOP
      l_out(i) := i;
    END LOOP;
    RETURN l_out;
  END IF;

  LOOP
    l_c := INSTR(l_spec, ',', l_i);
    IF l_c = 0 THEN
      l_part := TRIM(SUBSTR(l_spec, l_i));
      l_i := LENGTH(l_spec) + 2;
    ELSE
      l_part := TRIM(SUBSTR(l_spec, l_i, l_c - l_i));
      l_i := l_c + 1;
    END IF;

    l_dash := INSTR(l_part, '-');
    IF l_dash > 0 THEN
      l_a := as_int(TRIM(SUBSTR(l_part, 1, l_dash - 1)));
      l_b := as_int(TRIM(SUBSTR(l_part, l_dash + 1)));
    ELSE
      l_a := as_int(l_part);
      l_b := l_a;
    END IF;

    IF l_a < 1 OR l_b < l_a THEN
      RAISE_APPLICATION_ERROR(-20838,
        'Intervalo de paginas invalido: ' || l_part);
    END IF;
    IF l_b > p_total THEN
      RAISE_APPLICATION_ERROR(-20839,
        'Pagina ' || l_b || ' fora do intervalo 1..' || p_total);
    END IF;
    FOR p IN l_a .. l_b LOOP
      l_out(l_out.COUNT + 1) := p;
    END LOOP;

    EXIT WHEN l_i > LENGTH(l_spec) + 1;
  END LOOP;

  IF l_out.COUNT = 0 THEN
    RAISE_APPLICATION_ERROR(-20838, 'Nenhuma pagina selecionada: ' || p_spec);
  END IF;
  RETURN l_out;
END pdf_parse_pages;
-- ovl_num: número na sintaxe do fluxo de conteúdo -- quatro casas, ponto
-- decimal e NULL virando zero, que e o que o operador PDF espera.
FUNCTION ovl_num(p_v IN NUMBER) RETURN VARCHAR2 IS
BEGIN
  RETURN TO_CHAR(ROUND(NVL(p_v, 0), 4), 'TM9', co_nls_num);
END ovl_num;

-- ovl_escape: escapa uma string literal do PDF
FUNCTION ovl_escape(p_txt IN VARCHAR2) RETURN VARCHAR2 IS
BEGIN
  RETURN p_texto_pdf(p_txt);
END ovl_escape;

-- ovl_familia / ovl_fonte_nome / ovl_fonte_base: as três famílias suportadas
--
-- 'Arial' e sinônimo de Helvetica no PDF, como no resto do package. Qualquer
-- outro nome cai em Helvetica em vez de levantar erro: o overlay já foi aceito
-- por OverlayText, e recusar só na hora de desenhar deixaria o chamador sem
-- saída — o pedido já está registrado.
FUNCTION ovl_familia(p_fonte IN VARCHAR2) RETURN VARCHAR2 IS
  l_f VARCHAR2(50) := LOWER(TRIM(NVL(p_fonte, 'helvetica')));
BEGIN
  RETURN CASE
           WHEN l_f IN ('times', 'times-roman', 'timesnewroman') THEN 'T'
           WHEN l_f IN ('courier', 'couriernew', 'mono')         THEN 'C'
           ELSE 'H'                       -- helvetica, arial, sans e o resto
         END;
END ovl_familia;

-- nome do recurso no /Font da página, um por combinação de família e peso
FUNCTION ovl_fonte_nome(p_fonte IN VARCHAR2, p_bold IN BOOLEAN)
  RETURN VARCHAR2 IS
BEGIN
  RETURN 'Fwm' || ovl_familia(p_fonte)
      || CASE WHEN NVL(p_bold, FALSE) THEN 'B' END;
END ovl_fonte_nome;

-- /BaseFont correspondente
FUNCTION ovl_fonte_base(p_fonte IN VARCHAR2, p_bold IN BOOLEAN)
  RETURN VARCHAR2 IS
  l_fam VARCHAR2(1) := ovl_familia(p_fonte);
  l_b   BOOLEAN := NVL(p_bold, FALSE);
BEGIN
  RETURN CASE l_fam
           -- Times não segue o padrão dos outros: o normal e 'Times-Roman',
           -- não 'Times'. Um /BaseFont /Times faz o leitor cair na fonte
           -- substituta e o texto sai com a métrica errada.
           WHEN 'T' THEN CASE WHEN l_b THEN 'Times-Bold' ELSE 'Times-Roman' END
           WHEN 'C' THEN 'Courier' || CASE WHEN l_b THEN '-Bold' END
           ELSE          'Helvetica' || CASE WHEN l_b THEN '-Bold' END
         END;
END ovl_fonte_base;

-- ovl_largura: largura do texto em pontos, na fonte pedida
--
-- Usa a métrica do próprio package, mas NÃO GetStringWidth: aquela depende da
-- fonte corrente (CurrentFont/fontsize), e aqui não há documento em edição —
-- OutputModifiedPDF trabalha sobre um PDF carregado.
FUNCTION ovl_largura(
  p_txt   IN VARCHAR2,
  p_corpo IN NUMBER,
  p_fonte IN VARCHAR2 DEFAULT NULL,
  p_bold  IN BOOLEAN DEFAULT FALSE
) RETURN NUMBER IS
  l_fam VARCHAR2(1) := ovl_familia(p_fonte);
  l_b   BOOLEAN := NVL(p_bold, FALSE);
  l_cw  charSet;
  l_w   NUMBER := 0;
  l_c   VARCHAR2(1 CHAR);
BEGIN
  -- Mesma fonte de métrica que o resto do package: p_larguras_da_fonte, com a
  -- chave 'família+estilo'. Antes isto chamava as getFontXxx direto — e quando
  -- elas saíram, esta linha ficou apontando para o nada.
  l_cw := p_larguras_da_fonte(
            CASE l_fam
              WHEN 'T' THEN CASE WHEN l_b THEN 'timesB' ELSE 'times' END
              WHEN 'C' THEN 'courier'   -- monoespacada: mesma métrica
              ELSE CASE WHEN l_b THEN 'helveticaB' ELSE 'helvetica' END
            END);
  -- A tabela e indexada pelo BYTE WinAnsi; a conversão está no
  -- p_largura_do_car, que devolve 0 para o que não existe lá. O NO_DATA_FOUND
  -- que se tratava aqui vinha de consultar com o caractere cru, e a largura
  -- media que ele repunha mascarava justamente o acento medido errado.
  FOR i IN 1 .. NVL(LENGTH(p_txt), 0) LOOP
    l_c := SUBSTR(p_txt, i, 1);
    l_w := l_w + p_largura_do_car(l_cw, l_c);
  END LOOP;
  RETURN l_w * p_corpo / 1000;
END ovl_largura;

-- ovl_gs_nome: nome do /ExtGState de uma opacidade
--
-- Um nome por opacidade, e não um /GSwm único: uma página pode ter marca
-- d'água a 30% e um carimbo opaco, e com um só estado gráfico o segundo
-- herdaria a transparência do primeiro.
FUNCTION ovl_gs_nome(p_opac IN NUMBER) RETURN VARCHAR2 IS
BEGIN
  RETURN 'GSwm' || LPAD(TO_CHAR(ROUND(LEAST(GREATEST(NVL(p_opac, 1), 0), 1)
                                      * 100)), 3, '0');
END ovl_gs_nome;

-- ovl_matriz: matriz de rotação com translação para (x, y)
FUNCTION ovl_matriz(p_rot IN NUMBER, p_x IN NUMBER, p_y IN NUMBER)
  RETURN VARCHAR2 IS
  l_r   NUMBER := NVL(p_rot, 0) * 3.14159265358979 / 180;
  l_cos NUMBER := ROUND(COS(l_r), 6);
  l_sin NUMBER := ROUND(SIN(l_r), 6);
BEGIN
  RETURN ovl_num(l_cos) || ' ' || ovl_num(l_sin) || ' '
      || ovl_num(-l_sin) || ' ' || ovl_num(l_cos) || ' '
      || ovl_num(p_x) || ' ' || ovl_num(p_y);
END ovl_matriz;

-- ovl_marca_dagua: texto centralizado e girado em torno do centro da página
FUNCTION ovl_marca_dagua(
  p_texto  IN VARCHAR2,
  p_larg   IN NUMBER,
  p_alt    IN NUMBER,
  p_rot    IN NUMBER,
  p_corpo  IN NUMBER,
  p_opac   IN NUMBER,
  p_r      IN NUMBER,
  p_g      IN NUMBER,
  p_b      IN NUMBER
) RETURN VARCHAR2 IS
  l_r  NUMBER := NVL(p_rot, 0) * 3.14159265358979 / 180;
  l_dx NUMBER := -ovl_largura(p_texto, p_corpo, 'Helvetica', FALSE) / 2;
  l_dy NUMBER := -p_corpo * 0.35;
  l_tx NUMBER;
  l_ty NUMBER;
BEGIN
  -- O Tm posiciona a ORIGEM do texto, não o centro dele: para o texto ficar
  -- centrado e preciso recuar metade da largura e um pouco da altura — e esse
  -- recuo tem de ser girado junto, senão a marca sai deslocada quanto maior o
  -- ângulo.
  l_tx := p_larg / 2 + l_dx * COS(l_r) - l_dy * SIN(l_r);
  l_ty := p_alt  / 2 + l_dx * SIN(l_r) + l_dy * COS(l_r);
  RETURN 'q /' || ovl_gs_nome(p_opac) || ' gs '
      || ovl_num(p_r) || ' ' || ovl_num(p_g) || ' ' || ovl_num(p_b) || ' rg'
      -- O nome do recurso TEM de sair de ovl_fonte_nome: aqui havia um
      -- '/FwmPLFPDF' fixo, que não é declarado no /Font de página nenhuma —
      -- o Tf ficava sem fonte e a marca d'água não desenhava. A largura acima
      -- e medida com Helvetica não-negrito, então e essa que se declara.
      || CHR(10) || 'BT /' || ovl_fonte_nome('Helvetica', FALSE) || ' '
      || ovl_num(p_corpo) || ' Tf' || CHR(10)
      || ovl_matriz(p_rot, l_tx, l_ty) || ' Tm' || CHR(10)
      || '(' || ovl_escape(p_texto) || ') Tj' || CHR(10) || 'ET Q' || CHR(10);
END ovl_marca_dagua;

-- ovl_texto: texto numa posição da página, com alinhamento e quebra de linha
--
-- p_larg define a CAIXA em que o texto vive:
--   * com caixa, o texto quebra em várias linhas e o alinhamento e relativo a
--     [x, x + largura];
--   * sem caixa, não há o que quebrar e o alinhamento passa a ser relativo ao
--     próprio ponto: 'left' começa em x, 'center' o centraliza em x, 'right'
--     termina em x.
-- Tratar os dois casos igual faria 'center' sem largura desenhar exatamente
-- como 'left', que e como a versão anterior se comportava para tudo.
FUNCTION ovl_texto(
  p_x     IN NUMBER,
  p_y     IN NUMBER,
  p_texto IN VARCHAR2,
  p_corpo IN NUMBER,
  p_rot   IN NUMBER,
  p_opac  IN NUMBER,
  p_r     IN NUMBER,
  p_g     IN NUMBER,
  p_b     IN NUMBER,
  p_fonte IN VARCHAR2 DEFAULT NULL,
  p_bold  IN BOOLEAN  DEFAULT FALSE,
  p_align IN VARCHAR2 DEFAULT 'left',
  p_larg  IN NUMBER   DEFAULT NULL
) RETURN VARCHAR2 IS
  co_entre CONSTANT NUMBER := 1.15;      -- entrelinha, em múltiplos do corpo
  l_fonte  VARCHAR2(20) := ovl_fonte_nome(p_fonte, p_bold);
  l_align  VARCHAR2(10) := LOWER(NVL(p_align, 'left'));
  l_linhas tv32k;
  l_out    VARCHAR2(32767);
  l_dx     NUMBER;
  l_ly     NUMBER;
  l_lw     NUMBER;

  -- quebra em palavras, sem cortar no meio de uma. Uma palavra sozinha mais
  -- larga que a caixa fica na própria linha e transborda: cortar caractere a
  -- caractere estragaria URLs e códigos, que é justamente o que costuma
  -- aparecer em carimbo.
  PROCEDURE quebrar IS
    l_resto VARCHAR2(32767) := p_texto;
    l_esp   PLS_INTEGER;
    l_linha VARCHAR2(32767);
    l_prox  VARCHAR2(32767);
  BEGIN
    IF p_larg IS NULL OR p_larg <= 0 THEN
      l_linhas(1) := p_texto;
      RETURN;
    END IF;
    WHILE l_resto IS NOT NULL LOOP
      l_linha := NULL;
      LOOP
        l_esp := INSTR(l_resto, ' ');
        l_prox := CASE WHEN l_esp = 0 THEN l_resto
                       ELSE SUBSTR(l_resto, 1, l_esp - 1) END;
        EXIT WHEN l_linha IS NOT NULL
              AND ovl_largura(l_linha || ' ' || l_prox, p_corpo, p_fonte, p_bold)
                  > p_larg;
        l_linha := CASE WHEN l_linha IS NULL THEN l_prox
                        ELSE l_linha || ' ' || l_prox END;
        l_resto := CASE WHEN l_esp = 0 THEN NULL
                        ELSE SUBSTR(l_resto, l_esp + 1) END;
        EXIT WHEN l_resto IS NULL;
      END LOOP;
      l_linhas(l_linhas.COUNT + 1) := l_linha;
      EXIT WHEN l_resto IS NULL;
    END LOOP;
  END quebrar;
BEGIN
  quebrar;
  l_out := 'q /' || ovl_gs_nome(p_opac) || ' gs '
        || ovl_num(p_r) || ' ' || ovl_num(p_g) || ' ' || ovl_num(p_b) || ' rg'
        || CHR(10) || 'BT /' || l_fonte || ' ' || ovl_num(p_corpo) || ' Tf'
        || CHR(10);

  FOR i IN 1 .. l_linhas.COUNT LOOP
    l_lw := ovl_largura(l_linhas(i), p_corpo, p_fonte, p_bold);
    IF p_larg IS NOT NULL AND p_larg > 0 THEN
      l_dx := CASE l_align WHEN 'center' THEN (p_larg - l_lw) / 2
                           WHEN 'right'  THEN p_larg - l_lw
                           ELSE 0 END;
    ELSE
      l_dx := CASE l_align WHEN 'center' THEN -l_lw / 2
                           WHEN 'right'  THEN -l_lw
                           ELSE 0 END;
    END IF;
    l_ly := -(i - 1) * p_corpo * co_entre;   -- linhas descem

    -- O deslocamento entra ANTES da rotação, para acompanhar o texto girado:
    -- somar em x depois de girar jogaria as linhas para fora do carimbo.
    l_out := l_out
          || ovl_matriz(p_rot,
               p_x + l_dx * COS(NVL(p_rot, 0) * 3.14159265358979 / 180)
                   - l_ly * SIN(NVL(p_rot, 0) * 3.14159265358979 / 180),
               p_y + l_dx * SIN(NVL(p_rot, 0) * 3.14159265358979 / 180)
                   + l_ly * COS(NVL(p_rot, 0) * 3.14159265358979 / 180))
          || ' Tm' || CHR(10)
          || '(' || ovl_escape(l_linhas(i)) || ') Tj' || CHR(10);
  END LOOP;

  RETURN l_out || 'ET Q' || CHR(10);
END ovl_texto;

-- ovl_imagem: imagem posicionada e escalada
--
-- São dois 'cm': primeiro a posição/rotacao, depois a escala. Juntar os dois
-- numa matriz só faria a rotação deformar o desenho, porque a escala entraria
-- antes de girar.
FUNCTION ovl_imagem(
  p_x    IN NUMBER,
  p_y    IN NUMBER,
  p_larg IN NUMBER,
  p_alt  IN NUMBER,
  p_nome IN VARCHAR2,
  p_rot  IN NUMBER,
  p_opac IN NUMBER
) RETURN VARCHAR2 IS
BEGIN
  RETURN 'q /' || ovl_gs_nome(p_opac) || ' gs '
      || ovl_matriz(p_rot, p_x, p_y) || ' cm' || CHR(10)
      || ovl_num(p_larg) || ' 0 0 ' || ovl_num(p_alt) || ' 0 0 cm' || CHR(10)
      || '/' || p_nome || ' Do' || CHR(10) || 'Q' || CHR(10);
END ovl_imagem;

--------------------------------------------------------------------------------
-- ovl_recursos_texto: entradas de /Resources para os desenhos de texto
--
-- Vão como dicionários diretos, que são legais dentro de /Resources e poupam
-- dois objetos indiretos por página.
--------------------------------------------------------------------------------
FUNCTION ovl_recursos_texto(p_gs IN VARCHAR2, p_fontes IN VARCHAR2)
  RETURN VARCHAR2 IS
BEGIN
  RETURN '/Font << ' || p_fontes || ' >>'
      || ' /ExtGState << ' || p_gs || ' >>';
END ovl_recursos_texto;

-- ovl_fonte_entrada: o dicionário de uma fonte, para entrar no /Font da página
FUNCTION ovl_fonte_entrada(p_fonte IN VARCHAR2, p_bold IN BOOLEAN)
  RETURN VARCHAR2 IS
BEGIN
  RETURN '/' || ovl_fonte_nome(p_fonte, p_bold)
      || ' << /Type /Font /Subtype /Type1 /BaseFont /'
      || ovl_fonte_base(p_fonte, p_bold)
      || ' /Encoding /WinAnsiEncoding >>';
END ovl_fonte_entrada;

-- ovl_gs_entrada: o /ExtGState de uma opacidade
FUNCTION ovl_gs_entrada(p_opac IN NUMBER) RETURN VARCHAR2 IS
  l_o VARCHAR2(20) := ovl_num(LEAST(GREATEST(NVL(p_opac, 1), 0), 1));
BEGIN
  RETURN '/' || ovl_gs_nome(p_opac) || ' << /Type /ExtGState'
      || ' /ca ' || l_o || ' /CA ' || l_o || ' >>';
END ovl_gs_entrada;

--------------------------------------------------------------------------------
-- PNG que precisa de reprocessamento de pixels
--
-- Validado nos PIXELS que o MuPDF desenha: 25 de 25 imagens saíram iguais a
-- origem. Até agosto/2026 estes casos eram recusados com ORA-20823
-- por falta de um inflate em PL/SQL; ele existe desde a xref em stream, e o
-- desfazer do filtro por linha e o mesmo pdf_undo_pred do /Predictor do PDF.
--
-- O que NÃO existe e um deflate, então o que sai deste caminho vai SEM
-- compressão. E maior no arquivo e e honesto; comprimir de volta exigiria
-- escrever um deflate, que é outro trabalho inteiro.
--------------------------------------------------------------------------------

--------------------------------------------------------------------------------
-- ovl_png_desentrelacar: Adam7 -> raster continuo
--
-- As sete passagens são imagens INDEPENDENTES, cada uma com a sua largura, a
-- sua altura e a sua filtragem por linha. Desfiltrar o bloco inteiro de uma vez,
-- como se fosse uma imagem só, produz ruído.
--
-- A montagem e por LINHA de destino, e não por pixel de origem: escrever no
-- meio de um raster exigiria acesso aleatório, que em PL/SQL sai caro de
-- qualquer forma que se faça. Percorrendo o destino em ordem, cada linha e
-- montada por concatenação — que é barata — puxando de uma linha já carregada
-- da passagem que possui aquele x.
--------------------------------------------------------------------------------
PROCEDURE ovl_png_desentrelacar(
  p_dados  IN            BLOB,
  p_larg   IN            PLS_INTEGER,
  p_alt    IN            PLS_INTEGER,
  p_canais IN            PLS_INTEGER,
  p_bits   IN            PLS_INTEGER,
  o_raster IN OUT NOCOPY BLOB
) IS
  l_x0    tpi;
  l_y0    tpi;
  l_dx    tpi;
  l_dy    tpi;
  l_pl    tpi;             -- largura da passagem
  l_pa    tpi;             -- altura da passagem
  l_bloco tblob;           -- passagem já desfiltrada
  l_hexp  tv32k;           -- linha corrente de cada passagem, em hexadecimal
  l_passo PLS_INTEGER := p_canais * p_bits / 8;   -- bytes por pixel
  l_pos   PLS_INTEGER := 1;
  l_linha PLS_INTEGER;
  l_tam   PLS_INTEGER;
  l_tmp   BLOB;
  l_hex   VARCHAR2(32767);
  l_j     PLS_INTEGER;
  l_i     PLS_INTEGER;
  l_dono  PLS_INTEGER;
BEGIN
  IF p_bits < 8 THEN
    RAISE_APPLICATION_ERROR(-20823,
      'PNG entrelacado com menos de 8 bits por componente nao suportado: '
      || 'exigiria empacotar bit a bit.');
  END IF;

  -- as sete passagens do Adam7: x inicial, y inicial, passo em x, passo em y
  l_x0(1) := 0; l_y0(1) := 0; l_dx(1) := 8; l_dy(1) := 8;
  l_x0(2) := 4; l_y0(2) := 0; l_dx(2) := 8; l_dy(2) := 8;
  l_x0(3) := 0; l_y0(3) := 4; l_dx(3) := 4; l_dy(3) := 8;
  l_x0(4) := 2; l_y0(4) := 0; l_dx(4) := 4; l_dy(4) := 4;
  l_x0(5) := 0; l_y0(5) := 2; l_dx(5) := 2; l_dy(5) := 4;
  l_x0(6) := 1; l_y0(6) := 0; l_dx(6) := 2; l_dy(6) := 2;
  l_x0(7) := 0; l_y0(7) := 1; l_dx(7) := 1; l_dy(7) := 2;

  -- desfiltra cada passagem, uma de cada vez
  FOR p IN 1 .. 7 LOOP
    l_pl(p) := FLOOR((p_larg - l_x0(p) + l_dx(p) - 1) / l_dx(p));
    l_pa(p) := FLOOR((p_alt  - l_y0(p) + l_dy(p) - 1) / l_dy(p));
    IF l_pl(p) <= 0 OR l_pa(p) <= 0 THEN
      l_pl(p) := 0; l_pa(p) := 0;
      CONTINUE;
    END IF;
    l_linha := CEIL(l_pl(p) * p_canais * p_bits / 8);
    l_tam   := (l_linha + 1) * l_pa(p);
    DBMS_LOB.CREATETEMPORARY(l_tmp, TRUE);
    DBMS_LOB.COPY(l_tmp, p_dados, l_tam, 1, l_pos);
    pdf_undo_pred(l_tmp, 12, p_canais, p_bits, l_pl(p));
    l_bloco(p) := l_tmp;
    l_tmp := NULL;                     -- a tabela e a dona do LOB agora
    l_pos := l_pos + l_tam;
  END LOOP;

  -- monta o destino, linha a linha
  FOR y IN 0 .. p_alt - 1 LOOP
    l_hexp.DELETE;
    FOR p IN 1 .. 7 LOOP
      IF l_pl(p) > 0 AND MOD(y - l_y0(p), l_dy(p)) = 0 AND y >= l_y0(p) THEN
        l_j := FLOOR((y - l_y0(p)) / l_dy(p));
        l_hexp(p) := RAWTOHEX(DBMS_LOB.SUBSTR(
                       l_bloco(p), l_pl(p) * l_passo,
                       l_j * l_pl(p) * l_passo + 1));
      END IF;
    END LOOP;

    l_hex := NULL;
    FOR x IN 0 .. p_larg - 1 LOOP
      l_dono := NULL;
      FOR p IN 1 .. 7 LOOP
        IF l_hexp.EXISTS(p) AND x >= l_x0(p)
           AND MOD(x - l_x0(p), l_dx(p)) = 0 THEN
          l_dono := p;
          EXIT;
        END IF;
      END LOOP;
      IF l_dono IS NULL THEN
        RAISE_APPLICATION_ERROR(-20823,
          'PNG entrelacado: pixel (' || x || ',' || y || ') sem passagem.');
      END IF;
      l_i := FLOOR((x - l_x0(l_dono)) / l_dx(l_dono));
      l_hex := l_hex || SUBSTR(l_hexp(l_dono), l_i * l_passo * 2 + 1,
                               l_passo * 2);
      IF LENGTH(l_hex) >= 32000 THEN
        DBMS_LOB.WRITEAPPEND(o_raster, LENGTH(l_hex) / 2, HEXTORAW(l_hex));
        l_hex := NULL;
      END IF;
    END LOOP;
    IF l_hex IS NOT NULL THEN
      DBMS_LOB.WRITEAPPEND(o_raster, LENGTH(l_hex) / 2, HEXTORAW(l_hex));
    END IF;
  END LOOP;

  FOR p IN 1 .. 7 LOOP
    IF l_bloco.EXISTS(p) THEN
      DBMS_LOB.FREETEMPORARY(l_bloco(p));
    END IF;
  END LOOP;
END ovl_png_desentrelacar;

--------------------------------------------------------------------------------
-- ovl_png_separar_alfa: parte o raster em cor e transparência
--
-- O PDF NÃO tem alfa dentro do pixel: a transparência e um segundo objeto de
-- imagem, em /DeviceGray, apontado por /SMask. Um PNG RGBA vira dois objetos.
--------------------------------------------------------------------------------
PROCEDURE ovl_png_separar_alfa(
  p_raster IN            BLOB,
  p_larg   IN            PLS_INTEGER,
  p_alt    IN            PLS_INTEGER,
  p_cores  IN            PLS_INTEGER,     -- canais de COR (1 ou 3)
  p_bits   IN            PLS_INTEGER,
  o_cor    IN OUT NOCOPY BLOB,
  o_alfa   IN OUT NOCOPY BLOB
) IS
  l_b     PLS_INTEGER := p_bits / 8;              -- bytes por componente
  l_passo PLS_INTEGER := (p_cores + 1) * l_b;     -- bytes por pixel, com alfa
  l_lote  PLS_INTEGER;                            -- pixels por leitura
  l_pos   PLS_INTEGER := 1;
  l_n     PLS_INTEGER := NVL(DBMS_LOB.GETLENGTH(p_raster), 0);
  l_hex   VARCHAR2(32767);
  l_hc    VARCHAR2(32767);
  l_ha    VARCHAR2(32767);
  l_qtd   PLS_INTEGER;
BEGIN
  -- em lotes: uma chamada de DBMS_LOB por pixel seria o custo dominante
  l_lote := GREATEST(1, FLOOR(16000 / l_passo));
  WHILE l_pos <= l_n LOOP
    l_qtd := LEAST(l_lote, FLOOR((l_n - l_pos + 1) / l_passo));
    EXIT WHEN l_qtd <= 0;
    l_hex := RAWTOHEX(DBMS_LOB.SUBSTR(p_raster, l_qtd * l_passo, l_pos));
    l_hc := NULL;
    l_ha := NULL;
    FOR k IN 0 .. l_qtd - 1 LOOP
      l_hc := l_hc || SUBSTR(l_hex, k * l_passo * 2 + 1, p_cores * l_b * 2);
      l_ha := l_ha || SUBSTR(l_hex, (k * l_passo + p_cores * l_b) * 2 + 1,
                             l_b * 2);
    END LOOP;
    DBMS_LOB.WRITEAPPEND(o_cor,  LENGTH(l_hc) / 2, HEXTORAW(l_hc));
    DBMS_LOB.WRITEAPPEND(o_alfa, LENGTH(l_ha) / 2, HEXTORAW(l_ha));
    l_pos := l_pos + l_qtd * l_passo;
  END LOOP;
END ovl_png_separar_alfa;

--------------------------------------------------------------------------------
-- ovl_img_xobject: converte o BLOB de uma imagem no /XObject do PDF
--
-- Validado contra o MuPDF: cada caso e desenhado e os pixels são conferidos,
-- porque um /DecodeParms errado ou um
-- /ColorSpace trocado produzem um arquivo valido que desenha ruído.
--
-- Nenhum dos dois formatos precisa ser descomprimido aqui:
--   JPEG entra inteiro, com /DCTDecode;
--   PNG guarda os dados em IDAT já em zlib, que é o /FlateDecode do PDF —
--   basta concatenar os IDAT e declarar /Predictor 15, porque o PNG filtra
--   cada linha e o leitor sabe desfazer isso.
--
-- p_parseImage, que já existe no package, não serve: lê de ARQUIVO
-- (getImageFromUrl) e só trata PNG.
--------------------------------------------------------------------------------
PROCEDURE ovl_img_xobject(
  p_img     IN            BLOB,
  o_dic     OUT           VARCHAR2,
  o_dados   IN OUT NOCOPY BLOB,
  o_larg    OUT           NUMBER,
  o_alt     OUT           NUMBER,
  -- Segundo objeto de imagem, só quando o PNG tem canal alfa: o PDF não guarda
  -- a transparência dentro do pixel. Fica NULL nos demais casos.
  o_msk_dic OUT           VARCHAR2,
  o_msk_dat IN OUT NOCOPY BLOB
) IS
  l_n    PLS_INTEGER := NVL(DBMS_LOB.GETLENGTH(p_img), 0);

  -- inteiro sem sinal de p_tam bytes, big-endian, na posição p_pos (base 1)
  FUNCTION u(p_pos IN PLS_INTEGER, p_tam IN PLS_INTEGER) RETURN PLS_INTEGER IS
  BEGIN
    RETURN TO_NUMBER(RAWTOHEX(DBMS_LOB.SUBSTR(p_img, p_tam, p_pos)),
                     RPAD('X', p_tam * 2, 'X'));
  END u;
BEGIN
  IF l_n < 12 THEN
    RAISE_APPLICATION_ERROR(-20823,
      'Imagem invalida: menos de 12 bytes');
  END IF;

  -- ── JPEG ──────────────────────────────────────────────────────────────────
  IF DBMS_LOB.SUBSTR(p_img, 3, 1) = HEXTORAW('FFD8FF') THEN
    DECLARE
      l_i     PLS_INTEGER := 3;
      l_marca PLS_INTEGER;
      l_tam   PLS_INTEGER;
      l_comp  PLS_INTEGER;
      l_bits  PLS_INTEGER;
      l_cs    VARCHAR2(20);
    BEGIN
      WHILE l_i < l_n LOOP
        IF u(l_i, 1) != 255 THEN
          l_i := l_i + 1;
          CONTINUE;
        END IF;
        l_marca := u(l_i + 1, 1);
        -- padding, RSTn e SOI não tem tamanho
        IF l_marca IN (216, 1) OR l_marca BETWEEN 208 AND 215 THEN
          l_i := l_i + 2;
          CONTINUE;
        END IF;
        EXIT WHEN l_marca IN (217, 218);          -- EOI, ou início do scan
        l_tam := u(l_i + 2, 2);

        -- Somente os SOF carregam as dimensões. C4 (DHT), C8 (JPG) e CC (DAC)
        -- caem no meio da faixa mas NÃO são quadros: lê-los como tal devolve
        -- lixo no lugar da largura.
        IF l_marca IN (192, 193, 194, 195, 197, 198, 199,
                       201, 202, 203, 205, 206, 207) THEN
          l_bits := u(l_i + 4, 1);
          o_alt  := u(l_i + 5, 2);
          o_larg := u(l_i + 7, 2);
          l_comp := u(l_i + 9, 1);
          l_cs := CASE l_comp WHEN 1 THEN '/DeviceGray'
                              WHEN 3 THEN '/DeviceRGB'
                              WHEN 4 THEN '/DeviceCMYK' END;
          IF l_cs IS NULL THEN
            RAISE_APPLICATION_ERROR(-20823,
              'JPEG com ' || l_comp || ' componentes nao suportado');
          END IF;
          o_dic := '<< /Type /XObject /Subtype /Image'
                || ' /Width ' || ovl_num(o_larg) || ' /Height ' || ovl_num(o_alt)
                || ' /ColorSpace ' || l_cs
                || ' /BitsPerComponent ' || l_bits
                || ' /Filter /DCTDecode'
                -- JPEG CMYK gravado pelo Adobe vem invertido; sem o /Decode as
                -- cores saem em negativo
                || CASE WHEN l_comp = 4 THEN ' /Decode [1 0 1 0 1 0 1 0]' END
                || ' /Length ' || l_n || ' >>';
          DBMS_LOB.COPY(o_dados, p_img, l_n, 1, 1);
          RETURN;
        END IF;
        l_i := l_i + 2 + l_tam;
      END LOOP;
      RAISE_APPLICATION_ERROR(-20823,
        'JPEG sem marcador SOF: dimensoes nao encontradas');
    END;
  END IF;

  -- ── PNG ───────────────────────────────────────────────────────────────────
  IF DBMS_LOB.SUBSTR(p_img, 8, 1) = HEXTORAW('89504E470D0A1A0A') THEN
    DECLARE
      l_i     PLS_INTEGER := 9;
      l_tam   PLS_INTEGER;
      l_tipo  VARCHAR2(4);
      l_bits  PLS_INTEGER;
      l_ct    PLS_INTEGER;
      l_pal   VARCHAR2(32767);
      l_cores PLS_INTEGER;
      l_cs    VARCHAR2(32767);
      l_idat  PLS_INTEGER := 0;
      l_entre PLS_INTEGER := 0;
      l_alfa  BOOLEAN;
      l_canais PLS_INTEGER;
      l_linha PLS_INTEGER;
      l_cru   BLOB;
      l_ras   BLOB;
    BEGIN
      WHILE l_i + 8 <= l_n + 1 LOOP
        l_tam  := u(l_i, 4);
        l_tipo := UTL_RAW.CAST_TO_VARCHAR2(DBMS_LOB.SUBSTR(p_img, 4, l_i + 4));

        IF l_tipo = 'IHDR' THEN
          o_larg := u(l_i + 8, 4);
          o_alt  := u(l_i + 12, 4);
          l_bits := u(l_i + 16, 1);
          l_ct   := u(l_i + 17, 1);
          IF l_ct NOT IN (0, 2, 3, 4, 6) THEN
            RAISE_APPLICATION_ERROR(-20823,
              'PNG com color type ' || l_ct || ' nao suportado');
          END IF;
          IF u(l_i + 18, 1) != 0 OR u(l_i + 19, 1) != 0 THEN
            RAISE_APPLICATION_ERROR(-20823,
              'PNG com compressao ou filtro desconhecido');
          END IF;
          l_entre := u(l_i + 20, 1);

        ELSIF l_tipo = 'PLTE' THEN
          IF l_tam > 16000 THEN                   -- 768 bytes e o máximo real
            RAISE_APPLICATION_ERROR(-20823, 'Paleta PNG grande demais');
          END IF;
          l_pal := RAWTOHEX(DBMS_LOB.SUBSTR(p_img, l_tam, l_i + 8));

        ELSIF l_tipo = 'IDAT' THEN
          DBMS_LOB.COPY(o_dados, p_img, l_tam,
                        NVL(DBMS_LOB.GETLENGTH(o_dados), 0) + 1, l_i + 8);
          l_idat := l_idat + l_tam;

        ELSIF l_tipo = 'IEND' THEN
          EXIT;
        END IF;

        l_i := l_i + 12 + l_tam;                  -- 4 tam + 4 tipo + dados + 4 crc
      END LOOP;

      IF o_larg IS NULL THEN
        RAISE_APPLICATION_ERROR(-20823, 'PNG sem IHDR');
      END IF;
      IF l_ct = 3 AND l_pal IS NULL THEN
        RAISE_APPLICATION_ERROR(-20823, 'PNG indexado sem paleta');
      END IF;

      l_alfa   := l_ct IN (4, 6);
      l_cores  := CASE WHEN l_ct IN (2, 6) THEN 3 ELSE 1 END;
      l_canais := l_cores + CASE WHEN l_alfa THEN 1 ELSE 0 END;
      l_cs := CASE
                WHEN l_ct = 3 THEN '[/Indexed /DeviceRGB '
                                || (LENGTH(l_pal) / 6 - 1) || ' <' || l_pal || '>]'
                WHEN l_cores = 3 THEN '/DeviceRGB'
                ELSE '/DeviceGray' END;

      -- ── passagem direta ────────────────────────────────────────────────
      -- Sem alfa e sem entrelaçamento nada e descomprimido: os IDAT já são
      -- zlib, que é o /FlateDecode do PDF. Vale para 1, 2, 4, 8 E 16 bits — o
      -- PDF aceita /BitsPerComponent 16, e o predictor também. O 16 estava
      -- recusado por engano, junto com os casos que de fato precisam de
      -- reprocessamento.
      IF NOT l_alfa AND l_entre = 0 THEN
        o_dic := '<< /Type /XObject /Subtype /Image'
              || ' /Width ' || ovl_num(o_larg) || ' /Height ' || ovl_num(o_alt)
              || ' /ColorSpace ' || l_cs
              || ' /BitsPerComponent ' || l_bits
              || ' /Filter /FlateDecode'
              -- o PNG filtra cada linha antes de comprimir; o Predictor 15
              -- manda o leitor desfazer isso. Sem ele a imagem sai como ruído.
              || ' /DecodeParms << /Predictor 15 /Colors ' || l_cores
              || ' /BitsPerComponent ' || l_bits
              || ' /Columns ' || ovl_num(o_larg) || ' >>'
              || ' /Length ' || l_idat || ' >>';
        RETURN;
      END IF;

      -- ── reprocessamento ────────────────────────────────────────────────
      IF l_ct = 3 THEN
        RAISE_APPLICATION_ERROR(-20823,
          'PNG indexado e entrelacado nao suportado.');
      END IF;
      IF l_bits < 8 THEN
        RAISE_APPLICATION_ERROR(-20823,
          'PNG com alfa ou entrelacado e menos de 8 bits por componente nao '
          || 'suportado: exigiria empacotar bit a bit.');
      END IF;
      IF o_larg * o_alt > co_img_max_px THEN
        RAISE_APPLICATION_ERROR(-20823,
          'Imagem de ' || o_larg || 'x' || o_alt || ' com canal alfa ou '
          || 'entrelacada passa do teto de ' || co_img_max_px || ' pixels. '
          || 'Este caminho reprocessa pixel a pixel em PL/SQL. Regrave a '
          || 'imagem sem alfa (ou achatada sobre um fundo) e sem entrelacar.');
      END IF;

      l_linha := CEIL(o_larg * l_canais * l_bits / 8);
      DBMS_LOB.CREATETEMPORARY(l_cru, TRUE);
      -- o teto do inflate e o tamanho que o raster TEM de ter, com folga para
      -- o byte de filtro de cada linha; um IDAT que produza mais que isso esta
      -- corrompido, ou não e a imagem que o IHDR anuncia
      PL_FPDF_UTIL.inflate(o_dados, l_cru, (l_linha + 1) * o_alt + 1024);
      DBMS_LOB.TRIM(o_dados, 0);

      DBMS_LOB.CREATETEMPORARY(l_ras, TRUE);
      IF l_entre != 0 THEN
        ovl_png_desentrelacar(l_cru, o_larg, o_alt, l_canais, l_bits, l_ras);
      ELSE
        pdf_undo_pred(l_cru, 12, l_canais, l_bits, o_larg);
        DBMS_LOB.COPY(l_ras, l_cru, DBMS_LOB.GETLENGTH(l_cru), 1, 1);
      END IF;
      DBMS_LOB.FREETEMPORARY(l_cru);

      IF l_alfa THEN
        DBMS_LOB.CREATETEMPORARY(o_msk_dat, TRUE);
        ovl_png_separar_alfa(l_ras, o_larg, o_alt, l_cores, l_bits,
                             o_dados, o_msk_dat);
        o_msk_dic := '<< /Type /XObject /Subtype /Image'
                  || ' /Width ' || ovl_num(o_larg)
                  || ' /Height ' || ovl_num(o_alt)
                  || ' /ColorSpace /DeviceGray'
                  || ' /BitsPerComponent ' || l_bits
                  || ' /Length ' || DBMS_LOB.GETLENGTH(o_msk_dat) || ' >>';
      ELSE
        DBMS_LOB.COPY(o_dados, l_ras, DBMS_LOB.GETLENGTH(l_ras), 1, 1);
      END IF;
      DBMS_LOB.FREETEMPORARY(l_ras);

      -- sem /Filter: o package tem inflate, não tem deflate. O arquivo fica
      -- maior, e e o preço honesto de reprocessar os pixels.
      o_dic := '<< /Type /XObject /Subtype /Image'
            || ' /Width ' || ovl_num(o_larg) || ' /Height ' || ovl_num(o_alt)
            || ' /ColorSpace ' || l_cs
            || ' /BitsPerComponent ' || l_bits
            || ' /Length ' || DBMS_LOB.GETLENGTH(o_dados) || ' >>';
      RETURN;
    END;
  END IF;

  RAISE_APPLICATION_ERROR(-20823,
    'Formato de imagem nao reconhecido (use JPEG ou PNG)');
END ovl_img_xobject;

-- ovl_sem_repetidas: as entradas '/Nome valor' de p_novas cujo nome ainda não
-- existe no dicionário p_dic
FUNCTION ovl_sem_repetidas(p_novas IN VARCHAR2, p_dic IN VARCHAR2)
  RETURN VARCHAR2 IS
  l_out  VARCHAR2(32767);
  l_i    PLS_INTEGER := 1;
  l_n    PLS_INTEGER := NVL(LENGTHB(p_novas), 0);
  l_ini  PLS_INTEGER;
  l_nome VARCHAR2(200);
  l_val  VARCHAR2(32767);
BEGIN
  WHILE l_i <= l_n LOOP
    WHILE l_i <= l_n AND pdf_is_ws(SUBSTRB(p_novas, l_i, 1)) LOOP
      l_i := l_i + 1;
    END LOOP;
    EXIT WHEN l_i > l_n OR SUBSTRB(p_novas, l_i, 1) != '/';
    l_ini := l_i;
    l_i := l_i + 1;
    WHILE l_i <= l_n AND pdf_is_alnum(SUBSTRB(p_novas, l_i, 1)) LOOP
      l_i := l_i + 1;
    END LOOP;
    l_nome := SUBSTRB(p_novas, l_ini, l_i - l_ini);
    l_val  := pdf_dict_value(SUBSTRB(p_novas, l_ini), l_nome);
    IF l_val IS NULL THEN
      -- o que não se sabe ler vai inteiro, como ia antes
      RETURN l_out || ' ' || SUBSTRB(p_novas, l_ini);
    END IF;
    l_i := l_ini + INSTRB(SUBSTRB(p_novas, l_ini), l_val) - 1 + LENGTHB(l_val);
    IF pdf_dict_value(p_dic, l_nome) IS NULL THEN
      l_out := l_out || ' ' || l_nome || ' ' || l_val;
    END IF;
  END LOOP;
  RETURN TRIM(l_out);
END ovl_sem_repetidas;

--------------------------------------------------------------------------------
-- ovl_mesclar: junta as entradas novas num /Resources existente
--
-- Para cada chave (/Font, /ExtGState, /XObject), se ela já existe como
-- dicionário direto as entradas entram nele; se não existe, a chave e criada.
-- Uma chave INDIRETA e recusada: reescrever o objeto apontado espalharia a
-- alteração por todas as páginas que o compartilham, que é exatamente o que
-- este caminho existe para evitar.
--------------------------------------------------------------------------------
FUNCTION ovl_mesclar(p_res IN VARCHAR2, p_novas IN VARCHAR2) RETURN VARCHAR2 IS
  l_out  VARCHAR2(32767) := NVL(TRIM(p_res), '<< >>');
  l_i    PLS_INTEGER := 1;
  l_n    PLS_INTEGER := NVL(LENGTHB(p_novas), 0);
  l_ini  PLS_INTEGER;
  l_chave VARCHAR2(50);
  l_ent  VARCHAR2(32767);
  l_atual VARCHAR2(32767);
  l_p    PLS_INTEGER;
BEGIN
  IF INSTRB(l_out, '<<') = 0 THEN
    l_out := '<< >>';
  END IF;

  -- p_novas e uma sequência '/Chave << ... >> /Chave << ... >>'
  WHILE l_i <= l_n LOOP
    WHILE l_i <= l_n AND pdf_is_ws(SUBSTRB(p_novas, l_i, 1)) LOOP
      l_i := l_i + 1;
    END LOOP;
    EXIT WHEN l_i > l_n OR SUBSTRB(p_novas, l_i, 1) != '/';

    l_ini := l_i;
    l_i := l_i + 1;
    WHILE l_i <= l_n AND pdf_is_alnum(SUBSTRB(p_novas, l_i, 1)) LOOP
      l_i := l_i + 1;
    END LOOP;
    l_chave := SUBSTRB(p_novas, l_ini, l_i - l_ini);
    l_ent   := pdf_dict_value(SUBSTRB(p_novas, l_ini), l_chave);
    EXIT WHEN l_ent IS NULL;
    l_i := l_ini + INSTRB(SUBSTRB(p_novas, l_ini), l_ent) - 1 + LENGTHB(l_ent);

    -- só o miolo do sub-dicionario entra na mesclagem
    l_ent := TRIM(SUBSTRB(l_ent, 3, LENGTHB(l_ent) - 4));

    l_atual := pdf_dict_value(l_out, l_chave);
    IF l_atual IS NOT NULL AND SUBSTRB(l_atual, 1, 2) = '<<' THEN
      -- Nome que a página já declara não entra de novo. Um PDF que já passou
      -- pelo OutputModifiedPDF (ou um gerado com StatusStamp) traz /GSwm030,
      -- /FwmH...; mesclar sem olhar gravava a mesma chave duas vezes no
      -- dicionário, o que a especificação não permite. O nome codifica o
      -- conteúdo (a opacidade, a fonte base), então manter o que já existe
      -- não muda o desenho.
      l_ent := ovl_sem_repetidas(l_ent, l_atual);
      l_p := INSTRB(l_out, l_atual);
      l_out := SUBSTRB(l_out, 1, l_p + 1) || ' ' || l_ent || ' '
            || SUBSTRB(l_out, l_p + 2);
    ELSIF l_atual IS NOT NULL THEN
      RAISE_APPLICATION_ERROR(-20846,
        'Nao e possivel sobrepor: ' || l_chave || ' do /Resources da pagina e '
        || 'uma referencia indireta compartilhada.');
    ELSE
      l_p := INSTRB(l_out, '<<');
      l_out := SUBSTRB(l_out, 1, l_p + 1) || ' ' || l_chave || ' << ' || l_ent
            || ' >> ' || SUBSTRB(l_out, l_p + 2);
    END IF;
  END LOOP;

  RETURN l_out;
END ovl_mesclar;

--------------------------------------------------------------------------------
-- pdf_assemble: monta um novo PDF com as páginas escolhidas de cada origem
--
-- Para cada origem: fecho transitivo das referências a partir das páginas
-- (objetos não alcançados ficam de fora), cópia dos objetos com os ids
-- deslocados de um valor fixo, e por fim um Catalog (1) e um /Pages (2) novos.
--
-- p_info: a origem cujo /Info (título, autor, datas) vai para o trailer do
-- resultado; NULL monta sem /Info. Todos os chamadores passam 1 (issue #27):
-- o OutputModifiedPDF e as partes de Split e ExtractPages levam o do próprio
-- documento, e o Merge leva o do primeiro da lista.
--------------------------------------------------------------------------------
FUNCTION pdf_assemble(
  p_srcs IN OUT NOCOPY pdf_source_list,
  p_sel  IN OUT NOCOPY tpi2,
  p_info IN PLS_INTEGER DEFAULT NULL
) RETURN BLOB IS
  l_out      BLOB;
  l_kids     CLOB;
  l_offsets  tpi;
  l_needed   tbool;
  l_pageset  tbool;
  l_queue    tpi;
  l_refs     tpi;
  l_qn       PLS_INTEGER;
  l_next_id  PLS_INTEGER := 3;      -- 1 = Catalog, 2 = Pages
  l_shift    PLS_INTEGER;
  l_oid      PLS_INTEGER;
  l_new      PLS_INTEGER;
  l_start    PLS_INTEGER;
  l_end      PLS_INTEGER;
  l_dend     PLS_INTEGER;
  l_slen     PLS_INTEGER;
  l_body     VARCHAR2(32767);
  l_buf      VARCHAR2(32767);
  l_p        PLS_INTEGER;
  l_kidcount PLS_INTEGER := 0;
  l_size     PLS_INTEGER;
  l_xref_off PLS_INTEGER;
  -- sobreposição (marca d'água / overlay)
  l_extra    PLS_INTEGER;      -- próximo id livre depois de todas as origens
  l_mid      PLS_INTEGER;      -- id do /SMask da imagem corrente
  l_idic     VARCHAR2(32767);  -- dicionário da imagem, já com o /SMask
  l_sid      PLS_INTEGER;      -- objeto do fluxo de desenho
  l_rid      PLS_INTEGER;      -- /Resources próprio da página
  l_pgraw    VARCHAR2(32767);
  l_ops      VARCHAR2(32767);
  l_resval   VARCHAR2(32767);
  l_resbody  VARCHAR2(32767);
  l_cont     VARCHAR2(32767);
  l_refs2    tpi;
  l_xobj     VARCHAR2(32767);   -- entradas /XObject das imagens desta página
  l_img_id   tpi;               -- i da imagem -> id do objeto
  l_img_n    PLS_INTEGER;
  l_info     PLS_INTEGER;       -- id do /Info no resultado, já deslocado
  l_todas    tbool;             -- todas as páginas da origem corrente
BEGIN
  DBMS_LOB.CREATETEMPORARY(l_out, TRUE);
  DBMS_LOB.CREATETEMPORARY(l_kids, TRUE);

  -- Os objetos da sobreposição entram DEPOIS dos ids de todas as origens, e as
  -- páginas precisam referência-los enquanto ainda estão sendo escritas. Como o
  -- deslocamento de cada origem só depende do maior id dela, da para saber de
  -- antemão onde começa a faixa livre.
  l_extra := 3;
  FOR s IN 1 .. p_srcs.COUNT LOOP
    l_extra := l_extra + NVL(p_srcs(s).xref.LAST, 0);
  END LOOP;

  pdf_app(l_out, '%PDF-1.7' || CHR(10));
  -- comentário com bytes altos: marca o arquivo como binário para os leitores
  DBMS_LOB.WRITEAPPEND(l_out, 6, HEXTORAW('25E2E3CFD30A'));

  FOR s IN 1 .. p_srcs.COUNT LOOP
    l_shift   := l_next_id - 1;
    l_next_id := l_next_id + NVL(p_srcs(s).xref.LAST, 0);

    l_needed.DELETE;
    l_pageset.DELETE;
    l_queue.DELETE;
    l_qn := 0;
    l_todas.DELETE;
    FOR i IN 1 .. p_srcs(s).pages.COUNT LOOP
      l_todas(p_srcs(s).pages(i)) := TRUE;
    END LOOP;

    -- páginas escolhidas
    FOR i IN 1 .. p_sel(s).COUNT LOOP
      l_oid := p_srcs(s).pages(p_sel(s)(i));
      l_pageset(l_oid) := TRUE;
      IF NOT l_needed.EXISTS(l_oid) THEN
        l_needed(l_oid) := TRUE;
        l_qn := l_qn + 1;
        l_queue(l_qn) := l_oid;
      END IF;
    END LOOP;

    -- o /Info pedido entra no fecho como qualquer objeto alcançado: uma data
    -- ou um título em objeto indireto vem junto, com o id deslocado
    IF s = p_info AND p_srcs(s).info IS NOT NULL
       AND p_srcs(s).xref.EXISTS(p_srcs(s).info) THEN
      l_info := p_srcs(s).info + l_shift;
      IF NOT l_needed.EXISTS(p_srcs(s).info) THEN
        l_needed(p_srcs(s).info) := TRUE;
        l_qn := l_qn + 1;
        l_queue(l_qn) := p_srcs(s).info;
      END IF;
    END IF;

    -- Fecho transitivo das referências (/Parent já foi removido das páginas).
    -- Página que não foi escolhida e nó /Pages da árvore antiga não entram,
    -- seja quem for que aponte para eles: antes, um link para a página 3
    -- trazia a página 3 inteira, e pelo /Parent dela a árvore e as outras
    -- páginas, para dentro de um ExtractPages('1') (issue #22). A referência
    -- que sobrar para eles aponta para entrada livre, que o leitor lê como
    -- null (ISO 32000-1, 7.3.10).
    WHILE l_qn > 0 LOOP
      l_oid := l_queue(l_qn);
      l_qn  := l_qn - 1;
      IF p_srcs(s).xref.EXISTS(l_oid) THEN
        IF l_pageset.EXISTS(l_oid) THEN
          l_body := pdf_page_body(p_srcs(s), l_oid, l_pageset, l_todas);
        ELSE
          l_body := pdf_obj_body(p_srcs(s), l_oid);
        END IF;
        IF NOT l_pageset.EXISTS(l_oid)
           AND pdf_dict_value(l_body, '/Type') = '/Pages' THEN
          l_needed.DELETE(l_oid);
          CONTINUE;
        END IF;
        l_refs.DELETE;
        pdf_collect_refs(l_body, l_refs);
        FOR r IN 1 .. l_refs.COUNT LOOP
          IF NOT l_needed.EXISTS(l_refs(r)) AND p_srcs(s).xref.EXISTS(l_refs(r))
             AND NOT (l_todas.EXISTS(l_refs(r)) AND NOT l_pageset.EXISTS(l_refs(r))) THEN
            l_needed(l_refs(r)) := TRUE;
            l_qn := l_qn + 1;
            l_queue(l_qn) := l_refs(r);
          END IF;
        END LOOP;
      END IF;
    END LOOP;

    -- cópia dos objetos alcançados
    l_oid := l_needed.FIRST;
    WHILE l_oid IS NOT NULL LOOP
      pdf_obj_extent(p_srcs(s), l_oid, l_start, l_end, l_dend, l_slen);
      l_refs.DELETE;
      l_sid := NULL;         -- objetos extras deste objeto, se houver desenho
      IF l_pageset.EXISTS(l_oid) THEN
        l_pgraw := pdf_page_body(p_srcs(s), l_oid, l_pageset, l_todas);
        l_body  := pdf_scan_refs(l_pgraw, l_shift, l_refs, FALSE);
        l_p := INSTRB(l_body, '<<');
        IF l_p = 0 THEN
          RAISE_APPLICATION_ERROR(-20844,
            'Objeto de pagina ' || l_oid || ' nao e um dicionario');
        END IF;
        l_body := SUBSTRB(l_body, 1, l_p + 1) || '/Parent 2 0 R '
               || SUBSTRB(l_body, l_p + 2);

        -- ── sobreposição: desenho no fluxo de conteúdo ──────────────────────
        l_sid := NULL;
        IF p_srcs(s).ovl_ops.EXISTS(l_oid)
           AND p_srcs(s).ovl_ops(l_oid) IS NOT NULL THEN
          l_ops := p_srcs(s).ovl_ops(l_oid);
          l_sid := l_extra;     l_extra := l_extra + 1;
          l_rid := l_extra;     l_extra := l_extra + 1;

          -- /Resources próprio da página. No PDF que o próprio PL_FPDF gera
          -- todas as páginas apontam para o MESMO objeto de recursos; mesclar
          -- ali espalharia a fonte da marca d'água — ou um /XObject — por todo
          -- o documento.
          l_resval := pdf_dict_value(l_pgraw, '/Resources');
          IF l_resval IS NULL THEN
            l_resbody := '<< >>';
          ELSIF SUBSTRB(l_resval, 1, 2) = '<<' THEN
            l_resbody := l_resval;
          ELSE
            l_refs2.DELETE;
            pdf_collect_refs(l_resval, l_refs2);
            IF l_refs2.COUNT = 0 OR NOT p_srcs(s).xref.EXISTS(l_refs2(1)) THEN
              RAISE_APPLICATION_ERROR(-20846,
                'Pagina ' || l_oid || ': /Resources aponta para um objeto '
                || 'inexistente; nao da para sobrepor.');
            END IF;
            l_resbody := pdf_obj_body(p_srcs(s), l_refs2(1));
            -- pdf_obj_body devolve o objeto ATÉ o 'endobj' — o extent vai até
            -- depois dele —, e quem emite este objeto acrescenta outro. O
            -- resultado era 'endobjendobj', que não invalida o arquivo e não
            -- muda o desenho: o MuPDF abre, só avisa. Um leitor mais rígido
            -- pode recusar, e nenhuma checagem pegava porque a página continua
            -- correta. Apareceu ao conferir os avisos do MuPDF nas amostras.
            l_resbody := REGEXP_REPLACE(l_resbody, 'endobj\s*$', '');
          END IF;
          -- imagens desta página: cada uma vira um /XObject próprio, com id
          -- reservado na mesma faixa livre
          l_xobj := NULL;
          l_img_id.DELETE;
          l_img_n := p_srcs(s).ovl_img_pag.FIRST;
          WHILE l_img_n IS NOT NULL LOOP
            IF p_srcs(s).ovl_img_pag(l_img_n) = l_oid THEN
              l_img_id(l_img_n) := l_extra;
              l_extra := l_extra + 1;
              l_xobj := l_xobj || ' /ImgPLFPDF' || l_img_n || ' '
                     || l_img_id(l_img_n) || ' 0 R';
            END IF;
            l_img_n := p_srcs(s).ovl_img_pag.NEXT(l_img_n);
          END LOOP;

          -- as referências de dentro dos recursos (fontes, imagens) precisam do
          -- mesmo deslocamento; as entradas novas entram DEPOIS, senão o id do
          -- próprio objeto seria deslocado junto
          l_refs2.DELETE;
          l_resbody := ovl_mesclar(
                         pdf_scan_refs(l_resbody, l_shift, l_refs2, FALSE),
                         p_srcs(s).ovl_res(l_oid)
                         || CASE WHEN l_xobj IS NOT NULL
                                 THEN ' /XObject <<' || l_xobj || ' >>' END);

          l_body := pdf_strip_key(l_body, '/Resources');
          l_p := INSTRB(l_body, '<<');
          l_body := SUBSTRB(l_body, 1, l_p + 1) || '/Resources ' || l_rid
                 || ' 0 R ' || SUBSTRB(l_body, l_p + 2);

          -- /Contents vira array, com o desenho por ultimo: fica por cima
          l_cont := pdf_dict_value(l_body, '/Contents');
          IF l_cont IS NULL THEN
            RAISE_APPLICATION_ERROR(-20846,
              'Pagina ' || l_oid || ' nao tem /Contents; nao da para sobrepor.');
          END IF;
          IF SUBSTRB(l_cont, 1, 1) = '[' THEN
            l_cont := SUBSTRB(l_cont, 1, LENGTHB(l_cont) - 1)
                   || ' ' || l_sid || ' 0 R]';
          ELSE
            l_cont := '[' || l_cont || ' ' || l_sid || ' 0 R]';
          END IF;
          l_body := pdf_strip_key(l_body, '/Contents');
          l_p := INSTRB(l_body, '<<');
          l_body := SUBSTRB(l_body, 1, l_p + 1) || '/Contents ' || l_cont || ' '
                 || SUBSTRB(l_body, l_p + 2);
        END IF;
      ELSE
        l_body := pdf_scan_refs(pdf_obj_body(p_srcs(s), l_oid),
                                l_shift, l_refs, FALSE);
      END IF;

      l_new := l_oid + l_shift;
      l_offsets(l_new) := DBMS_LOB.GETLENGTH(l_out);
      pdf_app(l_out, l_new || ' 0 obj');
      pdf_app(l_out, l_body);
      IF l_end > l_dend THEN
        -- payload do stream + 'endstream endobj', copiados byte a byte
        DBMS_LOB.COPY(l_out, p_srcs(s).doc, l_end - l_dend,
                      DBMS_LOB.GETLENGTH(l_out) + 1, l_dend + 1);
      END IF;
      pdf_app(l_out, CHR(10));

      -- os dois objetos da sobreposição, logo após a pagina que os usa
      IF l_sid IS NOT NULL THEN
        l_offsets(l_sid) := DBMS_LOB.GETLENGTH(l_out);
        pdf_app(l_out, l_sid || ' 0 obj<< /Length ' || LENGTHB(l_ops)
                    || ' >>stream' || CHR(10) || l_ops || CHR(10)
                    || 'endstream endobj' || CHR(10));
        l_offsets(l_rid) := DBMS_LOB.GETLENGTH(l_out);
        pdf_app(l_out, l_rid || ' 0 obj' || l_resbody || 'endobj' || CHR(10));

        -- as imagens, byte a byte: o payload e binário e não pode passar por
        -- VARCHAR2 em momento nenhum
        l_img_n := l_img_id.FIRST;
        WHILE l_img_n IS NOT NULL LOOP
          -- O /SMask e um objeto de imagem SEPARADO, com id próprio, e o
          -- dicionário da imagem passa a apontar para ele. Emitido antes, para
          -- que o id já exista quando a imagem o citar.
          l_mid  := NULL;
          l_idic := p_srcs(s).ovl_img_dic(l_img_n);
          IF p_srcs(s).ovl_msk_dic.EXISTS(l_img_n) THEN
            l_mid := l_extra;  l_extra := l_extra + 1;
            l_offsets(l_mid) := DBMS_LOB.GETLENGTH(l_out);
            pdf_app(l_out, l_mid || ' 0 obj'
                        || p_srcs(s).ovl_msk_dic(l_img_n) || 'stream' || CHR(10));
            DBMS_LOB.COPY(l_out, p_srcs(s).ovl_msk_dat(l_img_n),
                          DBMS_LOB.GETLENGTH(p_srcs(s).ovl_msk_dat(l_img_n)),
                          DBMS_LOB.GETLENGTH(l_out) + 1, 1);
            pdf_app(l_out, CHR(10) || 'endstream endobj' || CHR(10));
            l_idic := RTRIM(l_idic);
            l_idic := SUBSTRB(l_idic, 1, LENGTHB(l_idic) - 2)
                   || ' /SMask ' || l_mid || ' 0 R >>';
          END IF;

          l_offsets(l_img_id(l_img_n)) := DBMS_LOB.GETLENGTH(l_out);
          pdf_app(l_out, l_img_id(l_img_n) || ' 0 obj'
                      || l_idic || 'stream' || CHR(10));
          DBMS_LOB.COPY(l_out, p_srcs(s).ovl_img_dat(l_img_n),
                        DBMS_LOB.GETLENGTH(p_srcs(s).ovl_img_dat(l_img_n)),
                        DBMS_LOB.GETLENGTH(l_out) + 1, 1);
          pdf_app(l_out, CHR(10) || 'endstream endobj' || CHR(10));
          l_img_n := l_img_id.NEXT(l_img_n);
        END LOOP;
      END IF;
      l_oid := l_needed.NEXT(l_oid);
    END LOOP;

    -- /Kids na ordem pedida (uma página pode repetir)
    FOR i IN 1 .. p_sel(s).COUNT LOOP
      l_kidcount := l_kidcount + 1;
      IF l_kidcount > 1 THEN
        l_buf := ' ';
      ELSE
        l_buf := NULL;
      END IF;
      l_buf := l_buf || (p_srcs(s).pages(p_sel(s)(i)) + l_shift) || ' 0 R';
      DBMS_LOB.WRITEAPPEND(l_kids, LENGTH(l_buf), l_buf);
    END LOOP;
  END LOOP;

  -- catálogo e no /Pages novos
  l_offsets(1) := DBMS_LOB.GETLENGTH(l_out);
  pdf_app(l_out, '1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj' || CHR(10));
  l_offsets(2) := DBMS_LOB.GETLENGTH(l_out);
  pdf_app(l_out, '2 0 obj<</Type/Pages/Count ' || l_kidcount || '/Kids[');
  pdf_app_clob(l_out, l_kids);
  pdf_app(l_out, ']>>endobj' || CHR(10));

  -- xref: entradas livres para os ids que não foram copiados
  l_size     := l_offsets.LAST + 1;
  l_xref_off := DBMS_LOB.GETLENGTH(l_out);
  pdf_app(l_out, 'xref' || CHR(10) || '0 ' || l_size || CHR(10)
               || '0000000000 65535 f ' || CHR(10));
  l_buf := NULL;
  FOR i IN 1 .. l_size - 1 LOOP
    IF l_offsets.EXISTS(i) THEN
      l_buf := l_buf || LPAD(l_offsets(i), 10, '0') || ' 00000 n ' || CHR(10);
    ELSE
      l_buf := l_buf || '0000000000 65535 f ' || CHR(10);
    END IF;
    IF LENGTHB(l_buf) > co_pdf_dict_limit THEN
      pdf_app(l_out, l_buf);
      l_buf := NULL;
    END IF;
  END LOOP;
  pdf_app(l_out, l_buf);

  pdf_app(l_out, 'trailer<</Size ' || l_size || '/Root 1 0 R'
               || CASE WHEN l_info IS NOT NULL THEN '/Info ' || l_info || ' 0 R' END
               || '>>' || CHR(10)
               || 'startxref' || CHR(10) || l_xref_off || CHR(10)
               || '%%EOF' || CHR(10));

  DBMS_LOB.FREETEMPORARY(l_kids);
  RETURN l_out;
EXCEPTION
  WHEN OTHERS THEN
    IF l_kids IS NOT NULL AND DBMS_LOB.ISTEMPORARY(l_kids) = 1 THEN
      DBMS_LOB.FREETEMPORARY(l_kids);
    END IF;
    IF l_out IS NOT NULL AND DBMS_LOB.ISTEMPORARY(l_out) = 1 THEN
      DBMS_LOB.FREETEMPORARY(l_out);
    END IF;
    RAISE;
END pdf_assemble;

--------------------------------------------------------------------------------
-- blob_to_base64: base64 de um BLOB de qualquer tamanho
--   (UTL_ENCODE.BASE64_ENCODE trabalha com RAW; o corte tem de ser múltiplo de 3)
--------------------------------------------------------------------------------
FUNCTION blob_to_base64(p_blob IN BLOB) RETURN CLOB IS
  co_chunk CONSTANT PLS_INTEGER := 22500;   -- múltiplo de 3, RAW cabe em 32767
  l_out CLOB;
  l_len PLS_INTEGER := NVL(DBMS_LOB.GETLENGTH(p_blob), 0);
  l_pos PLS_INTEGER := 1;
  l_amt PLS_INTEGER;
  l_txt VARCHAR2(32767);
BEGIN
  DBMS_LOB.CREATETEMPORARY(l_out, TRUE);
  WHILE l_pos <= l_len LOOP
    l_amt := LEAST(co_chunk, l_len - l_pos + 1);
    l_txt := UTL_RAW.CAST_TO_VARCHAR2(
               UTL_ENCODE.BASE64_ENCODE(DBMS_LOB.SUBSTR(p_blob, l_amt, l_pos)));
    -- BASE64_ENCODE quebra a saída em linhas de 64; o PDF em base64 não precisa
    l_txt := REPLACE(REPLACE(l_txt, CHR(13)), CHR(10));
    DBMS_LOB.WRITEAPPEND(l_out, LENGTH(l_txt), l_txt);
    l_pos := l_pos + l_amt;
  END LOOP;
  RETURN l_out;
END blob_to_base64;

/*******************************************************************************
* MergePDFs: junta os PDFs carregados, na ordem dada, num único documento
*
* Cópia de verdade os objetos de cada origem (páginas, fontes, imagens,
* anotações), renumerando as referências indiretas, e monta uma nova árvore
* de páginas. Nada e re-renderizado: o conteúdo original chega intacto.
*******************************************************************************/
FUNCTION MergePDFs(
  p_pdf_ids IN JSON_ARRAY_T,
  p_options IN JSON_OBJECT_T DEFAULT NULL
) RETURN BLOB IS
  l_srcs   pdf_source_list;
  l_sel    tpi2;
  l_pdf_id VARCHAR2(50);
  l_pages  PLS_INTEGER := 0;
  l_result BLOB;
BEGIN
  IF p_pdf_ids IS NULL OR p_pdf_ids.get_size() = 0 THEN
    RAISE_APPLICATION_ERROR(-20832, 'No PDF IDs provided for merge');
  END IF;

  FOR i IN 0 .. p_pdf_ids.get_size() - 1 LOOP
    l_pdf_id := p_pdf_ids.get_string(i);
    IF l_pdf_id IS NULL OR NOT g_loaded_pdfs.EXISTS(l_pdf_id) THEN
      RAISE_APPLICATION_ERROR(-20833, 'PDF ID not loaded: ' || l_pdf_id);
    END IF;
    l_srcs(i + 1) := pdf_src_load(g_loaded_pdfs(l_pdf_id).pdf_blob);
    l_sel(i + 1)  := pdf_parse_pages('ALL', l_srcs(i + 1).pages.COUNT);
    l_pages := l_pages + l_srcs(i + 1).pages.COUNT;
  END LOOP;

  log_message(2, 'Merging ' || p_pdf_ids.get_size() || ' PDFs (' ||
              l_pages || ' pages total)...');

  -- o /Info é o do primeiro documento da lista: título e autor do documento base
  l_result := pdf_assemble(l_srcs, l_sel, 1);

  log_message(2, 'Merged PDF: ' || DBMS_LOB.GETLENGTH(l_result) || ' bytes');
  RETURN l_result;
EXCEPTION
  WHEN OTHERS THEN
    IF SQLCODE BETWEEN -20999 AND -20000 THEN
      RAISE;
    ELSE
      log_message(1, 'Merge error: ' || SQLERRM);
      RAISE_APPLICATION_ERROR(-20834, 'Merge failed: ' || SQLERRM);
    END IF;
END MergePDFs;

/*******************************************************************************
* SplitPDF: divide o PDF carregado nos intervalos pedidos
*
* Devolve um array JSON com cada parte em base64. O PDF de origem e indexado
* uma única vez; cada parte leva só os objetos alcançáveis a partir das suas
* páginas.
*******************************************************************************/
FUNCTION SplitPDF(
  p_pdf_id IN VARCHAR2,
  p_page_ranges IN JSON_ARRAY_T
) RETURN JSON_ARRAY_T IS
  l_result JSON_ARRAY_T := JSON_ARRAY_T();
  l_srcs   pdf_source_list;
  l_sel    tpi2;
  l_src    pdf_source_rec;
  l_range  VARCHAR2(200);
  l_part   BLOB;
  l_b64    CLOB;
  l_used   tbool;
BEGIN
  IF NOT g_loaded_pdfs.EXISTS(p_pdf_id) THEN
    RAISE_APPLICATION_ERROR(-20831, 'PDF ID not found: ' || p_pdf_id);
  END IF;
  IF p_page_ranges IS NULL OR p_page_ranges.get_size() = 0 THEN
    RAISE_APPLICATION_ERROR(-20835, 'No page ranges provided');
  END IF;

  log_message(2, 'Splitting PDF ' || p_pdf_id || '...');
  l_src := pdf_src_load(g_loaded_pdfs(p_pdf_id).pdf_blob);

  FOR i IN 0 .. p_page_ranges.get_size() - 1 LOOP
    l_range := p_page_ranges.get_string(i);
    l_srcs.DELETE;
    l_sel.DELETE;
    l_srcs(1) := l_src;
    l_sel(1)  := pdf_parse_pages(l_range, l_src.pages.COUNT);

    -- intervalos sobrepostos entre as partes indicam engano do chamador
    FOR k IN 1 .. l_sel(1).COUNT LOOP
      IF l_used.EXISTS(l_sel(1)(k)) THEN
        RAISE_APPLICATION_ERROR(-20836,
          'Intervalos sobrepostos: a pagina ' || l_sel(1)(k) ||
          ' aparece em mais de uma parte');
      END IF;
      l_used(l_sel(1)(k)) := TRUE;
    END LOOP;

    -- a parte leva o /Info do documento de origem
    l_part := pdf_assemble(l_srcs, l_sel, 1);
    l_b64  := blob_to_base64(l_part);
    l_result.append(l_b64);

    log_message(3, 'Split part ' || (i + 1) || ': ' || l_range || ' (' ||
                DBMS_LOB.GETLENGTH(l_part) || ' bytes)');
    DBMS_LOB.FREETEMPORARY(l_part);
    -- blob_to_base64 devolve CLOB temporário, e o append já copiou o valor
    -- para o JSON. Sem isto vaza um LOB de duração de SESSÃO por intervalo:
    -- reatribuir l_b64 na volta do laço não libera o anterior.
    IF l_b64 IS NOT NULL THEN
      DBMS_LOB.FREETEMPORARY(l_b64);
    END IF;
  END LOOP;

  RETURN l_result;
END SplitPDF;

FUNCTION ExtractPages(
  p_pdf_id IN VARCHAR2,
  p_pages IN VARCHAR2,
  p_options IN JSON_OBJECT_T DEFAULT NULL
) RETURN BLOB IS
  l_srcs   pdf_source_list;
  l_sel    tpi2;
  l_result BLOB;
BEGIN
  IF NOT g_loaded_pdfs.EXISTS(p_pdf_id) THEN
    RAISE_APPLICATION_ERROR(-20831, 'PDF ID not found: ' || p_pdf_id);
  END IF;
  IF p_pages IS NULL OR LENGTH(TRIM(p_pages)) = 0 THEN
    RAISE_APPLICATION_ERROR(-20838, 'Invalid page specification');
  END IF;

  log_message(2, 'Extracting pages ' || p_pages || ' from ' || p_pdf_id);

  l_srcs(1) := pdf_src_load(g_loaded_pdfs(p_pdf_id).pdf_blob);
  l_sel(1)  := pdf_parse_pages(p_pages, l_srcs(1).pages.COUNT);
  -- o extrato leva o /Info do documento de origem
  l_result  := pdf_assemble(l_srcs, l_sel, 1);

  log_message(3, 'Extracted ' || l_sel(1).COUNT || ' page(s), ' ||
              DBMS_LOB.GETLENGTH(l_result) || ' bytes');
  RETURN l_result;
END ExtractPages;

--------------------------------------------------------------------------------
-- Segurança do documento: cifragem e permissões
--------------------------------------------------------------------------------

/*******************************************************************************
* PL_FPDF_UTIL.crypto_md5 / PL_FPDF_UTIL.crypto_rc4: MD5 e RC4 sem depender de DBMS_CRYPTO
*
* O PDF com revisão 2/3 usa MD5 e RC4 -- ambos obsoletos como segurança, mas
* e o que a especificação manda para esse nível, e não e escolha daqui.
*
* MD5 sai de STANDARD_HASH, função SQL nativa desde o 12c: não precisa de GRANT
* nenhum. RC4 são poucas linhas e esta implementado abaixo.
*
* Antes isto dependia de EXECUTE em SYS.DBMS_CRYPTO, o que na prática levava
* quem não tinha o privilégio a criar um substituto no próprio schema -- e um
* substituto que "cifra" com XOR simples, ou que devolve a entrada, faz o PDF
* sair marcado como protegido com o /O em TEXTO CLARO e QUALQUER senha ser
* aceita, sem erro nenhum. Sem dependência externa esse risco desaparece.
*******************************************************************************/
FUNCTION rc4_crypt(p_data RAW, p_key RAW) RETURN RAW IS
BEGIN
  RETURN PL_FPDF_UTIL.crypto_rc4(p_data, p_key);
END rc4_crypt;
-- pdf_pad_password: a senha nos 32 bytes que a especificação exige.
--
-- A regra dos algoritmos 2 e 3 e: os bytes da senha, até 32, seguidos do
-- INÍCIO da cadeia de enchimento padrão. O código anterior usava
-- RPAD(senha, 32, CHR(0)) e só depois concatenava o enchimento, cortando em
-- 32 -- ou seja, completava com ZEROS e nunca chegava a usar a cadeia do
-- padrão. O /O gerado assim não e aceito por leitor conforme.
FUNCTION pdf_pad_password(p_pwd VARCHAR2) RETURN RAW IS
  l_raw RAW(32);
  l_len PLS_INTEGER;
BEGIN
  l_raw := UTL_RAW.CAST_TO_RAW(SUBSTR(NVL(p_pwd, ''), 1, 32));
  l_len := NVL(UTL_RAW.LENGTH(l_raw), 0);
  IF l_len >= 32 THEN
    RETURN UTL_RAW.SUBSTR(l_raw, 1, 32);
  ELSIF l_len = 0 THEN
    RETURN c_PDF_PADDING;
  END IF;
  RETURN UTL_RAW.CONCAT(l_raw, UTL_RAW.SUBSTR(c_PDF_PADDING, 1, 32 - l_len));
END pdf_pad_password;

/*******************************************************************************
* rc4_key_xor: chave RC4 com XOR byte a byte pelo número da rodada
*
* Usado pelas 19 rodadas extras dos algoritmos 3 (cifrar /O) e 7 (decifrar /O)
* quando a revisão e 3 ou maior. Cuidados que já custaram dois bugs:
*   - CAST_FROM_BINARY_INTEGER devolve 4 bytes, e BIT_XOR de 1 com 4 devolve 4:
*     e preciso pegar só o byte menos significativo;
*   - UTL_RAW.SUBSTR(x, 1, 0) e inválido, então a chave e montada acumulando.
*******************************************************************************/
FUNCTION rc4_key_xor(p_key RAW, p_i PLS_INTEGER) RETURN RAW IS
  l_out RAW(32);
  l_idx RAW(1);
  l_b   RAW(1);
BEGIN
  l_idx := UTL_RAW.SUBSTR(UTL_RAW.CAST_FROM_BINARY_INTEGER(p_i), 4, 1);
  FOR j IN 1 .. UTL_RAW.LENGTH(p_key) LOOP
    l_b := UTL_RAW.BIT_XOR(UTL_RAW.SUBSTR(p_key, j, 1), l_idx);
    IF l_out IS NULL THEN
      l_out := l_b;
    ELSE
      l_out := UTL_RAW.CONCAT(l_out, l_b);
    END IF;
  END LOOP;
  RETURN l_out;
END rc4_key_xor;

/*******************************************************************************
* compute_object_key: a chave de UM objeto (algoritmo 1)
*******************************************************************************/
FUNCTION compute_object_key(
  p_enc_key RAW,
  p_obj_num PLS_INTEGER,
  p_gen_num PLS_INTEGER DEFAULT 0,
  p_key_length PLS_INTEGER DEFAULT 128
) RETURN RAW IS
  l_input RAW(100);
  l_hash RAW(16);
  l_key_len PLS_INTEGER;
BEGIN
  -- obj_key = MD5(encryption_key + obj_num(3 bytes LE) + gen_num(2 bytes LE))
  l_input := UTL_RAW.CONCAT(
    p_enc_key,
    UTL_RAW.SUBSTR(UTL_RAW.CAST_FROM_BINARY_INTEGER(p_obj_num, UTL_RAW.LITTLE_ENDIAN), 1, 3),
    UTL_RAW.SUBSTR(UTL_RAW.CAST_FROM_BINARY_INTEGER(p_gen_num, UTL_RAW.LITTLE_ENDIAN), 1, 2)
  );

  l_hash := PL_FPDF_UTIL.crypto_md5(l_input);

  -- Key length is min(n+5, 16) bytes
  l_key_len := LEAST((p_key_length / 8) + 5, 16);

  RETURN UTL_RAW.SUBSTR(l_hash, 1, l_key_len);
END compute_object_key;

/*******************************************************************************
* compute_owner_key: o hash da senha de proprietário (algoritmo 3)
*******************************************************************************/
FUNCTION compute_owner_key(
  p_owner_pwd VARCHAR2,
  p_user_pwd VARCHAR2,
  p_key_length PLS_INTEGER
) RETURN RAW IS
  l_pwd_to_use VARCHAR2(100);
  l_padded RAW(32);
  l_hash RAW(32);
  l_key_len PLS_INTEGER;
BEGIN
  -- usa a senha de proprietário; vazia, usa a de usuário
  l_pwd_to_use := NVL(p_owner_pwd, p_user_pwd);

  -- Pad password to 32 bytes (senha + início da string de preenchimento)
  l_padded := pdf_pad_password(l_pwd_to_use);

  -- hash MD5
  l_hash := PL_FPDF_UTIL.crypto_md5(l_padded);

  -- com 128 bits, são mais 50 rodadas de hash
  IF p_key_length > 40 THEN
    FOR i IN 1..50 LOOP
      l_hash := PL_FPDF_UTIL.crypto_md5(l_hash);
    END LOOP;
  END IF;

  -- Return first n bytes as key
  l_key_len := p_key_length / 8;
  RETURN UTL_RAW.SUBSTR(l_hash, 1, l_key_len);
END compute_owner_key;

/*******************************************************************************
* compute_owner_value: a entrada /O do dicionário de cifragem (algoritmo 3)
*******************************************************************************/
FUNCTION compute_owner_value(
  p_owner_pwd VARCHAR2,
  p_user_pwd VARCHAR2,
  p_key_length PLS_INTEGER
) RETURN RAW IS
  l_key RAW(16);
  l_user_padded RAW(32);
  l_result RAW(32);
BEGIN
  -- a chave do proprietário
  l_key := compute_owner_key(p_owner_pwd, p_user_pwd, p_key_length);

  -- Pad user password (senha + início da string de preenchimento)
  l_user_padded := pdf_pad_password(p_user_pwd);

  -- cifra com RC4
  l_result := PL_FPDF_UTIL.crypto_rc4(l_user_padded, l_key);

  -- Algoritmo 3, passo f: para revisão 3+ são mais 19 rodadas com K XOR i.
  -- Sem isto a cifragem fazia UMA rodada e verify_password desfazia VINTE:
  -- a senha de proprietário nunca conferia ('Invalid password'), e o /O gerado
  -- não era aceito por leitores que seguem a especificação.
  IF p_key_length > 40 THEN
    FOR i IN 1 .. 19 LOOP
      l_result := PL_FPDF_UTIL.crypto_rc4(l_result, rc4_key_xor(l_key, i));
    END LOOP;
  END IF;

  RETURN l_result;
END compute_owner_value;

--------------------------------------------------------------------------------
-- compute_encryption_key_raw: algoritmo 2 a partir da senha JA preenchida (RAW)
--
-- Existe porque verify_password, no caminho da senha de proprietário, obtém a
-- senha de usuário decifrando /O: são 32 bytes quaisquer, não um texto. Passa-
-- los por VARCHAR2 para o RPAD/SUBSTR corrompia o preenchimento — os dois
-- contam CARACTERES, e bytes arbitrários em charset multibyte não são 32
-- caracteres de 1 byte. A chave saia errada e a senha nunca conferia.
--------------------------------------------------------------------------------
FUNCTION compute_encryption_key_raw(
  p_user_padded RAW,
  p_o_value RAW,
  p_permissions PLS_INTEGER,
  p_file_id RAW,
  p_key_length PLS_INTEGER
) RETURN RAW IS
  l_input RAW(2000);
  l_user_padded RAW(32) := p_user_padded;
  l_perm_bytes RAW(4);
  l_hash RAW(16);
  l_key_len PLS_INTEGER;
BEGIN
  -- Convert permissions to little-endian bytes
  l_perm_bytes := UTL_RAW.CAST_FROM_BINARY_INTEGER(p_permissions, UTL_RAW.LITTLE_ENDIAN);

  -- Concatenate: padded password + O value + permissions + file ID
  l_input := UTL_RAW.CONCAT(l_user_padded, p_o_value);
  l_input := UTL_RAW.CONCAT(l_input, l_perm_bytes);
  l_input := UTL_RAW.CONCAT(l_input, p_file_id);

  -- hash MD5
  l_hash := PL_FPDF_UTIL.crypto_md5(l_input);

  -- com 128 bits, são mais 50 rodadas de hash
  IF p_key_length > 40 THEN
    l_key_len := p_key_length / 8;
    FOR i IN 1..50 LOOP
      l_hash := PL_FPDF_UTIL.crypto_md5(UTL_RAW.SUBSTR(l_hash, 1, l_key_len));
    END LOOP;
  END IF;

  -- Return first n bytes
  l_key_len := p_key_length / 8;
  RETURN UTL_RAW.SUBSTR(l_hash, 1, l_key_len);
END compute_encryption_key_raw;

/*******************************************************************************
* compute_encryption_key: a chave do documento (algoritmo 2)
*   Recebe a senha como texto, preenche até 32 bytes e delega.
*******************************************************************************/
-- compute_encryption_key: a chave do documento (algoritmo 2) a partir da senha
-- como TEXTO. Preenche e delega ao _raw, que faz a conta.
FUNCTION compute_encryption_key(
  p_user_pwd VARCHAR2,
  p_o_value RAW,
  p_permissions PLS_INTEGER,
  p_file_id RAW,
  p_key_length PLS_INTEGER
) RETURN RAW IS
BEGIN
  RETURN compute_encryption_key_raw(pdf_pad_password(p_user_pwd),
           p_o_value, p_permissions, p_file_id, p_key_length);
END compute_encryption_key;

/*******************************************************************************
* compute_user_value: a entrada /U do dicionário de cifragem (algoritmos 4 e 5)
*******************************************************************************/
FUNCTION compute_user_value(
  p_encryption_key RAW,
  p_file_id RAW,
  p_key_length PLS_INTEGER
) RETURN RAW IS
  l_result RAW(32);
  l_hash RAW(16);
BEGIN
  IF p_key_length <= 40 THEN
    -- algoritmo 4: cifra o enchimento com RC4
    l_result := PL_FPDF_UTIL.crypto_rc4(c_PDF_PADDING, p_encryption_key);
  ELSE
    -- algoritmo 5: MD5 do enchimento com o /ID
    l_hash := PL_FPDF_UTIL.crypto_md5(UTL_RAW.CONCAT(c_PDF_PADDING, p_file_id));

    -- cifra com RC4
    l_result := PL_FPDF_UTIL.crypto_rc4(l_hash, p_encryption_key);

    -- Algoritmo 5, passo (e): mais 19 rodadas com a chave sofrendo XOR pelo
    -- número da rodada. Sem isto o /U não bate com o que qualquer leitor
    -- conforme calcula, e o PDF cifrado não abre em lugar nenhum.
    FOR i IN 1 .. 19 LOOP
      l_result := PL_FPDF_UTIL.crypto_rc4(l_result, rc4_key_xor(p_encryption_key, i));
    END LOOP;

    -- Pad to 32 bytes
    l_result := UTL_RAW.CONCAT(l_result, HEXTORAW('00000000000000000000000000000000'));
    l_result := UTL_RAW.SUBSTR(l_result, 1, 32);
  END IF;

  RETURN l_result;
END compute_user_value;

/*******************************************************************************
* generate_file_id: gera o /ID do documento
*******************************************************************************/
FUNCTION generate_file_id RETURN RAW IS
BEGIN
  RETURN PL_FPDF_UTIL.crypto_md5(
    UTL_RAW.CAST_TO_RAW(
      TO_CHAR(SYSTIMESTAMP, 'YYYY-MM-DD HH24:MI:SS.FF9') || SYS_GUID()
    )
  );
END generate_file_id;

--------------------------------------------------------------------------------
-- sec_cifrar_strings: cifra as strings literais (entre parênteses) de um dicionário
--
-- Cada string do PDF e cifrada com a chave do objeto, como os streams. O
-- escape tem de ser refeito depois: bytes ( ) \ e as quebras de linha não
-- podem sair crus dentro de uma string literal.
--
-- TUDO EM RAW, de propósito. A versão anterior percorria o dicionário com
-- SUBSTRB(p_dic, k, 1) e remontava o conteúdo da string byte a byte num
-- VARCHAR2. Num banco AL32UTF8 isso não é seguro: extrair UM byte do meio de
-- um caractere multibyte não devolve aquele byte, e a cifra produz metade dos
-- bytes acima de 127. Os bytes ASCII atravessavam intactos e os altos voltavam
-- alterados.
--
-- O sintoma era característico e demorou a ser lido: como o RC4 e cifra de
-- FLUXO, corromper o byte i da cifra corrompe só o byte i do texto — o título
-- voltava com a maioria das letras certas e algumas trocadas, em vez de virar
-- lixo inteiro. Com AES o mesmo estrago aparecia como preenchimento inválido.
--
-- RAW não tem charset. UTL_RAW.CAST_TO_RAW e UTL_RAW.CAST_TO_VARCHAR2 são
-- inversas exatas e não convertem nada — são as mesmas que pdf_read e pdf_app
-- usam para atravessar o arquivo byte a byte.
--------------------------------------------------------------------------------
FUNCTION sec_cifrar_strings(
  p_dic      IN VARCHAR2,
  p_ok       IN RAW,
  p_aes      IN BOOLEAN DEFAULT FALSE,
  p_decifrar IN BOOLEAN DEFAULT FALSE
) RETURN VARCHAR2 IS
  co_abre  CONSTANT PLS_INTEGER := 40;    -- (
  co_fecha CONSTANT PLS_INTEGER := 41;    -- )
  co_barra CONSTANT PLS_INTEGER := 92;    -- \

  -- Sem inicializador: a guarda de tamanho tem de rodar ANTES do
  -- CAST_TO_RAW, e RAISE_APPLICATION_ERROR e PROCEDURE — não cabe numa
  -- expressão de declaração. Ver o bloco no início do BEGIN.
  l_raw   RAW(32767);
  l_n     PLS_INTEGER;
  l_out   RAW(32767);
  l_i     PLS_INTEGER := 1;
  l_ini   PLS_INTEGER;
  l_j     PLS_INTEGER;
  l_prof  PLS_INTEGER;
  l_texto RAW(32767);
  l_cif   RAW(32767);
  l_hex   VARCHAR2(32767);
  l_b     PLS_INTEGER;

  -- valor do byte na posição p (base 1)
  FUNCTION b_em(p IN PLS_INTEGER) RETURN PLS_INTEGER IS
  BEGIN
    RETURN TO_NUMBER(RAWTOHEX(UTL_RAW.SUBSTR(l_raw, p, 1)), 'XX');
  END b_em;

  -- A saída não cabe sempre que a entrada coube.
  --
  -- p_dic vem do pdf_read, que já para em 32767, então l_raw NUNCA estoura na
  -- entrada. O que cresce e a SAÍDA: cada string cifrada vira hexadecimal, e o
  -- AES ainda soma 16 bytes de IV mais o preenchimento. Um dicionário com
  -- muitas strings longas passa dos 32767 aqui, no CONCAT.
  --
  -- Não da para prever isso pelo tamanho da ENTRADA — a primeira tentativa de
  -- guarda recusava tudo acima de 16000 bytes e derrubou 27 verificações de
  -- cifragem que passavam, com dicionários de 32092 bytes e strings curtas.
  -- O teste tem de ficar onde o estouro acontece.
  PROCEDURE juntar(p_pedaco IN RAW) IS
  BEGIN
    IF NVL(UTL_RAW.LENGTH(p_pedaco), 0) > 0 THEN
      IF NVL(UTL_RAW.LENGTH(l_out), 0)
         + UTL_RAW.LENGTH(p_pedaco) > 32767 THEN
        RAISE_APPLICATION_ERROR(-20841,
          'A cifragem das strings deste objeto passa de 32767 bytes: o texto '
          || 'cifrado vira hexadecimal e o AES soma IV e preenchimento. '
          || 'Dicionario de entrada: ' || l_n || ' bytes. Este PDF nao pode '
          || 'ser cifrado sem truncar o objeto.');
      END IF;
      l_out := CASE WHEN l_out IS NULL THEN p_pedaco
                    ELSE UTL_RAW.CONCAT(l_out, p_pedaco) END;
    END IF;
  END juntar;
BEGIN
  l_raw := UTL_RAW.CAST_TO_RAW(p_dic);
  l_n   := NVL(UTL_RAW.LENGTH(l_raw), 0);

  WHILE l_i <= l_n LOOP
    IF b_em(l_i) != co_abre THEN
      -- trecho fora de string: cópia até o próximo '(' de uma vez só
      l_j := l_i;
      WHILE l_j <= l_n AND b_em(l_j) != co_abre LOOP
        l_j := l_j + 1;
      END LOOP;
      juntar(UTL_RAW.SUBSTR(l_raw, l_i, l_j - l_i));
      l_i := l_j;
      CONTINUE;
    END IF;

    -- lê até o ')' correspondente, respeitando escape e aninhamento
    l_ini  := l_i + 1;
    l_prof := 1;
    l_j    := l_ini;
    WHILE l_j <= l_n AND l_prof > 0 LOOP
      l_b := b_em(l_j);
      IF l_b = co_barra THEN
        l_j := l_j + 1;                          -- pula o caractere escapado
      ELSIF l_b = co_abre THEN
        l_prof := l_prof + 1;
      ELSIF l_b = co_fecha THEN
        l_prof := l_prof - 1;
        EXIT WHEN l_prof = 0;
      END IF;
      l_j := l_j + 1;
    END LOOP;

    -- Sem ')' correspondente, este '(' NÃO abre string.
    --
    -- Era o defeito: a varredura acima ia até o fim do dicionário, e o resto
    -- inteiro virava "uma string". O l_hex abaixo guarda DOIS caracteres por
    -- byte, então qualquer pseudo-string acima de ~16 KB estourava o
    -- VARCHAR2(32767) — ORA-06502, que o EncryptPDF rebatizava como
    -- '-20852 Encryption failed'. Um parêntese solto em dado binário lido
    -- como ASCII basta para disparar, e era o que derrubava a cifragem das
    -- amostras.
    --
    -- Um leitor de PDF tolerante trata esse '(' como byte comum e segue. E o
    -- que se faz aqui: emite o byte e avança um, sem consumir o resto.
    IF l_prof > 0 THEN
      juntar(UTL_RAW.SUBSTR(l_raw, l_i, 1));
      l_i := l_i + 1;
      CONTINUE;
    END IF;

    -- desfaz o escape do conteúdo original
    l_hex := NULL;
    DECLARE
      l_k PLS_INTEGER := l_ini;
    BEGIN
      -- l_k <= l_n também: uma barra invertida solta no fim empurraria l_j
      -- para além do ultimo byte, e UTL_RAW.SUBSTR fora da faixa levanta
      WHILE l_k < l_j AND l_k <= l_n LOOP
        l_b := b_em(l_k);
        IF l_b = co_barra AND l_k + 1 < l_j THEN
          l_b := b_em(l_k + 1);
          l_hex := l_hex || CASE l_b
                              WHEN 110 THEN '0A'   -- \n
                              WHEN 114 THEN '0D'   -- \r
                              WHEN 116 THEN '09'   -- \t
                              ELSE LPAD(TO_CHAR(l_b, 'FMXX'), 2, '0') END;
          l_k := l_k + 2;
        ELSE
          l_hex := l_hex || LPAD(TO_CHAR(l_b, 'FMXX'), 2, '0');
          l_k := l_k + 1;
        END IF;
        -- Simétrica ao teto de 16000 que já existia na SAÍDA: aqui o l_hex
        -- guarda dois caracteres por byte, então 16000 bytes de string já
        -- ocupam 32000 dos 32767. Sem isto o estouro chega como ORA-06502 sem
        -- dizer de onde.
        IF LENGTH(l_hex) > 32000 THEN
          RAISE_APPLICATION_ERROR(-20866,
            'String literal com mais de 16000 bytes nao cabe no escape.');
        END IF;
      END LOOP;
    END;
    l_texto := CASE WHEN l_hex IS NOT NULL THEN HEXTORAW(l_hex) END;

    -- cifra e reescreve, escapando de novo
    l_hex := NULL;
    IF l_texto IS NOT NULL THEN
      -- No AES o resultado e MAIOR que a entrada (IV mais preenchimento);
      -- como a string e reescapada de qualquer forma, isso não incomoda aqui —
      -- ao contrário do /Length dos streams, que precisa mudar. O RC4 e
      -- simétrico; o AES-CBC não e, então a volta tem caminho próprio.
      l_cif := CASE
                 WHEN p_aes AND p_decifrar
                   THEN PL_FPDF_UTIL.aes_cbc_decifrar_raw(p_ok, l_texto)
                 WHEN p_aes
                   THEN PL_FPDF_UTIL.aes_cbc_cifrar_raw(p_ok, l_texto)
                 ELSE PL_FPDF_UTIL.crypto_rc4(l_texto, p_ok) END;
      IF UTL_RAW.LENGTH(l_cif) > 16000 THEN
        RAISE_APPLICATION_ERROR(-20866,
          'String literal de ' || UTL_RAW.LENGTH(l_cif)
          || ' bytes nao cabe no escape (teto 16000).');
      END IF;
      FOR b IN 1 .. UTL_RAW.LENGTH(l_cif) LOOP
        l_b := TO_NUMBER(RAWTOHEX(UTL_RAW.SUBSTR(l_cif, b, 1)), 'XX');
        l_hex := l_hex || CASE
                   WHEN l_b IN (co_abre, co_fecha, co_barra)
                     THEN '5C' || LPAD(TO_CHAR(l_b, 'FMXX'), 2, '0')
                   WHEN l_b = 13 THEN '5C72'      -- \r
                   WHEN l_b = 10 THEN '5C6E'      -- \n
                   ELSE LPAD(TO_CHAR(l_b, 'FMXX'), 2, '0') END;
      END LOOP;
    END IF;

    juntar(HEXTORAW('28'));                       -- (
    IF l_hex IS NOT NULL THEN
      juntar(HEXTORAW(l_hex));
    END IF;
    juntar(HEXTORAW('29'));                       -- )
    l_i := l_j + 1;
  END LOOP;

  RETURN CASE WHEN l_out IS NOT NULL
              THEN UTL_RAW.CAST_TO_VARCHAR2(l_out) END;
END sec_cifrar_strings;

--------------------------------------------------------------------------------
-- sec_e_estrutura: o objeto descreve a estrutura do arquivo de ORIGEM?
--
-- /Type /ObjStm e /Type /XRef existem para dizer como aquele arquivo esta
-- organizado. A saída da cifragem leva xref clássica e não tem object stream
-- nenhum, então cópia-los produziria um arquivo que se descreve de duas formas
-- contraditórias — e a que o leitor escolher não e a nossa.
--------------------------------------------------------------------------------
FUNCTION sec_e_estrutura(p_src IN pdf_source_rec, p_oid IN PLS_INTEGER)
  RETURN BOOLEAN IS
BEGIN
  -- pdf_obj_body, e não uma janela de tamanho fixo a partir do offset: a
  -- janela ATRAVESSA o fim do objeto e alcança o dicionário do seguinte. Num
  -- arquivo em que o object stream vem logo depois do fluxo de conteúdo, o
  -- /Type /ObjStm dele era encontrado ao examinar o fluxo — que era então
  -- descartado como se fosse estrutura, deixando a página sem /Contents. O
  -- arquivo continuava abrindo, com a página em branco.
  RETURN NVL(pdf_dict_value(pdf_obj_body(p_src, p_oid), '/Type'), 'x')
         IN ('/ObjStm', '/XRef');
EXCEPTION
  WHEN OTHERS THEN
    RETURN FALSE;
END sec_e_estrutura;

--------------------------------------------------------------------------------
-- sec_cifrar_objetos: aplica RC4 a cada stream e string do documento
--
-- Algoritmo 1 da especificação: cada objeto e cifrado com uma chave própria,
-- MD5(chave + numero(3 bytes LE) + geracao(2 bytes LE)). O dicionário /Encrypt
-- fica de fora — seus /O e /U já são resultado dos algoritmos 3 e 5.
--
-- RC4 e cifra de fluxo: o tamanho do payload não muda, então /Length continua
-- valendo. As strings, porem, podem crescer ao serem reescapadas, e por isso os
-- offsets são devolvidos em o_offsets para o chamador montar a xref depois de
-- acrescentar o objeto /Encrypt.
--
-- Serve também para DECIFRAR: RC4 e simétrico e o tratamento das strings
-- (desescapa, RC4, reescapa) e o seu próprio inverso. Na decifragem o objeto
-- /Encrypt precisa sair do arquivo, e p_pular diz qual é — ele não é emitido e
-- não ganha entrada na xref.
--------------------------------------------------------------------------------
PROCEDURE sec_cifrar_objetos(
  p_pdf      IN     BLOB,
  p_key      IN     RAW,
  p_key_bits IN     PLS_INTEGER,
  o_pdf      IN OUT NOCOPY BLOB,
  o_offsets  IN OUT NOCOPY tpi,
  o_max      OUT    PLS_INTEGER,
  o_root     OUT    PLS_INTEGER,
  o_info     OUT    PLS_INTEGER,
  p_pular    IN     PLS_INTEGER DEFAULT NULL,
  p_aes      IN     BOOLEAN DEFAULT FALSE,
  p_r6       IN     BOOLEAN DEFAULT FALSE,
  p_decifrar IN     BOOLEAN DEFAULT FALSE
) IS
  l_src    pdf_source_rec;
  l_ordem  tpi;
  l_oid    PLS_INTEGER;
  l_start  PLS_INTEGER;
  l_end    PLS_INTEGER;
  l_dend   PLS_INTEGER;
  l_slen   PLS_INTEGER;
  l_ok     RAW(32);
  l_dic    VARCHAR2(32767);
  l_tmp    PLS_INTEGER;
  l_ent    BLOB;
  l_cif    BLOB;
  l_novo   PLS_INTEGER;
BEGIN
  -- Na DECIFRAGEM a origem está cifrada, e o object stream vem cifrado junto:
  -- a chave precisa entrar aqui, senão ele não infla. Na cifragem a origem
  -- esta em claro e não há chave a passar.
  l_src := pdf_src_load(p_pdf,
             p_chave => CASE WHEN p_decifrar THEN p_key END,
             p_aes   => p_aes,
             p_r6    => p_r6);
  o_max := 0;
  o_root := l_src.root;
  o_info := l_src.info;

  -- Achatar: os objetos que moram dentro de um object stream saem de lá e
  -- viram objetos de primeiro nível; os próprios ObjStm e XRef não são
  -- copiados, porque descrevem uma estrutura que o arquivo de saída não vai
  -- ter — ele leva xref clássica.
  l_oid := l_src.xref.FIRST;
  WHILE l_oid IS NOT NULL LOOP
    IF (p_pular IS NULL OR l_oid != p_pular)
       AND NOT sec_e_estrutura(l_src, l_oid) THEN
      l_ordem(l_ordem.COUNT + 1) := l_oid;
      IF l_oid > o_max THEN
        o_max := l_oid;
      END IF;
    END IF;
    l_oid := l_src.xref.NEXT(l_oid);
  END LOOP;

  -- ordena por offset: a xref e indexada por id, e os objetos não aparecem no
  -- arquivo necessariamente nessa ordem. Quem veio de object stream não tem
  -- offset — vai para o fim, na ordem do id.
  FOR i IN 1 .. l_ordem.COUNT - 1 LOOP
    FOR j IN 1 .. l_ordem.COUNT - i LOOP
      IF NVL(l_src.xref(l_ordem(j)).offset, 2147483647)
         > NVL(l_src.xref(l_ordem(j + 1)).offset, 2147483647) THEN
        l_tmp := l_ordem(j); l_ordem(j) := l_ordem(j + 1); l_ordem(j + 1) := l_tmp;
      END IF;
    END LOOP;
  END LOOP;

  -- A versão do arquivo tem de acompanhar a cifra: AESV2 pede 1.6 e AESV3
  -- pede 1.7. Escrever 1.4 num arquivo com AES e afirmar o que não e.
  pdf_app(o_pdf, CASE WHEN p_decifrar THEN '%PDF-1.4'
                      WHEN p_r6       THEN '%PDF-1.7'
                      WHEN p_aes      THEN '%PDF-1.6'
                      ELSE '%PDF-1.4' END || CHR(10));

  FOR i IN 1 .. l_ordem.COUNT LOOP
    l_oid := l_ordem(i);
    o_offsets(l_oid) := DBMS_LOB.GETLENGTH(o_pdf);

    -- ── objeto que veio de dentro de um object stream ────────────────────
    -- Ele não tem posição no arquivo e não pode ter stream (a especificação
    -- proíbe): o corpo já está materializado, e o que resta é a assimetria
    -- das strings, logo abaixo.
    IF l_src.objstm.EXISTS(l_oid) THEN
      l_ok := CASE WHEN p_r6 THEN p_key
                   WHEN p_aes THEN PL_FPDF_UTIL.aes_chave_objeto(p_key, l_oid, 0)
                   ELSE compute_object_key(p_key, l_oid, 0, p_key_bits) END;
      l_dic := l_src.objstm(l_oid);
      -- Dentro de um object stream as strings NÃO são cifradas uma a uma: o
      -- que se cifra e o stream inteiro (PDF 32000-1, 7.5.7).
      --   cifrando   -> agora que o objeto e de primeiro nível, as strings
      --                 passam a precisar de cifra própria
      --   decifrando -> elas já saíram em claro junto com o stream; passá-las
      --                 pela decifragem de novo as transforma em lixo
      -- Errar isso não quebra o arquivo: ele abre, as páginas aparecem, e só o
      -- título ou o texto de uma anotação sai embaralhado.
      IF NOT p_decifrar THEN
        l_dic := sec_cifrar_strings(l_dic, l_ok, p_aes, FALSE);
      END IF;
      -- Em pedaços, não concatenado: l_dic e VARCHAR2(32767) e pode estar
      -- cheio. 'l_oid || '' 0 obj'' || l_dic || CHR(10)' monta um VARCHAR2
      -- MAIOR que l_dic e estoura ORA-06502 antes de o pdf_app ser chamado —
      -- e o erro sai do EncryptPDF sem dizer que foi aqui.
      pdf_app(o_pdf, l_oid || ' 0 obj');
      pdf_app(o_pdf, l_dic);
      pdf_app(o_pdf, CHR(10));
      CONTINUE;
    END IF;

    pdf_obj_extent(l_src, l_oid, l_start, l_end, l_dend, l_slen);
    -- A chave depende da revisão: no R6 (AES-256) NÃO há chave por objeto — a
    -- do arquivo e usada direto. No V4 (AES-128) e a mesma do RC4 mais os
    -- quatro bytes 'sAlT'.
    l_ok := CASE WHEN p_r6 THEN p_key
                 WHEN p_aes THEN PL_FPDF_UTIL.aes_chave_objeto(p_key, l_oid, 0)
                 ELSE compute_object_key(p_key, l_oid, 0, p_key_bits) END;

    -- pdf_read faz LEAST(p_len, 32767) e trunca CALADO. Um dicionário maior
    -- que isso — /W de fonte CID, /Annots longo, /Names grande — era escrito
    -- pela metade e o EncryptPDF/DecryptPDF devolvia um arquivo estruturalmente
    -- quebrado REPORTANDO SUCESSO. Recusar e melhor que entregar errado.
    IF l_dend - l_start > 32767 THEN
      RAISE_APPLICATION_ERROR(-20841,
        'Objeto ' || l_oid || ' tem dicionario de ' || (l_dend - l_start) ||
        ' bytes; o limite de leitura e 32767. Cifrar/decifrar este PDF ' ||
        'truncaria o objeto em silencio.');
    END IF;
    l_dic := pdf_read(l_src.doc, l_start, l_dend - l_start);

    IF l_slen > 0 AND p_aes THEN
      -- O AES muda o tamanho do payload (16 bytes de IV mais o preenchimento),
      -- ao contrário do RC4, que é cifra de fluxo: o /Length TEM de ser
      -- reescrito nos DOIS sentidos — para mais ao cifrar, para menos ao
      -- decifrar. Deixá-lo como está faz o leitor parar no meio do bloco.
      DBMS_LOB.CREATETEMPORARY(l_ent, TRUE);
      DBMS_LOB.CREATETEMPORARY(l_cif, TRUE);
      DBMS_LOB.COPY(l_ent, p_pdf, l_slen, 1, l_dend + 1);
      IF p_decifrar THEN
        PL_FPDF_UTIL.aes_cbc_decifrar(l_ok, l_ent, l_cif);
      ELSE
        PL_FPDF_UTIL.aes_cbc_cifrar(l_ok, l_ent, l_cif);
      END IF;
      l_novo := DBMS_LOB.GETLENGTH(l_cif);

      l_dic := REGEXP_REPLACE(l_dic, '/Length\s+\d+', '/Length ' || l_novo, 1, 1);
      pdf_app(o_pdf, sec_cifrar_strings(l_dic, l_ok, TRUE, p_decifrar));
      DBMS_LOB.COPY(o_pdf, l_cif, l_novo, DBMS_LOB.GETLENGTH(o_pdf) + 1, 1);
      DBMS_LOB.COPY(o_pdf, p_pdf, l_end - (l_dend + l_slen),
                    DBMS_LOB.GETLENGTH(o_pdf) + 1, l_dend + l_slen + 1);
      DBMS_LOB.FREETEMPORARY(l_ent);
      DBMS_LOB.FREETEMPORARY(l_cif);

    ELSIF l_slen > 0 THEN
      pdf_app(o_pdf, sec_cifrar_strings(l_dic, l_ok));
      -- RC4 não muda o tamanho, então o /Length segue valendo. O fluxo vai por
      -- PL_FPDF_UTIL.crypto_rc4_blob, que agenda a chave uma vez e carrega o estado da cifra
      -- entre os pedaços: fatiar com PL_FPDF_UTIL.crypto_rc4 reiniciaria a cifra em cada
      -- pedaço e produziria lixo.
      DBMS_LOB.CREATETEMPORARY(l_ent, TRUE);
      DBMS_LOB.CREATETEMPORARY(l_cif, TRUE);
      DBMS_LOB.COPY(l_ent, p_pdf, l_slen, 1, l_dend + 1);
      PL_FPDF_UTIL.crypto_rc4_blob(l_ent, l_ok, l_cif);
      DBMS_LOB.COPY(o_pdf, l_cif, l_slen, DBMS_LOB.GETLENGTH(o_pdf) + 1, 1);
      DBMS_LOB.FREETEMPORARY(l_ent);
      DBMS_LOB.FREETEMPORARY(l_cif);
      DBMS_LOB.COPY(o_pdf, p_pdf, l_end - (l_dend + l_slen),
                    DBMS_LOB.GETLENGTH(o_pdf) + 1, l_dend + l_slen + 1);

    ELSE
      pdf_app(o_pdf, sec_cifrar_strings(l_dic, l_ok, p_aes, p_decifrar));
    END IF;
    pdf_app(o_pdf, CHR(10));
  END LOOP;
END sec_cifrar_objetos;

/*******************************************************************************
* EncryptPDF: protege por senha um PDF que já existe, em RC4-40 ou RC4-128.
*
* Três mudanças no arquivo, nesta ordem:
*   1. acrescenta o dicionário /Encrypt
*   2. acrescenta o /ID ao trailer
*   3. cifra todas as strings e todos os streams
*******************************************************************************/
FUNCTION EncryptPDF(
  p_pdf IN BLOB,
  p_user_password IN VARCHAR2,
  p_owner_password IN VARCHAR2 DEFAULT NULL,
  p_permissions IN JSON_OBJECT_T DEFAULT NULL,
  p_encryption IN VARCHAR2 DEFAULT 'RC4-128'
) RETURN BLOB IS
  l_result BLOB;
  l_temp_clob CLOB;
  l_pdf_content VARCHAR2(32767);
  l_key_length PLS_INTEGER;
  l_permissions PLS_INTEGER;
  l_file_id RAW(16);
  l_o_value RAW(48);          -- 48 bytes no R6
  l_u_value RAW(48);
  l_enc_key RAW(32);          -- 32 bytes no AES-256
  l_oe_value RAW(32);
  l_ue_value RAW(32);
  l_perms_c RAW(16);
  l_aes     BOOLEAN;
  l_r6      BOOLEAN;
  l_v_value PLS_INTEGER;
  l_r_value PLS_INTEGER;
  l_offsets tpi;   -- id do objeto -> offset no PDF cifrado
  l_trailer_pos PLS_INTEGER;
  l_xref_pos PLS_INTEGER;
  l_root_ref VARCHAR2(50);
  l_info_ref VARCHAR2(50);
  l_size_val PLS_INTEGER;
  l_new_obj_num PLS_INTEGER;
  l_root_num PLS_INTEGER;
  l_info_num PLS_INTEGER;
  l_id_hex VARCHAR2(100);
  l_pdf_size PLS_INTEGER;
  l_owner_pwd VARCHAR2(100);
BEGIN
  -- confere o método de cifragem
  IF p_encryption NOT IN ('RC4-40', 'RC4-128', 'AES-128', 'AES-256') THEN
    RAISE_APPLICATION_ERROR(-20850, 'Invalid encryption method: ' || p_encryption ||
      '. Valid: RC4-40, RC4-128, AES-128, AES-256');
  END IF;

  -- confere a senha
  IF p_user_password IS NULL THEN
    RAISE_APPLICATION_ERROR(-20851, 'User password is required');
  END IF;

  -- Recusa cedo se o package de criptografia não cifra de verdade
  PL_FPDF_UTIL.crypto_autoteste;

  -- já esta cifrado?
  IF IsEncrypted(p_pdf) THEN
    RAISE_APPLICATION_ERROR(-20859, 'PDF is already encrypted. Decrypt first.');
  END IF;

  -- tamanho da chave conforme o método
  CASE p_encryption
    WHEN 'RC4-40' THEN l_key_length := 40; l_v_value := 1; l_r_value := 2;
    WHEN 'RC4-128' THEN l_key_length := 128; l_v_value := 2; l_r_value := 3;
    -- R6, e não R5: o R5 foi uma extensão da Adobe que a ISO NÃO adotou, e
    -- leitores conformes ao PDF 2.0 só reconhecem o R6.
    WHEN 'AES-128' THEN l_key_length := 128; l_v_value := 4; l_r_value := 4;
    WHEN 'AES-256' THEN l_key_length := 256; l_v_value := 5; l_r_value := 6;
  END CASE;

  l_aes := p_encryption IN ('AES-128', 'AES-256');
  l_r6  := p_encryption = 'AES-256';
  IF l_aes THEN
    PL_FPDF_UTIL.aes_autoteste;   -- vetores do FIPS-197; ver PL_FPDF_UTIL.aes_autoteste
  END IF;

  l_owner_pwd := NVL(p_owner_password, p_user_password);

  -- calcula as permissões
  l_permissions := -4;  -- Default: all permissions

  IF p_permissions IS NOT NULL THEN
    l_permissions := -3904;  -- base restritiva: os bits 1-2 tem de ser 0, e 7-8 são reservados
    IF NVL(p_permissions.get_boolean('print'), FALSE) THEN l_permissions := l_permissions + 4; END IF;
    IF NVL(p_permissions.get_boolean('modify'), FALSE) THEN l_permissions := l_permissions + 8; END IF;
    IF NVL(p_permissions.get_boolean('copy'), FALSE) THEN l_permissions := l_permissions + 16; END IF;
    IF NVL(p_permissions.get_boolean('annotate'), FALSE) THEN l_permissions := l_permissions + 32; END IF;
    IF NVL(p_permissions.get_boolean('fillForms'), FALSE) THEN l_permissions := l_permissions + 256; END IF;
    IF NVL(p_permissions.get_boolean('extract'), FALSE) THEN l_permissions := l_permissions + 512; END IF;
    IF NVL(p_permissions.get_boolean('assemble'), FALSE) THEN l_permissions := l_permissions + 1024; END IF;
    IF NVL(p_permissions.get_boolean('printHighQuality'), FALSE) THEN l_permissions := l_permissions + 2048; END IF;
  END IF;

  -- gera o /ID
  l_file_id := generate_file_id();

  IF l_r6 THEN
    -- AES-256 (R6): a chave do arquivo e ALEATÓRIA e não deriva da senha —
    -- ela fica embrulhada em /UE e /OE, cada uma com uma chave derivada da
    -- senha correspondente. E por isso que o R6 permite trocar a senha sem
    -- recifrar o documento.
    l_enc_key := UTL_RAW.CONCAT(PL_FPDF_UTIL.aes_iv, PL_FPDF_UTIL.aes_iv);
    PL_FPDF_UTIL.aes_valores_r6(p_senha_usr  => p_user_password,
                   p_senha_dono => l_owner_pwd,
                   p_chave      => l_enc_key,
                   p_perms      => l_permissions,
                   o_u          => l_u_value,
                   o_ue         => l_ue_value,
                   o_o          => l_o_value,
                   o_oe         => l_oe_value,
                   o_perms      => l_perms_c);
  ELSE
    -- Compute O value (owner password hash)
    l_o_value := compute_owner_value(l_owner_pwd, p_user_password, l_key_length);

    -- calcula a chave
    l_enc_key := compute_encryption_key(p_user_password, l_o_value, l_permissions, l_file_id, l_key_length);

    -- calcula o /U, que confere a senha de usuário
    l_u_value := compute_user_value(l_enc_key, l_file_id, l_key_length);
  END IF;

  -- ==========================================================================
  -- Cifragem: cada stream e cada string recebe a cifra com a chave do próprio
  -- objeto (algoritmo 1) — ou, no R6, com a chave do arquivo direto. Até a
  -- versão anterior o PDF saia apenas MARCADO como protegido, com o conteúdo
  -- legível em qualquer editor de texto.
  -- ==========================================================================
  DBMS_LOB.CREATETEMPORARY(l_result, TRUE);
  sec_cifrar_objetos(p_pdf, l_enc_key, l_key_length,
                     l_result, l_offsets, l_new_obj_num, l_root_num, l_info_num,
                     p_aes => l_aes, p_r6 => l_r6);

  -- o dicionário /Encrypt entra como objeto novo é NÃO e cifrado: seus /O e /U
  -- já são o resultado dos algoritmos 3 e 5
  l_new_obj_num := l_new_obj_num + 1;
  l_offsets(l_new_obj_num) := DBMS_LOB.GETLENGTH(l_result);
  pdf_app(l_result,
    l_new_obj_num || ' 0 obj' || CHR(10)
    || '<< /Filter /Standard'
    || ' /V ' || l_v_value
    || ' /R ' || l_r_value
    || ' /Length ' || l_key_length
    || ' /P ' || l_permissions
    -- No AES o filtro de fluxo e de string sai do /CF; sem /StmF e /StrF o
    -- leitor supõe /Identity e mostra o conteúdo cifrado como se fosse texto.
    || CASE WHEN l_aes THEN
         ' /CF << /StdCF << /CFM /' || CASE WHEN l_r6 THEN 'AESV3' ELSE 'AESV2' END
         || ' /AuthEvent /DocOpen /Length ' || (l_key_length / 8) || ' >> >>'
         || ' /StmF /StdCF /StrF /StdCF' END
    || ' /O <' || RAWTOHEX(l_o_value) || '>'
    || ' /U <' || RAWTOHEX(l_u_value) || '>'
    || CASE WHEN l_r6 THEN
         ' /OE <' || RAWTOHEX(l_oe_value) || '>'
         || ' /UE <' || RAWTOHEX(l_ue_value) || '>'
         || ' /Perms <' || RAWTOHEX(l_perms_c) || '>' END
    || ' >>' || CHR(10)
    || 'endobj' || CHR(10));

  -- /Root e /Info do documento original: os ids não são renumerados, então as
  -- referências continuam valendo. Fixar '/Root 1 0 R' quebrava o documento —
  -- no PDF gerado pelo PL_FPDF o Catalog costuma ser o ultimo objeto, não o 1,
  -- e o leitor abria com a senha mas não encontrava página alguma.
  --
  -- Os dois vem do trailer JA LIDO pelo pdf_src_load. A versão anterior os
  -- procurava com uma regex nos últimos 4000 bytes — funciona por acidente, e
  -- falha num arquivo com atualização incremental, onde o trailer que vale não
  -- e o que esta no fim. Num PDF 1.5+ ela dependia ainda de o dicionário da
  -- xref em stream calhar de estar dentro dessa janela.
  IF l_root_num IS NULL THEN
    RAISE_APPLICATION_ERROR(-20860,
      'PDF invalido: /Root nao encontrado no trailer');
  END IF;
  l_root_ref := l_root_num || ' 0 R';
  l_info_ref := CASE WHEN l_info_num IS NOT NULL
                     THEN l_info_num || ' 0 R' END;
  l_pdf_content := NULL;

  -- xref e trailer novos. O /ID entra em claro, como manda a especificação:
  -- ele participa do calculo da chave e precisa ser legível sem a senha.
  l_id_hex := RAWTOHEX(l_file_id);
  l_size_val := l_new_obj_num + 1;
  l_xref_pos := DBMS_LOB.GETLENGTH(l_result);
  pdf_app(l_result, 'xref' || CHR(10) || '0 ' || l_size_val || CHR(10)
                 || '0000000000 65535 f ' || CHR(10));
  l_pdf_content := NULL;
  FOR i IN 1 .. l_size_val - 1 LOOP
    IF l_offsets.EXISTS(i) THEN
      l_pdf_content := l_pdf_content
        || LPAD(l_offsets(i), 10, '0') || ' 00000 n ' || CHR(10);
    ELSE
      l_pdf_content := l_pdf_content || '0000000000 65535 f ' || CHR(10);
    END IF;
    IF LENGTHB(l_pdf_content) > co_pdf_dict_limit THEN
      pdf_app(l_result, l_pdf_content);
      l_pdf_content := NULL;
    END IF;
  END LOOP;
  pdf_app(l_result, l_pdf_content);

  pdf_app(l_result,
    'trailer' || CHR(10)
    || '<< /Size ' || l_size_val
    || ' /Root ' || l_root_ref
    || CASE WHEN l_info_ref IS NOT NULL THEN ' /Info ' || l_info_ref END
    || ' /Encrypt ' || l_new_obj_num || ' 0 R'
    || ' /ID [<' || l_id_hex || '><' || l_id_hex || '>] >>' || CHR(10)
    || 'startxref' || CHR(10) || l_xref_pos || CHR(10)
    || '%%EOF' || CHR(10));

  log_message(2, 'PDF encrypted with ' || p_encryption || ', key=' || l_key_length || 'bit, permissions=' || l_permissions);

  RETURN l_result;
EXCEPTION
  WHEN OTHERS THEN
    IF l_result IS NOT NULL THEN DBMS_LOB.FREETEMPORARY(l_result); END IF;
    IF SQLCODE BETWEEN -20999 AND -20000 THEN RAISE;
    ELSE
      -- O BACKTRACE vai junto. Sem ele, um ORA-06502 vindo daqui de dentro
      -- chega como 'Encryption failed: buffer too small' e não diz DE ONDE:
      -- a cifragem tem vários buffers de 32767, e sem a linha cada rodada
      -- contra o banco vira um palpite sobre qual deles estourou. Custou
      -- duas rodadas em agosto/2026.
      RAISE_APPLICATION_ERROR(-20852, 'Encryption failed: ' || SQLERRM ||
        ' [em: ' || REPLACE(DBMS_UTILITY.FORMAT_ERROR_BACKTRACE, CHR(10), ' ')
        || ']');
    END IF;
END EncryptPDF;

/*******************************************************************************
* verify_password: confere a senha, de usuário ou de proprietário.
* Devolve TRUE quando ela serve.
*******************************************************************************/
FUNCTION verify_password(
  p_password IN VARCHAR2,
  p_o_value IN RAW,
  p_u_value IN RAW,
  p_permissions IN PLS_INTEGER,
  p_file_id IN RAW,
  p_key_length IN PLS_INTEGER,
  p_is_owner OUT BOOLEAN,
  -- a chave do documento sai junto: quem verifica a senha e quem precisa
  -- decifrar são o mesmo chamador, e recalculá-la fora daqui obrigaria a
  -- repetir o caminho do proprietário (algoritmo 7) inteiro.
  p_enc_key OUT RAW
) RETURN BOOLEAN IS
  l_enc_key RAW(16);
  l_computed_u RAW(32);
  l_owner_key RAW(16);
  l_decrypted RAW(32);
BEGIN
  p_is_owner := FALSE;
  p_enc_key  := NULL;

  -- Sem /U não existe base de comparação: recusar em vez de seguir e deixar as
  -- comparações com NULL decidirem (NULL = NULL não e TRUE, mas também não e
  -- FALSE, e o resultado da função acabava indefinido).
  IF p_u_value IS NULL THEN
    RETURN FALSE;
  END IF;

  -- First try as user password
  l_enc_key := compute_encryption_key(p_password, p_o_value, p_permissions, p_file_id, p_key_length);
  l_computed_u := compute_user_value(l_enc_key, p_file_id, p_key_length);

  -- Compare U values (first 16 bytes for R3+, all 32 for R2)
  log_message(c_LOG_DEBUG, 'verify_password/user: U esperado=' ||
    SUBSTR(RAWTOHEX(NVL(p_u_value, HEXTORAW('00'))), 1, 32) ||
    ' calculado=' || SUBSTR(RAWTOHEX(NVL(l_computed_u, HEXTORAW('00'))), 1, 32));
  IF p_key_length <= 40 THEN
    IF l_computed_u = p_u_value THEN
      p_enc_key := l_enc_key;
      log_message(c_LOG_DEBUG, 'verify_password: aceita como usuario (R2)');
      RETURN TRUE;
    END IF;
  ELSE
    IF UTL_RAW.SUBSTR(l_computed_u, 1, 16) = UTL_RAW.SUBSTR(p_u_value, 1, 16) THEN
      p_enc_key := l_enc_key;
      log_message(c_LOG_DEBUG, 'verify_password: aceita como usuario (R3+)');
      RETURN TRUE;
    END IF;
  END IF;

  -- Try as owner password (algoritmo 7): desfaz o algoritmo 3 na ordem inversa.
  -- Cifragem: RC4 com K, depois K XOR 1 .. K XOR 19.
  -- Decifragem: K XOR 19 .. K XOR 1, e por ultimo K.
  l_owner_key := compute_owner_key(p_password, '', p_key_length);
  IF p_key_length <= 40 THEN
    l_decrypted := rc4_crypt(p_o_value, l_owner_key);
  ELSE
    l_decrypted := p_o_value;
    FOR i IN REVERSE 1 .. 19 LOOP
      l_decrypted := rc4_crypt(l_decrypted, rc4_key_xor(l_owner_key, i));
    END LOOP;
    l_decrypted := rc4_crypt(l_decrypted, l_owner_key);
  END IF;

  -- se a senha de proprietário conferiu, l_decrypted e a senha de usuário
  -- confere recalculando o /U
  -- l_decrypted JA e a senha de usuário preenchida em 32 bytes: usá-la como
  -- RAW evita o round-trip por VARCHAR2, que corrompia o preenchimento.
  l_enc_key := compute_encryption_key_raw(
    l_decrypted, p_o_value, p_permissions, p_file_id, p_key_length
  );
  l_computed_u := compute_user_value(l_enc_key, p_file_id, p_key_length);

  log_message(c_LOG_DEBUG, 'verify_password/owner: U esperado=' ||
    SUBSTR(RAWTOHEX(NVL(p_u_value, HEXTORAW('00'))), 1, 32) ||
    ' calculado=' || SUBSTR(RAWTOHEX(NVL(l_computed_u, HEXTORAW('00'))), 1, 32));
  IF p_key_length <= 40 THEN
    IF l_computed_u = p_u_value THEN
      p_is_owner := TRUE;
      p_enc_key  := l_enc_key;
      log_message(c_LOG_DEBUG, 'verify_password: aceita como proprietario (R2)');
      RETURN TRUE;
    END IF;
  ELSE
    IF UTL_RAW.SUBSTR(l_computed_u, 1, 16) = UTL_RAW.SUBSTR(p_u_value, 1, 16) THEN
      p_is_owner := TRUE;
      p_enc_key  := l_enc_key;
      log_message(c_LOG_DEBUG, 'verify_password: aceita como proprietario (R3+)');
      RETURN TRUE;
    END IF;
  END IF;

  log_message(c_LOG_DEBUG, 'verify_password: senha recusada');
  RETURN FALSE;
END verify_password;

--------------------------------------------------------------------------------
-- sec_string: os bytes da primeira string (hexadecimal ou literal) do valor
--             cru p, já sem os escapes; NULL se não há string
--------------------------------------------------------------------------------
FUNCTION sec_string(p IN RAW) RETURN RAW IS
  s     VARCHAR2(32767) := carimbo_sombra(p);
  n     PLS_INTEGER := NVL(LENGTH(s), 0);
  i     PLS_INTEGER;
  j     PLS_INTEGER;
  l_hex VARCHAR2(32767);
  l_c   VARCHAR2(1);
  l_niv PLS_INTEGER := 1;
  l_oct VARCHAR2(3);
  l_num PLS_INTEGER;
BEGIN
  i := LEAST(NVL(NULLIF(INSTR(s, '<'), 0), n + 1), NVL(NULLIF(INSTR(s, '('), 0), n + 1));
  IF i > n THEN
    RETURN NULL;
  END IF;
  IF SUBSTR(s, i, 1) = '<' THEN
    j := INSTR(s, '>', i);
    IF j = 0 THEN
      RETURN NULL;
    END IF;
    l_hex := REGEXP_REPLACE(SUBSTR(s, i + 1, j - i - 1), '[^0-9A-Fa-f]', '');
    IF MOD(LENGTH(l_hex), 2) = 1 THEN
      l_hex := l_hex || '0';
    END IF;
    RETURN HEXTORAW(l_hex);
  END IF;

  -- literal: byte a byte do RAW; a sombra só serve para reconhecer o ASCII
  i := i + 1;
  WHILE i <= n LOOP
    l_c := SUBSTR(s, i, 1);
    IF l_c = '\' AND i < n THEN
      i := i + 1;
      l_c := SUBSTR(s, i, 1);
      IF l_c BETWEEN '0' AND '7' THEN
        l_oct := l_c;
        WHILE LENGTH(l_oct) < 3 AND i < n AND SUBSTR(s, i + 1, 1) BETWEEN '0' AND '7' LOOP
          i := i + 1;
          l_oct := l_oct || SUBSTR(s, i, 1);
        END LOOP;
        l_num := 0;
        FOR k IN 1 .. LENGTH(l_oct) LOOP
          l_num := l_num * 8 + TO_NUMBER(SUBSTR(l_oct, k, 1));
        END LOOP;
        l_hex := l_hex || TO_CHAR(MOD(l_num, 256), 'FM0X');
      ELSIF l_c = CHR(13) THEN
        IF SUBSTR(s, i + 1, 1) = CHR(10) THEN
          i := i + 1;                      -- barra + CRLF: continuação de linha
        END IF;
      ELSIF l_c = CHR(10) THEN
        NULL;                              -- barra + LF: continuação de linha
      ELSE
        l_hex := l_hex || CASE l_c WHEN 'n' THEN '0A' WHEN 'r' THEN '0D'
                                   WHEN 't' THEN '09' WHEN 'b' THEN '08'
                                   WHEN 'f' THEN '0C'
                                   ELSE RAWTOHEX(UTL_RAW.SUBSTR(p, i, 1)) END;
      END IF;
    ELSE
      IF l_c = '(' THEN
        l_niv := l_niv + 1;
      ELSIF l_c = ')' THEN
        l_niv := l_niv - 1;
        EXIT WHEN l_niv = 0;
      END IF;
      l_hex := l_hex || RAWTOHEX(UTL_RAW.SUBSTR(p, i, 1));
    END IF;
    i := i + 1;
  END LOOP;
  RETURN HEXTORAW(l_hex);
END sec_string;

--------------------------------------------------------------------------------
-- sec_ler_encrypt: o dicionário /Encrypt do trailer que vale (o da seção xref
-- mais recente), direto ou em objeto próprio
--
-- O /Encrypt pode vir como referência ('/Encrypt 5 0 R', como o PL_FPDF
-- grava) ou como dicionário direto no trailer, como o MuPDF grava; a versão
-- anterior só aceitava a referência e recusava o resto com -20861 (issue
-- #18). A leitura é sobre RAW (carimbo_entradas): /O e /U podem ser strings
-- binárias. Devolve FALSE se não há /Encrypt no trailer.
--------------------------------------------------------------------------------
FUNCTION sec_ler_encrypt(p_pdf IN BLOB, o_enc OUT t_sec_enc) RETURN BOOLEAN IS
  l_src  pdf_source_rec;
  l_raw  RAW(32767);
  l_somb VARCHAR2(32767);
  l_pos  PLS_INTEGER;
  l_tr   t_cb_ents;
  l_ent  t_cb_ents;
  l_cf   t_cb_ents;
  l_val  RAW(32767);
  l_nome VARCHAR2(200);

  -- valor numérico de uma entrada; NULL se ausente ou não numérico
  FUNCTION numero(p IN RAW) RETURN NUMBER IS
  BEGIN
    RETURN TO_NUMBER(TRIM(UTL_RAW.CAST_TO_VARCHAR2(p)));
  EXCEPTION
    WHEN OTHERS THEN
      RETURN NULL;
  END numero;

  -- o dicionário que começa no primeiro '<<' a partir do offset (base 0)
  FUNCTION dicionario_em(p_off IN PLS_INTEGER, p_depois IN VARCHAR2) RETURN t_cb_ents IS
    l_r RAW(32767) := DBMS_LOB.SUBSTR(p_pdf, 32767, p_off + 1);
    l_s VARCHAR2(32767) := carimbo_sombra(l_r);
    l_i PLS_INTEGER := 1;
  BEGIN
    IF p_depois IS NOT NULL THEN
      l_i := INSTR(l_s, p_depois);
    END IF;
    l_i := INSTR(l_s, '<<', GREATEST(l_i, 1));
    IF NVL(l_i, 0) = 0 THEN
      RAISE_APPLICATION_ERROR(-20861, 'Dicionario /Encrypt nao encontrado no PDF');
    END IF;
    RETURN carimbo_entradas(UTL_RAW.SUBSTR(l_r, l_i));
  END dicionario_em;
BEGIN
  BEGIN
    l_src := pdf_src_load(p_pdf, p_materializar => FALSE, p_paginas => FALSE);
  EXCEPTION
    WHEN OTHERS THEN
      log_message(1, 'sec_ler_encrypt: ' || SQLERRM);
      RETURN FALSE;
  END;

  -- o trailer que vale: o da seção que o startxref aponta, tabela clássica
  -- ('trailer << ... >>') ou xref em stream (o dicionário do próprio objeto)
  l_raw  := DBMS_LOB.SUBSTR(p_pdf, 4, l_src.startxref + 1);
  l_tr   := dicionario_em(l_src.startxref,
                          CASE WHEN UTL_RAW.CAST_TO_VARCHAR2(l_raw) = 'xref'
                               THEN 'trailer' END);

  l_val := carimbo_valor(l_tr, 'Encrypt');
  IF l_val IS NULL THEN
    RETURN FALSE;
  END IF;
  o_enc.id := sec_string(carimbo_valor(l_tr, 'ID'));

  o_enc.obj := carimbo_ref_exata(l_val);
  IF o_enc.obj IS NOT NULL THEN
    IF NOT l_src.xref.EXISTS(o_enc.obj) OR l_src.xref(o_enc.obj).offset IS NULL THEN
      RAISE_APPLICATION_ERROR(-20861,
        'Dicionario /Encrypt (objeto ' || o_enc.obj || ') nao encontrado no PDF');
    END IF;
    l_ent := dicionario_em(l_src.xref(o_enc.obj).offset, NULL);
  ELSE
    l_somb := carimbo_sombra(l_val);
    l_pos  := INSTR(l_somb, '<<');
    IF NVL(l_pos, 0) = 0 THEN
      RAISE_APPLICATION_ERROR(-20861, 'Dicionario /Encrypt nao encontrado no PDF');
    END IF;
    l_ent := carimbo_entradas(UTL_RAW.SUBSTR(l_val, l_pos));
  END IF;

  -- tudo no nível de topo: o filtro em /CF tem /Length próprio, em bytes
  o_enc.v   := numero(carimbo_valor(l_ent, 'V'));
  o_enc.r   := numero(carimbo_valor(l_ent, 'R'));
  o_enc.len := numero(carimbo_valor(l_ent, 'Length'));
  o_enc.p   := numero(carimbo_valor(l_ent, 'P'));
  o_enc.o   := sec_string(carimbo_valor(l_ent, 'O'));
  o_enc.u   := sec_string(carimbo_valor(l_ent, 'U'));
  o_enc.oe  := sec_string(carimbo_valor(l_ent, 'OE'));
  o_enc.ue  := sec_string(carimbo_valor(l_ent, 'UE'));

  -- a cifra: o /CFM do filtro que o /StmF nomeia, dentro do /CF
  l_val := carimbo_valor(l_ent, 'CF');
  IF l_val IS NOT NULL THEN
    l_cf := carimbo_entradas(l_val);
    l_nome := LTRIM(TRIM(UTL_RAW.CAST_TO_VARCHAR2(
                carimbo_valor(l_ent, 'StmF'))), '/');
    l_val := carimbo_valor(l_cf, NVL(l_nome, 'StdCF'));
    IF l_val IS NOT NULL THEN
      o_enc.cfm := LTRIM(TRIM(UTL_RAW.CAST_TO_VARCHAR2(
                     carimbo_valor(carimbo_entradas(l_val), 'CFM'))), '/');
    END IF;
  END IF;
  RETURN TRUE;
END sec_ler_encrypt;

/*******************************************************************************
* DecryptPDF: tira a proteção de um PDF.
*
* Confere a senha e só então remove o dicionário /Encrypt e o /ID do trailer.
*******************************************************************************/
FUNCTION DecryptPDF(
  p_pdf IN BLOB,
  p_password IN VARCHAR2
) RETURN BLOB IS
  l_result BLOB;
  l_enc t_sec_enc;
  l_key_length PLS_INTEGER;
  l_permissions PLS_INTEGER;
  l_o_value RAW(48);       -- 48 bytes no R6
  l_u_value RAW(48);
  l_oe_value RAW(32);
  l_ue_value RAW(32);
  l_file_id RAW(64);
  l_is_owner BOOLEAN;
  l_root_ref VARCHAR2(50);
  l_info_ref VARCHAR2(50);
  l_root_num PLS_INTEGER;
  l_info_num PLS_INTEGER;
  l_size_val PLS_INTEGER;
  l_enc_key RAW(32);       -- 32 bytes no AES-256
  l_cfm VARCHAR2(30);
  l_aes BOOLEAN;
  l_r6  BOOLEAN;
  l_enc_obj PLS_INTEGER;
  l_offsets tpi;
  l_max_obj PLS_INTEGER;
  l_xref_pos PLS_INTEGER;
  l_linhas VARCHAR2(32767);
BEGIN
  IF NOT IsEncrypted(p_pdf) THEN
    RAISE_APPLICATION_ERROR(-20853, 'PDF is not encrypted');
  END IF;

  IF p_password IS NULL THEN
    RAISE_APPLICATION_ERROR(-20854, 'Password is required');
  END IF;

  -- Sem RC4 de verdade a verificação de senha não significa nada
  PL_FPDF_UTIL.crypto_autoteste;

  -- O /Encrypt do trailer que vale, em objeto próprio ou direto no trailer
  -- (issue #18), lido no nível de topo: o /Length de um content stream, ou o
  -- /Length do filtro em /CF (em bytes), não é o tamanho da chave (issue #16).
  -- /O e /U chegam como bytes, hexadecimais ou literais, binárias inclusive.
  IF NOT sec_ler_encrypt(p_pdf, l_enc) THEN
    RAISE_APPLICATION_ERROR(-20861,
      'Dicionario /Encrypt nao encontrado no PDF');
  END IF;

  BEGIN
    l_key_length := NVL(l_enc.len, 40);
    l_permissions := l_enc.p;
    l_o_value  := l_enc.o;
    l_u_value  := l_enc.u;
    l_oe_value := l_enc.oe;
    l_ue_value := l_enc.ue;
    l_file_id  := l_enc.id;
  EXCEPTION
    WHEN OTHERS THEN
      RAISE_APPLICATION_ERROR(-20861, 'Failed to parse encryption parameters: ' || SQLERRM);
  END;

  -- Qual cifra o documento usa: o /CFM do filtro que o /StmF nomeia, dentro
  -- do /CF. Sem /CFM o filtro e o RC4 clássico.
  l_cfm := l_enc.cfm;
  l_aes := l_cfm IN ('AESV2', 'AESV3');
  l_r6  := l_cfm = 'AESV3';
  IF l_aes THEN
    PL_FPDF_UTIL.aes_autoteste;
  END IF;

  -- confere a senha
  -- NVL de propósito: uma função BOOLEAN em PL/SQL pode devolver NULL, e
  -- 'IF NOT NULL THEN' não dispara — uma senha errada seguia adiante sem erro.
  -- Na dúvida, recusa.
  IF l_r6 THEN
    -- No R6 a verificação e outra: nada de MD5, nem de /P e /ID no calculo. A
    -- chave do arquivo não deriva da senha — vem desembrulhada de /UE ou /OE,
    -- e por isso precisa desses dois valores.
    IF l_ue_value IS NULL THEN
      RAISE_APPLICATION_ERROR(-20861,
        'PDF com AESV3 sem /UE: dicionario /Encrypt incompleto.');
    END IF;
    IF NVL(PL_FPDF_UTIL.aes_verificar_r6(p_password, l_u_value, l_ue_value,
                            l_o_value, l_oe_value, l_enc_key, l_is_owner),
           FALSE) = FALSE THEN
      RAISE_APPLICATION_ERROR(-20854, 'Invalid password');
    END IF;
  ELSE
    -- AES-128 (R4) usa os MESMOS algoritmos 2, 3 e 5 do RC4 para /O, /U e para
    -- a chave do documento; só a cifra muda. Por isso verify_password serve aos
    -- dois — e era exatamente por isso que a recusa anterior tinha de ficar
    -- ANTES desta chamada: sem ela, a senha certa seria aceita e os streams
    -- sairiam decifrados com RC4, ou seja, lixo, sem erro nenhum.
    IF NVL(verify_password(p_password, l_o_value, l_u_value, l_permissions,
                           l_file_id, l_key_length, l_is_owner, l_enc_key),
           FALSE) = FALSE THEN
      RAISE_APPLICATION_ERROR(-20854, 'Invalid password');
    END IF;
  END IF;

  -- /Root e /Info sairão do trailer lido pelo pdf_src_load, dentro do
  -- sec_cifrar_objetos — não de uma regex no fim do arquivo.

  -- objeto que carrega o dicionário /Encrypt, descartado na saída; NULL quando
  -- o dicionário está direto no trailer, que é reescrito de todo modo
  l_enc_obj := l_enc.obj;

  -- ==========================================================================
  -- Decifragem de verdade. Antes daqui a função apenas apagava '/Encrypt N 0 R'
  -- do trailer: o leitor parava de pedir senha e encontrava o conteúdo cifrado,
  -- ou seja, o documento não voltava ao original. RC4 e simétrico, então o
  -- mesmo percurso da cifragem desfaz o trabalho — sem o objeto /Encrypt, que
  -- e descartado (p_pular) porque /O e /U não fazem mais sentido.
  -- ==========================================================================
  DBMS_LOB.CREATETEMPORARY(l_result, TRUE);
  sec_cifrar_objetos(p_pdf      => p_pdf,
                     p_key      => l_enc_key,
                     p_key_bits => l_key_length,
                     o_pdf      => l_result,
                     o_offsets  => l_offsets,
                     o_max      => l_max_obj,
                     o_root     => l_root_num,
                     o_info     => l_info_num,
                     p_pular    => l_enc_obj,
                     p_aes      => l_aes,
                     p_r6       => l_r6,
                     p_decifrar => TRUE);

  -- xref e trailer novos, sem /Encrypt e sem /ID (que só servia ao calculo da
  -- chave). Os ids não são renumerados: /Root e /Info continuam valendo.
  IF l_root_num IS NULL THEN
    RAISE_APPLICATION_ERROR(-20861,
      'PDF invalido: /Root nao encontrado no trailer');
  END IF;
  l_root_ref := l_root_num || ' 0 R';
  l_info_ref := CASE WHEN l_info_num IS NOT NULL
                     THEN l_info_num || ' 0 R' END;
  l_size_val := l_max_obj + 1;
  l_xref_pos := DBMS_LOB.GETLENGTH(l_result);
  pdf_app(l_result, 'xref' || CHR(10) || '0 ' || l_size_val || CHR(10)
                 || '0000000000 65535 f ' || CHR(10));
  l_linhas := NULL;
  FOR i IN 1 .. l_size_val - 1 LOOP
    IF l_offsets.EXISTS(i) THEN
      l_linhas := l_linhas || LPAD(l_offsets(i), 10, '0') || ' 00000 n ' || CHR(10);
    ELSE
      l_linhas := l_linhas || '0000000000 65535 f ' || CHR(10);
    END IF;
    IF LENGTHB(l_linhas) > co_pdf_dict_limit THEN
      pdf_app(l_result, l_linhas);
      l_linhas := NULL;
    END IF;
  END LOOP;
  pdf_app(l_result, l_linhas);

  pdf_app(l_result,
    'trailer' || CHR(10)
    || '<< /Size ' || l_size_val
    || ' /Root ' || l_root_ref
    || CASE WHEN l_info_ref IS NOT NULL THEN ' /Info ' || l_info_ref END
    || ' >>' || CHR(10)
    || 'startxref' || CHR(10) || l_xref_pos || CHR(10)
    || '%%EOF' || CHR(10));

  log_message(2, 'PDF decrypted successfully. Owner password: ' ||
    CASE WHEN l_is_owner THEN 'YES' ELSE 'NO' END);

  RETURN l_result;
EXCEPTION
  WHEN OTHERS THEN
    IF l_result IS NOT NULL THEN
      BEGIN DBMS_LOB.FREETEMPORARY(l_result); EXCEPTION WHEN OTHERS THEN NULL; END;
    END IF;
    IF SQLCODE BETWEEN -20999 AND -20000 THEN RAISE;
    ELSE RAISE_APPLICATION_ERROR(-20855, 'Decryption failed: ' || SQLERRM);
    END IF;
END DecryptPDF;

FUNCTION IsEncrypted(p_pdf IN BLOB) RETURN BOOLEAN IS
  l_len PLS_INTEGER;
BEGIN
  IF p_pdf IS NULL THEN
    RETURN FALSE;
  END IF;
  l_len := NVL(DBMS_LOB.GETLENGTH(p_pdf), 0);
  IF l_len = 0 THEN
    RETURN FALSE;
  END IF;

  -- /Encrypt fica no TRAILER, no fim do arquivo. A versão anterior lia os
  -- PRIMEIROS 32767 bytes: funcionava por acidente em documentos pequenos, que
  -- cabem inteiros nessa janela, e mentia em qualquer PDF cifrado maior que
  -- isso. As consequências iam além de recusar a decifragem — EncryptPDF usa
  -- esta função para barrar dupla cifragem, e passava a cifrar de novo um
  -- documento grande que já estava cifrado.
  --
  -- DBMS_LOB.INSTR percorre o BLOB inteiro, sem a janela de 32767 e sem passar
  -- por VARCHAR2.
  RETURN DBMS_LOB.INSTR(p_pdf, UTL_RAW.CAST_TO_RAW('/Encrypt'),
                        GREATEST(1, l_len - 4000), 1) > 0
      OR DBMS_LOB.INSTR(p_pdf, UTL_RAW.CAST_TO_RAW('/Encrypt'), 1, 1) > 0;
END IsEncrypted;

/*******************************************************************************
* parse_permissions: separa o inteiro de permissões nos bits que o compõem
*******************************************************************************/
FUNCTION parse_permissions(p_perm_value PLS_INTEGER) RETURN JSON_OBJECT_T IS
  l_perms JSON_OBJECT_T := JSON_OBJECT_T();
  -- NUMBER, e não PLS_INTEGER: /P e um inteiro de 32 bits com sinal e quase
  -- sempre negativo, e convertê-lo para sem sinal passa de 2^31-1 (com todas
  -- as permissões, -4 vira 4294967292). Em PLS_INTEGER isso estourava, o
  -- handler de GetSecurityInfo engolia o erro e TODAS as permissões saiam
  -- falsas — o que fazia os testes que esperavam FALSE passarem por engano.
  l_perm NUMBER;
BEGIN
  -- valor negativo vem em complemento de dois
  IF p_perm_value < 0 THEN
    l_perm := p_perm_value + 4294967296;  -- Convert to unsigned
  ELSE
    l_perm := p_perm_value;
  END IF;

  -- bit 3: imprimir (em baixa qualidade, do R3 em diante)
  l_perms.put('print', BITAND(l_perm, 4) = 4);

  -- bit 4: alterar o conteúdo
  l_perms.put('modify', BITAND(l_perm, 8) = 8);

  -- bit 5: copiar ou extrair texto e desenho
  l_perms.put('copy', BITAND(l_perm, 16) = 16);

  -- bit 6: anotar e preencher formulário
  l_perms.put('annotate', BITAND(l_perm, 32) = 32);

  -- bit 9: preencher campo de formulário (R3+)
  l_perms.put('fillForms', BITAND(l_perm, 256) = 256);

  -- bit 10: extrair para acessibilidade (R3+)
  l_perms.put('extract', BITAND(l_perm, 512) = 512);

  -- bit 11: montar o documento (R3+)
  l_perms.put('assemble', BITAND(l_perm, 1024) = 1024);

  -- bit 12: imprimir em alta qualidade (R3+)
  l_perms.put('printHighQuality', BITAND(l_perm, 2048) = 2048);

  RETURN l_perms;
END parse_permissions;

/*******************************************************************************
* GetSecurityInfo: os dados de proteção do PDF carregado
* Devolve o método, o tamanho da chave e as permissões.
*******************************************************************************/
FUNCTION GetSecurityInfo(p_pdf IN BLOB) RETURN JSON_OBJECT_T IS
  l_result JSON_OBJECT_T := JSON_OBJECT_T();
  l_perms JSON_OBJECT_T;
  l_content VARCHAR2(32767);
  l_v_value PLS_INTEGER;
  l_r_value PLS_INTEGER;
  l_key_length PLS_INTEGER;
  l_perm_value PLS_INTEGER;
  l_method VARCHAR2(20);
  l_tem_dic BOOLEAN;
  l_enc t_sec_enc;

  -- Número de uma chave do /Encrypt: do dicionário lido no nível de topo
  -- (issues #16 e #18). Sem ele (PDF que o leitor não entende), procura a
  -- primeira ocorrência no começo do arquivo, como antes.
  FUNCTION numero(p_chave IN VARCHAR2) RETURN NUMBER IS
  BEGIN
    IF l_tem_dic THEN
      RETURN CASE p_chave WHEN '/V' THEN l_enc.v WHEN '/R' THEN l_enc.r
                          WHEN '/Length' THEN l_enc.len WHEN '/P' THEN l_enc.p END;
    END IF;
    RETURN TO_NUMBER(REGEXP_SUBSTR(l_content, p_chave || '\s+(-?\d+)',
                                   1, 1, NULL, 1));
  END numero;
BEGIN
  IF p_pdf IS NULL OR NOT IsEncrypted(p_pdf) THEN
    l_result.put('encrypted', FALSE);
    RETURN l_result;
  END IF;

  -- só o dicionário /Encrypt, em objeto próprio ou direto no trailer: buscar
  -- no PDF inteiro fazia o /Length de um content stream virar o tamanho da chave
  l_tem_dic := sec_ler_encrypt(p_pdf, l_enc);
  IF NOT l_tem_dic THEN
    l_content := UTL_RAW.CAST_TO_VARCHAR2(
      DBMS_LOB.SUBSTR(p_pdf, LEAST(DBMS_LOB.GETLENGTH(p_pdf), 32767), 1));
  END IF;

  l_result.put('encrypted', TRUE);

  -- lê o /V, a versão da cifragem
  BEGIN
    l_v_value := numero('/V');
    l_result.put('version', l_v_value);

    CASE l_v_value
      WHEN 1 THEN l_method := 'RC4-40';
      WHEN 2 THEN l_method := 'RC4-128';
      WHEN 4 THEN l_method := 'AES-128';
      WHEN 5 THEN l_method := 'AES-256';
      ELSE l_method := 'Unknown';
    END CASE;
    l_result.put('method', l_method);
  EXCEPTION WHEN OTHERS THEN
    l_result.put('method', 'Unknown');
    l_result.put('version', 0);
  END;

  -- lê o /R, o revisionamento
  BEGIN
    l_r_value := numero('/R');
    l_result.put('revision', l_r_value);
  EXCEPTION WHEN OTHERS THEN
    l_result.put('revision', 0);
  END;

  -- lê o tamanho da chave
  BEGIN
    -- O sub-dicionário do filtro, em /CF, tem um /Length PRÓPRIO, em BYTES (16
    -- ou 32). No nível de topo ele não conta; sem o dicionário em mãos, corta
    -- o texto antes do /CF, como antes.
    l_key_length := CASE WHEN l_tem_dic THEN numero('/Length')
      ELSE TO_NUMBER(REGEXP_SUBSTR(
        CASE WHEN INSTR(l_content, '/CF') > 0
             THEN SUBSTR(l_content, 1, INSTR(l_content, '/CF') - 1)
             ELSE l_content END,
        '/Length\s+(\d+)', 1, 1, NULL, 1)) END;
    IF l_key_length IS NULL THEN
      l_key_length := CASE l_v_value WHEN 1 THEN 40 ELSE 128 END;
    END IF;
    l_result.put('keyLength', l_key_length);
  EXCEPTION WHEN OTHERS THEN
    l_result.put('keyLength', 40);
  END;

  -- lê e interpreta as permissões
  BEGIN
    l_perm_value := numero('/P');
    l_result.put('permissionValue', l_perm_value);
    l_perms := parse_permissions(l_perm_value);
    l_result.put('permissions', l_perms);
  EXCEPTION WHEN OTHERS THEN
    -- permissões padrão: tudo restrito
    l_perms := JSON_OBJECT_T();
    l_perms.put('print', FALSE);
    l_perms.put('modify', FALSE);
    l_perms.put('copy', FALSE);
    l_perms.put('annotate', FALSE);
    l_perms.put('fillForms', FALSE);
    l_perms.put('extract', FALSE);
    l_perms.put('assemble', FALSE);
    l_perms.put('printHighQuality', FALSE);
    l_result.put('permissions', l_perms);
  END;

  -- /O e /U presentes indicam senha; no nível de topo do /Encrypt quando ele
  -- está em mãos
  IF l_tem_dic THEN
    l_result.put('hasUserPassword', l_enc.u IS NOT NULL);
    l_result.put('hasOwnerPassword', l_enc.o IS NOT NULL);
  ELSE
    l_result.put('hasUserPassword', INSTR(l_content, '/U ') > 0 OR INSTR(l_content, '/U<') > 0);
    l_result.put('hasOwnerPassword', INSTR(l_content, '/O ') > 0 OR INSTR(l_content, '/O<') > 0);
  END IF;

  RETURN l_result;
END GetSecurityInfo;

/*******************************************************************************
* SetEncryption: liga a cifragem do documento que esta sendo gerado
* Ajusta também a versão de PDF conforme o método de cifragem:
*   - RC4-40 e RC4-128: PDF 1.4
*   - AES-128: PDF 1.5
*   - AES-256: PDF 1.7
*******************************************************************************/
PROCEDURE SetEncryption(
  p_encryption IN VARCHAR2,
  p_user_password IN VARCHAR2,
  p_owner_password IN VARCHAR2 DEFAULT NULL
) IS
BEGIN
  IF p_encryption NOT IN ('RC4-40', 'RC4-128', 'AES-128', 'AES-256') THEN
    RAISE_APPLICATION_ERROR(-20850, 'Invalid encryption method: ' || p_encryption);
  END IF;
  IF p_user_password IS NULL THEN
    RAISE_APPLICATION_ERROR(-20851, 'User password is required');
  END IF;

  g_encrypt_method := p_encryption;
  g_user_password := p_user_password;
  g_owner_password := NVL(p_owner_password, p_user_password);

  -- acerta a versão de PDF conforme o método
  CASE p_encryption
    WHEN 'RC4-40' THEN PDFVersion := '1.4';   -- Minimum for security
    WHEN 'RC4-128' THEN PDFVersion := '1.4';  -- PDF 1.4 standard
    WHEN 'AES-128' THEN PDFVersion := '1.5';  -- Requires PDF 1.5+
    WHEN 'AES-256' THEN PDFVersion := '1.7';  -- Requires PDF 1.7+
  END CASE;

  log_message(3, 'Encryption set: ' || p_encryption || ', PDF version: ' || PDFVersion);
END SetEncryption;

PROCEDURE SetPDFVersion(p_version IN VARCHAR2) IS
BEGIN
  IF p_version NOT IN ('1.4', '1.5', '1.6', '1.7', '2.0') THEN
    RAISE_APPLICATION_ERROR(-20857, 'Invalid PDF version: ' || p_version ||
      '. Valid versions: 1.4, 1.5, 1.6, 1.7, 2.0');
  END IF;

  -- confere se a cifragem cabe nessa versão
  IF g_encrypt_method IS NOT NULL THEN
    CASE g_encrypt_method
      WHEN 'AES-128' THEN
        IF p_version < '1.5' THEN
          RAISE_APPLICATION_ERROR(-20858,
            'AES-128 encryption requires PDF 1.5 or higher');
        END IF;
      WHEN 'AES-256' THEN
        IF p_version < '1.7' THEN
          RAISE_APPLICATION_ERROR(-20858,
            'AES-256 encryption requires PDF 1.7 or higher');
        END IF;
      ELSE NULL;
    END CASE;
  END IF;

  PDFVersion := p_version;
  log_message(3, 'PDF version set to: ' || p_version);
END SetPDFVersion;

FUNCTION GetPDFVersion RETURN VARCHAR2 IS
BEGIN
  RETURN NVL(PDFVersion, '1.4');
END GetPDFVersion;

PROCEDURE SetPermissions(
  p_print IN BOOLEAN DEFAULT TRUE,
  p_modify IN BOOLEAN DEFAULT FALSE,
  p_copy IN BOOLEAN DEFAULT FALSE,
  p_annotate IN BOOLEAN DEFAULT TRUE,
  p_fill_forms IN BOOLEAN DEFAULT TRUE,
  p_extract IN BOOLEAN DEFAULT FALSE,
  p_assemble IN BOOLEAN DEFAULT FALSE,
  p_print_high IN BOOLEAN DEFAULT TRUE
) IS
BEGIN
  IF g_encrypt_method IS NULL THEN
    RAISE_APPLICATION_ERROR(-20856, 'SetEncryption must be called before SetPermissions');
  END IF;

  g_sec_permissions := -3904;
  IF p_print THEN g_sec_permissions := g_sec_permissions + 4; END IF;
  IF p_modify THEN g_sec_permissions := g_sec_permissions + 8; END IF;
  IF p_copy THEN g_sec_permissions := g_sec_permissions + 16; END IF;
  IF p_annotate THEN g_sec_permissions := g_sec_permissions + 32; END IF;
  IF p_fill_forms THEN g_sec_permissions := g_sec_permissions + 256; END IF;
  IF p_extract THEN g_sec_permissions := g_sec_permissions + 512; END IF;
  IF p_assemble THEN g_sec_permissions := g_sec_permissions + 1024; END IF;
  IF p_print_high THEN g_sec_permissions := g_sec_permissions + 2048; END IF;
  log_message(3, 'Permissions set: ' || g_sec_permissions);
END SetPermissions;

-- =============================================================================
-- Carimbo de integridade (HU-06, formato 1)
--
-- Porta da referência em Python do carimbo, validada contra qpdf, MuPDF e
-- zxing-cpp. Os nomes seguem os de lá (entradas, `revisao`, desenho...), para a
-- conferência lado a lado. O que este código escreve no PDF é o formato 1
-- CONGELADO: a verificação de qualquer versão futura reconstrói estes mesmos
-- bytes. Mudar um byte da saída é formato novo, não correção -- e as amostras
-- gravadas da homologação cruzada acusam, porque o Oracle tem de reproduzi-las
-- byte a byte.
--
-- Erro de leitura levanta -20903 (malformado): no StampPDF ele sobe assim; no
-- VerifyStamp é capturado e vira INVALID_PDF ou INVALID_STAMP.
-- =============================================================================

-- carimbo_sombra: cópia ASCII de um RAW, para varrer com SUBSTR e INSTR. Os
-- bytes 0x80-0xFF viram '?': para a sintaxe do PDF eles são caracteres comuns,
-- nem espaço nem delimitador, e '?' também é. A posição de cada caractere na
-- sombra é a posição do byte no RAW.
FUNCTION carimbo_sombra(p IN RAW) RETURN VARCHAR2 IS
  l_hex VARCHAR2(256);
BEGIN
  IF g_cb_altos IS NULL THEN
    FOR i IN 128 .. 255 LOOP
      l_hex := l_hex || TO_CHAR(i, 'FMXX');
    END LOOP;
    g_cb_altos  := HEXTORAW(l_hex);
    g_cb_interr := HEXTORAW(RPAD('3F', 256, '3F'));
  END IF;
  IF p IS NULL THEN
    RETURN NULL;
  END IF;
  RETURN UTL_RAW.CAST_TO_VARCHAR2(UTL_RAW.TRANSLATE(p, g_cb_altos, g_cb_interr));
END carimbo_sombra;

-- Espaço em branco do PDF (o is_ws da referência): inclui o NUL.
FUNCTION carimbo_ws(c IN VARCHAR2) RETURN BOOLEAN IS
BEGIN
  RETURN c IN (' ', CHR(9), CHR(10), CHR(13), CHR(12), CHR(0));
END carimbo_ws;

-- Espaço em branco do strip() e do \s do Python, que a referência usa para
-- aparar valores: inclui o VT (11) e NÃO inclui o NUL.
FUNCTION carimbo_pyws(c IN VARCHAR2) RETURN BOOLEAN IS
BEGIN
  RETURN c IN (' ', CHR(9), CHR(10), CHR(13), CHR(11), CHR(12));
END carimbo_pyws;

-- dígito ASCII
FUNCTION carimbo_digito(c IN VARCHAR2) RETURN BOOLEAN IS
BEGIN
  RETURN c BETWEEN '0' AND '9';
END carimbo_digito;

-- Pedaço de um RAW, de p_ini (base 1) com p_n bytes; vazio vira NULL, sem o
-- erro que o UTL_RAW.SUBSTR levanta para tamanho zero.
FUNCTION carimbo_sub(p IN RAW, p_ini IN PLS_INTEGER, p_n IN PLS_INTEGER) RETURN RAW IS
BEGIN
  IF p IS NULL OR p_n <= 0 OR p_ini > UTL_RAW.LENGTH(p) THEN
    RETURN NULL;
  END IF;
  RETURN UTL_RAW.SUBSTR(p, p_ini, LEAST(p_n, UTL_RAW.LENGTH(p) - p_ini + 1));
END carimbo_sub;

-- strip() do Python: apara os dois lados
FUNCTION carimbo_strip(p IN RAW) RETURN RAW IS
  s VARCHAR2(32767) := carimbo_sombra(p);
  n PLS_INTEGER := NVL(LENGTH(s), 0);
  a PLS_INTEGER := 1;
  b PLS_INTEGER;
BEGIN
  b := n;
  WHILE a <= n AND carimbo_pyws(SUBSTR(s, a, 1)) LOOP a := a + 1; END LOOP;
  WHILE b >= a AND carimbo_pyws(SUBSTR(s, b, 1)) LOOP b := b - 1; END LOOP;
  RETURN carimbo_sub(p, a, b - a + 1);
END carimbo_strip;

-- texto ASCII -> RAW, para montar a saída
FUNCTION carimbo_txt(p IN VARCHAR2) RETURN RAW IS
BEGIN
  RETURN UTL_RAW.CAST_TO_RAW(p);
END carimbo_txt;

-- _fim_valor: posição logo depois do valor que começa em s(p_i), no nível de
-- topo. s é a sombra; base 1. Espelha a referência linha a linha.
FUNCTION carimbo_fim_valor(s IN VARCHAR2, p_i IN PLS_INTEGER) RETURN PLS_INTEGER IS
  n     PLS_INTEGER := NVL(LENGTH(s), 0);
  i     PLS_INTEGER := p_i;
  nivel PLS_INTEGER := 0;
  ch    VARCHAR2(1);
  j     PLS_INTEGER;
  k     PLS_INTEGER;
  m     PLS_INTEGER;
  q     PLS_INTEGER;
BEGIN
  IF SUBSTR(s, i, 2) = '<<' THEN
    WHILE i <= n LOOP
      IF SUBSTR(s, i, 2) = '<<' THEN
        nivel := nivel + 1; i := i + 2;
      ELSIF SUBSTR(s, i, 2) = '>>' THEN
        nivel := nivel - 1; i := i + 2;
        IF nivel = 0 THEN
          RETURN i;
        END IF;
      ELSIF SUBSTR(s, i, 1) IN ('(', '<') THEN
        -- string literal ou hexadecimal: pulada inteira, ou o '>' dela somado
        -- ao '>>' do fim fecharia o nível cedo
        i := carimbo_fim_valor(s, i);
      ELSE
        i := i + 1;
      END IF;
    END LOOP;
    RETURN n + 1;
  END IF;
  ch := SUBSTR(s, i, 1);
  IF ch = '[' THEN
    WHILE i <= n LOOP
      ch := SUBSTR(s, i, 1);
      IF ch IN ('(', '<') THEN
        i := carimbo_fim_valor(s, i);
      ELSE
        IF ch = '[' THEN
          nivel := nivel + 1;
        ELSIF ch = ']' THEN
          nivel := nivel - 1;
          IF nivel = 0 THEN
            RETURN i + 1;
          END IF;
        END IF;
        i := i + 1;
      END IF;
    END LOOP;
    RETURN n + 1;
  END IF;
  IF ch = '(' THEN
    WHILE i <= n LOOP
      ch := SUBSTR(s, i, 1);
      IF ch = '\' THEN
        i := i + 2;
      ELSE
        IF ch = '(' THEN
          nivel := nivel + 1;
        ELSIF ch = ')' THEN
          nivel := nivel - 1;
          IF nivel = 0 THEN
            RETURN i + 1;
          END IF;
        END IF;
        i := i + 1;
      END IF;
    END LOOP;
    RETURN n + 1;
  END IF;
  IF ch = '<' THEN
    j := INSTR(s, '>', i);
    IF j = 0 THEN
      RAISE_APPLICATION_ERROR(-20903, 'carimbo: string hexadecimal sem fim');
    END IF;
    RETURN j + 1;
  END IF;
  IF ch = '/' THEN
    i := i + 1;
    WHILE i <= n AND NOT carimbo_ws(SUBSTR(s, i, 1))
          AND INSTR('/[]<>()', SUBSTR(s, i, 1)) = 0 LOOP
      i := i + 1;
    END LOOP;
    RETURN i;
  END IF;
  -- referência "n g R"
  j := i;
  WHILE j <= n AND carimbo_digito(SUBSTR(s, j, 1)) LOOP j := j + 1; END LOOP;
  IF j > i THEN
    k := j;
    WHILE k <= n AND carimbo_pyws(SUBSTR(s, k, 1)) LOOP k := k + 1; END LOOP;
    IF k > j THEN
      m := k;
      WHILE m <= n AND carimbo_digito(SUBSTR(s, m, 1)) LOOP m := m + 1; END LOOP;
      IF m > k THEN
        q := m;
        WHILE q <= n AND carimbo_pyws(SUBSTR(s, q, 1)) LOOP q := q + 1; END LOOP;
        IF q > m AND SUBSTR(s, q, 1) = 'R' THEN
          RETURN q + 1;
        END IF;
      END IF;
    END IF;
  END IF;
  -- número, true/false/null: até espaço ou delimitador
  j := i;
  WHILE j <= n AND NOT carimbo_pyws(SUBSTR(s, j, 1))
        AND INSTR('/[]<>()', SUBSTR(s, j, 1)) = 0 LOOP
    j := j + 1;
  END LOOP;
  RETURN CASE WHEN j > i THEN j ELSE i + 1 END;
END carimbo_fim_valor;

-- entradas: texto de dicionário -> lista (nome, valor cru), na ordem do arquivo
FUNCTION carimbo_entradas(p_dic IN RAW) RETURN t_cb_ents IS
  t   RAW(32767) := carimbo_strip(p_dic);
  s   VARCHAR2(32767) := carimbo_sombra(t);
  n   PLS_INTEGER := NVL(LENGTH(s), 0);
  i   PLS_INTEGER := 3;
  j   PLS_INTEGER;
  k   PLS_INTEGER;
  o   t_cb_ents;
BEGIN
  IF SUBSTR(s, 1, 2) IS NULL OR SUBSTR(s, 1, 2) != '<<' THEN
    RAISE_APPLICATION_ERROR(-20903, 'carimbo: dicionário esperado');
  END IF;
  LOOP
    WHILE i <= n AND carimbo_ws(SUBSTR(s, i, 1)) LOOP i := i + 1; END LOOP;
    IF i > n OR SUBSTR(s, i, 2) = '>>' THEN
      RETURN o;
    END IF;
    IF SUBSTR(s, i, 1) != '/' THEN
      RAISE_APPLICATION_ERROR(-20903, 'carimbo: nome esperado no dicionário');
    END IF;
    j := carimbo_fim_valor(s, i);
    o.n := o.n + 1;
    o.k(o.n) := carimbo_sub(t, i + 1, j - i - 1);
    i := j;
    WHILE i <= n AND carimbo_ws(SUBSTR(s, i, 1)) LOOP i := i + 1; END LOOP;
    k := carimbo_fim_valor(s, i);
    o.v(o.n) := carimbo_strip(carimbo_sub(t, i, k - i));
    i := k;
  END LOOP;
END carimbo_entradas;

-- `dicionario`: a lista de volta em texto: "<</Nome valor/Nome valor>>"
FUNCTION carimbo_dicionario(p IN t_cb_ents) RETURN RAW IS
  l_out RAW(32767) := carimbo_txt('<<');
BEGIN
  FOR i IN 1 .. p.n LOOP
    IF NVL(UTL_RAW.LENGTH(l_out), 0) + NVL(UTL_RAW.LENGTH(p.k(i)), 0)
       + NVL(UTL_RAW.LENGTH(p.v(i)), 0) + 4 > 32767 THEN
      RAISE_APPLICATION_ERROR(-20906, 'carimbo: dicionário grande demais para reescrever');
    END IF;
    l_out := UTL_RAW.CONCAT(l_out, carimbo_txt('/'), p.k(i), carimbo_txt(' '), p.v(i));
  END LOOP;
  RETURN UTL_RAW.CONCAT(l_out, carimbo_txt('>>'));
END carimbo_dicionario;

-- valor de um nome no dicionário, ou NULL
FUNCTION carimbo_valor(p IN t_cb_ents, p_nome IN VARCHAR2) RETURN RAW IS
  l_k RAW(200) := carimbo_txt(p_nome);
BEGIN
  FOR i IN 1 .. p.n LOOP
    IF p.k(i) = l_k THEN
      RETURN p.v(i);
    END IF;
  END LOOP;
  RETURN NULL;
END carimbo_valor;

-- o dicionário tem o nome?
FUNCTION carimbo_tem(p IN t_cb_ents, p_nome IN VARCHAR2) RETURN BOOLEAN IS
  l_k RAW(200) := carimbo_txt(p_nome);
BEGIN
  FOR i IN 1 .. p.n LOOP
    IF p.k(i) = l_k THEN
      RETURN TRUE;
    END IF;
  END LOOP;
  RETURN FALSE;
END carimbo_tem;

-- troca: troca o valor no lugar, ou acrescenta no fim
PROCEDURE carimbo_troca(p IN OUT NOCOPY t_cb_ents, p_nome IN RAW, p_novo IN RAW) IS
BEGIN
  FOR i IN 1 .. p.n LOOP
    IF p.k(i) = p_nome THEN
      p.v(i) := p_novo;
      RETURN;
    END IF;
  END LOOP;
  p.n := p.n + 1;
  p.k(p.n) := p_nome;
  p.v(p.n) := p_novo;
END carimbo_troca;

-- num: ROUND(x, 2) -- metade para longe do zero, como o Decimal ROUND_HALF_UP
-- da referência --, sem zero à direita, ponto decimal, sem depender de NLS.
FUNCTION carimbo_num(p IN NUMBER) RETURN VARCHAR2 IS
  l_s VARCHAR2(60);
BEGIN
  l_s := TO_CHAR(ROUND(p, 2), 'FM999999999999990.00', 'NLS_NUMERIC_CHARACTERS=''.,''');
  l_s := RTRIM(RTRIM(l_s, '0'), '.');
  RETURN CASE WHEN l_s IN ('-0', '-') OR l_s IS NULL THEN '0' ELSE l_s END;
END carimbo_num;

-- Escapa bytes para dentro de uma string literal: ( ) \ com barra, e o que
-- está fora de 0x20-0x7E em octal de três dígitos.
FUNCTION carimbo_escapa(p IN RAW) RETURN VARCHAR2 IS
  l_hex VARCHAR2(32767) := RAWTOHEX(p);
  l_out VARCHAR2(32767);
  l_b   PLS_INTEGER;
BEGIN
  FOR i IN 1 .. NVL(LENGTH(l_hex), 0) / 2 LOOP
    l_b := TO_NUMBER(SUBSTR(l_hex, i * 2 - 1, 2), 'XX');
    IF l_b IN (40, 41, 92) THEN
      l_out := l_out || '\' || CHR(l_b);
    ELSIF l_b < 32 OR l_b > 126 THEN
      l_out := l_out || '\' || TO_CHAR(TRUNC(l_b / 64)) || TO_CHAR(MOD(TRUNC(l_b / 8), 8))
                     || TO_CHAR(MOD(l_b, 8));
    ELSE
      l_out := l_out || CHR(l_b);
    END IF;
  END LOOP;
  RETURN l_out;
END carimbo_escapa;

-- literal_pdf: texto -> string literal do PDF. ASCII imprimível vai como está;
-- qualquer outro caractere leva o texto inteiro a UTF-16BE com BOM.
FUNCTION carimbo_literal(p IN VARCHAR2) RETURN RAW IS
  l_ascii BOOLEAN := TRUE;
  l_c     VARCHAR2(8 CHAR);
BEGIN
  FOR i IN 1 .. NVL(LENGTH(p), 0) LOOP
    -- ASCII() de um caractere multibyte devolve o código dele inteiro no
    -- charset do banco, sempre acima de 126
    l_c := SUBSTR(p, i, 1);
    IF ASCII(l_c) NOT BETWEEN 32 AND 126 THEN
      l_ascii := FALSE;
      EXIT;
    END IF;
  END LOOP;
  IF l_ascii THEN
    RETURN carimbo_txt('(' || carimbo_escapa(UTL_RAW.CAST_TO_RAW(p)) || ')');
  END IF;
  RETURN carimbo_txt('(' || carimbo_escapa(UTL_RAW.CONCAT(HEXTORAW('FEFF'),
                       UTL_I18N.STRING_TO_RAW(p, 'AL16UTF16'))) || ')');
END carimbo_literal;

-- winansi: texto do desenho -> bytes WinAnsi escapados. Caractere que não
-- existe no WinAnsi é configuração inválida (-20901).
FUNCTION carimbo_winansi(p IN VARCHAR2) RETURN VARCHAR2 IS
  l_hex VARCHAR2(32767);
  l_b   PLS_INTEGER;
BEGIN
  FOR i IN 1 .. NVL(LENGTH(p), 0) LOOP
    l_b := p_winansi_byte(SUBSTR(p, i, 1));
    IF l_b IS NULL THEN
      RAISE_APPLICATION_ERROR(-20901,
        'Texto do carimbo com caractere fora do WinAnsi: "' || SUBSTR(p, i, 1)
        || '". / Stamp text has a character outside WinAnsi.');
    END IF;
    l_hex := l_hex || LPAD(TO_CHAR(l_b, 'FMXX'), 2, '0');
  END LOOP;
  RETURN carimbo_escapa(HEXTORAW(l_hex));
END carimbo_winansi;

-- O objeto existe na xref (no arquivo ou num object stream)?
FUNCTION carimbo_existe(d IN t_cb_doc, p_oid IN PLS_INTEGER) RETURN BOOLEAN IS
BEGIN
  RETURN d.src.objstm.EXISTS(p_oid)
      OR (d.src.xref.EXISTS(p_oid) AND d.src.xref(p_oid).offset IS NOT NULL);
END carimbo_existe;

-- Geração de um objeto: a da xref, ou 0 para o que mora num object stream
FUNCTION carimbo_gen(d IN t_cb_doc, p_oid IN PLS_INTEGER) RETURN PLS_INTEGER IS
BEGIN
  IF d.src.objstm.EXISTS(p_oid) OR NOT d.src.xref.EXISTS(p_oid) THEN
    RETURN 0;
  END IF;
  RETURN NVL(d.src.xref(p_oid).generation, 0);
END carimbo_gen;

-- obj: texto do objeto, sem o cabeçalho; num fluxo, só o dicionário -- sem
-- passar pelo /Length, que pode ser indireto
FUNCTION carimbo_obj(d IN t_cb_doc, p_oid IN PLS_INTEGER) RETURN RAW IS
  l_cab RAW(32767);
  s     VARCHAR2(32767);
  l_ps  PLS_INTEGER;
  l_pe  PLS_INTEGER;
  l_fim PLS_INTEGER;
  l_i   PLS_INTEGER;
BEGIN
  IF d.src.objstm.EXISTS(p_oid) THEN
    RETURN UTL_RAW.CAST_TO_RAW(d.src.objstm(p_oid));
  END IF;
  IF NOT carimbo_existe(d, p_oid) THEN
    RAISE_APPLICATION_ERROR(-20903, 'carimbo: objeto ' || p_oid || ' ausente da xref');
  END IF;
  l_cab := DBMS_LOB.SUBSTR(d.src.doc, 32767, d.src.xref(p_oid).offset + 1);
  s := carimbo_sombra(l_cab);
  l_ps := INSTR(s, 'stream');
  l_pe := INSTR(s, 'endobj');
  IF l_ps = 0 AND l_pe = 0 THEN
    RAISE_APPLICATION_ERROR(-20903, 'carimbo: endobj não encontrado no objeto ' || p_oid);
  END IF;
  l_fim := CASE WHEN l_ps > 0 AND (l_pe = 0 OR l_ps < l_pe) THEN l_ps ELSE l_pe END;
  l_i := INSTR(SUBSTR(s, 1, l_fim - 1), 'obj');
  IF l_i > 0 THEN
    RETURN carimbo_strip(carimbo_sub(l_cab, l_i + 3, l_fim - l_i - 3));
  END IF;
  RETURN carimbo_strip(carimbo_sub(l_cab, 1, l_fim - 1));
END carimbo_obj;

-- O valor É uma referência "n g R", e só isso? Devolve o id, ou NULL.
FUNCTION carimbo_ref_exata(p IN RAW) RETURN PLS_INTEGER IS
  s VARCHAR2(32767) := carimbo_sombra(p);
  n PLS_INTEGER := NVL(LENGTH(s), 0);
  i PLS_INTEGER := 1;
  a PLS_INTEGER;
  l_oid PLS_INTEGER;
BEGIN
  IF n > 40 THEN
    RETURN NULL;
  END IF;
  WHILE i <= n AND carimbo_pyws(SUBSTR(s, i, 1)) LOOP i := i + 1; END LOOP;
  a := i;
  WHILE i <= n AND carimbo_digito(SUBSTR(s, i, 1)) LOOP i := i + 1; END LOOP;
  IF i = a THEN RETURN NULL; END IF;
  l_oid := TO_NUMBER(SUBSTR(s, a, i - a));
  a := i;
  WHILE i <= n AND carimbo_pyws(SUBSTR(s, i, 1)) LOOP i := i + 1; END LOOP;
  IF i = a THEN RETURN NULL; END IF;
  a := i;
  WHILE i <= n AND carimbo_digito(SUBSTR(s, i, 1)) LOOP i := i + 1; END LOOP;
  IF i = a THEN RETURN NULL; END IF;
  a := i;
  WHILE i <= n AND carimbo_pyws(SUBSTR(s, i, 1)) LOOP i := i + 1; END LOOP;
  IF i = a OR SUBSTR(s, i, 1) IS NULL OR SUBSTR(s, i, 1) != 'R' THEN RETURN NULL; END IF;
  i := i + 1;
  WHILE i <= n AND carimbo_pyws(SUBSTR(s, i, 1)) LOOP i := i + 1; END LOOP;
  RETURN CASE WHEN i > n THEN l_oid END;
END carimbo_ref_exata;

-- resolve: o valor, ou o objeto apontado se o valor for SÓ uma referência.
-- Um dicionário direto com referência dentro (<</Font<</F1 3 0 R>>>>) é usado
-- como está: seguir a referência de dentro trocava os recursos da página.
FUNCTION carimbo_resolve(d IN t_cb_doc, p IN RAW) RETURN RAW IS
  l_oid PLS_INTEGER := carimbo_ref_exata(p);
BEGIN
  IF l_oid IS NULL THEN
    RETURN p;
  END IF;
  IF NOT carimbo_existe(d, l_oid) THEN
    RAISE_APPLICATION_ERROR(-20903,
      'carimbo: referência ' || l_oid || ' 0 R a objeto inexistente');
  END IF;
  RETURN carimbo_strip(carimbo_obj(d, l_oid));
END carimbo_resolve;

-- Número de PDF (sem expoente) -> NUMBER, sem depender de NLS: as partes
-- inteira e fracionária são só dígitos, e TO_NUMBER de dígitos não tem
-- separador para o NLS decidir.
FUNCTION carimbo_num_pdf(p IN VARCHAR2) RETURN NUMBER IS
  l_s   VARCHAR2(100) := p;
  l_sin NUMBER := 1;
  l_int VARCHAR2(100);
  l_fra VARCHAR2(100);
  l_pt  PLS_INTEGER;
BEGIN
  IF l_s IS NULL OR LENGTH(l_s) > 60
     OR NOT REGEXP_LIKE(l_s, '^[+-]?([0-9]+\.?[0-9]*|\.[0-9]+)$') THEN
    RAISE_APPLICATION_ERROR(-20903, 'carimbo: número inválido: ' || SUBSTR(p, 1, 40));
  END IF;
  IF SUBSTR(l_s, 1, 1) IN ('+', '-') THEN
    l_sin := CASE SUBSTR(l_s, 1, 1) WHEN '-' THEN -1 ELSE 1 END;
    l_s := SUBSTR(l_s, 2);
  END IF;
  l_pt := INSTR(l_s, '.');
  IF l_pt = 0 THEN
    l_int := l_s;
  ELSE
    l_int := SUBSTR(l_s, 1, l_pt - 1);
    l_fra := SUBSTR(l_s, l_pt + 1);
  END IF;
  RETURN l_sin * (NVL(TO_NUMBER(l_int), 0)
                  + CASE WHEN l_fra IS NULL THEN 0
                         ELSE TO_NUMBER(l_fra) / POWER(10, LENGTH(l_fra)) END);
END carimbo_num_pdf;

-- carimbo_numero: número direto ou indireto
FUNCTION carimbo_numero(d IN t_cb_doc, p IN RAW) RETURN NUMBER IS
BEGIN
  RETURN carimbo_num_pdf(UTL_RAW.CAST_TO_VARCHAR2(carimbo_strip(carimbo_resolve(d, p))));
END carimbo_numero;

-- _so_refs: array de referências -> ids. Qualquer outra coisa no array é recusa.
FUNCTION carimbo_so_refs(p IN RAW, p_o_que IN VARCHAR2) RETURN tpi IS
  t   RAW(32767) := carimbo_strip(p);
  s   VARCHAR2(32767) := carimbo_sombra(t);
  n   PLS_INTEGER := NVL(LENGTH(s), 0);
  i   PLS_INTEGER := 2;
  a   PLS_INTEGER;
  o   tpi;
  -- pula espaços dentro do array; devolve quantos pulou
  FUNCTION carimbo_sr_pula RETURN PLS_INTEGER IS
    l_a PLS_INTEGER := i;
  BEGIN
    WHILE i < n AND carimbo_pyws(SUBSTR(s, i, 1)) LOOP i := i + 1; END LOOP;
    RETURN i - l_a;
  END carimbo_sr_pula;
BEGIN
  IF n < 2 OR SUBSTR(s, 1, 1) != '[' OR SUBSTR(s, n, 1) != ']' THEN
    RAISE_APPLICATION_ERROR(-20903, 'carimbo: ' || p_o_que || ' deveria ser um array');
  END IF;
  LOOP
    IF carimbo_sr_pula >= 0 AND i >= n THEN
      RETURN o;
    END IF;
    a := i;
    WHILE i < n AND carimbo_digito(SUBSTR(s, i, 1)) LOOP i := i + 1; END LOOP;
    IF i = a THEN EXIT; END IF;
    o(o.COUNT + 1) := TO_NUMBER(SUBSTR(s, a, i - a));
    IF carimbo_sr_pula = 0 THEN EXIT; END IF;
    a := i;
    WHILE i < n AND carimbo_digito(SUBSTR(s, i, 1)) LOOP i := i + 1; END LOOP;
    IF i = a THEN EXIT; END IF;
    IF carimbo_sr_pula = 0 OR SUBSTR(s, i, 1) != 'R' THEN EXIT; END IF;
    i := i + 1;
  END LOOP;
  RAISE_APPLICATION_ERROR(-20903, 'carimbo: ' || p_o_que || ' com elemento que não é referência');
END carimbo_so_refs;

-- os /Kids de um nó /Pages, diretos ou num objeto à parte
FUNCTION carimbo_kids(d IN t_cb_doc, p_ents IN t_cb_ents) RETURN tpi IS
  l_v RAW(32767) := carimbo_valor(p_ents, 'Kids');
  l_vazio tpi;
BEGIN
  IF l_v IS NULL THEN
    RETURN l_vazio;
  END IF;
  RETURN carimbo_so_refs(carimbo_resolve(d, l_v), '/Kids');
END carimbo_kids;

-- caixa: [x0 y0 x1 y1], direta ou indireta
PROCEDURE carimbo_caixa(d IN t_cb_doc, p IN RAW,
                        o_x0 OUT NUMBER, o_y0 OUT NUMBER,
                        o_x1 OUT NUMBER, o_y1 OUT NUMBER) IS
  t RAW(32767) := carimbo_strip(carimbo_resolve(d, p));
  s VARCHAR2(32767) := carimbo_sombra(t);
  l_it tv32k;
  l_n PLS_INTEGER;
  i   PLS_INTEGER := 2;
  a   PLS_INTEGER;
BEGIN
  l_n := NVL(LENGTH(s), 0);
  IF l_n < 2 OR SUBSTR(s, 1, 1) != '[' OR SUBSTR(s, l_n, 1) != ']' THEN
    RAISE_APPLICATION_ERROR(-20903, 'carimbo: caixa da página não é array');
  END IF;
  -- split() do Python: pedaços separados por espaço
  WHILE i < l_n LOOP
    WHILE i < l_n AND carimbo_pyws(SUBSTR(s, i, 1)) LOOP i := i + 1; END LOOP;
    EXIT WHEN i >= l_n;
    a := i;
    WHILE i < l_n AND NOT carimbo_pyws(SUBSTR(s, i, 1)) LOOP i := i + 1; END LOOP;
    l_it(l_it.COUNT + 1) := SUBSTR(s, a, i - a);
  END LOOP;
  IF l_it.COUNT != 4 THEN
    RAISE_APPLICATION_ERROR(-20903, 'carimbo: caixa da página sem quatro números');
  END IF;
  o_x0 := carimbo_numero(d, carimbo_txt(l_it(1)));
  o_y0 := carimbo_numero(d, carimbo_txt(l_it(2)));
  o_x1 := carimbo_numero(d, carimbo_txt(l_it(3)));
  o_y1 := carimbo_numero(d, carimbo_txt(l_it(4)));
END carimbo_caixa;

-- nome_pdf: nome com os escapes #xx desfeitos
FUNCTION carimbo_nome_pdf(p IN RAW) RETURN RAW IS
  s VARCHAR2(32767) := carimbo_sombra(p);
  l_hex VARCHAR2(32767) := RAWTOHEX(p);
  l_out VARCHAR2(32767);
  i PLS_INTEGER := 1;
  n PLS_INTEGER := NVL(LENGTH(s), 0);
BEGIN
  WHILE i <= n LOOP
    IF SUBSTR(s, i, 1) = '#' AND REGEXP_LIKE(SUBSTR(s, i + 1, 2), '^[0-9A-Fa-f]{2}$') THEN
      l_out := l_out || UPPER(SUBSTR(s, i + 1, 2));
      i := i + 3;
    ELSE
      l_out := l_out || SUBSTR(l_hex, i * 2 - 1, 2);
      i := i + 1;
    END IF;
  END LOOP;
  RETURN HEXTORAW(l_out);
END carimbo_nome_pdf;

-- -----------------------------------------------------------------------------
-- A cadeia de revisões: cadeia() da referência
-- -----------------------------------------------------------------------------
FUNCTION carimbo_cadeia(p_pdf IN BLOB) RETURN t_cb_secs IS
  TYPE t_num IS TABLE OF NUMBER INDEX BY PLS_INTEGER;
  fe_ini t_num;  fe_num t_num;  fe_fim t_num;
  l_tam  NUMBER := NVL(DBMS_LOB.GETLENGTH(p_pdf), 0);
  l_p    NUMBER;
  s      VARCHAR2(32767);
  l_raw  RAW(32767);
  i      PLS_INTEGER;
  a      PLS_INTEGER;
  l_n    NUMBER;
  l_off  NUMBER;
  l_vist tbool;
  l_secs t_cb_secs;
  l_sec  t_cb_sec;
  l_vazia t_cb_sec;
  l_t    NUMBER;
  l_ini  NUMBER;
  l_dep  NUMBER;
  l_ps   PLS_INTEGER;
  l_fv   PLS_INTEGER;
  l_v    RAW(32767);
  l_ach  BOOLEAN;
  -- espaço do fecho "startxref n %%EOF": o do PDF, com o NUL
  FUNCTION carimbo_cd_ws(c VARCHAR2) RETURN BOOLEAN IS
  BEGIN
    RETURN c IN (' ', CHR(9), CHR(13), CHR(10), CHR(12), CHR(0));
  END carimbo_cd_ws;
BEGIN
  -- todos os fechos completos "startxref <n> %%EOF"
  l_p := DBMS_LOB.INSTR(p_pdf, carimbo_txt('startxref'), 1, 1);
  WHILE NVL(l_p, 0) > 0 LOOP
    s := carimbo_sombra(DBMS_LOB.SUBSTR(p_pdf, 80, l_p + 9));
    i := 1;
    a := i;
    WHILE carimbo_cd_ws(SUBSTR(s, i, 1)) LOOP i := i + 1; END LOOP;
    IF i > a THEN
      a := i;
      WHILE carimbo_digito(SUBSTR(s, i, 1)) LOOP i := i + 1; END LOOP;
      IF i > a AND i - a <= 15 THEN
        l_n := TO_NUMBER(SUBSTR(s, a, i - a));
        a := i;
        WHILE carimbo_cd_ws(SUBSTR(s, i, 1)) LOOP i := i + 1; END LOOP;
        IF i > a AND SUBSTR(s, i, 5) = '%%EOF' THEN
          i := i + 5;
          IF SUBSTR(s, i, 2) = CHR(13) || CHR(10) THEN
            i := i + 2;
          ELSIF SUBSTR(s, i, 1) IN (CHR(13), CHR(10)) THEN
            i := i + 1;
          END IF;
          fe_ini(fe_ini.COUNT + 1) := l_p - 1;
          fe_num(fe_ini.COUNT) := l_n;
          fe_fim(fe_ini.COUNT) := l_p - 1 + 9 + i - 1;
        END IF;
      END IF;
    END IF;
    l_p := DBMS_LOB.INSTR(p_pdf, carimbo_txt('startxref'), l_p + 1, 1);
  END LOOP;
  IF fe_ini.COUNT = 0 THEN
    RAISE_APPLICATION_ERROR(-20903, 'carimbo: nenhum startxref ... %%EOF');
  END IF;

  l_off := fe_num(fe_ini.COUNT);
  WHILE l_off IS NOT NULL LOOP
    IF l_off >= l_tam OR l_secs.COUNT >= 64 OR l_vist.EXISTS(l_off) THEN
      RAISE_APPLICATION_ERROR(-20903, 'carimbo: cadeia de /Prev inválida');
    END IF;
    l_vist(l_off) := TRUE;
    l_sec := l_vazia;                 -- NULL anularia o contador do trailer
    l_sec.off := l_off;
    IF UTL_RAW.CAST_TO_VARCHAR2(DBMS_LOB.SUBSTR(p_pdf, 4, l_off + 1)) = 'xref' THEN
      l_sec.tabela := TRUE;
      l_t := DBMS_LOB.INSTR(p_pdf, carimbo_txt('trailer'), l_off + 1, 1);
      IF NVL(l_t, 0) = 0 THEN
        RAISE_APPLICATION_ERROR(-20903, 'carimbo: xref sem trailer em ' || l_off);
      END IF;
      -- tr = d[t + 7:].lstrip()
      l_ini := l_t - 1 + 7;
      LOOP
        s := carimbo_sombra(DBMS_LOB.SUBSTR(p_pdf, 1, l_ini + 1));
        EXIT WHEN s IS NULL OR NOT carimbo_pyws(s);
        l_ini := l_ini + 1;
      END LOOP;
      l_raw := DBMS_LOB.SUBSTR(p_pdf, 32767, l_ini + 1);
      s := carimbo_sombra(l_raw);
      l_fv := carimbo_fim_valor(s, 1);
      l_sec.trailer := carimbo_entradas(carimbo_sub(l_raw, 1, l_fv - 1));
      l_dep := l_ini + l_fv - 1;
    ELSE
      -- o dicionário pelas entradas de topo: o primeiro /Length que aparece
      -- num /Encrypt direto é o tamanho da chave, não o do fluxo
      l_sec.tabela := FALSE;
      l_raw := DBMS_LOB.SUBSTR(p_pdf, 32767, l_off + 1);
      s := carimbo_sombra(l_raw);
      l_ps := INSTR(s, 'stream');
      IF l_ps = 0 OR INSTR(SUBSTR(s, 1, l_ps - 1), '<<') = 0 THEN
        RAISE_APPLICATION_ERROR(-20903, 'carimbo: xref em stream ilegível em ' || l_off);
      END IF;
      a := INSTR(SUBSTR(s, 1, l_ps - 1), '<<');
      l_sec.trailer := carimbo_entradas(carimbo_sub(l_raw, a, l_ps - a));
      IF NVL(UTL_RAW.CAST_TO_VARCHAR2(carimbo_valor(l_sec.trailer, 'Type')), '-') != '/XRef' THEN
        RAISE_APPLICATION_ERROR(-20903, 'carimbo: objeto em ' || l_off || ' não é /Type /XRef');
      END IF;
      l_v := carimbo_valor(l_sec.trailer, 'Length');
      IF l_v IS NULL OR NOT REGEXP_LIKE(UTL_RAW.CAST_TO_VARCHAR2(l_v), '^[0-9]{1,12}$') THEN
        RAISE_APPLICATION_ERROR(-20903, 'carimbo: xref em stream sem /Length direto');
      END IF;
      l_ini := l_off + l_ps - 1 + 6;
      IF SUBSTR(s, l_ps + 6, 2) = CHR(13) || CHR(10) THEN
        l_ini := l_ini + 2;
      ELSIF SUBSTR(s, l_ps + 6, 1) IN (CHR(13), CHR(10)) THEN
        l_ini := l_ini + 1;
      END IF;
      l_dep := l_ini + TO_NUMBER(UTL_RAW.CAST_TO_VARCHAR2(l_v));
    END IF;
    -- o fecho que vem depois da seção e aponta para ela
    l_ach := FALSE;
    FOR k IN 1 .. fe_ini.COUNT LOOP
      IF fe_ini(k) >= l_dep AND fe_num(k) = l_off THEN
        l_sec.fim := fe_fim(k);
        l_ach := TRUE;
        EXIT;
      END IF;
    END LOOP;
    IF NOT l_ach THEN
      RAISE_APPLICATION_ERROR(-20903, 'carimbo: revisão em ' || l_off || ' sem startxref ... %%EOF');
    END IF;
    l_secs(l_secs.COUNT + 1) := l_sec;
    l_v := carimbo_valor(l_sec.trailer, 'Prev');
    IF l_v IS NULL THEN
      l_off := NULL;
    ELSIF REGEXP_LIKE(UTL_RAW.CAST_TO_VARCHAR2(l_v), '^[0-9]{1,15}$') THEN
      l_off := TO_NUMBER(UTL_RAW.CAST_TO_VARCHAR2(l_v));
    ELSE
      RAISE_APPLICATION_ERROR(-20903, 'carimbo: /Prev inválido');
    END IF;
  END LOOP;
  RETURN l_secs;
END carimbo_cadeia;

-- Doc(): a cadeia, a recusa do cifrado e o índice da xref. Erro de leitura
-- vira -20903; o cifrado, -20904, antes de abrir qualquer object stream.
FUNCTION carimbo_carrega(p_pdf IN BLOB) RETURN t_cb_doc IS
  d t_cb_doc;
BEGIN
  BEGIN
    d.secs := carimbo_cadeia(p_pdf);
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = -20903 THEN RAISE; END IF;
      RAISE_APPLICATION_ERROR(-20903, 'carimbo: PDF malformado: ' || SQLERRM);
  END;
  FOR i IN 1 .. d.secs.COUNT LOOP
    IF carimbo_tem(d.secs(i).trailer, 'Encrypt') THEN
      RAISE_APPLICATION_ERROR(-20904, 'PDF cifrado: o carimbo não se aplica a documento '
        || 'protegido. / Encrypted PDF cannot be stamped.');
    END IF;
  END LOOP;
  BEGIN
    d.src := pdf_src_load(p_pdf, p_paginas => FALSE);
  EXCEPTION
    WHEN OTHERS THEN
      RAISE_APPLICATION_ERROR(-20903, 'carimbo: PDF malformado: ' || SQLERRM);
  END;
  d.tam := DBMS_LOB.GETLENGTH(p_pdf);
  RETURN d;
END carimbo_carrega;

-- paginas(): a raiz, e a ÚLTIMA folha com o que ela herda. Anda pelo /Type,
-- não pela presença de /Kids, e resolve /Kids indireto.
PROCEDURE carimbo_paginas(d IN t_cb_doc,
                          o_raiz   OUT PLS_INTEGER,
                          o_pagina OUT PLS_INTEGER,
                          o_ents   OUT t_cb_ents,
                          o_herda  OUT t_cb_ents) IS
  l_cat  t_cb_ents;
  l_ids  tpi;

  -- desce a árvore: herda os quatro atributos e guarda a última folha
  PROCEDURE carimbo_pg_desce(p_oid IN PLS_INTEGER, p_h IN t_cb_ents, p_prof IN PLS_INTEGER) IS
    l_e  t_cb_ents;
    l_h  t_cb_ents := p_h;
    l_v  RAW(32767);
    l_k  tpi;
    TYPE t_ch IS TABLE OF VARCHAR2(20) INDEX BY PLS_INTEGER;
    l_ch t_ch;
  BEGIN
    IF p_prof > 64 THEN
      RAISE_APPLICATION_ERROR(-20903, 'carimbo: árvore de páginas profunda demais');
    END IF;
    l_e := carimbo_entradas(carimbo_obj(d, p_oid));
    l_ch(1) := 'Resources'; l_ch(2) := 'MediaBox'; l_ch(3) := 'CropBox'; l_ch(4) := 'Rotate';
    FOR i IN 1 .. 4 LOOP
      l_v := carimbo_valor(l_e, l_ch(i));
      IF l_v IS NOT NULL THEN
        carimbo_troca(l_h, carimbo_txt(l_ch(i)), l_v);
      END IF;
    END LOOP;
    IF NVL(UTL_RAW.CAST_TO_VARCHAR2(carimbo_valor(l_e, 'Type')), '-') = '/Pages' THEN
      l_k := carimbo_kids(d, l_e);
      FOR i IN 1 .. l_k.COUNT LOOP
        carimbo_pg_desce(l_k(i), l_h, p_prof + 1);
      END LOOP;
    ELSE
      o_pagina := p_oid;
      o_ents   := l_e;
      o_herda  := l_h;
    END IF;
  END carimbo_pg_desce;
BEGIN
  l_cat := carimbo_entradas(carimbo_obj(d, d.src.root));
  pdf_collect_refs(carimbo_sombra(carimbo_valor(l_cat, 'Pages')), l_ids);
  IF l_ids.COUNT > 0 THEN
    o_raiz := l_ids(1);
    carimbo_pg_desce(o_raiz, o_herda, 0);
  END IF;
END carimbo_paginas;

-- fluxo: onde está o payload do fluxo p_oid, com /Length direto ou indireto
PROCEDURE carimbo_fluxo(d IN t_cb_doc, p_oid IN PLS_INTEGER,
                        o_dic OUT VARCHAR2, o_ini OUT NUMBER, o_n OUT NUMBER) IS
  l_cab RAW(32767);
  s     VARCHAR2(32767);
  l_ps  PLS_INTEGER;
  l_pe  PLS_INTEGER;
  l_v   VARCHAR2(32767);
  l_off NUMBER := d.src.xref(p_oid).offset;
BEGIN
  l_cab := DBMS_LOB.SUBSTR(d.src.doc, 32767, l_off + 1);
  s := carimbo_sombra(l_cab);
  l_ps := INSTR(s, 'stream');
  l_pe := INSTR(s, 'endobj');
  IF l_ps = 0 OR (l_pe > 0 AND l_pe < l_ps) THEN
    RAISE_APPLICATION_ERROR(-20903, 'carimbo: /Contents aponta objeto ' || p_oid
      || ' que não é fluxo');
  END IF;
  o_dic := SUBSTR(s, 1, l_ps - 1);
  l_v := pdf_dict_value(o_dic, '/Length');
  IF l_v IS NULL THEN
    RAISE_APPLICATION_ERROR(-20903, 'carimbo: fluxo ' || p_oid || ' sem /Length');
  END IF;
  o_n := carimbo_numero(d, carimbo_txt(l_v));
  IF o_n < 0 OR o_n != TRUNC(o_n) THEN
    RAISE_APPLICATION_ERROR(-20903, 'carimbo: /Length inválido no fluxo ' || p_oid);
  END IF;
  o_ini := l_off + l_ps - 1 + 6;
  IF SUBSTR(s, l_ps + 6, 2) = CHR(13) || CHR(10) THEN
    o_ini := o_ini + 2;
  ELSIF SUBSTR(s, l_ps + 6, 1) IN (CHR(13), CHR(10)) THEN
    o_ini := o_ini + 1;
  END IF;
  IF o_ini + o_n > d.tam THEN
    RAISE_APPLICATION_ERROR(-20903, 'carimbo: fluxo ' || p_oid || ' passa do fim do arquivo');
  END IF;
END carimbo_fluxo;

-- fluxos_conteudo: ids dos fluxos do /Contents -- referência a fluxo, array
-- direto, ou referência a um objeto que é o array. Ausente: página vazia.
FUNCTION carimbo_fluxos_conteudo(d IN t_cb_doc, p_ents IN t_cb_ents) RETURN tpi IS
  l_v    RAW(32767) := carimbo_valor(p_ents, 'Contents');
  l_alvo RAW(32767);
  l_oids tpi;
  l_oid  PLS_INTEGER;
  l_dic  VARCHAR2(32767);
  l_ini  NUMBER;
  l_n    NUMBER;
BEGIN
  IF l_v IS NULL THEN
    RETURN l_oids;
  END IF;
  l_alvo := carimbo_resolve(d, l_v);
  IF SUBSTR(LTRIM(carimbo_sombra(l_alvo), ' ' || CHR(9) || CHR(10) || CHR(13)
                  || CHR(11) || CHR(12)), 1, 1) = '[' THEN
    l_oids := carimbo_so_refs(l_alvo, '/Contents');
  ELSE
    l_oid := carimbo_ref_exata(l_v);
    IF l_oid IS NULL THEN
      RAISE_APPLICATION_ERROR(-20903, 'carimbo: /Contents não é fluxo nem array');
    END IF;
    l_oids(1) := l_oid;
  END IF;
  FOR i IN 1 .. l_oids.COUNT LOOP
    IF NOT d.src.xref.EXISTS(l_oids(i)) THEN
      RAISE_APPLICATION_ERROR(-20903, 'carimbo: /Contents aponta objeto ' || l_oids(i)
        || ' inexistente');
    END IF;
    IF d.src.objstm.EXISTS(l_oids(i)) OR d.src.xref(l_oids(i)).offset IS NULL THEN
      RAISE_APPLICATION_ERROR(-20903, 'carimbo: /Contents aponta objeto ' || l_oids(i)
        || ' que não é fluxo');
    END IF;
    carimbo_fluxo(d, l_oids(i), l_dic, l_ini, l_n);      -- recusa o que não é fluxo
  END LOOP;
  RETURN l_oids;
END carimbo_fluxos_conteudo;

-- carimbo_ahx: ASCIIHexDecode -- pares hexadecimais, espaço ignorado, '>'
-- encerra, um dígito sobrando vale como seguido de 0. Por blocos: TRANSLATE
-- tira o espaço e acha caractere inválido sem laço por caractere.
FUNCTION carimbo_ahx(p IN BLOB) RETURN BLOB IS
  co_ws  CONSTANT VARCHAR2(6) := ' ' || CHR(9) || CHR(13) || CHR(10) || CHR(12) || CHR(0);
  l_out  BLOB;
  l_tam  NUMBER := NVL(DBMS_LOB.GETLENGTH(p), 0);
  l_pos  NUMBER := 1;
  l_s    VARCHAR2(32767);
  l_h    VARCHAR2(32767);
  l_fim  PLS_INTEGER;
  l_par  VARCHAR2(1);                          -- dígito sobrando do bloco anterior
BEGIN
  DBMS_LOB.CREATETEMPORARY(l_out, TRUE);
  WHILE l_pos <= l_tam LOOP
    l_s := carimbo_sombra(DBMS_LOB.SUBSTR(p, 16000, l_pos));
    l_pos := l_pos + 16000;
    l_fim := INSTR(l_s, '>');
    IF l_fim > 0 THEN
      l_s := SUBSTR(l_s, 1, l_fim - 1);
    END IF;
    l_h := l_par || TRANSLATE(l_s, 'x' || co_ws, 'x');
    IF TRANSLATE(l_h, 'x0123456789ABCDEFabcdef', 'x') IS NOT NULL THEN
      RAISE_APPLICATION_ERROR(-20906, 'ASCIIHexDecode com caractere inválido');
    END IF;
    IF l_fim > 0 AND MOD(LENGTH(l_h), 2) = 1 THEN
      l_h := l_h || '0';
    END IF;
    l_par := CASE WHEN MOD(NVL(LENGTH(l_h), 0), 2) = 1 THEN SUBSTR(l_h, -1) END;
    IF l_par IS NOT NULL THEN
      l_h := SUBSTR(l_h, 1, LENGTH(l_h) - 1);
    END IF;
    IF l_h IS NOT NULL THEN
      DBMS_LOB.WRITEAPPEND(l_out, LENGTH(l_h) / 2, HEXTORAW(l_h));
    END IF;
    EXIT WHEN l_fim > 0;
  END LOOP;
  IF l_par IS NOT NULL THEN
    DBMS_LOB.WRITEAPPEND(l_out, 1, HEXTORAW(l_par || '0'));
  END IF;
  RETURN l_out;
END carimbo_ahx;

-- carimbo_filtros: os nomes do /Filter, na ordem. Recusa o que não for uma
-- lista de nomes.
FUNCTION carimbo_filtros(p IN VARCHAR2) RETURN tv32k IS
  l_o  tv32k;
  i    PLS_INTEGER := 1;
  j    PLS_INTEGER;
  n    PLS_INTEGER := NVL(LENGTH(p), 0);
  c    VARCHAR2(1);
BEGIN
  WHILE i <= n LOOP
    c := SUBSTR(p, i, 1);
    IF c = '/' THEN
      j := i + 1;
      WHILE j <= n AND NOT carimbo_pyws(SUBSTR(p, j, 1))
            AND INSTR('/[]<>()', SUBSTR(p, j, 1)) = 0 LOOP
        j := j + 1;
      END LOOP;
      IF j = i + 1 THEN
        RAISE_APPLICATION_ERROR(-20906, '/Filter ilegível');
      END IF;
      l_o(l_o.COUNT + 1) := SUBSTR(p, i + 1, j - i - 1);
      i := j;
    ELSIF c IN ('[', ']', ' ', CHR(9), CHR(13), CHR(10), CHR(12), CHR(0)) THEN
      i := i + 1;
    ELSE
      RAISE_APPLICATION_ERROR(-20906, '/Filter ilegível');
    END IF;
  END LOOP;
  IF p IS NOT NULL AND l_o.COUNT = 0 THEN
    RAISE_APPLICATION_ERROR(-20906, '/Filter ilegível');
  END IF;
  RETURN l_o;
END carimbo_filtros;

-- _conteudo: os fluxos decodificados, cada um seguido de uma quebra de linha.
-- FlateDecode e ASCIIHexDecode, sozinhos ou em cadeia -- a cadeia
-- [/ASCIIHexDecode /FlateDecode] é como o próprio PL_FPDF grava o conteúdo
-- comprimido, porque monta o documento em texto. Outro filtro, ou parâmetro
-- de decodificação numa cadeia, é -20906.
FUNCTION carimbo_conteudo(d IN t_cb_doc, p_oids IN tpi) RETURN BLOB IS
  l_out  BLOB;
  l_dado BLOB;
  l_novo BLOB;
  l_dic  VARCHAR2(32767);
  l_ini  NUMBER;
  l_n    NUMBER;
  l_fs   tv32k;
  l_parm VARCHAR2(32767);
  l_pred VARCHAR2(200);
  l_i    PLS_INTEGER;
BEGIN
  DBMS_LOB.CREATETEMPORARY(l_out, TRUE);
  FOR k IN 1 .. p_oids.COUNT LOOP
    carimbo_fluxo(d, p_oids(k), l_dic, l_ini, l_n);
    DBMS_LOB.CREATETEMPORARY(l_dado, TRUE);
    IF l_n > 0 THEN
      DBMS_LOB.COPY(l_dado, d.src.doc, l_n, 1, l_ini + 1);
    END IF;
    BEGIN
      l_fs := carimbo_filtros(pdf_dict_value(l_dic, '/Filter'));
      FOR f IN 1 .. l_fs.COUNT LOOP
        IF l_fs(f) NOT IN ('FlateDecode', 'ASCIIHexDecode') THEN
          RAISE_APPLICATION_ERROR(-20906, 'filtro não suportado');
        END IF;
      END LOOP;
      l_parm := pdf_dict_value(l_dic, '/DecodeParms');
      IF l_fs.COUNT > 1 AND l_parm IS NOT NULL
         AND REGEXP_REPLACE(l_parm, '[][[:space:]]|null', '') IS NOT NULL THEN
        RAISE_APPLICATION_ERROR(-20906, 'parâmetro de decodificação numa cadeia de filtros');
      END IF;
      FOR f IN 1 .. l_fs.COUNT LOOP
        IF l_fs(f) = 'ASCIIHexDecode' THEN
          l_novo := carimbo_ahx(l_dado);
        ELSE
          DBMS_LOB.CREATETEMPORARY(l_novo, TRUE);
          PL_FPDF_UTIL.inflate(l_dado, l_novo);
        END IF;
        DBMS_LOB.FREETEMPORARY(l_dado);
        l_dado := l_novo;
      END LOOP;
      -- um filtro só: o predictor do /DecodeParms, como no resto da leitura
      IF l_fs.COUNT <= 1 AND l_parm IS NOT NULL AND l_parm != 'null' THEN
        IF SUBSTR(l_parm, 1, 1) = '[' THEN
          l_i := INSTR(l_parm, '<<');
          l_parm := CASE WHEN l_i = 0 THEN pdf_dict_value(l_parm, '/DecodeParms')
                         ELSE SUBSTR(l_parm, l_i, LENGTH(l_parm) - l_i) END;
        END IF;
        l_pred := pdf_dict_value(l_parm, '/Predictor');
        IF l_pred IS NOT NULL THEN
          pdf_undo_pred(l_dado, TO_NUMBER(TRIM(l_pred)),
            NVL(TO_NUMBER(TRIM(pdf_dict_value(l_parm, '/Colors'))), 1),
            NVL(TO_NUMBER(TRIM(pdf_dict_value(l_parm, '/BitsPerComponent'))), 8),
            NVL(TO_NUMBER(TRIM(pdf_dict_value(l_parm, '/Columns'))), 1));
        END IF;
      END IF;
    EXCEPTION
      WHEN OTHERS THEN
        RAISE_APPLICATION_ERROR(-20906, 'Fluxo de conteúdo ' || p_oids(k)
          || ' com filtro não suportado. / Content stream with unsupported filter.');
    END;
    IF NVL(DBMS_LOB.GETLENGTH(l_dado), 0) > 0 THEN
      DBMS_LOB.APPEND(l_out, l_dado);
    END IF;
    DBMS_LOB.FREETEMPORARY(l_dado);
    DBMS_LOB.WRITEAPPEND(l_out, 1, HEXTORAW('0A'));
  END LOOP;
  RETURN l_out;
END carimbo_conteudo;

-- -----------------------------------------------------------------------------
-- Operadores do fluxo de conteúdo, para conferir o equilíbrio de q/Q
-- -----------------------------------------------------------------------------
-- c: o caractere (da sombra) na posição p (base 1) do fluxo em g_cb_fluxo,
-- por uma janela de 32 KB
FUNCTION carimbo_c(p IN NUMBER) RETURN VARCHAR2 IS
BEGIN
  IF p < g_cb_jan_ini OR p >= g_cb_jan_ini + g_cb_jan_tam OR g_cb_jan_tam = 0 THEN
    g_cb_jan := carimbo_sombra(DBMS_LOB.SUBSTR(g_cb_fluxo, 32000, p));
    g_cb_jan_ini := p;
    g_cb_jan_tam := NVL(LENGTH(g_cb_jan), 0);
    IF g_cb_jan_tam = 0 THEN
      RETURN NULL;
    END IF;
  END IF;
  RETURN SUBSTR(g_cb_jan, p - g_cb_jan_ini + 1, 1);
END carimbo_c;

-- espaço em branco do fluxo de conteúdo: o do PDF, com o NUL
FUNCTION carimbo_ws_c(c IN VARCHAR2) RETURN BOOLEAN IS
BEGIN
  RETURN c IN (' ', CHR(9), CHR(13), CHR(10), CHR(12), CHR(0));
END carimbo_ws_c;

-- _tamanho_imagem_inline: bytes dos dados de uma imagem inline sem filtro,
-- pelas dimensões; NULL se não dá para saber com certeza
FUNCTION carimbo_tam_inline(p_cab IN VARCHAR2) RETURN NUMBER IS
  TYPE t_par IS TABLE OF VARCHAR2(4000) INDEX BY VARCHAR2(100);
  l_par  t_par;
  l_k    VARCHAR2(4000);
  l_v    VARCHAR2(4000);
  l_w    NUMBER; l_h NUMBER; l_comp NUMBER; l_bpc NUMBER;
  l_cs   VARCHAR2(4000);
  co_par CONSTANT VARCHAR2(200) :=
    '/([A-Za-z0-9_]+)[[:space:]]*(\[[^]]*\]|/[A-Za-z0-9_]+|[-+0-9.]+|true|false)';
  -- valor de um parâmetro da imagem inline, pelo nome longo ou curto
  FUNCTION carimbo_ti_par(a VARCHAR2, b VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    IF l_par.EXISTS(a) THEN RETURN l_par(a); END IF;
    IF l_par.EXISTS(b) THEN RETURN l_par(b); END IF;
    RETURN NULL;
  END carimbo_ti_par;
  -- inteiro do dicionário da imagem inline, ou NULL
  FUNCTION carimbo_ti_int(v VARCHAR2) RETURN NUMBER IS
  BEGIN
    IF v IS NULL OR NOT REGEXP_LIKE(v, '^[+-]?[0-9]{1,9}$') THEN RETURN NULL; END IF;
    RETURN TO_NUMBER(v);
  END carimbo_ti_int;
BEGIN
  FOR k IN 1 .. 1000 LOOP
    l_k := REGEXP_SUBSTR(p_cab, co_par, 1, k, NULL, 1);
    EXIT WHEN l_k IS NULL;
    l_v := REGEXP_SUBSTR(p_cab, co_par, 1, k, NULL, 2);
    IF LENGTH(l_k) <= 100 THEN
      l_par(l_k) := l_v;               -- a última ocorrência vence, como no dict()
    END IF;
  END LOOP;
  IF carimbo_ti_par('F', 'Filter') IS NOT NULL THEN
    RETURN NULL;
  END IF;
  l_w := carimbo_ti_int(carimbo_ti_par('W', 'Width'));
  l_h := carimbo_ti_int(carimbo_ti_par('H', 'Height'));
  IF l_w IS NULL OR l_h IS NULL THEN
    RETURN NULL;
  END IF;
  IF carimbo_ti_par('IM', 'ImageMask') = 'true' THEN
    l_comp := 1; l_bpc := 1;
  ELSE
    l_cs := NVL(carimbo_ti_par('CS', 'ColorSpace'), '');
    IF SUBSTR(l_cs, 1, 1) = '[' THEN
      l_cs := REGEXP_SUBSTR(l_cs, '^\[[[:space:]]*/([A-Za-z0-9_]+)', 1, 1, NULL, 1);
      l_cs := CASE WHEN l_cs IS NULL THEN NULL ELSE '/' || l_cs END;
    END IF;
    l_comp := CASE WHEN SUBSTR(l_cs, 1, 1) = '/' THEN
                CASE SUBSTR(l_cs, 2)
                  WHEN 'G' THEN 1 WHEN 'DeviceGray' THEN 1
                  WHEN 'RGB' THEN 3 WHEN 'DeviceRGB' THEN 3
                  WHEN 'CMYK' THEN 4 WHEN 'DeviceCMYK' THEN 4
                  WHEN 'I' THEN 1 WHEN 'Indexed' THEN 1 END
              END;
    l_bpc := carimbo_ti_int(carimbo_ti_par('BPC', 'BitsPerComponent'));
    IF l_comp IS NULL OR l_bpc IS NULL OR l_bpc NOT IN (1, 2, 4, 8, 16) THEN
      RETURN NULL;
    END IF;
  END IF;
  RETURN FLOOR((l_w * l_comp * l_bpc + 7) / 8) * l_h;
END carimbo_tam_inline;

-- _fim_imagem_inline: posição logo depois do EI de uma imagem inline que
-- começa em p_i (logo depois do BI). NULL se o tamanho é ambíguo ou se não
-- termina em EI; o motivo vai em o_motivo.
FUNCTION carimbo_fim_inline(p_i IN NUMBER, p_n IN NUMBER, o_motivo OUT VARCHAR2)
  RETURN NUMBER IS
  l_k    NUMBER := p_i;
  l_id   NUMBER;
  l_cab  VARCHAR2(32767);
  l_ini  NUMBER;
  l_fim  NUMBER;
  l_tam  VARCHAR2(30);
  l_filt VARCHAR2(4000);
  l_j    NUMBER;
  l_nb   NUMBER;
BEGIN
  -- (?:^|[WS])ID[WS], procurado a partir de p_i
  LOOP
    l_id := DBMS_LOB.INSTR(g_cb_fluxo, carimbo_txt('ID'), l_k, 1);
    IF NVL(l_id, 0) = 0 THEN
      o_motivo := 'imagem inline sem ID';
      RETURN NULL;
    END IF;
    EXIT WHEN (l_id = 1 OR (l_id - 1 >= p_i AND carimbo_ws_c(carimbo_c(l_id - 1))))
              AND l_id + 2 <= p_n AND carimbo_ws_c(carimbo_c(l_id + 2));
    l_k := l_id + 1;
  END LOOP;
  IF l_id - 1 - p_i > 32767 THEN
    o_motivo := 'cabeçalho de imagem inline grande demais';
    RETURN NULL;
  END IF;
  IF l_id - 1 > p_i THEN
    l_cab := carimbo_sombra(DBMS_LOB.SUBSTR(g_cb_fluxo, l_id - 1 - p_i, p_i));
  END IF;
  l_ini := l_id + 3;
  l_tam := REGEXP_SUBSTR(l_cab, '/(Length|L)[[:space:]]+([0-9]{1,12})', 1, 1, NULL, 2);
  l_filt := REGEXP_SUBSTR(l_cab, '/(Filter|F)[[:space:]]*(/[A-Za-z0-9_]+|\[[^]]*\])',
                          1, 1, NULL, 2);
  IF l_tam IS NOT NULL THEN
    l_fim := l_ini + TO_NUMBER(l_tam);
  ELSIF l_filt IS NULL THEN
    l_nb := carimbo_tam_inline(l_cab);
    IF l_nb IS NOT NULL THEN
      l_fim := l_ini + l_nb;
    END IF;
  ELSIF l_filt IN ('/AHx', '/ASCIIHexDecode') THEN
    l_j := DBMS_LOB.INSTR(g_cb_fluxo, carimbo_txt('>'), l_ini, 1);
    l_fim := CASE WHEN NVL(l_j, 0) > 0 THEN l_j + 1 END;
  ELSIF l_filt IN ('/A85', '/ASCII85Decode') THEN
    l_j := DBMS_LOB.INSTR(g_cb_fluxo, carimbo_txt('~>'), l_ini, 1);
    l_fim := CASE WHEN NVL(l_j, 0) > 0 THEN l_j + 2 END;
  END IF;
  IF l_fim IS NULL THEN
    o_motivo := 'imagem inline de tamanho ambíguo (filtro binário sem /L)';
    RETURN NULL;
  END IF;
  -- [WS]*EI(?=[WS]|$)
  WHILE l_fim <= p_n AND carimbo_ws_c(carimbo_c(l_fim)) LOOP
    l_fim := l_fim + 1;
  END LOOP;
  IF l_fim + 1 <= p_n AND carimbo_c(l_fim) = 'E' AND carimbo_c(l_fim + 1) = 'I'
     AND (l_fim + 2 > p_n OR carimbo_ws_c(carimbo_c(l_fim + 2))) THEN
    RETURN l_fim + 2;
  END IF;
  o_motivo := 'imagem inline que não termina em EI no tamanho esperado';
  RETURN NULL;
END carimbo_fim_inline;

-- q_equilibrado: NULL se o conteúdo fecha todo q que abre e não fecha nenhum
-- que não abriu; senão, o motivo. Lê por operadores, fora de comentário,
-- string literal (aninhada, com escape), string hexadecimal, nome e dados de
-- imagem inline.
FUNCTION carimbo_q_equilibrado(p_conteudo IN BLOB) RETURN VARCHAR2 IS
  n     NUMBER := NVL(DBMS_LOB.GETLENGTH(p_conteudo), 0);
  i     NUMBER := 1;
  j     NUMBER;
  ch    VARCHAR2(1);
  ch2   VARCHAR2(2);
  b     VARCHAR2(1);
  tok   VARCHAR2(32767);
  nivel PLS_INTEGER := 0;
  ns    PLS_INTEGER;
  l_mot VARCHAR2(200);
  -- motivo para o que a leitura dos operadores não interpreta
  FUNCTION carimbo_qq_erro(m VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    RETURN 'conteúdo que a referência não interpreta (' || m || ')';
  END carimbo_qq_erro;
BEGIN
  g_cb_fluxo := p_conteudo;
  g_cb_jan_ini := 0;
  g_cb_jan_tam := 0;
  WHILE i <= n LOOP
    ch := carimbo_c(i);
    IF carimbo_ws_c(ch) THEN
      i := i + 1;
    ELSIF ch = '%' THEN                                   -- comentário
      WHILE i <= n AND carimbo_c(i) NOT IN (CHR(13), CHR(10)) LOOP
        i := i + 1;
      END LOOP;
    ELSIF ch = '(' THEN                                   -- string literal
      ns := 0;
      LOOP
        IF i > n THEN
          RETURN carimbo_qq_erro('string literal sem fim');
        END IF;
        b := carimbo_c(i);
        IF b = '\' THEN
          i := i + 2;
        ELSE
          IF b = '(' THEN
            ns := ns + 1;
          ELSIF b = ')' THEN
            ns := ns - 1;
            IF ns = 0 THEN
              i := i + 1;
              EXIT;
            END IF;
          END IF;
          i := i + 1;
        END IF;
      END LOOP;
    ELSE
      ch2 := ch || carimbo_c(i + 1);
      IF ch2 IN ('<<', '>>') THEN
        i := i + 2;
      ELSIF ch = '<' THEN                                 -- string hexadecimal
        j := DBMS_LOB.INSTR(g_cb_fluxo, carimbo_txt('>'), i, 1);
        IF NVL(j, 0) = 0 THEN
          RETURN carimbo_qq_erro('string hexadecimal inválida');
        END IF;
        FOR k IN i + 1 .. j - 1 LOOP
          b := carimbo_c(k);
          IF NOT (REGEXP_LIKE(b, '^[0-9A-Fa-f]$') OR carimbo_ws_c(b)) THEN
            RETURN carimbo_qq_erro('string hexadecimal inválida');
          END IF;
        END LOOP;
        i := j + 1;
      ELSIF ch IN ('[', ']', '{', '}') THEN
        i := i + 1;
      ELSIF ch IN (')', '>') THEN
        RETURN carimbo_qq_erro('delimitador ' || ch || ' solto');
      ELSE                                                -- nome, número ou operador
        j := i + 1;
        WHILE j <= n AND NOT carimbo_ws_c(carimbo_c(j))
              AND INSTR('()<>[]{}/%', carimbo_c(j)) = 0 LOOP
          j := j + 1;
        END LOOP;
        IF j - i <= 200 THEN
          tok := NULL;
          FOR k IN i .. j - 1 LOOP
            tok := tok || carimbo_c(k);
          END LOOP;
        ELSE
          tok := '/';                                     -- longo: não é operador
        END IF;
        i := j;
        IF ch = '/' OR REGEXP_LIKE(tok, '^[+-]?([0-9]+\.?[0-9]*|\.[0-9]+)$')
           OR tok IN ('true', 'false', 'null') THEN
          NULL;
        ELSIF tok = 'q' THEN
          nivel := nivel + 1;
        ELSIF tok = 'Q' THEN
          nivel := nivel - 1;
          IF nivel < 0 THEN
            RETURN 'Q sem q';
          END IF;
        ELSIF tok = 'BI' THEN
          i := carimbo_fim_inline(i, n, l_mot);
          IF i IS NULL THEN
            RETURN carimbo_qq_erro(l_mot);
          END IF;
        END IF;
      END IF;
    END IF;
  END LOOP;
  RETURN CASE WHEN nivel != 0 THEN 'q sem Q' END;
END carimbo_q_equilibrado;

-- tem_assinatura: pela estrutura -- /Perms no catálogo, /SigFlags com o bit
-- 1, ou campo /FT /Sig (herdável) com /V --, não pelos bytes: procurar
-- /ByteRange no arquivo acusa a palavra num texto e não vê a assinatura
-- dentro de um object stream comprimido.
FUNCTION carimbo_assinado(d IN t_cb_doc) RETURN BOOLEAN IS
  l_cat   t_cb_ents;
  l_af    t_cb_ents;
  l_v     RAW(32767);
  l_pend  tpi;
  l_ft    tv32k;            -- /FT herdado, por posição em l_pend
  l_vist  tbool;
  l_c     t_cb_ents;
  l_f     PLS_INTEGER;
  l_ftc   VARCHAR2(32767);
  l_k     tpi;
  l_np    PLS_INTEGER;
BEGIN
  l_cat := carimbo_entradas(carimbo_obj(d, d.src.root));
  IF carimbo_tem(l_cat, 'Perms') THEN
    RETURN TRUE;
  END IF;
  l_v := carimbo_valor(l_cat, 'AcroForm');
  IF l_v IS NULL THEN
    RETURN FALSE;
  END IF;
  l_af := carimbo_entradas(carimbo_resolve(d, l_v));
  l_v := carimbo_valor(l_af, 'SigFlags');
  IF l_v IS NOT NULL AND BITAND(TRUNC(carimbo_numero(d, l_v)), 1) = 1 THEN
    RETURN TRUE;
  END IF;
  l_v := carimbo_valor(l_af, 'Fields');
  l_pend := carimbo_so_refs(carimbo_resolve(d, NVL(l_v, carimbo_txt('[]'))), '/Fields');
  l_np := l_pend.COUNT;
  -- pilha: o último entra primeiro, como o pop() da referência
  WHILE l_np > 0 LOOP
    l_f := l_pend(l_np);
    l_ftc := CASE WHEN l_ft.EXISTS(l_np) THEN l_ft(l_np) END;
    l_pend.DELETE(l_np);
    l_ft.DELETE(l_np);
    l_np := l_np - 1;
    IF NOT l_vist.EXISTS(l_f) AND l_vist.COUNT <= 10000 THEN
      l_vist(l_f) := TRUE;
      l_c := carimbo_entradas(carimbo_obj(d, l_f));
      l_ftc := NVL(UTL_RAW.CAST_TO_VARCHAR2(carimbo_valor(l_c, 'FT')), l_ftc);
      IF l_ftc = '/Sig' AND carimbo_tem(l_c, 'V') THEN
        RETURN TRUE;
      END IF;
      l_v := carimbo_valor(l_c, 'Kids');
      IF l_v IS NOT NULL THEN
        l_k := carimbo_so_refs(carimbo_resolve(d, l_v), '/Kids');
        FOR i IN 1 .. l_k.COUNT LOOP
          l_np := l_np + 1;
          l_pend(l_np) := l_k(i);
          l_ft(l_np) := l_ftc;
        END LOOP;
      END IF;
    END IF;
  END LOOP;
  RETURN FALSE;
END carimbo_assinado;

-- -----------------------------------------------------------------------------
-- Opções (p_options), /Params e representação canônica
-- -----------------------------------------------------------------------------
FUNCTION carimbo_data_valida(p IN VARCHAR2, p_ms IN BOOLEAN DEFAULT FALSE) RETURN BOOLEAN IS
  l_d DATE;
BEGIN
  -- formato 1: AAAA-MM-DDTHH:MI:SSZ; formato 2: com milissegundos, .sssZ
  IF p IS NULL OR NOT REGEXP_LIKE(p, '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}'
                                     || CASE WHEN p_ms THEN '\.[0-9]{3}Z$' ELSE 'Z$' END) THEN
    RETURN FALSE;
  END IF;
  l_d := TO_DATE(SUBSTR(p, 1, 19), 'FXYYYY-MM-DD"T"HH24:MI:SS');
  RETURN TRUE;
EXCEPTION
  WHEN OTHERS THEN
    RETURN FALSE;
END carimbo_data_valida;

-- `opcoes`: p_options -> t_cb_opc. Recusa (-20901) propriedade desconhecida --
-- inclusive objeto vazio --, tipo errado, valor fora do domínio. Os números
-- saem daqui já arredondados por ROUND(x, 2): desenho, /Params e canônica
-- usam o mesmo valor. Não depende das conversões do JSON_OBJECT_T, que
-- conforme o tratamento de erro convertem ou devolvem nulo em silêncio: o
-- tipo é conferido antes de cada get.
FUNCTION carimbo_opcoes(p IN JSON_OBJECT_T) RETURN t_cb_opc IS
  o       t_cb_opc;
  l_ks    JSON_KEY_LIST;
  l_sks   JSON_KEY_LIST;
  l_e     JSON_ELEMENT_T;
  l_se    JSON_ELEMENT_T;
  l_sub   JSON_OBJECT_T;
  l_tem_x BOOLEAN := FALSE;
  l_tem_y BOOLEAN := FALSE;
  l_unid  VARCHAR2(4000);
  l_tem_u BOOLEAN := FALSE;

  -- recusa com -20901, dizendo qual opção
  PROCEDURE carimbo_op_recusa(p_msg IN VARCHAR2) IS
  BEGIN
    RAISE_APPLICATION_ERROR(-20901, 'p_options: ' || p_msg || ' / invalid p_options.');
  END carimbo_op_recusa;

  -- número do JSON, já arredondado a duas casas
  FUNCTION carimbo_op_num(p_obj IN JSON_OBJECT_T, p_k IN VARCHAR2, p_nome IN VARCHAR2) RETURN NUMBER IS
  BEGIN
    IF NOT p_obj.get(p_k).is_number THEN
      carimbo_op_recusa(p_nome || ' deveria ser número');
    END IF;
    RETURN ROUND(p_obj.get_number(p_k), 2);
  END carimbo_op_num;

  -- booleano do JSON, com o tipo conferido antes
  FUNCTION carimbo_op_bool(p_obj IN JSON_OBJECT_T, p_k IN VARCHAR2, p_nome IN VARCHAR2) RETURN BOOLEAN IS
  BEGIN
    IF NOT p_obj.get(p_k).is_boolean THEN
      carimbo_op_recusa(p_nome || ' com tipo errado');
    END IF;
    RETURN p_obj.get_boolean(p_k);
  END carimbo_op_bool;

  -- texto do JSON, com o tipo conferido antes
  FUNCTION carimbo_op_txt(p_obj IN JSON_OBJECT_T, p_k IN VARCHAR2, p_nome IN VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    IF NOT p_obj.get(p_k).is_string THEN
      carimbo_op_recusa(p_nome || ' com tipo errado');
    END IF;
    RETURN p_obj.get_string(p_k);
  END carimbo_op_txt;

  -- uma opção-folha: confere o nome e guarda o valor
  PROCEDURE carimbo_op_folha(p_obj IN JSON_OBJECT_T, p_k IN VARCHAR2, p_nome IN VARCHAR2) IS
  BEGIN
    CASE p_nome
      WHEN 'placement'                 THEN o.placement   := carimbo_op_txt(p_obj, p_k, p_nome);
      WHEN 'appearance.layout'         THEN o.layout      := carimbo_op_txt(p_obj, p_k, p_nome);
      WHEN 'appearance.language'       THEN o.idioma      := carimbo_op_txt(p_obj, p_k, p_nome); o.tem_idioma := TRUE;
      WHEN 'date'                      THEN o.data        := carimbo_op_txt(p_obj, p_k, p_nome);
      WHEN 'appearance.title'          THEN o.titulo      := carimbo_op_txt(p_obj, p_k, p_nome); o.tem_titulo := TRUE;
      WHEN 'appearance.font'           THEN o.fonte       := carimbo_op_txt(p_obj, p_k, p_nome);
      WHEN 'appearance.font_size'      THEN o.corpo       := carimbo_op_num(p_obj, p_k, p_nome);
      WHEN 'appearance.show_date'      THEN o.mostra_data := carimbo_op_bool(p_obj, p_k, p_nome);
      WHEN 'appearance.show_size'      THEN o.mostra_tam  := carimbo_op_bool(p_obj, p_k, p_nome); o.tem_tam := TRUE;
      WHEN 'appearance.show_full_hash' THEN o.hash_todo   := carimbo_op_bool(p_obj, p_k, p_nome); o.tem_hash := TRUE;
      WHEN 'appearance.border'         THEN o.borda       := carimbo_op_bool(p_obj, p_k, p_nome); o.tem_borda := TRUE;
      WHEN 'qr.enabled'                THEN o.qr          := carimbo_op_bool(p_obj, p_k, p_nome); o.tem_qr := TRUE;
      WHEN 'qr.size'                   THEN o.qr_tam      := carimbo_op_num(p_obj, p_k, p_nome); o.tem_qrtam := TRUE;
      WHEN 'qr.url'                    THEN o.qr_url      := carimbo_op_txt(p_obj, p_k, p_nome); o.tem_qrurl := TRUE;
      WHEN 'position.x'                THEN o.pos_x := carimbo_op_num(p_obj, p_k, p_nome); l_tem_x := TRUE;
      WHEN 'position.y'                THEN o.pos_y := carimbo_op_num(p_obj, p_k, p_nome); l_tem_y := TRUE;
      WHEN 'position.unit'             THEN l_unid  := carimbo_op_txt(p_obj, p_k, p_nome);  l_tem_u := TRUE;
      ELSE carimbo_op_recusa('opção desconhecida: ' || p_nome);
    END CASE;
  END carimbo_op_folha;
BEGIN
  IF p IS NOT NULL THEN
    l_ks := p.get_keys;
    FOR i IN 1 .. NVL(l_ks.COUNT, 0) LOOP
      l_e := p.get(l_ks(i));
      IF l_e.is_object THEN
        -- só os três grupos são objetos; vazio ou não, outro nome é desconhecido
        IF l_ks(i) NOT IN ('appearance', 'qr', 'position') THEN
          carimbo_op_recusa('opção desconhecida: ' || l_ks(i));
        END IF;
        l_sub := TREAT(l_e AS JSON_OBJECT_T);
        l_sks := l_sub.get_keys;
        FOR j IN 1 .. NVL(l_sks.COUNT, 0) LOOP
          l_se := l_sub.get(l_sks(j));
          IF l_se.is_object THEN
            carimbo_op_recusa('opção desconhecida: ' || l_ks(i) || '.' || l_sks(j));
          END IF;
          carimbo_op_folha(l_sub, l_sks(j), l_ks(i) || '.' || l_sks(j));
        END LOOP;
      ELSE
        carimbo_op_folha(p, l_ks(i), l_ks(i));
      END IF;
    END LOOP;
  END IF;
  IF o.placement NOT IN ('last_page', 'new_page') THEN
    carimbo_op_recusa('placement deve ser last_page ou new_page');
  END IF;
  IF o.layout IS NOT NULL THEN
    -- formato 2: o nível visual decide quadro e QR; o explícito que o
    -- contradiz é recusado, nunca corrigido em silêncio
    IF o.layout NOT IN ('minimal', 'compact', 'complete') THEN
      carimbo_op_recusa('appearance.layout deve ser minimal, compact ou complete');
    END IF;
    IF o.tem_borda AND o.borda != (o.layout != 'minimal') THEN
      carimbo_op_recusa('appearance.border contradiz o layout ' || o.layout);
    END IF;
    IF o.tem_qr AND o.qr != (o.layout = 'complete') THEN
      carimbo_op_recusa('qr.enabled contradiz o layout ' || o.layout);
    END IF;
    IF o.layout != 'complete' AND (o.tem_qrurl OR o.tem_qrtam) THEN
      carimbo_op_recusa('o layout ' || o.layout || ' não tem QR Code');
    END IF;
    IF o.layout = 'minimal' AND o.tem_titulo THEN
      carimbo_op_recusa('o layout minimal não tem título');
    END IF;
    o.borda := o.layout != 'minimal';
    o.qr := o.layout = 'complete';
    IF NOT o.tem_idioma THEN
      o.idioma := 'pt-BR';
    END IF;
    IF o.idioma IS NULL OR o.idioma NOT IN ('pt-BR', 'en') THEN
      carimbo_op_recusa('appearance.language deve ser pt-BR ou en');
    END IF;
    IF NOT o.tem_titulo THEN
      o.titulo := CASE o.idioma WHEN 'en' THEN 'Integrity stamp' ELSE 'Carimbo de integridade' END;
    END IF;
    IF NOT o.tem_hash THEN
      o.hash_todo := TRUE;                       -- o SHA-256 inteiro: é o que se confere
    END IF;
    IF NOT o.tem_tam THEN
      o.mostra_tam := FALSE;                     -- o padrão é a data
    END IF;
  ELSIF o.tem_idioma THEN
    carimbo_op_recusa('appearance.language só existe com appearance.layout');
  END IF;
  IF carimbo_winansi(o.titulo) IS NULL AND o.titulo IS NOT NULL THEN
    NULL;                                        -- carimbo_winansi recusa com -20901
  END IF;
  IF o.fonte != 'Helvetica' THEN
    carimbo_op_recusa('o formato 1 só tem a Helvetica');
  END IF;
  IF o.corpo NOT BETWEEN 4 AND 24 THEN
    carimbo_op_recusa('font_size fora de 4..24');
  END IF;
  IF o.qr_tam NOT BETWEEN 10 AND 100 THEN
    carimbo_op_recusa('qr.size fora de 10..100 mm');
  END IF;
  IF l_tem_x OR l_tem_y OR l_tem_u THEN
    IF l_tem_u AND NVL(l_unid, '-') != 'mm' THEN
      carimbo_op_recusa('position.unit só aceita mm');
    END IF;
    IF NOT (l_tem_x AND l_tem_y) THEN
      carimbo_op_recusa('position exige x e y');
    END IF;
    o.tem_pos := TRUE;
    IF o.pos_x < 0 OR o.pos_y < 0 THEN
      carimbo_op_recusa('position fora da página');
    END IF;
  END IF;
  IF o.data IS NOT NULL THEN
    IF o.layout IS NOT NULL THEN
      -- formato 2: milissegundos; sem eles, .000; mais casas, recusa
      IF REGEXP_LIKE(o.data, '^.{19}Z$') THEN
        o.data := SUBSTR(o.data, 1, 19) || '.000Z';
      END IF;
      IF NOT carimbo_data_valida(o.data, TRUE) THEN
        carimbo_op_recusa('date deve ser AAAA-MM-DDTHH:MI:SSZ ou AAAA-MM-DDTHH:MI:SS.sssZ');
      END IF;
    ELSIF NOT carimbo_data_valida(o.data) THEN
      carimbo_op_recusa('date deve ser uma data válida AAAA-MM-DDTHH:MI:SSZ');
    END IF;
  END IF;
  RETURN o;
END carimbo_opcoes;

-- carimbo_formato: 1 sem appearance.layout (congelado), 2 com ele
FUNCTION carimbo_formato(o IN t_cb_opc) RETURN PLS_INTEGER IS
BEGIN
  RETURN CASE WHEN o.layout IS NULL THEN 1 ELSE 2 END;
END carimbo_formato;

-- Os parâmetros efetivos, na ordem alfabética do /Params e da canônica.
-- p_canonico TRUE: texto cru (canônica); FALSE: valor PDF (/Params).
PROCEDURE carimbo_params(o IN t_cb_opc, o_nomes OUT tv32k, o_txt OUT tv32k,
                         o_pdf OUT t_cb_raws) IS
  n PLS_INTEGER := 0;
  -- acrescenta um parâmetro: nome, texto da canônica e valor do /Params
  PROCEDURE carimbo_pr_poe(p_nome VARCHAR2, p_txt VARCHAR2, p_pdf RAW) IS
  BEGIN
    n := n + 1;
    o_nomes(n) := p_nome; o_txt(n) := p_txt; o_pdf(n) := p_pdf;
  END carimbo_pr_poe;
  -- booleano como o JSON o escreve
  FUNCTION carimbo_pr_b(p BOOLEAN) RETURN VARCHAR2 IS
  BEGIN
    RETURN CASE WHEN p THEN 'true' ELSE 'false' END;
  END carimbo_pr_b;
BEGIN
  carimbo_pr_poe('appearance.border',         carimbo_pr_b(o.borda),       carimbo_txt(carimbo_pr_b(o.borda)));
  carimbo_pr_poe('appearance.font',           o.fonte,          carimbo_literal(o.fonte));
  carimbo_pr_poe('appearance.font_size',      carimbo_num(o.corpo), carimbo_txt(carimbo_num(o.corpo)));
  IF o.layout IS NOT NULL THEN                   -- formato 2
    carimbo_pr_poe('appearance.language',     o.idioma,         carimbo_literal(o.idioma));
    carimbo_pr_poe('appearance.layout',       o.layout,         carimbo_literal(o.layout));
  END IF;
  carimbo_pr_poe('appearance.show_date',      carimbo_pr_b(o.mostra_data), carimbo_txt(carimbo_pr_b(o.mostra_data)));
  carimbo_pr_poe('appearance.show_full_hash', carimbo_pr_b(o.hash_todo),   carimbo_txt(carimbo_pr_b(o.hash_todo)));
  carimbo_pr_poe('appearance.show_size',      carimbo_pr_b(o.mostra_tam),  carimbo_txt(carimbo_pr_b(o.mostra_tam)));
  IF NVL(o.layout, '-') != 'minimal' THEN        -- o minimal não tem título
    carimbo_pr_poe('appearance.title',        o.titulo,         carimbo_literal(o.titulo));
  END IF;
  carimbo_pr_poe('placement',                 o.placement,      carimbo_literal(o.placement));
  IF o.tem_pos THEN
    carimbo_pr_poe('position.x', carimbo_num(o.pos_x), carimbo_txt(carimbo_num(o.pos_x)));
    carimbo_pr_poe('position.y', carimbo_num(o.pos_y), carimbo_txt(carimbo_num(o.pos_y)));
  END IF;
  carimbo_pr_poe('qr.enabled',                carimbo_pr_b(o.qr),          carimbo_txt(carimbo_pr_b(o.qr)));
  IF NVL(o.layout, 'complete') = 'complete' THEN -- sem QR, sem tamanho de QR
    carimbo_pr_poe('qr.size',                 carimbo_num(o.qr_tam), carimbo_txt(carimbo_num(o.qr_tam)));
  END IF;
  IF o.qr_url IS NOT NULL THEN
    carimbo_pr_poe('qr.url', o.qr_url, carimbo_literal(o.qr_url));
  END IF;
END carimbo_params;

-- o dicionário /Params, a partir das opções
FUNCTION carimbo_params_pdf(o IN t_cb_opc) RETURN RAW IS
  l_n tv32k; l_t tv32k; l_p t_cb_raws;
  l_e t_cb_ents;
BEGIN
  carimbo_params(o, l_n, l_t, l_p);
  FOR i IN 1 .. l_n.COUNT LOOP
    carimbo_troca(l_e, carimbo_txt(l_n(i)), l_p(i));
  END LOOP;
  RETURN carimbo_dicionario(l_e);
END carimbo_params_pdf;

-- `canonica`: cada campo como nome:tamanho:valor, o tamanho em bytes UTF-8 --
-- convertidos explicitamente, para não depender do charset do banco.
FUNCTION carimbo_canonica(p_tam IN NUMBER, p_hash IN VARCHAR2, p_data IN VARCHAR2,
                          o IN t_cb_opc) RETURN RAW IS
  l_n tv32k; l_t tv32k; l_p t_cb_raws;
  l_out RAW(32767);
  -- um campo nome:tamanho:valor, com o tamanho em bytes UTF-8
  PROCEDURE carimbo_cn_campo(p_nome VARCHAR2, p_val VARCHAR2) IS
    l_b RAW(32767) := UTL_I18N.STRING_TO_RAW(p_val, 'AL32UTF8');
  BEGIN
    l_out := UTL_RAW.CONCAT(l_out, carimbo_txt(p_nome || ':'
               || TO_CHAR(NVL(UTL_RAW.LENGTH(l_b), 0)) || ':'), l_b);
  END carimbo_cn_campo;
BEGIN
  carimbo_cn_campo('V', TO_CHAR(carimbo_formato(o)));
  carimbo_cn_campo('Alg', 'HMAC-SHA256');
  carimbo_cn_campo('Len', TO_CHAR(p_tam));
  carimbo_cn_campo('Hash', p_hash);
  carimbo_cn_campo('Date', p_data);
  carimbo_params(o, l_n, l_t, l_p);
  FOR i IN 1 .. l_n.COUNT LOOP
    carimbo_cn_campo(l_n(i), l_t(i));
  END LOOP;
  RETURN l_out;
END carimbo_canonica;

-- -----------------------------------------------------------------------------
-- O desenho do carimbo, no formato 1
-- -----------------------------------------------------------------------------
FUNCTION carimbo_largura(p IN VARCHAR2, p_corpo IN NUMBER, p_fam IN VARCHAR2 DEFAULT 'n')
  RETURN NUMBER IS
  l_dig  VARCHAR2(1100);
  l_soma NUMBER := 0;
  l_b    PLS_INTEGER;
  l_base PLS_INTEGER := CASE p_fam WHEN 'b' THEN 256 WHEN 'c' THEN 512 ELSE 0 END;
BEGIN
  -- três tabelas numa só, pelo byte WinAnsi: Helvetica (0), Helvetica-Bold
  -- (256) e Courier (512) -- a Courier-Bold tem a mesma largura nominal, 600
  IF g_cb_larg.COUNT = 0 THEN
    FOR f IN 0 .. 2 LOOP
      l_dig := p_digitos_da_familia(CASE f WHEN 0 THEN 'Helvetica' WHEN 1 THEN 'Helveticab'
                                           ELSE 'Courier' END);
      FOR i IN 0 .. 255 LOOP
        g_cb_larg(f * 256 + i) := TO_NUMBER(SUBSTR(l_dig, i * 4 + 1, 4));
      END LOOP;
    END LOOP;
  END IF;
  FOR i IN 1 .. NVL(LENGTH(p), 0) LOOP
    l_b := p_winansi_byte(SUBSTR(p, i, 1));
    l_soma := l_soma + g_cb_larg(l_base + l_b);
  END LOOP;
  RETURN l_soma * p_corpo / 1000;
END carimbo_largura;

-- acrescenta texto ASCII à saída
PROCEDURE carimbo_app(p_out IN OUT NOCOPY BLOB, p_txt IN VARCHAR2) IS
BEGIN
  pdf_app(p_out, p_txt);
END carimbo_app;

-- acrescenta bytes à saída
PROCEDURE carimbo_app_raw(p_out IN OUT NOCOPY BLOB, p_raw IN RAW) IS
BEGIN
  IF p_raw IS NOT NULL THEN
    DBMS_LOB.WRITEAPPEND(p_out, UTL_RAW.LENGTH(p_raw), p_raw);
  END IF;
END carimbo_app_raw;

-- desenho: o fluxo de conteúdo do carimbo. Toda conta em NUMBER (decimal,
-- como o Decimal da referência), arredondada só na escrita.
FUNCTION carimbo_desenho(o IN t_cb_opc, p_nivel IN VARCHAR2, p_hash IN VARCHAR2,
                         p_tam IN NUMBER, p_data IN VARCHAR2,
                         p_lv IN NUMBER, p_av IN NUMBER,
                         p_m1 IN NUMBER, p_m2 IN NUMBER, p_m3 IN NUMBER,
                         p_m4 IN NUMBER, p_m5 IN NUMBER, p_m6 IN NUMBER,
                         p_fonte IN VARCHAR2, p_fonte_b IN VARCHAR2 DEFAULT NULL,
                         p_fonte_c IN VARCHAR2 DEFAULT NULL) RETURN BLOB IS
  co_mm   CONSTANT NUMBER := 72 / 25.4;
  l_out   BLOB;
  -- cada linha tem até três segmentos (texto, fonte): 'n' Helvetica, 'b'
  -- Helvetica-Bold (título do formato 2), 'c' Courier-Bold (hash do formato 2)
  TYPE t_seg IS TABLE OF VARCHAR2(4000) INDEX BY PLS_INTEGER;
  l_t1 t_seg; l_f1 t_seg; l_t2 t_seg; l_f2 t_seg; l_t3 t_seg; l_f3 t_seg;
  l_nl    PLS_INTEGER := 0;
  l_corpo NUMBER := o.corpo;
  l_entre NUMBER;
  l_pad   NUMBER := 2 * co_mm;
  l_ltxt  NUMBER := 0;
  l_atxt  NUMBER;
  l_qr    NUMBER := 0;
  l_larg  NUMBER;
  l_alt   NUMBER;
  l_s     NUMBER;
  l_topo  NUMBER;
  l_base  NUMBER;
  l_y     NUMBER;
  l_h     VARCHAR2(200);
  l_meta  VARCHAR2(200);
  l_ponto VARCHAR2(10) := TO_CHAR(UNISTR('\00B7'));
  l_sep   VARCHAR2(20) := ' ' || TO_CHAR(UNISTR('\2022')) || ' ';
  l_alg   VARCHAR2(20);
  l_op    VARCHAR2(32767);
  l_mat   PL_FPDF_UTIL.tqr;
  l_n     PLS_INTEGER;
  l_ver   PLS_INTEGER;
  l_mask  PLS_INTEGER;
  l_mod   NUMBER;
  l_x0    NUMBER;
  l_y0    NUMBER;
  l_c     PLS_INTEGER;
  l_c0    PLS_INTEGER;
  -- quatro números do formato 1, separados por espaço
  FUNCTION carimbo_ds_nums(a NUMBER, b NUMBER, c NUMBER, d NUMBER) RETURN VARCHAR2 IS
  BEGIN
    RETURN carimbo_num(a) || ' ' || carimbo_num(b) || ' ' || carimbo_num(c) || ' '
        || carimbo_num(d);
  END carimbo_ds_nums;
  -- acrescenta uma linha de até três segmentos
  PROCEDURE carimbo_ds_linha(a VARCHAR2, fa VARCHAR2, b VARCHAR2 DEFAULT NULL,
                             fb VARCHAR2 DEFAULT NULL, c VARCHAR2 DEFAULT NULL,
                             fc VARCHAR2 DEFAULT NULL) IS
  BEGIN
    l_nl := l_nl + 1;
    l_t1(l_nl) := a; l_f1(l_nl) := fa; l_t2(l_nl) := b; l_f2(l_nl) := fb;
    l_t3(l_nl) := c; l_f3(l_nl) := fc;
  END carimbo_ds_linha;
  -- o nome do recurso da fonte de um segmento
  FUNCTION carimbo_ds_fonte(f VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    RETURN CASE f WHEN 'b' THEN p_fonte_b WHEN 'c' THEN p_fonte_c ELSE p_fonte END;
  END carimbo_ds_fonte;
BEGIN
  l_entre := l_corpo * 1.25;
  l_h := CASE WHEN o.hash_todo THEN p_hash
              ELSE SUBSTR(p_hash, 1, 8) || TO_CHAR(UNISTR('\2026')) || SUBSTR(p_hash, -8) END;
  IF o.layout IS NULL THEN
    -- formato 1, congelado
    carimbo_ds_linha(o.titulo, 'n');
    carimbo_ds_linha(CASE WHEN p_nivel = 'A' THEN 'SHA-256 '
                          ELSE 'HMAC-SHA256 ' || l_ponto || ' SHA-256 ' END || l_h, 'n');
    IF o.mostra_tam THEN
      l_meta := TO_CHAR(p_tam) || ' bytes';
    END IF;
    IF o.mostra_data THEN
      l_meta := l_meta || CASE WHEN l_meta IS NOT NULL THEN ' ' || l_ponto || ' ' END
                || SUBSTR(p_data, 1, 10) || ' ' || SUBSTR(p_data, 12, 5) || ' UTC';
    END IF;
    IF l_meta IS NOT NULL THEN
      carimbo_ds_linha(l_meta, 'n');
    END IF;
  ELSE
    -- formato 2: hash em maiúsculas e Courier-Bold, data com milissegundos,
    -- rótulos no idioma
    l_h := UPPER(l_h);
    l_alg := CASE WHEN p_nivel = 'A' THEN 'SHA-256' ELSE 'HMAC-SHA256' END;
    IF o.mostra_data THEN
      l_meta := SUBSTR(p_data, 1, 10) || ' ' || SUBSTR(p_data, 12, 12) || ' UTC';
    END IF;
    IF o.mostra_tam THEN
      l_meta := l_meta || CASE WHEN l_meta IS NOT NULL THEN l_sep END || TO_CHAR(p_tam) || ' bytes';
    END IF;
    IF o.layout = 'minimal' THEN
      carimbo_ds_linha(CASE WHEN p_nivel = 'B' THEN l_alg || l_sep END || 'SHA-256: ', 'n',
                       l_h, 'c',
                       CASE WHEN l_meta IS NOT NULL THEN l_sep || l_meta END,
                       CASE WHEN l_meta IS NOT NULL THEN 'n' END);
    ELSE
      IF o.layout = 'compact' THEN
        carimbo_ds_linha(o.titulo || CASE WHEN p_nivel = 'B' THEN l_sep || l_alg END, 'b');
      ELSE
        carimbo_ds_linha(o.titulo, 'b');
        carimbo_ds_linha(CASE o.idioma WHEN 'en' THEN 'Algorithm: ' ELSE 'Algoritmo: ' END
                         || l_alg, 'n');
      END IF;
      carimbo_ds_linha('SHA-256: ', 'n', l_h, 'c');
      IF l_meta IS NOT NULL THEN
        carimbo_ds_linha(CASE WHEN o.mostra_data THEN
                           CASE o.idioma WHEN 'en' THEN 'Issued at: ' ELSE 'Emitido em: ' END
                         END || l_meta, 'n');
      END IF;
    END IF;
  END IF;
  FOR i IN 1 .. l_nl LOOP
    l_ltxt := GREATEST(l_ltxt, carimbo_largura(l_t1(i), l_corpo, l_f1(i))
                               + NVL(carimbo_largura(l_t2(i), l_corpo, NVL(l_f2(i), 'n')), 0)
                               + NVL(carimbo_largura(l_t3(i), l_corpo, NVL(l_f3(i), 'n')), 0));
  END LOOP;
  l_atxt := l_entre * (l_nl - 1) + l_corpo;
  IF o.qr THEN
    l_qr := o.qr_tam * co_mm;
  END IF;
  l_larg := l_pad + l_ltxt + l_pad + CASE WHEN l_qr != 0 THEN l_qr + l_pad ELSE 0 END;
  l_alt  := GREATEST(l_atxt, l_qr) + 2 * l_pad;
  IF o.tem_pos THEN
    l_s := o.pos_x * co_mm;
    l_topo := p_av - o.pos_y * co_mm;
  ELSE
    l_s := 10 * co_mm;
    l_topo := 10 * co_mm + l_alt;
  END IF;
  l_base := l_topo - l_alt;
  -- sem detecção de área livre: o espaço é de quem gera o documento, mas um
  -- carimbo que sai da área visível é configuração inválida
  IF l_s < 0 OR l_base < 0 OR l_s + l_larg > p_lv OR l_topo > p_av THEN
    RAISE_APPLICATION_ERROR(-20901, 'O carimbo (' || carimbo_num(l_larg) || ' x '
      || carimbo_num(l_alt) || ' pt em ' || carimbo_num(l_s) || ', ' || carimbo_num(l_base)
      || ') não cabe na área visível (' || carimbo_num(p_lv) || ' x ' || carimbo_num(p_av)
      || ' pt). / The stamp does not fit in the visible area.');
  END IF;

  DBMS_LOB.CREATETEMPORARY(l_out, TRUE);
  carimbo_app(l_out, 'q' || CHR(10)
    || carimbo_num(p_m1) || ' ' || carimbo_num(p_m2) || ' ' || carimbo_num(p_m3) || ' '
    || carimbo_num(p_m4) || ' ' || carimbo_num(p_m5) || ' ' || carimbo_num(p_m6) || ' cm'
    || CHR(10) || '0 g 0 G');
  IF o.borda THEN
    carimbo_app(l_out, CHR(10) || '0.5 w ' || carimbo_ds_nums(l_s, l_base, l_larg, l_alt) || ' re S');
  END IF;
  l_y := l_topo - l_pad - l_corpo;
  IF o.layout IS NOT NULL THEN
    -- formato 2: texto e QR centrados entre si na altura do quadro
    l_y := l_y - (l_alt - 2 * l_pad - l_atxt) / 2;
  END IF;
  FOR i IN 1 .. l_nl LOOP
    IF o.layout IS NULL THEN
      -- formato 1, congelado
      carimbo_app(l_out, CHR(10) || 'BT /' || p_fonte || ' ' || carimbo_num(l_corpo) || ' Tf '
        || carimbo_num(l_s + l_pad) || ' ' || carimbo_num(l_y) || ' Td ('
        || carimbo_winansi(l_t1(i)) || ') Tj ET');
    ELSE
      -- formato 2: os segmentos num objeto de texto só, trocando a fonte com
      -- Tf; cada segmento continua de onde o anterior parou, e o hash fica
      -- contíguo, selecionável
      l_op := 'BT /' || carimbo_ds_fonte(l_f1(i)) || ' ' || carimbo_num(l_corpo) || ' Tf '
              || carimbo_num(l_s + l_pad) || ' ' || carimbo_num(l_y) || ' Td ('
              || carimbo_winansi(l_t1(i)) || ') Tj';
      IF l_t2(i) IS NOT NULL THEN
        l_op := l_op || ' /' || carimbo_ds_fonte(l_f2(i)) || ' ' || carimbo_num(l_corpo)
                || ' Tf (' || carimbo_winansi(l_t2(i)) || ') Tj';
      END IF;
      IF l_t3(i) IS NOT NULL THEN
        l_op := l_op || ' /' || carimbo_ds_fonte(l_f3(i)) || ' ' || carimbo_num(l_corpo)
                || ' Tf (' || carimbo_winansi(l_t3(i)) || ') Tj';
      END IF;
      carimbo_app(l_out, CHR(10) || l_op || ' ET');
    END IF;
    l_y := l_y - l_entre;
  END LOOP;
  IF l_qr != 0 THEN
    PL_FPDF_UTIL.qr_matriz(REPLACE(NVL(o.qr_url, '{hash}'), '{hash}', p_hash), 'M',
                           l_mat, l_n, l_ver, l_mask);
    l_mod := l_qr / (l_n + 8);
    l_x0 := l_s + l_larg - l_pad - l_qr + 4 * l_mod;
    l_y0 := l_base + l_pad + 4 * l_mod;
    IF o.layout IS NOT NULL THEN
      l_y0 := l_y0 + (l_alt - 2 * l_pad - l_qr) / 2;
    END IF;
    FOR r IN 0 .. l_n - 1 LOOP
      l_c := 0;
      WHILE l_c < l_n LOOP
        IF l_mat(r * l_n + l_c) = 1 THEN
          l_c0 := l_c;
          WHILE l_c < l_n AND l_mat(r * l_n + l_c) = 1 LOOP
            l_c := l_c + 1;
          END LOOP;
          carimbo_app(l_out, CHR(10) || carimbo_ds_nums(l_x0 + l_c0 * l_mod, l_y0 + (l_n - 1 - r) * l_mod,
                                            (l_c - l_c0) * l_mod, l_mod) || ' re');
        ELSE
          l_c := l_c + 1;
        END IF;
      END LOOP;
    END LOOP;
    carimbo_app(l_out, CHR(10) || 'f');
  END IF;
  carimbo_app(l_out, CHR(10) || 'Q' || CHR(10));
  RETURN l_out;
END carimbo_desenho;

-- matriz_visivel: cm que leva o sistema da página como o leitor a vê para o
-- espaço do usuário, e o tamanho visível
PROCEDURE carimbo_matriz(p_x0 IN NUMBER, p_y0 IN NUMBER, p_x1 IN NUMBER, p_y1 IN NUMBER,
                         p_rot IN NUMBER,
                         o_m1 OUT NUMBER, o_m2 OUT NUMBER, o_m3 OUT NUMBER,
                         o_m4 OUT NUMBER, o_m5 OUT NUMBER, o_m6 OUT NUMBER,
                         o_lv OUT NUMBER, o_av OUT NUMBER) IS
  l_r NUMBER := MOD(MOD(p_rot, 360) + 360, 360);     -- o % do Python: sempre positivo
BEGIN
  IF l_r = 90 THEN
    o_m1 := 0; o_m2 := 1; o_m3 := -1; o_m4 := 0; o_m5 := p_x1; o_m6 := p_y0;
    o_lv := p_y1 - p_y0; o_av := p_x1 - p_x0;
  ELSIF l_r = 180 THEN
    o_m1 := -1; o_m2 := 0; o_m3 := 0; o_m4 := -1; o_m5 := p_x1; o_m6 := p_y1;
    o_lv := p_x1 - p_x0; o_av := p_y1 - p_y0;
  ELSIF l_r = 270 THEN
    o_m1 := 0; o_m2 := -1; o_m3 := 1; o_m4 := 0; o_m5 := p_x0; o_m6 := p_y1;
    o_lv := p_y1 - p_y0; o_av := p_x1 - p_x0;
  ELSE
    o_m1 := 1; o_m2 := 0; o_m3 := 0; o_m4 := 1; o_m5 := p_x0; o_m6 := p_y0;
    o_lv := p_x1 - p_x0; o_av := p_y1 - p_y0;
  END IF;
END carimbo_matriz;

-- fluxo pequeno, de texto, sem filtro: os q e Q que envolvem a página
FUNCTION carimbo_stream_txt(p_corpo IN VARCHAR2) RETURN RAW IS
BEGIN
  RETURN carimbo_txt('<</Length ' || LENGTH(p_corpo) || '>>stream' || CHR(10)
                     || p_corpo || CHR(10) || 'endstream');
END carimbo_stream_txt;

-- carimbo_revisao: os bytes da revisão do carimbo -- o revisao() da
-- referência. Determinística: mesmo original, opções, data e chave dão os
-- mesmos bytes, que é o que a verificação reconstrói e compara.
FUNCTION carimbo_revisao(p_pdf IN BLOB, d IN t_cb_doc, o IN t_cb_opc, p_nivel IN VARCHAR2,
                         p_hash IN VARCHAR2, p_mac IN VARCHAR2, p_data IN VARCHAR2)
  RETURN BLOB IS
  co_fonte CONSTANT VARCHAR2(80) :=
    '<</Type/Font/Subtype/Type1/BaseFont/Helvetica/Encoding/WinAnsiEncoding>>';
  l_tr     t_cb_ents := d.secs(1).trailer;
  l_cat    t_cb_ents;
  l_raiz   PLS_INTEGER;
  l_pag    PLS_INTEGER;
  l_ents   t_cb_ents;
  l_h      t_cb_ents;
  l_size   NUMBER;
  l_prox   NUMBER;
  n_q      NUMBER; n_qq NUMBER; n_stamp NUMBER; n_font NUMBER; n_dic NUMBER; n_pag NUMBER;
  n_fontb  NUMBER; n_fontc NUMBER;     -- formato 2: Helvetica-Bold e Courier-Bold
  l_nome_b VARCHAR2(100);
  l_nome_c VARCHAR2(100);
  l_dic    t_cb_ents;
  l_objs   t_cb_raws;                 -- id -> corpo (menos o fluxo do carimbo)
  l_desen  BLOB;
  l_x0 NUMBER; l_y0 NUMBER; l_x1 NUMBER; l_y1 NUMBER;
  m1 NUMBER; m2 NUMBER; m3 NUMBER; m4 NUMBER; m5 NUMBER; m6 NUMBER; l_lv NUMBER; l_av NUMBER;
  l_v      RAW(32767);
  l_k      tpi;
  l_txt    VARCHAR2(32767);
  l_res    t_cb_ents;
  l_fe     t_cb_ents;
  l_nome   VARCHAR2(100);
  l_i      PLS_INTEGER;
  l_usado  BOOLEAN;
  l_oids   tpi;
  l_rot    NUMBER;
  l_prob   VARCHAR2(4000);
  l_cont   BLOB;
  l_out    BLOB;
  l_offs   tpi;
  l_ord    tpi;
  l_oid    PLS_INTEGER;
  l_tam    NUMBER := d.tam;
  l_pos_x  NUMBER;
  l_g      PLS_INTEGER;
  l_ini    PLS_INTEGER;
  l_hexs   VARCHAR2(32767);
  l_xs     BLOB;
  l_index  VARCHAR2(32767);
  l_trs    t_cb_ents;
  l_ult    RAW(1);
  l_vazio  t_cb_ents;
  TYPE t_ch IS TABLE OF VARCHAR2(20) INDEX BY PLS_INTEGER;
  l_ch     t_ch;

  -- valor herdado pela página
  FUNCTION carimbo_rv_hv(p_nome VARCHAR2) RETURN RAW IS
  BEGIN
    RETURN carimbo_valor(l_h, p_nome);
  END carimbo_rv_hv;

  -- o primeiro nome livre a partir de p_base (p_base, p_base1, p_base2...),
  -- entre os nomes de fonte da página, com os #xx desfeitos
  FUNCTION carimbo_rv_livre(p_base VARCHAR2) RETURN VARCHAR2 IS
    l_cand  VARCHAR2(100) := p_base;
    l_k     PLS_INTEGER := 0;
    l_achou BOOLEAN;
  BEGIN
    LOOP
      l_achou := FALSE;
      FOR j IN 1 .. l_fe.n LOOP
        IF carimbo_nome_pdf(l_fe.k(j)) = carimbo_txt(l_cand) THEN
          l_achou := TRUE;
          EXIT;
        END IF;
      END LOOP;
      EXIT WHEN NOT l_achou;
      l_k := l_k + 1;
      l_cand := p_base || l_k;
    END LOOP;
    RETURN l_cand;
  END carimbo_rv_livre;

  -- referência "n g R" com a geração da xref, ou 0 para objeto novo
  FUNCTION carimbo_rv_ref(p_oid NUMBER) RETURN VARCHAR2 IS
  BEGIN
    RETURN p_oid || ' ' || CASE WHEN p_oid < l_size THEN carimbo_gen(d, p_oid) ELSE 0 END || ' R';
  END carimbo_rv_ref;
BEGIN
  carimbo_paginas(d, l_raiz, l_pag, l_ents, l_h);
  IF l_pag IS NULL THEN
    RAISE_APPLICATION_ERROR(-20906, 'PDF sem páginas. / PDF without pages.');
  END IF;
  l_cat := carimbo_entradas(carimbo_obj(d, d.src.root));
  l_v := carimbo_valor(l_tr, 'Size');
  IF l_v IS NULL OR NOT REGEXP_LIKE(UTL_RAW.CAST_TO_VARCHAR2(l_v), '^[0-9]{1,9}$') THEN
    RAISE_APPLICATION_ERROR(-20903, 'carimbo: /Size inválido no trailer');
  END IF;
  l_size := TO_NUMBER(UTL_RAW.CAST_TO_VARCHAR2(l_v));
  n_q := l_size; n_qq := l_size + 1; n_stamp := l_size + 2; n_font := l_size + 3;
  n_dic := l_size + 4; l_prox := l_size + 5;
  -- formato 2: as fontes do título e do hash, depois dos objetos do formato
  -- 1 -- o formato 1 não aloca nada a mais
  IF o.layout IN ('compact', 'complete') THEN
    n_fontb := l_prox; l_prox := l_prox + 1;
  END IF;
  IF o.layout IS NOT NULL THEN
    n_fontc := l_prox; l_prox := l_prox + 1;
  END IF;

  carimbo_troca(l_dic, carimbo_txt('V'), carimbo_txt(TO_CHAR(carimbo_formato(o))));
  carimbo_troca(l_dic, carimbo_txt('Alg'),
                carimbo_txt(CASE WHEN p_nivel = 'A' THEN '/SHA256' ELSE '/HMAC-SHA256' END));
  carimbo_troca(l_dic, carimbo_txt('Len'), carimbo_txt(TO_CHAR(l_tam)));
  carimbo_troca(l_dic, carimbo_txt('Hash'), carimbo_literal(p_hash));
  IF p_nivel = 'B' THEN
    carimbo_troca(l_dic, carimbo_txt('MAC'), carimbo_literal(p_mac));
  END IF;
  carimbo_troca(l_dic, carimbo_txt('Date'), carimbo_literal(p_data));
  carimbo_troca(l_dic, carimbo_txt('Params'), carimbo_params_pdf(o));

  l_v := NVL(carimbo_rv_hv('CropBox'), NVL(carimbo_rv_hv('MediaBox'), carimbo_txt('[0 0 595 842]')));
  carimbo_caixa(d, l_v, l_x0, l_y0, l_x1, l_y1);
  IF o.placement = 'new_page' THEN
    carimbo_matriz(l_x0, l_y0, l_x1, l_y1, 0, m1, m2, m3, m4, m5, m6, l_lv, l_av);
    n_pag := l_prox; l_prox := l_prox + 1;
    l_fe := l_vazio;                -- NULL anularia também o contador n
    carimbo_troca(l_fe, carimbo_txt('Type'), carimbo_txt('/Page'));
    carimbo_troca(l_fe, carimbo_txt('Parent'), carimbo_txt(carimbo_rv_ref(l_raiz)));
    carimbo_troca(l_fe, carimbo_txt('MediaBox'), carimbo_txt('[' || carimbo_num(l_x0) || ' '
      || carimbo_num(l_y0) || ' ' || carimbo_num(l_x1) || ' ' || carimbo_num(l_y1) || ']'));
    carimbo_troca(l_fe, carimbo_txt('Resources'),
                  carimbo_txt('<</Font<</PLFPDFStampF ' || n_font || ' 0 R'
                    || CASE WHEN n_fontb IS NOT NULL THEN '/PLFPDFStampFB ' || n_fontb || ' 0 R' END
                    || CASE WHEN n_fontc IS NOT NULL THEN '/PLFPDFStampFC ' || n_fontc || ' 0 R' END
                    || '>>>>'));
    carimbo_troca(l_fe, carimbo_txt('Contents'), carimbo_txt(n_stamp || ' 0 R'));
    l_objs(n_pag) := carimbo_dicionario(l_fe);
    -- /Kids e /Count podem ser indiretos: a nova versão da raiz os escreve
    -- diretos, com a página nova no fim
    l_fe := carimbo_entradas(carimbo_obj(d, l_raiz));
    l_k := carimbo_kids(d, l_fe);
    l_txt := '[';
    FOR i IN 1 .. l_k.COUNT LOOP
      l_txt := l_txt || carimbo_rv_ref(l_k(i)) || ' ';
    END LOOP;
    l_txt := l_txt || n_pag || ' 0 R]';
    carimbo_troca(l_fe, carimbo_txt('Kids'), carimbo_txt(l_txt));
    carimbo_troca(l_fe, carimbo_txt('Count'), carimbo_txt(carimbo_num(
      carimbo_numero(d, NVL(carimbo_valor(l_fe, 'Count'), carimbo_txt('0'))) + 1)));
    l_objs(l_raiz) := carimbo_dicionario(l_fe);
    l_nome := 'PLFPDFStampF';
    l_nome_b := 'PLFPDFStampFB';
    l_nome_c := 'PLFPDFStampFC';
  ELSE
    l_oids := carimbo_fluxos_conteudo(d, l_ents);
    l_cont := carimbo_conteudo(d, l_oids);
    l_prob := carimbo_q_equilibrado(l_cont);
    DBMS_LOB.FREETEMPORARY(l_cont);
    IF l_prob IS NOT NULL THEN
      RAISE_APPLICATION_ERROR(-20906, 'Conteúdo da página: ' || l_prob
        || '. / Page content cannot be wrapped safely.');
    END IF;
    l_rot := carimbo_numero(d, NVL(carimbo_rv_hv('Rotate'), carimbo_txt('0')));
    IF MOD(l_rot, 90) != 0 THEN
      RAISE_APPLICATION_ERROR(-20903, 'carimbo: /Rotate que não é múltiplo de 90');
    END IF;
    carimbo_matriz(l_x0, l_y0, l_x1, l_y1, TRUNC(l_rot), m1, m2, m3, m4, m5, m6, l_lv, l_av);
    l_ch(1) := 'MediaBox'; l_ch(2) := 'CropBox'; l_ch(3) := 'Rotate';
    FOR i IN 1 .. 3 LOOP
      IF NOT carimbo_tem(l_ents, l_ch(i)) AND carimbo_rv_hv(l_ch(i)) IS NOT NULL THEN
        l_ents.n := l_ents.n + 1;
        l_ents.k(l_ents.n) := carimbo_txt(l_ch(i));
        l_ents.v(l_ents.n) := carimbo_rv_hv(l_ch(i));
      END IF;
    END LOOP;
    l_res := carimbo_entradas(carimbo_resolve(d, NVL(carimbo_rv_hv('Resources'), carimbo_txt('<<>>'))));
    l_v := carimbo_valor(l_res, 'Font');
    IF l_v IS NOT NULL THEN
      l_fe := carimbo_entradas(carimbo_resolve(d, l_v));
    END IF;
    -- nome livre, determinístico: PLFPDFStampF, PLFPDFStampF1, ... comparado
    -- com os #xx desfeitos, que /A#42 e /AB são o mesmo nome
    l_nome := 'PLFPDFStampF';
    l_i := 0;
    LOOP
      l_usado := FALSE;
      FOR j IN 1 .. l_fe.n LOOP
        IF carimbo_nome_pdf(l_fe.k(j)) = carimbo_txt(l_nome) THEN
          l_usado := TRUE;
          EXIT;
        END IF;
      END LOOP;
      EXIT WHEN NOT l_usado;
      l_i := l_i + 1;
      l_nome := 'PLFPDFStampF' || l_i;
    END LOOP;
    l_fe.n := l_fe.n + 1;
    l_fe.k(l_fe.n) := carimbo_txt(l_nome);
    l_fe.v(l_fe.n) := carimbo_txt(n_font || ' 0 R');
    -- formato 2: os nomes das outras duas, livres também dos já escolhidos
    IF n_fontb IS NOT NULL THEN
      l_nome_b := carimbo_rv_livre('PLFPDFStampFB');
      l_fe.n := l_fe.n + 1;
      l_fe.k(l_fe.n) := carimbo_txt(l_nome_b);
      l_fe.v(l_fe.n) := carimbo_txt(n_fontb || ' 0 R');
    END IF;
    IF n_fontc IS NOT NULL THEN
      l_nome_c := carimbo_rv_livre('PLFPDFStampFC');
      l_fe.n := l_fe.n + 1;
      l_fe.k(l_fe.n) := carimbo_txt(l_nome_c);
      l_fe.v(l_fe.n) := carimbo_txt(n_fontc || ' 0 R');
    END IF;
    carimbo_troca(l_res, carimbo_txt('Font'), carimbo_dicionario(l_fe));
    carimbo_troca(l_ents, carimbo_txt('Resources'), carimbo_dicionario(l_res));
    -- /Contents sempre como array direto dos fluxos
    l_txt := '[' || n_q || ' 0 R ';
    FOR i IN 1 .. l_oids.COUNT LOOP
      l_txt := l_txt || l_oids(i) || ' ' || carimbo_gen(d, l_oids(i)) || ' R ';
    END LOOP;
    l_txt := l_txt || n_qq || ' 0 R ' || n_stamp || ' 0 R]';
    carimbo_troca(l_ents, carimbo_txt('Contents'), carimbo_txt(l_txt));
    l_objs(l_pag) := carimbo_dicionario(l_ents);
  END IF;
  l_objs(n_q)  := carimbo_stream_txt('q');
  l_objs(n_qq) := carimbo_stream_txt('Q');

  l_desen := carimbo_desenho(o, p_nivel, p_hash, l_tam, p_data, l_lv, l_av,
                             m1, m2, m3, m4, m5, m6, l_nome, l_nome_b, l_nome_c);
  l_objs(n_font) := carimbo_txt(co_fonte);
  IF n_fontb IS NOT NULL THEN
    l_objs(n_fontb) := carimbo_txt(REPLACE(co_fonte, '/Helvetica/', '/Helvetica-Bold/'));
  END IF;
  IF n_fontc IS NOT NULL THEN
    l_objs(n_fontc) := carimbo_txt(REPLACE(co_fonte, '/Helvetica/', '/Courier-Bold/'));
  END IF;
  l_objs(n_dic)  := carimbo_dicionario(l_dic);
  carimbo_troca(l_cat, carimbo_txt('PLFPDF_Carimbo'), carimbo_txt(n_dic || ' 0 R'));
  l_objs(d.src.root) := carimbo_dicionario(l_cat);
  l_objs(n_stamp) := NULL;                               -- marcador: o fluxo é BLOB

  -- escrita: existentes em ordem crescente, depois os novos em ordem crescente.
  -- Os índices da tabela associativa já vêm em ordem, e todo existente é
  -- menor que /Size.
  DBMS_LOB.CREATETEMPORARY(l_out, TRUE);
  l_ult := DBMS_LOB.SUBSTR(p_pdf, 1, l_tam);
  IF l_ult NOT IN (HEXTORAW('0A'), HEXTORAW('0D')) THEN
    carimbo_app(l_out, CHR(10));
  END IF;
  l_oid := l_objs.FIRST;
  WHILE l_oid IS NOT NULL LOOP
    l_offs(l_oid) := l_tam + NVL(DBMS_LOB.GETLENGTH(l_out), 0);
    l_g := CASE WHEN l_oid < l_size THEN carimbo_gen(d, l_oid) ELSE 0 END;
    carimbo_app(l_out, l_oid || ' ' || l_g || ' obj' || CHR(10));
    IF l_oid = n_stamp THEN
      carimbo_app(l_out, '<</Length ' || DBMS_LOB.GETLENGTH(l_desen) || '>>stream' || CHR(10));
      DBMS_LOB.APPEND(l_out, l_desen);
      carimbo_app(l_out, CHR(10) || 'endstream');
    ELSE
      carimbo_app_raw(l_out, l_objs(l_oid));
    END IF;
    carimbo_app(l_out, CHR(10) || 'endobj' || CHR(10));
    l_oid := l_objs.NEXT(l_oid);
  END LOOP;
  DBMS_LOB.FREETEMPORARY(l_desen);

  carimbo_troca(l_trs, carimbo_txt('Size'),
                carimbo_txt(TO_CHAR(l_prox + CASE WHEN d.secs(1).tabela THEN 0 ELSE 1 END)));
  carimbo_troca(l_trs, carimbo_txt('Root'), carimbo_txt(d.src.root || ' '
                || carimbo_gen(d, d.src.root) || ' R'));
  l_v := carimbo_valor(l_tr, 'Info');
  IF l_v IS NOT NULL THEN
    carimbo_troca(l_trs, carimbo_txt('Info'), l_v);
  END IF;
  l_v := carimbo_valor(l_tr, 'ID');
  IF l_v IS NOT NULL THEN
    carimbo_troca(l_trs, carimbo_txt('ID'), l_v);
  END IF;
  carimbo_troca(l_trs, carimbo_txt('Prev'), carimbo_txt(TO_CHAR(d.secs(1).off)));

  IF NOT d.secs(1).tabela THEN
    l_offs(l_prox) := l_tam + DBMS_LOB.GETLENGTH(l_out);   -- o próprio objeto da xref
  END IF;
  l_pos_x := l_tam + DBMS_LOB.GETLENGTH(l_out);
  -- faixas de ids consecutivos
  l_oid := l_offs.FIRST;
  WHILE l_oid IS NOT NULL LOOP
    l_ini := l_oid;
    l_ord.DELETE;
    WHILE l_oid IS NOT NULL AND l_oid = l_ini + l_ord.COUNT LOOP
      l_ord(l_ord.COUNT + 1) := l_oid;
      l_oid := l_offs.NEXT(l_oid);
    END LOOP;
    l_index := l_index || CASE WHEN l_index IS NOT NULL THEN ' ' END || l_ini || ' ' || l_ord.COUNT;
    IF d.secs(1).tabela THEN
      l_hexs := l_hexs || l_ini || ' ' || l_ord.COUNT || CHR(10);
      FOR i IN 1 .. l_ord.COUNT LOOP
        l_g := CASE WHEN l_ord(i) < l_size THEN carimbo_gen(d, l_ord(i)) ELSE 0 END;
        l_hexs := l_hexs || LPAD(TO_CHAR(l_offs(l_ord(i))), 10, '0') || ' '
                  || LPAD(TO_CHAR(l_g), 5, '0') || ' n ' || CHR(10);
      END LOOP;
    ELSE
      IF l_xs IS NULL THEN
        DBMS_LOB.CREATETEMPORARY(l_xs, TRUE);
      END IF;
      FOR i IN 1 .. l_ord.COUNT LOOP
        l_g := CASE WHEN l_ord(i) < l_size THEN carimbo_gen(d, l_ord(i)) ELSE 0 END;
        carimbo_app_raw(l_xs, HEXTORAW('01' || LPAD(TO_CHAR(l_offs(l_ord(i)), 'FMXXXXXXXX'), 8, '0')
                                       || LPAD(TO_CHAR(l_g, 'FMXXXX'), 4, '0')));
      END LOOP;
    END IF;
  END LOOP;
  IF d.secs(1).tabela THEN
    carimbo_app(l_out, 'xref' || CHR(10) || l_hexs || 'trailer' || CHR(10));
    carimbo_app_raw(l_out, carimbo_dicionario(l_trs));
    carimbo_app(l_out, CHR(10));
  ELSE
    l_fe := l_vazio;                -- NULL anularia também o contador n
    carimbo_troca(l_fe, carimbo_txt('Type'), carimbo_txt('/XRef'));
    FOR i IN 1 .. l_trs.n LOOP
      carimbo_troca(l_fe, l_trs.k(i), l_trs.v(i));
    END LOOP;
    carimbo_troca(l_fe, carimbo_txt('Index'), carimbo_txt('[' || l_index || ']'));
    carimbo_troca(l_fe, carimbo_txt('W'), carimbo_txt('[1 4 2]'));
    carimbo_troca(l_fe, carimbo_txt('Length'), carimbo_txt(TO_CHAR(DBMS_LOB.GETLENGTH(l_xs))));
    carimbo_app(l_out, l_prox || ' 0 obj' || CHR(10));
    carimbo_app_raw(l_out, carimbo_dicionario(l_fe));
    carimbo_app(l_out, 'stream' || CHR(10));
    DBMS_LOB.APPEND(l_out, l_xs);
    carimbo_app(l_out, CHR(10) || 'endstream' || CHR(10) || 'endobj' || CHR(10));
    DBMS_LOB.FREETEMPORARY(l_xs);
  END IF;
  carimbo_app(l_out, 'startxref' || CHR(10) || l_pos_x || CHR(10) || '%%EOF' || CHR(10));
  RETURN l_out;
END carimbo_revisao;

-- -----------------------------------------------------------------------------
-- API pública do carimbo
-- -----------------------------------------------------------------------------
FUNCTION carimbo_agora(p_ms IN BOOLEAN DEFAULT FALSE) RETURN VARCHAR2 IS
BEGIN
  -- SYSTIMESTAMP em UTC, uma vez por emissão; o formato 2 leva milissegundos
  RETURN TO_CHAR(SYS_EXTRACT_UTC(SYSTIMESTAMP),
                 CASE WHEN p_ms THEN 'YYYY-MM-DD"T"HH24:MI:SS.FF3"Z"'
                      ELSE 'YYYY-MM-DD"T"HH24:MI:SS"Z"' END);
END carimbo_agora;

-- hexadecimal minúsculo, como o formato 1 escreve hash e MAC
FUNCTION carimbo_hex(p IN RAW) RETURN VARCHAR2 IS
BEGIN
  RETURN LOWER(RAWTOHEX(p));
END carimbo_hex;

FUNCTION StampPDF(p_pdf     IN BLOB,
                  p_options IN JSON_OBJECT_T DEFAULT NULL,
                  p_key     IN RAW DEFAULT NULL) RETURN BLOB IS
  co_limite CONSTANT NUMBER := 50 * 1024 * 1024;   -- definido pelas medidas no 19c e no 26ai
  o       t_cb_opc;
  d       t_cb_doc;
  l_cat   t_cb_ents;
  l_nivel VARCHAR2(1);
  l_data  VARCHAR2(30);
  l_hash  VARCHAR2(64);
  l_mac   VARCHAR2(64);
  l_rev   BLOB;
  l_final BLOB;
  l_info  JSON_OBJECT_T;
  l_ass   BOOLEAN;
BEGIN
  -- vazio depois de um StampPDF que falhou
  g_cb_info := NULL;
  IF p_pdf IS NULL OR NVL(DBMS_LOB.GETLENGTH(p_pdf), 0) = 0 THEN
    RAISE_APPLICATION_ERROR(-20900, 'StampPDF: p_pdf nulo ou vazio. / p_pdf is null or empty.');
  END IF;
  IF p_key IS NOT NULL AND UTL_RAW.LENGTH(p_key) < 32 THEN
    RAISE_APPLICATION_ERROR(-20902,
      'StampPDF: a chave tem menos de 32 bytes. / The key is shorter than 32 bytes.');
  END IF;
  IF DBMS_LOB.GETLENGTH(p_pdf) > co_limite THEN
    RAISE_APPLICATION_ERROR(-20907, 'StampPDF: PDF acima do limite operacional de '
      || co_limite || ' bytes. / PDF above the operational limit.');
  END IF;
  PL_FPDF_UTIL.sha256_autoteste;
  o := carimbo_opcoes(p_options);
  d := carimbo_carrega(p_pdf);
  BEGIN
    l_ass := carimbo_assinado(d);
  EXCEPTION
    WHEN OTHERS THEN
      RAISE_APPLICATION_ERROR(-20903, 'StampPDF: estrutura do PDF inválida: ' || SQLERRM);
  END;
  IF l_ass THEN
    RAISE_APPLICATION_ERROR(-20904, 'StampPDF: PDF assinado digitalmente; carimbar '
      || 'acrescentaria uma revisão depois da assinatura. / Digitally signed PDF.');
  END IF;
  FOR i IN 1 .. d.secs.COUNT LOOP
    IF d.secs(i).tabela AND carimbo_tem(d.secs(i).trailer, 'XRefStm') THEN
      RAISE_APPLICATION_ERROR(-20906, 'StampPDF: xref híbrida (/XRefStm) não é suportada. '
        || '/ Hybrid xref is not supported.');
    END IF;
  END LOOP;
  BEGIN
    l_cat := carimbo_entradas(carimbo_obj(d, d.src.root));
  EXCEPTION
    WHEN OTHERS THEN
      RAISE_APPLICATION_ERROR(-20903, 'StampPDF: catálogo ilegível: ' || SQLERRM);
  END;
  IF carimbo_tem(l_cat, 'PLFPDF_Carimbo') THEN
    RAISE_APPLICATION_ERROR(-20905, 'StampPDF: o PDF já está carimbado. / PDF already stamped.');
  END IF;

  l_nivel := CASE WHEN p_key IS NULL THEN 'A' ELSE 'B' END;
  l_data := NVL(o.data, carimbo_agora(o.layout IS NOT NULL));
  l_hash := carimbo_hex(PL_FPDF_UTIL.sha256_digest(NULL, p_pdf));
  IF l_nivel = 'B' THEN
    l_mac := carimbo_hex(PL_FPDF_UTIL.hmac_sha256(
               p_key, carimbo_canonica(d.tam, l_hash, l_data, o), p_pdf));
  END IF;
  BEGIN
    l_rev := carimbo_revisao(p_pdf, d, o, l_nivel, l_hash, l_mac, l_data);
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE BETWEEN -20909 AND -20900 THEN
        RAISE;
      END IF;
      RAISE_APPLICATION_ERROR(-20903, 'StampPDF: estrutura do PDF inválida: ' || SQLERRM);
  END;

  DBMS_LOB.CREATETEMPORARY(l_final, TRUE);
  DBMS_LOB.APPEND(l_final, p_pdf);
  DBMS_LOB.APPEND(l_final, l_rev);
  l_info := JSON_OBJECT_T();
  l_info.put('format_version', carimbo_formato(o));
  l_info.put('level', l_nivel);
  l_info.put('algorithm', CASE WHEN l_nivel = 'B' THEN 'HMAC-SHA256' ELSE 'SHA-256' END);
  l_info.put('original_sha256', l_hash);
  l_info.put('original_size', d.tam);
  -- o hash do final continua o do original, sem lê-lo de novo
  l_info.put('final_sha256', carimbo_hex(PL_FPDF_UTIL.sha256_continua(l_rev)));
  l_info.put('final_size', DBMS_LOB.GETLENGTH(l_final));
  l_info.put('issued_at', l_data);
  IF l_nivel = 'B' THEN
    l_info.put('authentication_tag', l_mac);
  END IF;
  DBMS_LOB.FREETEMPORARY(l_rev);
  g_cb_info := l_info.to_string;
  RETURN l_final;
END StampPDF;

FUNCTION GetStampInfo RETURN JSON_OBJECT_T IS
BEGIN
  RETURN JSON_OBJECT_T.parse(NVL(g_cb_info, '{}'));
END GetStampInfo;

-- -----------------------------------------------------------------------------
-- Verificação
-- -----------------------------------------------------------------------------
-- carimbo_ler_literal: string literal do PDF -> texto. Com BOM, UTF-16BE; sem
-- ele, cada byte é um caractere Latin-1 -- o ler_literal da referência.
FUNCTION carimbo_ler_literal(p IN RAW) RETURN VARCHAR2 IS
  s     VARCHAR2(32767) := carimbo_sombra(p);
  l_hex VARCHAR2(32767) := RAWTOHEX(p);
  n     PLS_INTEGER := NVL(LENGTH(s), 0);
  i     PLS_INTEGER := 2;
  j     PLS_INTEGER;
  d     VARCHAR2(1);
  l_out VARCHAR2(32767);
  l_v   PLS_INTEGER;
  l_r   RAW(32767);
BEGIN
  IF n < 2 OR SUBSTR(s, 1, 1) != '(' OR SUBSTR(s, n, 1) != ')' THEN
    RAISE_APPLICATION_ERROR(-20903, 'carimbo: string literal esperada');
  END IF;
  WHILE i <= n - 1 LOOP
    IF SUBSTR(s, i, 1) = '\' THEN
      i := i + 1;
      IF i > n - 1 THEN                          -- barra no fim: sem o que escapar
        RAISE_APPLICATION_ERROR(-20903, 'carimbo: escape sem caractere');
      END IF;
      d := SUBSTR(s, i, 1);
      IF i <= n - 1 AND carimbo_digito(d) THEN
        j := i;
        WHILE j < i + 3 AND j <= n - 1 AND SUBSTR(s, j, 1) BETWEEN '0' AND '7' LOOP
          j := j + 1;
        END LOOP;
        IF j = i THEN
          RAISE_APPLICATION_ERROR(-20903, 'carimbo: escape octal inválido');
        END IF;
        l_v := 0;
        FOR k IN i .. j - 1 LOOP
          l_v := l_v * 8 + TO_NUMBER(SUBSTR(s, k, 1));
        END LOOP;
        IF l_v > 255 THEN
          RAISE_APPLICATION_ERROR(-20903, 'carimbo: escape octal fora do byte');
        END IF;
        l_out := l_out || LPAD(TO_CHAR(l_v, 'FMXX'), 2, '0');
        i := j;
      ELSE
        l_out := l_out || CASE d WHEN 'n' THEN '0A' WHEN 'r' THEN '0D' WHEN 't' THEN '09'
                                 WHEN 'b' THEN '08' WHEN 'f' THEN '0C'
                                 ELSE SUBSTR(l_hex, i * 2 - 1, 2) END;
        i := i + 1;
      END IF;
    ELSE
      l_out := l_out || SUBSTR(l_hex, i * 2 - 1, 2);
      i := i + 1;
    END IF;
  END LOOP;
  l_r := HEXTORAW(l_out);
  IF SUBSTR(l_out, 1, 4) = 'FEFF' THEN
    RETURN UTL_I18N.RAW_TO_CHAR(carimbo_sub(l_r, 3, 32767), 'AL16UTF16');
  END IF;
  RETURN UTL_I18N.RAW_TO_CHAR(l_r, 'WE8ISO8859P1');
END carimbo_ler_literal;

-- carimbo_iguais: comparação em tempo constante -- todos os caracteres,
-- acumulando a diferença, sem sair no primeiro diferente
FUNCTION carimbo_iguais(a IN VARCHAR2, b IN VARCHAR2) RETURN BOOLEAN IS
  l_dif PLS_INTEGER := 0;
BEGIN
  IF a IS NULL OR b IS NULL OR LENGTH(a) != LENGTH(b) THEN
    RETURN FALSE;
  END IF;
  FOR i IN 1 .. LENGTH(a) LOOP
    l_dif := l_dif + CASE WHEN SUBSTR(a, i, 1) = SUBSTR(b, i, 1) THEN 0 ELSE 1 END;
  END LOOP;
  RETURN l_dif = 0;
END carimbo_iguais;

-- carimbo_dic_carimbo: lê e valida o domínio de cada campo do
-- /PLFPDF_Carimbo do formato 1 -- o dicionario_do_carimbo da referência.
-- Tudo que não for exatamente o que o StampPDF escreve levanta, e o
-- VerifyStamp devolve INVALID_STAMP, nunca uma exceção no meio da comparação.
PROCEDURE carimbo_dic_carimbo(p_dic IN t_cb_ents, p_ver IN NUMBER,
                              o_nivel OUT VARCHAR2, o_tam OUT NUMBER, o_hash OUT VARCHAR2,
                              o_data OUT VARCHAR2, o_mac OUT VARCHAR2, o_opc OUT t_cb_opc) IS
  l_par   t_cb_ents;
  l_json  JSON_OBJECT_T := JSON_OBJECT_T();
  l_grupo JSON_OBJECT_T;
  l_nome  VARCHAR2(4000);
  l_v     RAW(32767);
  l_vs    VARCHAR2(32767);
  l_g     VARCHAR2(4000);
  l_sub   VARCHAR2(4000);
  l_n tv32k; l_t tv32k; l_p t_cb_raws;
  l_esp   PLS_INTEGER;
  -- recusa o campo fora do formato 1; o VerifyStamp a transforma em INVALID_STAMP
  PROCEDURE carimbo_dc_falha(m VARCHAR2) IS
  BEGIN
    RAISE_APPLICATION_ERROR(-20903, 'carimbo: ' || m);
  END carimbo_dc_falha;
BEGIN
  -- campos: sem repetição, e exatamente os do formato 1
  FOR i IN 1 .. p_dic.n LOOP
    FOR j IN i + 1 .. p_dic.n LOOP
      IF p_dic.k(i) = p_dic.k(j) THEN
        carimbo_dc_falha('campo repetido');
      END IF;
    END LOOP;
  END LOOP;
  l_vs := UTL_RAW.CAST_TO_VARCHAR2(carimbo_valor(p_dic, 'Alg'));
  o_nivel := CASE l_vs WHEN '/SHA256' THEN 'A' WHEN '/HMAC-SHA256' THEN 'B' END;
  IF o_nivel IS NULL THEN
    carimbo_dc_falha('/Alg desconhecido');
  END IF;
  l_esp := CASE o_nivel WHEN 'B' THEN 7 ELSE 6 END;
  IF p_dic.n != l_esp OR NOT (carimbo_tem(p_dic, 'V') AND carimbo_tem(p_dic, 'Len')
     AND carimbo_tem(p_dic, 'Hash') AND carimbo_tem(p_dic, 'Date')
     AND carimbo_tem(p_dic, 'Params') AND (o_nivel = 'A' OR carimbo_tem(p_dic, 'MAC'))) THEN
    carimbo_dc_falha('campos diferentes dos do formato 1');
  END IF;
  l_vs := UTL_RAW.CAST_TO_VARCHAR2(carimbo_valor(p_dic, 'Len'));
  IF NOT REGEXP_LIKE(l_vs, '^[1-9][0-9]{0,11}$') THEN
    carimbo_dc_falha('/Len fora do domínio');
  END IF;
  o_tam := TO_NUMBER(l_vs);
  o_hash := carimbo_ler_literal(carimbo_valor(p_dic, 'Hash'));
  IF NOT REGEXP_LIKE(o_hash, '^[0-9a-f]{64}$', 'c') THEN
    carimbo_dc_falha('/Hash não é SHA-256 em hexadecimal minúsculo');
  END IF;
  o_data := carimbo_ler_literal(carimbo_valor(p_dic, 'Date'));
  IF NOT carimbo_data_valida(o_data, p_ver = 2) THEN
    carimbo_dc_falha('/Date inválida');
  END IF;
  IF o_nivel = 'B' THEN
    o_mac := carimbo_ler_literal(carimbo_valor(p_dic, 'MAC'));
    IF NOT REGEXP_LIKE(o_mac, '^[0-9a-f]{64}$', 'c') THEN
      carimbo_dc_falha('/MAC não é HMAC-SHA256 em hexadecimal minúsculo');
    END IF;
  END IF;
  -- /Params: cada valor de volta a JSON, e as mesmas regras do p_options
  l_par := carimbo_entradas(carimbo_valor(p_dic, 'Params'));
  FOR i IN 1 .. l_par.n LOOP
    l_nome := UTL_RAW.CAST_TO_VARCHAR2(l_par.k(i));
    l_v := l_par.v(i);
    IF INSTR(l_nome, '.') > 0 THEN
      l_g := SUBSTR(l_nome, 1, INSTR(l_nome, '.') - 1);
      l_sub := SUBSTR(l_nome, INSTR(l_nome, '.') + 1);
      IF l_json.has(l_g) AND NOT l_json.get(l_g).is_object THEN
        carimbo_dc_falha('/Params inconsistente');
      END IF;
      IF NOT l_json.has(l_g) THEN
        l_json.put(l_g, JSON_OBJECT_T());
      END IF;
      l_grupo := l_json.get_object(l_g);
    ELSE
      l_grupo := l_json;
      l_sub := l_nome;
    END IF;
    l_vs := carimbo_sombra(l_v);
    IF SUBSTR(l_vs, 1, 1) = '(' THEN
      l_grupo.put(l_sub, carimbo_ler_literal(l_v));
    ELSIF l_vs IN ('true', 'false') THEN
      l_grupo.put(l_sub, l_vs = 'true');
    ELSIF REGEXP_LIKE(l_vs, '^-?[0-9]+(\.[0-9]{1,2})?$') THEN
      l_grupo.put(l_sub, carimbo_num_pdf(l_vs));
    ELSE
      carimbo_dc_falha('número fora do formato 1 no /Params');
    END IF;
  END LOOP;
  BEGIN
    o_opc := carimbo_opcoes(l_json);
  EXCEPTION
    WHEN OTHERS THEN
      carimbo_dc_falha('/Params fora do domínio');
  END;
  -- todas as opções presentes, na forma que o StampPDF escreveria
  carimbo_params(o_opc, l_n, l_t, l_p);
  IF l_n.COUNT != l_par.n THEN
    carimbo_dc_falha('/Params incompleto');
  END IF;
  FOR i IN 1 .. l_n.COUNT LOOP
    l_v := carimbo_valor(l_par, l_n(i));
    IF l_v IS NULL THEN
      carimbo_dc_falha('/Params incompleto');
    END IF;
    l_vs := carimbo_sombra(l_v);
    IF SUBSTR(l_vs, 1, 1) = '(' THEN
      IF carimbo_ler_literal(l_v) != l_t(i) THEN
        carimbo_dc_falha('/Params fora da forma canônica');
      END IF;
    ELSIF REGEXP_LIKE(l_vs, '^-?[0-9]') THEN
      IF carimbo_num_pdf(l_vs) != carimbo_num_pdf(l_t(i)) THEN
        carimbo_dc_falha('/Params fora da forma canônica');
      END IF;
    ELSIF l_vs != l_t(i) THEN
      carimbo_dc_falha('/Params fora da forma canônica');
    END IF;
  END LOOP;
  -- layout só no formato 2, e o formato 2 sempre com layout
  IF carimbo_formato(o_opc) != p_ver THEN
    carimbo_dc_falha('/V não corresponde ao /Params');
  END IF;
END carimbo_dic_carimbo;

-- carimbo_so_espaco: do byte p_ini (base 1) ao fim, só espaço em branco?
FUNCTION carimbo_so_espaco(p_pdf IN BLOB, p_ini IN NUMBER) RETURN BOOLEAN IS
  l_tam NUMBER := NVL(DBMS_LOB.GETLENGTH(p_pdf), 0);
  l_pos NUMBER := p_ini;
  s     VARCHAR2(32767);
BEGIN
  WHILE l_pos <= l_tam LOOP
    s := carimbo_sombra(DBMS_LOB.SUBSTR(p_pdf, 32000, l_pos));
    IF LTRIM(s, ' ' || CHR(9) || CHR(13) || CHR(10) || CHR(12) || CHR(0)) IS NOT NULL THEN
      RETURN FALSE;
    END IF;
    l_pos := l_pos + 32000;
  END LOOP;
  RETURN TRUE;
END carimbo_so_espaco;

-- carimbo_prefixo: os primeiros p_n bytes, num LOB temporário
FUNCTION carimbo_prefixo(p_pdf IN BLOB, p_n IN NUMBER) RETURN BLOB IS
  l_b BLOB;
BEGIN
  DBMS_LOB.CREATETEMPORARY(l_b, TRUE);
  IF p_n > 0 THEN
    DBMS_LOB.COPY(l_b, p_pdf, p_n, 1, 1);
  END IF;
  RETURN l_b;
END carimbo_prefixo;

FUNCTION VerifyStamp(p_pdf     IN BLOB,
                     p_key     IN RAW DEFAULT NULL,
                     p_require IN VARCHAR2 DEFAULT NULL) RETURN JSON_OBJECT_T IS
  l_tot    NUMBER;
  l_secs   t_cb_secs;
  TYPE t_num IS TABLE OF NUMBER INDEX BY PLS_INTEGER;
  l_fins   t_num;
  l_ord    tbool;
  l_f      NUMBER;
  l_pref   BLOB;
  d        t_cb_doc;
  l_v      RAW(32767);
  l_achou  BOOLEAN := FALSE;
  l_dic    t_cb_ents;
  l_ids    tpi;
  l_vs     VARCHAR2(4000);
  l_ver    NUMBER;
  l_nivel  VARCHAR2(1);
  l_tam    NUMBER;
  l_hash   VARCHAR2(64);
  l_data   VARCHAR2(30);
  l_mac    VARCHAR2(64);
  o        t_cb_opc;
  l_horig  VARCHAR2(64);
  l_hfinal VARCHAR2(64);
  l_res    JSON_OBJECT_T;
  l_orig   BLOB;
  l_rev    BLOB;
  l_fim    VARCHAR2(80);
  l_ok     BOOLEAN;
  l_dorig  t_cb_doc;

  -- o retorno: valid, reason e, depois do dicionário lido, os campos dele
  FUNCTION carimbo_vf_fim(p_motivo IN VARCHAR2, p_base IN BOOLEAN DEFAULT TRUE)
    RETURN JSON_OBJECT_T IS
    r JSON_OBJECT_T := JSON_OBJECT_T();
  BEGIN
    r.put('valid', p_motivo = 'OK');
    r.put('reason', p_motivo);
    IF p_base AND l_nivel IS NOT NULL THEN
      r.put('format_version', l_ver);
      r.put('level', l_nivel);
      r.put('algorithm', CASE WHEN l_nivel = 'B' THEN 'HMAC-SHA256' ELSE 'SHA-256' END);
      r.put('original_sha256', l_hash);
      r.put('original_size', l_tam);
      r.put('final_sha256', l_hfinal);
      r.put('final_size', l_tot);
      r.put('issued_at', l_data);
    END IF;
    IF l_pref IS NOT NULL AND DBMS_LOB.ISTEMPORARY(l_pref) = 1 THEN
      DBMS_LOB.FREETEMPORARY(l_pref);
    END IF;
    RETURN r;
  END carimbo_vf_fim;
BEGIN
  IF p_pdf IS NULL OR NVL(DBMS_LOB.GETLENGTH(p_pdf), 0) = 0 THEN
    RAISE_APPLICATION_ERROR(-20900, 'VerifyStamp: p_pdf nulo ou vazio. / p_pdf is null or empty.');
  END IF;
  IF p_require IS NOT NULL AND p_require NOT IN ('A', 'B') THEN
    RAISE_APPLICATION_ERROR(-20900,
      'VerifyStamp: p_require deve ser ''A'' ou ''B''. / p_require must be ''A'' or ''B''.');
  END IF;
  IF p_key IS NOT NULL AND UTL_RAW.LENGTH(p_key) < 32 THEN
    RAISE_APPLICATION_ERROR(-20902,
      'VerifyStamp: a chave tem menos de 32 bytes. / The key is shorter than 32 bytes.');
  END IF;
  PL_FPDF_UTIL.sha256_autoteste;
  l_tot := DBMS_LOB.GETLENGTH(p_pdf);

  -- 1. a revisão do carimbo, pela cadeia de /Prev, da mais nova para a mais
  --    antiga. Toda revisão da cadeia tem de se ler: pular uma ilegível daria
  --    NO_STAMP a um PDF carimbado.
  BEGIN
    l_secs := carimbo_cadeia(p_pdf);
    -- os fins em ordem crescente e sem repetição: a tabela indexada pelo
    -- próprio fim já ordena
    FOR i IN 1 .. l_secs.COUNT LOOP
      l_ord(l_secs(i).fim) := TRUE;
    END LOOP;
    l_f := l_ord.FIRST;
    WHILE l_f IS NOT NULL LOOP
      l_fins(l_fins.COUNT + 1) := l_f;
      l_f := l_ord.NEXT(l_f);
    END LOOP;
    FOR i IN REVERSE 1 .. l_fins.COUNT LOOP
      l_pref := carimbo_prefixo(p_pdf, l_fins(i));
      d := carimbo_carrega(l_pref);
      l_v := carimbo_valor(carimbo_entradas(carimbo_obj(d, d.src.root)), 'PLFPDF_Carimbo');
      IF l_v IS NOT NULL THEN
        l_achou := TRUE;
        EXIT;
      END IF;
      DBMS_LOB.FREETEMPORARY(l_pref);
      l_pref := NULL;
    END LOOP;
  EXCEPTION
    WHEN OTHERS THEN
      RETURN carimbo_vf_fim('INVALID_PDF');
  END;
  IF NOT l_achou THEN
    -- bytes depois da última revisão completa, sem carimbo na cadeia:
    -- conteúdo incompleto ou não reconhecido -- o caso típico é o arquivo
    -- cortado no meio da revisão do carimbo
    IF NOT carimbo_so_espaco(p_pdf, l_fins(l_fins.COUNT) + 1) THEN
      RETURN carimbo_vf_fim('TRUNCATED');
    END IF;
    RETURN carimbo_vf_fim('NO_STAMP');
  END IF;

  -- 2. formato e dicionário
  BEGIN
    pdf_collect_refs(carimbo_sombra(l_v), l_ids);
    l_dic := carimbo_entradas(carimbo_obj(d, l_ids(1)));
    l_vs := UTL_RAW.CAST_TO_VARCHAR2(carimbo_valor(l_dic, 'V'));
    IF NOT REGEXP_LIKE(l_vs, '^[+-]?[0-9]{1,30}$') THEN
      RETURN carimbo_vf_fim('INVALID_STAMP');
    END IF;
    l_ver := TO_NUMBER(l_vs);
  EXCEPTION
    WHEN OTHERS THEN
      RETURN carimbo_vf_fim('INVALID_STAMP');
  END;
  IF l_ver NOT IN (1, 2) THEN
    l_res := carimbo_vf_fim('UNSUPPORTED_FORMAT', FALSE);
    l_res.put('format_version', l_ver);
    RETURN l_res;
  END IF;
  BEGIN
    carimbo_dic_carimbo(l_dic, l_ver, l_nivel, l_tam, l_hash, l_data, l_mac, o);
  EXCEPTION
    WHEN OTHERS THEN
      l_nivel := NULL;
      RETURN carimbo_vf_fim('INVALID_STAMP');
  END;
  -- os dois hashes numa leitura só: o do original e, continuando, o do arquivo
  IF l_tam <= l_tot THEN
    l_horig  := carimbo_hex(PL_FPDF_UTIL.sha256_digest(NULL, p_pdf, l_tam));
    l_hfinal := carimbo_hex(PL_FPDF_UTIL.sha256_continua(p_pdf, l_tam + 1));
  ELSE
    l_hfinal := carimbo_hex(PL_FPDF_UTIL.sha256_digest(NULL, p_pdf));
  END IF;

  -- 3. nível exigido, antes de qualquer conta
  IF l_nivel = 'A' AND (p_require = 'B' OR p_key IS NOT NULL) THEN
    RETURN carimbo_vf_fim('INSUFFICIENT_LEVEL');
  END IF;
  IF l_nivel = 'B' AND p_key IS NULL THEN
    RETURN carimbo_vf_fim('KEY_REQUIRED');
  END IF;

  -- 4. tamanho e %%EOF do original
  IF l_tot < l_tam THEN
    RETURN carimbo_vf_fim('TRUNCATED');
  END IF;
  l_fim := RTRIM(carimbo_sombra(DBMS_LOB.SUBSTR(p_pdf, LEAST(64, l_tam),
                                               l_tam - LEAST(64, l_tam) + 1)),
                 CHR(13) || CHR(10));
  IF l_fim IS NULL OR SUBSTR(l_fim, -5) != '%%EOF' THEN
    RETURN carimbo_vf_fim('TRUNCATED');
  END IF;

  -- 5. hash do original
  IF NOT carimbo_iguais(l_horig, l_hash) THEN
    RETURN carimbo_vf_fim('HASH_MISMATCH');
  END IF;

  -- 6. MAC, sobre a canônica e o original
  IF l_nivel = 'B' THEN
    IF NOT carimbo_iguais(carimbo_hex(PL_FPDF_UTIL.hmac_sha256(
             p_key, carimbo_canonica(l_tam, l_hash, l_data, o), p_pdf, l_tam)), l_mac) THEN
      RETURN carimbo_vf_fim('AUTHENTICATION_FAILED');
    END IF;
  END IF;

  -- 7. a revisão gerada de novo, comparada só na extensão dela
  BEGIN
    l_orig := carimbo_prefixo(p_pdf, l_tam);
    l_dorig := carimbo_carrega(l_orig);
    l_rev := carimbo_revisao(l_orig, l_dorig, o, l_nivel, l_hash, l_mac, l_data);
    l_ok := l_tot >= l_tam + DBMS_LOB.GETLENGTH(l_rev)
            AND DBMS_LOB.COMPARE(p_pdf, l_rev, DBMS_LOB.GETLENGTH(l_rev), l_tam + 1, 1) = 0;
  EXCEPTION
    WHEN OTHERS THEN
      l_ok := FALSE;
  END;
  IF l_orig IS NOT NULL AND DBMS_LOB.ISTEMPORARY(l_orig) = 1 THEN
    DBMS_LOB.FREETEMPORARY(l_orig);
  END IF;
  IF NOT l_ok THEN
    RETURN carimbo_vf_fim('STAMP_MODIFIED');
  END IF;

  -- 8. bytes depois da revisão do carimbo
  IF l_tot > l_tam + DBMS_LOB.GETLENGTH(l_rev) THEN
    DBMS_LOB.FREETEMPORARY(l_rev);
    RETURN carimbo_vf_fim('LATER_REVISION');
  END IF;
  DBMS_LOB.FREETEMPORARY(l_rev);
  RETURN carimbo_vf_fim('OK');
END VerifyStamp;

--------------------------------------------------------------------------------
-- Carimbo de status (HU-11): Aprovado, Cancelado, Rascunho...
--
-- Um montador só de operadores para os dois caminhos: o documento em geração
-- (StatusStamp, na página corrente) e o PDF carregado (AddStatusStamp, pelo
-- OutputModifiedPDF). O desenho é feito no espaço de LEITURA da página —
-- largura e altura como o leitor mostra — e, se a página tem /Rotate, uma
-- matriz leva esse espaço ao da página crua. Assim o carimbo sai sempre de pé.
--
-- Tudo em pontos. Os códigos de erro são -20910 a -20919, um assunto só, como
-- exige o check_error_codes.py.
--------------------------------------------------------------------------------

-- número na sintaxe do fluxo de conteúdo, com duas casas
FUNCTION sts_n(p_v IN NUMBER) RETURN VARCHAR2 IS
BEGIN
  RETURN TO_CHAR(ROUND(NVL(p_v, 0), 2), 'TM9', co_nls_num);
END sts_n;

-- retângulo de canto arredondado: quatro retas e quatro arcos de Bézier, com a
-- constante 0,5523 do quarto de círculo. Raio zero é o 're' comum.
FUNCTION sts_ret(p_x IN NUMBER, p_y IN NUMBER, p_w IN NUMBER, p_h IN NUMBER,
                 p_r IN NUMBER) RETURN VARCHAR2 IS
  l_r NUMBER := LEAST(GREATEST(NVL(p_r, 0), 0), p_w / 2, p_h / 2);
  l_c NUMBER := l_r * 0.5523;
BEGIN
  IF l_r <= 0 THEN
    RETURN sts_n(p_x) || ' ' || sts_n(p_y) || ' ' || sts_n(p_w) || ' '
        || sts_n(p_h) || ' re ';
  END IF;
  RETURN sts_n(p_x + l_r) || ' ' || sts_n(p_y) || ' m '
      || sts_n(p_x + p_w - l_r) || ' ' || sts_n(p_y) || ' l '
      || sts_n(p_x + p_w - l_r + l_c) || ' ' || sts_n(p_y) || ' '
      || sts_n(p_x + p_w) || ' ' || sts_n(p_y + l_r - l_c) || ' '
      || sts_n(p_x + p_w) || ' ' || sts_n(p_y + l_r) || ' c '
      || sts_n(p_x + p_w) || ' ' || sts_n(p_y + p_h - l_r) || ' l '
      || sts_n(p_x + p_w) || ' ' || sts_n(p_y + p_h - l_r + l_c) || ' '
      || sts_n(p_x + p_w - l_r + l_c) || ' ' || sts_n(p_y + p_h) || ' '
      || sts_n(p_x + p_w - l_r) || ' ' || sts_n(p_y + p_h) || ' c '
      || sts_n(p_x + l_r) || ' ' || sts_n(p_y + p_h) || ' l '
      || sts_n(p_x + l_r - l_c) || ' ' || sts_n(p_y + p_h) || ' '
      || sts_n(p_x) || ' ' || sts_n(p_y + p_h - l_r + l_c) || ' '
      || sts_n(p_x) || ' ' || sts_n(p_y + p_h - l_r) || ' c '
      || sts_n(p_x) || ' ' || sts_n(p_y + l_r) || ' l '
      || sts_n(p_x) || ' ' || sts_n(p_y + l_r - l_c) || ' '
      || sts_n(p_x + l_r - l_c) || ' ' || sts_n(p_y) || ' '
      || sts_n(p_x + l_r) || ' ' || sts_n(p_y) || ' c h ';
END sts_ret;

-- círculo de centro (0, 0): quatro arcos de Bézier
FUNCTION sts_circ(p_r IN NUMBER) RETURN VARCHAR2 IS
  l_c NUMBER := p_r * 0.5523;
BEGIN
  RETURN sts_n(p_r) || ' 0 m '
      || sts_n(p_r) || ' ' || sts_n(l_c) || ' ' || sts_n(l_c) || ' '
      || sts_n(p_r) || ' 0 ' || sts_n(p_r) || ' c '
      || sts_n(-l_c) || ' ' || sts_n(p_r) || ' ' || sts_n(-p_r) || ' '
      || sts_n(l_c) || ' ' || sts_n(-p_r) || ' 0 c '
      || sts_n(-p_r) || ' ' || sts_n(-l_c) || ' ' || sts_n(-l_c) || ' '
      || sts_n(-p_r) || ' 0 ' || sts_n(-p_r) || ' c '
      || sts_n(l_c) || ' ' || sts_n(-p_r) || ' ' || sts_n(p_r) || ' '
      || sts_n(-l_c) || ' ' || sts_n(p_r) || ' 0 c h ';
END sts_circ;

-- matriz de rotação, em graus, no sentido anti-horário
FUNCTION sts_giro(p_graus IN NUMBER) RETURN VARCHAR2 IS
  l_a NUMBER := NVL(p_graus, 0) * 3.14159265358979 / 180;
BEGIN
  RETURN TO_CHAR(ROUND(COS(l_a), 5), 'TM9', co_nls_num) || ' '
      || TO_CHAR(ROUND(SIN(l_a), 5), 'TM9', co_nls_num) || ' '
      || TO_CHAR(ROUND(-SIN(l_a), 5), 'TM9', co_nls_num) || ' '
      || TO_CHAR(ROUND(COS(l_a), 5), 'TM9', co_nls_num) || ' 0 0 cm ';
END sts_giro;

-- largura de um texto em Helvetica, normal ou negrito
FUNCTION sts_larg(p_txt IN VARCHAR2, p_corpo IN NUMBER, p_bold IN BOOLEAN)
  RETURN NUMBER IS
BEGIN
  RETURN ovl_largura(p_txt, p_corpo, 'Helvetica', p_bold);
END sts_larg;

-- um texto numa posição, em coordenadas já giradas
FUNCTION sts_txt(p_fonte IN VARCHAR2, p_corpo IN NUMBER, p_x IN NUMBER,
                 p_y IN NUMBER, p_txt IN VARCHAR2) RETURN VARCHAR2 IS
BEGIN
  RETURN 'BT /' || p_fonte || ' ' || sts_n(p_corpo) || ' Tf ' || sts_n(p_x)
      || ' ' || sts_n(p_y) || ' Td (' || p_texto_pdf(p_txt) || ') Tj ET ';
END sts_txt;

-- corpo do título quando não foi pedido: carimbo 30, selo 14; a faixa ajusta o
-- texto a 62% da diagonal da página, até 200 pontos
FUNCTION sts_corpo(p_c IN sts_cfg, p_lv IN NUMBER, p_av IN NUMBER)
  RETURN NUMBER IS
BEGIN
  IF p_c.tamanho IS NOT NULL THEN
    RETURN p_c.tamanho;
  END IF;
  RETURN CASE p_c.estilo
           WHEN 'selo' THEN 14
           WHEN 'faixa' THEN
             LEAST(200, SQRT(p_lv * p_lv + p_av * p_av) * 0.62
                        / GREATEST(sts_larg(p_c.texto, 1, TRUE), 0.001))
           ELSE 30
         END;
END sts_corpo;

-- As opacidades que o desenho usa: a do carimbo, a do fundo e a do X. Quem
-- monta o /ExtGState precisa da lista antes de desenhar.
FUNCTION sts_opacidades(p_c IN sts_cfg) RETURN tn IS
  l_o tn;
BEGIN
  l_o(1) := p_c.opac;
  IF p_c.fundo THEN
    l_o(l_o.COUNT + 1) := 0.7;
  END IF;
  IF p_c.riscado THEN
    l_o(l_o.COUNT + 1) := ROUND(p_c.opac * 0.6, 2);
  END IF;
  RETURN l_o;
END sts_opacidades;

-- O OutputModifiedPDF monta os operadores de uma página num VARCHAR2 de 32
-- KB. Marca d'água, overlays e carimbos somados podem passar disso, e o
-- ORA-06502 que viria não diria o que fazer.
PROCEDURE sts_acrescentar(p_ops IN OUT NOCOPY VARCHAR2, p_novo IN VARCHAR2) IS
BEGIN
  IF NVL(LENGTHB(p_ops), 0) + NVL(LENGTHB(p_novo), 0) > 32767 THEN
    raise_application_error(-20917,
      'Desenho da página excede 32 KB: use menos carimbos por página ou '
      || 'desligue a textura');
  END IF;
  p_ops := p_ops || p_novo;
END sts_acrescentar;

--------------------------------------------------------------------------------
-- sts_desenho: os operadores de um carimbo
--
-- p_lv, p_av   largura e altura de leitura; NULL calcula de p_w, p_h e p_rot
-- p_rot        /Rotate da página (0, 90, 180, 270)
-- p_w, p_h     largura e altura da página crua (MediaBox)
-- p_fb, p_fr   nomes de recurso da Helvetica negrito e normal
--------------------------------------------------------------------------------
FUNCTION sts_desenho(p_c IN sts_cfg, p_lv IN NUMBER, p_av IN NUMBER,
                     p_rot IN NUMBER, p_w IN NUMBER, p_h IN NUMBER,
                     p_fb IN VARCHAR2, p_fr IN VARCHAR2) RETURN VARCHAR2 IS
  co_mm   CONSTANT NUMBER := 72 / 25.4;
  co_marg CONSTANT NUMBER := 34;              -- 12 mm da borda, nos atalhos
  l_rot   PLS_INTEGER := MOD(MOD(ROUND(NVL(p_rot, 0) / 90) * 90, 360) + 360, 360);
  l_lv    NUMBER := p_lv;
  l_av    NUMBER := p_av;
  l_s     NUMBER;                             -- corpo do título
  l_ls    NUMBER;                             -- corpo das linhas de apoio
  l_tw    NUMBER;                             -- largura do título
  l_ang   NUMBER;
  l_w     NUMBER;                             -- caixa do desenho, sem giro
  l_alt   NUMBER;
  l_x0    NUMBER;
  l_y0    NUMBER;
  l_cx    NUMBER;                             -- centro, no espaço de leitura
  l_cy    NUMBER;
  l_ex    NUMBER;
  l_ey    NUMBER;
  l_ri    NUMBER;                             -- selo: raio interno e externo
  l_re    NUMBER;
  l_ty    NUMBER;
  l_cor   VARCHAR2(60);
  l_out   VARCHAR2(32767);
  l_sem   NUMBER;
  l_aux   NUMBER;

  -- gerador congruencial com semente fixa: o mesmo documento sai sempre com
  -- os mesmos bytes, o que o carimbo de integridade e os testes exigem.
  -- DBMS_RANDOM.SEED mexeria no gerador da sessão de quem chama.
  FUNCTION sts_sorteio RETURN NUMBER IS
  BEGIN
    l_sem := MOD(l_sem * 1103515245 + 12345, 2147483648);
    RETURN l_sem / 2147483648;
  END sts_sorteio;

  -- n com uma casa: o desgaste tem centenas de pontos, e a segunda casa só
  -- engordaria o fluxo
  FUNCTION sts_n1(p_v IN NUMBER) RETURN VARCHAR2 IS
  BEGIN
    RETURN TO_CHAR(ROUND(p_v, 1), 'TM9', co_nls_num);
  END sts_n1;

  -- Desgaste: recorte par-ímpar (W*) de um retângulo maior que o desenho,
  -- menos pontos e riscos. O carimbo só deixa de ser pintado ali; o conteúdo
  -- de baixo não é apagado.
  FUNCTION sts_desgaste RETURN VARCHAR2 IS
    l_u   NUMBER := LEAST(l_s, 40);
    l_qt  PLS_INTEGER := LEAST(300, GREATEST(40,
                           ROUND(l_w * l_alt / (l_u * l_u * 0.067))));
    l_r   VARCHAR2(32767);
    l_px  NUMBER;
    l_py  NUMBER;
    l_t   NUMBER;
    l_a   NUMBER;
    l_dx  NUMBER;
    l_dy  NUMBER;
    l_nx  NUMBER;
    l_ny  NUMBER;
  BEGIN
    l_r := sts_n(l_x0 - 6) || ' ' || sts_n(l_y0 - 6) || ' '
        || sts_n(l_w + 12) || ' ' || sts_n(l_alt + 12) || ' re ';
    FOR i IN 1 .. l_qt LOOP
      l_px := l_x0 + sts_sorteio * l_w;
      l_py := l_y0 + sts_sorteio * l_alt;
      l_t  := l_u * (0.025 + 0.075 * sts_sorteio);
      l_r  := l_r || sts_n1(l_px) || ' ' || sts_n1(l_py) || ' ' || sts_n1(l_t) || ' '
           || sts_n1(l_t) || ' re ';
    END LOOP;
    FOR i IN 1 .. 10 LOOP                     -- riscos finos
      l_px := l_x0 + sts_sorteio * l_w;
      l_py := l_y0 + sts_sorteio * l_alt;
      l_t  := l_u * (0.2 + 0.4 * sts_sorteio);
      l_a  := sts_sorteio * 3.14159265358979;
      l_dx := COS(l_a) * l_t;
      l_dy := SIN(l_a) * l_t;
      l_nx := -SIN(l_a) * l_u * 0.025;
      l_ny := COS(l_a) * l_u * 0.025;
      l_r  := l_r || sts_n1(l_px) || ' ' || sts_n1(l_py) || ' m '
           || sts_n1(l_px + l_dx) || ' ' || sts_n1(l_py + l_dy) || ' l '
           || sts_n1(l_px + l_dx + l_nx) || ' ' || sts_n1(l_py + l_dy + l_ny) || ' l '
           || sts_n1(l_px + l_nx) || ' ' || sts_n1(l_py + l_ny) || ' l h ';
    END LOOP;
    RETURN l_r || 'W* n ';
  END sts_desgaste;

  -- texto ao longo de um arco do selo, um caractere por vez, cada um girado
  -- pela tangente. Em cima, lê-se da esquerda para a direita com o pé para
  -- dentro; embaixo, também da esquerda para a direita, com a cabeça para dentro.
  FUNCTION sts_arco(p_txt IN VARCHAR2, p_rc IN NUMBER, p_cima IN BOOLEAN)
    RETURN VARCHAR2 IS
    l_cs   NUMBER := l_s * 0.62;
    l_esp  NUMBER;
    l_tot  NUMBER := 0;
    l_rad  NUMBER;
    l_cur  NUMBER;
    l_cw   NUMBER;
    l_mid  NUMBER;
    l_t    NUMBER;
    l_g    NUMBER;
    l_px   NUMBER;
    l_py   NUMBER;
    l_ch   VARCHAR2(4 CHAR);
    l_r    VARCHAR2(32767);
  BEGIN
    IF p_txt IS NULL THEN
      RETURN NULL;
    END IF;
    FOR k IN 1 .. 2 LOOP                      -- 2ª volta: corpo reduzido
      l_esp := l_cs * 0.12;
      l_tot := sts_larg(p_txt, l_cs, TRUE) + (LENGTH(p_txt) - 1) * l_esp;
      l_rad := CASE WHEN p_cima THEN p_rc - l_cs * 0.36 ELSE p_rc + l_cs * 0.36 END;
      EXIT WHEN l_tot / l_rad <= 2.7;         -- até uns 155 graus de arco
      l_cs := l_cs * 2.7 * l_rad / l_tot;
    END LOOP;
    l_cur := -l_tot / 2 / l_rad;
    l_r := 'BT /' || p_fb || ' ' || sts_n(l_cs) || ' Tf ';
    FOR i IN 1 .. LENGTH(p_txt) LOOP
      l_ch  := SUBSTR(p_txt, i, 1);
      l_cw  := sts_larg(l_ch, l_cs, TRUE);
      l_mid := l_cur + l_cw / 2 / l_rad;
      IF p_cima THEN
        l_t := 3.14159265358979 / 2 - l_mid;
        l_g := l_t - 3.14159265358979 / 2;
      ELSE
        l_t := -3.14159265358979 / 2 + l_mid;
        l_g := l_t + 3.14159265358979 / 2;
      END IF;
      l_px := l_rad * COS(l_t) - l_cw / 2 * COS(l_g);
      l_py := l_rad * SIN(l_t) - l_cw / 2 * SIN(l_g);
      l_r := l_r
          || TO_CHAR(ROUND(COS(l_g), 4), 'TM9', co_nls_num) || ' '
          || TO_CHAR(ROUND(SIN(l_g), 4), 'TM9', co_nls_num) || ' '
          || TO_CHAR(ROUND(-SIN(l_g), 4), 'TM9', co_nls_num) || ' '
          || TO_CHAR(ROUND(COS(l_g), 4), 'TM9', co_nls_num) || ' '
          || sts_n(l_px) || ' ' || sts_n(l_py) || ' Tm ('
          || p_texto_pdf(l_ch) || ') Tj ';
      l_cur := l_cur + (l_cw + l_esp) / l_rad;
    END LOOP;
    RETURN l_r || 'ET ';
  END sts_arco;
BEGIN
  IF l_lv IS NULL THEN
    l_lv := CASE WHEN l_rot IN (90, 270) THEN p_h ELSE p_w END;
    l_av := CASE WHEN l_rot IN (90, 270) THEN p_w ELSE p_h END;
  END IF;
  l_s   := sts_corpo(p_c, l_lv, l_av);
  l_tw  := sts_larg(p_c.texto, l_s, TRUE);
  l_cor := sts_n(p_c.r) || ' ' || sts_n(p_c.g) || ' ' || sts_n(p_c.b);
  l_sem := NVL(p_c.semente, 1217);

  -- ── a caixa do desenho, centrada na origem ───────────────────────────────
  IF p_c.estilo = 'carimbo' THEN
    l_ls := GREATEST(6, l_s * 0.28);
    l_w  := l_tw;
    FOR i IN 1 .. p_c.linhas.COUNT LOOP
      l_w := GREATEST(l_w, sts_larg(p_c.linhas(i), l_ls, FALSE));
    END LOOP;
    l_w   := l_w + 2 * l_s * 0.55;
    l_alt := l_s * 0.35 + l_s * 0.72
          + CASE WHEN p_c.linhas.COUNT > 0
                 THEN l_s * 0.2 + l_ls * 1.4 + (p_c.linhas.COUNT - 1) * l_ls * 1.3
                      + l_ls * 0.5 + l_s * 0.3
                 ELSE l_s * 0.38 END;
  ELSIF p_c.estilo = 'selo' THEN
    l_ri  := l_tw / 2 + l_s * 0.45;
    l_re  := l_ri + l_s * 1.45;
    l_w   := 2 * l_re;
    l_alt := 2 * l_re;
  ELSE                                        -- faixa
    l_ls  := GREATEST(6, l_s * 0.16);
    l_w   := l_tw + l_s * 0.36;
    l_alt := l_s * 1.33 + p_c.linhas.COUNT * l_ls * 1.4;
  END IF;
  l_x0 := -l_w / 2;
  l_y0 := -l_alt / 2;

  -- ── ângulo e centro ───────────────────────────────────────────────────────
  l_ang := CASE WHEN p_c.angulo IS NOT NULL THEN p_c.angulo
                WHEN p_c.estilo = 'faixa'
                THEN ATAN2(l_av, l_lv) * 180 / 3.14159265358979
                ELSE 12 END;
  l_aux := l_ang * 3.14159265358979 / 180;
  l_ex  := (ABS(l_w * COS(l_aux)) + ABS(l_alt * SIN(l_aux))) / 2;
  l_ey  := (ABS(l_w * SIN(l_aux)) + ABS(l_alt * COS(l_aux))) / 2;
  CASE p_c.pos
    WHEN 'topo-direita'  THEN l_cx := l_lv - co_marg - l_ex; l_cy := l_av - co_marg - l_ey;
    WHEN 'topo-esquerda' THEN l_cx := co_marg + l_ex;        l_cy := l_av - co_marg - l_ey;
    WHEN 'base-direita'  THEN l_cx := l_lv - co_marg - l_ex; l_cy := co_marg + l_ey;
    WHEN 'base-esquerda' THEN l_cx := co_marg + l_ex;        l_cy := co_marg + l_ey;
    WHEN 'XY'            THEN l_cx := p_c.pos_x * co_mm;     l_cy := l_av - p_c.pos_y * co_mm;
    ELSE                      l_cx := l_lv / 2;              l_cy := l_av / 2;
  END CASE;
  IF l_cx < 0 OR l_cx > l_lv OR l_cy < 0 OR l_cy > l_av THEN
    raise_application_error(-20918,
      'Centro do carimbo fora da página: ' || sts_n(l_cx / co_mm) || ' x '
      || sts_n((l_av - l_cy) / co_mm) || ' mm numa página de '
      || sts_n(l_lv / co_mm) || ' x ' || sts_n(l_av / co_mm) || ' mm');
  END IF;

  -- ── da leitura para a página crua ─────────────────────────────────────────
  l_out := 'q ' || CASE l_rot
                     WHEN 90  THEN '0 1 -1 0 ' || sts_n(p_w) || ' 0 cm '
                     WHEN 180 THEN '-1 0 0 -1 ' || sts_n(p_w) || ' ' || sts_n(p_h) || ' cm '
                     WHEN 270 THEN '0 -1 1 0 0 ' || sts_n(p_h) || ' cm '
                   END;

  -- o X de canto a canto, antes do carimbo para ficar por baixo dele
  IF p_c.riscado THEN
    l_out := l_out || 'q /' || ovl_gs_nome(ROUND(p_c.opac * 0.6, 2)) || ' gs '
          || l_cor || ' RG 2 w 1 J 28 28 m ' || sts_n(l_lv - 28) || ' '
          || sts_n(l_av - 28) || ' l S 28 ' || sts_n(l_av - 28) || ' m '
          || sts_n(l_lv - 28) || ' 28 l S Q ';
  END IF;

  l_out := l_out || 'q 1 0 0 1 ' || sts_n(l_cx) || ' ' || sts_n(l_cy) || ' cm '
        || sts_giro(l_ang);

  -- fundo branco semitransparente, para tabela densa
  IF p_c.fundo THEN
    l_out := l_out || 'q /' || ovl_gs_nome(0.7) || ' gs 1 1 1 rg '
          || CASE p_c.estilo
               WHEN 'selo' THEN sts_circ(l_re)
               WHEN 'faixa' THEN sts_ret(l_x0, l_y0, l_w, l_alt, 0)
               ELSE sts_ret(l_x0, l_y0, l_w, l_alt, p_c.raio)
             END || 'f Q ';
  END IF;

  l_out := l_out || '/' || ovl_gs_nome(p_c.opac) || ' gs ';
  IF p_c.textura THEN
    l_out := l_out || sts_desgaste;
  END IF;
  l_out := l_out || l_cor || ' RG ' || l_cor || ' rg ';

  -- ── o desenho ─────────────────────────────────────────────────────────────
  IF p_c.estilo = 'carimbo' THEN
    IF p_c.borda <> 'nenhuma' THEN
      l_out := l_out || sts_n(GREATEST(1.2, l_s * 0.085)) || ' w '
            || CASE WHEN p_c.borda = 'tracejada'
                    THEN '[' || sts_n(l_s * 0.2) || ' ' || sts_n(l_s * 0.1) || '] 0 d '
               END
            || sts_ret(l_x0, l_y0, l_w, l_alt, p_c.raio) || 'S ';
      IF p_c.borda = 'dupla' THEN
        l_aux := l_s * 0.13;
        l_out := l_out || sts_n(l_s * 0.03) || ' w '
              || sts_ret(l_x0 + l_aux, l_y0 + l_aux, l_w - 2 * l_aux,
                         l_alt - 2 * l_aux, GREATEST(p_c.raio - l_aux, 0)) || 'S ';
      END IF;
      l_out := l_out || '[] 0 d ';
    END IF;
    l_ty  := l_alt / 2 - l_s * 0.35 - l_s * 0.72;
    l_out := l_out || sts_txt(p_fb, l_s, -l_tw / 2, l_ty, p_c.texto);
    IF p_c.linhas.COUNT > 0 THEN
      l_out := l_out || sts_n(l_s * 0.025) || ' w '
            || sts_n(l_x0 + l_s * 0.33) || ' ' || sts_n(l_ty - l_s * 0.2) || ' m '
            || sts_n(-l_x0 - l_s * 0.33) || ' ' || sts_n(l_ty - l_s * 0.2) || ' l S ';
      FOR i IN 1 .. p_c.linhas.COUNT LOOP
        l_out := l_out || sts_txt(p_fr, l_ls,
                   -sts_larg(p_c.linhas(i), l_ls, FALSE) / 2,
                   l_ty - l_s * 0.2 - l_ls * 1.4 - (i - 1) * l_ls * 1.3,
                   p_c.linhas(i));
      END LOOP;
    END IF;

  ELSIF p_c.estilo = 'selo' THEN
    IF p_c.borda <> 'nenhuma' THEN
      l_out := l_out || sts_n(l_s * 0.18) || ' w '
            || CASE WHEN p_c.borda = 'tracejada'
                    THEN '[' || sts_n(l_s * 0.4) || ' ' || sts_n(l_s * 0.2) || '] 0 d '
               END
            || sts_circ(l_re) || 'S [] 0 d ';
      IF p_c.borda = 'dupla' THEN
        l_out := l_out || sts_n(l_s * 0.065) || ' w ' || sts_circ(l_re - l_s * 0.36) || 'S ';
      END IF;
    END IF;
    l_out := l_out || sts_n(l_s * 0.065) || ' w ' || sts_circ(l_ri) || 'S '
          || sts_txt(p_fb, l_s, -l_tw / 2, -l_s * 0.36, p_c.texto);
    IF p_c.linhas.COUNT >= 1 THEN
      l_out := l_out || sts_arco(p_c.linhas(1), (l_ri + l_re - l_s * 0.3) / 2, TRUE);
    END IF;
    IF p_c.linhas.COUNT >= 2 THEN
      l_out := l_out || sts_arco(p_c.linhas(2), (l_ri + l_re - l_s * 0.3) / 2, FALSE);
    END IF;

  ELSE                                        -- faixa
    l_ty := l_alt / 2 - l_s * 0.22 - l_s * 0.72;
    IF p_c.borda <> 'nenhuma' THEN
      l_out := l_out || sts_n(l_s * 0.027) || ' w '
            || CASE WHEN p_c.borda = 'tracejada'
                    THEN '[' || sts_n(l_s * 0.15) || ' ' || sts_n(l_s * 0.08) || '] 0 d '
               END
            || sts_n(l_x0) || ' ' || sts_n(l_alt / 2) || ' m '
            || sts_n(-l_x0) || ' ' || sts_n(l_alt / 2) || ' l S '
            || sts_n(l_x0) || ' ' || sts_n(l_ty - l_s * 0.22) || ' m '
            || sts_n(-l_x0) || ' ' || sts_n(l_ty - l_s * 0.22) || ' l S [] 0 d ';
      IF p_c.borda = 'dupla' THEN
        l_out := l_out || sts_n(l_s * 0.01) || ' w '
              || sts_n(l_x0) || ' ' || sts_n(l_alt / 2 - l_s * 0.06) || ' m '
              || sts_n(-l_x0) || ' ' || sts_n(l_alt / 2 - l_s * 0.06) || ' l S '
              || sts_n(l_x0) || ' ' || sts_n(l_ty - l_s * 0.16) || ' m '
              || sts_n(-l_x0) || ' ' || sts_n(l_ty - l_s * 0.16) || ' l S ';
      END IF;
    END IF;
    l_out := l_out || sts_txt(p_fb, l_s, -l_tw / 2, l_ty, p_c.texto);
    FOR i IN 1 .. p_c.linhas.COUNT LOOP
      l_out := l_out || sts_txt(p_fr, l_ls,
                 -sts_larg(p_c.linhas(i), l_ls, FALSE) / 2,
                 l_ty - l_s * 0.22 - i * l_ls * 1.4 + l_ls * 0.25,
                 p_c.linhas(i));
    END LOOP;
  END IF;

  RETURN l_out || 'Q Q' || CHR(10);
END sts_desenho;

--------------------------------------------------------------------------------
-- sts_config: o pedido validado e normalizado
--
-- Opção desconhecida é recusada, e não ignorada: 'colour' no lugar de 'color'
-- sairia na cor padrão sem aviso nenhum.
--------------------------------------------------------------------------------
FUNCTION sts_config(p_status    IN VARCHAR2,
                    p_options   IN JSON_OBJECT_T,
                    p_carregado IN BOOLEAN) RETURN sts_cfg IS
  l_c     sts_cfg;
  l_st    VARCHAR2(100) := UPPER(TRIM(p_status));
  l_en    BOOLEAN := FALSE;
  l_lang  VARCHAR2(10);
  l_cor   VARCHAR2(10);
  l_texto VARCHAR2(4000);
  l_chaves JSON_KEY_LIST;
  l_el    JSON_ELEMENT_T;
  l_arr   JSON_ARRAY_T;
  l_obj   JSON_OBJECT_T;
  l_v     VARCHAR2(4000);
  co_chaves CONSTANT VARCHAR2(400) :=
    ',text,language,style,color,angle,border,radius,opacity,size,lines,'
    || 'texture,seed,strike,background,position,pages,';

  -- a opção veio, e não é null
  FUNCTION sts_tem(p_k IN VARCHAR2) RETURN BOOLEAN IS
  BEGIN
    RETURN p_options IS NOT NULL AND p_options.has(p_k)
       AND NOT p_options.get(p_k).is_null;
  END sts_tem;

  -- o valor texto de uma opção; outro tipo é recusado com p_cod
  FUNCTION sts_texto_de(p_k IN VARCHAR2, p_cod IN PLS_INTEGER) RETURN VARCHAR2 IS
  BEGIN
    IF NOT p_options.get(p_k).is_string THEN
      raise_application_error(p_cod, 'Opção ' || p_k || ' tem de ser texto');
    END IF;
    RETURN p_options.get_string(p_k);
  END sts_texto_de;

  -- o valor numérico de uma opção, dentro de [p_min, p_max]
  FUNCTION sts_numero_de(p_k IN VARCHAR2, p_min IN NUMBER, p_max IN NUMBER)
    RETURN NUMBER IS
    l_n NUMBER;
  BEGIN
    IF NOT p_options.get(p_k).is_number THEN
      raise_application_error(-20914, 'Opção ' || p_k || ' tem de ser número');
    END IF;
    l_n := p_options.get_number(p_k);
    IF l_n < p_min OR l_n > p_max THEN
      raise_application_error(-20914, 'Opção ' || p_k || ' fora de '
        || TO_CHAR(p_min, 'TM9', co_nls_num) || '..'
        || TO_CHAR(p_max, 'TM9', co_nls_num) || ': '
        || TO_CHAR(l_n, 'TM9', co_nls_num));
    END IF;
    RETURN l_n;
  END sts_numero_de;

  -- o valor true/false de uma opção
  FUNCTION sts_logico_de(p_k IN VARCHAR2) RETURN BOOLEAN IS
  BEGIN
    IF NOT p_options.get(p_k).is_boolean THEN
      raise_application_error(-20912, 'Opção ' || p_k
        || ' tem de ser true ou false');
    END IF;
    RETURN p_options.get_boolean(p_k);
  END sts_logico_de;

  -- só WinAnsi: as fontes do carimbo são as core, como no resto do package
  PROCEDURE sts_winansi(p_t IN VARCHAR2, p_cod IN PLS_INTEGER, p_o IN VARCHAR2) IS
  BEGIN
    FOR i IN 1 .. NVL(LENGTH(p_t), 0) LOOP
      IF p_winansi_byte(SUBSTR(p_t, i, 1)) IS NULL THEN
        raise_application_error(p_cod, p_o || ': caractere fora de WinAnsi '
          || 'na posição ' || i);
      END IF;
    END LOOP;
  END sts_winansi;
BEGIN
  -- ── status: português ou inglês ──────────────────────────────────────────
  l_c.status := CASE l_st
    WHEN 'APROVADO' THEN 'APROVADO'         WHEN 'APPROVED' THEN 'APROVADO'
    WHEN 'REPROVADO' THEN 'REPROVADO'       WHEN 'REJECTED' THEN 'REPROVADO'
    WHEN 'CANCELADO' THEN 'CANCELADO'       WHEN 'VOID' THEN 'CANCELADO'
    WHEN 'CANCELLED' THEN 'CANCELADO'       WHEN 'CANCELED' THEN 'CANCELADO'
    WHEN 'RASCUNHO' THEN 'RASCUNHO'         WHEN 'DRAFT' THEN 'RASCUNHO'
    WHEN 'PAGO' THEN 'PAGO'                 WHEN 'PAID' THEN 'PAGO'
    WHEN 'CONFIDENCIAL' THEN 'CONFIDENCIAL' WHEN 'CONFIDENTIAL' THEN 'CONFIDENCIAL'
    WHEN 'VENCIDO' THEN 'VENCIDO'           WHEN 'EXPIRED' THEN 'VENCIDO'
    WHEN 'PERSONALIZADO' THEN 'PERSONALIZADO' WHEN 'CUSTOM' THEN 'PERSONALIZADO'
  END;
  IF l_c.status IS NULL THEN
    raise_application_error(-20910, 'Status desconhecido: ' || SUBSTR(p_status, 1, 40)
      || '. Use APROVADO, REPROVADO, CANCELADO, RASCUNHO, PAGO, CONFIDENCIAL, '
      || 'VENCIDO ou PERSONALIZADO');
  END IF;
  l_en := l_st IN ('APPROVED', 'REJECTED', 'VOID', 'CANCELLED', 'CANCELED',
                   'DRAFT', 'PAID', 'CONFIDENTIAL', 'EXPIRED', 'CUSTOM');

  -- ── opção desconhecida ────────────────────────────────────────────────────
  IF p_options IS NOT NULL THEN
    l_chaves := p_options.get_keys;
    IF l_chaves IS NOT NULL THEN
      FOR i IN 1 .. l_chaves.COUNT LOOP
        IF INSTR(co_chaves, ',' || l_chaves(i) || ',') = 0 THEN
          raise_application_error(-20912, 'Opção desconhecida: '
            || SUBSTR(l_chaves(i), 1, 40));
        END IF;
      END LOOP;
    END IF;
  END IF;
  IF NOT p_carregado AND sts_tem('pages') THEN
    raise_application_error(-20912, 'Opção pages só vale no AddStatusStamp: o '
      || 'StatusStamp desenha na página corrente');
  END IF;

  -- ── idioma e texto ────────────────────────────────────────────────────────
  l_lang := CASE WHEN sts_tem('language') THEN LOWER(sts_texto_de('language', -20912))
                 WHEN l_en THEN 'en' ELSE 'pt-br' END;
  IF l_lang NOT IN ('pt-br', 'en') THEN
    raise_application_error(-20912, 'Opção language: use pt-BR ou en');
  END IF;
  l_en := l_lang = 'en';

  IF sts_tem('text') THEN
    l_texto := TRIM(sts_texto_de('text', -20911));
  ELSIF l_c.status = 'PERSONALIZADO' THEN
    raise_application_error(-20910, 'Status PERSONALIZADO exige a opção text');
  ELSE
    l_texto := CASE l_c.status
      WHEN 'APROVADO'     THEN CASE WHEN l_en THEN 'APPROVED' ELSE 'APROVADO' END
      WHEN 'REPROVADO'    THEN CASE WHEN l_en THEN 'REJECTED' ELSE 'REPROVADO' END
      WHEN 'CANCELADO'    THEN CASE WHEN l_en THEN 'VOID' ELSE 'CANCELADO' END
      WHEN 'RASCUNHO'     THEN CASE WHEN l_en THEN 'DRAFT' ELSE 'RASCUNHO' END
      WHEN 'PAGO'         THEN CASE WHEN l_en THEN 'PAID' ELSE 'PAGO' END
      WHEN 'CONFIDENCIAL' THEN CASE WHEN l_en THEN 'CONFIDENTIAL' ELSE 'CONFIDENCIAL' END
      WHEN 'VENCIDO'      THEN CASE WHEN l_en THEN 'EXPIRED' ELSE 'VENCIDO' END
    END;
  END IF;
  IF l_texto IS NULL OR LENGTH(l_texto) > 30 THEN
    raise_application_error(-20911, 'Texto do carimbo vazio ou com mais de 30 '
      || 'caracteres');
  END IF;
  sts_winansi(l_texto, -20911, 'Texto do carimbo');
  l_c.texto := l_texto;

  -- ── estilo, cor e acessórios: os padrões vêm do status ────────────────────
  l_c.estilo := CASE l_c.status WHEN 'RASCUNHO' THEN 'faixa' ELSE 'carimbo' END;
  IF sts_tem('style') THEN
    l_v := LOWER(sts_texto_de('style', -20912));
    l_c.estilo := CASE l_v WHEN 'carimbo' THEN 'carimbo' WHEN 'stamp' THEN 'carimbo'
                           WHEN 'selo' THEN 'selo'       WHEN 'seal' THEN 'selo'
                           WHEN 'faixa' THEN 'faixa'     WHEN 'band' THEN 'faixa' END;
    IF l_c.estilo IS NULL THEN
      raise_application_error(-20912, 'Opção style: use carimbo, selo ou faixa');
    END IF;
  END IF;

  l_cor := CASE l_c.status
             WHEN 'APROVADO' THEN '1E7B34' WHEN 'PAGO' THEN '1E7B34'
             WHEN 'RASCUNHO' THEN '6B7280'
             WHEN 'CONFIDENCIAL' THEN '1F4E9C' WHEN 'PERSONALIZADO' THEN '1F4E9C'
             ELSE 'C62828' END;
  IF sts_tem('color') THEN
    l_cor := UPPER(LTRIM(sts_texto_de('color', -20913), '#'));
    IF NOT REGEXP_LIKE(l_cor, '^[0-9A-F]{6}$') THEN
      raise_application_error(-20913, 'Opção color: use hexadecimal RRGGBB, '
        || 'como 1E7B34');
    END IF;
  END IF;
  l_c.r := TO_NUMBER(SUBSTR(l_cor, 1, 2), 'XX') / 255;
  l_c.g := TO_NUMBER(SUBSTR(l_cor, 3, 2), 'XX') / 255;
  l_c.b := TO_NUMBER(SUBSTR(l_cor, 5, 2), 'XX') / 255;

  IF sts_tem('angle') THEN
    l_c.angulo := sts_numero_de('angle', -90, 90);
  END IF;

  l_c.borda := CASE l_c.estilo WHEN 'faixa' THEN 'simples' ELSE 'dupla' END;
  IF sts_tem('border') THEN
    l_v := LOWER(sts_texto_de('border', -20912));
    l_c.borda := CASE l_v WHEN 'simples' THEN 'simples' WHEN 'single' THEN 'simples'
                          WHEN 'dupla' THEN 'dupla'     WHEN 'double' THEN 'dupla'
                          WHEN 'tracejada' THEN 'tracejada' WHEN 'dashed' THEN 'tracejada'
                          WHEN 'nenhuma' THEN 'nenhuma' WHEN 'none' THEN 'nenhuma' END;
    IF l_c.borda IS NULL THEN
      raise_application_error(-20912, 'Opção border: use simples, dupla, '
        || 'tracejada ou nenhuma');
    END IF;
  END IF;

  l_c.raio := CASE WHEN sts_tem('radius') THEN sts_numero_de('radius', 0, 40) ELSE 8 END;
  l_c.opac := CASE WHEN sts_tem('opacity') THEN sts_numero_de('opacity', 0.05, 1)
                   WHEN l_c.estilo = 'faixa' THEN 0.18 ELSE 0.85 END;
  IF sts_tem('size') THEN
    l_c.tamanho := CASE l_c.estilo
                     WHEN 'selo' THEN sts_numero_de('size', 8, 60)
                     WHEN 'faixa' THEN sts_numero_de('size', 20, 300)
                     ELSE sts_numero_de('size', 10, 120) END;
  END IF;

  l_c.textura := CASE WHEN sts_tem('texture') THEN sts_logico_de('texture')
                      ELSE l_c.status = 'CANCELADO' END;
  l_c.riscado := CASE WHEN sts_tem('strike') THEN sts_logico_de('strike')
                      ELSE l_c.status = 'CANCELADO' END;
  l_c.fundo   := CASE WHEN sts_tem('background') THEN sts_logico_de('background')
                      ELSE FALSE END;
  IF sts_tem('seed') THEN
    l_c.semente := TRUNC(sts_numero_de('seed', 0, 2147483646));
  END IF;

  -- ── linhas de apoio ───────────────────────────────────────────────────────
  IF sts_tem('lines') THEN
    l_el := p_options.get('lines');
    IF NOT l_el.is_array THEN
      raise_application_error(-20915, 'Opção lines tem de ser uma lista de textos');
    END IF;
    l_arr := TREAT(l_el AS JSON_ARRAY_T);
    IF l_arr.get_size > CASE WHEN l_c.estilo = 'selo' THEN 2 ELSE 3 END THEN
      raise_application_error(-20915, 'Opção lines: no máximo '
        || CASE WHEN l_c.estilo = 'selo' THEN '2 linhas no selo' ELSE '3 linhas' END);
    END IF;
    FOR i IN 0 .. l_arr.get_size - 1 LOOP
      IF NOT l_arr.get(i).is_string THEN
        raise_application_error(-20915, 'Opção lines: a linha ' || (i + 1)
          || ' não é texto');
      END IF;
      l_v := TRIM(l_arr.get_string(i));
      IF l_v IS NULL OR LENGTH(l_v) > 60 THEN
        raise_application_error(-20915, 'Opção lines: a linha ' || (i + 1)
          || ' está vazia ou tem mais de 60 caracteres');
      END IF;
      sts_winansi(l_v, -20915, 'Linha ' || (i + 1));
      l_c.linhas(i + 1) := l_v;
    END LOOP;
  END IF;

  -- ── posição ───────────────────────────────────────────────────────────────
  l_c.pos := 'centro';
  IF sts_tem('position') THEN
    l_el := p_options.get('position');
    IF l_el.is_object THEN
      l_obj := TREAT(l_el AS JSON_OBJECT_T);
      IF NOT (l_obj.has('x') AND l_obj.has('y'))
         OR NOT l_obj.get('x').is_number OR NOT l_obj.get('y').is_number THEN
        raise_application_error(-20912, 'Opção position: {x, y} em mm, '
          || 'os dois números');
      END IF;
      l_c.pos   := 'XY';
      l_c.pos_x := l_obj.get_number('x');
      l_c.pos_y := l_obj.get_number('y');
      IF l_c.pos_x < 0 OR l_c.pos_y < 0 THEN
        raise_application_error(-20918, 'Opção position: x e y não podem ser '
          || 'negativos');
      END IF;
    ELSIF l_el.is_string THEN
      l_v := LOWER(p_options.get_string('position'));
      l_c.pos := CASE l_v
        WHEN 'centro' THEN 'centro'               WHEN 'center' THEN 'centro'
        WHEN 'topo-direita' THEN 'topo-direita'   WHEN 'top-right' THEN 'topo-direita'
        WHEN 'topo-esquerda' THEN 'topo-esquerda' WHEN 'top-left' THEN 'topo-esquerda'
        WHEN 'base-direita' THEN 'base-direita'   WHEN 'bottom-right' THEN 'base-direita'
        WHEN 'base-esquerda' THEN 'base-esquerda' WHEN 'bottom-left' THEN 'base-esquerda'
      END;
      IF l_c.pos IS NULL THEN
        raise_application_error(-20912, 'Opção position: use centro, '
          || 'topo-direita, topo-esquerda, base-direita, base-esquerda ou {x, y}');
      END IF;
    ELSE
      raise_application_error(-20912, 'Opção position: texto ou {x, y}');
    END IF;
  END IF;

  -- ── páginas: só no PDF carregado ──────────────────────────────────────────
  IF p_carregado THEN
    l_v := 'ALL';
    IF sts_tem('pages') THEN
      l_v := sts_texto_de('pages', -20912);
    END IF;
    l_c.paginas := parse_page_range(l_v, g_loaded_page_count);
  END IF;
  RETURN l_c;
END sts_config;

--------------------------------------------------------------------------------
-- StatusStamp: o carimbo na página corrente do documento em geração
--
-- As fontes são registradas pelo SetFont, que é quem dá o nome /Fn do recurso;
-- tudo acontece dentro de q ... Q, e o Q devolve ao fluxo a fonte, as cores e
-- a espessura de antes. As variáveis do package que o SetFont mexeu voltam à
-- mão, para o próximo Cell não achar que a fonte mudou.
--------------------------------------------------------------------------------
PROCEDURE StatusStamp(p_status  IN VARCHAR2,
                      p_options IN JSON_OBJECT_T DEFAULT NULL) IS
  l_c     sts_cfg;
  l_fam   word := FontFamily;
  l_est   word := FontStyle;
  l_pt    NUMBER := FontSizePt;
  l_fs    NUMBER := FontSize;
  l_cf    recFont := CurrentFont;
  l_fb    VARCHAR2(20);
  l_fr    VARCHAR2(20);
  l_opcs  tn;
  l_ops   VARCHAR2(32767);
BEGIN
  IF NVL(page, 0) = 0 OR NVL(state, 0) <> 2 THEN
    raise_application_error(-20916, 'StatusStamp sem página aberta: chame '
      || 'AddPage antes');
  END IF;
  l_c := sts_config(p_status, p_options, FALSE);

  p_out('q');
  SetFont('helvetica', 'B', 12);
  l_fb := 'F' || CurrentFont.i;
  SetFont('helvetica', '', 12);
  l_fr := 'F' || CurrentFont.i;
  l_ops := sts_desenho(l_c, wPt, hPt, 0, wPt, hPt, l_fb, l_fr);
  p_out(l_ops);
  p_out('Q');

  FontFamily  := l_fam;
  FontStyle   := l_est;
  FontSizePt  := l_pt;
  FontSize    := l_fs;
  CurrentFont := l_cf;
  IF l_pt IS NOT NULL THEN
    update_line_spacing;
  END IF;

  l_opcs := sts_opacidades(l_c);
  FOR o IN 1 .. l_opcs.COUNT LOOP
    g_sts_gs(ROUND(LEAST(GREATEST(l_opcs(o), 0), 1) * 100)) := TRUE;
  END LOOP;
  log_message(3, 'StatusStamp: ' || l_c.status || ' (' || l_c.estilo
              || ') na página ' || page);
END StatusStamp;

--------------------------------------------------------------------------------
-- AddStatusStamp
--
-- Só valida e guarda: a configuração normalizada vai para g_sts, e quem
-- desenha é o OutputModifiedPDF, página a página, depois dos overlays. A
-- faixa de páginas é interpretada aqui, contra o PDF carregado agora.
--------------------------------------------------------------------------------
PROCEDURE AddStatusStamp(p_status  IN VARCHAR2,
                         p_options IN JSON_OBJECT_T DEFAULT NULL) IS
BEGIN
  IF g_loaded_pdf IS NULL THEN
    raise_application_error(-20916, 'AddStatusStamp sem PDF carregado: chame '
      || 'LoadPDF antes');
  END IF;
  g_sts(NVL(g_sts.LAST, 0) + 1) := sts_config(p_status, p_options, TRUE);
  g_pdf_modified := TRUE;
  log_message(3, 'AddStatusStamp: ' || g_sts(g_sts.LAST).status
              || ' nas páginas ' || g_sts(g_sts.LAST).paginas);
END AddStatusStamp;

END PL_FPDF;
/
