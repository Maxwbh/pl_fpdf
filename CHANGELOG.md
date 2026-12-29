# Changelog

All notable changes to PL_FPDF will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [Não lançado]

### Adicionado
- **Carimbo de integridade** (HU-06): `StampPDF`, `GetStampInfo` e `VerifyStamp`. O carimbo visível vai numa revisão incremental, sem mudar um byte do original
  - Nível A: SHA-256 e tamanho do original, que qualquer um recalcula. Nível B: HMAC-SHA256 com chave de no mínimo 32 bytes, que nunca vai para o PDF
  - Layouts `minimal`, `compact` e `complete` (este com QR Code e URL de validação com o hash), em `pt-BR` ou `en`
  - `VerifyStamp` gera a revisão de novo e compara byte a byte; documento que não confere devolve `valid` falso e um de 12 motivos, sem levantar erro
  - Limite de 50 MB por documento; erros na faixa `ORA-20900` a `ORA-20909`. SHA-256 e HMAC em PL/SQL, sem `DBMS_CRYPTO`
- Exemplo `examples/carimbo.sql`: relatório de uma página carimbado no nível B e conferido
- **Carimbo de status** (HU-11): `StatusStamp`, no documento em geração, e `AddStatusStamp`, sobre um PDF carregado. Desenhado no conteúdo da página, não como anotação
  - Status prontos em português e inglês: `APROVADO`/`APPROVED`, `PAGO`/`PAID`, `REPROVADO`/`REJECTED`, `CANCELADO`/`VOID`, `VENCIDO`/`EXPIRED`, `RASCUNHO`/`DRAFT`, `CONFIDENCIAL`/`CONFIDENTIAL` e `PERSONALIZADO`/`CUSTOM`
  - Estilos carimbo, selo circular (texto curvo) e faixa diagonal; cor, ângulo, moldura, cantos, opacidade, tamanho, até 3 linhas, desgaste de tinta determinístico e X de cancelado
  - Posição por atalho de canto (12 mm da caixa já inclinada) ou pelo centro em mm; em página com `/Rotate`, sai de pé na orientação de leitura
  - Erros na faixa `ORA-20910` a `ORA-20918`
- Exemplo `examples/carimbo_status.sql`: pedido aprovado, minuta em rascunho, laudo conferido e nota cancelada depois de emitida

> Homologado no Oracle 19c (Autonomous Database) e no 26ai com a suíte completa do `run_tests.py`: o carimbo de integridade, com saída idêntica byte a byte à da referência em Python em 111 cenários; o carimbo de status; e as correções abaixo.

### Alterado — incompatível
- `AddTTFFont` e `LoadTTFFromFile` passam a levantar erro com fonte que antes aceitavam: a OpenType com contornos CFF (`ORA-20212`, [#20](https://github.com/Maxwbh/pl_fpdf/issues/20)) e a de licença restrita ou só bitmap no `fsType` da `OS/2` (`ORA-20213`, [#21](https://github.com/Maxwbh/pl_fpdf/issues/21)). Versão menor pela política de compatibilidade: embutir contra a licença conta como resultado errado. O que fazer está no `MIGRATION.md`

### Corrigido
- Título, autor, assunto, palavras-chave e criador com acento iam para o `/Info` no charset do banco: o leitor mostrava `Ã³` no lugar de `ó`, e cada acento deslocava em um byte a xref, a ponto de o `StampPDF` recusar o próprio PDF. Texto com caractere fora do ASCII sai em UTF-16BE com BOM; texto só ASCII não muda ([#19](https://github.com/Maxwbh/pl_fpdf/issues/19))
- A URI de um `Link` com acento sai com `%XX` dos bytes UTF-8, e não mais crua
- Modificar de novo um PDF já modificado (marca d'água ou overlay sobre a saída de outro `OutputModifiedPDF`) gerava chave repetida nos dicionários do `/Resources` da página (`/GSwm030` duas vezes no `/ExtGState`, por exemplo); as chaves que já existem não são mais acrescentadas ([#24](https://github.com/Maxwbh/pl_fpdf/issues/24))
- O `OutputModifiedPDF` lia toda página como Letter (612 × 792): o `TO_NUMBER` com `'TM9'` sempre falhava, e a marca d'água numa página A4 saía 8,4 pt à direita e 25 pt abaixo do centro ([#25](https://github.com/Maxwbh/pl_fpdf/issues/25))
- O `OutputModifiedPDF` descartava o `/Info` do documento carregado: título, autor, assunto e datas sumiam de todo PDF modificado. Agora o original é mantido, também nas partes do `SplitPDF` e no `ExtractPages`; o `MergePDFs` leva o `/Info` do primeiro documento da lista ([#27](https://github.com/Maxwbh/pl_fpdf/issues/27))
- Link interno para página que ficou fora do resultado (`RemovePage`, `ExtractPages`, `SplitPDF`) continuava na página, apontando para uma cópia órfã da página de destino, e trazia junto a árvore de páginas antiga: `ExtractPages('1')` de um PDF de 3 páginas levava os 3 objetos de página. Agora o link sai, e nenhuma página fora da seleção entra no arquivo; link por nome também sai, porque o resultado não leva os destinos nomeados. Marcadores continuam não sendo levados, agora documentado ([#22](https://github.com/Maxwbh/pl_fpdf/issues/22))
- O `LoadPDF` não descartava o que fora pedido sobre o PDF anterior: o documento seguinte saía com a marca d'água, os overlays, o carimbo de status e as páginas removidas e giradas do outro. Agora carregar descarta os pedidos que ainda não saíram e o indicador de modificado; quem pedia antes do `LoadPDF` deve pedir depois (ver `MIGRATION.md`) ([#26](https://github.com/Maxwbh/pl_fpdf/issues/26))
- A leitura de PDF carregado pegava a chave de um dicionário em qualquer nível: a homônima de um dicionário aninhado valia no lugar da verdadeira. O `ExtractPages` perdia o `/CropBox` herdado de página com `/BoxColorInfo` ([#17](https://github.com/Maxwbh/pl_fpdf/issues/17)), e o mesmo valia para `/Kids`, `/MediaBox`, `/Rotate`, `/Resources`, `/Contents`, o `/Length` e o `/Filter` dos fluxos, a xref em stream, o object stream, o `/Root`, o `/Info` e o `/Prev` do trailer e as chaves do `/Encrypt`. Agora toda chave é lida no nível do dicionário a que pertence, no `LoadPDF`, no copiador (`OutputModifiedPDF`, `MergePDFs`, `SplitPDF`, `ExtractPages`), no `DecryptPDF` e no `GetSecurityInfo`; PDF sem chave homônima sai igual ([#16](https://github.com/Maxwbh/pl_fpdf/issues/16))
- `GetPageInfo` e `RotatePage` sobre PDF carregado usavam um leitor que só via os filhos diretos do `/Pages` raiz e não herdava o `/Rotate`: numa árvore aninhada, `RotatePage(4)` recusava a página 4 de 5 com `ORA-20812`, e um `GetPageInfo` antes do `OutputModifiedPDF` fazia a página que herda `/Rotate 90` sair com 0. Agora a tabela de páginas vem do mesmo percurso do `OutputModifiedPDF`, com `/MediaBox`, `/Rotate` e `/Resources` herdados, e o `OutputModifiedPDF` só impõe a rotação pedida por `RotatePage` ([#28](https://github.com/Maxwbh/pl_fpdf/issues/28))
- `DecryptPDF` recusava com `ORA-20861`, qualquer que fosse a senha, o PDF cifrado com o `/Encrypt` direto no trailer, sem objeto próprio — como o MuPDF grava —, e `GetSecurityInfo` devolvia nesse PDF um `keyLength` lido do começo do arquivo. Agora o `/Encrypt` é lido do trailer que vale (o da seção xref apontada pelo `startxref`, clássica ou em stream), direto ou em objeto, e `/O`, `/U`, `/OE`, `/UE` e `/ID` são aceitos em string hexadecimal ou literal, binária inclusive, como o Acrobat grava ([#18](https://github.com/Maxwbh/pl_fpdf/issues/18))
- `AddTTFFont` aceitava a `.otf` com contornos CFF e a embutia no `/FontFile2`, que é o fluxo de TrueType: o Poppler acusa a divergência, e leitor estrito desenha outra fonte. Agora recusa com `ORA-20212` ([#20](https://github.com/Maxwbh/pl_fpdf/issues/20))
- `AddTTFFont` não lia o `fsType` da tabela `OS/2` e embutia fonte de licença restrita. Agora recusa com `ORA-20213` a de "Restricted License" (0x0002 sem 0x0004 nem 0x0008) e a que só permite bitmap (0x0200); "No Subsetting" (0x0100) embute, porque a fonte já vai inteira ([#21](https://github.com/Maxwbh/pl_fpdf/issues/21))

---

## [3.4.0] - 2026-11-07

### Corrigido
- Acento nas fontes padrão saía como dois glifos: o texto passa a ser convertido para WinAnsi
- `GetStringWidth`, centralizar e alinhar à direita com acento levantavam `ORA-06502`
- Oracle 26ai: a tabela de larguras usava `chr(i)`, e todo `SetFont` de fonte padrão levantava `ORA-29275`
- `Image` recusava todo PNG em banco AL32UTF8; o stream de imagem perdia o último byte
- `LoadPDF` aceitava PDF cifrado e devolvia páginas em branco; agora recusa com `ORA-20867`
- `Link` deixava `/Annots` aberto nas páginas anteriores (`ORA-06533` no segundo documento)
- Extensão de boleto: o fator de vencimento recomeça em 1000 desde 22/02/2025

### Adicionado
- `ImageFromBlob` (imagem de um BLOB, sem ACL de rede) e fonte TrueType de fato embutida
- Guias de instalação, compatibilidade, migração e problemas comuns (PT/EN), APEX, e `@since` em cada API

### Alterado — incompatível
- Caractere fora do WinAnsi numa fonte padrão levanta `ORA-20203`, em vez de sair como `?`
- `AddLink`, `SetLink` e link numérico levantam `ORA-20601`: o link interno nunca funcionou
- Saem `SetUTF8Enabled` e `IsUTF8Enabled`, que não faziam nada

> O que fazer em cada mudança: [MIGRATION.md](docs/MIGRATION.md). Validada no Oracle 19c e no 26ai.

---

## [3.3.0] - 2026-08-31

### Adicionado
- Instalação em **um arquivo**: `dist/pl_fpdf_install.sql`, sem clone
- `PL_FPDF_UTIL` — o package foi separado em dois; 3.147 linhas sem relação com PDF saíram do principal
- Documentação e site em inglês
- Exemplos completos, sem imagem: boleto (FEBRABAN) e ingresso de evento
- Cifragem de verdade: `EncryptPDF` e `SetEncryption` passam a cifrar os fluxos
  e as strings, em RC4 e em AES-128/AES-256 implementados no package, sem
  `DBMS_CRYPTO`. Até a 3.2.0 o PDF saía marcado como protegido e com o
  conteúdo em claro

### Corrigido
- `AddWatermark` não desenhava: a marca pedia uma fonte que nenhuma página declara
- `Reset` não limpava os metadados — `/Keywords` e `/Author` de um documento reapareciam em todos os seguintes da mesma sessão
- PDF cifrado abria com a senha, mas sem páginas
- Mais 14 defeitos, cada um com teste ou verificação estática que impede o retorno

### Alterado
- **Incompatível:** `Triangle` honra o `porientation`, que antes era aceito e ignorado
- Buffer estourado agora recusa com erro próprio (`-20841`, `-20866`) em vez de truncar em silêncio
- Licença MIT, com autorização de relicenciamento do autor do porte de 2017

### Removido
- Dez invólucros herdados do PHP e sete rotinas de demonstração do porte original

> Sintoma, causa e conserto de cada defeito: no comentário do código e na verificação que o guarda.

---

## [Não lançado]

O que está planejado, e em que ordem, fica no [ROADMAP](docs/ROADMAP.md). As
"operações avançadas de página" que este espaço anunciava para o 2º trimestre
de 2026 não saíram, e foram para o backlog de lá, sem data.

---

## [3.2.0] - 2026-07-17 ✅

### 🧰 Tooling

**Status:** Released
**Author:** @maxwbh

> **Correção (nov/2026).** Esta entrada dava a criptografia — `EncryptPDF`,
> `DecryptPDF`, `IsEncrypted`, `GetSecurityInfo`, `SetEncryption`,
> `SetPermissions`, `SetPDFVersion`, `GetPDFVersion` — como novidade da 3.2.0.
> Ela já estava na tag 3.0.0: entre as duas tags, o código só mudou o número
> de versão no cabeçalho. A lista foi para a entrada da 3.0.0, abaixo.

### Tooling
- `scripts/docx_to_plfpdf/` - Python generator that converts `.docx` files
  into PL/SQL blocks using PL_FPDF (headings, styled runs, lists, tables,
  inline images, page breaks)
- Real-world examples in `scripts/docx_to_plfpdf/examples/`

### Fixed
- `co_version` and package headers aligned with released version (3.2.0)

---

## [3.0.0] - 2026-02-25 ✅

### 🎉 Phase 4 Complete: PDF Manipulation

**Status:** Released
**Author:** @maxwbh

Major release with full PDF reading and manipulation capabilities.

### Phase 4.1 - PDF Parser
- `LoadPDF()` - Load existing PDF into memory
- `GetPageCount()` - Get number of pages
- `GetPDFInfo()` - Get PDF metadata as JSON
- `GetPageInfo()` - Get page information (MediaBox, rotation)
- `ClearPDFCache()` - Clear loaded PDF from memory

### Phase 4.2 - Page Management
- `RotatePage()` - Rotate page (0, 90, 180, 270 degrees)
- `RemovePage()` - Mark page for removal
- `GetActivePageCount()` - Count non-removed pages
- `IsPageRemoved()` - Check if page is marked for removal
- `IsPDFModified()` - Check if PDF has pending changes

### Phase 4.3 - Watermarks
- `AddWatermark()` - Add text watermark with opacity, rotation, position
- `GetWatermarks()` - List all watermarks as JSON

### Phase 4.4 - Output Modified PDF
- `OutputModifiedPDF()` - Generate modified PDF with all changes applied

### Phase 4.5 - Text & Image Overlay
- `OverlayText()` - Add text at specific coordinates with formatting
- `OverlayImage()` - Add image at specific position with sizing
- `RemoveOverlay()` - Remove specific overlay by ID
- `ClearOverlays()` - Remove all overlays from page

### Phase 4.6 - Merge & Split
- `LoadPDFWithID()` - Load PDF with unique identifier
- `GetLoadedPDFs()` - List all loaded PDFs as JSON
- `UnloadPDF()` - Remove PDF from memory
- `MergePDFs()` - Merge multiple PDFs into single document
- `SplitPDF()` - Split PDF by page ranges
- `ExtractPages()` - Extract specific pages to new PDF

### Security (encryption API)
- `EncryptPDF()` - Encrypt PDF with owner/user passwords and permissions
- `DecryptPDF()` - Decrypt protected PDF
- `IsEncrypted()` - Check if PDF is encrypted
- `GetSecurityInfo()` - Security metadata as JSON
- `SetEncryption()` / `SetPermissions()` - Configure protection for generated PDFs
- `SetPDFVersion()` / `GetPDFVersion()` - Control output PDF version

> **Protegia só no rótulo, até a 3.2.0.** O dicionário `/Encrypt`, as senhas e
> as permissões saíam corretos, mas os fluxos de conteúdo iam **em claro**, e o
> `DecryptPDF` apenas apagava o `/Encrypt`. A cifragem de fato — RC4 e AES nos
> fluxos e nas strings, sem `DBMS_CRYPTO` — chegou na 3.3.0. Esta lista
> constava, por engano, da entrada da 3.2.0.

### Technical Improvements
- Removed APEX dependencies (pure PL/SQL)
- Replaced REGEXP_SUBSTR with INSTR/SUBSTR for Oracle compatibility
- PDF version updated to 1.4 default
- Robust xref parser with fallback for incorrect offsets
- MediaBox inheritance from parent Pages object
- 100% test coverage (all phases passing)

### Error Codes
- -20800 to -20839: Phase 4 specific error codes
- Consistent error handling across all operations

---

## [2.0.0] - 2025-12 ✅

### 🎉 Phases 1-3: PDF Generation

**Status:** Released

Complete PDF generation from scratch in pure PL/SQL.

### Phase 1 - Core Generation
- `fpdf()` - Initialize PDF document
- `AddPage()` - Add new page with orientation/format
- `SetFont()` - Set font family, style, size
- `Cell()` / `MultiCell()` - Add text cells
- `Text()` - Add text at position
- `Output()` - Generate PDF as BLOB
- `SetMargins()` - Set page margins

### Phase 2 - Graphics & Images
- `Line()` / `Rect()` / `Circle()` - Draw shapes
- `SetDrawColor()` / `SetFillColor()` - Set colors
- `Image()` / `ImageBlob()` - Add PNG/JPEG images
- Native BLOB image support (no ORDSYS.ORDIMAGE)
- `SetLineWidth()` - Set line thickness

### Phase 3 - Advanced Features
- TrueType font support with subsetting
- UTF-8 encoding
- Text rotation
- QR Code generation
- Barcode generation (Code39, EAN-13)
- PIX QR Code (Brazilian payments)
- Boleto barcode (Brazilian payments)
- JSON configuration support
- Native compilation for performance

### Infrastructure
- CLOB-based document buffer (unlimited size)
- Custom exception handling
- Logging system with debug levels

---

## [0.9.4] - 2017-12

### Original Release

**Author:** Pierre-Gilles Levallois

Original PL/SQL port of PHP FPDF library.

- Basic PDF generation
- Core fonts support
- Simple text and graphics
- Page management

---

## Links

- [Roadmap](docs/ROADMAP.md)
- [API Reference](docs/API_REFERENCE.md)
- [Contributing](CONTRIBUTING.md)
