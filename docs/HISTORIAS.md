# Histórias de desenvolvimento — lacunas priorizadas

**DOCUMENTO DE MANUTENÇÃO.** Não é documentação de quem usa a biblioteca.
Quem usa quer saber o que a API faz, e isso está em `docs/API_REFERENCE.md` e
em `docs/DOCUMENTATION.md`.

Aqui está o **como**: uma história por lacuna, com a lógica definida, o caso
de uso que a justifica e o critério que diz quando acabou. O **o que** e o
**em que ordem** ficam em `docs/ROADMAP.md`, nas seções de iniciativas e de
prioridades — cada iniciativa (R-01, R-02…) aponta a sua história. A medição
de demanda que deu origem às primeiras histórias está no `docs/MANUTENCAO.md`.

Cada história se pretende auto-suficiente: quem pegar uma não deveria precisar
reconstruir o raciocínio, só ler e executar.

**O que toda história traz:** na abertura, uma linha com **estado**,
**iniciativa** do roadmap e **prioridade**; depois a história (como, quero,
para), o escopo, a definição técnica, os critérios de aceite, os cenários
essenciais de teste e, quando houver, as **decisões pendentes** que bloqueiam
o desenvolvimento. História concluída diz o que foi entregue e onde está; a
história de como se chegou lá fica no Git, não aqui.

**Defeito não é história.** Erro ou defeito, mesmo não confirmado, vai para
uma issue no GitHub com o rótulo `bug`, e a história que o encontrou só cita
a issue. A lista está em [Defeitos registrados como issue](#defeitos-registrados-como-issue).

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

HU-04  fora da fila — reavaliar so com norma citavel
HU-05  API publica sem chamador   CONCLUIDA
HU-06  carimbo de integridade   IMPLEMENTADO, homologado no 19c e no 26ai;
       independente, pedido do mantenedor
HU-07  tabela com paginacao automatica; independente
HU-08  homologacao APEX   CONCLUIDA
HU-09, HU-10  eram defeitos: viraram issues (#19; #16, #17 e #18)
HU-11  carimbo de status (aprovado, cancelado, rascunho)   IMPLEMENTADO,
       homologado no 19c e no 26ai; independente, pedido do mantenedor
HU-12  marcadores de PDF carregado sobrevivem a manipulacao   APROVADA, 3.8.x;
       independente (R-04 desejavel antes)
```

---

## HU-00 — Medir a tabela de larguras antes de mexer em qualquer coisa

**Estado:** concluída · **Iniciativa:** — · **Tipo:** investigação. A tabela
de larguras estava correta; o defeito era outro (ver "O que a medição
respondeu").

Não entrega funcionalidade; entrega uma resposta que decide o tamanho da
HU-01.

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

A chave é `chr(i)`. O `docs/MANUTENCAO.md` desta base já documenta que **`CHR(n)` não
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

### O que a medição respondeu

As três perguntas, na ordem em que foram feitas:

1. **`chr(i)` de 128 a 255 devolve 128 valores distintos?** No 19c, sim:
   256 chaves distintas, nenhuma colisão. Mas por acaso: a documentação da
   Oracle define o `CHR(n)` pelo **equivalente binário** de `n` no charset
   do banco, e, em charset multibyte, um valor que não é um ponto de código
   inteiro **não é validado e dá resultado indeterminado** — em AL32UTF8,
   `CHR(231)` é um desses casos. No **Oracle 26ai**, o mesmo `CHR(i)` levanta
   `ORA-29275` de 194 a 244; por isso a 3.4.0 tirou o `CHR(i)` da tabela de
   larguras.
2. **`GetStringWidth` do acentuado bate com o AFM?** Sim, quando chega a
   consultar. E o valor certo é o **mesmo do glifo base**: nas 14 fontes
   padrão o acentuado tem a largura de avanço do caractere que acentua — `a` e
   `a` com til medem 556, `c` e cedilha medem 500.
3. **Erra por colisão ou por `NO_DATA_FOUND` silenciado?** Por nenhum dos dois.
   `GetStringWidth('Sao Paulo')` com til levantava **`ORA-06502`**, e a causa
   estava três linhas antes da tabela: o `subtype car is varchar2(1)` guarda
   **um byte**, e o caractere tem dois em AL32UTF8. Estourava ao recortar a
   string, antes de qualquer consulta.

**Consequência na HU-01:** ela continua sendo conversão de saída, e o
`subtype car` entra no mesmo conserto, por ser o mesmo defeito de origem —
tratar byte e caractere como a mesma coisa.

---

## HU-01 — Texto com acento sai correto nas fontes core

**Estado:** concluída na 3.4.0 · **Iniciativa:** — · **Tipo:** correção. A
entrega difere da definição abaixo em três pontos, medidos e não escolhidos;
estão em "Como ficou".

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
3. **Recusa explícita.** Um título que traga um caractere que **não existe**
   no cp1252 — um ideograma como `漢`, ou o `≤` — deve **avisar**, não
   desenhar lixo em silêncio. O travessão `—` e as aspas curvas `“ ”`
   **existem** no cp1252 (0x97, 0x93 e 0x94) e são convertidos.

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

### Como ficou

Três pontos diferem da definição acima, os três por medição.

**1. A saída não é RAW — é escape octal.** O passo 2 mandava trabalhar em RAW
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

**3. O `ORA-06502` da HU-00 está no mesmo conserto.** O `subtype car is
varchar2(1)` da tabela de larguras guarda um byte; a consulta passou a ser
feita por `chr(p_winansi_byte(...))`, que devolve o caractere de um só byte
que a tabela indexa. O `.exists` voltou, para que posição ausente não levante
`NO_DATA_FOUND` de dentro de uma medida.

**Onde está:** `p_winansi_byte` e `p_texto_pdf` em `src/PL_FPDF.pkb`;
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
podado. É o mesmo procedimento do QR Code e do AES: validar contra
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

**Passo 7 — o que a poda não pode quebrar.**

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
  saiu antes do subset, pela issue [#21](https://github.com/Maxwbh/pl_fpdf/issues/21) (corrigida na branch).
- **Fallback explícito.** O que o subset não suportar — tabela que a poda não
  sabe tratar, fonte com `CFF` em vez de `glyf` — sai **inteiro e avisado**,
  ou é recusado. Nunca podado errado em silêncio.

### Escopo e regras da primeira entrega

Fechados antes de qualquer código:

- **HU02-A — a redução precisa ser medida de novo.** A tabela de "A medida" é
  do `fontTools`, que **renumera** os glifos. Manter os GID deixa a `loca` e a
  `hmtx` do tamanho da fonte inteira (4 bytes por glifo cada, numa DejaVuSans
  de quase 6 mil glifos), só que comprimíveis. A referência do passo 2 mede a
  redução **da estratégia escolhida**; se ela ficar longe da medida, a
  renumeração volta à mesa.
- **HU02-B — fontes suportadas.** Só **TrueType estática com `glyf` e
  `loca`** é podada. O resto não é podado, e o que acontece com ele hoje,
  conferido no código:
  - **coleção (`.ttc`)**: recusada com `-20202` já na carga — continua assim;
  - **fonte variável** (`fvar`): o parser não a distingue, e ela sai inteira,
    com a instância padrão — continua inteira, sem subset;
  - **OpenType com contornos `CFF`** (assinatura `OTTO`): o parser **aceitava**,
    e o emissor a gravava como `/FontFile2`, que é o fluxo de TrueType. O certo
    para CFF é `/FontFile3` com `/Subtype /OpenType`. Defeito **confirmado**
    na issue [#20](https://github.com/Maxwbh/pl_fpdf/issues/20) (o Poppler
    acusa a divergência) e corrigido antes do subset: a CFF é recusada com
    `ORA-20212` até haver `/FontFile3`.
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

**Estimativa:** 5 a 8 dias. É a mais técnica da fila.

---

## HU-03 — Sumário e marcadores de navegação

**Estado:** proposta, em três entregas — HU-03A pronta para detalhar, 03B
depois dela, 03C com decisão pendente · **Iniciativas:** R-03, R-04, R-05 ·
**Prioridade:** P1 para 03A e 03B, P2 para 03C (proposta).

**Peso: médio-alto.** 9 casos na fonte A, e a única estrutura da fila que o
PDF resolve com dicionário simples — sem binário, sem codificação.

**Como** leitor de um relatório de oitenta páginas,
**quero** o painel de marcadores do leitor de PDF preenchido,
**para** ir direto ao capítulo em vez de rolar procurando.

### Três entregas, não uma

Esta história junta três coisas relacionadas que saem em ordem, cada uma com
o seu critério:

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

**Passo 1 — a estrutura.** `/Outlines` do ISO 32000 é uma **lista duplamente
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

**Passo 4 — o acento do título.** O `/Title` do marcador **não** passa pelo
`p_texto_pdf`, a conversão WinAnsi da HU-01. O WinAnsi é a codificação de uma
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

O `/Info` do documento tem um problema vizinho e pior: o `UTF8ToPDFString`
deixa o UTF-8 passar cru, o leitor o lê como PDFDocEncoding, e a xref sai
deslocada um byte por acento. A correção está na issue [#19](https://github.com/Maxwbh/pl_fpdf/issues/19), separada para não
bloquear esta história; ela escreve a rotina de *text string* que esta usa.

**Passo 5 — o sumário visível é outro problema, e o mais difícil.** A página
com os títulos e os números exige saber o número da página de cada capítulo,
que só se sabe depois de paginar tudo. Por isso ele é a HU-03C, depois dos
marcadores, que são baratos e já resolvem a navegação. Escrever um marcador
no lugar e substituir na emissão, como o `{nb}` faz, **não basta**: o `{nb}`
troca um texto por outro de tamanho parecido; o sumário **ocupa páginas**, e
incluí-lo muda o número de página de tudo o que vem depois — inclusive os que
ele mesmo lista. Ver as regras da HU-03C.

### Regras fechadas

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
carregado foi medido na referência (issue [#22](https://github.com/Maxwbh/pl_fpdf/issues/22)): links fora do resultado
saem, e os marcadores não são levados. Levar os marcadores de um PDF
carregado adiante é a [HU-12](#hu-12--marcadores-de-pdf-carregado-sobrevivem-à-manipulação).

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

Fora destas três: destinos nomeados, no backlog do roadmap; os marcadores de
um PDF carregado, na [HU-12](#hu-12--marcadores-de-pdf-carregado-sobrevivem-à-manipulação).

### Como testar

Gerar com três níveis, reabrir, conferir a árvore e o destino de cada item.
Um caso com zero marcadores confirmando que nada é emitido à toa.

**Estimativa:** 3 a 4 dias para o link interno e os marcadores (03A e 03B);
o sumário (03C), de tamanho parecido.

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

**Por que está fora da fila:** o argumento era o de licitação pública. A
medição de demanda o põe em **1 caso de 174** na fonte A — penúltimo,
empatado com o último. E a norma não sustenta o argumento: a Lei Brasileira de Inclusão
(art. 63), o eMAG e o Decreto 5.296 obrigam acessibilidade de **sítio web**;
não se localizou exigência de PDF/UA em documento de licitação.

**O que seria preciso**, para quando houver demanda: árvore de estrutura
(`/StructTreeRoot`), marcação do conteúdo com `BDC`/`EMC` por bloco, `/Lang`,
`/MarkInfo`, ordem de leitura explícita e texto alternativo de imagem. É
trabalho grande e **espalhado por todo o gerador de conteúdo** — não é um
módulo que se acrescenta ao lado, e essa é a diferença entre ele e as outras
histórias.

**Gatilho para reavaliar:** exigência contratual concreta, ou norma que se
possa citar. Nesse caso ele sobe direto: nas bibliotecas PL/SQL livres
consultadas, nenhuma gerava PDF marcado — seria
diferencial, não paridade. O levantamento não foi exaustivo, e a afirmação
vale só para o que se consultou.

---

## HU-05 — API pública sem chamador

**Estado:** concluída · **Iniciativa:** — (achado da medição de demanda) ·
**Tipo:** levantamento.

**Como** mantenedor,
**quero** saber quais APIs públicas não têm nenhum chamador,
**para** decidir entre testar, documentar como experimental, ou remover.

API que compila e ninguém chama não está necessariamente quebrada, mas é
exatamente a situação em que um defeito passa despercebido: sem chamador, não
há como saber.

**Lógica:** cruzar os identificadores das specs com as chamadas dos testes e
das amostras, e listar o que sobrar.

**Critério de aceite:** a lista existe, é conferida no CI, e cada item nela
foi classificado em testar / experimental / remover.

**Como ficou:** a lista é o `docs/TRACEABILITY.md`, gerado dos fontes e
conferido no CI. Das 122 APIs do `PL_FPDF`, 121 têm teste ou amostra; a que
falta, `getImageFromUrl`, depende de ACL de rede. O `PL_FPDF_UTIL` é auxiliar
e é validado pelas funcionalidades do `PL_FPDF`, sem suíte própria — decisão
do mantenedor.

---

## HU-06 — Carimbo de integridade: hash do arquivo na última página

**Estado:** **implementada e homologada funcionalmente no Oracle 26ai e no
Oracle 19c** (Autonomous Database), formatos 1 e 2, na branch de
desenvolvimento, sem release; limite de 50 MB definido. Sem versão própria:
sai junto com outras entregas · **Iniciativa:**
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
| 7 | Medidas | `mede_oracle.py` no 26ai; no 19c, `run_tests.py --medir`, rodado pelo mantenedor |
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
de LOBs temporários e a PGA não crescem. **Limite:** 50 MB, definido; o tempo
orienta o uso (síncrono até alguns MB, job da aplicação acima disso, ver o
guia), não um limite menor. As medidas do 19c estão logo abaixo.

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

**Oracle 19c** (Autonomous Database, 19c Enterprise Edition), rodado pelo
mantenedor com o `run_tests.py`: `--compile --carimbo` compilou os dois
packages sem erro, e os **111 cenários da homologação cruzada convergem** nos
dois sentidos — mesmos bytes ou a mesma recusa na emissão, o mesmo JSON na
verificação. As medidas, com `--medir` (uma sessão nova por chamada, cada
resultado conferido pela referência):

| PDF | Formato | StampPDF A | VerifyStamp A | StampPDF B | VerifyStamp B |
|-----|---------|-----------:|--------------:|-----------:|--------------:|
| 100 KB | 1 | 0,48 s | 0,47 s | 0,90 s | 0,90 s |
| 100 KB | 2 | 0,61 s | 0,62 s | 1,00 s | 1,00 s |
| 1 MB | 1 | 4,20 s | 4,28 s | 8,48 s | 8,46 s |
| 1 MB | 2 | 4,23 s | 4,33 s | 8,90 s | 8,44 s |
| 10 MB | 1 | 40,7 s | 40,8 s | 81,3 s | 81,8 s |
| 10 MB | 2 | 41,4 s | 41,3 s | 82,9 s | 81,4 s |
| 50 MB | 1 | 209 s | 209 s | 407 s | 408 s |
| 50 MB | 2 | 205 s | 205 s | 404 s | 407 s |
| 10 MB, massa no conteúdo | 1 | 58,4 s | 58,1 s | 98,6 s | 99,7 s |
| 10 MB, massa no conteúdo | 2 | 59,0 s | 58,5 s | 101,8 s | 100,3 s |

O formato 2 é o layout `complete`. O comportamento é o do 26ai, com
outra constante: cerca de 4,1 s por MB no nível A e o dobro no B, uns 35% acima
do 26ai local — banco compartilhado, sem compilação nativa. 50 MB levam 3,5 min
no nível A e 6,8 min no B. Conteúdo grande na última página custa mais 1,8 s
por MB. O formato 2 fica na variação entre rodadas do formato 1. A memória não
foi medida: o usuário não tem `SELECT` na `V$MYSTAT`.

**Suíte completa do projeto no 19c**, com o PL/SQL desta branch: 422
verificações passaram, nenhuma falhou, 2 puladas — as mesmas do 26ai, do
`test_compat_legado` —, o `test_carimbo.sql` com 71 de 71, inclusive a seção
de NLS e fuso; os exemplos do guia e as 29 amostras geradas no banco e
conferidas pelos leitores externos também passaram.

**Suíte completa do projeto no commit `f235711`** (26ai): 422 verificações
passaram, nenhuma falhou, 2 puladas — as do `test_compat_legado`, sem relação
com o carimbo; os exemplos do guia, inclusive o dos níveis visuais, rodaram.

**Evidência por critério (Oracle 26ai; no 19c, a mesma suíte e a mesma homologação cruzada):**

| Critério | Onde |
|----------|------|
| CA-01, CA-02 | amostras de nível A e B produzidas byte a byte pelo Oracle; a chave ausente do PDF e do JSON (`test_carimbo.sql`, seções 2 e 5) |
| CA-03 | `HASH_MISMATCH`, `STAMP_MODIFIED` (texto e retângulo branco), `LATER_REVISION` (`test_carimbo.sql` seção 3; `homologa_oracle.py`) |
| CA-04 | `KEY_REQUIRED`, `AUTHENTICATION_FAILED`, `INSUFFICIENT_LEVEL`, -20902 (idem) |
| CA-05 | xref clássica e em stream, herança, revisão anterior, object streams, indiretos, filtros do próprio PL_FPDF (`homologa_oracle.py`, 111 cenários) |
| CA-06 | rotações, posição, QR lido pelo zxing-cpp; os três layouts do formato 2, o hash copiável igual ao `/Hash` (`homologa_oracle.py`; CT-11 e CT-12 da referência) |
| CA-07 | cada código de -20900 a -20907, inclusive um byte acima do limite (`test_carimbo.sql` seção 4) |
| CA-08 | NLS e fuso diferentes, mesmo arquivo (seção 6); `UNSUPPORTED_FORMAT`; onze amostras dos dois formatos; um milissegundo a mais no `/Date` dá `AUTHENTICATION_FAILED`; medidas acima. No 19c, a suíte completa, a homologação cruzada e as medidas |

### Extensão: níveis visuais (formato 2)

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

**Estado:** aprovado pelo mantenedor, com o hash em Courier-Bold. Referência
em Python validada: CT-11 (os
três layouts nos níveis A e B; quadro, QR e negrito conforme o layout;
contradições recusadas) e CT-12 (hash completo e milissegundos lidos no texto
da página, com o hash em maiúsculas e em Courier, iguais ao `/Hash` e ao
`/Date` sem distinguir caixa; `.000`; mais de três casas
recusadas; um milissegundo a mais no `/Date` dá `AUTHENTICATION_FAILED` no
nível B; inglês). Os três layouts cabem no A4 retrato nos dois níveis, com o
hash completo.

**Porta para o PL/SQL:** homologada no Oracle 26ai e no 19c. As cinco amostras
do formato 2 (os três layouts, nos níveis A e B, com números fracionários,
página adicional, `/Rotate` herdado, inglês e um documento do próprio
PL_FPDF) são produzidas byte a byte pelo Oracle; o `homologa_oracle.py`
converge nos dois sentidos em 111 cenários dos formatos 1 e 2 — mesmos bytes
ou a mesma recusa na emissão, o mesmo JSON na verificação, o QR do
`complete` lido pelo zxing-cpp.

### Dependências e decisões pendentes

- **Limite operacional:** **50 MB, definido pelo mantenedor** com as medidas
  dos dois bancos (seção acima); no 19c, 50 MB custam 3,5 min no nível A e
  6,8 min no B, e o tempo orienta o uso — síncrono até alguns MB, job da
  aplicação acima disso —, não um limite menor.
- **Versão:** **sem versão própria**, por decisão do mantenedor: uma
  funcionalidade só não justifica uma versão, e a HU-06 sai junto com outras
  entregas. Qual versão fica para o plano da seção 5 do roadmap; o
  `@since 3.5.0` da spec é ajustado quando ela for definida.
- Nenhuma dependência de outra iniciativa. A escrita incremental daqui é
  reaproveitada pelo R-17, se ele for aprovado.

**Estimativa:** 8 a 11 dias — 2 a 3 para SHA-256 e HMAC com os vetores, 4 a
6 para a revisão incremental, a reconstrução e as APIs, 2 para testes e
documentação, mais as medidas do limite operacional.

---

## HU-07 — Tabela com paginação automática

**Estado:** proposta; pronta para desenvolvimento quando o contrato do passo
5 for aprovado · **Iniciativa:** R-01 · **Prioridade:** P1 (proposta).

**Como** quem monta relatório no banco (ERP, Forms, APEX),
**quero** passar as linhas e a definição das colunas e receber a tabela
paginada,
**para** não escrever à mão, em cada relatório, a conta de quando a linha não
cabe e o cabeçalho tem de se repetir.

### O sinal, e o que ele não diz

O tema mais frequente da medição de demanda é célula, linha e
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

E os limites:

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

**Estado:** concluída — homologada no APEX 24.2, com ORDS 24.4 e Oracle 19c
Autonomous Database, todos os cenários OK · **Iniciativa:** R-06 · **Tipo:**
validação, sem código novo.

**Como** quem usa a biblioteca dentro de uma aplicação APEX,
**quero** saber que os exemplos de integração da documentação funcionam numa
instância de verdade,
**para** não descobrir em produção o que um stub não reproduz.

### O que foi validado

| Cenário | O que confere |
|---|---|
| Download do PDF | O BLOB chega inteiro ao navegador |
| Visualização no navegador | `Content-Type` e `Content-Disposition: inline` |
| `APEX_MAIL` | O PDF sai como anexo e abre |
| Armazenamento | Gravar o BLOB em tabela e recuperar igual, byte a byte |
| Geração num processo APEX | O estado do package começa limpo e é limpo no fim |
| Sessões concorrentes | Dois usuários gerando ao mesmo tempo não misturam documentos |
| PDF protegido | O cifrado pela biblioteca abre num leitor independente com a senha |
| Requisições seguidas pelo ORDS | Duas requisições na mesma sessão do banco (mesmo `SID` e `SESSIONID`) não herdam documento, fonte nem estado uma da outra |

### Onde está

- O guia (`DOCUMENTATION.md`, integração com o Oracle APEX) diz que os
  exemplos foram homologados numa instância real; no CI eles continuam
  rodando contra *stubs*, sem APEX instalado.
- O ambiente e o resultado estão no `COMPATIBILITY.md`, seção 1.
- Os packages não ganharam dependência do APEX.

---

## HU-11 — Carimbo de status: Aprovado, Cancelado, Rascunho

**Estado:** **implementada** na branch de desenvolvimento, sem release;
homologada no Oracle 26ai (Oracle Free) e no 19c (Autonomous Database,
rodada do mantenedor em 18/12/2026: suíte completa do `run_tests.py`, sem
falha). API e decisões
aprovadas pelo mantenedor; versão 3.5.x (decidido), `@since 3.5.0` na
spec · **Iniciativa:** R-20 · **Prioridade:** P2
(proposta); pedido do mantenedor, não medido.

**Como** quem emite documento pelo banco (pedido, nota, contrato, relatório),
**quero** carimbar a página com o estado do documento — aprovado, cancelado,
rascunho —, com ângulo, cor e estilo de carimbo de borracha,
**para** que quem abre ou imprime veja o estado sem depender do sistema que o
emitiu, e um documento cancelado ou em rascunho não circule como se valesse.

### O que já existe, e o que falta

| Recurso | Onde | Limite para este uso |
|---|---|---|
| `AddWatermark` | PDF carregado | Só texto; ângulo só em múltiplos de 45°; sempre centralizado; sem borda nem linhas de apoio |
| `OverlayText` | PDF carregado | Uma linha de texto; sem borda, sem fundo |
| `CellRotated`, `WriteRotated` | Documento em geração | Só texto; sem opacidade |
| `/ExtGState` de opacidade (`ovl_gs_entrada`) | Caminho do overlay | Reaproveitável como está |

Falta o carimbo como **objeto**: moldura, título, linhas de apoio, ângulo
livre e desgaste, desenhados juntos, girados em torno do próprio centro, nos
dois caminhos — documento em geração e PDF carregado.

### Convenções de referência

- **Nomes.** A ISO 32000 lista os nomes padrão de carimbo (`/Approved`,
  `/NotApproved`, `/Draft`, `/Final`, `/Confidential`, `/Expired`,
  `/ForComment`…). "Void" (cancelado) aparece no conjunto comercial do
  Acrobat, não na tabela da norma.
- **Cor.** Verde para aprovado, vermelho para cancelado e reprovado, cinza ou
  azul para rascunho.
- **Aparência de carimbo de borracha.** Caixa alta em negrito, borda dupla com
  canto arredondado, linha de data e responsável, inclinação de 10° a 20°,
  opacidade de 0,8 a 0,9 para o conteúdo de baixo continuar legível, e falhas
  de tinta.

### Estilos

| Estilo | Uso típico | Desenho |
|---|---|---|
| `carimbo` | Aprovado, Pago, Conferido | Retângulo de canto arredondado com borda dupla; título; traço; linhas de apoio (data, usuário, motivo) |
| `selo` | Conferido, Recebido | Dois círculos externos e um interno; texto curvo em cima e embaixo; status no centro |
| `faixa` | Rascunho, Cópia, Sem validade | Texto grande na diagonal da página, opacidade baixa (0,15 a 0,2), um traço acima e outro abaixo |

E dois acessórios, combináveis com qualquer estilo:

- **`texture` (desgaste).** O carimbo é recortado por um caminho par-ímpar
  (`W*`) que exclui pequenos círculos e riscos — as falhas de tinta. Nada é
  apagado do conteúdo de baixo: o carimbo só deixa de ser pintado ali. As
  falhas vêm de um gerador com **semente fixa** (`seed`): o mesmo documento
  sai sempre com os mesmos bytes, condição para não quebrar o carimbo de
  integridade (HU-06) nem a comparação nos testes.
- **`strike` (riscado).** Um X de canto a canto da página, com a opacidade do
  carimbo — o "cancelado" que não se confunde com rasura.

Os quatro foram desenhados num protótipo com os mesmos operadores que o
pacote já emite (`q`/`cm`/`gs`/`re`/`c`/`BT`, recorte `W* n`), sobre o
relatório de `examples/carimbo.sql`: nenhum recurso novo de PDF é preciso.

### Definição da lógica

**Passo 1 — a geometria.** O tamanho da moldura sai da largura do título e
das linhas de apoio (`GetStringWidth` das fontes core) mais as margens
internas; a posição é a do **centro** do carimbo; o ângulo é livre, em graus,
positivo no sentido anti-horário. A matriz é
`q 1 0 0 1 cx cy cm cos sen -sen cos 0 0 cm`, e tudo é desenhado em torno da
origem.

**Passo 2 — a curva.** Canto arredondado e círculo usam Bézier cúbica com a
constante 0,5523 (quatro arcos por círculo). Texto curvo do selo: cada
caractere com o seu `Tm`, girado pela tangente do arco.

**Passo 3 — a opacidade.** Um `/ExtGState` por opacidade distinta (`/ca` e
`/CA`), o mesmo de `ovl_gs_entrada`. Opacidade 1 também ganha o seu, para não
herdar a de um desenho anterior.

**Passo 4 — os dois caminhos.**

- *Documento em geração:* desenha na página corrente, dentro de `q … Q`, e
  devolve fonte, cores e espessura como estavam.
- *PDF carregado:* entra como mais um item do overlay e é desenhado por
  `OutputModifiedPDF`, no objeto de conteúdo e no `/Resources` próprios da
  página — a mesma regra que já protege o `/Resources` compartilhado.

**Passo 5 — a ordem com o carimbo de integridade.** O status vem **antes**
do `StampPDF`. Status aplicado a um PDF já carimbado gera documento novo, e o
`VerifyStamp` do original continua valendo só para o original. Se a decisão
pendente sobre revisão incremental for aprovada, o cancelamento posterior vira
revisão e o `VerifyStamp` responde `LATER_REVISION` — que é o que se quer ver
num documento cancelado depois de emitido.

**Passo 6 — a API.** Proposta para aprovação; os nomes seguem o estilo da base
e podem mudar:

```
PROCEDURE StatusStamp(p_status  IN VARCHAR2,                 -- documento em geração,
                      p_options IN JSON_OBJECT_T DEFAULT NULL); -- página corrente
PROCEDURE AddStatusStamp(p_status  IN VARCHAR2,              -- PDF carregado
                         p_options IN JSON_OBJECT_T DEFAULT NULL); -- (LoadPDF antes)
```

`p_status` é um dos predefinidos — `APROVADO`, `REPROVADO`, `CANCELADO`,
`RASCUNHO`, `PAGO`, `CONFIDENCIAL`, `VENCIDO` —, que trazem cor, estilo e
texto em pt-BR e em inglês, ou `PERSONALIZADO`, que exige `text`.

| Opção | Padrão | Regra |
|---|---|---|
| `text` | o do status, no idioma de `language` | Até 30 caracteres, WinAnsi |
| `language` | `pt-BR` | `pt-BR` ou `en` |
| `style` | o do status | `carimbo`, `selo` ou `faixa` |
| `color` | o do status | Hexadecimal `RRGGBB` |
| `angle` | 12 (`faixa`: diagonal da página) | -90 a 90 |
| `border` | `dupla` | `simples`, `dupla` ou `tracejada` |
| `radius` | 8 pt | 0 dá canto reto |
| `opacity` | 0,85 (`faixa`: 0,18) | 0,0 a 1,0 |
| `lines` | nenhuma | Até 3 linhas de apoio (data, usuário, motivo) |
| `texture` | `false` (`CANCELADO`: `true`) | Com `seed`; sem `seed`, a semente é fixa |
| `strike` | `false` (`CANCELADO`: `true`) | X de canto a canto |
| `background` | `false` | Fundo branco semitransparente atrás do carimbo, para tabela densa |
| `position` | `centro` | `centro`, `topo-direita`, `topo-esquerda`, ou `{x, y}` em mm a partir do canto superior esquerdo, como no `StampPDF` |
| `pages` | página corrente / `ALL` | Só no PDF carregado; a mesma sintaxe do `AddWatermark` |

Cores dos predefinidos: verde `1E7B34` (aprovado, pago), vermelho `C62828`
(reprovado, cancelado, vencido), cinza `6B7280` (rascunho), azul `1F4E9C`
(confidencial).

### Escopo da primeira entrega

- Os três estilos, os dois acessórios e os dois caminhos.
- Fontes core (Helvetica-Bold no título, Helvetica nas linhas).
- **Fora:** anotação `/Stamp` interativa, imagem de carimbo (logotipo),
  fonte TrueType no carimbo, data dinâmica calculada pelo leitor.

### Decisões tomadas

- API e opções aprovadas como acima, com três acréscimos na implementação: os
  nomes em inglês dos status (`APPROVED`, `VOID`, `DRAFT`...) e das opções de
  valor (`stamp`, `double`, `top-right`...), os atalhos `base-direita` e
  `base-esquerda`, a borda `nenhuma` e a opção `size`.
- **Conteúdo da página**, não anotação `/Stamp`.
- **Status depois do `StampPDF`:** documento novo. O `VerifyStamp` do
  original continua valendo só para o original.
- Erros na faixa **-20910 a -20919** (-20919 reservado), registrada no
  `check_error_codes.py`.

### Critério de aceite

- [x] Os três estilos nos dois caminhos, com qualquer ângulo de -90 a 90
- [x] Moldura dimensionada pelo texto: título e linhas nunca saem da borda
- [x] Mesmo documento e mesma `seed`: bytes idênticos em duas execuções
- [x] `/Resources` compartilhado entre páginas não é contaminado
- [x] Estado gráfico devolvido como estava no documento em geração
- [x] `qpdf --check` limpo; o texto do status extraído pelo MuPDF
- [x] Régua de geometria: o centro e o retângulo envolvente do carimbo
      conferidos no PDF lido pelo MuPDF, com e sem rotação de página
- [x] Status antes do `StampPDF`: `VerifyStamp` responde `OK`
- [x] Exemplo executável no guia, em pt-BR e em inglês
- [x] Homologado no Oracle 19c: `run_tests.py --full` no Autonomous Database

### Cenários de teste essenciais

| Cenário | Resultado esperado |
|---|---|
| Ângulo 0, 12, -18, 45 e 90 | Moldura e texto giram juntos em torno do centro |
| Página com `/Rotate 90` | O carimbo sai na orientação de leitura, não na da página crua |
| Texto com acento (`CANCELADO — duplicidade`) | Sai correto em WinAnsi, como na HU-01 |
| Texto acima de 30 caracteres, cor inválida, ângulo ou opacidade fora da faixa | Recusado com erro da faixa |
| `PERSONALIZADO` sem `text` | Recusado com erro da faixa |
| `pages` fora do documento | Recusado com o erro de página do overlay |
| Carimbo e `AddWatermark` na mesma página | Cada um com a sua opacidade |
| `Reset` | Limpa o carimbo pendente do PDF carregado |

**Estimativa:** média. Os dois caminhos já existem; o trabalho novo é a
geometria (moldura, Bézier, texto curvo) e o recorte do desgaste.

### Onde está

- `StatusStamp` e `AddStatusStamp` em `src/PL_FPDF.pks`; no corpo, o bloco
  `sts_*` no fim de `src/PL_FPDF.pkb` (um só desenho para os dois caminhos) e
  o laço do carimbo no `OutputModifiedPDF`.
- Testes: `dev/tests/test_status_stamp.sql`; régua de geometria nas amostras
  `status` e `carimbo_status` de `dev/scripts/run_tests.py`.
- Exemplo: `examples/carimbo_status.sql`, imagem em
  `site/assets/exemplo-status.png`.
- Guia: seção 17 do `DOCUMENTATION.md` e do `DOCUMENTATION_EN.md`; erros no
  `TROUBLESHOOTING`.
- Defeitos achados no caminho, todos registrados como issue e corrigidos na branch:
  #24, #25, #26 e #27.

---

## HU-12 — Marcadores de PDF carregado sobrevivem à manipulação

**Estado:** aprovada, não implementada; decisões de desenho aprovadas pelo
mantenedor; versão 3.8.x (decidido) · **Iniciativa:** R-21 · **Prioridade:**
P2; origem: a medição da issue [#22](https://github.com/Maxwbh/pl_fpdf/issues/22), não demanda medida.

**Como** quem recebe um PDF pronto (manual, contrato, relatório de outro
sistema) e o manipula pelo banco,
**quero** que os marcadores do arquivo continuem no painel do leitor depois de
remover, extrair, dividir ou mesclar páginas,
**para** que o documento manipulado continue navegável como o original, sem
marcador que leve a página que não está mais lá.

### O que já existe, e o que falta

| Peça | Onde | Situação |
|---|---|---|
| Copiador de objetos (`pdf_assemble`) | `OutputModifiedPDF`, `MergePDFs`, `SplitPDF`, `ExtractPages` | Copia o fecho das páginas e do `/Info`; não lê o `/Outlines` |
| Filtro de destino por página (`pdf_link_fora`) | Links (issue #22) | Decide se um `/Dest` ou `/A /GoTo` aponta para página do resultado; reaproveitável |
| Conversão de text string | `/Info` (R-18) | Não é preciso aqui: o `/Title` do marcador é copiado byte a byte |
| Escritor de `/Outlines` | Documento gerado (R-04, HU-03B) | Ainda não existe |

Hoje os marcadores **não são levados** em nenhuma das quatro operações; o
resultado sai sem eles, e isso está escrito na seção 14 do
`DOCUMENTATION.md`. Não há destino pendurado: a falta é de recurso, não
defeito.

### Escopo

- As quatro operações: `OutputModifiedPDF` (com `RemovePage`),
  `ExtractPages`, `SplitPDF`, `MergePDFs`.
- Item cujo destino é página do resultado: fica, apontando para a mesma
  página no novo arquivo.
- Item cujo destino ficou de fora: sai, sem quebrar a árvore dos outros.
- Item sem destino de página (`/URI`, `/GoToR`, `/Launch`, sem ação): fica.

Fora: escrever marcador novo sobre PDF carregado (isso é R-04 mais R-11),
editar título, reordenar.

### Definição técnica

1. **Leitura.** Do catálogo da origem, `/Outlines` → `/First`; percorre
   `/First` e `/Next` em profundidade, com pilha explícita (sem recursão) e
   conjunto de visitados: PDF malformado com ciclo não pode travar a sessão.
   Limite de itens e de profundidade, com erro próprio ao estourar.
2. **Destino.** O mesmo critério do `pdf_link_fora`: `/Dest` ou `/A /GoTo
   /D`; matriz cuja primeira referência é uma página selecionada → fica;
   página fora → sai. Destino por nome: resolvido pelo `/Dests` do catálogo
   ou pela árvore `/Names /Dests` e gravado como matriz de página; nome que
   não resolve, ou resolve para página fora, sai.
3. **Reescrita, não cópia.** Os objetos de marcador são **escritos de novo**,
   não copiados: `/Parent`, `/Prev`, `/Next`, `/First`, `/Last` e `/Count`
   mudam quando um irmão sai. Do original se copiam `/Title` (bytes como
   estão), `/C`, `/F` e a ação ou o destino, com a referência de página
   trocada pelo número novo. O sinal do `/Count` (aberto ou fechado) segue o
   do original; o valor é recontado.
4. **Item que sai e tem filhos.** Se algum descendente fica, o item fica
   como grupo **sem destino**: mesmo título, sem `/Dest` nem `/A`; o clique
   não leva a lugar nenhum. Sem descendente que fique, sai inteiro.
5. **Catálogo.** Ganha `/Outlines` só se sobrou ao menos um item; o
   `/PageMode /UseOutlines` da origem vai junto nesse caso, e só nele.
6. **Mesclar.** Um grupo de primeiro nível por documento de origem, sem
   destino próprio, com título do `/Title` do `/Info` da origem (bytes como
   estão) ou, sem ele, "Documento N" (N na ordem da lista); a árvore da
   origem fica embaixo. Origem sem marcadores ganha o grupo só com o título,
   apontando para a primeira página dela. **Dividir.** Cada parte leva a
   árvore filtrada pelas próprias páginas.
7. **Referência primeiro.** A regra entra antes na `pdfmerge_reference`, com o
   `get_toc` do MuPDF como leitor independente no `validate.py`; o PL/SQL
   repete o que a referência mede.

**Relação com outras iniciativas.** R-04 escreve marcadores no documento
**gerado**; esta história leva adiante os de um documento **carregado**. Uma
não bloqueia a outra; se R-04 vier antes, o escritor da árvore é o mesmo.
O item de marcador traz dicionário aninhado em `/A`, o caso que a leitura
de chave homônima errava; ela foi corrigida na issue #16, então a leitura
que esta história precisa já existe.

### Decisões tomadas

| Decisão | Escolha |
|---|---|
| Item que sai, mas tem filho que fica | Fica como grupo sem destino |
| Destino por nome no marcador | Resolvido pelo `/Dests` ou `/Names /Dests` e gravado como matriz de página |
| Árvore na mescla | Um grupo de primeiro nível por documento, título do `/Title` da origem ou "Documento N" |
| Versão | 3.8.x |

### Critério de aceite

- [ ] Nas quatro operações, todo marcador do resultado aponta para página do
      resultado, e todo marcador da origem cujo destino ficou está lá, com o
      mesmo título e a mesma ordem
- [ ] `/Count` e os encadeamentos conferem em todos os níveis (o `get_toc`
      do MuPDF lê a mesma árvore que a referência escreve)
- [ ] Origem sem marcadores: nada de `/Outlines` no resultado
- [ ] Ciclo em `/Next` ou `/First`: erro próprio, sem laço infinito
- [ ] Título acentuado (UTF-16BE e PDFDocEncoding) sai byte a byte igual
- [ ] Suíte completa passa no 19c e no 26ai

### Cenários de teste

1. Três níveis, `RemovePage` de uma página com marcador de primeiro nível:
   o item sai, os irmãos se religam.
2. `ExtractPages` de um intervalo: só os itens do intervalo, na ordem.
3. `SplitPDF` em duas partes: cada parte com a sua subárvore.
4. `MergePDFs` de dois arquivos com marcadores e um sem: três grupos de
   primeiro nível; o terceiro só com o título, apontando para a primeira
   página dele; um dos três sem `/Title`, chamado "Documento N".
5. Item pai removido, filho mantido: o pai fica como grupo sem destino.
6. Marcador com destino por nome, no `/Dests` e na árvore `/Names`: vira
   matriz de página; nome inexistente: o item sai.
7. Marcador `/URI`: fica.
8. PDF montado à mão com ciclo em `/Next`: erro, sem travar.

**Estimativa:** média; 4 a 5 dias com a referência, contando a resolução de
nome e o grupo por documento na mescla.

---

## Defeitos registrados como issue

HU-09 e HU-10 eram defeitos e saíram daqui; os números não são reaproveitados.
Cada issue traz o defeito, como reproduzir e o critério de aceite.

| Issue | Defeito | Situação | Origem |
|---|---|---|---|
| [#16](https://github.com/Maxwbh/pl_fpdf/issues/16) | `pdf_dict_value` lê a chave em qualquer nível do dicionário | **corrigido** na branch, sem release: leitura pelas entradas de topo no copiador, no `LoadPDF` e no `/Encrypt`; amostras `homonimos_*` do `run_tests.py`, `validate.py` da `pdfxref_reference` e da `pdfmerge_reference` | ex-HU-10, R-19 |
| [#17](https://github.com/Maxwbh/pl_fpdf/issues/17) | `ExtractPages` perde o `/CropBox` herdado com `/BoxColorInfo` | **corrigido** na branch com a #16; amostra `homonimos_xref` | ex-HU-10, R-19 |
| [#18](https://github.com/Maxwbh/pl_fpdf/issues/18) | `DecryptPDF` recusa `/Encrypt` direto no trailer (ORA-20861) | **corrigido** na branch, sem release: `/Encrypt` lido do trailer que vale, direto ou em objeto, com strings hexadecimais ou literais binárias; amostras `alheio_*` do `run_tests.py` | ex-HU-10, R-19 |
| [#19](https://github.com/Maxwbh/pl_fpdf/issues/19) | metadados com acento gravados em UTF-8 cru no `/Info`: texto errado e xref deslocada | **corrigido** na branch, sem release; teste em `test_metadados_config.sql` | ex-HU-09, R-18 |
| [#20](https://github.com/Maxwbh/pl_fpdf/issues/20) | OpenType CFF gravada como `/FontFile2` | confirmado (o Poppler acusa a divergência) e **corrigido** na branch, sem release: recusa com `ORA-20212`; OpenType CFF real do `ttf_reference/gerar.py` em `test_fontes_truetype.sql` | HU-02 |
| [#21](https://github.com/Maxwbh/pl_fpdf/issues/21) | `fsType` da `OS/2` ignorado | **corrigido** na branch, sem release: recusa com `ORA-20213`; nove valores de `fsType` em `test_fontes_truetype.sql` | HU-02 |
| [#22](https://github.com/Maxwbh/pl_fpdf/issues/22) | links e marcadores de PDF carregado podem ficar pendurados | medido e **corrigido** na branch: links saem, marcadores documentados como não levados; referência `pdfmerge_reference` e `test_mesclar_dividir.sql` | HU-03 |
| [#23](https://github.com/Maxwbh/pl_fpdf/issues/23) | referência do carimbo reporta dependência ausente como -20903 | **corrigido** na branch; CT-13 do `validate.py` da referência | HU-06 |
| [#24](https://github.com/Maxwbh/pl_fpdf/issues/24) | `/Resources` com chave repetida ao modificar de novo um PDF já modificado | **corrigido** na branch, sem release; teste em `test_status_stamp.sql` | HU-11 |
| [#25](https://github.com/Maxwbh/pl_fpdf/issues/25) | `OutputModifiedPDF` lê toda página como Letter (`TO_NUMBER` com `'TM9'`) | **corrigido** na branch, sem release; régua na amostra `status` | HU-11 |
| [#26](https://github.com/Maxwbh/pl_fpdf/issues/26) | `LoadPDF` não descarta os pedidos pendentes do PDF anterior | **corrigido** na branch, sem release; teste em `test_saida_modificada.sql`; registrado no `MIGRATION.md` | HU-11 |
| [#27](https://github.com/Maxwbh/pl_fpdf/issues/27) | `OutputModifiedPDF` descarta o `/Info` do documento carregado | **corrigido** na branch, sem release; testes em `test_saida_modificada.sql` e `test_mesclar_dividir.sql`; Split e Extract levam o da origem, Merge o do primeiro | HU-11 |
| [#28](https://github.com/Maxwbh/pl_fpdf/issues/28) | `GetPageInfo` e `RotatePage` não seguem a árvore de páginas nem a herança de `/Rotate`; `GetPageInfo` antes do `OutputModifiedPDF` desgira a página | **corrigido** na branch, sem release: a tabela de páginas vem do `pdf_walk_pages`; amostras `rotacao_herdada` e `arvore_aninhada` do `run_tests.py`; registrado no `MIGRATION.md` | #16 |

As correções acima que mexem no package (#16 a #22 e #24 a #28) passaram no
Oracle 19c (Autonomous Database) e no 26ai: no 19c, `run_tests.py --full` nas
rodadas do mantenedor de 18/12/2026 e, para #20 e #21, de 30/12/2026 (503
verificações), sem falha.
