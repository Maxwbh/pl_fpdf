# PL_FPDF Roadmap

**Versão atual:** 3.4.0 · **Atualizado:** 2026-12-30

Este documento responde a quatro perguntas: **o que** será desenvolvido, **por
quê**, **em que ordem** e **com quais dependências**. O resto mora em outro
lugar, e nada se perdeu na mudança:

| Você quer saber | Onde está |
|-----------------|-----------|
| O que cada versão entregou | [`CHANGELOG.md`](../CHANGELOG.md) |
| Como cada item será feito, com critério de aceite | [`HISTORIAS.md`](HISTORIAS.md) |
| Em que Oracle e em que charset a biblioteca roda | [`COMPATIBILITY.md`](COMPATIBILITY.md) |
| O que muda para quem atualiza | [`MIGRATION.md`](MIGRATION.md) |
| O que cada verificação do CI pega | [`MANUTENCAO.md`](MANUTENCAO.md#o-que-cada-verificação-pega) |
| Defeitos abertos | [issues com o rótulo `bug`](https://github.com/Maxwbh/pl_fpdf/issues?q=is%3Aissue+label%3Abug) |
| Defeitos já resolvidos, medições de demanda e decisões técnicas antigas | [`MANUTENCAO.md`](MANUTENCAO.md#histórico-técnico) |

> As prioridades e as versões das seções 3 a 5 são **propostas** e dependem
> de aprovação do mantenedor — a seção 10 lista o que precisa ser decidido.

---

## 1. Visão

O PL_FPDF gera e manipula PDF **dentro do Oracle Database**, em PL/SQL puro,
sem Java, sem serviço externo e sem objeto além dos packages. A direção é ser
uma biblioteca corporativa especializada no documento que o Oracle emite —
relatório, boleto, comprovante, contrato, laudo —, e não reproduzir tudo o que
uma biblioteca de PDF generalista faz.

A pergunta que decide o escopo é sempre a mesma: *isto é desenhar um PDF, ou é
outro domínio que por acaso termina num PDF?*

---

## 2. Versão atual e compatibilidade

A **3.4.0** (07/11/2026) é a versão estável: acento correto nas fontes padrão,
TrueType de fato embutida, `ImageFromBlob` e o funcionamento no **Oracle
26ai**, onde a 3.3.0 levanta `ORA-29275`. A suíte passou inteira no 19c e no
26ai; a matriz e as evidências estão em `COMPATIBILITY.md`.

**Pronto para a próxima versão, ainda sem release** (branch `melhorias`): o
carimbo de integridade (R-07) e o carimbo de status (R-20), homologados no 19c
e no 26ai; a homologação dos exemplos de APEX no APEX 24.2, com ORDS 24.4 e
19c ADB (R-06); e as correções R-18 (`/Info` com acento, issue
[#19](https://github.com/Maxwbh/pl_fpdf/issues/19)), R-19 (leitura dos
dicionários e `/Encrypt` direto, issues
[#16](https://github.com/Maxwbh/pl_fpdf/issues/16) a
[#18](https://github.com/Maxwbh/pl_fpdf/issues/18)) e as das issues
[#20](https://github.com/Maxwbh/pl_fpdf/issues/20) a
[#28](https://github.com/Maxwbh/pl_fpdf/issues/28). Todas passaram no 19c e no
26ai. O que já entrou está na seção "Não lançado" do `CHANGELOG.md`.

**Declarado × comprovado.** Uma API existir na spec não quer dizer que ela
funcione. Até a validação de agosto/2026, publicada na 3.3.0, nada era
comprovado contra um banco de verdade, e várias APIs "prontas" não desenhavam
nada. A tabela de cada versão, com a data em que cada recurso passou a ser
comprovado, está no histórico técnico do `MANUTENCAO.md`.

### Como a cobertura é medida

Medido em 29/12/2026 a partir do `docs/TRACEABILITY.md`, que é gerado das specs
e dos testes e conferido no CI:

| Package | APIs públicas | Chamada em teste | Só em amostra | Sem chamada | Com caso de recusa | PDF lido por leitor independente |
|---------|--------------:|-----------------:|--------------:|------------:|-------------------:|---------------------------------:|
| `PL_FPDF` | 124 | 121 | 2 | 1 | 39 | 48 |
| Extensões (PIX, Boleto) | 14 | suítes próprias, fora desta medição | | | | |

As colunas **não** são equivalentes, e não devem ser somadas:

- **Chamada em teste** quer dizer que algum arquivo de `dev/tests/` chama a API
  contra o Oracle. Não quer dizer que todo comportamento dela foi testado.
- **Com caso de recusa** conta os arquivos que chamam a API esperando um
  `ORA-20xxx`. É achado por heurística e é um piso.
- **Recusa não prova o caminho positivo.** Na suíte, cinco APIs só têm a
  recusa verificada, porque o caminho positivo exige recurso que o ambiente de teste
  não tem: `LoadTTFFromFile`, `OutputFile` e `Output` (DIRECTORY), `Image`
  (ACL de rede) e `AddFont` (arquivo de métricas). O `getImageFromUrl` não tem
  nem isso.
- **O `PL_FPDF_UTIL` fica fora desta conta, por desenho.** É o package
  auxiliar (QR, código de barras, compressão e criptografia) e não tem suíte
  própria: os testes são focados nas funcionalidades do `PL_FPDF`, e as 22 APIs
  do utilitário são exercitadas por dentro delas — a AES pelo `EncryptPDF`, o
  inflate pelo `LoadPDF`, o QR pelo `AddQRCode`. Não é lacuna de cobertura; o
  `TRACEABILITY.md` as lista como "só via `PL_FPDF`".

---

## 3. Iniciativas

**Estados:** Proposto · Em análise · Planejado · Em desenvolvimento · Em
validação · Publicado · Fora de escopo.

**Prioridade:** P1, P2, P3 ou Backlog — proposta, pendente de aprovação; por
isso toda iniciativa está como **Proposto** até a aprovação — exceto as que
o mantenedor já autorizou ou concluiu (R-06, R-07, R-20 e R-21). **Complexidade:**
estimativa qualitativa, não medição de horas.
**História:** iniciativa sem história ganha uma antes de entrar em
desenvolvimento — hoje, R-08 a R-13 e R-15 a R-17.

| ID | Iniciativa | Por quê | Prioridade | Complexidade | Depende de | Estado | História |
|----|-----------|---------|-----------|--------------|------------|--------|----------|
| R-01 | Tabela com paginação automática | A superfície mais usada de qualquer biblioteca de PDF; hoje há só `Cell` e `MultiCell` | P1 | Média/Alta | — | Proposto | [HU-07](HISTORIAS.md#hu-07--tabela-com-paginação-automática) |
| R-02 | Subset de fonte TrueType | A fonte embutida chega a 95% do arquivo | P1 | Alta | — | Proposto | [HU-02](HISTORIAS.md#hu-02--fonte-embutida-sem-carregar-a-fonte-inteira) |
| R-03 | Link interno (`/Dest`) | `AddLink` e `SetLink` existem na spec e recusam com `ORA-20601`: nunca funcionaram | P1 | Média | — | Proposto | [HU-03](HISTORIAS.md#hu-03--sumário-e-marcadores-de-navegação), HU-03A |
| R-04 | Marcadores (`/Outlines`) | Navegação em documento longo pelo painel do leitor | P1 | Média | R-03 | Proposto | HU-03, HU-03B |
| R-05 | Sumário automático | Página de índice com número de página e link | P2 | Média/Alta | R-03, R-04 | Proposto | HU-03, HU-03C |
| R-06 | Homologação Oracle APEX numa instância real | Os exemplos de integração só tinham rodado contra stubs | P1 | Baixa/Média | — | Concluído: todos os cenários OK no APEX 24.2, ORDS 24.4 e 19c ADB | [HU-08](HISTORIAS.md#hu-08--homologação-oracle-apex-numa-instância-real) |
| R-07 | Carimbo de integridade (SHA-256 / HMAC) | Conferir que o arquivo é o que foi emitido; pedido do mantenedor, não medido | P1 | Alta | — | Implementado e homologado no 19c e no 26ai, na branch, sem release; limite de 50 MB definido; sem versão própria, sai junto com outras entregas | [HU-06](HISTORIAS.md#hu-06--carimbo-de-integridade-hash-do-arquivo-na-última-página) |
| R-08 | Anotações e formulários (AcroForms), em etapas | Mesma máquina do `/Annots` que o link já usa | P2 | Alta | — | Proposto | a escrever |
| R-09 | Anexo incorporado ao PDF (`/EmbeddedFile`) | Juntar o XML ou a planilha de origem ao documento | P2 | Média | — | Proposto | — |
| R-10 | Operações avançadas de página | Inserir de outro PDF, reordenar, substituir e duplicar | P2 | Média | — | Proposto | — |
| R-11 | Link sobre PDF carregado | Hoje o overlay não leva link para o documento carregado | P2 | Média | R-03, para o link interno | Proposto | — |
| R-12 | PDF/A (arquivamento) | Preservação de longo prazo | P2 | Alta | — (R-02 desejável) | Proposto | — |
| R-13 | Escrita com xref em stream e object streams | A leitura existe desde a 3.3.0; a escrita, não | P3 | Alta | — | Proposto | — |
| R-14 | PDF marcado (PDF/UA) | 1 caso em 174 na medição; nenhuma norma localizada que o exija | P3 | Muito alta | — | Proposto; reavaliar com norma citável | [HU-04](HISTORIAS.md#hu-04--pdf-marcado-tagged--pdf-ua--fora-da-fila) |
| R-15 | Conformidade com o PDF 2.0 | `SetPDFVersion('2.0')` existe, mas mudar o cabeçalho não é conformidade | P3 | Alta | — | Proposto | — |
| R-16 | ZUGFeRD / Factur-X | Documento fiscal híbrido europeu | Backlog | Alta | R-12, R-09 | Proposto | — |
| R-17 | Preparação para assinatura externa | Deixar o PDF pronto para um componente externo assinar, sem certificado nem chave aqui | — | Média | R-07 | Em análise: decisão do mantenedor | — |
| R-20 | Carimbo de status (Aprovado, Cancelado, Rascunho) | O estado do documento visível em quem abre ou imprime; hoje há só a marca d'água, sem moldura e com ângulo em múltiplos de 45°; pedido do mantenedor, não medido | P2 | Média | — | Implementado e homologado no 19c e no 26ai, na branch, sem release | [HU-11](HISTORIAS.md#hu-11--carimbo-de-status-aprovado-cancelado-rascunho) |
| R-21 | Marcadores de PDF carregado sobrevivem à manipulação | Hoje `OutputModifiedPDF`, `MergePDFs`, `SplitPDF` e `ExtractPages` saem sem marcadores; achado na medição da issue #22, não medido como demanda | P2 | Média | — (R-04 desejável) | Aprovado, não implementado; versão 3.8.x (decidido) | [HU-12](HISTORIAS.md#hu-12--marcadores-de-pdf-carregado-sobrevivem-à-manipulação) |

### Correções

Defeito não é iniciativa: vai para uma issue com o rótulo `bug`. Duas delas
têm ID aqui porque mudam o que a biblioteca escreve ou lê em muitos pontos:

| ID | Correção | Estado | Issues |
|----|----------|--------|--------|
| R-18 | Codificação dos metadados do documento (`/Info`) e da URI do `Link`: o acento saía trocado e deslocava a xref, e o `StampPDF` recusava o PDF | Corrigido e homologado no 19c e no 26ai, na branch, sem release | [#19](https://github.com/Maxwbh/pl_fpdf/issues/19) |
| R-19 | Leitura hierárquica dos dicionários PDF: a chave homônima aninhada é lida no lugar da do dicionário (`ExtractPages` perde o `/CropBox` herdado); `DecryptPDF` recusa `/Encrypt` direto | #16, #17 e #18 corrigidas e homologadas no 19c e no 26ai, na branch, sem release | [#16](https://github.com/Maxwbh/pl_fpdf/issues/16), [#17](https://github.com/Maxwbh/pl_fpdf/issues/17), [#18](https://github.com/Maxwbh/pl_fpdf/issues/18) |

As demais ([#20](https://github.com/Maxwbh/pl_fpdf/issues/20) a [#28](https://github.com/Maxwbh/pl_fpdf/issues/28)) estão só nas issues, todas corrigidas na branch e homologadas no 19c e no 26ai, sem release.

**Sobre cada iniciativa, o que a tabela não comporta:**

- **R-01.** O levantamento de setembro tem 31 exemplos de célula, linha e
  tabela, e isso **não** são 31 pedidos de paginação automática: é o tema mais
  frequente do catálogo comercial usado como referência. A prioridade P1 vem
  desse sinal somado ao uso típico em relatório de ERP, Forms e APEX. A
  biblioteca cuida da apresentação; total e subtotal vêm calculados de quem
  chama.
- **R-02.** A redução medida, de cerca de **27 vezes**, é a do **componente da
  fonte** dentro do PDF (DejaVuSans de 381.835 para 14.343 bytes), não a do
  arquivo inteiro. Num documento em que a fonte é quase tudo, as duas se
  aproximam.
- **R-03, R-04 e R-05** são três entregas, não uma. Link interno e marcador
  escrevem o mesmo `/Dest`, por isso o link vem primeiro; o sumário visível
  ainda exige saber o número da página de cada capítulo, que só existe depois
  de paginar tudo. O título do marcador é *text string* do PDF (UTF-16BE ou
  PDFDocEncoding), não texto de fonte WinAnsi. A rotina que o escreve já
  existe: é a da correção R-18 (issue
  [#19](https://github.com/Maxwbh/pl_fpdf/issues/19)), que o `/Info` passou a usar.
- **R-07** está implementado e homologado: contrato aprovado (D-01 a D-09,
  faixa de erros `-20900` a `-20909`), porta em PL/SQL idêntica byte a byte
  à referência em Python em 111 cenários no 19c e no 26ai, limite de 50 MB
  definido pelas medidas. Sai na próxima versão, junto com outras entregas.
  O guia de uso está no `DOCUMENTATION.md`, seção 16. É integridade, não
  assinatura: o nível A (SHA-256) não comprova
  origem, o nível B (HMAC) depende da chave que quem chama guarda, e o nível C
  (registro de emissão) fica fora da biblioteca.
- **R-08** é a iniciativa mais subestimada do roadmap antigo, que a chamava de
  "média". Formulário é árvore de campos, recursos, aparência e valor, e tudo
  isso precisa sobreviver ao `MergePDFs` e ao `RemovePage`. Etapas propostas:
  (1) infraestrutura de anotação e campo, (2) texto, (3) checkbox e rádio,
  (4) lista de seleção, (5) ler e preencher formulário existente, (6)
  achatar (*flatten*). Ação JavaScript de validação fica fora: está no
  backlog, e é outro domínio.
- **R-12.** O PDF/A exige **toda fonte incorporada** — inclusive no lugar das
  fontes padrão (Helvetica, Times, Courier), que hoje saem sem incorporar —,
  além de metadados XMP, `OutputIntent` com perfil de cor e nenhuma
  criptografia. A biblioteca já incorpora TrueType inteira; o subset (R-02)
  só **encolhe** o arquivo, e não é pré-requisito. Hoje não há XMP nem
  `OutputIntent`. Antes de começar, decidir o perfil (PDF/A-2b é o candidato
  natural) e o validador independente — o veraPDF —, que passa a ser a
  referência, como o MuPDF é para o resto.
- **R-17.** Reservar no arquivo o `/ByteRange` e o `/Contents` que um
  componente externo preenche com a assinatura. A biblioteca não tocaria em
  certificado, chave privada, cadeia de confiança nem política de assinatura.
  Reaproveitaria a escrita incremental do R-07. **É proposta, não
  compromisso:** a decisão de escopo da seção 8 continua valendo até o
  mantenedor decidir.

---

## 4. Prioridade × complexidade

| | Baixa/Média | Média | Média/Alta | Alta | Muito alta |
|---|---|---|---|---|---|
| **P1** | | R-03, R-04 | R-01 | R-02 | |
| **P2** | | R-09, R-10, R-11, R-21 | R-05 | R-08, R-12 | |
| **P3** | | | | R-13, R-15 | R-14 |
| **Backlog** | | | | R-16 | |

O que a tabela não diz sozinha:

- **O sumário automático (R-05) cai para P2.** Depende do link interno e dos
  marcadores, e de uma segunda passada de paginação; o valor de navegação
  chega antes, com R-03 e R-04.
- **O PDF/A (R-12) não depende do subset (R-02).** Depende de incorporar toda
  fonte, o que a biblioteca já faz com TrueType inteira; o subset só o deixa
  menor. Fazer R-02 antes é desejável, não obrigatório.
- **R-06, R-07 e R-20 saem da tabela:** estão concluídos. O carimbo de
  integridade entrou em P1
  sem medição de demanda — os 9 casos de "assinatura digital / carimbo" do
  levantamento de setembro são, na maioria, de assinatura digital, fora de
  escopo —, por pedido do mantenedor.

---

## 5. Versões — proposta por objetivo, sem datas

Nenhuma data é fixada antes de o esforço de cada item ser medido. Cada versão
fecha quando todos os seus itens cumprem o critério de aceite da história, a
suíte passa no 19c e no 26ai, e o `CHANGELOG.md` e o `MIGRATION.md` estão em
dia. Uma versão pode ser dividida se o esforço pedir.

| Versão | Objetivo | Itens | Estado |
|--------|----------|-------|--------|
| 3.5.x | Produtividade e integridade na geração de documentos | R-06, R-07, R-18, R-19 e R-20 (prontos); R-03, R-04, R-01, R-02 | Proposto |
| 3.6.x | Preparação para assinatura externa | R-17, se aprovada | Em análise |
| 3.7.x | Documentos interativos | R-08 | Proposto |
| 3.8.x | Manipulação avançada | R-05, R-09, R-10, R-11, R-21 (decidido) | Proposto |
| 4.x | Padrões de conformidade e mudanças incompatíveis acumuladas | R-12, R-13, R-14, R-15 | Proposto |

Dentro da 3.5.x, a ordem proposta de execução é a da tabela, e as entregas
podem sair em versões menores (3.5.0, 3.5.1…) em vez de esperar as cinco:

| Ordem | Iniciativa | Por quê |
|------:|-----------|---------|
| — | R-07 — Carimbo, R-06 — APEX, correções R-18, R-19 e issues #20 a #28 | Prontos na branch; saem na primeira 3.5 |
| — | R-20 — Carimbo de status | Implementado e homologado no 19c e no 26ai; versão 3.5.x (decidido); sai na primeira 3.5 |
| 1 | R-03 — Link interno | Corrige uma promessa que a spec faz e hoje recusa |
| 2 | R-04 — Marcadores | Reaproveita o `/Dest` do R-03 |
| 3 | R-01 — Tabelas | Maior impacto em relatório |
| 4 | R-02 — Subset | Alto impacto, mas a maior complexidade binária |

É ordem de execução, não de dependência: só R-04 depende de R-03. Se o que
já está pronto não deve esperar, a 3.5.0 pode sair só com ele, e os itens
1 a 4 em 3.5.1 em diante.

> **O que esta tabela substitui.** O roadmap anterior marcava "v3.5.0 —
> AcroForms (Q1 2027)" e "v4.0.0 — PDF 2.0 (2028)". O primeiro aparecia
> também no backlog, sem versão, e a duplicidade não deixava ver se havia
> compromisso. O segundo juntava numa versão só padrões com objetivos e
> critérios de conformidade diferentes — PDF 2.0, PDF/A, PDF/UA, PAdES e
> ZUGFeRD —, e ainda listava assinatura digital, que a seção 8 põe fora de
> escopo. Os dois saem; os itens viraram R-08, R-12 a R-16, e R-17 como
> proposta.

---

## 6. Dependências

```
R-03 link interno ---+---> R-04 marcadores ---+
                     |                         +---> R-05 sumário automático
                     +-------------------------+
                     +---> R-11 link sobre PDF carregado (parte interna)

R-02 subset TTF - - - > R-12 PDF/A -------+   (- - - desejável, não bloqueia)
                                           +---> R-16 ZUGFeRD / Factur-X
R-09 anexo incorporado --------------------+

R-07 carimbo (escrita incremental) ----> R-17 assinatura externa (em análise)

R-18 metadados (/Info) - - - > R-04 marcadores   (mesma conversão de text string)

R-20 carimbo de status - - - > R-07 carimbo de integridade   (aplicado antes;
                                 nenhum bloqueia o outro)

R-04 marcadores - - - > R-21 marcadores de PDF carregado   (mesmo escritor
                                                            da árvore)

Independentes: R-01 tabelas · R-08 formulários · R-10 páginas ·
               R-13 escrita de xref em stream · R-14 PDF/UA · R-15 PDF 2.0
```

---

## 7. Backlog

Sem prioridade proposta, por falta de demanda ou de impacto comprovado:

| Item | Complexidade | Observação |
|------|--------------|------------|
| Camadas (OCG) | Média | 0 caso na medição de setembro |
| Ações JavaScript | Alta | 0 caso; e é outro domínio, não desenho de PDF |
| Numeração "página x de y" por seção | Média | O `{nb}` do documento inteiro já existe (`SetAliasNbPages`) |
| Destinos nomeados (*named destinations*) | Média | Link e marcador por nome, e não por página; útil para link entre documentos. Depende de R-03 |

---

## 8. Fora de escopo — decidido, não esquecido

Três entradas com demanda **alta e medida** — 33 casos somados, mais que o
primeiro colocado sozinho — saíram do backlog em set/2026 por decisão de
escopo. Ficam registradas aqui de propósito: apagadas, alguém as re-deriva
da mesma medição daqui a seis meses e refaz a discussão.

| Item | Casos | Por que sai |
|------|------:|-------------|
| XHTML -> PDF | 14 | É **outro produto**, e a funcionalidade já existe pronta e fácil fora daqui. Reimplementar um subconjunto de HTML e CSS dentro do PL/SQL entrega uma versão pior de algo que a pessoa resolve melhor por outro caminho. |
| Gráfico (barra, linha, pizza) | 10 | É **outro produto**. Gráfico e visualização de dado — escala de eixo, legenda, posicionamento de rótulo, paleta —, um domínio inteiro que por acaso termina numa imagem. E o encaixe **já existe**: quem gera o gráfico onde for melhor coloca a imagem com `Image`, `ImageFromBlob` ou `OverlayImage`, que esta base já faz e já valida por pixel. Construir um motor de gráfico aqui competiria com ferramenta madura para entregar menos. |
| Assinatura digital | 9 | É **outro produto**. Assinatura e infraestrutura de certificado, cadeia, carimbo do tempo e política de assinatura — não é geração de PDF. Quem faz isso sério não quer que a biblioteca de desenho também assine. |

O critério é o mesmo que já tirou o `PL_FPDF_BOLETO` daqui: **montar** os 44
dígitos é regra de cobrança, não desenho de PDF; **desenhar** o código de
barras é. A pergunta que separa os dois lados é sempre a mesma — *isto é
desenhar um PDF, ou é outro domínio que por acaso termina num PDF?*

**Assinatura digital continua aqui**, e por isso saiu da antiga "v4.0.0", que
a listava como pendente ao mesmo tempo. A preparação do arquivo para um
**assinador externo** — reservar o espaço da assinatura sem tocar em
certificado nem chave — está em análise como R-17, e não muda esta decisão
enquanto o mantenedor não decidir.

---

## 9. Critérios de qualidade

1. **Oracle 19c sempre suportado**, e cada versão validada também no 26ai.
2. **Só packages.** Nenhuma tabela, type, sequence ou serviço externo
   obrigatório. O que precisa gravar alguma coisa — o registro de emissão do
   carimbo, por exemplo — fica com quem usa a biblioteca.
3. **Compatibilidade preservada sempre que possível.** O critério é o
   **impacto em quem chama**, não se a implementação antiga funcionava: um
   código que compilava e rodava pode depender até de um comportamento
   errado. Toda mudança abaixo da primeira linha entra em "Alterado —
   incompatível" no `CHANGELOG.md` e no `MIGRATION.md`.

   | Mudança | Exemplo | Versão |
   |---|---|---|
   | Correção de defeito sem efeito em quem chama corretamente | O `/Annots` aberto nas páginas sem link | Correção (z) |
   | Correção de defeito que muda o resultado de quem já chama | O acento que saía como dois glifos | Menor (y), com aviso |
   | Passar a levantar erro onde antes não levantava, ou trocar o código | Caractere fora do WinAnsi agora `ORA-20203` | Menor (y), com aviso, se o caminho antes produzia resultado errado; **maior (x)** se produzia resultado certo |
   | Descontinuar | Marcar a API como descontinuada na spec e no `CHANGELOG` | Menor (y) |
   | Mudar assinatura ou semântica de uma API | Parâmetro removido, tipo de retorno diferente | **Maior (x)** |
   | Remover uma API | — | **Maior (x)**, depois de ao menos uma versão menor descontinuada |

   Pela tabela, a 3.4.0 — que tirou `SetUTF8Enabled` e `IsUTF8Enabled`, e com
   isso deixou de compilar o código que as chamava — teria sido uma versão
   maior. Ela **não é renumerada**: o registro é este, e as mudanças estão no
   `MIGRATION.md`.

   A recusa da fonte de licença restrita (issue
   [#21](https://github.com/Maxwbh/pl_fpdf/issues/21), `ORA-20213`) é **menor
   (y)**, decidido pelo mantenedor em 29/12/2026: embutir uma fonte contra a
   licença dela conta como resultado errado, mesmo que o PDF desenhe certo. Sai
   na 3.5, com aviso no `CHANGELOG.md` e no `MIGRATION.md`.
4. **Testes primeiro.** Toda funcionalidade entra com teste contra o banco, e
   o PDF gerado é lido de volta por um leitor independente.
5. **Referência antes da porta.** Para o que um leitor externo precisa
   entender — QR, código de barras, criptografia, estrutura do PDF —, primeiro
   uma referência em Python validada contra um decodificador independente
   (zxing-cpp, MuPDF, vetores do FIPS), e só então a porta para PL/SQL.
6. **Recusar em vez de entregar errado.** O que não é suportado levanta erro
   com mensagem clara. Um PDF marcado como protegido que não está custa mais
   caro que uma exceção.
7. **Desenhar PDF, não o domínio de quem chama.** Demanda medida alta não
   derruba este princípio; derruba só a dúvida sobre se alguém pediria.

---

## 10. Decisões que dependem do mantenedor

| Decisão | Opções |
|---------|--------|
| Aprovar as prioridades da seção 3 e a ordem da seção 4 | Aprovar como estão, ou reordenar |
| Aprovar o plano de versões da seção 5 | Que substitui "v3.5.0 AcroForms (Q1 2027)" e "v4.0.0 PDF 2.0 (2028)" |
| R-17, preparação para assinatura externa | Manter em análise, aprovar, ou mandar para fora de escopo junto com a assinatura digital |
| Política de compatibilidade do item 3 da seção 9 | Aprovar a tabela, que decide pela consequência para quem chama |
| R-12: perfil de PDF/A e validador | PDF/A-2b e veraPDF são os candidatos |
| R-08: escrever a história de anotações e formulários | Antes ou depois de a 3.5.x começar |
| HU-07: API das tabelas (`BeginTable`, `AddTableRow`, `EndTable`) e as regras do contrato | Aprovar, ou ajustar nomes e regras |
| HU-03C: como paginar o sumário | Reservar páginas (o de menor risco), sumário no fim, ou duas passadas |
| HU-02: canal do fallback do subset, e manter ou renumerar os GID depois da medida | Log da biblioteca, ou consulta por fonte |
| Primeira 3.5: sai já com o que está pronto (R-06, R-07, R-18, R-19, R-20 e as issues #20 a #28), ou espera R-03 a R-02 | A HU-06 não tem versão própria e a HU-11 vai na 3.5.x (decidido); a spec diz `@since 3.5.0` |

---

## Como contribuir

1. Escolha uma iniciativa da seção 3 e leia a história dela no `HISTORIAS.md`.
2. Abra uma issue para discussão antes de implementar.
3. Implemente com testes, seguindo o `CONTRIBUTING.md`.
4. Envie o pull request.

**Contato:** @maxwbh | maxwbh@gmail.com
