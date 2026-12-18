# PL_FPDF

<p align="center">
  <img src="https://img.shields.io/badge/versão-3.4.0-blue.svg" alt="Versão 3.4.0">
  <img src="https://img.shields.io/badge/oracle-19c%2B-red.svg" alt="Oracle">
  <a href="LICENSE"><img src="https://img.shields.io/badge/licença-MIT-green.svg" alt="Licença"></a>
  <img src="https://img.shields.io/badge/segurança-AES--256-brightgreen.svg" alt="Segurança">
  <a href="https://github.com/Maxwbh/pl_fpdf/actions/workflows/ci.yml"><img src="https://github.com/Maxwbh/pl_fpdf/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="https://github.com/Maxwbh/pl_fpdf/releases"><img src="https://img.shields.io/github/v/release/Maxwbh/pl_fpdf?label=release" alt="Release"></a>
  <a href="https://github.com/Maxwbh/pl_fpdf/stargazers"><img src="https://img.shields.io/github/stars/Maxwbh/pl_fpdf?style=social" alt="Stars"></a>
</p>

<p align="center">
  <b>Biblioteca 100% PL/SQL para Geração e Manipulação de PDF direto no Oracle Database</b>
</p>

<p align="center">
  <a href="#por-que-pl_fpdf">Por que usar</a> •
  <a href="#instalação">Instalação</a> •
  <a href="#início-rápido">Início Rápido</a> •
  <a href="#recursos">Recursos</a> •
  <a href="#documentação">Docs</a> •
  <a href="README_EN.md">🇺🇸 English</a>
</p>

> **3.4.0: acento certo, TrueType embutida e Oracle 26ai.** A suíte inteira
> passou no **19c** e no **26ai** (23.26). No 26ai, use a 3.4.0: a 3.3.0 não
> funciona lá. O que muda para quem já usa está no
> [guia de migração](docs/MIGRATION.md).

Uma biblioteca de PDF que roda **dentro do Oracle Database**: dois packages
PL/SQL, sem Java, sem serviço externo, sem objeto de banco além deles. Gera e
também **manipula** — carrega, mescla, divide, marca d'água e **protege com
senha e criptografia AES-256**.

A superfície pública está inteira em
[`docs/API_REFERENCE.md`](docs/API_REFERENCE.md), e é
mantida por [@Maxwbh](https://github.com/Maxwbh) desde 2019: manipulação de PDF
(v3.0), leitura de PDF 1.5+ com xref em stream e object streams,
AES-256/AES-128/RC4, QR Code e códigos de barras, DEFLATE e INFLATE escritos em
PL/SQL, UTF-8/TrueType e Oracle 19c e 26ai.

> **Linhagem.** A base de geração descende do porte PL/SQL de
> [Pierre-Gilles Levallois](https://github.com/Pilooz), que trouxe para o Oracle
> a [FPDF](http://www.fpdf.org/) de Olivier Plathey. Daí vem a API que talvez
> você já conheça — `Cell`, `AddPage`, `SetFont`, `MultiCell`. Sobre ela, este
> projeto acrescentou APIs novas sem remover nenhuma das originais. Os
> créditos completos estão no fim desta página.

---

## Por que PL_FPDF?

Gere e manipule PDFs **diretamente dentro do Oracle Database** — sem Java, sem serviços externos, sem middleware, sem sair do banco.

| Necessidade | Como o PL_FPDF resolve |
|-------------|-------------------------|
| Relatórios gerados pelo Oracle (boletos, notas, contratos) | PL/SQL puro — roda dentro do próprio banco, sem servidor de aplicação |
| Modificar PDFs existentes | Carregar, rotacionar, marcar d'água, mesclar, dividir — tudo em PL/SQL |
| Proteger documentos sensíveis | Criptografia AES-256, AES-128 ou RC4, com senha de usuário/proprietário e permissões |
| Provar que o arquivo não mudou | Carimbo de integridade: SHA-256 ou HMAC-SHA256 numa revisão incremental, conferido byte a byte por `VerifyStamp` |
| Mostrar o estado do documento | Carimbo de status — aprovado, pago, cancelado, rascunho — na geração ou sobre um PDF já emitido |
| Zero dependências externas | Sem OWA, sem OrdImage, sem Java Stored Procedures, sem libs de terceiros |
| Deploy simples | Dois packages, sem objetos de banco: `PL_FPDF_UTIL` e `PL_FPDF` |
| Mercado brasileiro | Extensão opcional, instalada à parte, para **PIX** (QR Code EMV) e **Boleto Bancário** (FEBRABAN) — sem homologação bancária |

**Quando faz sentido usar:** ERPs e sistemas legados 100% PL/SQL, ambientes Oracle EBS/Forms sem camada Java, geração de relatório fiscal/contábil direto de trigger ou job, ou qualquer cenário onde instalar uma lib externa (iText, wkhtmltopdf, etc.) não é viável.

---

## Instalação

**Um arquivo, sem clonar nada.** Qual arquivo depende do que você quer:

| Para | Baixe |
|------|-------|
| **Produção** — a versão estável, 3.4.0, em 19c e 26ai | o [`pl_fpdf_install.sql` do release v3.4.0](https://github.com/Maxwbh/pl_fpdf/releases/download/v3.4.0/pl_fpdf_install.sql) |
| **Acompanhar o desenvolvimento** | o [`dist/` da `master`](https://raw.githubusercontent.com/Maxwbh/pl_fpdf/master/dist/pl_fpdf_install.sql) |
| **Exatamente o que esta página descreve** | o [`dist/pl_fpdf_install.sql`](dist/pl_fpdf_install.sql) da branch que você está vendo — o link segue a branch |

Para um chamado de mudança, fixe a versão: cada release tem URL própria e o
`SHA256.txt` ao lado. A `master` muda a cada merge.
Abra na SQL Window do PL/SQL Developer (F8) — ou rode com
`@pl_fpdf_install.sql` no SQL\*Plus / SQLcl — e pronto. Ele traz os dois
packages já na ordem certa, e é só SQL: nenhum comando de ferramenta, nada de
tabela, sequência ou diretório para criar antes.

```sql
-- Se preferir instalar a partir do clone, o utilitário vem PRIMEIRO:
-- o PL_FPDF chama o PL_FPDF_UTIL, e a ordem inversa deixa o primeiro inválido.
@src/PL_FPDF_UTIL.pks
@src/PL_FPDF_UTIL.pkb
@src/PL_FPDF.pks
@src/PL_FPDF.pkb

-- Verificar instalação (a versão sai na aba Output; no SQL*Plus, ligue antes
-- o SET SERVEROUTPUT ON). Constante de package não se lê em SELECT: o
-- SELECT PL_FPDF.co_version FROM DUAL dá ORA-06553 PLS-221
BEGIN
  DBMS_OUTPUT.PUT_LINE(PL_FPDF.co_version);  -- 3.4.0
END;
/
```

**Requisitos:** Oracle 19c+, e `CREATE PROCEDURE` no schema onde os packages
vão morar. Nada além disso — em particular, **não** é preciso
`GRANT EXECUTE ON SYS.DBMS_CRYPTO`.

A 3.4.0 passa a suíte inteira no 19c e no 26ai; o que foi medido em cada
versão do Oracle e de charset está em [Compatibilidade](docs/COMPATIBILITY.md).
Conferir a instalação, dar acesso a outros schemas, atualizar e desinstalar:
[Instalação](docs/INSTALLATION.md).

**Sem dependências externas, nem para criptografia.** `EncryptPDF`/`DecryptPDF` usam MD5 e SHA via `STANDARD_HASH` (função SQL nativa); o RC4 e o AES são implementados no próprio package.

---

## Início Rápido

<!-- exemplo-ilustrativo: grava numa tabela do usuário (documentos) -->
```sql
DECLARE
  l_pdf BLOB;
BEGIN
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.AddPage();
  PL_FPDF.SetFont('Arial', 'B', 16);
  PL_FPDF.Cell(0, 10, 'Olá, Mundo!', '0', 1, 'C');

  l_pdf := PL_FPDF.OutputBlob();          -- o PDF, em memória

  -- E agora é seu: grave, envie, devolva.
  INSERT INTO documentos (nome, pdf) VALUES ('ola.pdf', l_pdf);
  -- ou PL_FPDF.OutputFile('ola.pdf', 'PDF_DIR');   direto num DIRECTORY
  -- ou entregue ao navegador — veja "Entregar o PDF a um navegador"
  --    em docs/DOCUMENTATION.md
END;
```

**Arial mapeia para Helvetica**, como no FPDF: são o mesmo desenho para a
biblioteca. Os exemplos usam os dois nomes; escolha um e siga com ele.

### Exemplo em destaque: o layout de um boleto, inteiro em PL/SQL

<p align="center">
  <img src="site/assets/exemplo-boleto.png" alt="Boleto bancário gerado pelo PL_FPDF: duas vias, grade de campos e código de barras ITF" width="640">
</p>

<p align="center"><sub>
  Saída real do <code>examples/boleto.sql</code>, gerada dentro do Oracle e conferida
  aqui: o zxing lê os 44 dígitos do código de barras no PDF renderizado.
</sub></p>

Documento fácil é folha com um título. O que mostra do que a biblioteca é capaz é
o **layout de um boleto bancário** — e ele sai inteiro do banco, sem imagem nenhuma:

| Item | Detalhe |
|---|---|
| Página | A4 retrato, com a ficha de compensação de **177 mm** centralizada |
| Fontes | três variantes de Helvetica (normal, negrito, itálico) em quatro corpos |
| Grade | **50 caixas** posicionadas ao milímetro, em duas vias, com linha de corte |
| Alinhamento | coluna de valores de 40 mm, com o dinheiro **alinhado à direita** |
| Código de barras | **ITF de 44 dígitos** — o do boleto, que um leitor de banco lê |
| Imagens | **nenhuma**: logotipo, réguas e barras são desenho vetorial |

> **O PL_FPDF desenha; ele não calcula cobrança.** Os 44 dígitos do código de
> barras e a linha digitável chegam **prontos**, como qualquer outro dado que
> você passa. Montá-los a partir de banco, vencimento, valor e campo livre —
> dígito verificador, fator de vencimento, as regras de cada banco — é assunto
> de um projeto de cobrança, não de uma biblioteca de PDF.

```sql
-- uma caixa do boleto: rótulo miúdo em cima, valor embaixo.
-- A Cell já tem margem interna de 1 mm dos dois lados, então a largura
-- passada é a da caixa inteira — o alinhado à direita encosta a 1 mm da borda.
PROCEDURE campo(px NUMBER, py NUMBER, pw NUMBER, ph NUMBER,
                protulo VARCHAR2, pvalor VARCHAR2 DEFAULT NULL,
                pneg BOOLEAN DEFAULT FALSE, palin VARCHAR2 DEFAULT 'L') IS
BEGIN
  PL_FPDF.Rect(px, py, pw, ph, 'D');
  PL_FPDF.SetFont('Arial', '', 6);
  PL_FPDF.SetXY(px, py + 0.7);
  PL_FPDF.Cell(pw, 2.4, protulo, '0', 0, 'L');
  IF pvalor IS NOT NULL THEN
    PL_FPDF.SetFont('Arial', CASE WHEN pneg THEN 'B' END, 9);
    PL_FPDF.SetXY(px, py + 3.2);
    PL_FPDF.Cell(pw, 3.4, pvalor, '0', 0, palin);
  END IF;
END campo;

-- ...e o código de barras do boleto, 103 x 13 mm como manda a FEBRABAN
PL_FPDF.AddBarcode(16.5, 233, 103, 13,
                   '34197167700000150001090000012323073123451000',
                   'ITF', FALSE);
```

📄 **[Exemplo completo e pronto para rodar: `examples/boleto.sql`](examples/boleto.sql)**
— abra na SQL Window e execute.

O mesmo vale para qualquer formulário de grade fechada: nota fiscal, guia de
recolhimento, contrato com campos, ficha cadastral. O que o exemplo mostra é
**posicionamento ao milímetro** com as ferramentas da própria biblioteca.

### E o irmão colorido: um ingresso de evento

<p align="center">
  <img src="site/assets/exemplo-ticket.png" alt="Ingresso de evento gerado pelo PL_FPDF: cabeçalho colorido, QR Code, código de barras e painéis" width="560">
</p>

<p align="center"><sub>
  Saída real do <code>examples/ticket.sql</code>, gerada dentro do Oracle e
  conferida aqui: o zxing lê o QR e o Code 39, e os dois dizem o mesmo código.
</sub></p>

O boleto prova grade. O [`examples/ticket.sql`](examples/ticket.sql) prova o
resto — e nenhum dos dois usa imagem:

| Item | Detalhe |
|---|---|
| Cor | faixa de cabeçalho preenchida, **texto branco sobre ela**, painéis cinza com miolo branco |
| Dois símbolos | **QR Code e Code 39 na mesma página**, dizendo o mesmo código |
| Multi-página | um ingresso por página, cada um com o seu participante e o seu código |
| Forma livre | o rabinho do balão de aviso, com `Poly` — nem tudo é retângulo |

```sql
-- painel colorido, e o título em branco por cima dele
PL_FPDF.SetFillColor(13, 25, 44);
PL_FPDF.Rect(12, 13.5, 186, 36, 'F');

PL_FPDF.SetTextColor(255, 255, 255);
PL_FPDF.SetFont('Arial', 'B', 17);
PL_FPDF.SetXY(16, 18);
PL_FPDF.Cell(178, 9, 'Orquestra Sinfônica - Concerto de Gala', '0', 0, 'L');

-- o mesmo código em duas simbologias, para leitura na portaria
PL_FPDF.AddQRCode(p_x => 156, p_y => 58, p_size => 32, p_data => l_codigo);
PL_FPDF.AddBarcode(45, 117, 120, 10, l_codigo, 'CODE39', FALSE);
```

### E a prova de que o PDF não mudou: o carimbo de integridade

<p align="center">
  <img src="site/assets/exemplo-carimbo.png" alt="Relatório de faturamento gerado pelo PL_FPDF, com tabela, indicadores, gráfico de barras e o carimbo de integridade com QR Code no rodapé" width="520">
</p>

<p align="center"><sub>
  Saída real do <code>examples/carimbo.sql</code>, gerada e carimbada dentro do
  Oracle e conferida aqui: a referência em Python confirma o carimbo com a
  chave, e o zxing lê no QR o SHA-256 do original.
</sub></p>

O [`examples/carimbo.sql`](examples/carimbo.sql) monta um relatório de uma
página (cabeçalho, indicadores, tabela de notas com total e gráfico por região)
e o carimba. `StampPDF` acrescenta ao fim de um PDF pronto uma revisão incremental com o
carimbo visível, sem mudar um byte do original. `VerifyStamp` gera a revisão de
novo e compara byte a byte: documento que não confere devolve `valid` falso e o
motivo, sem levantar erro.

| Item | Detalhe |
|---|---|
| Nível A | SHA-256 e tamanho do original: qualquer um recalcula, sem chave |
| Nível B | HMAC-SHA256 com chave de no mínimo 32 bytes; a chave nunca vai para o PDF |
| Layouts | `minimal` (uma linha), `compact` (quadro com título), `complete` (quatro linhas e QR Code, o da imagem), em `pt-BR` ou `en` |
| Limite | 50 MB por documento; no 19c, cerca de 4 s/MB no nível A e 8 s/MB no nível B |

```sql
-- carimba com chave (nível B), layout completo e QR apontando para a validação
l_carimbado := PL_FPDF.StampPDF(l_pdf,
  JSON_OBJECT_T('{"appearance": {"layout": "complete"},
                  "qr": {"enabled": true, "url": "https://emissor.exemplo/valida?h={hash}"}}'),
  l_chave);

-- confere: valid true/false e o motivo (OK, HASH_MISMATCH, STAMP_MODIFIED...)
l_res := PL_FPDF.VerifyStamp(l_carimbado, l_chave);
DBMS_OUTPUT.PUT_LINE(l_res.get_string('reason'));
```

### E o estado do documento: o carimbo de status

<p align="center">
  <img src="site/assets/exemplo-status.png" alt="Quatro páginas: pedido de compra com carimbo verde APROVADO, minuta com faixa diagonal RASCUNHO, laudo com selo circular CONFERIDO e nota de débito com carimbo vermelho CANCELADO e um X" width="560">
</p>

<p align="center"><sub>
  Saída real do <code>examples/carimbo_status.sql</code>: as três primeiras
  páginas carimbadas na geração, a quarta cancelada depois de emitida.
</sub></p>

`StatusStamp` desenha aprovado, pago, cancelado, rascunho ou confidencial na
página que está sendo gerada; `AddStatusStamp` faz o mesmo num PDF já emitido.
Estilos carimbo, selo circular e faixa diagonal, com cor, ângulo, linhas de
apoio e desgaste de tinta. Se o documento também leva o carimbo de
integridade, o status vem antes. O exemplo inteiro está em
[`examples/carimbo_status.sql`](examples/carimbo_status.sql).

```sql
PL_FPDF.StatusStamp('APROVADO', JSON_OBJECT_T(
  '{"position": "topo-direita", "lines": ["17/12/2026 14:32", "por Diretoria Financeira"]}'));
PL_FPDF.StatusStamp('RASCUNHO');   -- faixa diagonal cinza, quase transparente
```

---

Manipular PDFs existentes, mesclar, dividir, criptografar, QR Code, marca d'água e
todo o restante da API estão na documentação:

- 📖 **[Referência completa de uso](docs/DOCUMENTATION.md)** — todas as APIs, parâmetros e exemplos
- 🌐 **[Índice de utilização no site](https://maxwbh.github.io/pl_fpdf/api.html)** — versão navegável

---

## Recursos

- **Geração**: multi-página, texto/formas/imagens (PNG e JPEG; PNG com canal alfa ou entrelaçado só no overlay sobre PDF pronto), fontes TrueType com UTF-8, tabelas com auto-paginação
- **Códigos**: QR Code (TEXT, URL, PIX, VCARD, WIFI, EMAIL) e barras (CODE128, CODE39, EAN13, EAN8, ITF, ITF14 — o ITF cobre o código de barras de boleto)
- **Manipulação**: carregar PDF existente, rotacionar/remover páginas, marca d'água, overlays, merge e split — inclusive em PDF 1.5+, com xref em stream e object streams
- **Segurança**: AES-256, AES-128 e RC4 40/128 bits, senhas de usuário/proprietário, controle de permissões
- **Carimbo de integridade**: SHA-256 do original (nível A) ou HMAC-SHA256 com chave (nível B), numa revisão incremental que não muda um byte do original; a conferência gera a revisão de novo e compara byte a byte
- **Carimbo de status**: aprovado, pago, cancelado, rascunho, confidencial ou texto próprio, nos estilos carimbo, selo circular e faixa diagonal, com cor, ângulo e desgaste de tinta; na página em geração (`StatusStamp`) ou sobre um PDF carregado (`AddStatusStamp`)
- **Extensão BR** (opcional): [PIX e Boleto Bancário](extensions/brazilian-payments/README_PT_BR.md)
- **Arquitetura**: PL/SQL puro, package-only, Oracle 19c+, compilação nativa

A lista completa, com assinatura e exemplo de cada API, está na
[referência de uso](docs/DOCUMENTATION.md).

---

## Estrutura do Projeto

**Nove arquivos são tudo o que você precisa conhecer:** o instalador, os quatro
fontes e os quatro exemplos. O resto é ferramenta de quem mantém o projeto.

```
pl_fpdf/
│
│  ═══════════════ para quem usa a biblioteca ═══════════════
│
├── dist/
│   └── pl_fpdf_install.sql       # ← comece por aqui: baixe e execute
│                                 #   um arquivo, os dois packages na ordem
│                                 #   certa. Gerado de src/, só SQL
│
├── src/                          # os fontes, se preferir instalar do clone
│   ├── PL_FPDF_UTIL.pks          # ← utilitário: QR, barcode, deflate, cripto
│   ├── PL_FPDF_UTIL.pkb          #   INSTALE ESTE PRIMEIRO: o PL_FPDF o chama
│   ├── PL_FPDF.pks               # especificação — a referência da API sai daqui
│   └── PL_FPDF.pkb               # corpo
│
├── examples/                     # abra na SQL Window e execute
│   ├── boleto.sql                # boleto: grade de 50 caixas, ITF de 44 dígitos
│   ├── ticket.sql                # ingresso: cor, QR + Code 39, várias páginas
│   ├── carimbo.sql               # relatório com carimbo de integridade e QR
│   └── carimbo_status.sql        # aprovado, rascunho, selo e cancelado
│
├── docs/
│   ├── README.md                 # índice da documentação, PT e EN
│   ├── INSTALLATION.md           # instalar, conferir, atualizar, desinstalar
│   ├── COMPATIBILITY.md          # Oracle, charset e PDF: o que foi medido
│   ├── DOCUMENTATION.md          # referência de uso, com exemplo por API
│   ├── API_REFERENCE.md          # assinatura, parâmetros e erros (gerada)
│   ├── MIGRATION.md              # o que muda entre versões
│   ├── TROUBLESHOOTING.md        # problemas comuns, pelo sintoma
│   └── *_EN.md                   # cada um dos guias acima, em inglês
│
├── extensions/                   # opcional, instale só se usar
│   └── brazilian-payments/       # PIX (QR EMV) e Boleto (FEBRABAN)
│
├── README.md  README_EN.md  CHANGELOG.md  LICENSE
│
│  ═══════ daqui para baixo nada vai para o banco ═══════
│
├── dev/                          # o lado de quem mantém — veja CONTRIBUTING.md
│   ├── tests/                    # suíte, validações e diagnósticos
│   └── scripts/                  # runner, geradores e as referências em Python
│
├── site/                         # a página em maxwbh.github.io/pl_fpdf
└── CONTRIBUTING.md  SECURITY.md  CODE_OF_CONDUCT.md
```

Estes arquivos são **gerados** e não se editam à mão — o CI recusa qualquer um
deles desatualizado:

| Gerado | A partir de | Por |
|--------|-------------|-----|
| `dist/pl_fpdf_install.sql` | os quatro fontes de `src/` | `dev/scripts/build_release.py` |
| `dev/tests/run_all_tests.sql` | `dev/tests/test_*.sql` | `dev/scripts/build_run_all.py` |
| `docs/API_REFERENCE*.md` e as páginas de `site/` | o Javadoc de `src/*.pks` | `dev/scripts/gen_docs/generate.py` |
| o bloco de larguras das fontes em `src/PL_FPDF.pkb` | os AFM da Adobe | `dev/scripts/font_reference/gerar.py` |
| `docs/TRACEABILITY.md` | as specs, os testes e as amostras | `dev/scripts/gen_docs/rastreabilidade.py` |

---

## Limitações

O que a biblioteca **não** faz, para você não descobrir tarde:

| | |
|---|---|
| **Assinatura digital** | não há. Senha e AES-256 **protegem** o documento; assinar com certificado (PAdES, ICP-Brasil) é outra coisa e não está no escopo |
| **JavaScript no PDF** | não gera nem preserva |
| **Formulários (AcroForm)** | não preenche nem cria |
| **Estado por sessão** | o package guarda o documento em memória de sessão. Duas gerações simultâneas na **mesma** sessão se atropelam; use `Reset` entre documentos, e lembre que `ORA-04068` derruba o estado após recompilar |
| **Documento muito grande** | tudo é montado em memória e o custo é de CPU do banco. Milhares de páginas com imagem pesam; meça antes de prometer |
| **Imagem reprocessada** | PNG que exige refazer pixels tem teto de 4 megapixels e sai **sem compressão** |
| **Regra de negócio** | boleto, PIX e afins: a biblioteca **desenha**; calcular dígito, fator de vencimento ou payload é de um projeto de cobrança |

---

## Como é testado

O PDF é gerado num ambiente e conferido em outro. O
[`dev/scripts/run_tests.py`](dev/scripts/run_tests.py) instala os packages no
banco, roda a suíte PL/SQL e traz cada PDF gerado para fora do Oracle, onde ele
é aberto por leitores que não compartilham uma linha de código com o PL_FPDF.
Um teste que olhasse o PDF só pelo próprio package poderia concordar com o
próprio erro; aqui, se o banco escreve errado, o leitor externo lê errado e o
teste falha.

| Quem confere | O quê |
|---|---|
| [MuPDF](https://mupdf.com/) (`pymupdf`) | abre o arquivo sem aviso; confere páginas, texto extraído, caixas, rotação e metadados; com senha, a certa abre, a errada não, e o texto não aparece em claro nos bytes |
| [zxing-cpp](https://github.com/zxing-cpp/zxing-cpp) | lê o QR Code e os códigos de barras na página renderizada e compara com o conteúdo enviado |
| `qpdf --check` | a estrutura do PDF que recebeu o carimbo de integridade |
| Referências em Python (`dev/scripts/*_reference`) | o mesmo algoritmo, escrito à parte (carimbo, xref, mescla, cifra, DEFLATE): o banco tem de produzir os mesmos bytes, ou a mesma recusa |
| Exemplos da documentação | cada bloco PL/SQL executável dos guias roda no banco: o exemplo publicado é um exemplo que funciona |

O sentido inverso também é testado: PDFs montados por outros programas — o
MuPDF cifrando com RC4 e AES, a referência gerando árvore de páginas aninhada e
xref em stream — entram no banco, e o PL_FPDF tem de lê-los, decifrá-los e
manipulá-los.

**Dois bancos, a mesma rodada.** A suíte roda inteira no Oracle 19c
(Autonomous Database) e no 26ai. Em dezembro de 2026, na branch de
desenvolvimento, os dois terminaram sem falha: 492 verificações da suíte
PL/SQL, 41 PDFs gerados no banco e conferidos pelos leitores externos, e 111
cenários do carimbo iguais byte a byte à referência.

```
pip install -r dev/scripts/requirements.txt
python dev/scripts/run_tests.py --user MEU_USUARIO --dsn meu_banco --full
```

Para o Autonomous Database, aponte `TNS_ADMIN` (ou `--wallet`) para o
diretório do `tnsnames.ora`. As opções do runner e o que cada verificação do
CI pega estão em [docs/MANUTENCAO.md](docs/MANUTENCAO.md).

---

## Documentação

**Para quem usa a biblioteca** — falam só de gerar e manipular PDF:

O [índice da documentação](docs/README.md) lista tudo, em português e em
inglês, por tarefa.

| Documento | Descrição |
|-----------|-----------|
| [docs/INSTALLATION.md](docs/INSTALLATION.md) | Instalar, conferir, dar acesso a outros schemas, atualizar, desinstalar |
| [docs/DOCUMENTATION.md](docs/DOCUMENTATION.md) | Referência completa de uso: todas as APIs com exemplos, inclusive APEX |
| [docs/DOCUMENTATION_EN.md](docs/DOCUMENTATION_EN.md) | O mesmo guia em inglês |
| [docs/COMPATIBILITY.md](docs/COMPATIBILITY.md) | Versões do Oracle e charsets medidos, o PDF gerado e o lido |
| [docs/MIGRATION.md](docs/MIGRATION.md) | O que muda de uma versão para outra, da 0.9.4 à 3.4.0 |
| [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) | Problemas comuns, pela mensagem de erro ou pelo sintoma |
| [docs/API_REFERENCE.md](docs/API_REFERENCE.md) | Assinatura, parâmetros e erros de cada API |
| [docs/API_REFERENCE_EN.md](docs/API_REFERENCE_EN.md) | A mesma referência em inglês (gerada) |
| [Referência da API no site](https://maxwbh.github.io/pl_fpdf/reference.html) | A mesma referência, navegável |
| [Índice da API no site](https://maxwbh.github.io/pl_fpdf/api.html) | Índice por tarefa |
| [CHANGELOG.md](CHANGELOG.md) | Histórico de versões |

**Para quem mantém o código** — testes, CI e método de trabalho:

| Documento | Descrição |
|-----------|-----------|
| [docs/MANUTENCAO.md](docs/MANUTENCAO.md) | Como rodar os testes, o que cada verificação do CI pega, as referências validadas e o histórico técnico |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Planejamento: o que vem, em que ordem, por quê e com quais dependências |

---

## Como Contribuir

1. Faça um fork do repositório
2. Crie uma branch de feature (`git checkout -b feature/incrivel`)
3. Siga os [padrões de código](CONTRIBUTING.md)
4. Adicione testes
5. Envie um Pull Request

Veja [CONTRIBUTING.md](CONTRIBUTING.md) para detalhes. Dúvidas de uso? Use as [Discussions](https://github.com/Maxwbh/pl_fpdf/discussions); bugs, abra uma [Issue](https://github.com/Maxwbh/pl_fpdf/issues/new/choose).

---

## 🙏 Agradecimentos

Este projeto só existe porque outros o tornaram possível, e é justo nomeá-los:

- **[Olivier Plathey](http://www.fpdf.org/)**, autor do **FPDF** original em PHP — a
  biblioteca que definiu, há mais de duas décadas, o jeito simples e direto de gerar
  PDF por código e inspirou portes em dezenas de linguagens.
- **[Pierre-Gilles Levallois](https://github.com/Pilooz)** ([Pilooz/pl_fpdf](https://github.com/Pilooz/pl_fpdf)),
  que teve a visão pioneira de trazer o FPDF para dentro do Oracle Database, criando o
  porte PL/SQL sobre o qual todo este trabalho se apoia.
- **Anton Scheffer** e os demais contribuidores do porte original, cujo código e ideias
  seguem vivos em cada release.

A este alicerce, este projeto acrescentou a modernização para Oracle 19c/23c e as
versões 2.x/3.x — mas a fundação é de vocês. **Muito obrigado.**

---

## Créditos

- **FPDF (PHP):** [Olivier PLATHEY](http://www.fpdf.org/)
- **Port PL/SQL original:** [Pierre-Gilles Levallois](https://github.com/Pilooz) ([Pilooz/pl_fpdf](https://github.com/Pilooz/pl_fpdf)), Anton Scheffer
- **Modernização e v2.x/v3.x:** Maxwell da Silva Oliveira ([@Maxwbh](https://github.com/Maxwbh))
- **Apoio:** [M&S do Brasil](https://msbrasil.inf.br)

---

## Licença

**MIT.** O arquivo [LICENSE](LICENSE) é a licença desta biblioteca: use,
modifique, distribua e embarque em produto comercial, mantendo o aviso de
copyright.

A base de geração descende de um porte PL/SQL de 2017; os créditos de linhagem
estão logo acima.

A licença MIT cobre o código. O nome e a marca **M&S do Brasil**, inclusive a
assinatura no rodapé, pertencem à M&S do Brasil LTDA e não fazem parte dela.

---

## Apoio

O PL_FPDF é um fork do porte PL/SQL de Pierre-Gilles Levallois, mantido por
**Maxwell da Silva Oliveira** ([@Maxwbh](https://github.com/Maxwbh)) com apoio da
**M&S do Brasil** — engenharia de software para sistemas que não podem parar,
especializada em Oracle: APEX, PL/SQL, ORDS, Forms e Reports. É esse apoio que dá
tempo e estrutura para novas versões, correções, documentação e suporte à
comunidade, com o projeto **gratuito e aberto (MIT)** para todos.

Consultoria, evolução sob demanda ou suporte em Oracle e PL/SQL:
[msbrasil.inf.br](https://msbrasil.inf.br) ·
[contato@msbrasil.inf.br](mailto:contato@msbrasil.inf.br)

<p align="center">
  <a href="https://msbrasil.inf.br">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="docs/assets/marca/ms-assinatura-horizontal-fundo-escuro.svg">
      <img src="docs/assets/marca/ms-assinatura-horizontal-fundo-claro.svg" height="36" alt="M&amp;S do Brasil">
    </picture>
  </a>
  <br><br>
  <sub>com apoio da M&amp;S do Brasil</sub>
</p>

---

<p align="center">
  ⭐ <a href="https://github.com/Maxwbh/pl_fpdf/stargazers"><b>Deixe uma estrela</b></a> se este projeto te ajudou —
  isso aumenta a visibilidade dele para outros devs Oracle •
  <a href="https://github.com/Maxwbh/pl_fpdf/issues">Reportar Issue</a> •
  <a href="mailto:maxwbh@gmail.com">Contato</a>
</p>
