# Histórias de desenvolvimento — lacunas priorizadas

**DOCUMENTO DE MANUTENÇÃO.** Não é documentação de quem usa a biblioteca.
Quem usa quer saber o que a API faz, e isso está em `docs/API_REFERENCE.md` e
em `docs/DOCUMENTATION.md`.

Aqui está o **como**: uma história por lacuna, com a lógica definida, o caso
de uso que a justifica e o critério que diz quando acabou. O **o que** e o
**em que ordem** ficam em `docs/ROADMAP.md`, nas seções de iniciativas e de
prioridades — cada iniciativa (R-01, R-02…) aponta a sua história. A medição
de demanda de setembro/2026, que deu origem às primeiras histórias, está no
histórico técnico do `docs/MANUTENCAO.md`.

Cada história se pretende auto-suficiente: quem pegar uma não deveria precisar
reconstruir o raciocínio, só ler e executar.

**O que toda história traz**, desde dezembro/2026: na abertura, uma linha com
**estado**, **iniciativa** do roadmap e **prioridade**; depois a história
(como, quero, para), o escopo, a definição técnica, os critérios de aceite,
os cenários essenciais de teste e, quando houver, as **decisões pendentes**
que bloqueiam o desenvolvimento. História concluída não é reescrita: o que
foi especificado antes fica como estava, e a diferença para o que foi
entregue vem marcada.

---

## Ordem e dependências

```
HU-00 (medicao)      CONCLUIDA
   |
   +--> HU-01 WinAnsi   CONCLUIDA na 3.4.0
   |
   +--> HU-02 Subset de TTF   (independente; pode ir em paralelo)

HU-03  links e marcadores, em tres entregas: 03A link interno --> 03B
       marcadores; 03C sumario depende das duas. Independe da HU-01: o
       /Title do marcador e text string do PDF, nao texto de fonte WinAnsi
       (a dependencia que este diagrama mostrava foi corrigida em dez/2026)

HU-04  fora da fila — reavaliar so com norma citavel
HU-05  levantamento; nao bloqueia ninguem
HU-06  carimbo de integridade; independente, pedido do mantenedor
       (nao vem da medicao)
HU-07  tabela com paginacao automatica; independente
HU-08  homologacao APEX; independente, validacao e nao codigo
HU-09  codificacao das strings de metadados (/Info); correcao, independente
HU-10  leitura hierarquica dos dicionarios PDF; correcao, a investigar
```

HU-00 vinha antes porque podia **mudar o tamanho** da HU-01: se a tabela de
larguras também estivesse errada, a HU-01 cresceria e deixaria de ser só
conversão de saída. A medição respondeu que não — a tabela estava intacta —, e
a HU-01 saiu no tamanho previsto.

**Registro de setembro/2026:** as duas primeiras histórias estão concluídas, e
vale dizer **como**: nenhuma das duas premissas que as originaram se
confirmou. A HU-00 supunha colisão de chaves na tabela de larguras, e não
havia; a HU-01 supunha `ORA-29275` na escrita do texto, e o erro era
`ORA-06502`, por outro motivo. As histórias continuam aqui inteiras, com o que
se mediu ao lado do que se supôs, porque é esse par que ensina alguma coisa —
apagar a suposição deixa só o resultado, que qualquer um refaz.

---

## HU-00 — Medir a tabela de larguras antes de mexer em qualquer coisa

**CONCLUÍDA.** Medida em setembro/2026, e o resultado **contradisse a
suposição**: a tabela de larguras estava correta. Ver "O que a medição
respondeu", no fim desta história.

**Tipo:** investigação (spike). Não entrega funcionalidade; entrega uma
resposta que decide o tamanho da HU-01.

**Como** mantenedor,
**quero** saber se `GetStringWidth` erra a largura de caractere acentuado,
**para** dimensionar a HU-01 antes de começar, em vez de descobrir no meio.

### A dúvida, precisamente

`p_larguras_de` (`src/PL_FPDF.pkb:693`) monta a tabela de larguras assim:

```sql
for i in 0..255 loop
  mySet(chr(i)) := to_number(substr(p_tabela, i * 4 + 1, 4));
end loop;
```

A chave e `chr(i)`. O `docs/MANUTENCAO.md` desta base já documenta que **`CHR(n)` não
devolve um byte**: devolve o caractere cuja codificação, no charset do banco,
é o valor `n`. Em AL32UTF8, os valores de 128 a 255 sozinhos não são UTF-8
válido.

Se as 128 chaves altas saem invalidas, colididas ou iguais entre si, então
`GetStringWidth` de qualquer texto acentuado devolve número errado. E largura
errada não erra só a largura: **alinhamento a direita, centralização,
`MultiCell` e quebra de linha** saem todos do lugar, porque todos dependem
dela.

### Como medir

Bloco anônimo na SQL Window, alcançável pelo runner Python, comparando o que
`GetStringWidth` devolve com o valor que a tabela deveria ter para as 128
posições de 128 a 255. Os valores de referência saem dos AFM da Adobe, que
`dev/scripts/font_reference/` já usa.

Três perguntas a responder, nessa ordem:

1. `chr(i)` para `i` de 128 a 255 devolve 128 valores **distintos**?
   (`SELECT COUNT(DISTINCT chr(i))` sobre a faixa.)
2. `GetStringWidth` de cada caractere acentuado do português bate com o AFM?
3. Se não bate: erra por colisão de chave, ou por `NO_DATA_FOUND` silenciado
   em algum lugar?

### Critério de aceite

- [x] Um diagnóstico que imprime a resposta das três perguntas e roda pelo
      `run_tests.py` — saiu como `dev/tests/diag_winansi.sql`, que mede a
      conversão inteira e não só a tabela
- [x] O resultado registrado na HU-01, que passou a ter escopo definido
- [x] Havendo defeito: teste de regressão antes do conserto — `test_winansi.sql`

**Estimativa:** 1 dia. E barato e evita começar a HU-01 pelo lado errado.
**Real:** menos que isso, e pagou o preço previsto: a HU-01 não começou pelo
lado errado.

### O que a medição respondeu

As três perguntas, na ordem em que foram feitas:

1. **`chr(i)` de 128 a 255 devolve 128 valores distintos?** No 19c
   medido, sim: os 256 devolveram 256 chaves distintas, e nenhuma colidiu.
   **Correção de dezembro/2026 à explicação, não ao resultado.** Esta linha
   dizia que `CHR(231)` "pede o caractere U+00E7". Não pede: a documentação
   da Oracle define o `CHR(n)` pelo **equivalente binário** de `n` no charset
   do banco, e diz que, em charset multibyte, um valor que não é um ponto de
   código inteiro **não é validado e dá resultado indeterminado**. Em
   AL32UTF8, `CHR(231)` é um desses casos. As chaves distintas do 19c eram
   um comportamento indeterminado que por acaso servia — e o **Oracle 26ai**
   mostrou isso: lá, o mesmo `CHR(i)` levanta `ORA-29275` de 194 a 244, que
   é por que a 3.3.0 não funciona no 26ai e a 3.4.0 tirou o `CHR(i)` da
   tabela de larguras.
2. **`GetStringWidth` do acentuado bate com o AFM?** Sim, quando chega a
   consultar. E o valor certo e o **mesmo do glifo base**: nas 14 fontes
   padrão o acentuado tem a largura de avanço do caractere que acentua — `a` e
   `a` com til medem 556, `c` e cedilha medem 500. Uma versão anterior do teste
   exigia que diferissem, no palpite de que o acentuado seria mais largo, e
   falhava por estar errada ela.
3. **Erra por colisão ou por `NO_DATA_FOUND` silenciado?** Por nenhum dos dois.
   `GetStringWidth('Sao Paulo')` com til levantava **`ORA-06502`**, e a causa
   estava três linhas antes da tabela: o `subtype car is varchar2(1)` guarda
   **um byte**, e o caractere tem dois em AL32UTF8. Estourava ao recortar a
   string, antes de qualquer consulta.

**O que isso mudou na HU-01:** nada a acrescentar, e uma armadilha a menos.
A HU-01 seguiu sendo conversão de saída, e o `subtype car` entrou junto no
conserto, por ser o mesmo defeito de origem — tratar byte e caractere como a
mesma coisa.

---

## HU-01 — Texto com acento sai correto nas fontes core

**CONCLUÍDA na 3.4.0.** Entregue em setembro/2026, com **uma diferença de
projeto** em relação ao que está escrito abaixo: a conversão não pode sair em
RAW, e o texto vai para o PDF em **escape octal**. Ver "Como ficou", no fim
desta história — o motivo foi medido, não escolhido.

**Peso: o mais alto da fila.** Não é funcionalidade que falta — é defeito na
superfície mais usada da biblioteca.

> **Como ler esta história.** Do "O defeito" até "Como testar" está a
> **especificação original**, de setembro/2026, guardada como foi escrita —
> com uma correção marcada no caso de uso 3. O **resultado da investigação**
> está na HU-00, e a **implementação entregue**, em "Como ficou".

**Como** desenvolvedor que gera boleto, nota e relatório em português,
**quero** que `Cell`, `MultiCell`, `Write`, `Text` e os overlays escrevam
acento corretamente com as fontes padrão,
**para** não precisar embutir uma fonte TrueType de 380 KB só para escrever
"Endereço de cobrança".

### O defeito

O dicionário da fonte declara `/Encoding /WinAnsiEncoding`
(`src/PL_FPDF.pkb:1821`, `1838`, `9165`), mas **nada converte o texto** de
AL32UTF8 para WinAnsi antes de escrever no stream de conteúdo.

O `a` com acento agudo e U+00E1. Em AL32UTF8 ele sai do banco como **dois
bytes**, C3 A1. Esses dois bytes vão crus para o PDF. O leitor, que foi
avisado de que aquele stream esta em WinAnsi, resolve C3 como `A` com til e
A1 como `¡` — e desenha **dois glifos errados** no lugar de um certo.

Está mascarado hoje porque os exemplos da base evitam acento.

### Casos de uso

1. **Boleto brasileiro.** "Nome do Sacado", "Instruções", "Não receber após o
   vencimento" — endereço com acento e o caso comum, não o excepcional.
2. **Relatório administrativo.** Cabeçalho "Relatório de Produção — Marco" com
   `Cell` centralizada: hoje sai com dois glifos errados **e** desalinhada, se
   a HU-00 confirmar o defeito de largura.
3. **Recusa explicita.** Um título que traga um caractere que **não existe**
   no cp1252 — um ideograma como `漢`, ou o `≤` — deve **avisar**, não
   desenhar lixo em silêncio. *Corrigido em dezembro/2026: o exemplo era o
   travessão `—` e as aspas curvas `“ ”`, e eles **existem** no cp1252
   (0x97, 0x93 e 0x94); a entrega os converte.*

### Definição da lógica

**Passo 1 — referência em Python antes da porta.** E o método desta base, e
foi o que separou "desenha um símbolo" de "um leitor decodifica" no QR Code.

Em `dev/scripts/winansi_reference/`:
- tabela Unicode -> WinAnsi (cp1252) das 224 posições imprimíveis, gerada de
  fonte primária, não digitada a mão;
- um PDF de prova produzido por biblioteca externa, com as 224 posições;
- leitura de volta com **MuPDF** conferindo caractere a caractere.

Só depois disso a tabela vai para o PL/SQL, e vai **gerada**, com o cabeçalho
"NÃO EDITE A MÃO" que as tabelas de fonte desta base já usam.

**Passo 2 — a conversão, em RAW.**

```
p_para_winansi(p_texto in varchar2) return raw
```

Trabalhar em RAW do início ao fim: `UTL_RAW.CAST_TO_RAW` na entrada,
`UTL_RAW.CONCAT` para montar. Não remontar byte a byte num VARCHAR2 — a
armadilha já paga desta base: `SUBSTRB(x, k, 1)` extrai um byte, e um byte do
meio de um caractere multibyte não volta como ele.

**Passo 3 — a recusa.** Caractere sem correspondente no cp1252 levanta erro
próprio, com o caractere e a posição na mensagem. Não trocar por `?` nem
descartar. E o princípio 2 da base: recusar em vez de entregar errado. Um
`≤` virando `?` em silêncio e o tipo de defeito que só aparece quando o
documento já foi assinado.

**Passo 4 — onde chamar.** Na saída de texto, e **só quando a fonte for
core**. Fonte TrueType embutida tem a própria codificação e não passa por
aqui — passar quebraria o que hoje funciona.

**Passo 5 — `SetUTF8Enabled` passa a significar alguma coisa.** Hoje
`g_utf8_enabled` (`src/PL_FPDF.pkb:303`) e escrito pelo setter, lido pelo
getter, e **nada mais o consulta**: o ajuste não tem efeito nenhum. Duas
saídas honestas — ou ele governa esta conversão, ou sai da spec. Não deixar
como esta, que é o pior dos três.

**Passo 6 — lint que impeça a volta.** Nenhuma escrita de texto com fonte core
sem passar pela conversão. Em `dev/scripts/plsql_lint/`, no padrão dos outros:
cabeçalho explicando o defeito que ele guarda.

### Critério de aceite

- [x] Referência Python validada contra MuPDF — **217/217** posições, não 224;
      ver "Como ficou" para o motivo do número
- [x] Tabela no PL/SQL gerada, não digitada — `dev/scripts/winansi_reference/`
- [x] `Cell`, `MultiCell`, `Write`, `Text` e overlays convertem com fonte core
- [x] Fonte TrueType embutida **não** passa pela conversão (não regride)
- [x] Caractere fora do cp1252 levanta erro próprio com posição na mensagem
      (`ORA-20203`)
- [x] `SetUTF8Enabled` **saiu da spec** — das duas saídas honestas, a que
      corresponde ao que a biblioteca faz: a conversão não é opcional
- [x] Lint no CI — `check_byte_chars.py`, regras 3 e 4
- [x] `CHANGELOG` com uma linha; o relato longo no comentário do código

### Como testar

- PDF com as posições do cp1252, extraído e comparado caractere a caractere
  com o esperado
- Um caso que confirme a **recusa** do caractere fora da tabela — e que falhe
  se voltar `ORA-06502` em vez do erro próprio
- Regressão: um documento com fonte TrueType embutida continua idêntico

**Estimativa:** 3 a 5 dias, mais o que a HU-00 acrescentar. A HU-00 não
acrescentou nada.

### Como ficou

Três coisas saíram diferentes do que está escrito acima, e as três por
medição.

**1. A saída não e RAW — e escape octal.** O passo 2 mandava trabalhar em RAW
do início ao fim, e está certo *para a conversão*; errado para a **escrita**.
O documento desta base e montado num CLOB e convertido no fim por
`DBMS_LOB.CONVERTTOBLOB`, que recodifica pelo charset do banco: qualquer byte
acima de `0x7F` colocado ali e reescrito na saída. Medido no diagnóstico:
**256 bytes entram, 422 saem**. Então o byte convertido não pode ir cru. Vai
como `\ddd`, o escape octal que o próprio PDF define para string — que é ASCII
e atravessa o CLOB intacto. `p_texto_pdf` converte e escapa numa passagem só.

Isto vale para todo binário que sair por este caminho, não só para texto: e o
mesmo motivo pelo qual o stream de imagem sai em hexadecimal com
`/ASCIIHexDecode` declarado.

**2. São 27 exceções, não 224 posições.** O cp1252 tem **251** posições
definidas, não 224, e cinco indefinidas (`0x81`, `0x8D`, `0x8F`, `0x90`,
`0x9D`). De `0xA0` a `0xFF` ele coincide com o Latin-1, e ali o byte **e** o
ponto de código — não precisa de tabela, precisa de identidade. Só as 27
posições de `0x80` a `0x9F` exigem mapa: travessão, aspas curvas, euro,
reticencias. A tabela no PL/SQL e um `CASE` de 27 ramos mais a identidade, e
não um vetor de 224 entradas.

A validação contra MuPDF fechou **217/217**, com duas diferenças conhecidas e
esperadas: `0xA0` volta como espaço e `0xAD` como hífen, que e o que o Anexo D
do ISO 32000 manda.

**3. O `ORA-06502` da HU-00 entrou no mesmo conserto.** O `subtype car is
varchar2(1)` da tabela de larguras guarda um byte; a consulta passou a ser
feita por `chr(p_winansi_byte(...))`, que devolve o caractere de um só byte
que a tabela indexa. O `.exists` voltou, para que posição ausente não levante
`NO_DATA_FOUND` de dentro de uma medida.

**Onde esta:** `p_winansi_byte` e `p_texto_pdf` em `src/PL_FPDF.pkb`;
referência em `dev/scripts/winansi_reference/`; testes em
`dev/tests/test_winansi.sql` e `dev/tests/diag_winansi.sql`.

---

## HU-02 — Fonte embutida sem carregar a fonte inteira

**Estado:** proposta, quase pronta — falta a referência do passo 2 ·
**Iniciativa:** R-02 · **Prioridade:** P1 (proposta).

**Peso: alto, e o único item da fila com impacto medido em número.**

**Como** desenvolvedor que embute uma fonte para ter a tipografia da marca,
**quero** que só os glifos usados entrem no PDF,
**para** que o arquivo não fique 27 vezes maior por causa de uma fonte da qual
uso 106 caracteres.

### A medida

`fontTools`, sobre os 106 caracteres distintos que os exemplos desta base de
fato usam:

| Fonte | Inteira | Subset | Redução | Dentro do PDF (deflate) |
|-------|--------:|-------:|--------:|------------------------:|
| DejaVuSans     | 759.720 B | 20.700 B | **97,3%** | 381.835 -> **14.343 B** |
| LiberationSans | 410.820 B | 24.312 B | **94,1%** | 210.802 -> **15.421 B** |

Um boleto desta base tem 14 KB; um ingresso, 22 KB. Embutir DejaVuSans hoje
soma **382 KB** — a fonte vira 95% do arquivo. Com subset, 14 KB.

A redução de cerca de 27 vezes é a do **componente da fonte** dentro do PDF
(381.835 -> 14.343 bytes), não a do arquivo inteiro. Ela só se aproxima da do
arquivo quando a fonte é quase tudo nele, como no boleto acima.

### Casos de uso

1. **Boleto com a fonte da instituição.** Emissão em lote de milhares por dia:
   382 KB por boleto são centenas de MB de rede e de armazenamento que não
   precisavam existir.
2. **Anexo de e-mail.** Muito servidor corporativo corta anexo em 10 MB. Com a
   fonte inteira, vinte e seis documentos estouram; com subset, mais de
   setecentos.
3. **Documento com tipografia própria e pouco texto.** Um certificado de uma
   página, com trinta caracteres distintos, carregando 380 KB de fonte.

### Definição da lógica

**Passo 1 — não escrever leitor novo.** O parse das tabelas TrueType já existe
nesta base. O subset acrescenta a **poda**; não comece do zero.

**Passo 2 — referência em Python.** Montar o subset com `fontTools`, gravar
num PDF, e confirmar com **MuPDF** que os mesmos glifos saem do arquivo
podado. E o mesmo procedimento do QR Code e do AES: validar contra
decodificador independente antes da porta.

**Passo 3 — o subset mínimo útil**, na ordem em que as tabelas dependem umas
das outras. Uma decisão antes de tudo: **manter os identificadores de glifo
(GID)** e esvaziar os glifos não usados, em vez de renumerá-los. O arquivo
encolhe quase o mesmo, e `cmap`, `hmtx` e as referências dos glifos compostos
continuam válidos sem remapeamento — que é onde um subset costuma quebrar.

1. `glyf` e `loca`: manter os glifos usados, mais o `.notdef` (GID 0), que não
   pode faltar; os outros viram entrada vazia (duas posições iguais na
   `loca`). Glifo composto referencia outros por GID — **inclua os
   componentes, recursivamente**, ou o caractere sai vazio.
2. `head.indexToLocFormat`: diz se a `loca` é curta (offset/2 em 16 bits) ou
   longa (32 bits). A curta só serve se todo offset couber; ao encolher,
   reescreva no formato que o resultado pedir e acerte o campo.
3. `maxp.numGlyphs`: com GID mantido, não muda. Se um dia houver
   renumeração, tem de mudar junto com `loca`, `hmtx` e `hhea`.
4. `cmap`, `hmtx` e `hhea.numberOfHMetrics`: com GID mantido, ficam como
   estão.
5. Tabelas que não servem ao PDF (`kern`, `GPOS`, `GSUB`, `name` além do
   necessário…) podem sair; `head`, `hhea`, `hmtx`, `loca`, `glyf`, `maxp`,
   `cmap`, `post`, `OS/2` e, se houver, `cvt `, `fpgm` e `prep` ficam.
6. Somas de verificação: a de **cada tabela**, no diretório da fonte, e a
   `head.checkSumAdjustment` do arquivo inteiro, calculada com o campo zerado.
   Leitor rigoroso recusa a fonte com soma errada, e o sintoma é "a fonte não
   carrega", que não aponta para aqui.
7. **Identificação no PDF:** fonte subset leva um prefixo de seis letras
   maiúsculas e um `+` no `/BaseFont` e no `/FontName` do descritor —
   `ABCDEF+DejaVuSans` (ISO 32000-1, 9.6.4). O prefixo muda quando o conjunto
   de glifos muda, para dois subsets da mesma fonte não se confundirem num
   `MergePDFs`.

**Passo 4 — duas armadilhas que esta base já pagou noutro contexto.**

- `checkSumAdjustment` e conta de **32 bits sem sinal** e estoura
  `PLS_INTEGER` (`ORA-01426`, erro de execução, sem nome de variável). Faça em
  `NUMBER`. Foi exatamente assim com o Adler-32 do deflate.
- Corte de tabela e binário: trabalhe em **RAW**, nunca VARCHAR2.

**Passo 5 — saber quais glifos entram.** Exige conhecer o texto **antes** de
fechar o documento. Como o `Output` desta base já monta no fim, da para
acumular um conjunto de caracteres por fonte durante a escrita e podar só na
hora de emitir o `/FontFile2`. Não exija que o chamador declare os glifos —
isso e o tipo de API que ninguém usa certo.

**Passo 6 — poder desligar.** Um `SetFontSubset(FALSE)` para o caso raro de
alguém precisar da fonte inteira (formulário preenchivel por outro programa,
por exemplo). Padrão ligado.

**Passo 7 — o que a poda não pode quebrar.** Revisão de dezembro/2026:

- **Extração de texto.** Hoje a biblioteca não emite `/ToUnicode`: a fonte
  sai com `/Encoding /WinAnsiEncoding`, e é a codificação que diz ao leitor
  qual caractere cada código é. O subset tem de **manter os códigos** do texto
  e remapear só os glifos; se precisar renumerar códigos, passa a dever um
  `/ToUnicode`.
- **Direito de incorporação.** O campo `fsType` da tabela `OS/2` (OpenType,
  tabela OS/2, `fsType`) diz o que a licença da fonte permite. A biblioteca
  hoje **não o lê** — nem para embutir a fonte inteira, que já faz. Os bits:

  | Valor | Nome na especificação | O que a biblioteca deve fazer |
  |---|---|---|
  | 0x0000 | Installable Embedding | Embutir, com ou sem subset |
  | 0x0002 | Restricted License Embedding | **Recusar** a incorporação, com erro claro |
  | 0x0004 | Preview & Print Embedding | Embutir; o documento é para leitura e impressão |
  | 0x0008 | Editable Embedding | Embutir |
  | 0x0100 | **No Subsetting** | Embutir a fonte **inteira**; não fazer subset |
  | 0x0200 | Bitmap Embedding Only | Não embutir os contornos; sem bitmaps na fonte, recusar |

  O 0x0100 **proíbe** o subset — não o exige. Os bits 0x0002, 0x0004 e 0x0008
  são mutuamente exclusivos nas versões atuais da tabela; fonte antiga com
  mais de um ligado vale pelo menos restritivo, como a especificação manda.
  A leitura do `fsType` vale também para a incorporação **inteira** de hoje:
  é uma correção que pode sair antes do subset.
- **Fallback explícito.** O que o subset não suportar — tabela que a poda não
  sabe tratar, fonte com `CFF` em vez de `glyf` — sai **inteiro e avisado**,
  ou é recusado. Nunca podado errado em silêncio.

### Escopo e regras da primeira entrega

Fechado na revisão de dezembro/2026, antes de qualquer código:

- **HU02-A — a redução precisa ser medida de novo.** A tabela de "A medida" é
  do `fontTools`, que **renumera** os glifos. Manter os GID deixa a `loca` e a
  `hmtx` do tamanho da fonte inteira (4 bytes por glifo cada, numa DejaVuSans
  de quase 6 mil glifos), só que comprimíveis. A referência do passo 2 mede a
  redução **da estratégia escolhida**; se ela ficar longe da medida, a
  renumeração volta à mesa.
- **HU02-B — fontes suportadas.** Só **TrueType estática com `glyf` e
  `loca`** é podada. O resto não é podado, e o que acontece com ele hoje,
  conferido no código em dezembro/2026:
  - **coleção (`.ttc`)**: recusada com `-20202` já na carga — continua assim;
  - **fonte variável** (`fvar`): o parser não a distingue, e ela sai inteira,
    com a instância padrão — continua inteira, sem subset;
  - **OpenType com contornos `CFF`** (assinatura `OTTO`): o parser **aceita**,
    e o emissor a grava como `/FontFile2`, que é o fluxo de TrueType. O certo
    para CFF é `/FontFile3` com `/Subtype /OpenType`. **Suspeita de defeito,
    não testada:** a referência do passo 2 confere com uma fonte CFF real; se
    confirmar, a correção é recusar CFF até haver `/FontFile3`, e ela pode
    sair antes do subset.
- **HU02-C — subsets distintos após merge.** O prefixo de seis letras sai de
  um hash do nome da fonte **e** do conjunto de glifos. Dois documentos com
  a mesma fonte e conjuntos diferentes, juntados pelo `MergePDFs`, ficam com
  prefixos diferentes; com o mesmo conjunto, com o mesmo prefixo — e a mesma
  fonte, então não há conflito.
- **HU02-D — `SetFontSubset`.** Vale para o documento inteiro, padrão ligado,
  e é lido **na emissão** (`OutputBlob` e afins): o valor que conta é o do
  momento em que o PDF é fechado. O `Reset` volta ao padrão.
- **HU02-E — como o fallback é comunicado.** Fonte que sai inteira em vez de
  podada (bit 0x0100, formato fora do escopo) é registrada no log da
  biblioteca (`SetLogLevel`). Se isso basta, ou se quem chama precisa de uma
  consulta por fonte depois da emissão, é decisão pendente.
- **HU02-F — todo caminho de escrita.** O conjunto de glifos tem de juntar o
  texto de **toda** forma de escrever com a fonte: `Cell`, `MultiCell`,
  `Write`, `Text`, `CellRotated`, `WriteRotated`, o que os procedimentos de
  cabeçalho e rodapé escrevem, e os dígitos que substituem o `{nb}` do
  `SetAliasNbPages` — que só são conhecidos no fim, e por isso os dez dígitos
  entram sempre que o alias estiver ligado.

### Decisões pendentes

- O canal do fallback (HU02-E).
- Se a suspeita do CFF (HU02-B) se confirmar: recusar CFF, ou emitir
  `/FontFile3`.
- Manter GID ou renumerar, depois da medida da HU02-A.

### Critério de aceite

- [ ] Referência Python validada contra MuPDF
- [ ] Glifo composto traz os componentes (teste com caractere acentuado de
      fonte que use composição)
- [ ] `checkSumAdjustment` recalculado, em `NUMBER`
- [ ] Texto extraído do PDF com subset **idêntico** ao sem subset
- [ ] Redução na ordem medida acima, verificada no teste
- [ ] `SetFontSubset` documentado
- [ ] Códigos do texto preservados, ou `/ToUnicode` emitido; extração igual
      à da fonte inteira em pelo menos dois leitores
- [ ] `fsType` lido: 0x0002 recusa a incorporação; 0x0100 embute inteira e
      não faz subset; 0x0200 não embute contornos
- [ ] GID mantido: glifos compostos com os componentes, `loca` no formato
      que o resultado pede, `indexToLocFormat` coerente
- [ ] Soma de cada tabela e `checkSumAdjustment` recalculados; a fonte
      abre no MuPDF e no `fontTools` sem aviso
- [ ] Prefixo de subset no `/BaseFont` e no `/FontName`, distinto por
      conjunto de glifos, conferido num `MergePDFs` de dois documentos
- [ ] Redução medida com a estratégia definitiva e registrada aqui
- [ ] Texto de `Write`, `Text`, `CellRotated`, `WriteRotated`, cabeçalho,
      rodapé e `{nb}` sai inteiro com a fonte podada
- [ ] Fonte variável, `CFF` e `.ttc` não são podadas
- [ ] `SetFontSubset` lido na emissão e devolvido ao padrão pelo `Reset`
- [ ] Fonte que a poda não suporta sai inteira com aviso, ou é recusada

### Como testar

- Mesmo documento com e sem subset: texto extraído idêntico, arquivo
  encolhido na ordem esperada
- Um caractere acentuado de fonte com glifo composto, conferido visualmente e
  por extração
- Abrir em mais de um leitor: o `checkSumAdjustment` errado só aparece nos
  rigorosos

**Estimativa:** 5 a 8 dias. E a mais técnica da fila.

---

## HU-03 — Sumario e marcadores de navegação

**Estado:** proposta, em três entregas — HU-03A pronta para detalhar, 03B
depois dela, 03C com decisão pendente · **Iniciativas:** R-03, R-04, R-05 ·
**Prioridade:** P1 para 03A e 03B, P2 para 03C (proposta).

**Peso: médio-alto.** 9 casos na fonte A, e a única estrutura da fila que o
PDF resolve com dicionário simples — sem binário, sem codificação.

**Como** leitor de um relatório de oitenta páginas,
**quero** o painel de marcadores do leitor de PDF preenchido,
**para** ir direto ao capítulo em vez de rolar procurando.

### Três entregas, não uma

Revisão de dezembro/2026: esta história junta três coisas relacionadas que
saem em ordem, cada uma com o seu critério:

| Entrega | Iniciativa no ROADMAP | O que resolve |
|---|---|---|
| HU-03A — Link interno | R-03 | Navegar de um ponto do documento para uma página — o que `AddLink`/`SetLink` prometem e hoje recusam com `ORA-20601` |
| HU-03B — Marcadores | R-04 | O painel lateral do leitor |
| HU-03C — Sumário automático | R-05 | A página de índice, com número e link |

O link interno vem primeiro porque escreve o mesmo `/Dest` (página e posição)
de que o marcador precisa; feito antes, o marcador só o reaproveita. O
sumário visível vem por último e não equivale a ter `/Outlines`: exige saber
o número da página de cada capítulo, que só existe depois de paginar tudo —
ver o Passo 5.

### Casos de uso

1. **Relatório gerencial longo.** Capítulos e seções no painel lateral.
2. **Manual ou contrato.** Cláusulas como marcadores de segundo nível.
3. **Lote consolidado.** Vários documentos mesclados num PDF só, com um
   marcador por documento — encaixa no `MergePDFs` que já existe.

### Definição da lógica

**Passo 1 — a estrutura.** `/Outlines` do ISO 32000 e uma **lista duplamente
encadeada** de dicionários. Cada item tem `/Title`, `/Parent`, `/Prev`,
`/Next`, `/First`, `/Last`, `/Count` e um `/Dest` apontando para a página. O
catálogo ganha `/Outlines` e, se quiser que o leitor abra com o painel
visível, `/PageMode /UseOutlines`.

**Passo 2 — a API**, no estilo que a base já usa:

```
AddBookmark(p_titulo  in varchar2,
            p_nivel   in pls_integer default 1,
            p_pagina  in pls_integer default null)   -- null = pagina corrente
```

**Passo 3 — encadear só na emissão.** Guarde os itens numa tabela indexada
durante a escrita e monte `/Prev`, `/Next`, `/First`, `/Last` e `/Count` **no
fim**, quando todos os destinos já são conhecidos. Tentar encadear na hora da
chamada obriga a reescrever objeto já emitido.

**Passo 4 — o acento do título.** **Corrigido na revisão de dezembro/2026**:
este passo dizia que o `/Title` do marcador podia passar pelo `p_texto_pdf`,
a conversão WinAnsi da HU-01. Não pode. O WinAnsi é a codificação de uma
**fonte**, e vale para o texto desenhado na página. O `/Title` é uma *text
string* da estrutura do PDF (ISO 32000-1, 7.9.2.2), e o leitor a interpreta
como **PDFDocEncoding** ou, se começar com o BOM `FE FF`, como **UTF-16BE**.

As duas codificações coincidem de 0xA0 a 0xFF — onde estão os acentos do
português, e por isso o erro não aparece num teste com "Relatório" — e
divergem de 0x80 a 0x9F: o travessão, as aspas curvas e o "€" do WinAnsi
viram outros caracteres em PDFDocEncoding.

A regra: o `/Title` do marcador sai em **UTF-16BE com BOM** sempre que tiver
caractere fora do ASCII, e em ASCII puro quando não tiver. Isso cobre também
o que o WinAnsi não tem — grego, cirílico, símbolos —, que num marcador não
precisa de fonte.

**Defeito latente achado ao revisar este passo:** o `/Info` do documento
passa hoje pelo `UTF8ToPDFString`, que converte para WinAnsi. Registrado como
correção separada, na **HU-09**, para não bloquear esta história.

**Passo 5 — o sumario visível e outro problema, e o mais chato.** A página com
os títulos e os números exige saber o número da página de cada capítulo, que
só se sabe depois de paginar tudo. O caminho conhecido e o que o `{nb}` desta
base já usa: escrever um marcador no lugar e substituir na emissão. **Sugestão
de escopo:** entregar os marcadores primeiro (que são baratos e já resolvem
navegação) e tratar o sumario visível como história separada.

*Revisão de dezembro/2026:* o marcador no lugar, como o `{nb}`, **não basta**
para o sumário. O `{nb}` troca um texto por outro de tamanho parecido; o
sumário **ocupa páginas**, e incluí-lo muda o número de página de tudo o que
vem depois — inclusive os que ele mesmo lista. Ver as regras da HU-03C.

### Regras fechadas em dezembro/2026

**HU-03A — link interno.**

- *Destino futuro:* `SetLink` para uma página que ainda não existe é aceito;
  o destino só é resolvido no fechamento do documento.
- *Link sem destino:* `AddLink` sem `SetLink` correspondente, ou `SetLink`
  para página que não chegou a existir, faz o fechamento **recusar** com erro
  claro, citando o identificador. Não sai link quebrado em silêncio.
- *Identificador inválido* — que não veio de `AddLink` — continua recusado
  com `-20601` na própria chamada.

**Páginas e documentos manipulados** (vale para 03A e 03B). Esta entrega
cobre o documento **gerado**. Nas operações sobre PDF carregado —
`MergePDFs`, `RemovePage`, `SplitPDF`, `ExtractPages` —, a regra é **nenhum
destino pendurado**: link ou marcador que aponta para página removida ou
ausente do resultado é **descartado**, não deixado apontando para o nada. O
que o copiador faz hoje com `/Annots`, `/Dest` e `/Outlines` de um PDF
carregado é medido na referência antes de a regra virar código; levar os
marcadores de um PDF carregado adiante é o item "ler os marcadores" do
backlog.

**HU-03C — paginação do sumário.** Três caminhos, e a escolha é decisão
pendente:

| Caminho | Como | Custo |
|---|---|---|
| Reservar | Quem chama diz quantas páginas o sumário ocupa; a biblioteca recusa se não couber | Simples; exige uma estimativa de quem chama |
| Sumário no fim | Gera o sumário depois de tudo e o move para o começo | Depende de reordenar páginas (R-10) |
| Duas passadas | O documento é gerado duas vezes: a primeira só mede | Correto em qualquer caso; dobra o custo e exige que a geração seja repetível |

Para a primeira entrega, o caminho de menor risco é **reservar**.

### Decisões pendentes

- O caminho de paginação do sumário (HU-03C).
- O código de erro do link sem destino, na faixa do assunto.



### Critério de aceite

Separado pelas três entregas, que saem em momentos diferentes.

**HU-03A — Link interno (R-03)**

- [ ] `AddLink` devolve um identificador e `SetLink` define página e posição;
      um `Link`, `Cell` ou `Write` com esse identificador navega até lá
- [ ] O `/Dest` aponta para a página e a posição certas, conferido reabrindo o
      arquivo no MuPDF
- [ ] Link para página que ainda não existe na hora da chamada funciona,
      porque o destino só é resolvido na emissão
- [ ] `AddLink` sem `SetLink`, ou destino para página inexistente: o
      fechamento recusa, citando o identificador
- [ ] Identificador que não veio do `AddLink` continua recusado com `-20601`
- [ ] O `MIGRATION.md` diz que `AddLink` e `SetLink` passaram a funcionar

**HU-03B — Marcadores (R-04)**

- [ ] Três níveis de hierarquia, encadeamento correto nos dois sentidos
- [ ] `/Dest` de cada marcador aponta para a página certa, reaproveitando o
      do R-03
- [ ] `/Count` com o sinal certo (negativo = nó fechado)
- [ ] Título em UTF-16BE com BOM quando tiver caractere fora do ASCII:
      acentos, "—", "€" e um caractere fora do WinAnsi, conferidos em dois
      leitores
- [ ] Documento sem nenhum marcador continua sem `/Outlines` no catálogo
- [ ] Marcador sobrevive ao `MergePDFs`, ou a limitação está documentada
- [ ] Nenhum link nem marcador aponta para página que não está no resultado
      de `MergePDFs`, `RemovePage`, `SplitPDF` ou `ExtractPages`

**HU-03C — Sumário automático (R-05)**

- [ ] A página de sumário traz o título e o número de página de cada
      capítulo, e cada linha é um link interno
- [ ] O número de página está certo mesmo quando o próprio sumário ocupa
      mais de uma página, pelo caminho de paginação escolhido
- [ ] Funciona com cabeçalho e rodapé automáticos (`SetHeaderProc`,
      `SetFooterProc`)

Fora destas três, e no backlog do roadmap: destinos nomeados e a leitura dos
marcadores de um PDF carregado.

### Como testar

Gerar com três níveis, reabrir, conferir a árvore e o destino de cada item.
Um caso com zero marcadores confirmando que nada é emitido à toa.

**Estimativa:** 3 a 4 dias para os marcadores. O sumario visível e outra
história, de tamanho parecido.

---

## HU-04 — PDF marcado (tagged / PDF-UA) — fora da fila

**Estado:** backlog · **Iniciativa:** R-14 · **Prioridade:** P3, reavaliar
com norma citável.

**Não está priorizada.** Registrada para não se perder, e para que a próxima
pessoa a levantar o assunto encontre a análise em vez de refazê-la.

**Duas coisas diferentes, que o título junta:** *PDF marcado* (tagged PDF) é
a estrutura semântica do documento — a árvore `/StructTreeRoot`, a ordem de
leitura, o texto alternativo. *PDF/UA* (ISO 14289) é a **conformidade** com
requisitos de acessibilidade, verificada por validador. Ter a árvore não
torna o documento conforme; é pré-requisito.

**Por que saiu:** era o terceiro item por argumento de licitação pública. A
medição o põe em **1 caso de 174** na fonte A — penúltimo, empatado com o
ultimo. E a norma não sustentou o argumento: a Lei Brasileira de Inclusão
(art. 63), o eMAG e o Decreto 5.296 obrigam acessibilidade de **sítio web**;
não se localizou exigência de PDF/UA em documento de licitação.

**O que seria preciso**, para quando houver demanda: árvore de estrutura
(`/StructTreeRoot`), marcação do conteúdo com `BDC`/`EMC` por bloco, `/Lang`,
`/MarkInfo`, ordem de leitura explicita e texto alternativo de imagem. E
trabalho grande e **espalhado por todo o gerador de conteúdo** — não e um
módulo que se acrescenta ao lado, e essa e a diferença entre ele e os outros
três.

**Gatilho para reavaliar:** exigência contratual concreta, ou norma que se
possa citar. Nesse caso ele sobe direto: nas bibliotecas PL/SQL livres
consultadas em setembro/2026, nenhuma gerava PDF marcado — seria
diferencial, não paridade. O levantamento não foi exaustivo, e a afirmação
vale só para o que se consultou.

---

## HU-05 — Metade da API pública não tem chamador

**Estado:** CONCLUÍDA em setembro/2026 · **Iniciativa:** — (achado da
própria medição).

**Os números abaixo são o retrato de setembro/2026, e estão aqui como
histórico.** A situação atual, API por API, é a do `docs/TRACEABILITY.md`,
gerado e conferido no CI: das 119 APIs do `PL_FPDF`, 118 têm teste ou
amostra. O `PL_FPDF_UTIL` é auxiliar e é validado pelas funcionalidades do
`PL_FPDF`, sem suíte própria — decisão do mantenedor.

**Achado da própria medição, não veio de fora.**

69 das 138 APIs públicas (as do `PL_FPDF` e as do `PL_FPDF_UTIL`, contadas
juntas) eram exercitadas por `examples/` e `dev/tests/`. As outras 69
compilavam, e ninguém as chamava neste repositório.

Não e o mesmo que estarem quebradas. Mas e **exatamente a situação** em que
`AddWatermark` passou meses marcado como pronto sem desenhar nada: sem
chamador, não há como saber.

**Como** mantenedor,
**quero** saber quais APIs públicas não tem nenhum chamador,
**para** decidir entre testar, documentar como experimental, ou remover.

**Lógica:** um lint que cruze os identificadores das specs com as chamadas em
`examples/` e `dev/tests/`, e liste o que sobrar. A base já tem
`check_dead_code.py`, que resolve o problema vizinho — provavelmente e
extensão dele, não script novo.

**Critério de aceite:** a lista existe, e cada item nela foi classificado em
testar / experimental / remover. Não é preciso testar todos de uma vez; e
preciso **saber quais são**.

### O que a lista produziu, em setembro/2026

A lista saiu, e a primeira API dela que ganhou teste devolveu **quatro
defeitos** no mesmo subprograma -- o `Link`, um por rodada:

1. o `/Dest` do link interno nunca foi escrito, e o `/Annot` saia com o
   dicionário ABERTO: arquivo malformado, não apenas link que não navega;
2. o `Link` estendia a coleção até a página corrente e deixava entrada vazia
   nas anteriores, que ganhavam `/Annots` quebrado sem terem pedido link;
3. o `AddLink` levantava `ORA-06531` na linha da própria declaração -- a
   coleção `links` e nested table e ninguém a inicializa. **Nunca funcionou**;
4. o `Link` media o quanto estender pelo `.last`, que é NULL em coleção vazia,
   então o primeiro `Link` do SEGUNDO documento da sessão estourava com
   `ORA-06533`.

Nenhum deles aparecia em revisão de código: os quatro foram achados
**escrevendo a chamada**. Vale como medida do que "compila e ninguém chama"
esconde.

Depois disso, `dev/tests/test_fontes_truetype.sql` escreveu a primeira chamada
de tudo o que não depende de recurso externo. **De 48 sem chamador para 6**, e
os 6 que sobram precisam de DIRECTORY (`LoadTTFFromFile`, `OutputFile`,
`Output`) ou de ACL de rede (`Image` por URL, `getImageFromUrl`), fora o
`AddFont`, que espera arquivo de métricas.

**Estimativa:** 2 dias para o levantamento. O que fazer com o resultado e
decisão, não implementação.

---

## HU-06 — Carimbo de integridade: hash do arquivo na última página

**Estado:** **implementada e homologada funcionalmente no Oracle 26ai**
(formatos 1 e 2), na branch de desenvolvimento, sem release; **aguardando a
homologação no Oracle 19c**, o limite definitivo e a aprovação da versão
(proposta: 3.5.0) · **Iniciativa:**
R-07 · **Prioridade:** P1 (proposta) · **Origem:** pedido do mantenedor, não
a medição de demanda de setembro.

**Como** quem emite documento pelo banco (boleto, contrato, laudo, certidão),
**quero** que o PDF saia com um carimbo que permita conferir se o arquivo é o
mesmo que foi emitido,
**para** que quem recebe o documento, ou o meu próprio sistema, detecte
qualquer alteração depois da emissão.

### Objetivo e casos de uso

Emitir PDF com um carimbo visual e com dados estruturados de integridade, que
permitam conferir o documento depois, sem dependência externa obrigatória.

1. **Documento que circula por e-mail.** Quem recebe confere o carimbo e sabe
   se o arquivo chegou como saiu.
2. **Documento com validação no emissor.** O sistema de quem usa a
   biblioteca guarda os dados que o carimbo devolve e, quando alguém
   apresenta o PDF, confere contra o que guardou — o modelo "valide em …" de
   órgão público, com a parte de guardar e de responder **fora** da
   biblioteca.
3. **Lote arquivado.** Conferir, anos depois e com outra versão da
   biblioteca, que o arquivo em disco é o que foi gerado.

### Escopo

A biblioteca **não grava nada**: recebe o PDF e devolve o PDF. Os níveis A e
B são da biblioteca; o C é uma forma de integrar, que usa documentos de nível
A ou B:

| | Nível A | Nível B | Nível C |
|---|---|---|---|
| SHA-256 do original | Sim | Sim | Sim |
| HMAC-SHA256 | Não | Sim | Conforme a aplicação |
| Chave secreta | Não | Sim, de quem chama | Conforme a aplicação |
| Detecta corrupção acidental | Sim | Sim | Sim |
| Detecta adulteração intencional | **Não**: qualquer um recalcula | Sim, se a chave estiver protegida | Sim, com registro confiável |
| Confere sem consultar o emissor | Sim | Sim, com a chave | Não |
| Na biblioteca | Inteiro | Inteiro | Só a integração: devolve os dados e imprime a URL recebida |

**Não é assinatura digital**, que continua fora de escopo no ROADMAP: não há
certificado, cadeia, carimbo do tempo nem PKCS#7. O carimbo é uma revisão do
próprio arquivo, com texto desenhado na página e um hash de bytes que a
biblioteca já tem nas mãos — é desenhar um PDF. Gestão de chave e registro
de emissão ficam com quem chama.

### Termos

| Termo | O que é |
|---|---|
| **Original** | Os bytes de entrada do `StampPDF`, exatamente como chegaram — inclusive revisões incrementais anteriores, se houver |
| **Revisão do carimbo** | O que o `StampPDF` acrescenta depois do original |
| **Hash do original** | SHA-256 do original. Vai no carimbo nos dois níveis, e é o `{hash}` da URL |
| **MAC** | HMAC-SHA256 do nível B, sobre a representação canônica e o original |
| **Hash do arquivo final** | SHA-256 do arquivo carimbado. Não cabe dentro dele mesmo; sai só pelo `GetStampInfo` e pelo `VerifyStamp`, para o sistema do nível C registrar o arquivo que entregou |
| **Formato** | A versão do desenho do carimbo (`/V` no dicionário), independente da versão da biblioteca |

### Definição técnica

**1. Por que uma atualização incremental.** O hash não pode estar dentro do
que ele mede, e "tirar o carimbo" de dentro da página não devolve os bytes
de antes: a página é reescrita e a xref muda. A **atualização incremental**
(ISO 32000-1, 7.5.6) resolve: o original fica intacto e a revisão do carimbo
é **acrescentada ao fim**. Tirar o carimbo é cortar o arquivo no tamanho do
original, que o carimbo declara.

**2. A revisão do carimbo.** Acrescentada ao fim do original sem alterar
nenhum byte dele — se o original não termina em quebra de linha, a revisão
começa por uma. Ela contém:

- um fluxo de conteúdo com o carimbo;
- dois fluxos mínimos, um só com `q` e outro só com `Q`, e uma nova versão da
  página do carimbo com `/Contents [q, conteúdo original…, Q, carimbo]` e o
  recurso de fonte do carimbo no `/Resources`. O `q` guarda o estado gráfico,
  não o zera: embrulhando o **original**, o `Q` devolve o estado inicial da
  página, e o carimbo começa dele, sem herdar transformação (`cm`), recorte
  ou cor que o conteúdo original tenha deixado em vigor;
- o dicionário do carimbo e uma nova versão do catálogo que o aponta;
- uma seção xref só com esses objetos, e o trailer com `/Prev` para a xref do
  original, o mesmo `/Info` e o mesmo `/ID`.

O que a primeira entrega faz com cada tipo de arquivo de entrada:

| Entrada | Comportamento |
|---|---|
| xref clássica | Revisão com xref clássica |
| xref em stream | Revisão com xref em stream (`/Type /XRef`, sem object stream), porque a ISO 32000 não garante que um leitor siga uma xref clássica apontando para uma em stream |
| Revisões incrementais anteriores | Aceito: o original é o arquivo inteiro de entrada |
| Página com valores herdados (`/Resources`, `/MediaBox`, `/CropBox`, `/Rotate` só no nó pai) | A nova versão da página os leva **explícitos**, resolvidos pela herança |
| Página girada | Aceito; o carimbo sai na posição como o leitor vê a página |
| Linearizado | Aceito se estruturalmente válido; a linearização não é mantida depois do carimbo |
| PDF/A ou PDF/UA | Aceito; a preservação da conformidade **não** é garantida |
| xref híbrida (`/XRefStm`) | **Recusado** |
| Cifrado | **Recusado** |
| Assinado digitalmente (`/ByteRange` de assinatura) | **Recusado**: o leitor mostraria a assinatura como "alterado depois de assinado" |
| Já carimbado (`/PLFPDF_Carimbo`) | **Recusado**: um carimbo por arquivo na primeira entrega |
| Sem páginas | **Recusado** |
| Conteúdo da página com `Q` sem `q` correspondente | **Recusado**: o embrulho `q`…`Q` não restauraria o estado |
| Malformado (sem `%%EOF`, xref que não aponta para objeto, truncado) | **Recusado** |

Com a opção de página adicional, a revisão leva também a página nova e novas
versões do nó `/Pages` pai e de cada ancestral, porque o `/Count` sobe a
árvore.

Esta escrita é só a **seção de atualização** do carimbo. Não é a escrita
geral com xref em stream e object streams, que é a iniciativa R-13.

**3. O dicionário `/PLFPDF_Carimbo`**, no catálogo. O nome segue a
recomendação da ISO 32000 (Anexo E) para chave privada: identifica quem a
criou e não colide com outra ferramenta.

| Chave | Conteúdo | Nível |
|---|---|---|
| `/V` | Versão do formato: `1` | A e B |
| `/Alg` | `/SHA256` ou `/HMAC-SHA256` | A e B |
| `/Len` | Tamanho do original, em bytes | A e B |
| `/Hash` | SHA-256 do original, em hexadecimal — **sempre**, nos dois níveis | A e B |
| `/MAC` | HMAC-SHA256, em hexadecimal | Só B |
| `/Date` | Data e hora da emissão, `AAAA-MM-DDTHH:MI:SSZ`, em UTC | A e B |
| `/Params` | A configuração do carimbo, na forma canônica | A e B |

Separar `/Hash` de `/MAC` deixa o identificador do original o mesmo nos dois
níveis — é o que o QR e a URL carregam. A chave **nunca** vai para o
dicionário.

**4. O carimbo na página.** O padrão é neutro, sem identidade visual da
biblioteca, e tudo é configurável por `p_options`:

```
{
  "placement": "last_page",                 -- ou "new_page"
  "position":  { "x": 10, "y": 260, "unit": "mm" },
  "appearance": {
    "title": "Carimbo de integridade",
    "font": "Helvetica",
    "font_size": 8,
    "show_date": true,
    "show_size": true,
    "show_full_hash": false,
    "border": true
  },
  "qr": { "enabled": true, "size": 20,
          "url": "https://emissor.exemplo/valida?h={hash}" },
  "date": "2026-12-01T13:08:00Z"            -- fixa a data; padrão: agora, UTC
}
```

| Opção | Padrão |
|---|---|
| `placement` | `last_page` — o rodapé da última página |
| `position` | Automática, no rodapé, com margem de 10 mm; a unidade é mm |
| `appearance.title` | "Carimbo de integridade" |
| `appearance.font` e `font_size` | Helvetica, 8 pt |
| `show_date`, `show_size` | Sim |
| `show_full_hash` | Não: o hash sai resumido, como `3f2a…9c1d` |
| `border` | Sim |
| `qr.enabled` | **Não**; ligado, leva a `url` ou, sem ela, o hash do original |
| `date` | O instante da chamada, em UTC. Fixar a data é o que permite reproduzir o mesmo arquivo |

- **O espaço do carimbo é de quem gera o documento.** A biblioteca não
  procura área livre na página: carimba na posição padrão, na posição
  informada, ou numa página adicional (`new_page`) quando a aplicação não
  reservou espaço.
- **A posição é a de como o leitor vê a página:** respeita o `/Rotate` e a
  caixa visível (`/CropBox`, ou `/MediaBox` na falta dela).
- **Data em UTC no texto**, como no dicionário, para não depender do fuso da
  sessão. O nível A diz "hash de integridade", nunca "documento autenticado".
- **A URL tem um marcador só, `{hash}`**, trocado pelo SHA-256 completo do
  original. O hash do arquivo final não pode ir para dentro do arquivo; quem
  quiser um código de emissão próprio o põe na URL antes de chamar o
  `StampPDF`.
- **`p_options` é validado explicitamente:** propriedade desconhecida, tipo
  errado ou valor fora do domínio é recusado com erro claro. A validação não
  depende das conversões do `JSON_OBJECT_T`, que, conforme o tratamento de
  erro configurado, podem converter o valor ou devolver nulo em silêncio.

**5. Representação canônica e MAC.** No nível B, o MAC cobre o original
**e** tudo o que muda o carimbo, para nenhum dado poder ser trocado sem a
chave. A mensagem autenticada é: cada campo como `nome:tamanho:valor` — o
tamanho em bytes, em decimal —, em UTF-8 e na ordem fixa `V`, `Alg`, `Len`,
`Hash`, `Date` e cada parâmetro de `/Params` em ordem alfabética, seguidos
dos bytes do original. Com o tamanho explícito, nenhum valor pode conter um
separador que mude a leitura dos outros. Nenhum número ou data depende de
NLS: ponto decimal e formato fixo, e data em UTC.

**6. A API e o contrato — aprovados.** Três funções, todas no `PL_FPDF`;
nenhuma outra é pública. Chaves do JSON e códigos de motivo em **inglês**,
como os JSON que a biblioteca já devolve (`GetPDFInfo`, `GetOverlays`); a
documentação continua em português e inglês.

```
FUNCTION StampPDF(p_pdf     IN BLOB,
                  p_options IN JSON_OBJECT_T DEFAULT NULL,
                  p_key     IN RAW DEFAULT NULL)            -- com chave, nível B
                  RETURN BLOB;
FUNCTION GetStampInfo RETURN JSON_OBJECT_T;
FUNCTION VerifyStamp(p_pdf     IN BLOB,
                     p_key     IN RAW DEFAULT NULL,
                     p_require IN VARCHAR2 DEFAULT NULL)    -- 'A' ou 'B'
                     RETURN JSON_OBJECT_T;
```

O `GetStampInfo` descreve o último `StampPDF` bem-sucedido da sessão:

```
{ "format_version": 1, "level": "B", "algorithm": "HMAC-SHA256",
  "original_sha256": "…", "original_size": 18432,
  "final_sha256": "…",    "final_size": 20984,
  "authentication_tag": "…", "issued_at": "2026-12-01T13:08:00Z" }
```

O `VerifyStamp` devolve:

```
{ "valid": true, "reason": "OK", "format_version": 1, "level": "B",
  "algorithm": "HMAC-SHA256", "original_sha256": "…", "original_size": 18432,
  "final_sha256": "…", "final_size": 20984, "issued_at": "2026-12-01T13:08:00Z" }
```

| Tema | Regra |
|---|---|
| Nível | Sem chave, nível A; com chave válida, nível B |
| A chave | Só por parâmetro, em RAW, com **no mínimo 32 bytes** (o tamanho do SHA-256, como a RFC 2104 recomenda); menor é erro explícito. O mínimo não substitui uma chave gerada com entropia adequada, que é responsabilidade de quem chama. Nunca guardada no estado do package, escrita no PDF, em mensagem de erro ou em log |
| `GetStampInfo` | Limpo pelo `Reset`, substituído pelo próximo `StampPDF`, vazio depois de um que falhou. `authentication_tag` só existe no nível B. Nunca contém a chave |
| `VerifyStamp` e erros | Documento inválido **não** levanta erro: devolve `valid: false` e o `reason`. Levanta erro só por chamada inválida — PDF nulo, `p_require` fora de `'A'`/`'B'`, chave com menos de 32 bytes |
| Nível exigido | `p_require => 'B'` com carimbo de nível A dá `INSUFFICIENT_LEVEL`: quem exige autenticação não aceita em silêncio um carimbo que qualquer um recalcula. Sem `p_require`, vale o nível declarado, e o retorno diz qual foi |
| Comparação | `/Hash` e `/MAC` comparados em tempo constante: todos os bytes, acumulando a diferença, sem sair no primeiro diferente |
| Recusas do `StampPDF` | As da tabela da seção 2, mais `p_options` inválido, chave curta e arquivo acima do limite operacional: erro próprio, nunca saída corrompida, com os códigos abaixo |

**Exceção Oracle × resultado da verificação.** São coisas separadas, e os
doze motivos não têm código Oracle correspondente:

| Situação | Comportamento |
|---|---|
| `StampPDF` recebe PDF que não pode carimbar, ou configuração inválida | Exceção Oracle |
| `VerifyStamp` recebe chamada inválida (PDF nulo, `p_require` fora do domínio, chave curta) | Exceção Oracle |
| `VerifyStamp` conclui que o documento não confere, por qualquer motivo | JSON com `valid: false` e o `reason` |
| Falha interna inesperada, em qualquer das duas | Exceção Oracle |

**Códigos de erro: a faixa `-20900` a `-20909`**, reservada para o carimbo
e guardada pelo `check_error_codes.py` (só `StampPDF`, `VerifyStamp`,
`GetStampInfo` e os auxiliares `carimbo_*`, `sha256_*` e `hmac_*` a usam, e
eles não usam outra). A mensagem detalha a causa sem expor dado sensível —
nunca a chave. Código reservado e ainda não usado fica reservado; não se cria
exceção para cada variação:

| Código | Para |
|---|---|
| `-20900` | Parâmetro de entrada inválido |
| `-20901` | Configuração do carimbo (`p_options`) inválida |
| `-20902` | Chave HMAC inválida |
| `-20903` | PDF malformado ou estrutura inválida |
| `-20904` | PDF cifrado ou assinado digitalmente |
| `-20905` | PDF já carimbado |
| `-20906` | Estrutura ou recurso do PDF não suportado (xref híbrida, sem páginas, `Q` sem `q`) |
| `-20907` | Limite operacional excedido |
| `-20908` | Falha ao gerar a revisão incremental |
| `-20909` | Falha interna no processamento criptográfico |

Os motivos do `VerifyStamp`:

| `reason` | Quando |
|---|---|
| `OK` | Válido |
| `NO_STAMP` | Não há `/PLFPDF_Carimbo` |
| `UNSUPPORTED_FORMAT` | `/V` desconhecido |
| `INVALID_PDF` | A estrutura do arquivo não se lê |
| `INVALID_STAMP` | O dicionário ou o `/Params` está incompleto ou fora do formato |
| `TRUNCATED` | O arquivo não tem os `/Len` bytes do original, ou o original não termina em `%%EOF`; ou, sem carimbo na cadeia de revisões, há conteúdo incompleto ou não reconhecido depois da última revisão válida — o caso típico é o arquivo cortado no meio da revisão do carimbo |
| `HASH_MISMATCH` | O SHA-256 do original não confere com o `/Hash` |
| `KEY_REQUIRED` | Carimbo de nível B, ou `p_require => 'B'`, sem chave informada |
| `AUTHENTICATION_FAILED` | O MAC não confere. Chave errada e dado autenticado adulterado dão o **mesmo** motivo: o MAC não tem como distinguir um do outro |
| `INSUFFICIENT_LEVEL` | O carimbo é de nível A e o nível B foi exigido — com ou sem chave —, ou veio chave para um carimbo de nível A |
| `STAMP_MODIFIED` | A revisão do carimbo reconstruída não bate byte a byte com a do arquivo |
| `LATER_REVISION` | A revisão do carimbo confere, mas há bytes depois do `%%EOF` dela |

**7. A validação reconstrói, não só compara.** Conferir só o hash do
original não basta: a revisão do carimbo também poderia mudar a página — um
retângulo branco por cima de um valor — e o hash do original continuaria
batendo. O `VerifyStamp`, nesta ordem, parando no primeiro motivo:

1. **acha a revisão do carimbo** percorrendo as revisões do arquivo pela
   cadeia de `/Prev`, da última para a primeira — não só a última, porque uma
   revisão acrescentada depois pode não apontar o dicionário, e o motivo
   certo para ela é `LATER_REVISION`, não `NO_STAMP` (`NO_STAMP`,
   `INVALID_PDF`);
2. confere o formato e o dicionário (`UNSUPPORTED_FORMAT`, `INVALID_STAMP`);
3. **confere o nível exigido antes de qualquer conta**: com
   `p_require => 'B'` e carimbo de nível A, `INSUFFICIENT_LEVEL`, haja chave
   ou não; chave informada para carimbo de nível A, também
   `INSUFFICIENT_LEVEL`. Só depois, carimbo de nível B sem chave dá
   `KEY_REQUIRED`;
4. confere o tamanho e o `%%EOF` do original (`TRUNCATED`);
5. recalcula o SHA-256 do original e compara com o `/Hash`
   (`HASH_MISMATCH`);
6. no nível B, recalcula e compara o MAC (`AUTHENTICATION_FAILED`);
7. **gera de novo a revisão do carimbo** a partir do original e do
   dicionário, e compara **só a extensão dela**: os bytes do arquivo de
   `/Len + 1` até `/Len` mais o tamanho da revisão reconstruída. Diferente,
   `STAMP_MODIFIED`. Uma revisão acrescentada depois não entra nesta
   comparação;
8. sobrando bytes depois dessa extensão, `LATER_REVISION`.

**Formatos antigos são verificáveis para sempre.** O gerador de cada versão
de formato é **congelado**: uma biblioteca que conhece o formato `n`
reconstrói e valida o formato `n` sempre. No formato 1 ficam congelados a
ordem dos campos, a representação numérica, a codificação do texto, a
geração do QR, os objetos PDF da revisão e a compressão — ou a falta dela —
do fluxo do carimbo. Mudar qualquer um deles é formato novo, e não invalida
os documentos já emitidos.

**8. SHA-256 e HMAC-SHA256 em PL/SQL.** O que o Oracle já oferece não
serve:

| Opção | Por quê |
|---|---|
| `STANDARD_HASH(x, 'SHA256')` | Não aceita LOB (`ORA-00902`, que o `check_clob_bytes.py` cobra); o argumento vai até 2.000 bytes em SQL, ou 32.767 com `MAX_STRING_SIZE = EXTENDED`; e não guarda estado entre chamadas — o hash de hashes de pedaços não é o SHA-256 do arquivo |
| `DBMS_CRYPTO` | Aceita BLOB e é nativo, mas exige `EXECUTE` em `SYS.DBMS_CRYPTO`, que esta base evita desde a 3.3.0. **Não será usado, nem como caminho opcional** — decisão do mantenedor |
| Implementação própria no `PL_FPDF_UTIL` | Sem GRANT; o caminho do MD5, do RC4 e do AES |

Implementação própria, por blocos de 64 bytes, lendo o BLOB em pedaços: em
RAW, nunca VARCHAR2; aritmética de 32 bits sem sinal em `NUMBER` com
`MOD` 2^32, porque estoura `PLS_INTEGER` (`ORA-01426`), como no Adler-32 do
deflate; HMAC pela RFC 2104. Um autoteste com os vetores do FIPS 180-4 e da
RFC 4231, chamado pelo `StampPDF` e pelo `VerifyStamp`, como o `EncryptPDF`
chama o `aes_autoteste`.

**Limite operacional — definido por medida, não por estimativa.** O tempo
de emissão, o tempo de verificação e a memória são medidos com PDFs de
100 KB, 1 MB, 10 MB e 50 MB, no Oracle 19c e no 26ai. O limite que o
`StampPDF` passa a recusar sai dessas medidas e fica documentado.

**9. Referência antes da porta.** Como no QR Code, no AES e na xref em
stream: a revisão do carimbo montada em Python, conferida no MuPDF (o
carimbo aparece onde deve), no `qpdf --check` (estrutura) e no `hashlib` (o
hash), nos dois tipos de xref, antes de qualquer PL/SQL.

### Limites, que vão escritos na documentação

- **Qualquer regravação invalida o carimbo.** Abrir e salvar de novo,
  "otimizar" ou imprimir em PDF muda os bytes. É o comportamento esperado — e
  vai gerar dúvida de usuário, então a documentação diz isso com todas as
  letras.
- **O carimbo é o último passo.** Cifrar depois de carimbar, ou decifrar um
  PDF carimbado, quebra a validação.
- **Nível A não autentica**, e o texto do carimbo não pode sugerir o
  contrário.
- **Conformidade e linearização não são preservadas:** um PDF/A, PDF/UA ou
  linearizado carimbado continua válido como PDF, mas não necessariamente
  conforme nem linearizado.

### Critérios de aceite

Os testes usam só as funções públicas do `PL_FPDF`, com a referência em
Python, o MuPDF e o `qpdf` como leitores independentes. O hash que o
`StampPDF` devolve é comparado ao `sha256sum` do arquivo de entrada, e os
vetores conhecidos ficam no autoteste que o `StampPDF` chama. Não há suíte
própria para o `PL_FPDF_UTIL`.

| ID | Cenário | Critério |
|---|---|---|
| CA-01 | Emissão nível A | `/Hash` é o `sha256sum` do original; o original sai idêntico, byte a byte, no começo do arquivo carimbado; o carimbo aparece no rodapé da última página |
| CA-02 | Emissão nível B | `/MAC` correto; `valid: true` com a chave certa; `authentication_tag` no `GetStampInfo`; a chave não aparece em erro nem no estado do package |
| CA-03 | Alteração | `HASH_MISMATCH`, `STAMP_MODIFIED` e `LATER_REVISION` nos cenários abaixo |
| CA-04 | Política de autenticação | `KEY_REQUIRED`, `AUTHENTICATION_FAILED` e `INSUFFICIENT_LEVEL` nos casos certos — `INSUFFICIENT_LEVEL` com `p_require => 'B'` sobre nível A também **sem** chave; chave com menos de 32 bytes é erro `-20902` |
| CA-05 | Estrutura | xref clássica e em stream carimbadas e válidas no MuPDF e no `qpdf --check`; valores herdados resolvidos; revisões anteriores aceitas |
| CA-06 | Apresentação | Rodapé padrão, posição informada, `/Rotate` 0, 90, 180 e 270, conteúdo que termina com `cm` ou recorte em vigor, página adicional com `/Count` certo na árvore, e QR com o `{hash}` trocado. No formato 2, os três níveis visuais: `minimal` em uma linha, sem quadro e sem QR; `compact` em quadro, sem QR; `complete` em quatro linhas, com quadro e QR legível à direita, centrados entre si; o hash inteiro, em maiúsculas e Courier-Bold, copiável e igual ao `/Hash` sem distinguir caixa; data com milissegundos; `pt-BR` e `en` |
| CA-07 | Recusas | Cada entrada recusada da seção 2, `p_options` inválido e acima do limite: o código da faixa `-20900`…`-20909` que a tabela indica, sem saída |
| CA-08 | Compatibilidade e desempenho | Mesmo PDF, mesma `date` e mesma chave dão o mesmo arquivo em sessões com NLS e fuso diferentes; `UNSUPPORTED_FORMAT` para formato desconhecido; tempos e memória medidos nos quatro tamanhos, e o limite documentado. O formato 1 e as amostras dele preservados; o formato 2 com amostras próprias, emitidas byte a byte pelo Python e pelo Oracle e verificadas pelos dois; um milissegundo a mais no `/Date` dá `AUTHENTICATION_FAILED` no nível B |

E a documentação: `StampPDF`, `GetStampInfo` e `VerifyStamp` em Javadoc,
com os limites, a tabela de motivos e um exemplo do nível C como código de
quem usa a biblioteca.

### Cenários de teste essenciais

- **Alteração:** um byte trocado no original, e o `/Hash` editado
  (`HASH_MISMATCH`); o texto impresso editado só no conteúdo da página, e um
  objeto a mais na revisão do carimbo, como o retângulo branco
  (`STAMP_MODIFIED`); uma revisão acrescentada depois — inclusive uma que não aponta o dicionário
— dá `LATER_REVISION`, nunca `STAMP_MODIFIED` nem `NO_STAMP`; o
  arquivo cortado (`TRUNCATED`).
- **Autenticação:** chave errada e `/MAC` editado (`AUTHENTICATION_FAILED`);
  nível B sem chave (`KEY_REQUIRED`); `p_require => 'B'` sobre nível A
  (`INSUFFICIENT_LEVEL`).
- **O limite do nível A, testado de propósito:** o texto impresso editado no
  conteúdo **e** no `/Params`, com o carimbo regerado de forma coerente,
  **valida no nível A** — qualquer um recalcula — e dá
  `AUTHENTICATION_FAILED` no nível B, porque o MAC cobre o `/Params`. O teste
  existe para que ninguém documente o nível A como mais do que ele é.
- **Positivos:** o recém-carimbado valida nos níveis A e B, nos dois tipos
  de xref; o mesmo PDF com a mesma `date` sai byte a byte igual.

### Implementação, por etapa

Na branch de desenvolvimento, sem release. Cada etapa conferida no Oracle 26ai
antes da seguinte.

| Etapa | O que entrou | Como foi conferido |
|-------|--------------|--------------------|
| 1 | Cuidados finais da referência; amostras determinísticas do formato 1; CI na branch | 159 verificações; amostras reproduzidas byte a byte no CI |
| 2 | `sha256_digest` e `hmac_sha256` no `PL_FPDF_UTIL`, sem `DBMS_CRYPTO` | vetores do FIPS 180-4 e da RFC 4231 no autoteste; hashlib nos limites de bloco e de pedaço |
| 3 | `StampPDF` e `GetStampInfo` | as amostras produzidas byte a byte pelo Oracle |
| 4 e 5 | `VerifyStamp` e o nível B | 50 variantes adulteradas com o JSON igual ao da referência; `dev/tests/test_carimbo.sql` |
| 6 | Homologação cruzada | `homologa_oracle.py`: 56 emissões com os mesmos bytes ou a mesma recusa, conferidas por qpdf, MuPDF e zxing-cpp; 29 verificações com o mesmo JSON |
| 7 | Medidas | `mede_oracle.py` no 26ai; o 19c fica com o mantenedor |
| 8 | Documentação | Javadoc, referência da API e guia em português e inglês, rastreabilidade |

**Medidas no Oracle 26ai** (Free 23.26.3, PL/SQL interpretado, uma sessão
nova por chamada, cada resultado conferido pela referência):

| PDF | StampPDF A | VerifyStamp A | StampPDF B | VerifyStamp B | PGA máx. |
|-----|-----------:|--------------:|-----------:|--------------:|---------:|
| 100 KB | 0,29 s | 0,37 s | 0,66 s | 0,61 s | 5,0 MB |
| 1 MB | 3,00 s | 3,28 s | 6,17 s | 7,51 s | 5,0 MB |
| 10 MB | 31,0 s | 29,7 s | 60,5 s | 59,6 s | 18,7 MB |
| 50 MB | 154 s | 147 s | 287 s | 284 s | 18,7 MB |
| 10 MB, massa no conteúdo | 48,6 s | 47,2 s | 71,9 s | 74,4 s | 18,7 MB |

O tempo é linear no tamanho: o SHA-256 em PL/SQL faz cerca de 3 s por MB, e
o nível B lê o original duas vezes (hash e HMAC). Conteúdo grande na última
página custa mais 1,7 s por MB, da leitura dos operadores para conferir
`q`/`Q`. A memória da sessão para em 19 MB: os LOBs vão para o temporário.
Em 150 chamadas seguidas na mesma sessão, com os caminhos de erro, o número
de LOBs temporários e a PGA não crescem. **Limite:** 50 MB, mantido; o tempo
orienta o uso (síncrono até alguns MB, job da aplicação acima disso, ver o
guia), não um limite menor. **O 19c não foi medido** nem homologado: não há
19c neste ambiente.

**Formato 2 contra o formato 1**, na mesma rodada e no mesmo banco, layout
`complete` (o mais pesado, com o QR):

| PDF | Formato | StampPDF A | VerifyStamp A | StampPDF B | VerifyStamp B |
|-----|---------|-----------:|--------------:|-----------:|--------------:|
| 1 MB | 1 | 2,87 s | 2,80 s | 5,62 s | 6,02 s |
| 1 MB | 2 | 3,20 s | 2,95 s | 5,68 s | 6,19 s |
| 10 MB | 1 | 28,5 s | 31,1 s | 59,3 s | 58,8 s |
| 10 MB | 2 | 28,6 s | 28,3 s | 57,7 s | 57,7 s |

A diferença fica dentro da variação entre rodadas: o desenho custa
milissegundos, e o tempo continua sendo o do SHA-256. PGA máxima igual, até
18,7 MB.

**Suíte completa do projeto no commit `f235711`** (26ai): 422 verificações
passaram, nenhuma falhou, 2 puladas — as do `test_compat_legado`, sem relação
com o carimbo; os exemplos do guia, inclusive o dos níveis visuais, rodaram.

**Evidência por critério (Oracle 26ai):**

| Critério | Onde |
|----------|------|
| CA-01, CA-02 | amostras de nível A e B produzidas byte a byte pelo Oracle; a chave ausente do PDF e do JSON (`test_carimbo.sql`, seções 2 e 5) |
| CA-03 | `HASH_MISMATCH`, `STAMP_MODIFIED` (texto e retângulo branco), `LATER_REVISION` (`test_carimbo.sql` seção 3; `homologa_oracle.py`) |
| CA-04 | `KEY_REQUIRED`, `AUTHENTICATION_FAILED`, `INSUFFICIENT_LEVEL`, -20902 (idem) |
| CA-05 | xref clássica e em stream, herança, revisão anterior, object streams, indiretos, filtros do próprio PL_FPDF (`homologa_oracle.py`, 111 cenários) |
| CA-06 | rotações, posição, QR lido pelo zxing-cpp; os três layouts do formato 2, o hash copiável igual ao `/Hash` (`homologa_oracle.py`; CT-11 e CT-12 da referência) |
| CA-07 | cada código de -20900 a -20907, inclusive um byte acima do limite (`test_carimbo.sql` seção 4) |
| CA-08 | NLS e fuso diferentes, mesmo arquivo (seção 6); `UNSUPPORTED_FORMAT`; onze amostras dos dois formatos; um milissegundo a mais no `/Date` dá `AUTHENTICATION_FAILED`; medidas acima. **Falta o 19c** |

O que a porta mostrou e voltou para a referência, sem mudar um byte das
amostras: fluxo de conteúdo com `/Length` indireto; PDF cifrado com object
streams, que dava -20903 e passou a dar -20904; string hexadecimal no fim de um
dicionário aninhado; parâmetro repetido no `/Params`; e o conteúdo em
`[/ASCIIHexDecode /FlateDecode]`, que é como o **próprio PL_FPDF** grava uma
página comprimida — sem ele, a biblioteca recusava carimbar um documento que
ela mesma gerou.

### Extensão: níveis visuais (formato 2)

Pedido do mantenedor em dezembro/2026, depois da implementação do formato 1.
Três apresentações do carimbo, **independentes** do nível criptográfico: um
carimbo de uma linha pode ter a mesma autenticação HMAC-SHA256 que um completo
com QR Code. As três assinaturas não mudam; entra `appearance.layout` no
`p_options`.

| | `minimal` | `compact` | `complete` |
|---|---|---|---|
| Linhas | 1 | 2 ou 3 | 4 |
| Quadro | não | sim | sim |
| QR Code | não | não | sim, à direita |
| Título | não | sim, em negrito | sim, em negrito |
| Texto | `SHA-256: <hash> • <data>` | título; `SHA-256: <hash>`; `Emitido em: <data>` | título; `Algoritmo: …`; `SHA-256: <hash>`; `Emitido em: <data>` |

No nível B, o `minimal` começa com `HMAC-SHA256 •`, o título do `compact`
termina em `• HMAC-SHA256`, e o `complete` diz `Algoritmo: HMAC-SHA256`.

- **Hash completo:** os 64 dígitos hexadecimais, em **maiúsculas** e em
  **Courier** (monoespaçada), sem espaço, separador nem quebra, como texto
  selecionável no mesmo objeto de texto do rótulo. O resto da linha fica em
  Helvetica, e a largura do carimbo é calculada com as métricas de cada fonte.
  `show_full_hash` passa a valer `true` no formato 2; `false` só explícito, e
  então o hash é só uma referência visual. É o hash do **original**: o
  SHA-256 do arquivo carimbado é outro, porque ele recebeu a revisão.
- **Caixa:** a página mostra maiúsculas; o `/Hash`, a canônica, o JSON, o QR
  e a URL de validação continuam em minúsculas — o contrato não muda. Quem
  compara o hash lido na página o compara sem distinguir caixa.
- A revisão do formato 2 leva uma fonte a mais, a Courier, numerada depois da
  Helvetica-Bold.
- **Data com milissegundos**, em UTC: `2026-12-01 13:08:45.327 UTC` na
  página e `2026-12-01T13:08:45.327Z` no `/Date`, na canônica, no
  `GetStampInfo` e no `VerifyStamp` — um instante só, capturado uma vez por
  emissão. `date` sem milissegundos vira `.000`; com mais de três casas é
  recusada (-20901), sem arredondar.
- **Idioma:** `appearance.language`, `pt-BR` (padrão) ou `en`; vai no
  `/Params` e na canônica. Rótulos e título padrão no idioma (`Carimbo de
  integridade`/`Integrity stamp`, `Algoritmo`/`Algorithm`,
  `Emitido em`/`Issued at`). Sem layout não há idioma: o formato 1 não muda.
- No `complete`, o texto e o QR ficam centrados entre si na altura do quadro;
  o quadro tem a largura do conteúdo, alinhado à esquerda; fonte de 8 pt.
- O tamanho do arquivo só aparece com `show_size`.

**Compatibilidade.** O formato 1 está congelado e não muda: chamada sem
`appearance.layout` emite o formato 1, com os mesmos bytes, e as amostras
dele continuam reproduzidas no CI. Com `appearance.layout`, o carimbo sai no
**formato 2**: `/V 2`, e o layout no `/Params` e, portanto, na canônica que o
HMAC autentica. O `VerifyStamp` escolhe as regras pelo `/V`; `/V 1` com
layout no `/Params`, ou `/V 2` sem ele, é `INVALID_STAMP`.

**Regras do formato 2:**

- quadro e QR seguem o layout; `border` ou `qr.enabled` explícitos que o
  contradigam, `qr.url` ou `qr.size` num layout sem QR, e título no
  `minimal` são recusados com -20901 — nunca corrigidos em silêncio;
- o `/Params` só leva o que o layout usa: sem `qr.size` onde não há QR, sem
  título no `minimal`;
- o título do `compact` e do `complete` sai em Helvetica-Bold, um objeto de
  fonte a mais na revisão, numerado depois dos do formato 1;
- geometria, posição, rotação, página adicional e a recusa do que não cabe
  são as do formato 1, sem mudança.

**Estado:** estrutura visual aprovada pelo mantenedor (primeira rodada, com
os ajustes acima). Referência em Python implementada e validada: CT-11 (os
três layouts nos níveis A e B; quadro, QR e negrito conforme o layout;
contradições recusadas) e CT-12 (hash completo e milissegundos lidos no texto
da página, com o hash em maiúsculas e em Courier, iguais ao `/Hash` e ao
`/Date` sem distinguir caixa; `.000`; mais de três casas
recusadas; um milissegundo a mais no `/Date` dá `AUTHENTICATION_FAILED` no
nível B; inglês). Os três layouts cabem no A4 retrato nos dois níveis, com o
hash completo. **Aprovação visual definitiva** dada pelo mantenedor, com o hash em
Courier-Bold.

**Porta para o PL/SQL:** feita e homologada no Oracle 26ai. As cinco amostras
do formato 2 (os três layouts, nos níveis A e B, com números fracionários,
página adicional, `/Rotate` herdado, inglês e um documento do próprio
PL_FPDF) são produzidas byte a byte pelo Oracle; o `homologa_oracle.py`
converge nos dois sentidos em 111 cenários dos formatos 1 e 2 — mesmos bytes
ou a mesma recusa na emissão, o mesmo JSON na verificação, o QR do
`complete` lido pelo zxing-cpp. O 19c continua não homologado.

### Dependências e decisões pendentes

- **Limite operacional:** 50 MB é provisório. As medidas estão na seção acima
  e na referência; o número é decisão do mantenedor, com a medição no 19c.
- **Versão:** a spec diz `@since 3.5.0`; o roadmap propõe o R-07 para a 3.6.x.
  É decisão da seção 10 do roadmap.
- Nenhuma dependência de outra iniciativa. A escrita incremental daqui é
  reaproveitada pelo R-17, se ele for aprovado.

**Estimativa:** 8 a 11 dias — 2 a 3 para SHA-256 e HMAC com os vetores, 4 a
6 para a revisão incremental, a reconstrução e as APIs, 2 para testes e
documentação, mais as medidas do limite operacional.

### Histórico desta história

- **dez/2026, registro:** atualização incremental como desenho; validação
  que reconstrói a revisão do carimbo; níveis A e B na biblioteca, C fora.
- **dez/2026, decisões do mantenedor:** PDF com xref em stream é carimbado,
  não recusado; o dicionário se chama `/PLFPDF_Carimbo`.
- **dez/2026, 1ª revisão do roadmap:** por que não `STANDARD_HASH` nem
  `DBMS_CRYPTO`; PDF cifrado, já assinado e malformado recusados.
- **dez/2026, 2ª revisão:** a chave entra no `StampPDF`; `p_require`;
  representação canônica; comparação em tempo constante; ciclo de vida do
  `GetStampInfo`; página girada; desempenho em três tamanhos.
- **dez/2026, revisão das histórias:** hash do original e do arquivo final;
  canônica com tamanho por campo; versão do formato e documentos antigos;
  independência de NLS; a correção do `q`/`Q` — que guarda o estado, não o
  zera; escrita incremental separada do R-13; critérios em oito grupos.
- **dez/2026, consolidação:** estrutura única; marcador `{hash}` na URL;
  opção `date`; fim do original definido; retorno e motivos do
  `VerifyStamp`; chave de no mínimo 32 bytes; "original" no lugar de
  "revisão 1".
- **dez/2026, decisão do mantenedor:** nada de `DBMS_CRYPTO`, nem como
  caminho opcional.
- **dez/2026, encerramento da especificação:** faixa `-20900` a `-20909`
  com a distribuição por código, guardada pelo `check_error_codes.py`;
  exceção Oracle separada do resultado da verificação; `INSUFFICIENT_LEVEL`
  antes de qualquer conta, com ou sem chave; a revisão do carimbo achada pela
  cadeia de `/Prev` e comparada só na própria extensão, para uma revisão
  posterior dar `LATER_REVISION` e não `STAMP_MODIFIED` ou `NO_STAMP`.
  Autorizada a referência em Python; o PL/SQL espera a referência validada.
- **dez/2026, contrato aprovado** (D-01 a D-09 da revisão de consolidação):
  `/Hash` sempre o SHA-256 do original e `/MAC` separado; JSON e motivos em
  inglês; rodapé da última página como padrão; QR desligado por padrão;
  espaço do carimbo por conta da aplicação; `AUTHENTICATION_FAILED` como
  motivo único de MAC divergente — chave errada e dado adulterado não se
  distinguem —, no lugar de "chave incorreta"; limite operacional por
  medida, com 50 MB entre os tamanhos medidos; visual neutro e configurável;
  formatos antigos verificáveis para sempre. Acrescentados o modelo do
  `p_options` com padrões e validação explícita, e as recusas de PDF sem
  páginas e de conteúdo com `Q` sem `q`.
- **dez/2026, homologação da referência em Python** (REF-01 a REF-06), sem
  mudar contrato, assinaturas ou decisões:
  - números em aritmética decimal, arredondados como o `ROUND(x, 2)` do
    Oracle já na entrada, para o desenho, o `/Params` e a canônica usarem o
    mesmo valor;
  - `q` sem `Q` também recusado, com a leitura do conteúdo por operadores;
  - revisões pela cadeia de `/Prev`, não por qualquer `%%EOF`;
  - `/Contents`, `/Kids`, `/Count`, `/Resources` e `/Font` indiretos;
  - validação das opções completada: objeto desconhecido, data impossível,
    número não finito, carimbo fora da área visível;
  - nome da fonte do carimbo sem colidir com os da página.

  O arquivo cortado no meio de uma revisão passa a dar `TRUNCATED`, como o
  cenário de teste já pedia. A referência está em
  `dev/scripts/carimbo_reference/`.
- **dez/2026, segunda homologação:** referência aprovada, com três cuidados
  finais tratados sem reabrir a especificação: imagem inline de tamanho
  ambíguo recusada; assinatura identificada pela estrutura do documento, não
  pela palavra `/ByteRange` nos bytes; domínio de cada campo do dicionário
  conferido antes de qualquer comparação, com `INVALID_STAMP` em vez de
  exceção. Amostras determinísticas do formato 1 gravadas para a homologação
  cruzada, com reprodução byte a byte conferida no CI. Autorizada a
  implementação em PL/SQL, por etapas.

---

## HU-07 — Tabela com paginação automática

**Estado:** proposta; pronta para desenvolvimento quando o contrato do passo
5 for aprovado · **Iniciativa:** R-01 · **Prioridade:** P1 (proposta).

**Origem:** revisão de dezembro/2026. No ROADMAP é a iniciativa **R-01**,
proposta como P1.

**Como** quem monta relatório no banco (ERP, Forms, APEX),
**quero** passar as linhas e a definição das colunas e receber a tabela
paginada,
**para** não escrever à mão, em cada relatório, a conta de quando a linha não
cabe e o cabeçalho tem de se repetir.

### O sinal, e o que ele não diz

O tema mais frequente do levantamento de setembro/2026 é célula, linha e
tabela: **31 casos em 174**, mais que o dobro do segundo. Isso **não** são 31
pedidos de paginação automática: é o catálogo de exemplos de uma ferramenta
comercial do mesmo nicho. Mas é a única superfície muito usada em que esta
base é parcial, e não ausente: há `Cell` e `MultiCell`, e o resto fica com
quem chama.

### Fronteira

A biblioteca cuida da **apresentação**: largura, quebra, paginação, cabeçalho,
alinhamento, borda e estilo. **Total e subtotal vêm calculados** de quem
chama, como os 44 dígitos do boleto: somar valor é regra de negócio.

### Definição da lógica

**Passo 1 — a definição das colunas**, uma vez por tabela: título, largura
(em unidade do documento ou em proporção da largura útil), alinhamento,
fonte e cor.

**Passo 2 — a linha.** Cada célula pode quebrar em várias linhas de texto; a
altura da linha é a da célula mais alta. A medida já existe: é a mesma conta
do `MultiCell`, que tem de ser feita **antes** de desenhar, para decidir se a
linha cabe na página.

**Passo 3 — a quebra de página.** Se a linha não cabe, quebra **antes** dela,
repete o cabeçalho na página nova e só então desenha. Linha mais alta que uma
página inteira é o caso de borda: quebrar dentro da célula ou recusar com
erro claro — decidir na referência.

**Passo 4 — linhas de total e subtotal** que quem chama marca como tais,
com estilo próprio, e a opção de não deixá-las sozinhas no topo de uma página.

**Passo 5 — a API.** Uma chamada por linha, para não exigir que quem chama
carregue o relatório inteiro na memória. Proposta para aprovação — os nomes
seguem o estilo da base e podem mudar:

```
PROCEDURE BeginTable(p_columns IN JSON_ARRAY_T,             -- título, largura,
                     p_options IN JSON_OBJECT_T DEFAULT NULL); -- alinhamento por coluna
PROCEDURE AddTableRow(p_cells IN JSON_ARRAY_T,              -- um texto por coluna
                      p_kind  IN VARCHAR2 DEFAULT 'ROW');   -- 'ROW', 'SUBTOTAL', 'TOTAL'
PROCEDURE EndTable;
```

O estilo (fonte, cores, borda, preenchimento, do cabeçalho e das linhas de
dado e de total) vai em `p_options`; um `SetTableStyle` separado só entra se
o uso mostrar que faz falta.

As regras do contrato:

| Tema | Regra |
|---|---|
| Largura das colunas | Toda absoluta (na unidade do documento) **ou** toda proporcional (pesos sobre a largura útil); misturar as duas numa tabela é recusado |
| Linha mais alta que a área útil de uma página | **Recusada** na primeira entrega, com erro claro |
| Cabeçalho | Repetido em toda página; nunca fica sozinho no pé de uma página |
| Total e subtotal | O valor vem pronto de quem chama; a biblioteca só o desenha com o estilo de total |
| Subtotal isolado | Para não deixar um subtotal sozinho no topo de uma página, a biblioteca **retém a última linha de dado** até a chamada seguinte: se ela e o subtotal não cabem, os dois vão juntos para a página nova. É a única linha mantida em memória |
| Estado depois do `EndTable` | Fonte, cores e espessura de linha voltam ao que eram antes do `BeginTable`; o cursor fica logo abaixo da tabela |
| `BeginTable` com tabela aberta, `AddTableRow` sem tabela, ou fechar o documento com tabela aberta | Recusado com erro claro; não há tabela dentro de tabela |
| Erro no meio da tabela | O `Reset` limpa a tabela pendente junto com o resto do documento |

### Decisões pendentes

- Aprovar a API e as regras acima.
- A faixa de códigos de erro do assunto "tabela" (`check_error_codes.py`
  exige uma faixa por assunto).

### Critério de aceite

- [ ] Coluna com texto longo quebra e a linha cresce, sem invadir a vizinha
- [ ] Nenhuma linha cortada entre páginas; cabeçalho repetido em toda página
- [ ] Alinhamento por coluna, borda e preenchimento como definidos
- [ ] Linha mais alta que a página: comportamento definido e testado
- [ ] Mil linhas sem estourar memória, com o tempo medido
- [ ] Régua de geometria, como a do boleto: posição de cada célula conferida
      no PDF lido pelo MuPDF

E os limites que a revisão de dezembro/2026 acrescentou:

| Cenário | Resultado esperado |
|---|---|
| Linha que termina exatamente no limite da página | Fica na página; não gera quebra desnecessária |
| Cabeçalho no fim da página, sem espaço para a primeira linha | O cabeçalho vai junto para a página seguinte; não fica sozinho |
| Larguras proporcionais | Somam a largura útil, respeitando as margens |
| Cabeçalho e rodapé automáticos (`SetHeaderProc`, `SetFooterProc`) | A tabela começa abaixo do cabeçalho e para antes do rodapé em toda página |
| Total e subtotal | Não ficam sozinhos no topo de uma página |
| Duas tabelas seguidas | A segunda não herda coluna, estilo nem estado da primeira |
| Página em paisagem no meio do documento | A largura útil é recalculada para a página corrente |
| `Reset` | Limpa a definição da tabela, como limpa o resto do documento |

**Fora da primeira entrega:** célula mesclada, tabela dentro de tabela e
qualquer interpretação de HTML.

**Estimativa:** a fazer na referência. A complexidade proposta é média/alta.

---

## HU-08 — Homologação Oracle APEX numa instância real

**Estado:** pronta para execução · **Iniciativa:** R-06 · **Prioridade:** P1
(proposta).

**Origem:** revisão de dezembro/2026. No ROADMAP é a iniciativa **R-06**.
É validação, não código novo: os packages não ganham dependência do APEX.

**Como** quem usa a biblioteca dentro de uma aplicação APEX,
**quero** saber que os exemplos de integração da documentação funcionam numa
instância de verdade,
**para** não descobrir em produção o que um stub não reproduz.

### Por quê

Os exemplos do guia (`DOCUMENTATION.md`, seção de integração com APEX)
rodaram contra **stubs** do `apex_*` e do OWA, não contra um APEX instalado.
O próprio guia avisa isso no topo da seção.

### O que validar

| Cenário | O que confere |
|---|---|
| Download do PDF | O BLOB chega inteiro ao navegador |
| Visualização no navegador | `Content-Type` e `Content-Disposition: inline` |
| `APEX_MAIL` | O PDF sai como anexo e abre |
| Armazenamento | Gravar o BLOB em tabela e recuperar igual, byte a byte |
| Geração num processo APEX | O estado do package começa limpo e é limpo no fim |
| Sessões concorrentes | Dois usuários gerando ao mesmo tempo não misturam documentos |
| PDF protegido | O cifrado pela biblioteca abre num leitor independente com a senha |
| Requisições seguidas pelo ORDS | Duas requisições seguidas que **de fato** caiam na mesma sessão do banco não herdam documento, fonte nem estado uma da outra. Não basta presumir o reaproveitamento: cada requisição registra o `SID` e o `SESSIONID` da sessão (`SYS_CONTEXT('USERENV', 'SID')` e `'SESSIONID'`, sem precisar de `V$SESSION`), e o teste só vale quando os dois batem — se preciso, com o pool do ORDS reduzido a uma conexão |

### Evidência mínima da homologação

| Evidência | Conteúdo |
|---|---|
| Ambiente | Versões do Oracle, do APEX e do ORDS |
| Download | O PDF gerado, aberto num leitor |
| Visualização | Captura do PDF aberto no navegador |
| Persistência | Hash do BLOB gravado e do recuperado, iguais |
| E-mail | O anexo recebido, aberto |
| Sessões | Os `SID` registrados nas requisições seguidas, e o resultado |
| Criptografia | O PDF cifrado aberto com a senha num leitor independente |

### Critério de aceite

- [ ] Cada cenário acima rodado numa instância APEX real, com a versão do
      APEX e do banco registradas
- [ ] O que falhar vira correção na documentação ou defeito registrado
- [ ] O aviso de "conferido contra stubs" sai do guia só depois disto
- [ ] Nenhuma dependência do APEX nos packages

**Estimativa:** 1 a 2 dias, com uma instância disponível.

---

## HU-09 — Metadados do documento com a codificação certa

**Estado:** proposta; pronta para desenvolvimento · **Iniciativa:** R-18 ·
**Prioridade:** a definir — é correção pequena e independente.

**Origem:** achado na revisão da HU-03, em dezembro/2026.

**Como** quem gera um documento com título, autor e assunto,
**quero** que as propriedades do PDF mostrem exatamente o texto que passei,
**para** não ver "—" ou "€" trocados por outro caractere no leitor.

### O defeito

`SetTitle`, `SetAuthor`, `SetSubject`, `SetKeywords` e `SetCreator` gravam
no `/Info` strings que passam pelo `UTF8ToPDFString`, que converte para
**WinAnsi** — a codificação de fonte da HU-01. Mas o `/Info` guarda *text
strings* da estrutura do PDF (ISO 32000-1, 7.9.2.2), que o leitor interpreta
como **PDFDocEncoding** ou, com o BOM `FE FF`, como **UTF-16BE**. As duas
coincidem de 0xA0 a 0xFF, onde estão os acentos do português, e divergem de
0x80 a 0x9F: "—", aspas curvas e "€" aparecem como outros caracteres. E o
que não existe no WinAnsi é recusado, embora o `/Info` não precise de fonte.

### Definição da lógica

A mesma regra do `/Title` dos marcadores (HU-03B): **ASCII puro** quando o
texto for todo ASCII, **UTF-16BE com BOM** quando não for. A conversão é uma
rotina só, usada pelo `/Info` e pelos marcadores — escrita aqui, reaproveitada
na HU-03B.

### Critério de aceite

- [ ] Título e autor com acentos, "—", "€" e um caractere fora do WinAnsi
      aparecem iguais nas propriedades do documento, em dois leitores
- [ ] Texto só ASCII continua saindo em ASCII, sem BOM
- [ ] O texto desenhado na página não muda: a conversão WinAnsi das fontes
      padrão continua como está
- [ ] `CHANGELOG` registra a correção; o `MIGRATION` só se o arquivo de
      alguém mudar de forma visível

**Estimativa:** 1 dia.

---

## HU-10 — Leitura hierárquica dos dicionários PDF

**Estado:** a investigar; dois defeitos já reproduzidos · **Iniciativa:**
R-19 · **Prioridade:** P1 (proposta) · **Tipo:** correção estrutural.

**Origem:** investigação durante a HU-06, em dezembro/2026. A referência do
carimbo esbarrou num `/Encrypt` direto no trailer de uma xref em stream: a
leitura da xref pegava o `/Filter` e o `/Length` da cifra, não os do fluxo.
O carimbo passou a ler os dicionários pelas entradas de topo e não depende
mais disso; o resto da leitura de PDF, sim.

**Como** quem carrega, extrai, mescla ou decifra um PDF que a biblioteca não
gerou,
**quero** que cada chave seja lida no nível do dicionário a que pertence,
**para** não ter a página, a cifra ou a xref interpretadas pelo valor de uma
chave homônima que mora num dicionário aninhado.

### O defeito

`pdf_dict_value` (PL/SQL) e `dict_value` (referências em Python) devolvem a
**primeira ocorrência** da chave no texto, em qualquer nível. Usos no
`PL_FPDF.pkb`, fora do carimbo:

| Rotina | Chaves lidas | Funções públicas que passam por ela |
|--------|--------------|-------------------------------------|
| `pdf_walk_pages`, `pdf_page_body` | `/Kids`, `/MediaBox`, `/CropBox`, `/Resources`, `/Rotate` | `LoadPDF`, `ExtractPages`, `SplitPDF`, `MergePDFs`, overlays, `OutputModifiedPDF` |
| `pdf_stream_data`, `pdf_xref_stream`, `pdf_objstm_load` | `/Filter`, `/Length`, `/DecodeParms`, `/W`, `/Index`, `/Size`, `/Type`, `/N`, `/First` | a carga de todo PDF 1.5+ |
| leitura do trailer (`pdf_src_load`) | `/Root`, `/Info`, `/Prev`, `/XRefStm` | todas as acima |
| `pdf_assemble` | `/Contents`, `/Resources` | `MergePDFs`, `ExtractPages`, `SplitPDF` |

### Reproduzido no Oracle 26ai, pelas funções públicas

1. **`ExtractPages` perde o `/CropBox` herdado.** Página sem `/CropBox`
   próprio, herdando `[0 0 300 400]` do `/Pages`, com
   `/BoxColorInfo<</CropBox<</C[1 0 0]/W 1>>>>` — dicionário de estilo que o
   próprio padrão define. O `pdf_dict_value` acha o `/CropBox` aninhado, a
   herança conclui que a página já tem o dela, e a página extraída sai com a
   página inteira (`0 0 595 842`). Sem o `/BoxColorInfo`, sai certa.
2. **`DecryptPDF` recusa PDF com `/Encrypt` direto no trailer**
   (`ORA-20861: Dicionario /Encrypt nao encontrado`), com xref clássica ou em
   stream — é como o MuPDF grava. `IsEncrypted` e `GetSecurityInfo` leem o
   mesmo arquivo corretamente. A causa é vizinha, não a mesma: o
   `sec_encrypt_dict` só aceita `/Encrypt` como referência e procura o objeto
   pelo texto `n 0 obj`. Fica nesta história porque é a mesma classe de
   problema — ler o dicionário pelo texto, e não pela estrutura.

### O que falta investigar

- O `/Filter` e o `/Length` de um `/Encrypt` direto no trailer de uma xref em
  stream: com o item 2 corrigido, conferir se a carga do PDF cifrado lê a
  xref certa — foi o caso da referência do carimbo.
- Os demais usos da tabela, um a um, com um PDF que tenha a chave homônima
  aninhada.

### Critérios de aceite (propostos)

- Os dois defeitos acima reproduzidos em teste pelas funções públicas, e
  corrigidos: o `/CropBox` herdado preservado no `ExtractPages`; o
  `DecryptPDF` abrindo o PDF do MuPDF com a senha certa.
- A leitura de dicionário por entradas de topo — a que o carimbo já usa —
  como a única do código de leitura, ou uma justificativa para cada exceção.
- Nenhuma mudança em PDF que hoje sai certo: as amostras e a suíte inteira
  passando.
- Testes focados nas funções públicas; sem suíte própria para rotina
  auxiliar.

### Dependências

Nenhuma. Não muda a HU-06: o carimbo não depende do `pdf_dict_value` para
ler dicionários.
