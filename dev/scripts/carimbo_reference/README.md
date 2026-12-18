# Referência: carimbo de integridade (HU-06, formato 1)

Referência em Python do carimbo de integridade descrito na HU-06
([`docs/HISTORIAS.md`](../../../docs/HISTORIAS.md)), validada contra leitores
independentes, para ser portada a `PL_FPDF.StampPDF`, `VerifyStamp` e
`GetStampInfo`.

## Por que existe

O carimbo é escrito como **atualização incremental** (ISO 32000-1, 7.5.6) sobre
um PDF que a biblioteca não gerou necessariamente: xref clássica ou em stream,
páginas com `Resources`, `MediaBox`, `CropBox` e `Rotate` herdados, objetos
indiretos onde se esperaria valor direto, revisões anteriores. Um erro de
offset, de `/Prev` ou de matriz não estoura — o arquivo abre, o carimbo
aparece no lugar errado, ou a verificação aceita o que devia recusar. Por isso
o formato é fechado aqui primeiro, e o PL/SQL só começa depois que esta
referência estiver aprovada.

O desenho, a revisão e a leitura do PDF são feitos à mão, porque é isso que
precisa ser portado. SHA-256 e HMAC-SHA256 vêm do `hashlib` e do `hmac` do
Python: são a régua, não o que se porta. No PL/SQL não há `DBMS_CRYPTO`,
eliminado de propósito nesta base. A implementação própria de lá vai ser
conferida contra os vetores `VETORES_SHA256` e `VETORES_HMAC` daqui.

## O que a referência faz

- `stamp_pdf(pdf, opcoes, chave)` devolve o PDF carimbado e o JSON de
  informações. Acrescenta uma revisão com o conteúdo da página envolvido em
  `q … Q`, o desenho do carimbo (caixa, título, algoritmo, hash, tamanho, data
  UTC e QR), a fonte e o dicionário `/PLFPDF_Carimbo` (`/V /Alg /Len /Hash /MAC
  /Date /Params`). Na página nova (`new_page`), acrescenta a página e reescreve
  `Kids` e `Count` da raiz.
- `verify_stamp(pdf, chave, exigir)` devolve um dos 12 motivos do contrato
  (`OK`, `NO_STAMP`, `INVALID_PDF`, `UNSUPPORTED_FORMAT`, `INVALID_STAMP`,
  `INSUFFICIENT_LEVEL`, `KEY_REQUIRED`, `TRUNCATED`, `HASH_MISMATCH`,
  `AUTHENTICATION_FAILED`, `STAMP_MODIFIED`, `LATER_REVISION`), na ordem de
  precedência aprovada: o nível insuficiente é recusado antes de qualquer
  conta, e a comparação do carimbo reconstruído se limita à extensão da
  revisão dele — o que vem depois é `LATER_REVISION`, não adulteração.
- As recusas de `stamp_pdf` usam a faixa -20900 a -20909:
  - PDF cifrado ou assinado: -20904;
  - xref híbrida, PDF sem páginas, conteúdo com `q`/`Q` desequilibrado ou que
    a leitura não interpreta (imagem inline de tamanho ambíguo incluída),
    fluxo com filtro fora de FlateDecode e ASCIIHexDecode: -20906;
  - referência a objeto inexistente, `/Contents` que não é fluxo nem array:
    -20903;
  - opção desconhecida, de tipo errado, número não finito, data impossível,
    título fora do WinAnsi, carimbo fora da área visível: -20901;
  - chave com menos de 32 bytes: -20902; documento acima do limite: -20907.

## Validação

```
python dev/scripts/carimbo_reference/validate.py
```

252 verificações, em quatro camadas:

1. **Vetores oficiais**:
   - SHA-256 do FIPS 180-4: vazio, `abc`, 448 bits e um milhão de `a`;
   - HMAC-SHA256 da RFC 4231: casos 1 a 4, 6 e 7, incluindo a chave maior que
     o bloco.

   São os mesmos que o autoteste do PL/SQL vai usar. Um hash errado ainda
   "funciona" consigo mesmo; só o vetor conhecido pega.
2. **Leitores externos** — os PDFs carimbados passam no `qpdf --check` e abrem
   no MuPDF, que confere páginas, texto e as fontes que a página declara. O QR,
   renderizado a 200 dpi, é lido pelo zxing-cpp com o conteúdo exato. As
   quatro rotações (0, 90, 180 e 270) conferem a posição e a orientação do QR
   na página como o leitor a mostra.
3. **Critérios CA-01 a CA-08**:
   - xref clássica e em stream; herança de recursos; revisão incremental
     anterior; `new_page`; URL com `{hash}`;
   - cada um dos 12 motivos do `verify_stamp`, provocado de propósito;
   - o limite do nível A, deixado explícito: quem recalcula o hash e reescreve
     o dicionário passa, que é o que o nível A promete;
   - cada recusa de `stamp_pdf`, inclusive o arquivo um byte acima do limite.
4. **Os ajustes das homologações e os níveis visuais (CT-01 a CT-13)**. Rodados contra o código
   anterior a cada ajuste, todos falham, menos o CT-03, que passava por
   acaso e fica como guarda da leitura pela cadeia:
   - números fracionários (8.125, 20.555) emitidos e verificados;
   - `q` sem `Q`, `q` e `Q` dentro de string, hexadecimal, comentário, nome e
     imagem inline;
   - `%%EOF` e um `startxref … %%EOF` inteiro dentro de um fluxo;
   - `/Contents`, `/Kids`, `/Count`, `/Resources` e `/Font` indiretos, e o
     nome da fonte do carimbo já em uso na página;
   - opções inválidas, data impossível, carimbo fora da página;
   - dicionário inválido, arquivo cortado em quatro pontos, limite;
   - o `/MAC` conferido pelo `openssl` sobre a canônica montada à mão no
     próprio teste, sem passar por `canonica()` nem `mac()`;
   - imagem inline com `EI` dentro dos dados, ASCIIHex, `/L`, e as ambíguas
     recusadas; assinatura dentro de object stream comprimido, e a palavra
     `/ByteRange` num texto, que não é assinatura; cada campo do dicionário
     fora do domínio dando `INVALID_STAMP`, sem exceção;
   - fluxo de conteúdo com `/Length` indireto; PDF cifrado com object streams
     e `/Encrypt` direto no trailer, recusado com -20904;
   - conteúdo em `[/ASCIIHexDecode /FlateDecode]`, como o próprio PL_FPDF
     grava uma página comprimida; filtro fora da lista e parâmetro numa cadeia
     recusados;
   - dependência ausente (CT-13): sem o `font_reference`, `stamp_pdf` e
     `verify_stamp` deixam subir o `ModuleNotFoundError`, em vez de responder
     -20903 ou `STAMP_MODIFIED` ([#23](https://github.com/Maxwbh/pl_fpdf/issues/23)).

Dependências:

| O quê | Para quê | Como instalar |
|---|---|---|
| `pymupdf` | abrir, extrair texto e renderizar | `pip install pymupdf` |
| `zxing-cpp` | ler o QR | `pip install zxing-cpp` |
| `pillow`, `numpy` | a imagem da página para o zxing | `pip install pillow numpy` |
| `matplotlib` | larguras das fontes core, pelo `font_reference` | `pip install matplotlib` |
| `reportlab` | tabela WinAnsi, pelo `font_reference` | `pip install reportlab` |
| `qpdf`, `openssl` | estrutura do arquivo e o `/MAC` conferido por fora | `apt-get install qpdf openssl` |

O `validate.py` confere a lista antes de começar e, se faltar alguma, para
com o nome dela e o comando de instalação. Dentro da referência, só a falha de
leitura do PDF vira -20903 (`FALHAS_DE_LEITURA`); erro de ambiente sobe como
é.

## Amostras para a homologação cruzada

`homologacao/` guarda seis casos — xref clássica e em stream, níveis A e B,
QR, números fracionários, `/Rotate` herdado, `new_page`, revisão anterior,
título com acentos e travessão, e um documento gerado pelo próprio PL_FPDF
no Oracle, comprimido —, cada um com o original, o carimbado e, no
`manifesto.json`, as opções, a data, a chave e o `GetStampInfo` esperado.

```
python dev/scripts/carimbo_reference/gen_amostras.py --check
```

O CI refaz cada carimbado a partir do original gravado e exige o mesmo
arquivo, byte a byte: é a trava do formato congelado. A porta em PL/SQL é
conferida contra os mesmos arquivos, nos dois sentidos — o Oracle tem de
produzir o carimbado a partir do original, e o `VerifyStamp` dele tem de dar
`OK` para cada carimbado daqui. Os originais ficam gravados, e o
`gen_amostras.py` nunca refaz um que já existe: o MuPDF não gera os mesmos
bytes duas vezes, e o do PL_FPDF não tem construtor em Python.

`dev/tests/test_carimbo.sql` embute as amostras e confere a porta no banco,
pelas três funções públicas; é gerado por `gen_teste.py`, e o CI acusa quando
ele fica atrás das amostras.

## No banco: homologação cruzada e medidas

Duas ferramentas para quem tem um Oracle com o PL_FPDF instalado. O caminho
principal é o `run_tests.py`, que as roda como etapas: a homologação entra no
"tudo" (e é pulada quando nem o package nem a referência mudaram), e as medidas,
que demoram, só com `--medir`. As falhas entram no consolidado do runner, e o
progresso fica no mesmo `.plfpdf_estado.json`.

A conexão é a do `run_tests.py`: `--user`, `--password`, `--dsn` e `--wallet`,
ou as variáveis `PLFPDF_USER`, `PLFPDF_PASSWORD` e `PLFPDF_DSN`; sem senha, ela
é perguntada. No Autonomous Database, `--wallet` (ou `TNS_ADMIN`) aponta o
diretório do wallet, e o alias vem do `tnsnames.ora`:

```
pip install -r dev/scripts/requirements.txt          # e o qpdf no PATH
python dev/scripts/run_tests.py --carimbo --user MEU_USER --dsn devimesclaudo_high --password ...
python dev/scripts/run_tests.py --medir   --user MEU_USER --dsn devimesclaudo_high --password ...
python dev/scripts/run_tests.py --medir --tamanhos 0.1,1 --layout complete ...
```

Os dois scripts continuam rodando sozinhos, com as mesmas opções de conexão:

```
python dev/scripts/carimbo_reference/homologa_oracle.py --user MEU_USER --dsn devimesclaudo_high --password ...
python dev/scripts/carimbo_reference/mede_oracle.py     --user MEU_USER --dsn devimesclaudo_high --password ... --json medidas.json
```

- `homologa_oracle.py` roda nos dois sentidos todos os cenários dos testes da
  referência: o Oracle emite e o resultado tem de ser igual ao da referência,
  byte a byte, ou a mesma recusa — e o que ele emite passa pelo
  `verify_stamp`, pelo qpdf, pelo MuPDF e pelo zxing-cpp; a referência emite
  as variantes adulteradas, e o `VerifyStamp` tem de devolver o mesmo JSON.
- `mede_oracle.py` mede tempo e memória do `StampPDF` e do `VerifyStamp` em
  100 KB, 1 MB, 10 MB e 50 MB, e confere cada resultado pela referência.

### Homologar num outro banco (o 19c, por exemplo)

Sem credencial em arquivo: o usuário e o DSN vão por `--user` e `--dsn` (ou
`PLFPDF_USER` e `PLFPDF_DSN`), a senha por `--password`, por `PLFPDF_PASSWORD`
ou pela pergunta do próprio script — esta última não fica no histórico do
shell. Num usuário de teste:

```
python dev/scripts/run_tests.py --full     # compila, suíte inteira e homologação do carimbo
python dev/scripts/run_tests.py --medir    # medidas em dev/amostras/medidas_carimbo.json
```

A memória sai de `V$MYSTAT`; sem `SELECT` nela, só o tempo é medido. O
autoteste do SHA-256 roda em toda chamada: se o `SIMPLE_INTEGER` de um banco
não der a volta em 2^32 como o 26ai, o carimbo recusa com -20909 em vez de
emitir hash errado.

**O que esta validação não prova** e fica para o Oracle: a independência de
NLS e de fuso na porta (aqui, só o fuso do processo muda); o consumo de
memória e o tempo nos quatro tamanhos do CA-08. O `LIMITE` (50 MB) foi
definido pelo mantenedor com as medidas do 19c e do 26ai.

## Regras que a porta precisa repetir exatamente

- **Números**: aritmética decimal — o `NUMBER` do Oracle, nunca
  `BINARY_DOUBLE` —, arredondamento só na escrita, `ROUND(x, 2)`: metade para
  longe do zero (8.125 → 8.13, -1.005 → -1.01; o `round` do Python daria
  8.12). Sem zero à direita, ponto decimal, independente de NLS. As opções
  numéricas são arredondadas na entrada, antes do desenho, do `/Params` e da
  canônica: os três usam o mesmo valor, na emissão e na reconstrução.
- **Matriz por rotação** (caixa de corte x0, y0, x1, y1): 0 → `[1 0 0 1 x0
  y0]`, 90 → `[0 1 -1 0 x1 y0]`, 180 → `[-1 0 0 -1 x1 y1]`, 270 → `[0 -1 1 0
  x0 y1]`.
- **Área visível**: o carimbo inteiro dentro da caixa visível, ou -20901. Sem
  procurar área livre.
- **`q`/`Q`**: o conteúdo da página é lido por operadores — fora de
  comentário, string literal (aninhada, com escape), string hexadecimal, nome
  e dados de imagem inline. A imagem inline termina no tamanho de `/L` ou
  `/Length`, quando houver; sem eles, no primeiro `EI` cercado de espaço. Nível
  negativo ou final diferente de zero: -20906. O que não se lê: -20906.
- **Objetos indiretos**: só um valor que É uma referência (`n g R`) é seguido.
  Um dicionário direto com referência dentro, como `<</Font<</F1 3 0 R>>>>`, é
  usado como está.
- **`/Contents` reescrito** sempre como array direto: `[q, fluxos originais…,
  Q, carimbo]`, seja o original uma referência a fluxo, um array ou uma
  referência a um array.
- **Nome da fonte**: `PLFPDFStampF`; se a página já o usa, `PLFPDFStampF1`,
  `PLFPDFStampF2`…, o primeiro livre, comparando os nomes com os `#xx`
  desfeitos.
- **Ordem dos objetos na revisão**: os existentes reescritos primeiro, depois
  os novos em ordem crescente; xref em stream com `/W [1 4 2]`, sem
  compressão.
- **Revisões**: pela cadeia de `/Prev`, a partir do último `startxref … %%EOF`
  completo do arquivo. Cada revisão termina no `startxref <offset dela>
  %%EOF` que vem depois da seção dela — não em qualquer `%%EOF`, que pode
  estar dentro de um fluxo.
- **Arquivo cortado**: toda revisão da cadeia tem de se ler, senão
  `INVALID_PDF`. Sem carimbo na cadeia e com bytes depois da última revisão
  completa, `TRUNCATED`, não `NO_STAMP`: há conteúdo incompleto ou não
  reconhecido depois da última revisão válida — o caso típico é o arquivo
  cortado no meio da revisão do carimbo, mas os bytes também podem ser outra
  coisa acrescentada, e o motivo não afirma qual. Cortado exatamente no fim
  do original, é o original: `NO_STAMP`.
- **Imagem inline**: o tamanho dos dados tem de ser conhecido — `/L` ou
  `/Length`, as dimensões de uma imagem sem filtro, ou o fim de um filtro
  ASCII. Filtro binário sem `/L`, ou espaço de cor por nome de recurso: a
  imagem é ambígua e a página é recusada (-20906), em vez de presumir que o
  primeiro `EI` cercado de espaço é o fim.
- **Assinatura**: pela estrutura — `/Perms` no catálogo, `/SigFlags` com o
  bit 1, ou campo `/FT /Sig` (herdável) com `/V`. Procurar `/ByteRange` nos
  bytes acusava o PDF que só menciona a palavra e não via a assinatura dentro
  de um object stream comprimido. Limite que fica: assinatura num objeto que
  nenhum campo aponta não conta — e não é assinatura que um leitor mostre.
- **Dicionário do carimbo**: cada campo no domínio do formato 1 antes de
  qualquer comparação — exatamente os campos esperados, sem repetição;
  `/Hash` e `/MAC` com 64 dígitos hexadecimais minúsculos; `/Len` inteiro
  positivo; `/Date` que existe no calendário; `/Params` com as opções que o
  `StampPDF` escreveria, no domínio delas e na forma arredondada. Fora disso,
  `INVALID_STAMP`, nunca exceção.
- **Dicionário lido pelas entradas de topo**: string literal, string
  hexadecimal e dicionário aninhado são pulados inteiros. Um `<AB>` no fim de
  um dicionário aninhado fecha só a string, não o nível — e o `/Filter` ou o
  `/Length` de um `/Encrypt` direto no trailer não são os do fluxo.
- **`/Length` do fluxo de conteúdo** pode ser indireto; o do `/Encrypt` é
  conferido nos trailers antes de qualquer object stream ser aberto (-20904).
- **Comparação de hash e MAC em tempo constante**.
