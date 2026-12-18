# Rastreabilidade: API × testes · Traceability: API × tests

> **Gerado** por `dev/scripts/gen_docs/rastreabilidade.py` — não edite à mão.
> **Generated** by `dev/scripts/gen_docs/rastreabilidade.py` — do not edit.

Para cada API pública, o que a exercita: os arquivos de `dev/tests/` que a
chamam, e as amostras do `run_tests.py` — PDFs gerados no banco e lidos de
volta por leitores independentes. Contar uma chamada não prova que todo
comportamento foi testado; prova que a API não está **sem** nenhum teste.

For each public API, what exercises it: the `dev/tests/` files that call it,
and the `run_tests.py` samples — PDFs generated in the database and read back
by independent readers. Counting a call does not prove every behaviour is
tested; it proves the API is not **without** any test.

| Coluna · Column | O que significa · What it means |
|-----------------|--------------------------------|
| Testes · Tests | arquivos que executam a API · files that run the API |
| Caso negativo · Negative case | arquivos que a chamam esperando um `ORA-20xxx` — achado por heurística, é um piso · files that call it expecting an `ORA-20xxx` — found by heuristic, a lower bound |
| Leitor independente · Independent reader | amostras cujo PDF o MuPDF ou o zxing-cpp lê de volta · samples whose PDF MuPDF or zxing-cpp reads back |

A tabela não distingue a profundidade da conferência do retorno: um teste que
só confere "não levantou" e outro que confere o valor devolvido contam igual.
Também não cobre o Oracle APEX: na suíte, os exemplos de integração rodam
contra stubs; a homologação numa instância APEX real é manual (HU-08).

The table does not tell how deeply a return value is checked: a test that only
checks "did not raise" counts the same as one that checks the value. Nor does it
cover Oracle APEX: in the suite, the integration samples run against stubs; the
homologation on a real APEX instance is manual (HU-08).


## Resumo · Summary

| Package | APIs | Teste direto · Direct test | Só via PL_FPDF · Only through PL_FPDF | Sem teste · Untested |
|---------|-----:|---------------------------:|--------------------------------------:|---------------------:|
| `PL_FPDF` | 124 | 123 | 0 | 1 |
| `PL_FPDF_UTIL` | 22 | 0 | 22 | 0 |


## PL_FPDF

| API | Testes · Tests | Caso negativo · Negative case | Leitor independente · Independent reader |
|-----|----------------|-------------------------------|------------------------------------------|
| `Init` | `diag_password`, `diag_winansi`, `test_ciclo_saida`, `test_compat_legado`, `test_core`, `test_cursor_margens`, `test_desenho`, `test_fonte_texto`, `test_fontes_truetype`, `test_geracao_basica`, `test_leitura_paginas`, `test_leitura_pdf`, `test_manipulacao_completa`, `test_marca_dagua`, `test_mesclar_dividir`, `test_metadados_config`, `test_paginas_girar_remover`, `test_regressoes_revisao`, `test_saida_modificada`, `test_seguranca`, `test_sobreposicao`, `test_status_stamp`, `test_stream_imagem`, `test_sublinhado`, `test_winansi` | — | `acentos`, `aes128`, `aes128_ida_volta`, `aes256`, `aes256_ida_volta`, `barcode_code128`, `barcode_ean13`, `boleto`, `carimbo`, `carimbo_status`, `cifrado`, `complexo`, `comprimido`, `decifrado`, `extract`, `formas`, `imagem_blob`, `marca_dagua`, `merge`, `overlay_img`, `overlay_opcoes`, `png_alfa`, `png_entrelacado`, `png_grande`, `qrcode_pix`, `simples`, `status`, `ticket` |
| `Reset` | `diag_password`, `diag_winansi`, `diag_xrefstm`, `test_carimbo`, `test_ciclo_saida`, `test_compat_legado`, `test_core`, `test_cursor_margens`, `test_desenho`, `test_fonte_texto`, `test_fontes_truetype`, `test_geracao_basica`, `test_leitura_paginas`, `test_leitura_pdf`, `test_manipulacao_completa`, `test_marca_dagua`, `test_mesclar_dividir`, `test_metadados_config`, `test_paginas_girar_remover`, `test_regressoes_revisao`, `test_saida_modificada`, `test_seguranca`, `test_sobreposicao`, `test_status_stamp`, `test_stream_imagem`, `test_sublinhado`, `test_winansi` | — | `acentos`, `aes128`, `aes128_ida_volta`, `aes256`, `aes256_ida_volta`, `arvore_aninhada`, `barcode_code128`, `barcode_ean13`, `boleto`, `carimbo`, `carimbo_status`, `cifrado`, `complexo`, `comprimido`, `decifrado`, `extract`, `formas`, `homonimos_classica`, `homonimos_mescla`, `homonimos_xref`, `imagem_blob`, `marca_dagua`, `merge`, `objstm`, `objstm_cifrado`, `objstm_ida_volta`, `overlay_img`, `overlay_opcoes`, `png_alfa`, `png_entrelacado`, `png_grande`, `qrcode_pix`, `rotacao_herdada`, `simples`, `status`, `ticket`, `xref_predictor` |
| `IsInitialized` | `test_compat_legado`, `test_geracao_basica` | — | — |
| `AddTTFFont` | `test_fontes_truetype` | `test_fontes_truetype` | — |
| `LoadTTFFromFile` | `test_fontes_truetype` | `test_fontes_truetype` | — |
| `IsTTFFontLoaded` | `test_fontes_truetype` | — | — |
| `GetTTFFontInfo` | `test_fontes_truetype` | `test_fontes_truetype` | — |
| `ClearTTFFontCache` | `test_fontes_truetype` | — | — |
| `UTF8ToPDFString` | `test_fonte_texto` | — | — |
| `GetCurrentFontSize` | `test_fonte_texto` | — | — |
| `GetCurrentFontStyle` | `test_fonte_texto` | — | — |
| `GetCurrentFontFamily` | `test_fonte_texto`, `test_fontes_truetype` | — | — |
| `SetDash` | `test_desenho` | — | — |
| `GetLineSpacing` | `test_fonte_texto` | — | — |
| `SetLineSpacing` | `test_fonte_texto` | — | — |
| `Poly` | — | — | `ticket` |
| `Triangle` | `test_desenho` | `test_desenho` | `formas` |
| `SetLineDashPattern` | `test_desenho` | — | — |
| `Ln` | `test_cursor_margens`, `test_seguranca` | — | `complexo` |
| `GetX` | `test_cursor_margens`, `test_fonte_texto` | — | — |
| `SetX` | `test_cursor_margens` | — | `carimbo_status` |
| `GetY` | `test_cursor_margens`, `test_fonte_texto` | — | — |
| `SetY` | `test_cursor_margens` | — | — |
| `SetXY` | `test_core`, `test_cursor_margens`, `test_fonte_texto` | — | `boleto`, `carimbo`, `carimbo_status`, `complexo`, `comprimido`, `formas`, `ticket` |
| `SetHeaderProc` | `test_compat_legado`, `test_core` | — | — |
| `SetFooterProc` | `test_compat_legado`, `test_core`, `test_regressoes_revisao` | — | — |
| `SetMargins` | `test_cursor_margens` | — | `complexo` |
| `SetLeftMargin` | `test_cursor_margens` | — | — |
| `SetTopMargin` | `test_cursor_margens` | — | — |
| `SetRightMargin` | `test_cursor_margens` | — | — |
| `SetAutoPageBreak` | `test_cursor_margens` | — | `complexo` |
| `SetDisplayMode` | `test_metadados_config` | `test_metadados_config` | — |
| `SetCompression` | `test_metadados_config`, `test_status_stamp` | — | `comprimido` |
| `SetTitle` | `test_mesclar_dividir`, `test_metadados_config`, `test_saida_modificada` | — | `boleto`, `carimbo`, `carimbo_status`, `complexo`, `ticket` |
| `SetSubject` | `test_metadados_config` | — | `complexo` |
| `SetAuthor` | `test_mesclar_dividir`, `test_metadados_config`, `test_regressoes_revisao`, `test_saida_modificada` | — | `boleto`, `carimbo`, `complexo`, `ticket` |
| `SetKeywords` | `test_regressoes_revisao` | — | `complexo` |
| `SetCreator` | `test_metadados_config` | — | `complexo` |
| `SetAliasNbPages` | `test_core` | — | — |
| `Header` | `test_ciclo_saida` | — | — |
| `Footer` | `test_ciclo_saida` | — | — |
| `PageNo` | `test_cursor_margens` | — | — |
| `SetDrawColor` | `test_geracao_basica` | — | `boleto`, `carimbo`, `complexo`, `ticket` |
| `SetFillColor` | `test_geracao_basica` | — | `carimbo`, `carimbo_status`, `complexo`, `formas`, `ticket` |
| `SetTextColor` | `test_geracao_basica` | — | `carimbo`, `carimbo_status`, `complexo`, `ticket` |
| `SetLineWidth` | — | — | `boleto`, `carimbo`, `complexo`, `ticket` |
| `Line` | `test_core`, `test_desenho`, `test_geracao_basica` | — | `boleto`, `carimbo`, `complexo` |
| `Rect` | `test_geracao_basica` | — | `boleto`, `carimbo`, `carimbo_status`, `complexo`, `ticket` |
| `AddLink` | `test_regressoes_revisao` | — | — |
| `SetLink` | `test_regressoes_revisao` | — | — |
| `Link` | `test_metadados_config`, `test_regressoes_revisao` | — | — |
| `Text` | `test_fonte_texto` | — | — |
| `AcceptPageBreak` | `test_cursor_margens` | — | — |
| `AddFont` | `test_fonte_texto` | — | — |
| `SetFont` | `diag_password`, `diag_winansi`, `test_ciclo_saida`, `test_compat_legado`, `test_core`, `test_cursor_margens`, `test_desenho`, `test_fonte_texto`, `test_fontes_truetype`, `test_geracao_basica`, `test_leitura_paginas`, `test_leitura_pdf`, `test_manipulacao_completa`, `test_marca_dagua`, `test_mesclar_dividir`, `test_metadados_config`, `test_paginas_girar_remover`, `test_regressoes_revisao`, `test_saida_modificada`, `test_seguranca`, `test_sobreposicao`, `test_status_stamp`, `test_stream_imagem`, `test_sublinhado`, `test_winansi` | `test_fontes_truetype`, `test_geracao_basica` | `acentos`, `aes128`, `aes128_ida_volta`, `aes256`, `aes256_ida_volta`, `boleto`, `carimbo`, `carimbo_status`, `cifrado`, `complexo`, `comprimido`, `decifrado`, `extract`, `formas`, `imagem_blob`, `marca_dagua`, `merge`, `overlay_img`, `overlay_opcoes`, `png_alfa`, `png_entrelacado`, `png_grande`, `simples`, `status`, `ticket` |
| `GetStringWidth` | `diag_winansi`, `test_fontes_truetype`, `test_status_stamp`, `test_sublinhado`, `test_winansi` | — | — |
| `SetFontSize` | `test_fonte_texto` | — | — |
| `Cell` | `diag_password`, `diag_winansi`, `test_ciclo_saida`, `test_compat_legado`, `test_core`, `test_cursor_margens`, `test_fontes_truetype`, `test_geracao_basica`, `test_leitura_paginas`, `test_leitura_pdf`, `test_manipulacao_completa`, `test_marca_dagua`, `test_mesclar_dividir`, `test_metadados_config`, `test_paginas_girar_remover`, `test_regressoes_revisao`, `test_saida_modificada`, `test_seguranca`, `test_sobreposicao`, `test_status_stamp`, `test_stream_imagem`, `test_sublinhado`, `test_winansi` | — | `acentos`, `aes128`, `aes128_ida_volta`, `aes256`, `aes256_ida_volta`, `boleto`, `carimbo`, `carimbo_status`, `cifrado`, `complexo`, `comprimido`, `decifrado`, `extract`, `formas`, `imagem_blob`, `marca_dagua`, `merge`, `overlay_img`, `overlay_opcoes`, `png_alfa`, `png_entrelacado`, `png_grande`, `simples`, `status`, `ticket` |
| `MultiCell` | `test_geracao_basica`, `test_sublinhado`, `test_winansi` | — | `complexo` |
| `Write` | `test_geracao_basica`, `test_winansi` | — | — |
| `CellRotated` | `test_fonte_texto` | `test_fonte_texto` | — |
| `WriteRotated` | `test_fonte_texto` | `test_fonte_texto` | — |
| `image` | `test_ciclo_saida` | `test_ciclo_saida` | — |
| `ImageFromBlob` | `test_stream_imagem` | `test_stream_imagem` | `imagem_blob` |
| `Output` | `test_ciclo_saida` | `test_ciclo_saida` | — |
| `ReturnBlob` | `test_compat_legado` | — | — |
| `OutputBlob` | `diag_password`, `diag_winansi`, `test_ciclo_saida`, `test_compat_legado`, `test_core`, `test_desenho`, `test_fonte_texto`, `test_fontes_truetype`, `test_geracao_basica`, `test_leitura_paginas`, `test_leitura_pdf`, `test_manipulacao_completa`, `test_marca_dagua`, `test_mesclar_dividir`, `test_metadados_config`, `test_paginas_girar_remover`, `test_regressoes_revisao`, `test_saida_modificada`, `test_seguranca`, `test_sobreposicao`, `test_status_stamp`, `test_stream_imagem`, `test_sublinhado`, `test_winansi` | `test_geracao_basica`, `test_regressoes_revisao`, `test_winansi` | `acentos`, `aes128`, `aes128_ida_volta`, `aes256`, `aes256_ida_volta`, `barcode_code128`, `barcode_ean13`, `boleto`, `carimbo`, `carimbo_status`, `cifrado`, `complexo`, `comprimido`, `decifrado`, `extract`, `formas`, `imagem_blob`, `marca_dagua`, `merge`, `overlay_img`, `overlay_opcoes`, `png_alfa`, `png_entrelacado`, `png_grande`, `qrcode_pix`, `simples`, `status`, `ticket` |
| `OutputFile` | `test_ciclo_saida` | `test_ciclo_saida` | — |
| `OpenPDF` | `test_compat_legado` | — | — |
| `ClosePDF` | `test_ciclo_saida` | — | — |
| `AddPage` | `diag_password`, `diag_winansi`, `test_ciclo_saida`, `test_compat_legado`, `test_core`, `test_cursor_margens`, `test_desenho`, `test_fonte_texto`, `test_fontes_truetype`, `test_geracao_basica`, `test_leitura_paginas`, `test_leitura_pdf`, `test_manipulacao_completa`, `test_marca_dagua`, `test_mesclar_dividir`, `test_metadados_config`, `test_paginas_girar_remover`, `test_regressoes_revisao`, `test_saida_modificada`, `test_seguranca`, `test_sobreposicao`, `test_status_stamp`, `test_stream_imagem`, `test_sublinhado`, `test_winansi` | `test_geracao_basica` | `acentos`, `aes128`, `aes128_ida_volta`, `aes256`, `aes256_ida_volta`, `barcode_code128`, `barcode_ean13`, `boleto`, `carimbo`, `carimbo_status`, `cifrado`, `complexo`, `comprimido`, `decifrado`, `extract`, `formas`, `imagem_blob`, `marca_dagua`, `merge`, `overlay_img`, `overlay_opcoes`, `png_alfa`, `png_entrelacado`, `png_grande`, `qrcode_pix`, `simples`, `status`, `ticket` |
| `SetPage` | `test_core`, `test_geracao_basica` | — | — |
| `GetCurrentPage` | `test_geracao_basica` | — | — |
| `fpdf` | `test_compat_legado` | — | — |
| `Error` | `test_ciclo_saida` | `test_ciclo_saida` | — |
| `DebugEnabled` | `diag_password` | — | — |
| `DebugDisabled` | `diag_password` | — | — |
| `GetScaleFactor` | `test_cursor_margens`, `test_sublinhado` | — | — |
| `getImageFromUrl` | — | — | — |
| `SetLogLevel` | `diag_password`, `test_leitura_paginas`, `test_metadados_config` | — | — |
| `GetLogLevel` | `test_metadados_config` | — | — |
| `SetDocumentConfig` | `test_metadados_config` | — | — |
| `GetDocumentMetadata` | `test_metadados_config` | — | — |
| `GetPageInfo` | `test_leitura_paginas`, `test_manipulacao_completa` | `test_leitura_paginas` | `arvore_aninhada`, `rotacao_herdada` |
| `AddQRCode` | `test_core` | — | `complexo`, `qrcode_pix`, `ticket` |
| `AddBarcode` | `test_core` | `test_core` | `barcode_code128`, `barcode_ean13`, `boleto`, `complexo`, `ticket` |
| `LoadPDF` | `diag_xrefstm`, `test_core`, `test_leitura_paginas`, `test_leitura_pdf`, `test_manipulacao_completa`, `test_marca_dagua`, `test_mesclar_dividir`, `test_paginas_girar_remover`, `test_regressoes_revisao`, `test_saida_modificada`, `test_seguranca`, `test_sobreposicao`, `test_status_stamp` | `diag_xrefstm`, `test_seguranca` | `arvore_aninhada`, `carimbo_status`, `homonimos_classica`, `marca_dagua`, `objstm`, `overlay_img`, `overlay_opcoes`, `png_alfa`, `png_entrelacado`, `png_grande`, `rotacao_herdada`, `status` |
| `GetPageCount` | `diag_xrefstm`, `test_core`, `test_leitura_paginas`, `test_leitura_pdf`, `test_manipulacao_completa`, `test_paginas_girar_remover`, `test_seguranca` | `test_leitura_paginas`, `test_seguranca` | `arvore_aninhada` |
| `GetPDFInfo` | `test_leitura_pdf` | — | — |
| `RotatePage` | `test_core`, `test_leitura_paginas`, `test_manipulacao_completa`, `test_paginas_girar_remover`, `test_saida_modificada`, `test_status_stamp` | `test_leitura_paginas` | `arvore_aninhada`, `status` |
| `RemovePage` | `test_core`, `test_manipulacao_completa`, `test_mesclar_dividir`, `test_paginas_girar_remover`, `test_saida_modificada` | `test_paginas_girar_remover` | — |
| `GetActivePageCount` | `test_paginas_girar_remover`, `test_saida_modificada` | `test_paginas_girar_remover` | — |
| `IsPageRemoved` | `test_manipulacao_completa`, `test_paginas_girar_remover` | — | — |
| `IsPDFModified` | `test_marca_dagua`, `test_paginas_girar_remover`, `test_saida_modificada`, `test_status_stamp` | — | — |
| `AddWatermark` | `test_manipulacao_completa`, `test_marca_dagua`, `test_regressoes_revisao`, `test_saida_modificada`, `test_status_stamp` | `test_marca_dagua` | `marca_dagua`, `rotacao_herdada` |
| `GetWatermarks` | `test_manipulacao_completa`, `test_marca_dagua`, `test_saida_modificada` | `test_marca_dagua` | — |
| `OutputModifiedPDF` | `diag_xrefstm`, `test_core`, `test_manipulacao_completa`, `test_mesclar_dividir`, `test_regressoes_revisao`, `test_saida_modificada`, `test_status_stamp` | `test_core`, `test_saida_modificada` | `arvore_aninhada`, `carimbo_status`, `homonimos_classica`, `marca_dagua`, `objstm`, `overlay_img`, `overlay_opcoes`, `png_alfa`, `png_entrelacado`, `png_grande`, `rotacao_herdada`, `status` |
| `ClearPDFCache` | `diag_password`, `diag_xrefstm`, `test_core`, `test_leitura_paginas`, `test_manipulacao_completa`, `test_marca_dagua`, `test_mesclar_dividir`, `test_paginas_girar_remover`, `test_regressoes_revisao`, `test_saida_modificada`, `test_seguranca`, `test_sobreposicao`, `test_status_stamp` | — | `acentos`, `arvore_aninhada`, `boleto`, `carimbo`, `carimbo_status`, `comprimido`, `extract`, `formas`, `homonimos_classica`, `homonimos_mescla`, `homonimos_xref`, `imagem_blob`, `marca_dagua`, `merge`, `objstm`, `objstm_cifrado`, `objstm_ida_volta`, `overlay_img`, `overlay_opcoes`, `png_alfa`, `png_entrelacado`, `png_grande`, `rotacao_herdada`, `status`, `ticket`, `xref_predictor` |
| `FlateDecode` | `diag_inflate` | — | — |
| `FlateEncode` | `diag_deflate` | — | — |
| `OverlayText` | `diag_xrefstm`, `test_manipulacao_completa`, `test_saida_modificada`, `test_sobreposicao` | `test_sobreposicao` | `homonimos_classica`, `marca_dagua`, `objstm`, `overlay_opcoes` |
| `OverlayImage` | `test_manipulacao_completa`, `test_saida_modificada`, `test_sobreposicao` | `test_saida_modificada`, `test_sobreposicao` | `overlay_img`, `png_alfa`, `png_entrelacado`, `png_grande` |
| `GetOverlays` | `test_manipulacao_completa`, `test_sobreposicao` | `test_sobreposicao` | — |
| `RemoveOverlay` | `test_manipulacao_completa`, `test_sobreposicao` | `test_sobreposicao` | — |
| `ClearOverlays` | `test_manipulacao_completa`, `test_sobreposicao` | — | — |
| `LoadPDFWithID` | `diag_xrefstm`, `test_core`, `test_manipulacao_completa`, `test_mesclar_dividir`, `test_seguranca` | `test_mesclar_dividir`, `test_seguranca` | `extract`, `homonimos_mescla`, `homonimos_xref`, `merge`, `xref_predictor` |
| `GetLoadedPDFs` | `test_manipulacao_completa`, `test_mesclar_dividir` | — | — |
| `UnloadPDF` | `test_core`, `test_manipulacao_completa`, `test_mesclar_dividir`, `test_seguranca` | — | — |
| `MergePDFs` | `test_core`, `test_manipulacao_completa`, `test_mesclar_dividir` | `test_mesclar_dividir` | `homonimos_mescla`, `merge` |
| `SplitPDF` | `test_core`, `test_manipulacao_completa`, `test_mesclar_dividir` | `test_core`, `test_mesclar_dividir` | — |
| `ExtractPages` | `diag_xrefstm`, `test_core`, `test_manipulacao_completa`, `test_mesclar_dividir` | `test_core`, `test_mesclar_dividir` | `extract`, `homonimos_xref`, `xref_predictor` |
| `EncryptPDF` | `diag_password`, `test_regressoes_revisao`, `test_seguranca` | `test_seguranca` | `aes128`, `aes128_ida_volta`, `aes256`, `aes256_ida_volta`, `cifrado`, `decifrado`, `objstm_cifrado`, `objstm_ida_volta` |
| `DecryptPDF` | `diag_password`, `test_seguranca` | `test_seguranca` | `aes128_ida_volta`, `aes256_ida_volta`, `decifrado`, `objstm_ida_volta` |
| `IsEncrypted` | `test_seguranca` | — | — |
| `GetSecurityInfo` | `diag_password`, `test_seguranca` | — | — |
| `SetEncryption` | `test_seguranca` | `test_seguranca` | — |
| `SetPDFVersion` | `test_metadados_config` | — | — |
| `GetPDFVersion` | `test_metadados_config` | — | — |
| `SetPermissions` | `test_seguranca` | `test_seguranca` | — |
| `StampPDF` | `test_carimbo`, `test_metadados_config`, `test_status_stamp` | `test_carimbo` | `carimbo` |
| `GetStampInfo` | `test_carimbo` | `test_carimbo` | `carimbo` |
| `VerifyStamp` | `test_carimbo`, `test_metadados_config`, `test_status_stamp` | — | `carimbo` |
| `StatusStamp` | `test_status_stamp` | — | `carimbo_status`, `status` |
| `AddStatusStamp` | `test_saida_modificada`, `test_status_stamp` | — | `carimbo_status`, `status` |

## PL_FPDF_UTIL

| API | Testes · Tests | Caso negativo · Negative case | Leitor independente · Independent reader |
|-----|----------------|-------------------------------|------------------------------------------|
| `qr_matriz` | só via `PL_FPDF` · only through `PL_FPDF` | — | — |
| `bc_padrao` | só via `PL_FPDF` · only through `PL_FPDF` | — | — |
| `inflate` | só via `PL_FPDF` · only through `PL_FPDF` | — | — |
| `deflate` | só via `PL_FPDF` · only through `PL_FPDF` | — | — |
| `hex_do_byte` | só via `PL_FPDF` · only through `PL_FPDF` | — | — |
| `crypto_md5` | só via `PL_FPDF` · only through `PL_FPDF` | — | — |
| `crypto_rc4` | só via `PL_FPDF` · only through `PL_FPDF` | — | — |
| `crypto_rc4_blob` | só via `PL_FPDF` · only through `PL_FPDF` | — | — |
| `crypto_autoteste` | só via `PL_FPDF` · only through `PL_FPDF` | — | — |
| `aes_cbc_cifrar` | só via `PL_FPDF` · only through `PL_FPDF` | — | — |
| `aes_cbc_cifrar_raw` | só via `PL_FPDF` · only through `PL_FPDF` | — | — |
| `aes_cbc_decifrar` | só via `PL_FPDF` · only through `PL_FPDF` | — | — |
| `aes_cbc_decifrar_raw` | só via `PL_FPDF` · only through `PL_FPDF` | — | — |
| `aes_chave_objeto` | só via `PL_FPDF` · only through `PL_FPDF` | — | — |
| `aes_iv` | só via `PL_FPDF` · only through `PL_FPDF` | — | — |
| `aes_valores_r6` | só via `PL_FPDF` · only through `PL_FPDF` | — | — |
| `aes_verificar_r6` | só via `PL_FPDF` · only through `PL_FPDF` | — | — |
| `aes_autoteste` | só via `PL_FPDF` · only through `PL_FPDF` | — | — |
| `sha256_digest` | só via `PL_FPDF` · only through `PL_FPDF` | — | — |
| `sha256_continua` | só via `PL_FPDF` · only through `PL_FPDF` | — | — |
| `hmac_sha256` | só via `PL_FPDF` · only through `PL_FPDF` | — | — |
| `sha256_autoteste` | só via `PL_FPDF` · only through `PL_FPDF` | — | — |

## Sem teste · Untested

- `PL_FPDF.getImageFromUrl`
