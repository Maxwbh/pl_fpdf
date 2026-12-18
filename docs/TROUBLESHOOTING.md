# Problemas comuns — PL_FPDF

[**English**](TROUBLESHOOTING_EN.md) · [Índice da documentação](README.md)

Organizado pelo que você **vê**: a mensagem de erro ou o sintoma. Para a lista
completa de códigos, por faixa, veja os
[códigos de erro](DOCUMENTATION.md#20-códigos-de-erro); por API, a
[referência](API_REFERENCE.md).

Antes de tudo, a versão instalada — muitos sintomas abaixo dependem dela:

```sql
BEGIN DBMS_OUTPUT.PUT_LINE(PL_FPDF.co_version); END;
/
```

---

## Instalação e acesso

| Você vê | Causa | O que fazer |
|---------|-------|-------------|
| `ORA-01031: insufficient privileges` ao instalar | falta `CREATE PROCEDURE` no schema | peça o grant ao DBA |
| Objetos `INVALID` depois de instalar | erro de compilação | `SELECT * FROM user_errors WHERE name LIKE 'PL_FPDF%'`. Banco anterior ao 19c não é suportado |
| `PLS-00201: identifier 'PL_FPDF_UTIL' must be declared` | instalação pelo clone na ordem errada | compile o `PL_FPDF_UTIL` antes do `PL_FPDF` — ou use o `dist/pl_fpdf_install.sql`, que já vem na ordem |
| `ORA-06553: PLS-221: 'CO_VERSION' is not a procedure` | `SELECT PL_FPDF.co_version FROM DUAL` | constante de package não se lê em SQL. Use o bloco do topo desta página |
| `ORA-04068: existing state of packages has been discarded` (às vezes com `ORA-04061`, `ORA-04065` ou `ORA-06508`) | o package foi reinstalado ou recompilado enquanto a sessão o usava | esperado depois de atualizar, em cada sessão que já o usava — em pool, em cada conexão. O documento em montagem naquela sessão se perdeu: refaça a operação desde o `Init`. Ver [Instalação §7](INSTALLATION.md#7-atualizar) |
| `PLS-00201: identifier 'PL_FPDF' must be declared` em outro schema | falta grant ou sinônimo | `GRANT EXECUTE ON PL_FPDF TO app` e um sinônimo — ver [Instalação §6](INSTALLATION.md#6-usar-a-partir-de-outro-schema) |
| `ORA-29275: partial multibyte character` no primeiro `SetFont` | 3.3.0 (ou 3.4.0-rc1) num Oracle **26ai** com AL32UTF8 | instale a 3.4.0 ou mais nova — ver [Compatibilidade](COMPATIBILITY.md#1-versões-do-oracle) |

## Gerando o documento

| Você vê | Causa | O que fazer |
|---------|-------|-------------|
| `ORA-20005: PL_FPDF not initialized. Call Init() first.` | chamada antes do `Init` — ou o documento foi começado em outra requisição | todo documento começa com `Init` e termina com `OutputBlob` e `Reset` **na mesma chamada ao banco**. Em APEX e ORDS, cada requisição pode cair numa sessão diferente do pool: nunca espalhe um documento por duas requisições |
| Acento sai como dois caracteres estranhos (`Ã§` no lugar de `ç`) | 3.3.0 ou anterior | atualize para a 3.4.0. Se o seu código convertia o texto antes, retire a conversão — ver [Migração 3.3 → 3.4](MIGRATION.md#33--34) |
| `ORA-06502` no `GetStringWidth`, ou ao centralizar/alinhar à direita texto com acento | 3.3.0 ou anterior | atualize para a 3.4.0 |
| `ORA-20203` com uma posição | caractere fora do WinAnsi (ideograma, cirílico, emoji) numa fonte padrão | embuta uma fonte TrueType com `AddTTFFont` |
| `ORA-20212` no `AddTTFFont` | a fonte é OpenType com contornos CFF (`.otf`), e o PDF a embute como TrueType ([#20](https://github.com/Maxwbh/pl_fpdf/issues/20)) | use a versão `.ttf` da mesma família, com contornos `glyf` |
| `ORA-20213` no `AddTTFFont` | a licença da fonte (`fsType` da tabela `OS/2`) não permite embuti-la, ou só permite bitmap ([#21](https://github.com/Maxwbh/pl_fpdf/issues/21)) | use outra fonte; a licença é do fabricante, não da biblioteca |
| `ORA-20601` | `AddLink`, `SetLink` ou link com destino numérico | só há link para URL — link interno não é suportado |
| `ORA-20100: PL_FPDF: Header : ... PLS-00201` | a procedure de cabeçalho/rodapé está em outro schema, e é chamada **pelo dono do PL_FPDF** | dê `GRANT EXECUTE` da procedure ao dono do PL_FPDF e passe o nome qualificado (`'APP.CABECALHO'`) — ver [Instalação §6](INSTALLATION.md#6-usar-a-partir-de-outro-schema) |
| `Image` recusa PNG com "Not a PNG file" | 3.3.0 ou anterior em banco AL32UTF8 | atualize para a 3.4.0 |
| `ORA-24247: network access denied by access control list` no `Image` | `Image` por URL sem ACL de rede para o dono do PL_FPDF | leia o arquivo para um BLOB e use `ImageFromBlob` (3.4.0), ou peça a ACL |
| `ORA-29280` ou `ORA-20401`…`ORA-20403` no `OutputFile` / `LoadTTFFromFile` | `DIRECTORY` inexistente ou sem `READ`/`WRITE` para o dono do PL_FPDF | confira o `DIRECTORY` e os grants **do dono** do package |
| `ORA-20306` | `Output` com destino `'I'`, `'D'` ou `'S'`, do FPDF clássico | use `OutputBlob` e entregue o BLOB — ver abaixo |
| `ORA-04030: out of process memory` | documento grande demais para a PGA da sessão | chame `Reset` entre documentos, libere os BLOBs temporários e gere em lotes |

## Entregando o PDF

| Você vê | Causa | O que fazer |
|---------|-------|-------------|
| O navegador mostra o **fonte** do PDF (`%PDF-1.4`, `obj`, `stream`) | resposta sem `Content-Type: application/pdf` | mande o cabeçalho antes do BLOB — ver [Entregar o PDF a um navegador](DOCUMENTATION.md#entregar-o-pdf-a-um-navegador) |
| Abre num navegador e não em outro | provavelmente o mesmo problema: navegadores diferem em quanto adivinham o tipo quando o `Content-Type` falta ou está errado, e isso muda de versão para versão | o mesmo conserto. Confira os cabeçalhos da resposta (F12 → Network) antes de suspeitar do PDF |
| Arquivo baixado vem corrompido | algo foi escrito no buffer HTTP **antes** do cabeçalho (`htp.p` de depuração, mensagem de exceção), ou o `Content-Length` não bate | gere o PDF inteiro antes de escrever qualquer cabeçalho; no APEX, encerre com `apex_application.stop_apex_engine` |

## Lendo e manipulando PDF

| Você vê | Causa | O que fazer |
|---------|-------|-------------|
| `ORA-20800`…`ORA-20810` no `LoadPDF` | o BLOB não é um PDF, ou tem cabeçalho, xref ou trailer corrompidos | confira o arquivo num leitor; se ele abre lá, abra uma issue com o PDF |
| `ORA-20867` no `LoadPDF` ou no `LoadPDFWithID` | o PDF de entrada está cifrado, e o `LoadPDF` não decifra | passe antes pelo `DecryptPDF`, com a senha. Até a 3.4.0-rc2 ele aceitava sem erro e as páginas saíam em branco |
| `ORA-20893` | um stream descomprimido passou do teto (8 MB por stream) | é a defesa contra arquivo-bomba. No `FlateDecode` direto, o teto é o `p_max_bytes` |
| `ORA-20858` | AES-128 pede PDF 1.5+, AES-256 pede 1.7+ | `SetPDFVersion('1.7')` antes do `SetEncryption` |

## Carimbo de integridade

| Você vê | Causa | O que fazer |
|---------|-------|-------------|
| `PLS-00302: component 'STAMPPDF' must be declared` (ou `VERIFYSTAMP`) | o PL_FPDF instalado é anterior ao carimbo | instale a versão com o carimbo de integridade |
| `ORA-20901` | opção desconhecida, tipo errado, valor fora do domínio, `border` ou `qr.enabled` contradizendo o layout, ou o carimbo não cabe na área visível | confira o JSON contra a tabela de [opções](DOCUMENTATION.md#16-carimbo-de-integridade); para não disputar espaço, use `placement: new_page` |
| `ORA-20902` | chave do nível B com menos de 32 bytes | use uma chave de 32 bytes ou mais |
| `ORA-20903` com PDF gerado pelo PL_FPDF com título ou autor acentuado | versão sem a correção da [issue #19](https://github.com/Maxwbh/pl_fpdf/issues/19): o `/Info` deslocava a xref | atualize o PL_FPDF |
| `ORA-20903` com outro PDF | o PDF está malformado: xref, trailer ou objeto que não se lê | confira com `qpdf --check`; se outro leitor abre e o carimbo recusa, abra uma issue com o PDF |
| `ORA-20904` | PDF cifrado ou assinado | carimbe **antes** de cifrar ou assinar: a revisão do carimbo depois da assinatura a invalidaria |
| `ORA-20905` | o PDF já tem carimbo | confira o que existe com `VerifyStamp`; carimbe o original, não o carimbado |
| `ORA-20906` | estrutura não suportada: xref híbrida, documento sem páginas, `q`/`Q` desequilibrado na última página | regrave o PDF numa ferramenta que normalize a estrutura e carimbe o resultado |
| `ORA-20907` | o PDF passa de 50 MB | divida o documento, ou carimbe as partes |
| `ORA-20909` | o SHA-256 ou o HMAC divergiram dos vetores de teste no próprio banco | não use o carimbo nesse banco: abra uma issue com a versão do Oracle e o charset |
| `VerifyStamp` dá `LATER_REVISION` num arquivo que você não mexeu | o arquivo foi aberto e salvo num leitor, anotado ou assinado depois do carimbo | o original confere; entregue o arquivo como saiu do `StampPDF` |
| `VerifyStamp` dá `AUTHENTICATION_FAILED` com a chave certa | a chave foi trocada depois do carimbo, ou o carimbo foi mexido | confira qual chave carimbou o documento; se for a mesma, o arquivo foi adulterado |
| O carimbo cobre parte do conteúdo | a biblioteca não procura área livre: a posição padrão é 10 mm da borda de baixo e da esquerda | reserve o espaço no rodapé, passe `position` ou use `placement: new_page` |

## Carimbo de status

| Você vê | Causa | O que fazer |
|---------|-------|-------------|
| `PLS-00302: component 'STATUSSTAMP' must be declared` (ou `ADDSTATUSSTAMP`) | o PL_FPDF instalado é anterior ao carimbo de status | instale a versão com o carimbo de status |
| `ORA-20910` | status fora da lista, ou `PERSONALIZADO` sem `text` | use um dos [status prontos](DOCUMENTATION.md#17-carimbo-de-status) ou passe `text` |
| `ORA-20911` | `text` vazio, com mais de 30 caracteres ou com caractere fora do WinAnsi | encurte o texto; troque emoji, aspas tipográficas raras e afins |
| `ORA-20912` | chave de opção que não existe, tipo errado ou valor fora da lista (`style`, `border`, `position`, `language`); ou `pages` passado ao `StatusStamp` | confira a grafia contra a tabela de opções; `pages` só vale no `AddStatusStamp` |
| `ORA-20913` | `color` que não é `RRGGBB` | seis dígitos hexadecimais, com ou sem `#`: `"C62828"` |
| `ORA-20914` | número fora da faixa: `angle`, `radius`, `opacity`, `size` | as faixas estão na tabela de opções |
| `ORA-20915` | `lines` que não é lista de textos, com linhas demais (3; 2 no selo), linha acima de 60 caracteres ou fora do WinAnsi | corte ou junte linhas |
| `ORA-20916` | `StatusStamp` sem página aberta, ou `AddStatusStamp` sem PDF carregado | chame depois do `AddPage`, ou depois do `LoadPDF` |
| `ORA-20917` no `OutputModifiedPDF` | os carimbos de uma página passam de 32 KB de operadores | menos carimbos com desgaste na mesma página, ou `texture: false` |
| `ORA-20918` | `position` `{"x", "y"}` negativo ou fora da página | o ponto é o centro do carimbo, em mm a partir do canto superior esquerdo |
| Carimbo, marca d'água ou página removida aparecem num PDF em que você não os pediu | versão sem a correção da [issue #26](https://github.com/Maxwbh/pl_fpdf/issues/26): o `LoadPDF` não descartava os pedidos do documento anterior | atualize o PL_FPDF; até lá, chame `ClearPDFCache` entre um documento e outro |
| O PDF carimbado perdeu título e autor | versão sem a correção da [issue #27](https://github.com/Maxwbh/pl_fpdf/issues/27): o `OutputModifiedPDF` não copiava o `/Info` | atualize o PL_FPDF |
| A página extraída ou modificada perdeu o recorte ou a rotação, ou um PDF que os leitores abrem é recusado no `LoadPDF` (`ORA-20805`, `ORA-20843`, `ORA-20890`) | versão sem a correção da [issue #16](https://github.com/Maxwbh/pl_fpdf/issues/16): a leitura pegava a chave de um dicionário aninhado no lugar da verdadeira (o `/CropBox` dentro do `/BoxColorInfo`, por exemplo) | atualize o PL_FPDF |
| A página que já saía girada sai de pé depois de um `GetPageInfo`, ou `RotatePage`/`GetPageInfo` recusam com `ORA-20812` uma página que o `GetPageCount` conta | versão sem a correção da [issue #28](https://github.com/Maxwbh/pl_fpdf/issues/28): o leitor do `LoadPDF` não via o `/Rotate` herdado nem a árvore de páginas aninhada | atualize o PL_FPDF; até lá, não chame `GetPageInfo` antes do `OutputModifiedPDF`, ou chame `RotatePage` com a rotação certa |
| `DecryptPDF` recusa com `ORA-20861` (dicionário /Encrypt não encontrado) um PDF que os leitores abrem com a senha, ou `GetSecurityInfo` devolve um `keyLength` sem sentido (82, 112) | versão sem a correção da [issue #18](https://github.com/Maxwbh/pl_fpdf/issues/18): o `/Encrypt` direto no trailer, sem objeto próprio, não era lido | atualize o PL_FPDF |
| O `VerifyStamp` deixou de conferir depois do status | o status foi aplicado depois do `StampPDF` e mudou o documento | aplique o status antes e carimbe por último |

## Extensão PIX/Boleto

| Você vê | Causa | O que fazer |
|---------|-------|-------------|
| `ORA-20802: Due date too far in future (max factor 9999)` | extensão anterior ao conserto do fator de vencimento, que desde 22/02/2025 recomeça em 1000 | reinstale os packages da extensão a partir deste repositório: o conserto é de novembro de 2026 |
| `ORA-20701: Invalid PIX key ... for type PHONE` | chave de telefone sem o DDI | a chave de telefone do PIX é `+55` + DDD + número |

---

Não achou o seu caso? Abra uma [issue](https://github.com/Maxwbh/pl_fpdf/issues)
com a versão do PL_FPDF, a do Oracle, o charset do banco
(`SELECT value FROM nls_database_parameters WHERE parameter = 'NLS_CHARACTERSET'`)
e a mensagem de erro inteira.
