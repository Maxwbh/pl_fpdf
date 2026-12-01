CREATE OR REPLACE PACKAGE BODY PL_FPDF_UTIL AS
/**
 * PL_FPDF_UTIL -- o que não e PDF.
 *
 * QR Code, códigos de barras, DEFLATE/INFLATE e criptografia. Nada aqui sabe
 * o que é uma página, uma fonte ou um objeto de PDF: entra dado, sai dado.
 *
 * Por que existe: o body do PL_FPDF passou de 14 mil linhas, e um quinto
 * disso não tinha relação nenhuma com PDF. Os codificadores de QR e de barras
 * produzem matrizes e padrões; quem desenha e o AddQRCode/AddBarcode, que
 * ficaram lá. O deflate e a cifra são formatos de terceiros, validados contra
 * o zlib, o FIPS-197 e o MuPDF.
 *
 * A separação foi medida antes de ser feita: 57 subprogramas, uma única
 * chamada para fora (três linhas de log, que saíram) e um único estado
 * compartilhado -- a tabela byte->hexadecimal, exposta por hex_do_byte.
 *
 * Ordem de instalação: este package PRIMEIRO, o PL_FPDF depois. Recompilar
 * este invalida o PL_FPDF, que precisa ser recompilado em seguida.
 *
 * Este cabeçalho ficava ANTES do CREATE OR REPLACE, e por isso não entrava no
 * fonte guardado no banco: quem abrisse o package pelo PL/SQL Developer não o
 * via. Comentário que documenta o package mora dentro dele.
 *
 * Autor: Maxwell da Silva Oliveira <maxwbh@gmail.com>
 */

-- tqr esta na spec: redeclarar aqui e PLS-00371.
--
-- Estes dois vieram do PL_FPDF junto com o código que os usa. Não
-- atravessam a fronteira (nenhuma assinatura publica os menciona),
-- então ficam privados do body.
type tpi    is table of pls_integer index by pls_integer;
type tv4000 is table of varchar2(4000) index by pls_integer;
-- Tabelas do codificador QR (ISO/IEC 18004), versões 1..20
  co_qr_ecc_l constant varchar2(4000) :=
    '7,1,19,0,0|10,1,34,0,0|15,1,55,0,0|20,1,80,0,0|26,1,108,0,0|18,2,68,0,0|20,2,78,0,0|24,2' ||
    ',97,0,0|30,2,116,0,0|18,2,68,2,69|20,4,81,0,0|24,2,92,2,93|26,4,107,0,0|30,3,115,1,116|2' ||
    '2,5,87,1,88|24,5,98,1,99|28,1,107,5,108|30,5,120,1,121|28,3,113,4,114|28,3,107,5,108';
  co_qr_ecc_m constant varchar2(4000) :=
    '10,1,16,0,0|16,1,28,0,0|26,1,44,0,0|18,2,32,0,0|24,2,43,0,0|16,4,27,0,0|18,4,31,0,0|22,2' ||
    ',38,2,39|22,3,36,2,37|26,4,43,1,44|30,1,50,4,51|22,6,36,2,37|22,8,37,1,38|24,4,40,5,41|2' ||
    '4,5,41,5,42|28,7,45,3,46|28,10,46,1,47|26,9,43,4,44|26,3,44,11,45|26,3,41,13,42';
  co_qr_ecc_q constant varchar2(4000) :=
    '13,1,13,0,0|22,1,22,0,0|18,2,17,0,0|26,2,24,0,0|18,2,15,2,16|24,4,19,0,0|18,2,14,4,15|22' ||
    ',4,18,2,19|20,4,16,4,17|24,6,19,2,20|28,4,22,4,23|26,4,20,6,21|24,8,20,4,21|20,11,16,5,1' ||
    '7|30,5,24,7,25|24,15,19,2,20|28,1,22,15,23|28,17,22,1,23|26,17,21,4,22|30,15,24,5,25';
  co_qr_ecc_h constant varchar2(4000) :=
    '17,1,9,0,0|28,1,16,0,0|22,2,13,0,0|16,4,9,0,0|22,2,11,2,12|28,4,15,0,0|26,4,13,1,14|26,4' ||
    ',14,2,15|24,4,12,4,13|28,6,15,2,16|24,3,12,8,13|28,7,14,4,15|22,12,11,4,12|24,11,12,5,13' ||
    '|24,11,12,7,13|30,3,15,13,16|28,2,14,17,15|28,2,14,19,15|26,9,13,16,14|28,15,15,10,16';
  co_qr_align constant varchar2(4000) :=
    '|6,18|6,22|6,26|6,30|6,34|6,22,38|6,24,42|6,26,46|6,28,50|6,30,54|6,32,58|6,34,62|6,26,4' ||
    '6,66|6,26,48,70|6,26,50,74|6,30,54,78|6,30,56,82|6,30,58,86|6,34,62,90';
-- Tabelas dos códigos de barras lineares
  co_bc39_chars constant varchar2(4000) :=
    '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ-. $/+%*';
  co_bc39_pats constant varchar2(4000) :=
    'nnnwwnwnnwnnwnnnnwnnwwnnnnwwnwwnnnnnnnnwwnnnwwnnwwnnnnnnwwwnnnnnnnwnnwnwwnnwnnwnnnnwwn' ||
    'nwnnwnnnnwnnwnnwnnwnnwwnwnnwnnnnnnnwwnnwwnnnwwnnnnnwnwwnnnnnnnnwwnwwnnnnwwnnnnwnnwwnnn' ||
    'nnnwwwnnwnnnnnnwwnnwnnnnwwwnwnnnnwnnnnnwnnwwwnnnwnnwnnnwnwnnwnnnnnnnwwwwnnnnnwwnnnwnnn' ||
    'wwnnnnnwnwwnwwnnnnnnwnwwnnnnnwwwwnnnnnnnwnnwnnnwwwnnwnnnnnwwnwnnnnnwnnnnwnwwwnnnnwnnnw' ||
    'wnnnwnnnwnwnwnnnnwnwnnnwnnwnnnwnwnnnnwnwnwnnwnnwnwnn';
  co_bc128 constant varchar2(4000) :=
    '212222 222122 222221 121223 121322 131222 122213 122312 132212 221213 221312 231212 ' ||
    '112232 122132 122231 113222 123122 123221 223211 221132 221231 213212 223112 312131 ' ||
    '311222 321122 321221 312212 322112 322211 212123 212321 232121 111323 131123 131321 ' ||
    '112313 132113 132311 211313 231113 231311 112133 112331 132131 113123 113321 133121 ' ||
    '313121 211331 231131 213113 213311 213131 311123 311321 331121 312113 312311 332111 ' ||
    '314111 221411 431111 111224 111422 121124 121421 141122 141221 112214 112412 122114 ' ||
    '122411 142112 142211 241211 221114 413111 241112 134111 111242 121142 121241 114212 ' ||
    '124112 124211 411212 421112 421211 212141 214121 412121 111143 111341 131141 114113 ' ||
    '114311 411113 411311 113141 114131 311141 411131 211412 211214 211232 2331112';
  co_bc_ean_l constant varchar2(4000) :=
    '0001101001100100100110111101010001101100010101111011101101101110001011';
  co_bc_ean_g constant varchar2(4000) :=
    '0100111011001100110110100001001110101110010000101001000100010010010111';
  co_bc_ean_r constant varchar2(4000) :=
    '1110010110011011011001000010101110010011101010000100010010010001110100';
  co_bc_ean_par constant varchar2(4000) :=
    'LLLLLLLLGLGGLLGGLGLLGGGLLGLLGGLGGLLGLGGGLLLGLGLGLGLGGLLGGLGL';
  co_bc_itf constant varchar2(4000) :=
    'nnwwnwnnnwnwnnwwwnnnnnwnwwnwnnnwwnnnnnwwwnnwnnwnwn';
g_qr_exp tqr;                          -- tabelas do campo de Galois GF(256)
g_qr_log tqr;
g_qr_gf_ready boolean := false;
-- Resultado do autoteste de criptografia: null = ainda não verificado.
-- Ver crypto_autoteste, chamado por EncryptPDF/DecryptPDF.
g_crypto_ok boolean := false;
-- SHA-256 do carimbo: ver sha256_blocos, perto do fim do package.
TYPE t_sha IS TABLE OF SIMPLE_INTEGER INDEX BY PLS_INTEGER;
g_sha_k    t_sha;                      -- as 64 constantes K
g_sha_ok   BOOLEAN := FALSE;           -- autoteste já passou nesta sessão

-- Estado de um cálculo em andamento: as oito palavras, os bytes que ainda não
-- fecharam um bloco de 64 e o total de bytes recebidos.
TYPE t_sha_ctx IS RECORD (
  h     t_sha,
  resto RAW(64),
  total NUMBER := 0
);
-- O estado do último sha256_digest ANTES do fechamento: sha256_continua parte
-- dele. O SHA-256 do arquivo carimbado é o do original seguido da revisão, e
-- refazer o original inteiro dobraria o custo num PDF grande.
g_sha_salvo t_sha_ctx;
-- =============================================================================
-- AES: tabelas montadas uma vez por sessão
--
-- A S-box e as multiplicações no corpo de Galois viram tabelas porque o PL/SQL
-- e lento demais para calculá-las a cada byte: sem elas, o MixColumns de um
-- único bloco custa 640 multiplicações de 8 iterações cada.
--
-- co_aes_sbox e a S-box do FIPS-197 em hexadecimal. A inversa e as tabelas de
-- multiplicação por 2, 3, 9, 11, 13 e 14 — as únicas constantes que o AES usa —
-- são derivadas dela em aes_init.
-- =============================================================================
co_aes_sbox CONSTANT VARCHAR2(512) :=
  '637C777BF26B6FC53001672BFED7AB76' || 'CA82C97DFA5947F0ADD4A2AF9CA472C0' ||
  'B7FD9326363FF7CC34A5E5F171D83115' || '04C723C31896059A071280E2EB27B275' ||
  '09832C1A1B6E5AA0523BD6B329E32F84' || '53D100ED20FCB15B6ACBBE394A4C58CF' ||
  'D0EFAAFB434D338545F9027F503C9FA8' || '51A3408F929D38F5BCB6DA2110FFF3D2' ||
  'CD0C13EC5F974417C4A77E3D645D1973' || '60814FDC222A908846EEB814DE5E0BDB' ||
  'E0323A0A4906245CC2D3AC629195E479' || 'E7C8376D8DD54EA96C56F4EA657AAE08' ||
  'BA78252E1CA6B4C6E8DD741F4BBD8B8A' || '703EB5664803F60E613557B986C11D9E' ||
  'E1F8981169D98E949B1E87E9CE5528DF' || '8CA1890DBFE6426841992D0FB054BB16';
g_aes_pronto BOOLEAN := FALSE;   -- tabelas montadas
g_aes_ok     BOOLEAN := FALSE;   -- vetores do FIPS-197 conferidos
g_aes_sbox   tpi;    -- byte -> S-box(byte)
g_aes_inv    tpi;    -- byte -> S-box^-1(byte)
g_aes_m2     tpi;    -- multiplicação por 2 em GF(2^8)
g_aes_m3     tpi;
g_aes_m9     tpi;
g_aes_m11    tpi;
g_aes_m13    tpi;
g_aes_m14    tpi;
g_aes_hex    tv4000; -- byte -> os dois dígitos hexadecimais, para remontar o RAW
-- =============================================================================
-- INFLATE (RFC 1951): tabelas da especificação
--
-- Validado contra o zlib: 53 de 53 fluxos descomprimidos deram byte a byte o
-- mesmo resultado.
--
-- Existe porque o UTL_COMPRESS não serve: ele só descomprime com o CRC-32 e o
-- tamanho do rodapé gzip corretos, e o CRC e do conteúdo DESCOMPRIMIDO — para
-- calculá-lo seria preciso descomprimir -- o que é justamente o que se quer
-- fazer. Medido contra o banco antes de escrever este código.
--
-- Sem isto o copiador recusa qualquer PDF com xref em stream ou object stream,
-- que e o que todo produtor moderno gera.
-- =============================================================================
co_inf_max_bits CONSTANT PLS_INTEGER := 15;
-- comprimentos, códigos 257..285
co_inf_cbase CONSTANT VARCHAR2(200) :=
  '3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,'
  || '163,195,227,258';
co_inf_cextra CONSTANT VARCHAR2(100) :=
  '0,0,0,0,0,0,0,0,1,1,1,1,2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,0';
-- distâncias, códigos 0..29
co_inf_dbase CONSTANT VARCHAR2(200) :=
  '1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,'
  || '2049,3073,4097,6145,8193,12289,16385,24577';
co_inf_dextra CONSTANT VARCHAR2(100) :=
  '0,0,0,0,1,1,2,2,3,3,4,4,5,5,6,6,7,7,8,8,9,9,10,10,11,11,12,12,13,13';
-- ordem em que os comprimentos do alfabeto de comprimentos aparecem
co_inf_ordem CONSTANT VARCHAR2(100) :=
  '16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15';
-- DEFLATE (comprimir)
--
-- Um bloco só, BFINAL=1 e BTYPE=01 (Huffman FIXA), com LZ77 guloso. Escrever e
-- mais fácil que ler: o leitor tem de aceitar tudo o que a especificação
-- permite, o escritor só precisa emitir UM subconjunto valido. Sem árvore para
-- transmitir some a metade complicada do formato.
--
-- Comprime menos que o zlib, que usa Huffman dinâmica, e muito mais que nada.
co_def_janela  CONSTANT PLS_INTEGER := 32768;   -- janela do LZ77
co_def_cas_min CONSTANT PLS_INTEGER := 3;
co_def_cas_max CONSTANT PLS_INTEGER := 258;
co_def_hash    CONSTANT PLS_INTEGER := 32767;   -- máscara de 15 bits
co_def_corrente CONSTANT PLS_INTEGER := 16;     -- candidatos por posição
-- Acima disto a entrada vai em bloco ARMAZENADO, sem comprimir: o LZ77 precisa
-- de uma posição->anterior por byte, e uma tabela indexada com milhões de
-- entradas estoura a PGA. Fluxo de conteúdo de página não chega perto disso.
co_def_max_comp CONSTANT PLS_INTEGER := 262144;
g_def_hex   VARCHAR2(32767);
g_def_acum  PLS_INTEGER;
g_def_nbits PLS_INTEGER;
g_def_ent   tpi;          -- entrada, byte a byte
g_def_cab   tpi;          -- hash -> última posição
g_def_ant   tpi;          -- posição -> posição anterior com o mesmo hash
g_inf_pronto BOOLEAN := FALSE;
g_inf_cbase  tpi;
g_inf_cextra tpi;
g_inf_dbase  tpi;
g_inf_dextra tpi;
g_inf_ordem  tpi;
-- Tabelas de Huffman no formato do puff: contagem(c) = quantos códigos tem c
-- bits; simbolos(i) = os símbolos ordenados por (comprimento, valor).
--
-- Ficam em GLOBAIS, e não num record devolvido e passado adiante, por causa de
-- memória: um record com duas coleções e COPIADO a cada chamada, e inf_sim e
-- chamada uma vez por símbolo. A primeira versão fazia isso e estourou a PGA
-- (ORA-04036) descomprimindo 688 bytes. São três pares porque o bloco dinâmico
-- precisa da tabela de comprimentos viva enquanto monta as outras duas.
g_inf_lit_c  tpi;  g_inf_lit_s  tpi;   -- literais e comprimentos
g_inf_dst_c  tpi;  g_inf_dst_s  tpi;   -- distâncias
g_inf_cl_c   tpi;  g_inf_cl_s   tpi;   -- alfabeto de comprimentos de código
-- Janela deslizante de 32 KB, indexada por MOD(posição, 32768).
--
-- Circular de propósito: uma referência LZ77 alcança no máximo 32768 bytes
-- atrás, então só isso precisa ficar vivo. A versão anterior guardava a saída
-- INTEIRA numa tabela indexada e apagava elemento a elemento — e o DELETE de
-- uma associative array não devolve memória, então o consumo crescia com o
-- total descomprimido, não com a janela.
co_inf_janela CONSTANT PLS_INTEGER := 32768;
g_inf_jan     tpi;
-- Estado do fluxo de bits em variáveis de pacote, e não num record passado
-- adiante: inf_bits e chamada uma vez por BIT e inf_sim uma vez por símbolo;
-- copiar um record a cada chamada dominaria o custo.
--
-- g_inf_acum e NUMBER, não PLS_INTEGER: ele acumula até 8 bits além dos que
-- faltam, e o deslocamento e feito por multiplicação — o PL/SQL não tem
-- operador de deslocamento, e PLS_INTEGER estouraria em 2147483647.
g_inf_src   BLOB;
g_inf_len   PLS_INTEGER := 0;
g_inf_pos   PLS_INTEGER := 1;    -- próximo byte a ler, base 1
g_inf_acum  NUMBER := 0;         -- bits lidos e ainda não consumidos
g_inf_nbits PLS_INTEGER := 0;
-- inflate e deflate são públicas: a declaração está na spec, e as duas ficam
-- no fim do body, depois das rotinas que usam.
-- crypto_rc4_blob, aes_cbc_decifrar e aes_chave_objeto não tem declaração
-- antecipada aqui: elas são PÚBLICAS, e a spec já as declara. Declarar de novo
-- no body e redeclarar no mesmo escopo — PLS-00305.
-- pdf_inflate usa g_aes_hex (byte -> hexadecimal) para remontar a saída, e
-- aes_init e quem monta essa tabela; ela fica junto do AES, mais abaixo.
procedure aes_init;

--------------------------------------------------------------------------------
-- Desenho do QR Code, inclusive com payload PIX.
--
-- As rotinas de PIX (ValidatePixKey, CalculateCRC16, GetPixPayload) moraram
-- aqui e foram para o package PL_FPDF_PIX; chame-as por PL_FPDF_PIX.*.
--------------------------------------------------------------------------------
-- PL/SQL não tem operador XOR: a + b - 2*bitand(a,b) equivale a a XOR b.
-- Precisa vir antes de qr_init_gf, que a usa na redução do polinômio do GF(256).
function qr_xor(a pls_integer, b pls_integer) return pls_integer is
begin
  return a + b - 2 * bitand(a, b);
end qr_xor;

-- qr_init_gf: monta as tabelas de exponencial e logaritmo do corpo de Galois
-- GF(256), uma vez por sessão. E o que permite multiplicar somando logaritmos.
procedure qr_init_gf is
  x pls_integer := 1;
begin
  if g_qr_gf_ready then return; end if;
  for i in 0..254 loop
    g_qr_exp(i) := x;
    g_qr_log(x) := i;
    x := x * 2;
    if x >= 256 then x := qr_xor(x, 285); end if;   -- x^8 + x^4 + x^3 + x^2 + 1
  end loop;
  for i in 255..511 loop
    g_qr_exp(i) := g_qr_exp(i - 255);
  end loop;
  g_qr_gf_ready := true;
end qr_init_gf;

--------------------------------------------------------------------------------
-- qr_gf_mul : multiplica no corpo de Galois GF(256) pela soma dos
--             logaritmos, que e o que as tabelas exp/log permitem.
--------------------------------------------------------------------------------
function qr_gf_mul(a pls_integer, b pls_integer) return pls_integer is
begin
  if a = 0 or b = 0 then return 0; end if;
  return g_qr_exp(g_qr_log(a) + g_qr_log(b));
end qr_gf_mul;

--------------------------------------------------------------------------------
-- qr_field : n-esimo campo (base 1) de uma lista separada por p_sep
--------------------------------------------------------------------------------
function qr_field(p_list varchar2, p_pos pls_integer, p_sep varchar2 default ',')
  return varchar2 is
  l_ini pls_integer := 1;
  l_fim pls_integer;
begin
  -- Feito com INSTR/SUBSTR, e não com REGEXP_SUBSTR: '[^,]*' casa também a
  -- string vazia entre separadores, então a ocorrência 2 vinha vazia em vez do
  -- 2o campo — o que zerava os parâmetros de bloco e fazia qr_choose_version
  -- recusar qualquer conteúdo. '[^,]+' resolveria isso, mas descartaria campos
  -- vazios, e co_qr_align começa com um (a versão 1 não tem alinhamento).
  if p_pos > 1 then
    l_ini := instr(p_list, p_sep, 1, p_pos - 1);
    if l_ini = 0 then
      return null;
    end if;
    l_ini := l_ini + 1;
  end if;
  l_fim := instr(p_list, p_sep, 1, p_pos);
  if l_fim = 0 then
    return substr(p_list, l_ini);
  end if;
  return substr(p_list, l_ini, l_fim - l_ini);
end qr_field;

--------------------------------------------------------------------------------
-- qr_ecc_params : parâmetros de bloco para (versão, nível)
--   o_ec = codewords de correção por bloco
--   o_g1/o_d1 = blocos e codewords de dados do grupo 1; o_g2/o_d2 idem grupo 2
--------------------------------------------------------------------------------
procedure qr_ecc_params(p_ver pls_integer, p_ecl varchar2,
                        o_ec out pls_integer, o_g1 out pls_integer,
                        o_d1 out pls_integer, o_g2 out pls_integer,
                        o_d2 out pls_integer) is
  l_tab varchar2(4000);
  l_row varchar2(100);
begin
  l_tab := case upper(p_ecl)
             when 'L' then co_qr_ecc_l
             when 'M' then co_qr_ecc_m
             when 'Q' then co_qr_ecc_q
             when 'H' then co_qr_ecc_h
           end;
  if l_tab is null then
    raise_application_error(-20872,
      'Nivel de correcao invalido: ' || p_ecl || '. Use L, M, Q ou H.');
  end if;
  l_row := qr_field(l_tab, p_ver, '|');
  o_ec := to_number(qr_field(l_row, 1));
  o_g1 := to_number(qr_field(l_row, 2));
  o_d1 := to_number(qr_field(l_row, 3));
  o_g2 := to_number(qr_field(l_row, 4));
  o_d2 := to_number(qr_field(l_row, 5));
end qr_ecc_params;

--------------------------------------------------------------------------------
-- qr_choose_version : menor versão que comporta os dados no nível informado
--------------------------------------------------------------------------------
function qr_choose_version(p_len pls_integer, p_ecl varchar2) return pls_integer is
  l_ec pls_integer; l_g1 pls_integer; l_d1 pls_integer;
  l_g2 pls_integer; l_d2 pls_integer;
  l_cap pls_integer; l_cci pls_integer; l_need pls_integer;
begin
  for v in 1..20 loop
    qr_ecc_params(v, p_ecl, l_ec, l_g1, l_d1, l_g2, l_d2);
    l_cap  := l_g1 * l_d1 + l_g2 * l_d2;
    l_cci  := case when v <= 9 then 8 else 16 end;
    l_need := ceil((4 + l_cci + p_len * 8) / 8);
    if l_need <= l_cap then return v; end if;
  end loop;
  raise_application_error(-20873,
    'Conteudo excede a capacidade do QR Code (' || p_len ||
    ' bytes no nivel ' || p_ecl || '). Use um nivel de correcao menor.');
end qr_choose_version;

--------------------------------------------------------------------------------
-- qr_encode : texto -> fluxo de codewords (dados + correção, já intercalados)
--------------------------------------------------------------------------------
procedure qr_encode(p_text varchar2, p_ecl varchar2,
                    o_cw out tqr, o_ver out pls_integer, o_len out pls_integer) is
  l_raw   raw(32767);
  l_nb    pls_integer;
  l_ec pls_integer; l_g1 pls_integer; l_d1 pls_integer;
  l_g2 pls_integer; l_d2 pls_integer;
  l_total pls_integer;
  l_bits  tqr;  l_nbits pls_integer := 0;
  l_data  tqr;  l_ndata pls_integer := 0;
  l_blocks tqr;                     -- início de cada bloco em l_data (base 1)
  l_sizes  tqr;                     -- tamanho de cada bloco
  l_eccs   tqr;                     -- ECC de todos os blocos, concatenado
  l_nblk  pls_integer := 0;
  l_pos   pls_integer := 1;
  l_pad   pls_integer := 0;
  l_max   pls_integer := 0;
  l_out   pls_integer := 0;

  -- put_bits: empilha os p_n bits menos significativos de p_val no fluxo do QR,
  -- do mais significativo para o menos, que é a ordem da especificação.
  procedure put_bits(p_val pls_integer, p_n pls_integer) is
  begin
    for i in reverse 0..p_n-1 loop
      l_nbits := l_nbits + 1;
      l_bits(l_nbits) := case when bitand(p_val, power(2, i)) > 0 then 1 else 0 end;
    end loop;
  end;
begin
  qr_init_gf;
  l_raw := utl_i18n.string_to_raw(p_text, 'AL32UTF8');
  l_nb  := utl_raw.length(l_raw);
  o_ver := qr_choose_version(l_nb, p_ecl);
  qr_ecc_params(o_ver, p_ecl, l_ec, l_g1, l_d1, l_g2, l_d2);
  l_total := l_g1 * l_d1 + l_g2 * l_d2;

  put_bits(4, 4);                                             -- modo byte
  put_bits(l_nb, case when o_ver <= 9 then 8 else 16 end);    -- contagem
  for i in 1..l_nb loop
    put_bits(to_number(rawtohex(utl_raw.substr(l_raw, i, 1)), 'XX'), 8);
  end loop;

  for i in 1..least(4, l_total * 8 - l_nbits) loop            -- terminador
    l_nbits := l_nbits + 1; l_bits(l_nbits) := 0;
  end loop;
  while mod(l_nbits, 8) != 0 loop                             -- alinha ao byte
    l_nbits := l_nbits + 1; l_bits(l_nbits) := 0;
  end loop;

  for i in 0..(l_nbits / 8) - 1 loop                          -- bits -> codewords
    l_ndata := l_ndata + 1;
    l_data(l_ndata) := 0;
    for j in 1..8 loop
      l_data(l_ndata) := l_data(l_ndata) * 2 + l_bits(i * 8 + j);
    end loop;
  end loop;

  while l_ndata < l_total loop                                -- preenchimento
    l_ndata := l_ndata + 1;
    l_data(l_ndata) := case when mod(l_pad, 2) = 0 then 236 else 17 end;
    l_pad := l_pad + 1;
  end loop;

  -- blocos: grupo 1 e grupo 2; ECC de cada bloco
  for g in 1..2 loop
    for b in 1..(case g when 1 then l_g1 else l_g2 end) loop
      declare
        l_sz pls_integer := case g when 1 then l_d1 else l_d2 end;
      begin
        l_nblk := l_nblk + 1;
        l_blocks(l_nblk) := l_pos;
        l_sizes(l_nblk)  := l_sz;
        -- Reed-Solomon: divisão sintética pelo polinômio gerador
        declare
          l_gen tqr; l_res tqr; l_f pls_integer;
        begin
          l_gen(0) := 1;                                      -- gerador grau 0
          for i in 0..l_ec-1 loop
            declare l_ng tqr;
            begin
              for j in 0..i+1 loop l_ng(j) := 0; end loop;
              for j in 0..i loop
                l_ng(j)   := qr_xor(l_ng(j), qr_gf_mul(l_gen(j), g_qr_exp(i)));
                l_ng(j+1) := qr_xor(l_ng(j+1), l_gen(j));
              end loop;
              for j in 0..i+1 loop l_gen(j) := l_ng(j); end loop;
            end;
          end loop;
          -- inverte: consumimos do maior grau para o menor
          declare l_tmp tqr;
          begin
            for j in 0..l_ec loop l_tmp(j) := l_gen(l_ec - j); end loop;
            for j in 0..l_ec loop l_gen(j) := l_tmp(j); end loop;
          end;

          for j in 0..l_sz-1 loop l_res(j) := l_data(l_pos + j); end loop;
          for j in l_sz..l_sz+l_ec-1 loop l_res(j) := 0; end loop;
          for i in 0..l_sz-1 loop
            l_f := l_res(i);
            if l_f != 0 then
              for j in 0..l_ec loop
                l_res(i+j) := qr_xor(l_res(i+j), qr_gf_mul(l_gen(j), l_f));
              end loop;
            end if;
          end loop;
          for j in 0..l_ec-1 loop
            l_eccs((l_nblk-1) * l_ec + j + 1) := l_res(l_sz + j);
          end loop;
        end;
        l_pos := l_pos + l_sz;
        if l_sz > l_max then l_max := l_sz; end if;
      end;
    end loop;
  end loop;

  -- intercalação: dados e depois correção
  for i in 0..l_max-1 loop
    for b in 1..l_nblk loop
      if i < l_sizes(b) then
        l_out := l_out + 1;
        o_cw(l_out) := l_data(l_blocks(b) + i);
      end if;
    end loop;
  end loop;
  for i in 0..l_ec-1 loop
    for b in 1..l_nblk loop
      l_out := l_out + 1;
      o_cw(l_out) := l_eccs((b-1) * l_ec + i + 1);
    end loop;
  end loop;
  o_len := l_out;
end qr_encode;

--------------------------------------------------------------------------------
-- qr_mask_bit : as oito máscaras da norma
--------------------------------------------------------------------------------
function qr_mask_bit(p_k pls_integer, p_r pls_integer, p_c pls_integer)
  return boolean is
begin
  return case p_k
    when 0 then mod(p_r + p_c, 2) = 0
    when 1 then mod(p_r, 2) = 0
    when 2 then mod(p_c, 3) = 0
    when 3 then mod(p_r + p_c, 3) = 0
    when 4 then mod(trunc(p_r/2) + trunc(p_c/3), 2) = 0
    when 5 then mod(p_r * p_c, 2) + mod(p_r * p_c, 3) = 0
    when 6 then mod(mod(p_r * p_c, 2) + mod(p_r * p_c, 3), 2) = 0
    else        mod(mod(p_r + p_c, 2) + mod(p_r * p_c, 3), 2) = 0
  end;
end qr_mask_bit;

--------------------------------------------------------------------------------
-- qr_build : padrões funcionais + dados em zigue-zague
--   o_m   = matriz (índice = linha * tamanho + coluna)
--   o_res = 1 nas posições reservadas (funcionais)
--------------------------------------------------------------------------------
procedure qr_build(p_ver pls_integer, p_cw tqr, p_ncw pls_integer,
                   o_m out tqr, o_res out tqr, o_size out pls_integer) is
  n     pls_integer;
  l_al  varchar2(100);
  l_np  pls_integer;
  l_idx pls_integer := 0;
  l_col pls_integer;
  l_up  boolean := true;
  l_bit pls_integer;

  -- setm: marca o módulo (r, c) com o valor v e diz se ele e reservado --
  -- reservado e o que o mascaramento não pode mexer.
  procedure setm(r pls_integer, c pls_integer, v pls_integer, res pls_integer) is
  begin
    o_m(r * n + c) := v;
    o_res(r * n + c) := res;
  end;
  -- isres: se o módulo (r, c) e reservado.
  function isres(r pls_integer, c pls_integer) return boolean is
  begin
    return o_res.exists(r * n + c) and o_res(r * n + c) = 1;
  end;
  -- finder: desenha um dos três quadrados de localização, com a borda clara em
  -- volta, e reserva a área.
  procedure finder(r pls_integer, c pls_integer) is
    rr pls_integer; cc pls_integer; dark boolean;
  begin
    for i in -1..7 loop
      for j in -1..7 loop
        rr := r + i; cc := c + j;
        if rr between 0 and n-1 and cc between 0 and n-1 then
          dark := (i between 0 and 6) and (j between 0 and 6)
                  and (i in (0,6) or j in (0,6)
                       or (i between 2 and 4 and j between 2 and 4));
          setm(rr, cc, case when dark then 1 else 0 end, 1);
        end if;
      end loop;
    end loop;
  end;
begin
  n := 17 + 4 * p_ver;
  o_size := n;
  for i in 0..n*n-1 loop o_m(i) := 0; o_res(i) := 0; end loop;

  finder(0, 0); finder(0, n-7); finder(n-7, 0);

  for i in 8..n-9 loop                                  -- temporização
    if not isres(6, i) then setm(6, i, case when mod(i,2)=0 then 1 else 0 end, 1); end if;
    if not isres(i, 6) then setm(i, 6, case when mod(i,2)=0 then 1 else 0 end, 1); end if;
  end loop;

  l_al := qr_field(co_qr_align, p_ver, '|');              -- alinhamento
  l_np := case when l_al is null then 0
               else length(l_al) - length(replace(l_al, ',')) + 1 end;
  for a in 1..l_np loop
    for b in 1..l_np loop
      declare
        r pls_integer := to_number(qr_field(l_al, a));
        c pls_integer := to_number(qr_field(l_al, b));
      begin
        -- pula apenas os que colidem com os três finders; os que cruzam a linha
        -- de temporização DEVEM ser desenhados
        if not ((r <= 8 and c <= 8) or (r <= 8 and c >= n-9) or (r >= n-9 and c <= 8)) then
          for i in -2..2 loop
            for j in -2..2 loop
              setm(r+i, c+j,
                   case when greatest(abs(i), abs(j)) != 1 then 1 else 0 end, 1);
            end loop;
          end loop;
        end if;
      end;
    end loop;
  end loop;

  setm(n-8, 8, 1, 1);                                    -- módulo escuro

  for i in 0..8 loop                                     -- área de formato
    if not isres(8, i) then setm(8, i, 0, 1); end if;
    if not isres(i, 8) then setm(i, 8, 0, 1); end if;
  end loop;
  for i in 0..7 loop
    if not isres(8, n-1-i) then setm(8, n-1-i, 0, 1); end if;
    if not isres(n-1-i, 8) then setm(n-1-i, 8, 0, 1); end if;
  end loop;

  if p_ver >= 7 then                                     -- área de versão
    for i in 0..5 loop
      for j in 0..2 loop
        setm(n-11+j, i, 0, 1);
        setm(i, n-11+j, 0, 1);
      end loop;
    end loop;
  end if;

  -- dados em zigue-zague, da direita para a esquerda em pares de colunas
  l_col := n - 1;
  while l_col > 0 loop
    if l_col = 6 then l_col := l_col - 1; end if;
    for k in 0..n-1 loop
      declare
        r pls_integer := case when l_up then n-1-k else k end;
      begin
        for c in reverse l_col-1..l_col loop
          if not isres(r, c) then
            l_bit := 0;
            if trunc(l_idx/8) < p_ncw then
              l_bit := case
                         when bitand(p_cw(trunc(l_idx/8) + 1),
                                     power(2, 7 - mod(l_idx, 8))) > 0 then 1
                         else 0
                       end;
            end if;
            o_m(r * n + c) := l_bit;
            l_idx := l_idx + 1;
          end if;
        end loop;
      end;
    end loop;
    l_up := not l_up;
    l_col := l_col - 2;
  end loop;
end qr_build;

--------------------------------------------------------------------------------
-- qr_bch_format / qr_bch_version : códigos corretores dos campos de formato e versão
--------------------------------------------------------------------------------
function qr_bch_format(p_fmt pls_integer) return pls_integer is
  v pls_integer := p_fmt * 1024;              -- fmt << 10
begin
  for i in reverse 0..4 loop
    if bitand(v, power(2, i + 10)) > 0 then
      v := qr_xor(v, 1335 * power(2, i));     -- gerador 0b10100110111
    end if;
  end loop;
  return qr_xor(p_fmt * 1024 + v, 21522);     -- máscara 0b101010000010010
end qr_bch_format;

-- qr_bch_version: os 18 bits de informação de versão (BCH 18,6). Só entra no
-- símbolo a partir da versão 7.
function qr_bch_version(p_ver pls_integer) return pls_integer is
  v pls_integer := p_ver * 4096;              -- ver << 12
begin
  for i in reverse 0..5 loop
    if bitand(v, power(2, i + 12)) > 0 then
      v := qr_xor(v, 7973 * power(2, i));     -- gerador 0b1111100100101
    end if;
  end loop;
  return p_ver * 4096 + v;
end qr_bch_version;

--------------------------------------------------------------------------------
-- qr_place_format : bit i (menos significativo primeiro). Cópia 1 desce a coluna
-- 8 e vira na linha 8; cópia 2 percorre a linha 8 pela direita e desce a coluna 8.
--------------------------------------------------------------------------------
procedure qr_place_format(p_m in out nocopy tqr, p_n pls_integer,
                          p_ecl varchar2, p_mask pls_integer) is
  l_ecbits pls_integer := case upper(p_ecl) when 'L' then 1 when 'M' then 0
                                            when 'Q' then 3 else 2 end;
  l_bits pls_integer;
  b pls_integer;
begin
  l_bits := qr_bch_format(l_ecbits * 8 + p_mask);
  for i in 0..14 loop
    b := case when bitand(l_bits, power(2, i)) > 0 then 1 else 0 end;
    if    i < 6 then p_m(i * p_n + 8)       := b;
    elsif i = 6 then p_m(7 * p_n + 8)       := b;
    elsif i = 7 then p_m(8 * p_n + 8)       := b;
    elsif i = 8 then p_m(8 * p_n + 7)       := b;
    else             p_m(8 * p_n + (14 - i)) := b;
    end if;
    if i < 8 then p_m(8 * p_n + (p_n - 1 - i)) := b;
    else          p_m((p_n - 15 + i) * p_n + 8) := b;
    end if;
  end loop;
  p_m((p_n - 8) * p_n + 8) := 1;              -- módulo escuro
end qr_place_format;

-- qr_place_version: escreve os 18 bits de informação de versão nos dois
-- blocos previstos. Só existe a partir da versão 7.
procedure qr_place_version(p_m in out nocopy tqr, p_n pls_integer,
                           p_ver pls_integer) is
  l_bits pls_integer;
  b pls_integer; r pls_integer; c pls_integer;
begin
  if p_ver < 7 then return; end if;
  l_bits := qr_bch_version(p_ver);
  for i in 0..17 loop
    b := case when bitand(l_bits, power(2, i)) > 0 then 1 else 0 end;
    r := trunc(i / 3);
    c := mod(i, 3);
    p_m((p_n - 11 + c) * p_n + r) := b;
    p_m(r * p_n + (p_n - 11 + c))  := b;
  end loop;
end qr_place_version;

--------------------------------------------------------------------------------
-- qr_penalty : as quatro regras de penalidade da norma, usadas para escolher a
-- mascara que produz o símbolo mais legível.
--
-- As oito máscaras são aplicadas, cada uma pontuada aqui, e a de MENOR pontos
-- ganha. Não é estética: cada regra pune um arranjo que atrapalha o leitor
-- optico -- faixa longa de uma cor só (regra 1), bloco maciço (regra 2), a
-- sequência 1011101 seguida de quatro claros (regra 3), que imita o padrão de
-- localização e faz o leitor procurar um canto onde não há, e desequilíbrio
-- entre claro e escuro (regra 4), que estraga o limiar de binarização.
--
-- Os pesos -- 3, 40 e 10 -- e o degrau de 5% da regra 4 estão na ISO/IEC 18004
-- e não se ajustam: dois símbolos só são comparáveis na mesma escala, e um
-- leitor real e o único juiz de que a escala funciona.
--------------------------------------------------------------------------------
function qr_penalty(p_m tqr, p_n pls_integer) return pls_integer is
  s     pls_integer := 0;
  run   pls_integer;
  prev  pls_integer;
  dark  pls_integer := 0;
  ratio pls_integer;

  -- px: o módulo (r, c) da matriz que esta sendo pontuada.
  function px(r pls_integer, c pls_integer) return pls_integer is
  begin
    return p_m(r * p_n + c);
  end;
  -- regra 3: 1011101 0000 e seu espelho
  function run3(r pls_integer, c pls_integer, horiz boolean) return boolean is
    pat varchar2(11) := '10111010000';
    pat_inv varchar2(11) := '00001011101';
    s1 varchar2(11) := '';
  begin
    for i in 0..10 loop
      s1 := s1 || (case when horiz then px(r, c+i) else px(r+i, c) end);
    end loop;
    return s1 = pat or s1 = pat_inv;
  end;
begin
  for r in 0..p_n-1 loop                       -- regra 1: linhas
    run := 1; prev := px(r, 0);
    for c in 1..p_n-1 loop
      if px(r, c) = prev then run := run + 1;
      else
        if run >= 5 then s := s + 3 + (run - 5); end if;
        run := 1; prev := px(r, c);
      end if;
    end loop;
    if run >= 5 then s := s + 3 + (run - 5); end if;
  end loop;
  for c in 0..p_n-1 loop                       -- regra 1: colunas
    run := 1; prev := px(0, c);
    for r in 1..p_n-1 loop
      if px(r, c) = prev then run := run + 1;
      else
        if run >= 5 then s := s + 3 + (run - 5); end if;
        run := 1; prev := px(r, c);
      end if;
    end loop;
    if run >= 5 then s := s + 3 + (run - 5); end if;
  end loop;

  for r in 0..p_n-2 loop                       -- regra 2: blocos 2x2
    for c in 0..p_n-2 loop
      if px(r,c) = px(r,c+1) and px(r,c) = px(r+1,c) and px(r,c) = px(r+1,c+1) then
        s := s + 3;
      end if;
    end loop;
  end loop;

  for r in 0..p_n-1 loop                       -- regra 3
    for c in 0..p_n-11 loop
      if run3(r, c, true) then s := s + 40; end if;
    end loop;
  end loop;
  for c in 0..p_n-1 loop
    for r in 0..p_n-11 loop
      if run3(r, c, false) then s := s + 40; end if;
    end loop;
  end loop;

  for i in 0..p_n*p_n-1 loop                   -- regra 4: proporção de escuros
    dark := dark + p_m(i);
  end loop;
  ratio := trunc(dark * 100 / (p_n * p_n));
  s := s + 10 * trunc(abs(ratio - 50) / 5);
  return s;
end qr_penalty;

--------------------------------------------------------------------------------
-- O QR Code de PIX sai por PL_FPDF_PIX.AddQRCodePIX, e o código de barras de
-- boleto por PL_FPDF_BOLETO.AddBarcodeBoleto: são extensões, e a regra de
-- cobrança não entra nesta biblioteca.
--------------------------------------------------------------------------------

--------------------------------------------------------------------------------
-- Códigos de barras lineares: CODE39, CODE128, EAN13, EAN8 e ITF14
--
-- Substitui o desenho decorativo anterior, que variava a largura das barras por
-- mod(ascii(caractere),2) e ignorava o parâmetro p_type: não era nenhuma
-- simbologia real e nenhum leitor conseguia interpretar.
--
-- As simbologias abaixo foram validadas fora do banco contra o decodificador
-- zxing-cpp: 47 de 47 códigos foram lidos corretamente. A régua não e "o
-- símbolo foi desenhado", e sim "um leitor decodifica".
--
-- Convenção interna: cada rotina devolve uma cadeia de módulos, '1' = barra,
-- '0' = espaço. O desenho e feito uma vez, agrupando módulos consecutivos.
--------------------------------------------------------------------------------

--------------------------------------------------------------------------------
-- bc_ean_check : digito verificador de EAN/ITF (pesos 3 e 1, da direita)
--------------------------------------------------------------------------------
function bc_ean_check(p_digits varchar2) return pls_integer is
  l_soma pls_integer := 0;
  l_len  pls_integer := length(p_digits);
  l_peso pls_integer;
begin
  for i in 1..l_len loop
    l_peso := case when mod(l_len - i, 2) = 0 then 3 else 1 end;
    l_soma := l_soma + to_number(substr(p_digits, i, 1)) * l_peso;
  end loop;
  return mod(10 - mod(l_soma, 10), 10);
end bc_ean_check;

--------------------------------------------------------------------------------
-- bc_only_digits : mantém apenas dígitos
--------------------------------------------------------------------------------
function bc_only_digits(p_str varchar2) return varchar2 is
begin
  return regexp_replace(p_str, '[^0-9]', '');
end bc_only_digits;

--------------------------------------------------------------------------------
-- bc_code39 : 9 elementos por caractere (barra/espaco alternados), n=1 / w=ratio,
--             delimitado por '*' e com um espaço estreito entre caracteres.
--------------------------------------------------------------------------------
function bc_code39(p_data varchar2, p_ratio pls_integer default 3) return varchar2 is
  l_txt  varchar2(4000) := '*' || upper(p_data) || '*';
  l_out  varchar2(32767);
  l_pos  pls_integer;
  l_pat  varchar2(9);
  l_w    pls_integer;
begin
  for i in 1..length(l_txt) loop
    l_pos := instr(co_bc39_chars, substr(l_txt, i, 1));
    if l_pos = 0 then
      raise_application_error(-20883,
        'CODE39 nao aceita o caractere ' || substr(l_txt, i, 1) ||
        '. Use 0-9, A-Z, espaco ou - . $ / + %');
    end if;
    l_pat := substr(co_bc39_pats, (l_pos - 1) * 9 + 1, 9);
    for j in 1..9 loop
      l_w := case when substr(l_pat, j, 1) = 'w' then p_ratio else 1 end;
      l_out := l_out || rpad(case when mod(j, 2) = 1 then '1' else '0' end, l_w,
                             case when mod(j, 2) = 1 then '1' else '0' end);
    end loop;
    if i < length(l_txt) then
      l_out := l_out || '0';                       -- separador entre caracteres
    end if;
  end loop;
  return l_out;
end bc_code39;

--------------------------------------------------------------------------------
-- bc_code128 : Code C (pares de dígitos) quando o dado e numérico de tamanho
--              par; caso contrário Code B (ASCII 32..126). Checksum módulo 103.
--------------------------------------------------------------------------------
function bc_code128(p_data varchar2) return varchar2 is
  type tcodes is table of pls_integer index by pls_integer;
  l_codes tcodes;
  l_n     pls_integer := 0;
  l_chk   pls_integer;
  l_out   varchar2(32767);
  l_pat   varchar2(7);
  l_ch    pls_integer;
begin
  if regexp_like(p_data, '^[0-9]+$') and mod(length(p_data), 2) = 0 then
    l_n := 1; l_codes(1) := 105;                   -- START C
    for i in 1..length(p_data)/2 loop
      l_n := l_n + 1;
      l_codes(l_n) := to_number(substr(p_data, (i-1)*2 + 1, 2));
    end loop;
  else
    l_n := 1; l_codes(1) := 104;                   -- START B
    for i in 1..length(p_data) loop
      l_ch := ascii(substr(p_data, i, 1));
      if l_ch < 32 or l_ch > 126 then
        raise_application_error(-20884,
          'CODE128 (Code B) aceita apenas caracteres ASCII de 32 a 126.');
      end if;
      l_n := l_n + 1;
      l_codes(l_n) := l_ch - 32;
    end loop;
  end if;

  l_chk := l_codes(1);
  for i in 2..l_n loop
    l_chk := l_chk + (i - 1) * l_codes(i);
  end loop;
  l_n := l_n + 1; l_codes(l_n) := mod(l_chk, 103);
  l_n := l_n + 1; l_codes(l_n) := 106;             -- STOP

  for i in 1..l_n loop
    l_pat := rtrim(substr(co_bc128, l_codes(i) * 7 + 1, 7));
    for j in 1..length(l_pat) loop
      l_out := l_out || rpad(case when mod(j, 2) = 1 then '1' else '0' end,
                             to_number(substr(l_pat, j, 1)),
                             case when mod(j, 2) = 1 then '1' else '0' end);
    end loop;
  end loop;
  return l_out;
end bc_code128;

--------------------------------------------------------------------------------
-- bc_ean : EAN-13 (13 dígitos) e EAN-8 (8 dígitos). Aceita o código sem o
--          verificador e o calcula.
--------------------------------------------------------------------------------
function bc_ean(p_data varchar2, p_len pls_integer) return varchar2 is
  l_d   varchar2(20) := bc_only_digits(p_data);
  l_out varchar2(32767);
  l_par varchar2(6);
  l_dig pls_integer;
begin
  if length(l_d) = p_len - 1 then
    l_d := l_d || to_char(bc_ean_check(l_d));
  end if;
  if length(l_d) != p_len then
    raise_application_error(-20885,
      'EAN' || p_len || ' exige ' || (p_len - 1) ||
      ' digitos (verificador calculado) ou ' || p_len || '.');
  end if;
  if to_number(substr(l_d, p_len, 1)) != bc_ean_check(substr(l_d, 1, p_len - 1)) then
    raise_application_error(-20886, 'EAN' || p_len || ': digito verificador invalido.');
  end if;

  l_out := '101';                                   -- guarda inicial
  if p_len = 13 then
    l_par := substr(co_bc_ean_par, to_number(substr(l_d, 1, 1)) * 6 + 1, 6);
    for i in 1..6 loop
      l_dig := to_number(substr(l_d, i + 1, 1));
      l_out := l_out || case when substr(l_par, i, 1) = 'L'
                             then substr(co_bc_ean_l, l_dig * 7 + 1, 7)
                             else substr(co_bc_ean_g, l_dig * 7 + 1, 7) end;
    end loop;
    l_out := l_out || '01010';                      -- guarda central
    for i in 8..13 loop
      l_dig := to_number(substr(l_d, i, 1));
      l_out := l_out || substr(co_bc_ean_r, l_dig * 7 + 1, 7);
    end loop;
  else
    for i in 1..4 loop
      l_dig := to_number(substr(l_d, i, 1));
      l_out := l_out || substr(co_bc_ean_l, l_dig * 7 + 1, 7);
    end loop;
    l_out := l_out || '01010';
    for i in 5..8 loop
      l_dig := to_number(substr(l_d, i, 1));
      l_out := l_out || substr(co_bc_ean_r, l_dig * 7 + 1, 7);
    end loop;
  end if;
  return l_out || '101';                            -- guarda final
end bc_ean;

--------------------------------------------------------------------------------
-- bc_itf : Interleaved 2 of 5 puro — qualquer quantidade PAR de dígitos, sem
--          verificador de simbologia.
--
-- E o que o boleto bancário usa: 44 dígitos, e o digito de controle do boleto
-- fica DENTRO deles, na posição 5, calculado pelo emissor e não pela
-- simbologia. O ITF14 e um caso particular disto — 14 dígitos, com verificador
-- próprio — e passou a ser construído sobre esta função.
--
-- Sem ela o código de barras de um boleto NÃO podia ser desenhado:
-- AddBarcodeBoleto passava os 44 dígitos como 'ITF14' e sempre levantava
-- ORA-20887.
function bc_itf(p_data varchar2, p_ratio pls_integer default 3) return varchar2 is
  l_d   varchar2(4000) := bc_only_digits(p_data);
  l_out varchar2(32767);
  l_a   varchar2(5);
  l_b   varchar2(5);
begin
  if l_d is null then
    raise_application_error(-20888, 'ITF: nenhum digito no conteudo.');
  end if;
  if mod(length(l_d), 2) = 1 then
    l_d := '0' || l_d;                              -- ITF exige quantidade par
  end if;

  l_out := '1010';                                  -- start: n n n n
  for i in 1 .. length(l_d) / 2 loop
    l_a := substr(co_bc_itf, to_number(substr(l_d, (i-1)*2 + 1, 1)) * 5 + 1, 5);
    l_b := substr(co_bc_itf, to_number(substr(l_d, (i-1)*2 + 2, 1)) * 5 + 1, 5);
    for j in 1..5 loop
      l_out := l_out || rpad('1', case when substr(l_a, j, 1) = 'w' then p_ratio else 1 end, '1');
      l_out := l_out || rpad('0', case when substr(l_b, j, 1) = 'w' then p_ratio else 1 end, '0');
    end loop;
  end loop;
  return l_out || rpad('1', p_ratio, '1') || '0' || '1';   -- stop: w n n
end bc_itf;

-- bc_itf14: padrão de barras do ITF-14, completando o digito verificador
-- quando vem com 13.
function bc_itf14(p_data varchar2, p_ratio pls_integer default 3) return varchar2 is
  l_d varchar2(20) := bc_only_digits(p_data);
begin
  if length(l_d) = 13 then
    l_d := l_d || to_char(bc_ean_check(l_d));
  end if;
  if length(l_d) != 14 then
    raise_application_error(-20887,
      'ITF14 exige 13 digitos (verificador calculado) ou 14.');
  end if;
  return bc_itf(l_d, p_ratio);
end bc_itf14;

--------------------------------------------------------------------------------
-- INFLATE (RFC 1951)
--
-- Estado do fluxo de bits em variáveis de pacote em vez de um record passado
-- adiante: o decodificador de Huffman lê UM bit por vez e e chamado uma vez por
-- símbolo, então copiar um record a cada chamada dominaria o custo.
--
-- ATENÇÃO ao sentido dos bits, que é a armadilha clássica: dentro de cada byte
-- o DEFLATE lê do bit MENOS significativo para o mais, mas os códigos de
-- Huffman são formados do MAIS significativo para o menos. Trocar os dois
-- produz saída plausível por alguns bytes e lixo depois.
--------------------------------------------------------------------------------
PROCEDURE inf_init IS
  -- Percorre a lista com um CURSOR de posição, sem encurtar a string.
  --
  -- A versão anterior fazia l_s := SUBSTR(l_s, l_p + 1) até esvaziar, e caiu na
  -- armadilha do NULL: em Oracle, SUBSTR que devolve vazio e NULL, INSTR(NULL)
  -- e NULL, e 'EXIT WHEN NULL = 0' NÃO é verdadeiro — comparação com NULL da
  -- NULL, e o EXIT só dispara com TRUE. O laço rodava para sempre atribuindo
  -- NULL a índices cada vez maiores, e a tabela indexada crescia até estourar a
  -- PGA (ORA-04036). E a mesma família do 'IF NOT f() THEN' com uma função
  -- BOOLEAN que devolve NULL: o IF não dispara, e ninguém desconfia.
  --
  -- Aqui p_txt nunca e NULL e l_ini só cresce, então o laço termina por
  -- construção, sem depender de comparação com NULL.
  PROCEDURE carrega(p_txt IN VARCHAR2, p_tab IN OUT NOCOPY tpi,
                    p_esperado IN PLS_INTEGER) IS
    l_v   PLS_INTEGER := 0;
    l_ini PLS_INTEGER := 1;
    l_p   PLS_INTEGER;
    l_n   PLS_INTEGER := NVL(LENGTHB(p_txt), 0);
  BEGIN
    WHILE l_ini <= l_n LOOP
      l_p := INSTR(p_txt, ',', l_ini);
      IF l_p = 0 THEN
        l_p := l_n + 1;
      END IF;
      p_tab(l_v) := TO_NUMBER(SUBSTR(p_txt, l_ini, l_p - l_ini));
      l_v := l_v + 1;
      l_ini := l_p + 1;
    END LOOP;

    -- Um laço de carga que sai com a quantidade errada e silencioso: as tabelas
    -- ficam curtas e o inflate falha muito depois, em outro lugar.
    IF l_v != p_esperado THEN
      RAISE_APPLICATION_ERROR(-20894,
        'INFLATE: tabela carregada com ' || l_v || ' entradas, esperado '
        || p_esperado);
    END IF;
  END carrega;
BEGIN
  IF g_inf_pronto THEN
    RETURN;
  END IF;
  carrega(co_inf_cbase,  g_inf_cbase,  29);   -- comprimentos 257..285
  carrega(co_inf_cextra, g_inf_cextra, 29);
  carrega(co_inf_dbase,  g_inf_dbase,  30);   -- distâncias 0..29
  carrega(co_inf_dextra, g_inf_dextra, 30);
  carrega(co_inf_ordem,  g_inf_ordem,  19);   -- alfabeto de comprimentos
  g_inf_pronto := TRUE;
END inf_init;

-- lê p_n bits, do menos significativo para o mais
FUNCTION inf_bits(p_n IN PLS_INTEGER) RETURN PLS_INTEGER IS
  l_v PLS_INTEGER;
BEGIN
  WHILE g_inf_nbits < p_n LOOP
    IF g_inf_pos > g_inf_len THEN
      RAISE_APPLICATION_ERROR(-20890,
        'INFLATE: os dados terminaram no meio de um bloco');
    END IF;
    g_inf_acum := g_inf_acum
                + TO_NUMBER(RAWTOHEX(DBMS_LOB.SUBSTR(g_inf_src, 1, g_inf_pos)),
                            'XX') * POWER(2, g_inf_nbits);
    g_inf_pos   := g_inf_pos + 1;
    g_inf_nbits := g_inf_nbits + 8;
  END LOOP;
  l_v := MOD(g_inf_acum, POWER(2, p_n));
  g_inf_acum  := TRUNC(g_inf_acum / POWER(2, p_n));
  g_inf_nbits := g_inf_nbits - p_n;
  RETURN l_v;
END inf_bits;

-- monta a tabela canônica a partir dos comprimentos de código
--
-- p_qual escolhe o destino: 1 literais/comprimentos, 2 distâncias, 3 alfabeto
-- de comprimentos. Escrever direto na global evita copiar duas coleções por
-- chamada, que foi o que estourou a PGA.
PROCEDURE inf_huff(
  p_comp IN tpi,
  p_ini  IN PLS_INTEGER,
  p_qtd  IN PLS_INTEGER,
  p_qual IN PLS_INTEGER
) IS
  l_cont  tpi;
  l_sim   tpi;
  l_offs  tpi;
  l_sobra PLS_INTEGER;
  l_c     PLS_INTEGER;
BEGIN
  FOR c IN 0 .. co_inf_max_bits LOOP
    l_cont(c) := 0;
  END LOOP;
  FOR i IN 0 .. p_qtd - 1 LOOP
    l_c := p_comp(p_ini + i);
    l_cont(l_c) := l_cont(l_c) + 1;
  END LOOP;
  IF l_cont(0) = p_qtd THEN
    RAISE_APPLICATION_ERROR(-20891, 'INFLATE: alfabeto sem nenhum codigo');
  END IF;

  -- Um alfabeto INCOMPLETO e legítimo quando há um único código (acontece nas
  -- distâncias de um fluxo sem referência para trás), mas um alfabeto com
  -- códigos demais para o comprimento e corrupção.
  l_sobra := 1;
  FOR c IN 1 .. co_inf_max_bits LOOP
    l_sobra := l_sobra * 2 - l_cont(c);
    IF l_sobra < 0 THEN
      RAISE_APPLICATION_ERROR(-20891,
        'INFLATE: codigo de Huffman invalido em ' || c || ' bits');
    END IF;
  END LOOP;

  -- A TABELA E DUAS LISTAS, e não uma árvore: `l_cont(c)` diz quantos códigos
  -- tem c bits, e `l_sim` traz os símbolos ordenados por (comprimento,
  -- símbolo). E o que "canônico" quer dizer no DEFLATE (RFC 1951, seção 3.2.2):
  -- o valor de cada código se deduz dessa ordem, e não precisa ser guardado.
  -- Decodificar vira somar bit a bit e comparar com a contagem, que e o que o
  -- `inf_sim` faz -- sem no de árvore, sem ponteiro, sem alocação por símbolo.
  --
  -- `l_offs` e só o cursor de escrita de cada faixa de comprimento: onde
  -- começa o bloco dos códigos de c bits dentro de `l_sim`.
  l_offs(1) := 0;
  FOR c IN 1 .. co_inf_max_bits - 1 LOOP
    l_offs(c + 1) := l_offs(c) + l_cont(c);
  END LOOP;
  FOR i IN 0 .. p_qtd - 1 LOOP
    l_c := p_comp(p_ini + i);
    IF l_c > 0 THEN
      l_sim(l_offs(l_c)) := i;
      l_offs(l_c) := l_offs(l_c) + 1;
    END IF;
  END LOOP;

  CASE p_qual
    WHEN 1 THEN g_inf_lit_c := l_cont; g_inf_lit_s := l_sim;
    WHEN 2 THEN g_inf_dst_c := l_cont; g_inf_dst_s := l_sim;
    ELSE        g_inf_cl_c  := l_cont; g_inf_cl_s  := l_sim;
  END CASE;
END inf_huff;

-- decodifica um símbolo da tabela p_qual
-- os códigos vem do bit MAIS significativo para o menos
FUNCTION inf_sim(p_qual IN PLS_INTEGER) RETURN PLS_INTEGER IS
  l_cod  PLS_INTEGER := 0;
  l_prim PLS_INTEGER := 0;
  l_ind  PLS_INTEGER := 0;
  l_qtd  PLS_INTEGER;
BEGIN
  FOR c IN 1 .. co_inf_max_bits LOOP
    l_cod := l_cod + inf_bits(1);
    l_qtd := CASE p_qual WHEN 1 THEN g_inf_lit_c(c)
                         WHEN 2 THEN g_inf_dst_c(c)
                         ELSE        g_inf_cl_c(c) END;
    IF l_cod - l_prim < l_qtd THEN
      RETURN CASE p_qual
               WHEN 1 THEN g_inf_lit_s(l_ind + (l_cod - l_prim))
               WHEN 2 THEN g_inf_dst_s(l_ind + (l_cod - l_prim))
               ELSE        g_inf_cl_s(l_ind + (l_cod - l_prim)) END;
    END IF;
    l_ind  := l_ind + l_qtd;
    l_prim := (l_prim + l_qtd) * 2;
    l_cod  := l_cod * 2;
  END LOOP;
  RAISE_APPLICATION_ERROR(-20891, 'INFLATE: codigo de Huffman nao encontrado');
END inf_sim;

--------------------------------------------------------------------------------
-- pdf_inflate: DEFLATE cru (RFC 1951) -> BLOB
--
-- A saída vai para o BLOB em lotes, e a janela de 32 KB fica numa tabela
-- CIRCULAR indexada por MOD(posição, 32768). A primeira versão acumulava a
-- saída inteira numa tabela indexada e apagava elemento a elemento; como o
-- DELETE de uma associative array não devolve memória, o consumo crescia com o
-- total descomprimido — e, somado ao record de Huffman copiado a cada símbolo,
-- estourou a PGA (ORA-04036) em 688 bytes de saída.
--------------------------------------------------------------------------------
PROCEDURE pdf_inflate(
  p_src IN            BLOB,
  o_dst IN OUT NOCOPY BLOB,
  p_max IN            PLS_INTEGER DEFAULT 8388608
) IS
  l_final PLS_INTEGER;
  l_tipo  PLS_INTEGER;
  l_comp  tpi;
  l_sim   PLS_INTEGER;
  l_n     PLS_INTEGER;
  l_dist  PLS_INTEGER;
  l_i     PLS_INTEGER;
  l_tam   PLS_INTEGER;
  l_ntam  PLS_INTEGER;
  l_hex   VARCHAR2(32767);
  l_qtd   PLS_INTEGER := 0;      -- total já produzido

  -- descarregar: joga no BLOB de saída o hexadecimal já acumulado. Acumular e
  -- descarregar em blocos evita uma chamada DBMS_LOB por byte.
  PROCEDURE descarregar IS
  BEGIN
    IF l_hex IS NOT NULL THEN
      DBMS_LOB.WRITEAPPEND(o_dst, LENGTH(l_hex) / 2, HEXTORAW(l_hex));
      l_hex := NULL;
    END IF;
  END descarregar;

  -- emitir: acrescenta um byte descomprimido, respeitando o teto de saída.
  PROCEDURE emitir(p_b IN PLS_INTEGER) IS
  BEGIN
    -- Teto de saída. Estava na referência é eu não o portei, o que e uma falha
    -- de segurança por si: um PDF de terceiro e entrada NÃO CONFIÁVEL, e um
    -- inflate sem teto e vetor clássico de zip bomb — alguns KB comprimidos
    -- viram gigabytes e derrubam a sessão com ORA-04036, que e o que se viu.
    IF l_qtd >= p_max THEN
      RAISE_APPLICATION_ERROR(-20893,
        'INFLATE: a saida passou de ' || p_max || ' bytes. Entrada corrompida, '
        || 'zip bomb, ou limite baixo demais para este stream.');
    END IF;
    g_inf_jan(MOD(l_qtd, co_inf_janela)) := p_b;
    l_qtd := l_qtd + 1;
    l_hex := l_hex || g_aes_hex(p_b);
    IF LENGTH(l_hex) >= 16000 THEN
      descarregar;
    END IF;
  END emitir;
BEGIN
  inf_init;
  aes_init;                     -- g_aes_hex: byte -> hexadecimal
  g_inf_jan.DELETE;
  g_inf_src   := p_src;
  g_inf_len   := NVL(DBMS_LOB.GETLENGTH(p_src), 0);
  g_inf_pos   := 1;
  g_inf_acum  := 0;
  g_inf_nbits := 0;

  LOOP
    l_final := inf_bits(1);
    l_tipo  := inf_bits(2);

    IF l_tipo = 0 THEN                                   -- bloco armazenado
      g_inf_acum  := 0;                                  -- alinha no byte
      g_inf_nbits := 0;
      IF g_inf_pos + 3 > g_inf_len THEN
        RAISE_APPLICATION_ERROR(-20890, 'INFLATE: bloco armazenado truncado');
      END IF;
      l_tam  := inf_bits(16);
      l_ntam := inf_bits(16);
      IF l_tam != 65535 - l_ntam THEN
        RAISE_APPLICATION_ERROR(-20891,
          'INFLATE: LEN e NLEN nao sao complementares');
      END IF;
      IF g_inf_pos + l_tam - 1 > g_inf_len THEN
        RAISE_APPLICATION_ERROR(-20890,
          'INFLATE: bloco armazenado passa do fim dos dados');
      END IF;
      FOR k IN 1 .. l_tam LOOP
        emitir(TO_NUMBER(
          RAWTOHEX(DBMS_LOB.SUBSTR(g_inf_src, 1, g_inf_pos)), 'XX'));
        g_inf_pos := g_inf_pos + 1;
      END LOOP;

    ELSIF l_tipo IN (1, 2) THEN
      IF l_tipo = 1 THEN
        -- Huffman fixo: 0..143 em 8 bits, 144..255 em 9, 256..279 em 7,
        -- 280..287 em 8; distâncias todas em 5
        l_comp.DELETE;
        FOR i IN 0 .. 143 LOOP l_comp(i) := 8; END LOOP;
        FOR i IN 144 .. 255 LOOP l_comp(i) := 9; END LOOP;
        FOR i IN 256 .. 279 LOOP l_comp(i) := 7; END LOOP;
        FOR i IN 280 .. 287 LOOP l_comp(i) := 8; END LOOP;
        inf_huff(l_comp, 0, 288, 1);
        l_comp.DELETE;
        FOR i IN 0 .. 29 LOOP l_comp(i) := 5; END LOOP;
        inf_huff(l_comp, 0, 30, 2);
      ELSE
        DECLARE
          l_nlit  PLS_INTEGER := inf_bits(5) + 257;
          l_ndist PLS_INTEGER := inf_bits(5) + 1;
          l_ncl   PLS_INTEGER := inf_bits(4) + 4;
          l_cl    tpi;
          l_k     PLS_INTEGER := 0;
          l_rep   PLS_INTEGER;
          l_val   PLS_INTEGER;
        BEGIN
          IF l_nlit > 286 OR l_ndist > 30 THEN
            RAISE_APPLICATION_ERROR(-20891,
              'INFLATE: contagem de codigos fora da especificacao');
          END IF;
          FOR i IN 0 .. 18 LOOP l_cl(i) := 0; END LOOP;
          FOR i IN 0 .. l_ncl - 1 LOOP
            l_cl(g_inf_ordem(i)) := inf_bits(3);
          END LOOP;
          inf_huff(l_cl, 0, 19, 3);

          l_comp.DELETE;
          WHILE l_k < l_nlit + l_ndist LOOP
            l_sim := inf_sim(3);
            IF l_sim < 16 THEN
              l_comp(l_k) := l_sim; l_k := l_k + 1;
            ELSE
              IF l_sim = 16 THEN
                IF l_k = 0 THEN
                  RAISE_APPLICATION_ERROR(-20891,
                    'INFLATE: repeticao sem comprimento anterior');
                END IF;
                l_val := l_comp(l_k - 1);
                l_rep := 3 + inf_bits(2);
              ELSIF l_sim = 17 THEN
                l_val := 0; l_rep := 3 + inf_bits(3);
              ELSE
                l_val := 0; l_rep := 11 + inf_bits(7);
              END IF;
              FOR r IN 1 .. l_rep LOOP
                l_comp(l_k) := l_val; l_k := l_k + 1;
              END LOOP;
            END IF;
          END LOOP;
          IF l_k > l_nlit + l_ndist THEN
            RAISE_APPLICATION_ERROR(-20891,
              'INFLATE: comprimentos passaram do alfabeto');
          END IF;
          inf_huff(l_comp, 0, l_nlit, 1);
          inf_huff(l_comp, l_nlit, l_ndist, 2);
        END;
      END IF;

      LOOP
        l_sim := inf_sim(1);
        EXIT WHEN l_sim = 256;
        IF l_sim < 256 THEN
          emitir(l_sim);
        ELSE
          l_i := l_sim - 257;
          IF l_i > 28 THEN
            RAISE_APPLICATION_ERROR(-20891,
              'INFLATE: codigo de comprimento ' || l_sim || ' invalido');
          END IF;
          l_n := g_inf_cbase(l_i) + inf_bits(g_inf_cextra(l_i));
          l_i := inf_sim(2);
          IF l_i > 29 THEN
            RAISE_APPLICATION_ERROR(-20891,
              'INFLATE: codigo de distancia ' || l_i || ' invalido');
          END IF;
          l_dist := g_inf_dbase(l_i) + inf_bits(g_inf_dextra(l_i));
          IF l_dist > l_qtd THEN
            RAISE_APPLICATION_ERROR(-20891,
              'INFLATE: distancia aponta antes do inicio dos dados');
          END IF;
          -- A cópia PODE se sobrepor: com distância 1 e comprimento 100 o mesmo
          -- byte se repete cem vezes, porque a origem avança junto com o
          -- destino. Copiar de uma vez daria resultado errado.
          FOR k IN 0 .. l_n - 1 LOOP
            emitir(g_inf_jan(MOD(l_qtd - l_dist, co_inf_janela)));
          END LOOP;
        END IF;
      END LOOP;
    ELSE
      RAISE_APPLICATION_ERROR(-20891,
        'INFLATE: tipo de bloco 3 e reservado');
    END IF;

    EXIT WHEN l_final = 1;
  END LOOP;

  descarregar;
  g_inf_jan.DELETE;             -- devolve a janela; o BLOB já tem tudo
  g_inf_src := NULL;
END pdf_inflate;

--------------------------------------------------------------------------------
-- inflate: tira a casca zlib (RFC 1950), que é o /FlateDecode do PDF
--------------------------------------------------------------------------------
PROCEDURE inflate(
  p_src IN            BLOB,
  o_dst IN OUT NOCOPY BLOB,
  p_max IN            PLS_INTEGER DEFAULT 8388608
) IS
  l_cmf PLS_INTEGER;
  l_flg PLS_INTEGER;
  l_n   PLS_INTEGER := NVL(DBMS_LOB.GETLENGTH(p_src), 0);
  l_cru BLOB;
BEGIN
  IF l_n < 6 THEN
    RAISE_APPLICATION_ERROR(-20890, 'FlateDecode: stream curto demais');
  END IF;
  l_cmf := TO_NUMBER(RAWTOHEX(DBMS_LOB.SUBSTR(p_src, 1, 1)), 'XX');
  l_flg := TO_NUMBER(RAWTOHEX(DBMS_LOB.SUBSTR(p_src, 1, 2)), 'XX');
  IF BITAND(l_cmf, 15) != 8 THEN
    RAISE_APPLICATION_ERROR(-20892,
      'FlateDecode: metodo de compressao ' || BITAND(l_cmf, 15)
      || ' nao e deflate');
  END IF;
  IF MOD(l_cmf * 256 + l_flg, 31) != 0 THEN
    RAISE_APPLICATION_ERROR(-20892,
      'FlateDecode: cabecalho zlib com verificacao invalida');
  END IF;
  IF BITAND(l_flg, 32) != 0 THEN
    RAISE_APPLICATION_ERROR(-20892,
      'FlateDecode: zlib com dicionario predefinido nao suportado');
  END IF;

  -- o miolo, sem os 2 bytes de cabeçalho e sem os 4 do Adler-32
  DBMS_LOB.CREATETEMPORARY(l_cru, TRUE);
  DBMS_LOB.COPY(l_cru, p_src, l_n - 6, 1, 3);
  pdf_inflate(l_cru, o_dst, p_max);
  DBMS_LOB.FREETEMPORARY(l_cru);
END inflate;

--------------------------------------------------------------------------------
-- DEFLATE (RFC 1951) na direção de COMPRIMIR
--
-- Validado contra o zlib (32 de 32 fluxos, descomprimidos de volta ao
-- original) e contra o MuPDF, que abre um PDF com o fluxo comprimido aqui.
--
-- Decisão por decisão igual a referência em Python -- mesma dispersão, mesmo
-- limite de corrente, mesmo desempate. Não e capricho: e o que permite ao teste comparar
-- BYTE A BYTE o que o banco produz com o que a referência produz. Um deflate
-- "equivalente mas diferente" só poderia ser conferido descomprimindo, e aí um
-- erro de escrita que o próprio inflate da casa tolera passaria despercebido.
--
-- ATENÇÃO ao sentido dos bits, a mesma armadilha do inflate: dentro de cada
-- byte o DEFLATE grava do bit MENOS significativo para o mais, mas os códigos
-- de Huffman se formam do MAIS significativo para o menos. Por isso há duas
-- rotinas, def_bits e def_codigo, e trocar uma pela outra produz um fluxo que
-- descomprime alguns bytes e depois vira lixo.
--------------------------------------------------------------------------------
PROCEDURE def_descarregar(o_dst IN OUT NOCOPY BLOB) IS
BEGIN
  IF g_def_hex IS NOT NULL THEN
    DBMS_LOB.WRITEAPPEND(o_dst, LENGTH(g_def_hex) / 2, HEXTORAW(g_def_hex));
    g_def_hex := NULL;
  END IF;
END def_descarregar;

-- def_byte: acrescenta um byte a saída comprimida, descarregando o acumulador
-- quando ele enche.
PROCEDURE def_byte(p_b IN PLS_INTEGER, o_dst IN OUT NOCOPY BLOB) IS
BEGIN
  g_def_hex := g_def_hex || g_aes_hex(p_b);
  IF LENGTH(g_def_hex) >= 16000 THEN
    def_descarregar(o_dst);
  END IF;
END def_byte;

-- bits do menos significativo para o mais (o sentido do fluxo)
PROCEDURE def_bits(p_v IN PLS_INTEGER, p_n IN PLS_INTEGER,
                   o_dst IN OUT NOCOPY BLOB) IS
BEGIN
  g_def_acum  := g_def_acum
               + BITAND(p_v, POWER(2, p_n) - 1) * POWER(2, g_def_nbits);
  g_def_nbits := g_def_nbits + p_n;
  WHILE g_def_nbits >= 8 LOOP
    def_byte(MOD(g_def_acum, 256), o_dst);
    g_def_acum  := TRUNC(g_def_acum / 256);
    g_def_nbits := g_def_nbits - 8;
  END LOOP;
END def_bits;

-- um código de Huffman: bit mais significativo primeiro
PROCEDURE def_codigo(p_v IN PLS_INTEGER, p_n IN PLS_INTEGER,
                     o_dst IN OUT NOCOPY BLOB) IS
BEGIN
  FOR i IN REVERSE 0 .. p_n - 1 LOOP
    def_bits(MOD(TRUNC(p_v / POWER(2, i)), 2), 1, o_dst);
  END LOOP;
END def_codigo;

-- literal ou comprimento na árvore FIXA (RFC 1951, 3.2.6). São quatro faixas,
-- e trocar uma pela outra da um fluxo plausível por alguns bytes e lixo depois.
PROCEDURE def_lit(p_sim IN PLS_INTEGER, o_dst IN OUT NOCOPY BLOB) IS
BEGIN
  IF p_sim <= 143 THEN
    def_codigo(48 + p_sim, 8, o_dst);
  ELSIF p_sim <= 255 THEN
    def_codigo(400 + p_sim - 144, 9, o_dst);
  ELSIF p_sim <= 279 THEN
    def_codigo(p_sim - 256, 7, o_dst);
  ELSE
    def_codigo(192 + p_sim - 280, 8, o_dst);
  END IF;
END def_lit;

-- Blocos ARMAZENADOS (BTYPE=00): 5 bytes de cabeçalho por pedaço de 65535 e o
-- dado intacto. E o que impede o resultado de ficar MAIOR que a entrada — dado
-- incompressível cresce ~5% com Huffman fixa, e num PDF isso e regressão: o
-- arquivo aumenta e ainda ganha um filtro para o leitor desfazer.
PROCEDURE def_armazenado(p_src IN BLOB, o_dst IN OUT NOCOPY BLOB) IS
  l_n    PLS_INTEGER := NVL(DBMS_LOB.GETLENGTH(p_src), 0);
  l_pos  PLS_INTEGER := 1;
  l_tam  PLS_INTEGER;
  l_fim  PLS_INTEGER;
BEGIN
  LOOP
    l_tam := LEAST(65535, l_n - l_pos + 1);
    l_fim := CASE WHEN l_pos + l_tam > l_n THEN 1 ELSE 0 END;
    def_byte(l_fim, o_dst);                       -- BFINAL, BTYPE=00
    def_byte(MOD(l_tam, 256), o_dst);
    def_byte(TRUNC(l_tam / 256), o_dst);
    def_byte(255 - MOD(l_tam, 256), o_dst);
    def_byte(255 - TRUNC(l_tam / 256), o_dst);
    def_descarregar(o_dst);
    IF l_tam > 0 THEN
      DBMS_LOB.COPY(o_dst, p_src, l_tam, DBMS_LOB.GETLENGTH(o_dst) + 1, l_pos);
    END IF;
    l_pos := l_pos + l_tam;
    EXIT WHEN l_fim = 1;
  END LOOP;
END def_armazenado;

-- LZ77 + Huffman fixa. Quem decide se vale a pena e o deflate, comparando
-- o tamanho com o do bloco armazenado.
PROCEDURE def_comprimido(p_src IN BLOB, o_dst IN OUT NOCOPY BLOB) IS
  l_n    PLS_INTEGER := NVL(DBMS_LOB.GETLENGTH(p_src), 0);
  l_i    PLS_INTEGER;
  l_h    PLS_INTEGER;
  l_cand PLS_INTEGER;
  l_vis  PLS_INTEGER;
  l_tam  PLS_INTEGER;
  l_lim  PLS_INTEGER;
  l_mt   PLS_INTEGER;   -- melhor tamanho
  l_md   PLS_INTEGER;   -- melhor distância
  l_k    PLS_INTEGER;
  l_cod  PLS_INTEGER;
  l_hex  VARCHAR2(32767);
  l_pos  PLS_INTEGER;

  -- disp: dispersão LZ77 de três bytes em 15 bits, para achar a repetição.
  FUNCTION disp(p_i IN PLS_INTEGER) RETURN PLS_INTEGER IS
  BEGIN
    -- a mesma dispersão da referência: três bytes em 15 bits
    RETURN BITAND(g_def_ent(p_i) * 1024
                  + g_def_ent(p_i + 1) * 32 + g_def_ent(p_i + 2),
                  co_def_hash);
  END disp;
BEGIN
  -- entrada em memória, byte a byte: o casamento lê posições arbitrarias para
  -- trás, e ir ao LOB a cada byte custaria caro demais
  g_def_ent.DELETE; g_def_cab.DELETE; g_def_ant.DELETE;
  l_pos := 1;
  WHILE l_pos <= l_n LOOP
    l_hex := RAWTOHEX(DBMS_LOB.SUBSTR(p_src, LEAST(2000, l_n - l_pos + 1),
                                      l_pos));
    FOR k IN 0 .. LENGTH(l_hex) / 2 - 1 LOOP
      g_def_ent(l_pos - 1 + k) := TO_NUMBER(SUBSTR(l_hex, k * 2 + 1, 2), 'XX');
    END LOOP;
    l_pos := l_pos + LENGTH(l_hex) / 2;
  END LOOP;

  def_bits(1, 1, o_dst);            -- BFINAL
  def_bits(1, 2, o_dst);            -- BTYPE = 01, Huffman fixa

  l_i := 0;
  WHILE l_i < l_n LOOP
    l_mt := 0;
    l_md := 0;
    IF l_i + co_def_cas_min <= l_n THEN
      l_h    := disp(l_i);
      -- NVL(g_def_cab(l_h), -1) NÃO serve: ler um índice que não existe numa
      -- tabela indexada levanta NO_DATA_FOUND antes de o NVL ver qualquer
      -- coisa. E preciso perguntar com EXISTS.
      l_cand := CASE WHEN g_def_cab.EXISTS(l_h) THEN g_def_cab(l_h) ELSE -1 END;
      l_vis  := 0;
      WHILE l_cand >= 0 AND l_vis < co_def_corrente
            AND l_i - l_cand <= co_def_janela LOOP
        l_vis := l_vis + 1;
        l_tam := 0;
        l_lim := LEAST(co_def_cas_max, l_n - l_i);
        WHILE l_tam < l_lim
              AND g_def_ent(l_cand + l_tam) = g_def_ent(l_i + l_tam) LOOP
          l_tam := l_tam + 1;
        END LOOP;
        -- desempate pelo primeiro achado: e o mais PRÓXIMO, e distância menor
        -- custa menos bits
        IF l_tam > l_mt THEN
          l_mt := l_tam;
          l_md := l_i - l_cand;
          EXIT WHEN l_tam >= co_def_cas_max;
        END IF;
        l_cand := CASE WHEN g_def_ant.EXISTS(l_cand) THEN g_def_ant(l_cand)
                       ELSE -1 END;
      END LOOP;
      g_def_ant(l_i) := CASE WHEN g_def_cab.EXISTS(l_h) THEN g_def_cab(l_h)
                             ELSE -1 END;
      g_def_cab(l_h) := l_i;
    END IF;

    IF l_mt >= co_def_cas_min THEN
      -- comprimento: acha o código 257..285 cuja base cobre l_mt
      l_cod := 0;
      FOR c IN 0 .. 28 LOOP
        EXIT WHEN g_inf_cbase(c) > l_mt;
        l_cod := c;
      END LOOP;
      def_lit(257 + l_cod, o_dst);
      IF g_inf_cextra(l_cod) > 0 THEN
        def_bits(l_mt - g_inf_cbase(l_cod), g_inf_cextra(l_cod), o_dst);
      END IF;

      -- distância: 5 bits fixos, sempre
      l_cod := 0;
      FOR c IN 0 .. 29 LOOP
        EXIT WHEN g_inf_dbase(c) > l_md;
        l_cod := c;
      END LOOP;
      def_codigo(l_cod, 5, o_dst);
      IF g_inf_dextra(l_cod) > 0 THEN
        def_bits(l_md - g_inf_dbase(l_cod), g_inf_dextra(l_cod), o_dst);
      END IF;

      -- as posições cobertas pelo casamento também entram na corrente, senão
      -- casamentos futuros perdem candidatos
      l_k := l_i + 1;
      WHILE l_k < l_i + l_mt AND l_k + co_def_cas_min <= l_n LOOP
        l_h := disp(l_k);
        g_def_ant(l_k) := CASE WHEN g_def_cab.EXISTS(l_h) THEN g_def_cab(l_h)
                               ELSE -1 END;
        g_def_cab(l_h) := l_k;
        l_k := l_k + 1;
      END LOOP;
      l_i := l_i + l_mt;
    ELSE
      def_lit(g_def_ent(l_i), o_dst);
      l_i := l_i + 1;
    END IF;
  END LOOP;

  def_lit(256, o_dst);              -- fim do bloco
  IF g_def_nbits > 0 THEN           -- alinha no byte
    def_byte(MOD(g_def_acum, 256), o_dst);
    g_def_acum  := 0;
    g_def_nbits := 0;
  END IF;
  def_descarregar(o_dst);
  g_def_ent.DELETE; g_def_cab.DELETE; g_def_ant.DELETE;
END def_comprimido;

-- Adler-32 (RFC 1950), o rodapé do envelope zlib
FUNCTION def_adler(p_src IN BLOB) RETURN NUMBER IS
  l_a   PLS_INTEGER := 1;
  l_b   PLS_INTEGER := 0;
  l_n   PLS_INTEGER := NVL(DBMS_LOB.GETLENGTH(p_src), 0);
  l_pos PLS_INTEGER := 1;
  l_hex VARCHAR2(32767);
  l_res NUMBER;
BEGIN
  WHILE l_pos <= l_n LOOP
    l_hex := RAWTOHEX(DBMS_LOB.SUBSTR(p_src, LEAST(2000, l_n - l_pos + 1),
                                      l_pos));
    FOR k IN 0 .. LENGTH(l_hex) / 2 - 1 LOOP
      l_a := MOD(l_a + TO_NUMBER(SUBSTR(l_hex, k * 2 + 1, 2), 'XX'), 65521);
      l_b := MOD(l_b + l_a, 65521);
    END LOOP;
    l_pos := l_pos + LENGTH(l_hex) / 2;
  END LOOP;
  -- l_b * 65536 em aritmética de PLS_INTEGER ESTOURA: l_b vai até 65520, e o
  -- produto passa de 2147483647 (ORA-01426). O Adler-32 e um valor de 32 bits
  -- SEM SINAL, e PLS_INTEGER tem sinal — a mesma armadilha do /P das permissões.
  -- Basta a conta acontecer em NUMBER.
  l_res := l_b;
  RETURN l_res * 65536 + l_a;
END def_adler;

--------------------------------------------------------------------------------
-- deflate: o fluxo zlib completo (RFC 1950) — cabeçalho, DEFLATE, Adler-32
--
-- 0x78 0x9C e o par canônico: CMF = 0x78 (deflate, janela de 32 KB) e FLG
-- escolhido para que CMF*256+FLG seja múltiplo de 31, sem dicionário.
--
-- Entre comprimir e armazenar escolhe o MENOR, e a escolha e determinística:
-- e o mesmo critério da referência, para que os dois produzam os mesmos bytes.
--------------------------------------------------------------------------------
PROCEDURE deflate(p_src IN BLOB, o_dst IN OUT NOCOPY BLOB) IS
  l_n     PLS_INTEGER := NVL(DBMS_LOB.GETLENGTH(p_src), 0);
  l_comp  BLOB;
  l_arm   BLOB;
  l_som   NUMBER;
BEGIN
  inf_init;                         -- carrega as tabelas de comprimento/distancia
  aes_init;                         -- g_aes_hex: byte -> hexadecimal
  DBMS_LOB.WRITEAPPEND(o_dst, 2, HEXTORAW('789C'));

  DBMS_LOB.CREATETEMPORARY(l_arm, TRUE);
  g_def_hex := NULL; g_def_acum := 0; g_def_nbits := 0;
  def_armazenado(p_src, l_arm);
  def_descarregar(l_arm);

  IF l_n > 0 AND l_n <= co_def_max_comp THEN
    DBMS_LOB.CREATETEMPORARY(l_comp, TRUE);
    g_def_hex := NULL; g_def_acum := 0; g_def_nbits := 0;
    def_comprimido(p_src, l_comp);
    IF DBMS_LOB.GETLENGTH(l_comp) <= DBMS_LOB.GETLENGTH(l_arm) THEN
      DBMS_LOB.APPEND(o_dst, l_comp);
    ELSE
      DBMS_LOB.APPEND(o_dst, l_arm);
    END IF;
    DBMS_LOB.FREETEMPORARY(l_comp);
  ELSE
    DBMS_LOB.APPEND(o_dst, l_arm);
  END IF;
  DBMS_LOB.FREETEMPORARY(l_arm);

  l_som := def_adler(p_src);
  DBMS_LOB.WRITEAPPEND(o_dst, 4,
    HEXTORAW(LPAD(TO_CHAR(l_som, 'FM0XXXXXXX'), 8, '0')));
END deflate;

--------------------------------------------------------------------------------
-- Marcas d'água e overlays: operadores do fluxo de conteúdo
--
-- Validado contra o MuPDF: 18 de 18 páginas redesenhadas trazem a
-- sobreposição na posição e no ângulo previstos.
--
-- O que existia antes (generate_watermark_stream e irmãs) não era PDF valido:
-- 'TO_CHAR(rotação) || '' rotate''' não é operador — rotação no PDF é matriz,
-- em Tm para texto e em cm para imagem — e a cor da marca d'água estava fixa
-- em cinza, ignorando o parâmetro. Como OutputModifiedPDF recusava com
-- ORA-20845, isso nunca chegou a ser gravado num arquivo.
--------------------------------------------------------------------------------
FUNCTION crypto_md5(p_src IN RAW) RETURN RAW IS
  l_hash RAW(16);
BEGIN
  IF p_src IS NULL THEN
    RETURN NULL;                       -- STANDARD_HASH recusa entrada nula
  END IF;
  SELECT STANDARD_HASH(p_src, 'MD5') INTO l_hash FROM dual;
  RETURN l_hash;
END crypto_md5;

FUNCTION crypto_rc4(p_src IN RAW, p_key IN RAW) RETURN RAW IS
  -- O resultado e montado em hexadecimal, dois caracteres por byte, então o
  -- teto real desta função e 16383 bytes — não os 32767 do RAW. Acima disso
  -- use crypto_rc4_blob, que carrega o estado da cifra entre os pedaços.
  co_max CONSTANT PLS_INTEGER := 16383;
  l_s    tpi;
  l_i    PLS_INTEGER := 0;
  l_j    PLS_INTEGER := 0;
  l_t    PLS_INTEGER;
  l_klen PLS_INTEGER := NVL(UTL_RAW.LENGTH(p_key), 0);
  l_dlen PLS_INTEGER := NVL(UTL_RAW.LENGTH(p_src), 0);
  l_hex  VARCHAR2(32767);
BEGIN
  IF l_dlen = 0 THEN
    RETURN p_src;
  END IF;
  IF l_klen = 0 THEN
    RAISE_APPLICATION_ERROR(-20863, 'RC4: chave vazia');
  END IF;
  IF l_dlen > co_max THEN
    RAISE_APPLICATION_ERROR(-20864,
      'RC4: ' || l_dlen || ' bytes excede o limite de ' || co_max
      || ' desta funcao. Use crypto_rc4_blob.');
  END IF;

  -- escalonamento da chave (key-scheduling)
  FOR x IN 0 .. 255 LOOP
    l_s(x) := x;
  END LOOP;
  FOR x IN 0 .. 255 LOOP
    l_j := MOD(l_j + l_s(x)
               + TO_NUMBER(RAWTOHEX(UTL_RAW.SUBSTR(p_key, MOD(x, l_klen) + 1, 1)), 'XX'),
               256);
    l_t := l_s(x); l_s(x) := l_s(l_j); l_s(l_j) := l_t;
  END LOOP;

  -- geração do fluxo e XOR. O resultado e montado em hexadecimal e convertido
  -- de uma vez: concatenar RAW byte a byte seria quadrático.
  l_i := 0; l_j := 0;
  FOR x IN 1 .. l_dlen LOOP
    l_i := MOD(l_i + 1, 256);
    l_j := MOD(l_j + l_s(l_i), 256);
    l_t := l_s(l_i); l_s(l_i) := l_s(l_j); l_s(l_j) := l_t;
    l_hex := l_hex ||
      LPAD(TO_CHAR(
        TO_NUMBER(RAWTOHEX(UTL_RAW.SUBSTR(p_src, x, 1)), 'XX')
        + l_s(MOD(l_s(l_i) + l_s(l_j), 256))
        - 2 * BITAND(TO_NUMBER(RAWTOHEX(UTL_RAW.SUBSTR(p_src, x, 1)), 'XX'),
                     l_s(MOD(l_s(l_i) + l_s(l_j), 256))),
        'FMXX'), 2, '0');
  END LOOP;
  RETURN HEXTORAW(l_hex);
END crypto_rc4;

--------------------------------------------------------------------------------
-- crypto_rc4_blob: RC4 sobre BLOB, sem limite de tamanho
--
-- O RC4 tem ESTADO: a caixa S e os índices i e j evoluem byte a byte. Chamar
-- crypto_rc4 uma vez por pedaço reiniciaria a cifra em cada um e produziria
-- lixo — foi por isso que a cifragem de um fluxo grande não podia simplesmente
-- ser fatiada. Aqui a chave e agendada UMA vez e o estado atravessa os pedaços.
--
-- Antes disto, um documento com fluxo de conteúdo acima de 16 KB rebentava com
-- ORA-06502 sem explicação: o acumulador hexadecimal de crypto_rc4 estourava.
--------------------------------------------------------------------------------
PROCEDURE crypto_rc4_blob(
  p_src IN            BLOB,
  p_key IN            RAW,
  o_dst IN OUT NOCOPY BLOB
) IS
  co_lote CONSTANT PLS_INTEGER := 8000;   -- 16000 caracteres de hexadecimal
  l_s     tpi;
  l_i     PLS_INTEGER := 0;
  l_j     PLS_INTEGER := 0;
  l_t     PLS_INTEGER;
  l_klen  PLS_INTEGER := NVL(UTL_RAW.LENGTH(p_key), 0);
  l_dlen  PLS_INTEGER := NVL(DBMS_LOB.GETLENGTH(p_src), 0);
  l_pos   PLS_INTEGER := 1;
  l_n     PLS_INTEGER;
  l_buf   RAW(8000);
  l_hex   VARCHAR2(16000);
  l_b     PLS_INTEGER;
  l_k     PLS_INTEGER;
BEGIN
  IF l_dlen = 0 THEN
    RETURN;
  END IF;
  IF l_klen = 0 THEN
    RAISE_APPLICATION_ERROR(-20863, 'RC4: chave vazia');
  END IF;

  -- escalonamento da chave (key-scheduling): UMA vez para o fluxo inteiro
  FOR x IN 0 .. 255 LOOP
    l_s(x) := x;
  END LOOP;
  FOR x IN 0 .. 255 LOOP
    l_j := MOD(l_j + l_s(x)
               + TO_NUMBER(RAWTOHEX(UTL_RAW.SUBSTR(p_key, MOD(x, l_klen) + 1, 1)),
                           'XX'), 256);
    l_t := l_s(x); l_s(x) := l_s(l_j); l_s(l_j) := l_t;
  END LOOP;

  l_i := 0; l_j := 0;
  WHILE l_pos <= l_dlen LOOP
    l_n   := LEAST(co_lote, l_dlen - l_pos + 1);
    l_buf := DBMS_LOB.SUBSTR(p_src, l_n, l_pos);
    l_hex := NULL;
    FOR x IN 1 .. l_n LOOP
      l_i := MOD(l_i + 1, 256);
      l_j := MOD(l_j + l_s(l_i), 256);
      l_t := l_s(l_i); l_s(l_i) := l_s(l_j); l_s(l_j) := l_t;
      l_b := TO_NUMBER(RAWTOHEX(UTL_RAW.SUBSTR(l_buf, x, 1)), 'XX');
      l_k := l_s(MOD(l_s(l_i) + l_s(l_j), 256));
      l_hex := l_hex || LPAD(TO_CHAR(l_b + l_k - 2 * BITAND(l_b, l_k), 'FMXX'),
                             2, '0');
    END LOOP;
    DBMS_LOB.WRITEAPPEND(o_dst, l_n, HEXTORAW(l_hex));
    l_pos := l_pos + l_n;
  END LOOP;
END crypto_rc4_blob;

--------------------------------------------------------------------------------
-- AES (FIPS-197)
--
-- Escrito a mão porque não há DBMS_CRYPTO nesta base — foi eliminado de
-- propósito, e o STANDARD_HASH cobre só os hashes. O PDF 2.0 removeu o RC4 da
-- especificação, então isto e o que sobra para proteger um documento.
--
-- Desempenho: e trabalho de CPU em PL/SQL. Com as tabelas pre-calculadas um
-- bloco de 16 bytes custa cerca de mil operações, o que da alguns segundos para
-- um PDF de algumas centenas de KB. Para relatórios comuns não incomoda; para
-- documentos grandes, incomoda.
--------------------------------------------------------------------------------
PROCEDURE aes_init IS
  l_b PLS_INTEGER;

  -- xtime: multiplica por 2 no corpo de Galois GF(2^8) do AES.
  FUNCTION xtime(p IN PLS_INTEGER) RETURN PLS_INTEGER IS
    l PLS_INTEGER := p * 2;
  BEGIN
    -- redução pelo polinômio 0x11B quando estoura 8 bits; o XOR sai do BITAND
    -- porque o PL/SQL não tem operador de ou-exclusivo
    RETURN CASE WHEN l > 255
                THEN l - 256 + 27 - 2 * BITAND(l - 256, 27)
                ELSE l END;
  END xtime;

  -- gmul: multiplica dois bytes em GF(2^8), o produto que o MixColumns usa.
  FUNCTION gmul(p_a IN PLS_INTEGER, p_b IN PLS_INTEGER) RETURN PLS_INTEGER IS
    l_a PLS_INTEGER := p_a;
    l_b PLS_INTEGER := p_b;
    l_r PLS_INTEGER := 0;
  BEGIN
    WHILE l_b > 0 LOOP
      IF MOD(l_b, 2) = 1 THEN
        l_r := l_r + l_a - 2 * BITAND(l_r, l_a);
      END IF;
      l_b := TRUNC(l_b / 2);
      l_a := xtime(l_a);
    END LOOP;
    RETURN l_r;
  END gmul;
BEGIN
  IF g_aes_pronto THEN
    RETURN;
  END IF;
  FOR i IN 0 .. 255 LOOP
    l_b := TO_NUMBER(SUBSTR(co_aes_sbox, i * 2 + 1, 2), 'XX');
    g_aes_sbox(i) := l_b;
    g_aes_inv(l_b) := i;
    g_aes_hex(i)  := SUBSTR(co_aes_sbox, i * 2 + 1, 2);  -- só para reservar
  END LOOP;
  FOR i IN 0 .. 255 LOOP
    g_aes_hex(i) := LPAD(TO_CHAR(i, 'FMXX'), 2, '0');
    g_aes_m2(i)  := gmul(i, 2);
    g_aes_m3(i)  := gmul(i, 3);
    g_aes_m9(i)  := gmul(i, 9);
    g_aes_m11(i) := gmul(i, 11);
    g_aes_m13(i) := gmul(i, 13);
    g_aes_m14(i) := gmul(i, 14);
  END LOOP;
  g_aes_pronto := TRUE;
END aes_init;

--------------------------------------------------------------------------------
-- aes_expandir: sub-chaves de rodada, devolvidas como RAW de 16*(nr+1) bytes
--------------------------------------------------------------------------------
FUNCTION aes_expandir(p_chave IN RAW, o_nr OUT PLS_INTEGER) RETURN RAW IS
  co_rcon CONSTANT VARCHAR2(28) := '01020408102040801B366CD8AB4D';
  l_nk  PLS_INTEGER := UTL_RAW.LENGTH(p_chave) / 4;
  l_w   tpi;                      -- bytes da chave expandida, base 0
  l_t   tpi;
  l_hex VARCHAR2(32767);
BEGIN
  aes_init;
  IF l_nk NOT IN (4, 8) THEN
    -- -20865, e não -20852: aquele já significa 'simbologia de código de
    -- barras não suportada'. A colisão de códigos entre domínios está no
    -- roadmap; não vale a pena acrescentar mais uma.
    RAISE_APPLICATION_ERROR(-20865,
      'Chave AES deve ter 16 ou 32 bytes; recebeu '
      || UTL_RAW.LENGTH(p_chave));
  END IF;
  o_nr := l_nk + 6;

  l_hex := RAWTOHEX(p_chave);
  FOR i IN 0 .. l_nk * 4 - 1 LOOP
    l_w(i) := TO_NUMBER(SUBSTR(l_hex, i * 2 + 1, 2), 'XX');
  END LOOP;

  FOR i IN l_nk .. 4 * (o_nr + 1) - 1 LOOP
    FOR j IN 0 .. 3 LOOP
      l_t(j) := l_w((i - 1) * 4 + j);
    END LOOP;

    IF MOD(i, l_nk) = 0 THEN
      DECLARE
        l_tmp PLS_INTEGER := l_t(0);
      BEGIN
        l_t(0) := g_aes_sbox(l_t(1));               -- RotWord + SubWord
        l_t(1) := g_aes_sbox(l_t(2));
        l_t(2) := g_aes_sbox(l_t(3));
        l_t(3) := g_aes_sbox(l_tmp);
      END;
      DECLARE
        l_rc PLS_INTEGER := TO_NUMBER(
               SUBSTR(co_rcon, (i / l_nk - 1) * 2 + 1, 2), 'XX');
      BEGIN
        l_t(0) := l_t(0) + l_rc - 2 * BITAND(l_t(0), l_rc);
      END;
    ELSIF l_nk > 6 AND MOD(i, l_nk) = 4 THEN
      -- Só existe para AES-256. Sem este ramo a expansão sai errada da sétima
      -- palavra em diante — e a cifra continua "funcionando" consigo mesma,
      -- produzindo bytes que nenhum outro programa decifra.
      FOR j IN 0 .. 3 LOOP
        l_t(j) := g_aes_sbox(l_t(j));
      END LOOP;
    END IF;

    FOR j IN 0 .. 3 LOOP
      l_w(i * 4 + j) := l_w((i - l_nk) * 4 + j) + l_t(j)
                      - 2 * BITAND(l_w((i - l_nk) * 4 + j), l_t(j));
    END LOOP;
  END LOOP;

  l_hex := NULL;
  FOR i IN 0 .. 16 * (o_nr + 1) - 1 LOOP
    l_hex := l_hex || g_aes_hex(l_w(i));
  END LOOP;
  RETURN HEXTORAW(l_hex);
END aes_expandir;

--------------------------------------------------------------------------------
-- aes_bloco: cifra um bloco de 16 bytes
--
-- O estado e mantido num array de 16 inteiros (ordem de coluna, como no FIPS),
-- e não em RAW: cada UTL_RAW.SUBSTR custaria uma chamada de função por byte.
--------------------------------------------------------------------------------
FUNCTION aes_bloco(p_in IN RAW, p_w IN RAW, p_nr IN PLS_INTEGER) RETURN RAW IS
  l_s   tpi;
  l_t   tpi;
  l_wh  VARCHAR2(32767) := RAWTOHEX(p_w);
  l_hex VARCHAR2(64) := RAWTOHEX(p_in);
  l_out VARCHAR2(64);

  -- add_round_key: soma (XOR) a chave da rodada p_r ao estado.
  PROCEDURE add_round_key(p_r IN PLS_INTEGER) IS
    l_k PLS_INTEGER;
  BEGIN
    FOR i IN 0 .. 15 LOOP
      l_k := TO_NUMBER(SUBSTR(l_wh, (p_r * 16 + i) * 2 + 1, 2), 'XX');
      l_s(i) := l_s(i) + l_k - 2 * BITAND(l_s(i), l_k);
    END LOOP;
  END add_round_key;
BEGIN
  FOR i IN 0 .. 15 LOOP
    l_s(i) := TO_NUMBER(SUBSTR(l_hex, i * 2 + 1, 2), 'XX');
  END LOOP;

  add_round_key(0);
  FOR r IN 1 .. p_nr LOOP
    -- SubBytes e ShiftRows num passo só: o byte da linha i, coluna c, vem da
    -- coluna (c + i) mod 4
    FOR c IN 0 .. 3 LOOP
      FOR i IN 0 .. 3 LOOP
        l_t(c * 4 + i) := g_aes_sbox(l_s(MOD(c + i, 4) * 4 + i));
      END LOOP;
    END LOOP;

    -- A ÚLTIMA RODADA NÃO TEM MixColumns (FIPS-197, seção 5.1). Não e
    -- economia: a simetria com a decifragem depende disso, e incluir o passo
    -- na última rodada produz saída que só o próprio código consegue desfazer.
    IF r != p_nr THEN                              -- MixColumns
      FOR c IN 0 .. 3 LOOP
        DECLARE
          a0 PLS_INTEGER := l_t(c * 4);
          a1 PLS_INTEGER := l_t(c * 4 + 1);
          a2 PLS_INTEGER := l_t(c * 4 + 2);
          a3 PLS_INTEGER := l_t(c * 4 + 3);
          -- x4: XOR de quatro valores. O PL/SQL não tem operador de
          -- ou-exclusivo, e a identidade `a + b - 2*BITAND(a,b)` o substitui.
          -- A soma da coluna do MixColumns e XOR, não adição: trocar por `+`
          -- da uma cifra que parece funcionar -- tem o tamanho certo e
          -- decifra com a mesma implementação errada -- e diverge do vetor do
          -- FIPS-197, que e o que o `pdfaes_reference` confere.
          FUNCTION x4(p1 PLS_INTEGER, p2 PLS_INTEGER,
                      p3 PLS_INTEGER, p4 PLS_INTEGER) RETURN PLS_INTEGER IS
            l PLS_INTEGER;
          BEGIN
            l := p1 + p2 - 2 * BITAND(p1, p2);
            l := l + p3 - 2 * BITAND(l, p3);
            RETURN l + p4 - 2 * BITAND(l, p4);
          END x4;
        BEGIN
          l_s(c * 4)     := x4(g_aes_m2(a0), g_aes_m3(a1), a2, a3);
          l_s(c * 4 + 1) := x4(a0, g_aes_m2(a1), g_aes_m3(a2), a3);
          l_s(c * 4 + 2) := x4(a0, a1, g_aes_m2(a2), g_aes_m3(a3));
          l_s(c * 4 + 3) := x4(g_aes_m3(a0), a1, a2, g_aes_m2(a3));
        END;
      END LOOP;
    ELSE
      FOR i IN 0 .. 15 LOOP
        l_s(i) := l_t(i);
      END LOOP;
    END IF;
    add_round_key(r);
  END LOOP;

  FOR i IN 0 .. 15 LOOP
    l_out := l_out || g_aes_hex(l_s(i));
  END LOOP;
  RETURN HEXTORAW(l_out);
END aes_bloco;

--------------------------------------------------------------------------------
-- aes_bloco_inv: decifra um bloco de 16 bytes
--------------------------------------------------------------------------------
FUNCTION aes_bloco_inv(p_in IN RAW, p_w IN RAW, p_nr IN PLS_INTEGER)
  RETURN RAW IS
  l_s   tpi;
  l_t   tpi;
  l_wh  VARCHAR2(32767) := RAWTOHEX(p_w);
  l_hex VARCHAR2(64) := RAWTOHEX(p_in);
  l_out VARCHAR2(64);

  -- add_round_key: soma (XOR) a chave da rodada p_r ao estado.
  PROCEDURE add_round_key(p_r IN PLS_INTEGER) IS
    l_k PLS_INTEGER;
  BEGIN
    FOR i IN 0 .. 15 LOOP
      l_k := TO_NUMBER(SUBSTR(l_wh, (p_r * 16 + i) * 2 + 1, 2), 'XX');
      l_s(i) := l_s(i) + l_k - 2 * BITAND(l_s(i), l_k);
    END LOOP;
  END add_round_key;
BEGIN
  FOR i IN 0 .. 15 LOOP
    l_s(i) := TO_NUMBER(SUBSTR(l_hex, i * 2 + 1, 2), 'XX');
  END LOOP;

  add_round_key(p_nr);
  FOR r IN REVERSE 0 .. p_nr - 1 LOOP
    -- InvShiftRows + InvSubBytes: a linha i desloca para a direita
    FOR c IN 0 .. 3 LOOP
      FOR i IN 0 .. 3 LOOP
        l_t(c * 4 + i) := g_aes_inv(l_s(MOD(c - i + 4, 4) * 4 + i));
      END LOOP;
    END LOOP;
    FOR i IN 0 .. 15 LOOP
      l_s(i) := l_t(i);
    END LOOP;
    add_round_key(r);

    -- A decifragem percorre as rodadas ao CONTRÁRIO, e a ordem dos passos
    -- também inverte: aqui o AddRoundKey vem antes do InvMixColumns, e a
    -- rodada 0 não o tem -- e o espelho da última rodada da cifragem, que não
    -- tem MixColumns. As tabelas m9/m11/m13/m14 são a matriz inversa do
    -- MixColumns no corpo de Galois, pre-calculadas por isso.
    IF r != 0 THEN                                 -- InvMixColumns
      FOR c IN 0 .. 3 LOOP
        DECLARE
          a0 PLS_INTEGER := l_s(c * 4);
          a1 PLS_INTEGER := l_s(c * 4 + 1);
          a2 PLS_INTEGER := l_s(c * 4 + 2);
          a3 PLS_INTEGER := l_s(c * 4 + 3);
          -- x4: XOR de quatro valores. O PL/SQL não tem operador de
          -- ou-exclusivo, e a identidade `a + b - 2*BITAND(a,b)` o substitui.
          -- A soma da coluna do MixColumns e XOR, não adição: trocar por `+`
          -- da uma cifra que parece funcionar -- tem o tamanho certo e
          -- decifra com a mesma implementação errada -- e diverge do vetor do
          -- FIPS-197, que e o que o `pdfaes_reference` confere.
          FUNCTION x4(p1 PLS_INTEGER, p2 PLS_INTEGER,
                      p3 PLS_INTEGER, p4 PLS_INTEGER) RETURN PLS_INTEGER IS
            l PLS_INTEGER;
          BEGIN
            l := p1 + p2 - 2 * BITAND(p1, p2);
            l := l + p3 - 2 * BITAND(l, p3);
            RETURN l + p4 - 2 * BITAND(l, p4);
          END x4;
        BEGIN
          l_s(c * 4)     := x4(g_aes_m14(a0), g_aes_m11(a1),
                               g_aes_m13(a2), g_aes_m9(a3));
          l_s(c * 4 + 1) := x4(g_aes_m9(a0), g_aes_m14(a1),
                               g_aes_m11(a2), g_aes_m13(a3));
          l_s(c * 4 + 2) := x4(g_aes_m13(a0), g_aes_m9(a1),
                               g_aes_m14(a2), g_aes_m11(a3));
          l_s(c * 4 + 3) := x4(g_aes_m11(a0), g_aes_m13(a1),
                               g_aes_m9(a2), g_aes_m14(a3));
        END;
      END LOOP;
    END IF;
  END LOOP;

  FOR i IN 0 .. 15 LOOP
    l_out := l_out || g_aes_hex(l_s(i));
  END LOOP;
  RETURN HEXTORAW(l_out);
END aes_bloco_inv;

--------------------------------------------------------------------------------
-- aes_iv: vetor de inicialização aleatório de 16 bytes
--
-- Não precisa ser imprevisível a nível criptográfico aqui — o CBC exige apenas
-- que não se repita com a mesma chave — mas usar SYS_GUID em vez de um
-- contador evita o pior caso de dois documentos cifrados no mesmo instante.
--------------------------------------------------------------------------------
FUNCTION aes_iv RETURN RAW IS
BEGIN
  RETURN UTL_RAW.SUBSTR(crypto_md5(UTL_RAW.CONCAT(SYS_GUID(),
           UTL_RAW.CAST_TO_RAW(TO_CHAR(SYSTIMESTAMP,
                               'YYYYMMDDHH24MISSFF9')))), 1, 16);
END aes_iv;

--------------------------------------------------------------------------------
-- aes_cbc_cifrar: AES-CBC com o IV no INÍCIO do resultado, como manda o PDF
--
-- Trabalha em BLOB porque um fluxo de conteúdo passa fácil dos 32 KB de um
-- RAW. O preenchimento e o PKCS#5: quando o dado já e múltiplo de 16 entra um
-- bloco INTEIRO de preenchimento — omiti-lo faria o decifrador comer 16 bytes
-- de dado real.
--------------------------------------------------------------------------------
PROCEDURE aes_cbc_cifrar(
  p_chave IN            RAW,
  p_dados IN            BLOB,
  o_saida IN OUT NOCOPY BLOB,
  p_iv    IN            RAW DEFAULT NULL
) IS
  l_nr    PLS_INTEGER;
  l_w     RAW(240);
  l_n     PLS_INTEGER := NVL(DBMS_LOB.GETLENGTH(p_dados), 0);
  l_iv    RAW(16) := NVL(p_iv, aes_iv);
  l_ant   RAW(16);
  l_bloco RAW(16);
  l_pad   PLS_INTEGER;
  l_pos   PLS_INTEGER := 1;
BEGIN
  l_w := aes_expandir(p_chave, l_nr);
  DBMS_LOB.WRITEAPPEND(o_saida, 16, l_iv);
  l_ant := l_iv;

  l_pad := 16 - MOD(l_n, 16);
  WHILE l_pos <= l_n + l_pad LOOP
    IF l_pos + 15 <= l_n THEN
      l_bloco := DBMS_LOB.SUBSTR(p_dados, 16, l_pos);
    ELSIF l_pos <= l_n THEN
      -- ultimo bloco com dado: o que sobrou mais o preenchimento
      l_bloco := UTL_RAW.CONCAT(
        DBMS_LOB.SUBSTR(p_dados, l_n - l_pos + 1, l_pos),
        UTL_RAW.COPIES(HEXTORAW(g_aes_hex(l_pad)), l_pad));
    ELSE
      -- o dado acabou num múltiplo de 16: entra um bloco INTEIRO de
      -- preenchimento. Omiti-lo faria o decifrador comer 16 bytes reais.
      l_bloco := UTL_RAW.COPIES(HEXTORAW(g_aes_hex(16)), 16);
    END IF;
    l_ant := aes_bloco(UTL_RAW.BIT_XOR(l_bloco, l_ant), l_w, l_nr);
    DBMS_LOB.WRITEAPPEND(o_saida, 16, l_ant);
    l_pos := l_pos + 16;
  END LOOP;
END aes_cbc_cifrar;

--------------------------------------------------------------------------------
-- aes_cbc_cifrar_raw: o mesmo para dados curtos, sem passar por BLOB
--
-- Serve para as strings do dicionário, que são pequenas. Streams usam a versão
-- em BLOB: um fluxo de conteúdo passa dos 32767 bytes que cabem num RAW.
--------------------------------------------------------------------------------
FUNCTION aes_cbc_cifrar_raw(p_chave IN RAW, p_dados IN RAW) RETURN RAW IS
  l_ent BLOB;
  l_sai BLOB;
  l_out RAW(32767);
BEGIN
  DBMS_LOB.CREATETEMPORARY(l_ent, TRUE);
  DBMS_LOB.CREATETEMPORARY(l_sai, TRUE);
  IF NVL(UTL_RAW.LENGTH(p_dados), 0) > 0 THEN
    DBMS_LOB.WRITEAPPEND(l_ent, UTL_RAW.LENGTH(p_dados), p_dados);
  END IF;
  aes_cbc_cifrar(p_chave, l_ent, l_sai);
  l_out := DBMS_LOB.SUBSTR(l_sai, DBMS_LOB.GETLENGTH(l_sai), 1);
  DBMS_LOB.FREETEMPORARY(l_ent);
  DBMS_LOB.FREETEMPORARY(l_sai);
  RETURN l_out;
END aes_cbc_cifrar_raw;

--------------------------------------------------------------------------------
-- aes_cbc_decifrar: inverso, tirando o IV e o preenchimento
--------------------------------------------------------------------------------
PROCEDURE aes_cbc_decifrar(
  p_chave IN            RAW,
  p_dados IN            BLOB,
  o_saida IN OUT NOCOPY BLOB
) IS
  l_nr    PLS_INTEGER;
  l_w     RAW(240);
  l_n     PLS_INTEGER := NVL(DBMS_LOB.GETLENGTH(p_dados), 0);
  l_ant   RAW(16);
  l_c     RAW(16);
  l_claro RAW(16);
  l_pos   PLS_INTEGER := 17;         -- depois do IV
  l_pad   PLS_INTEGER;
BEGIN
  IF l_n < 32 OR MOD(l_n, 16) != 0 THEN
    RAISE_APPLICATION_ERROR(-20857,
      'Fluxo AES invalido: ' || l_n || ' bytes (esperado multiplo de 16, '
      || 'com IV e ao menos um bloco).');
  END IF;
  l_w := aes_expandir(p_chave, l_nr);
  l_ant := DBMS_LOB.SUBSTR(p_dados, 16, 1);

  WHILE l_pos <= l_n LOOP
    l_c     := DBMS_LOB.SUBSTR(p_dados, 16, l_pos);
    l_claro := UTL_RAW.BIT_XOR(aes_bloco_inv(l_c, l_w, l_nr), l_ant);
    IF l_pos + 16 > l_n THEN
      -- ultimo bloco: tira o preenchimento indicado pelo próprio ultimo byte
      l_pad := TO_NUMBER(RAWTOHEX(UTL_RAW.SUBSTR(l_claro, 16, 1)), 'XX');
      IF l_pad BETWEEN 1 AND 15 THEN
        DBMS_LOB.WRITEAPPEND(o_saida, 16 - l_pad,
                             UTL_RAW.SUBSTR(l_claro, 1, 16 - l_pad));
      ELSIF l_pad != 16 THEN
        RAISE_APPLICATION_ERROR(-20857,
          'Preenchimento AES invalido (' || l_pad || '): senha errada ou '
          || 'fluxo corrompido.');
      END IF;
      -- l_pad = 16 significa bloco inteiro de preenchimento: nada a escrever
    ELSE
      DBMS_LOB.WRITEAPPEND(o_saida, 16, l_claro);
    END IF;
    l_ant := l_c;
    l_pos := l_pos + 16;
  END LOOP;
END aes_cbc_decifrar;

--------------------------------------------------------------------------------
-- aes_cbc_decifrar_raw: a volta para dados curtos (strings do dicionário)
--------------------------------------------------------------------------------
FUNCTION aes_cbc_decifrar_raw(p_chave IN RAW, p_dados IN RAW) RETURN RAW IS
  l_ent BLOB;
  l_sai BLOB;
  l_out RAW(32767);
  l_n   PLS_INTEGER;
BEGIN
  IF NVL(UTL_RAW.LENGTH(p_dados), 0) < 32 THEN
    RETURN p_dados;                  -- curto demais para ser AES; devolve como esta
  END IF;
  DBMS_LOB.CREATETEMPORARY(l_ent, TRUE);
  DBMS_LOB.CREATETEMPORARY(l_sai, TRUE);
  DBMS_LOB.WRITEAPPEND(l_ent, UTL_RAW.LENGTH(p_dados), p_dados);
  aes_cbc_decifrar(p_chave, l_ent, l_sai);
  l_n := DBMS_LOB.GETLENGTH(l_sai);
  IF l_n > 0 THEN
    l_out := DBMS_LOB.SUBSTR(l_sai, l_n, 1);
  END IF;
  DBMS_LOB.FREETEMPORARY(l_ent);
  DBMS_LOB.FREETEMPORARY(l_sai);
  RETURN l_out;
END aes_cbc_decifrar_raw;

--------------------------------------------------------------------------------
-- aes_ecb_cifrar: ECB sem preenchimento, só para o /Perms do R6
--------------------------------------------------------------------------------
FUNCTION aes_ecb_cifrar(p_chave IN RAW, p_dados IN RAW) RETURN RAW IS
  l_nr  PLS_INTEGER;
  l_w   RAW(240);
  l_out RAW(32767);
BEGIN
  l_w := aes_expandir(p_chave, l_nr);
  FOR i IN 0 .. UTL_RAW.LENGTH(p_dados) / 16 - 1 LOOP
    l_out := UTL_RAW.CONCAT(l_out,
               aes_bloco(UTL_RAW.SUBSTR(p_dados, i * 16 + 1, 16), l_w, l_nr));
  END LOOP;
  RETURN l_out;
END aes_ecb_cifrar;

--------------------------------------------------------------------------------
-- aes_autoteste: confere o AES contra os vetores oficiais do FIPS-197
--
-- Vale o mesmo raciocínio do crypto_autoteste, e aqui e ainda mais necessário:
-- uma expansão de chave errada produz uma cifra que decifra CONSIGO MESMA e que
-- nenhum outro programa entende. Sem vetor conhecido, o PDF sairia "cifrado" e
-- só o leitor do usuário descobriria.
--------------------------------------------------------------------------------
PROCEDURE aes_autoteste IS
  co_claro CONSTANT RAW(16) := HEXTORAW('00112233445566778899AABBCCDDEEFF');
  co_k128  CONSTANT RAW(16) := HEXTORAW('000102030405060708090A0B0C0D0E0F');
  co_c128  CONSTANT RAW(16) := HEXTORAW('69C4E0D86A7B0430D8CDB78070B4C55A');
  co_k256  CONSTANT RAW(32) := HEXTORAW(
    '000102030405060708090A0B0C0D0E0F101112131415161718191A1B1C1D1E1F');
  co_c256  CONSTANT RAW(16) := HEXTORAW('8EA2B7CA516745BFEAFC49904B496089');
  l_nr PLS_INTEGER;
  l_w  RAW(240);
BEGIN
  IF g_aes_ok THEN
    RETURN;
  END IF;

  l_w := aes_expandir(co_k128, l_nr);
  IF aes_bloco(co_claro, l_w, l_nr) != co_c128
     OR aes_bloco_inv(co_c128, l_w, l_nr) != co_claro THEN
    RAISE_APPLICATION_ERROR(-20863,
      'AES-128 nao reproduz o vetor do FIPS-197. / AES-128 fails the '
      || 'FIPS-197 known-answer test.');
  END IF;

  l_w := aes_expandir(co_k256, l_nr);
  IF aes_bloco(co_claro, l_w, l_nr) != co_c256
     OR aes_bloco_inv(co_c256, l_w, l_nr) != co_claro THEN
    RAISE_APPLICATION_ERROR(-20863,
      'AES-256 nao reproduz o vetor do FIPS-197. / AES-256 fails the '
      || 'FIPS-197 known-answer test.');
  END IF;

  g_aes_ok := TRUE;
END aes_autoteste;

--------------------------------------------------------------------------------
-- aes_chave_objeto: algoritmo 1 com AES (revisão 4, /CF com AESV2)
--
-- Igual ao do RC4, mais os quatro bytes 'sAlT' no fim da entrada do MD5. Sem
-- eles a chave sai diferente da que qualquer leitor calcula, e o documento
-- abre com a senha certa e mostra lixo.
--------------------------------------------------------------------------------
FUNCTION aes_chave_objeto(
  p_chave   IN RAW,
  p_obj_num IN PLS_INTEGER,
  p_gen_num IN PLS_INTEGER DEFAULT 0
) RETURN RAW IS
  co_salt CONSTANT RAW(4) := HEXTORAW('73416C54');   -- 's' 'A' 'l' 'T'
BEGIN
  RETURN UTL_RAW.SUBSTR(
    crypto_md5(UTL_RAW.CONCAT(
      p_chave,
      UTL_RAW.SUBSTR(UTL_RAW.CAST_FROM_BINARY_INTEGER(
        p_obj_num, UTL_RAW.LITTLE_ENDIAN), 1, 3),
      UTL_RAW.SUBSTR(UTL_RAW.CAST_FROM_BINARY_INTEGER(
        p_gen_num, UTL_RAW.LITTLE_ENDIAN), 1, 2),
      co_salt)),
    1, LEAST(UTL_RAW.LENGTH(p_chave) + 5, 16));
END aes_chave_objeto;

--------------------------------------------------------------------------------
-- aes_sha: SHA-256, 384 ou 512 pelo STANDARD_HASH
--------------------------------------------------------------------------------
FUNCTION aes_sha(p_src IN RAW, p_bits IN PLS_INTEGER) RETURN RAW IS
  l_out RAW(64);
BEGIN
  CASE p_bits
    WHEN 256 THEN SELECT STANDARD_HASH(p_src, 'SHA256') INTO l_out FROM dual;
    WHEN 384 THEN SELECT STANDARD_HASH(p_src, 'SHA384') INTO l_out FROM dual;
    ELSE          SELECT STANDARD_HASH(p_src, 'SHA512') INTO l_out FROM dual;
  END CASE;
  RETURN l_out;
END aes_sha;

--------------------------------------------------------------------------------
-- aes_hash_r6: algoritmo 2.B da especificação (PDF 2.0, 7.6.4.3.4)
--
-- Laço que alterna SHA-256/384/512 com AES-CBC. O critério de parada olha o
-- ULTIMO byte do resultado da rodada e o compara com o número da rodada, depois
-- de no mínimo 64 voltas — e o ponto que quase todo mundo erra na primeira
-- tentativa, porque a leitura apressada da especificação sugere parar em 64.
--------------------------------------------------------------------------------
FUNCTION aes_hash_r6(
  p_senha IN RAW,
  p_sal   IN RAW,
  p_extra IN RAW DEFAULT NULL
) RETURN RAW IS
  l_k    RAW(64);
  l_k1   RAW(32767);
  l_e    RAW(32767);
  l_um   RAW(255);
  l_i    PLS_INTEGER := 0;
  l_soma PLS_INTEGER;
  l_ult  PLS_INTEGER;
  l_len  PLS_INTEGER;
  l_nr   PLS_INTEGER;
  l_w    RAW(240);
  l_ant  RAW(16);
BEGIN
  -- Tudo em RAW, e não em BLOB: o STANDARD_HASH não aceita LOB (ORA-00902), e
  -- não precisa — a senha do R6 vai a 127 bytes, K a 64 e o extra a 48, então
  -- K1 = 64 * (127 + 64 + 48) = 15296 bytes no pior caso, dentro do RAW.
  l_k := aes_sha(UTL_RAW.CONCAT(p_senha, p_sal, NVL(p_extra, HEXTORAW(''))),
                 256);

  LOOP
    l_um  := UTL_RAW.CONCAT(p_senha, l_k, NVL(p_extra, HEXTORAW('')));
    l_k1  := UTL_RAW.COPIES(l_um, 64);
    l_len := UTL_RAW.LENGTH(l_k1);

    -- E = AES-CBC(chave = K[1..16], IV = K[17..32], K1), SEM preenchimento
    l_w   := aes_expandir(UTL_RAW.SUBSTR(l_k, 1, 16), l_nr);
    l_ant := UTL_RAW.SUBSTR(l_k, 17, 16);
    l_e   := NULL;
    FOR b IN 0 .. l_len / 16 - 1 LOOP
      l_ant := aes_bloco(
                 UTL_RAW.BIT_XOR(UTL_RAW.SUBSTR(l_k1, b * 16 + 1, 16), l_ant),
                 l_w, l_nr);
      l_e := UTL_RAW.CONCAT(l_e, l_ant);
    END LOOP;

    -- a escolha do SHA vem da soma dos 16 primeiros bytes de E, módulo 3
    l_soma := 0;
    FOR b IN 1 .. 16 LOOP
      l_soma := l_soma + TO_NUMBER(RAWTOHEX(UTL_RAW.SUBSTR(l_e, b, 1)), 'XX');
    END LOOP;
    l_ult := TO_NUMBER(RAWTOHEX(UTL_RAW.SUBSTR(l_e, l_len, 1)), 'XX');

    l_k := aes_sha(l_e, CASE MOD(l_soma, 3) WHEN 0 THEN 256
                                            WHEN 1 THEN 384
                                            ELSE 512 END);

    l_i := l_i + 1;
    -- O critério de parada olha o ULTIMO byte de E e o compara com o número da
    -- rodada, depois de no mínimo 64 voltas. Parar em 64, como a leitura
    -- apressada da especificação sugere, da uma chave errada.
    EXIT WHEN l_i >= 64 AND l_ult <= l_i - 32;
  END LOOP;

  RETURN UTL_RAW.SUBSTR(l_k, 1, 32);
END aes_hash_r6;

--------------------------------------------------------------------------------
-- aes_valores_r6: /U, /UE, /O, /OE e /Perms do AES-256
--
-- No R6 a chave do arquivo e aleatória e fica EMBRULHADA em /UE e /OE, cada uma
-- com uma chave derivada da senha correspondente. /U e /O tem 48 bytes: hash de
-- 32, validation salt de 8 e key salt de 8.
--
-- O /O leva os 48 bytes do /U no hash — e o que amarra as duas senhas ao mesmo
-- documento. E o /Perms carrega as permissões cifradas em ECB, para que
-- adulterar o /P do dicionário, que vai em claro, seja detectavel.
--------------------------------------------------------------------------------
PROCEDURE aes_valores_r6(
  p_senha_usr  IN  VARCHAR2,
  p_senha_dono IN  VARCHAR2,
  p_chave      IN  RAW,
  p_perms      IN  NUMBER,
  o_u          OUT RAW,
  o_ue         OUT RAW,
  o_o          OUT RAW,
  o_oe         OUT RAW,
  o_perms      OUT RAW
) IS
  l_su    RAW(127) := UTL_RAW.CAST_TO_RAW(SUBSTR(NVL(p_senha_usr, ''), 1, 127));
  l_sd    RAW(127) := UTL_RAW.CAST_TO_RAW(SUBSTR(NVL(p_senha_dono, ''), 1, 127));
  l_uvs   RAW(8);
  l_uks   RAW(8);
  l_ovs   RAW(8);
  l_oks   RAW(8);
  l_p32   RAW(16);

  -- AES-CBC com IV de zeros e SEM preenchimento, que e o que /UE e /OE pedem
  FUNCTION embrulhar(p_k IN RAW) RETURN RAW IS
    l_nr  PLS_INTEGER;
    l_w   RAW(240);
    l_ant RAW(16) := HEXTORAW('00000000000000000000000000000000');
    l_out RAW(32);
  BEGIN
    l_w := aes_expandir(p_k, l_nr);
    FOR b IN 0 .. 1 LOOP
      l_ant := aes_bloco(
                 UTL_RAW.BIT_XOR(UTL_RAW.SUBSTR(p_chave, b * 16 + 1, 16),
                                 l_ant), l_w, l_nr);
      l_out := UTL_RAW.CONCAT(l_out, l_ant);
    END LOOP;
    RETURN l_out;
  END embrulhar;
BEGIN
  aes_autoteste;

  l_uvs := UTL_RAW.SUBSTR(aes_iv, 1, 8);
  l_uks := UTL_RAW.SUBSTR(aes_iv, 1, 8);
  o_u   := UTL_RAW.CONCAT(aes_hash_r6(l_su, l_uvs), l_uvs, l_uks);
  o_ue  := embrulhar(aes_hash_r6(l_su, l_uks));

  l_ovs := UTL_RAW.SUBSTR(aes_iv, 1, 8);
  l_oks := UTL_RAW.SUBSTR(aes_iv, 1, 8);
  o_o   := UTL_RAW.CONCAT(aes_hash_r6(l_sd, l_ovs, o_u), l_ovs, l_oks);
  o_oe  := embrulhar(aes_hash_r6(l_sd, l_oks, o_u));

  -- /P em 4 bytes little-endian com sinal, FF FF FF FF, 'T', 'adb' e enchimento
  l_p32 := UTL_RAW.CONCAT(
    UTL_RAW.CAST_FROM_BINARY_INTEGER(p_perms, UTL_RAW.LITTLE_ENDIAN),
    HEXTORAW('FFFFFFFF'),
    UTL_RAW.CAST_TO_RAW('Tadb'),
    HEXTORAW('00000000'));
  o_perms := aes_ecb_cifrar(p_chave, l_p32);
END aes_valores_r6;

--------------------------------------------------------------------------------
-- aes_desembrulhar: recupera a chave do arquivo de /UE ou /OE
--
-- AES-CBC com IV de ZEROS e SEM preenchimento — diferente dos streams do
-- documento, que levam o IV no início e são preenchidos. Tratar os dois do
-- mesmo jeito devolve uma chave errada por 16 bytes.
--------------------------------------------------------------------------------
FUNCTION aes_desembrulhar(p_chave IN RAW, p_e IN RAW) RETURN RAW IS
  l_nr  PLS_INTEGER;
  l_w   RAW(240);
  l_ant RAW(16) := HEXTORAW('00000000000000000000000000000000');
  l_c   RAW(16);
  l_out RAW(32);
BEGIN
  l_w := aes_expandir(p_chave, l_nr);
  FOR b IN 0 .. 1 LOOP
    l_c   := UTL_RAW.SUBSTR(p_e, b * 16 + 1, 16);
    l_out := UTL_RAW.CONCAT(l_out,
               UTL_RAW.BIT_XOR(aes_bloco_inv(l_c, l_w, l_nr), l_ant));
    l_ant := l_c;
  END LOOP;
  RETURN l_out;
END aes_desembrulhar;

--------------------------------------------------------------------------------
-- aes_verificar_r6: confere a senha do AES-256 e devolve a chave do arquivo
--
-- Os 48 bytes de /U e /O são: hash de 32, validation salt de 8, key salt de 8.
--
-- A ordem importa: testa-se o USUÁRIO primeiro. Uma senha que sirva as duas
-- coisas tem de abrir como usuário — o caminho do proprietário existe para
-- quem vai alterar permissões, e assumi-lo por engano daria ao leitor poderes
-- que o documento não concedeu.
--------------------------------------------------------------------------------
FUNCTION aes_verificar_r6(
  p_senha  IN  VARCHAR2,
  p_u      IN  RAW,
  p_ue     IN  RAW,
  p_o      IN  RAW,
  p_oe     IN  RAW,
  o_chave  OUT RAW,
  o_dono   OUT BOOLEAN
) RETURN BOOLEAN IS
  l_s RAW(127) := UTL_RAW.CAST_TO_RAW(SUBSTR(NVL(p_senha, ''), 1, 127));
BEGIN
  o_dono  := FALSE;
  o_chave := NULL;

  IF p_u IS NULL OR UTL_RAW.LENGTH(p_u) < 48 THEN
    RETURN FALSE;
  END IF;

  IF aes_hash_r6(l_s, UTL_RAW.SUBSTR(p_u, 33, 8)) = UTL_RAW.SUBSTR(p_u, 1, 32)
  THEN
    o_chave := aes_desembrulhar(
                 aes_hash_r6(l_s, UTL_RAW.SUBSTR(p_u, 41, 8)), p_ue);
    RETURN TRUE;
  END IF;

  IF p_o IS NOT NULL AND UTL_RAW.LENGTH(p_o) >= 48
     -- no caminho do proprietário os 48 bytes do /U entram no hash: e o que
     -- amarra as duas senhas ao mesmo documento
     AND aes_hash_r6(l_s, UTL_RAW.SUBSTR(p_o, 33, 8), UTL_RAW.SUBSTR(p_u, 1, 48))
         = UTL_RAW.SUBSTR(p_o, 1, 32)
  THEN
    o_dono  := TRUE;
    o_chave := aes_desembrulhar(
                 aes_hash_r6(l_s, UTL_RAW.SUBSTR(p_o, 41, 8),
                             UTL_RAW.SUBSTR(p_u, 1, 48)), p_oe);
    RETURN TRUE;
  END IF;

  RETURN FALSE;
END aes_verificar_r6;

/*******************************************************************************
* crypto_autoteste: confere MD5 e RC4 contra vetores públicos conhecidos
*
* Barato (roda uma vez por sessão) e evita a pior falha possível aqui: gerar um
* PDF marcado como protegido cuja cifragem não cifra nada. Com um RC4 que fosse
* identidade, o /O sairia em texto claro e QUALQUER senha seria aceita, sem erro
* nenhum.
*
* Vetores: MD5('abc') e o RC4 de 'Plaintext' com a chave 'Key'.
*******************************************************************************/
PROCEDURE crypto_autoteste IS
  co_md5_abc CONSTANT RAW(16) := HEXTORAW('900150983CD24FB0D6963F7D28E17F72');
  co_rc4_txt CONSTANT RAW(9)  := UTL_RAW.CAST_TO_RAW('Plaintext');
  co_rc4_key CONSTANT RAW(3)  := UTL_RAW.CAST_TO_RAW('Key');
  co_rc4_esp CONSTANT RAW(9)  := HEXTORAW('BBF316E8D940AF0AD3');
BEGIN
  IF g_crypto_ok THEN
    RETURN;
  END IF;

  IF crypto_md5(UTL_RAW.CAST_TO_RAW('abc')) != co_md5_abc THEN
    RAISE_APPLICATION_ERROR(-20862,
      'STANDARD_HASH(.., ''MD5'') nao produz o MD5 esperado neste banco '
      || '(vetor de teste falhou). / STANDARD_HASH does not produce a correct MD5.');
  END IF;

  IF crypto_rc4(co_rc4_txt, co_rc4_key) != co_rc4_esp THEN
    RAISE_APPLICATION_ERROR(-20862,
      'crypto_rc4 nao reproduz o vetor de teste do RC4. / crypto_rc4 does not '
      || 'match the RC4 test vector.');
  END IF;

  g_crypto_ok := TRUE;
END crypto_autoteste;

--------------------------------------------------------------------------------
-- qr_matriz: a matriz do QR pronta, com a máscara já escolhida
--
-- Estava dentro do AddQRCode, misturada com o desenho. Aqui dentro não há
-- desenho nenhum: entra texto, sai uma matriz de 0 e 1.
--------------------------------------------------------------------------------
PROCEDURE qr_matriz(p_dados IN VARCHAR2, p_ec IN VARCHAR2 DEFAULT 'M',
                    o_mat OUT NOCOPY tqr, o_lado OUT PLS_INTEGER,
                    o_versao OUT PLS_INTEGER, o_mascara OUT PLS_INTEGER) IS
  l_ecl        VARCHAR2(1);
  l_cw         tqr;
  l_ncw        PLS_INTEGER;
  l_m          tqr;
  l_res        tqr;
  l_cand       tqr;
  l_score      PLS_INTEGER;
  l_best_score PLS_INTEGER;
BEGIN
  IF p_dados IS NULL THEN
    raise_application_error(-20870, 'AddQRCode: conteudo vazio.');
  END IF;
  l_ecl := UPPER(NVL(SUBSTR(p_ec, 1, 1), 'M'));
  IF l_ecl NOT IN ('L','M','Q','H') THEN
    raise_application_error(-20872,
      'Nivel de correcao invalido: ' || p_ec || '. Use L, M, Q ou H.');
  END IF;

  qr_encode(p_dados, l_ecl, l_cw, o_versao, l_ncw);
  qr_build(o_versao, l_cw, l_ncw, l_m, l_res, o_lado);

  -- escolhe a máscara de menor penalidade
  FOR k IN 0 .. 7 LOOP
    FOR i IN 0 .. o_lado * o_lado - 1 LOOP
      l_cand(i) := CASE
                     WHEN l_res(i) = 0
                          AND qr_mask_bit(k, TRUNC(i / o_lado), MOD(i, o_lado))
                     THEN 1 - l_m(i)
                     ELSE l_m(i)
                   END;
    END LOOP;
    qr_place_format(l_cand, o_lado, l_ecl, k);
    qr_place_version(l_cand, o_lado, o_versao);
    l_score := qr_penalty(l_cand, o_lado);
    IF l_best_score IS NULL OR l_score < l_best_score THEN
      l_best_score := l_score;
      o_mascara    := k;
      FOR i IN 0 .. o_lado * o_lado - 1 LOOP
        o_mat(i) := l_cand(i);
      END LOOP;
    END IF;
  END LOOP;
END qr_matriz;

--------------------------------------------------------------------------------
-- bc_padrao: o padrão de barras de uma simbologia, como texto de 0 e 1
--
-- O despacho por simbologia estava dentro do AddBarcode. Aqui não se desenha:
-- quem recebe o padrão decide a largura de cada módulo e desenha.
--------------------------------------------------------------------------------
FUNCTION bc_padrao(p_codigo IN VARCHAR2, p_tipo IN VARCHAR2 DEFAULT 'CODE128',
                   p_ratio IN NUMBER DEFAULT 3) RETURN VARCHAR2 IS
  l_tipo VARCHAR2(20) := UPPER(TRIM(NVL(p_tipo, 'CODE128')));
  l_mods VARCHAR2(32767);
BEGIN
  IF p_codigo IS NULL THEN
    raise_application_error(-20880, 'AddBarcode: codigo vazio.');
  END IF;

  l_mods := CASE l_tipo
              WHEN 'CODE39'  THEN bc_code39(p_codigo, p_ratio)
              WHEN 'CODE128' THEN bc_code128(p_codigo)
              WHEN 'EAN13'   THEN bc_ean(p_codigo, 13)
              WHEN 'EAN8'    THEN bc_ean(p_codigo, 8)
              WHEN 'ITF14'   THEN bc_itf14(p_codigo, p_ratio)
              WHEN 'ITF'     THEN bc_itf(p_codigo, p_ratio)
            END;
  IF l_mods IS NULL THEN
    raise_application_error(-20882,
      'Simbologia nao suportada: ' || p_tipo ||
      '. Use CODE128, CODE39, EAN13, EAN8, ITF ou ITF14.');
  END IF;
  RETURN l_mods;
END bc_padrao;

--------------------------------------------------------------------------------
-- hex_do_byte: os dois dígitos hexadecimais de um byte
--
-- A tabela existe para remontar RAW sem passar por CHR(n), que não devolve um
-- byte e sim o caractere daquele ponto de código. Quem precisa dela fora daqui
-- e o desfazedor de predictor do PNG.
--------------------------------------------------------------------------------
FUNCTION hex_do_byte(p_b IN PLS_INTEGER) RETURN VARCHAR2 IS
BEGIN
  aes_init;
  RETURN g_aes_hex(p_b);
END hex_do_byte;

-- =============================================================================
-- SHA-256 e HMAC-SHA256 (FIPS 180-4, RFC 2104), para o carimbo de integridade
--
-- Escritos à mão porque não há outro caminho: o DBMS_CRYPTO foi eliminado
-- desta base de propósito, e o STANDARD_HASH não aceita LOB (ORA-00902), vai
-- até 2.000 bytes em SQL e não guarda estado entre chamadas -- o hash de
-- hashes de pedaços não é o SHA-256 do arquivo.
--
-- Cada palavra de 32 bits vive em DUAS metades de 16 bits, em PLS_INTEGER: a
-- soma de cinco palavras não passa de 5 * 65535 em cada metade, e nada chega
-- perto do teto de 2^31 que estoura com ORA-01426. Palavra de 32 bits sem
-- sinal num PLS_INTEGER estouraria na primeira soma (ver check_pls_overflow).
--
-- Validado contra os vetores do FIPS 180-4 e da RFC 4231 (sha256_autoteste)
-- e, nos limites de pedaço (55, 56, 63, 64, 65, 32.703 a 32.705 bytes),
-- contra o hashlib do Python.
-- =============================================================================
PROCEDURE sha256_init(o_ctx OUT NOCOPY t_sha_ctx) IS
  co_k CONSTANT VARCHAR2(512) :=
    '428a2f9871374491b5c0fbcfe9b5dba53956c25b59f111f1923f82a4ab1c5ed5'
 || 'd807aa9812835b01243185be550c7dc372be5d7480deb1fe9bdc06a7c19bf174'
 || 'e49b69c1efbe47860fc19dc6240ca1cc2de92c6f4a7484aa5cb0a9dc76f988da'
 || '983e5152a831c66db00327c8bf597fc7c6e00bf3d5a7914706ca635114292967'
 || '27b70a852e1b21384d2c6dfc53380d13650a7354766a0abb81c2c92e92722c85'
 || 'a2bfe8a1a81a664bc24b8b70c76c51a3d192e819d6990624f40e3585106aa070'
 || '19a4c1161e376c082748774c34b0bcb5391c0cb34ed8aa4a5b9cca4f682e6ff3'
 || '748f82ee78a5636f84c878148cc7020890befffaa4506cebbef9a3f7c67178f2';
  co_h CONSTANT VARCHAR2(64) :=
    '6a09e667bb67ae853c6ef372a54ff53a510e527f9b05688c1f83d9ab5be0cd19';
BEGIN
  -- CAST_TO_BINARY_INTEGER lê quatro bytes big-endian COM sinal: é exatamente
  -- a palavra de 32 bits no SIMPLE_INTEGER, sem conta em NUMBER
  IF g_sha_k.COUNT = 0 THEN
    FOR i IN 0 .. 63 LOOP
      g_sha_k(i) := UTL_RAW.CAST_TO_BINARY_INTEGER(HEXTORAW(SUBSTR(co_k, i * 8 + 1, 8)));
    END LOOP;
  END IF;
  FOR i IN 0 .. 7 LOOP
    o_ctx.h(i) := UTL_RAW.CAST_TO_BINARY_INTEGER(HEXTORAW(SUBSTR(co_h, i * 8 + 1, 8)));
  END LOOP;
  o_ctx.resto := NULL;
  o_ctx.total := 0;
END sha256_init;

-- p_n blocos de 64 bytes de p_raw, a partir de p_pos.
--
-- Palavras de 32 bits em SIMPLE_INTEGER, que é o int32 do PL/SQL: a soma e o
-- produto dão a volta em 2^32 em vez de levantar ORA-01426, e é essa volta
-- que o SHA-256 pede. Três cuidados que o resto do código segue:
--   - nenhum literal no meio da conta: misturar SIMPLE_INTEGER com literal
--     faz a expressão virar PLS_INTEGER, com verificação de estouro. Por isso
--     as potências de 2 são variáveis (p2, p3…) e o "2 * x" é "x + x";
--   - o XOR é a + b - 2 * (a AND b), que vale também com a volta em 2^32;
--   - o deslocamento à direita é LÓGICO: para palavra negativa (bit 31
--     ligado), soma-se 2^31 (c_min, que dá a volta) para tirar o bit, divide-
--     se, e devolve-se o bit na posição nova (q = 2^(31 - r)).
-- O corpo das rodadas é gerado: são 60 deslocamentos que ninguém deveria
-- digitar à mão. Rotação = deslocamento lógico à direita + o resto subindo
-- pela multiplicação, que dá a volta.
PROCEDURE sha256_blocos(p_ctx IN OUT NOCOPY t_sha_ctx, p_raw IN RAW,
                        p_pos IN PLS_INTEGER, p_n IN PLS_INTEGER) IS
  w  t_sha;
  a  SIMPLE_INTEGER := 0; b SIMPLE_INTEGER := 0; c SIMPLE_INTEGER := 0;
  d  SIMPLE_INTEGER := 0; e SIMPLE_INTEGER := 0; f SIMPLE_INTEGER := 0;
  g  SIMPLE_INTEGER := 0; h SIMPLE_INTEGER := 0;
  x  SIMPLE_INTEGER := 0; z SIMPLE_INTEGER := 0;
  r1 SIMPLE_INTEGER := 0; r2 SIMPLE_INTEGER := 0; r3 SIMPLE_INTEGER := 0;
  s0 SIMPLE_INTEGER := 0; s1 SIMPLE_INTEGER := 0;
  t1 SIMPLE_INTEGER := 0; t2 SIMPLE_INTEGER := 0;
  c_min    SIMPLE_INTEGER := -2147483648;    -- 2^31, que dá a volta
  c_um_neg SIMPLE_INTEGER := -1;             -- todos os bits ligados
  p2  SIMPLE_INTEGER := 4;
  p3  SIMPLE_INTEGER := 8;
  p6  SIMPLE_INTEGER := 64;
  p7  SIMPLE_INTEGER := 128;
  p10  SIMPLE_INTEGER := 1024;
  p11  SIMPLE_INTEGER := 2048;
  p13  SIMPLE_INTEGER := 8192;
  p14  SIMPLE_INTEGER := 16384;
  p15  SIMPLE_INTEGER := 32768;
  p17  SIMPLE_INTEGER := 131072;
  p18  SIMPLE_INTEGER := 262144;
  p19  SIMPLE_INTEGER := 524288;
  p21  SIMPLE_INTEGER := 2097152;
  p22  SIMPLE_INTEGER := 4194304;
  p25  SIMPLE_INTEGER := 33554432;
  p26  SIMPLE_INTEGER := 67108864;
  p30  SIMPLE_INTEGER := 1073741824;
  q2  SIMPLE_INTEGER := 536870912;
  q3  SIMPLE_INTEGER := 268435456;
  q6  SIMPLE_INTEGER := 33554432;
  q7  SIMPLE_INTEGER := 16777216;
  q10  SIMPLE_INTEGER := 2097152;
  q11  SIMPLE_INTEGER := 1048576;
  q13  SIMPLE_INTEGER := 262144;
  q17  SIMPLE_INTEGER := 16384;
  q18  SIMPLE_INTEGER := 8192;
  q19  SIMPLE_INTEGER := 4096;
  q22  SIMPLE_INTEGER := 512;
  q25  SIMPLE_INTEGER := 64;
  l_pos PLS_INTEGER;
BEGIN
  FOR blk IN 0 .. p_n - 1 LOOP
    l_pos := p_pos + blk * 64;
    FOR t IN 0 .. 15 LOOP
      w(t) := UTL_RAW.CAST_TO_BINARY_INTEGER(UTL_RAW.SUBSTR(p_raw, l_pos + t * 4, 4));
    END LOOP;
    FOR t IN 16 .. 63 LOOP
      x := w(t - 15);
      IF x >= 0 THEN r1 := TRUNC(x / p7); ELSE r1 := TRUNC((x + c_min) / p7) + q7; END IF;
      r1 := r1 + x * p25;
      IF x >= 0 THEN r2 := TRUNC(x / p18); ELSE r2 := TRUNC((x + c_min) / p18) + q18; END IF;
      r2 := r2 + x * p14;
      IF x >= 0 THEN r3 := TRUNC(x / p3); ELSE r3 := TRUNC((x + c_min) / p3) + q3; END IF;
      z := BITAND(r1, r2); s0 := r1 + r2 - z - z;
      z := BITAND(s0, r3); s0 := s0 + r3 - z - z;
      x := w(t - 2);
      IF x >= 0 THEN r1 := TRUNC(x / p17); ELSE r1 := TRUNC((x + c_min) / p17) + q17; END IF;
      r1 := r1 + x * p15;
      IF x >= 0 THEN r2 := TRUNC(x / p19); ELSE r2 := TRUNC((x + c_min) / p19) + q19; END IF;
      r2 := r2 + x * p13;
      IF x >= 0 THEN r3 := TRUNC(x / p10); ELSE r3 := TRUNC((x + c_min) / p10) + q10; END IF;
      z := BITAND(r1, r2); s1 := r1 + r2 - z - z;
      z := BITAND(s1, r3); s1 := s1 + r3 - z - z;
      w(t) := s1 + w(t - 7) + s0 + w(t - 16);
    END LOOP;
    a := p_ctx.h(0); b := p_ctx.h(1); c := p_ctx.h(2); d := p_ctx.h(3);
    e := p_ctx.h(4); f := p_ctx.h(5); g := p_ctx.h(6); h := p_ctx.h(7);
    FOR t IN 0 .. 63 LOOP
      -- T1 = h + S1(e) + Ch(e, f, g) + K(t) + W(t)
      IF e >= 0 THEN r1 := TRUNC(e / p6); ELSE r1 := TRUNC((e + c_min) / p6) + q6; END IF;
      r1 := r1 + e * p26;
      IF e >= 0 THEN r2 := TRUNC(e / p11); ELSE r2 := TRUNC((e + c_min) / p11) + q11; END IF;
      r2 := r2 + e * p21;
      IF e >= 0 THEN r3 := TRUNC(e / p25); ELSE r3 := TRUNC((e + c_min) / p25) + q25; END IF;
      r3 := r3 + e * p7;
      z := BITAND(r1, r2); s1 := r1 + r2 - z - z;
      z := BITAND(s1, r3); s1 := s1 + r3 - z - z;
      -- Ch: as duas metades são disjuntas, o XOR delas é a soma; NOT e = -1 - e
      r1 := BITAND(e, f); x := c_um_neg - e; r2 := BITAND(x, g);
      t1 := h + s1 + r1 + r2 + g_sha_k(t) + w(t);
      -- T2 = S0(a) + Maj(a, b, c); Maj = (a AND b) + (c AND (a XOR b))
      IF a >= 0 THEN r1 := TRUNC(a / p2); ELSE r1 := TRUNC((a + c_min) / p2) + q2; END IF;
      r1 := r1 + a * p30;
      IF a >= 0 THEN r2 := TRUNC(a / p13); ELSE r2 := TRUNC((a + c_min) / p13) + q13; END IF;
      r2 := r2 + a * p19;
      IF a >= 0 THEN r3 := TRUNC(a / p22); ELSE r3 := TRUNC((a + c_min) / p22) + q22; END IF;
      r3 := r3 + a * p10;
      z := BITAND(r1, r2); s0 := r1 + r2 - z - z;
      z := BITAND(s0, r3); s0 := s0 + r3 - z - z;
      z := BITAND(a, b); x := a + b - z - z;
      r1 := BITAND(a, b); r2 := BITAND(c, x);
      t2 := s0 + r1 + r2;
      h := g; g := f; f := e; e := d + t1; d := c; c := b; b := a; a := t1 + t2;
    END LOOP;
    p_ctx.h(0) := p_ctx.h(0) + a; p_ctx.h(1) := p_ctx.h(1) + b;
    p_ctx.h(2) := p_ctx.h(2) + c; p_ctx.h(3) := p_ctx.h(3) + d;
    p_ctx.h(4) := p_ctx.h(4) + e; p_ctx.h(5) := p_ctx.h(5) + f;
    p_ctx.h(6) := p_ctx.h(6) + g; p_ctx.h(7) := p_ctx.h(7) + h;
  END LOOP;
END sha256_blocos;

-- Acrescenta bytes ao cálculo. Fecha os blocos completos e guarda o resto.
PROCEDURE sha256_update(p_ctx IN OUT NOCOPY t_sha_ctx, p_dados IN RAW) IS
  l_buf   RAW(32767);
  l_len   PLS_INTEGER;
  l_n     PLS_INTEGER;
BEGIN
  l_len := NVL(UTL_RAW.LENGTH(p_dados), 0);
  IF l_len = 0 THEN
    RETURN;
  END IF;
  p_ctx.total := p_ctx.total + l_len;
  -- o resto tem menos de 64 bytes; o pedaço, no máximo 32.704 (ver o laço de
  -- sha256_digest): a soma cabe num RAW
  l_buf := UTL_RAW.CONCAT(p_ctx.resto, p_dados);
  l_len := UTL_RAW.LENGTH(l_buf);
  l_n := TRUNC(l_len / 64);
  IF l_n > 0 THEN
    sha256_blocos(p_ctx, l_buf, 1, l_n);
  END IF;
  p_ctx.resto := CASE WHEN l_n * 64 < l_len THEN UTL_RAW.SUBSTR(l_buf, l_n * 64 + 1) END;
END sha256_update;

-- Fecha o cálculo: preenchimento do FIPS 180-4 e as oito palavras em
-- big-endian. O contexto não serve mais depois disto.
FUNCTION sha256_final(p_ctx IN OUT NOCOPY t_sha_ctx) RETURN RAW IS
  l_bits  NUMBER := p_ctx.total * 8;
  l_resto PLS_INTEGER := NVL(UTL_RAW.LENGTH(p_ctx.resto), 0);
  l_zeros PLS_INTEGER;
  l_out   RAW(32);
BEGIN
  -- 0x80, zeros até sobrar 8 bytes no bloco, e o tamanho em bits, big-endian
  l_zeros := MOD(55 - l_resto + 64, 64);
  sha256_update(p_ctx, HEXTORAW('80' || RPAD('0', l_zeros * 2, '0')
                                || LPAD(TO_CHAR(l_bits, 'FMXXXXXXXXXXXXXXXX'), 16, '0')));
  FOR i IN 0 .. 7 LOOP
    l_out := UTL_RAW.CONCAT(l_out, UTL_RAW.CAST_FROM_BINARY_INTEGER(p_ctx.h(i)));
  END LOOP;
  RETURN l_out;
END sha256_final;

FUNCTION sha256_digest(p_prefixo IN RAW,
                       p_lob     IN BLOB    DEFAULT NULL,
                       p_tam     IN INTEGER DEFAULT NULL) RETURN RAW IS
  co_pedaco CONSTANT PLS_INTEGER := 32704;    -- 511 blocos
  l_ctx  t_sha_ctx;
  l_tam  INTEGER;
  l_pos  INTEGER := 1;
  l_qtd  INTEGER;
  l_raw  RAW(32767);
BEGIN
  l_tam := CASE WHEN p_lob IS NULL THEN 0
                ELSE NVL(p_tam, DBMS_LOB.GETLENGTH(p_lob)) END;
  IF l_tam < 0 OR (p_lob IS NOT NULL AND l_tam > DBMS_LOB.GETLENGTH(p_lob)) THEN
    RAISE_APPLICATION_ERROR(-20900,
      'sha256_digest: tamanho fora do conteúdo. / size beyond the content.');
  END IF;
  sha256_init(l_ctx);
  sha256_update(l_ctx, p_prefixo);
  WHILE l_pos <= l_tam LOOP
    l_qtd := LEAST(co_pedaco, l_tam - l_pos + 1);
    DBMS_LOB.READ(p_lob, l_qtd, l_pos, l_raw);
    sha256_update(l_ctx, l_raw);
    l_pos := l_pos + l_qtd;
  END LOOP;
  g_sha_salvo := l_ctx;
  RETURN sha256_final(l_ctx);
END sha256_digest;

FUNCTION sha256_continua(p_lob IN BLOB, p_ini IN INTEGER DEFAULT 1) RETURN RAW IS
  co_pedaco CONSTANT PLS_INTEGER := 32704;
  l_ctx  t_sha_ctx := g_sha_salvo;
  l_tam  INTEGER := NVL(DBMS_LOB.GETLENGTH(p_lob), 0);
  l_pos  INTEGER := NVL(p_ini, 1);
  l_qtd  INTEGER;
  l_raw  RAW(32767);
BEGIN
  IF l_ctx.h.COUNT = 0 THEN
    RAISE_APPLICATION_ERROR(-20909,
      'sha256_continua sem sha256_digest antes. / sha256_continua needs a previous sha256_digest.');
  END IF;
  WHILE l_pos <= l_tam LOOP
    l_qtd := LEAST(co_pedaco, l_tam - l_pos + 1);
    DBMS_LOB.READ(p_lob, l_qtd, l_pos, l_raw);
    sha256_update(l_ctx, l_raw);
    l_pos := l_pos + l_qtd;
  END LOOP;
  RETURN sha256_final(l_ctx);
END sha256_continua;

FUNCTION hmac_sha256(p_chave IN RAW,
                     p_msg   IN RAW,
                     p_lob   IN BLOB    DEFAULT NULL,
                     p_tam   IN INTEGER DEFAULT NULL) RETURN RAW IS
  l_k    RAW(64);
  l_ipad RAW(64);
  l_opad RAW(64);
  l_salvo t_sha_ctx := g_sha_salvo;     -- o HMAC não mexe no que sha256_continua usa
  l_mac  RAW(32);
BEGIN
  IF p_chave IS NULL THEN
    RAISE_APPLICATION_ERROR(-20902, 'hmac_sha256: chave nula. / null key.');
  END IF;
  -- RFC 2104: chave maior que o bloco vira o hash dela; menor, completa com 0
  l_k := CASE WHEN UTL_RAW.LENGTH(p_chave) > 64 THEN sha256_digest(p_chave)
              ELSE p_chave END;
  l_k := UTL_RAW.CONCAT(l_k, HEXTORAW(RPAD('0', (64 - UTL_RAW.LENGTH(l_k)) * 2, '0')));
  l_ipad := UTL_RAW.BIT_XOR(l_k, HEXTORAW(RPAD('36', 128, '36')));
  l_opad := UTL_RAW.BIT_XOR(l_k, HEXTORAW(RPAD('5C', 128, '5C')));
  l_mac := sha256_digest(UTL_RAW.CONCAT(l_opad,
             sha256_digest(UTL_RAW.CONCAT(l_ipad, p_msg), p_lob, p_tam)));
  g_sha_salvo := l_salvo;
  RETURN l_mac;
END hmac_sha256;

PROCEDURE sha256_autoteste IS
  TYPE t_v IS TABLE OF VARCHAR2(400) INDEX BY PLS_INTEGER;
  l_msg t_v;  l_esp t_v;  l_chv t_v;
  l_hex VARCHAR2(64);
BEGIN
  IF g_sha_ok THEN
    RETURN;
  END IF;
  -- FIPS 180-4: vazio, "abc" e a mensagem de 448 bits (dois blocos no padding)
  l_msg(1) := NULL;
  l_esp(1) := 'E3B0C44298FC1C149AFBF4C8996FB92427AE41E4649B934CA495991B7852B855';
  l_msg(2) := RAWTOHEX(UTL_RAW.CAST_TO_RAW('abc'));
  l_esp(2) := 'BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD';
  l_msg(3) := RAWTOHEX(UTL_RAW.CAST_TO_RAW(
                'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq'));
  l_esp(3) := '248D6A61D20638B8E5C026930C3E6039A33CE45964FF2167F6ECEDD419DB06C1';
  FOR i IN 1 .. 3 LOOP
    IF RAWTOHEX(sha256_digest(HEXTORAW(l_msg(i)))) != l_esp(i) THEN
      RAISE_APPLICATION_ERROR(-20909,
        'SHA-256 diverge do vetor ' || i || ' do FIPS 180-4. / SHA-256 does not '
        || 'match FIPS 180-4 test vector ' || i || '.');
    END IF;
  END LOOP;
  -- RFC 4231, casos 1 a 4, 6 e 7 (o 5 trunca a saída, e o carimbo não trunca)
  l_chv(1) := RPAD('0B', 40, '0B');
  l_msg(1) := RAWTOHEX(UTL_RAW.CAST_TO_RAW('Hi There'));
  l_esp(1) := 'B0344C61D8DB38535CA8AFCEAF0BF12B881DC200C9833DA726E9376C2E32CFF7';
  l_chv(2) := RAWTOHEX(UTL_RAW.CAST_TO_RAW('Jefe'));
  l_msg(2) := RAWTOHEX(UTL_RAW.CAST_TO_RAW('what do ya want for nothing?'));
  l_esp(2) := '5BDCC146BF60754E6A042426089575C75A003F089D2739839DEC58B964EC3843';
  l_chv(3) := RPAD('AA', 40, 'AA');
  l_msg(3) := RPAD('DD', 100, 'DD');
  l_esp(3) := '773EA91E36800E46854DB8EBD09181A72959098B3EF8C122D9635514CED565FE';
  l_chv(4) := '0102030405060708090A0B0C0D0E0F10111213141516171819';
  l_msg(4) := RPAD('CD', 100, 'CD');
  l_esp(4) := '82558A389A443C0EA4CC819899F2083A85F0FAA3E578F8077A2E3FF46729665B';
  l_chv(5) := RPAD('AA', 262, 'AA');
  l_msg(5) := RAWTOHEX(UTL_RAW.CAST_TO_RAW(
                'Test Using Larger Than Block-Size Key - Hash Key First'));
  l_esp(5) := '60E431591EE0B67F0D8A26AACBF5B77F8E0BC6213728C5140546040F0EE37F54';
  l_chv(6) := RPAD('AA', 262, 'AA');
  l_msg(6) := RAWTOHEX(UTL_RAW.CAST_TO_RAW(
                'This is a test using a larger than block-size key and a larger '
                || 'than block-size data. The key needs to be hashed before being '
                || 'used by the HMAC algorithm.'));
  l_esp(6) := '9B09FFA71B942FCB27635FBCD5B0E944BFDC63644F0713938A7F51535C3A35E2';
  FOR i IN 1 .. 6 LOOP
    l_hex := RAWTOHEX(hmac_sha256(HEXTORAW(l_chv(i)), HEXTORAW(l_msg(i))));
    IF l_hex != l_esp(i) THEN
      RAISE_APPLICATION_ERROR(-20909,
        'HMAC-SHA256 diverge do vetor ' || i || ' da RFC 4231. / HMAC-SHA256 '
        || 'does not match RFC 4231 test vector ' || i || '.');
    END IF;
  END LOOP;
  g_sha_ok := TRUE;
END sha256_autoteste;

END PL_FPDF_UTIL;
/
