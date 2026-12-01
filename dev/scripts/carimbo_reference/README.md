# Referência: carimbo de integridade (HU-06, formato 1)

Referência em Python do carimbo de integridade descrito na HU-06
([`docs/HISTORIAS.md`](../../../docs/HISTORIAS.md)), validada contra leitores
independentes, para ser portada a `PL_FPDF.StampPDF`, `VerifyStamp` e
`GetStampInfo`.

## Por que existe

O carimbo é escrito como **atualização incremental** (ISO 32000-1, 7.5.6) sobre
um PDF que a biblioteca não gerou necessariamente: xref clássica ou em stream,
páginas com `Resources`, `MediaBox`, `CropBox` e `Rotate` herdados, revisões
anteriores. Um erro de offset, de `/Prev` ou de matriz não estoura — o arquivo
abre, o carimbo aparece no lugar errado, ou a verificação aceita o que devia
recusar. Por isso o formato é fechado aqui primeiro, e o PL/SQL só começa
depois que esta referência estiver aprovada.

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
- As recusas de `stamp_pdf` usam a faixa -20900 a -20909: PDF cifrado,
  assinado (`/ByteRange`), xref híbrida, sem páginas, `Q` sem `q`, opção
  desconhecida ou de tipo errado, título fora do WinAnsi, chave com menos de
  32 bytes, documento acima do limite.

## Validação

```
python dev/scripts/carimbo_reference/validate.py
```

85 verificações, em três camadas:

1. **Vetores oficiais**:
   - SHA-256 do FIPS 180-4: vazio, `abc`, 448 bits e um milhão de `a`;
   - HMAC-SHA256 da RFC 4231: casos 1 a 4, 6 e 7, incluindo a chave maior que
     o bloco.

   São os mesmos que o autoteste do PL/SQL vai usar. Um hash errado ainda
   "funciona" consigo mesmo; só o vetor conhecido pega.
2. **Leitores externos** — todo PDF carimbado passa no `qpdf --check`, abre no
   MuPDF com o número de páginas e o texto esperados, e o QR renderizado a
   200 dpi é lido pelo zxing-cpp com o conteúdo exato. As quatro rotações
   (0, 90, 180 e 270) conferem posição e orientação do QR na página como o
   leitor a mostra.
3. **Critérios CA-01 a CA-08** — xref clássica, xref em stream, herança de
   recursos, revisão incremental anterior, `new_page`, URL com `{hash}`, cada
   motivo de `verify_stamp` provocado de propósito (inclusive o limite do
   nível A: quem recalcula o hash e reescreve o dicionário passa — é o que o
   nível A promete, e o teste deixa isso explícito), e cada recusa de
   `stamp_pdf`.

Dependências: `pymupdf`, `zxing-cpp`, `pillow` e o executável `qpdf`.

## Detalhes que a porta precisa lembrar

- **Números sem NLS**: no máximo duas casas, sem zeros à direita, ponto como
  separador. Um `TO_CHAR` sem máscara muda o conteúdo — e o carimbo
  reconstruído deixa de bater.
- **Matriz por rotação** (caixa de corte x0, y0, x1, y1): 0 → `[1 0 0 1 x0
  y0]`, 90 → `[0 1 -1 0 x1 y0]`, 180 → `[-1 0 0 -1 x1 y1]`, 270 → `[0 -1 1 0
  x0 y1]`.
- **Ordem dos objetos na revisão**: os existentes reescritos primeiro, depois
  os novos em ordem crescente; xref em stream com `/W [1 4 2]`, sem
  compressão. A reconstrução na verificação depende dessa ordem.
- **Revisão ilegível**: se a revisão mais nova não se lê, a resposta é
  `INVALID_PDF`, não `NO_STAMP` — dizer "não tem carimbo" de um arquivo
  corrompido esconderia a adulteração.
- **Comparação de hash e MAC em tempo constante**.
- `LIMITE` (50 MB) é provisório, até a medição no Oracle.
