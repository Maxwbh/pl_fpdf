# PL_FPDF — Complete Usage Reference

**Version:** 3.4.0 | **Oracle:** 19c+ | **Licence:** MIT

> The official guide to everything PL_FPDF does: what each API is for and how to call it.
> Browsable version on the site: [maxwbh.github.io/pl_fpdf/en/api.html](https://maxwbh.github.io/pl_fpdf/en/api.html) ·
> Versão em português: [DOCUMENTATION.md](DOCUMENTATION.md)

## Index

1. [Installation and life cycle](#1-installation-and-life-cycle)
2. [Pages and positioning](#2-pages-and-positioning)
3. [Fonts and UTF-8](#3-fonts-and-utf-8)
4. [Writing text](#4-writing-text)
5. [Colours and drawing](#5-colours-and-drawing)
6. [Images](#6-images)
7. [Links](#7-links)
8. [Header and footer](#8-header-and-footer)
9. [QR Code and barcode](#9-qr-code-and-barcode)
10. [Metadata and document configuration](#10-metadata-and-document-configuration)
11. [Output (producing the PDF)](#11-output-producing-the-pdf)
12. [Editing an existing PDF](#12-editing-an-existing-pdf)
13. [Overlays (text/image on top of an existing PDF)](#13-overlays)
14. [Multi-PDF: merge, split and extraction](#14-multi-pdf-merge-split-and-extraction)
15. [Security and encryption](#15-security-and-encryption)
16. [Integrity stamp](#16-integrity-stamp)
17. [Status stamp](#17-status-stamp)
18. [Diagnostics and utilities](#18-diagnostics-and-utilities)
19. [Migrating between versions](#19-migrating-between-versions)
20. [Error codes](#20-error-codes)

---

## How to pass parameters

Every API accepts both PL/SQL notations:

```sql
-- Positional (the order of the signature)
PL_FPDF.Cell(0, 10, 'Hello', '1', 1, 'C');

-- Named (recommended: readable and immune to a change of order)
PL_FPDF.Cell(
  pw      => 0,        -- width; 0 = up to the right margin
  ph      => 10,       -- cell height
  ptxt    => 'Hello',
  pborder => '1',      -- '0' | '1' | any combination of 'L','T','R','B'
  pln     => 1,        -- 0 = cursor to the right | 1 = next line | 2 = below
  palign  => 'C'       -- 'L' | 'C' | 'R'
);

-- Mixed (positional first, named afterwards)
PL_FPDF.Cell(0, 10, 'Hello', palign => 'C');
```

Conventions that recur throughout the library:

| Convention | Meaning | Example |
|-----------|-------------|---------|
| Parameter with a `DEFAULT` | May be omitted | `AddPage()` = `AddPage(NULL, NULL, 0)` |
| Colours `r, g, b` | RGB 0–255; `r` alone = shade of grey | `SetFillColor(230, 230, 230)` |
| Measurements | In the unit given to `Init` (mm, cm, pt, in); width/height `0` = automatic/proportional | `Cell(0, 10, ...)`, `Image(..., pWidth => 40, pHeight => 0)` |
| Page ranges as `VARCHAR2` | Lists and intervals; `'ALL'` = every page; `'21-'` = to the end | `'1,3-5,10'` |
| Options in a `JSON_OBJECT_T` | Optional keys; absent ones take the default | `l_op.put('opacity', 0.5)` |
| Overlay coordinates | PDF points (1 pt = 1/72"), Y counting upwards | `OverlayText(1, 'OK', 400, 700)` |
| Booleans | PL/SQL `TRUE`/`FALSE` | `SetAutoPageBreak(TRUE, 15)` |

---

## 1. Installation and life cycle

Installing, checking the installation, granting access to other schemas,
upgrading and uninstalling: [INSTALLATION_EN.md](INSTALLATION_EN.md). In short,
download `dist/pl_fpdf_install.sql` and run it — a single file, with both
packages in dependency order, and plain SQL only.

```sql
-- Check: the version shows in the Output tab (in SQL*Plus, SET SERVEROUTPUT ON).
-- Not in a SELECT: a package constant is only readable from PL/SQL (PLS-221)
BEGIN
  DBMS_OUTPUT.PUT_LINE(PL_FPDF.co_version);  -- 3.4.0
END;
/

-- Both objects must come out VALID
SELECT object_name, object_type, status FROM user_objects
 WHERE object_name IN ('PL_FPDF', 'PL_FPDF_UTIL');
```

### Init — start a new document

```sql
PL_FPDF.Init(
  p_orientation => 'P',      -- 'P' portrait | 'L' landscape
  p_unit        => 'mm',     -- 'mm', 'cm', 'pt', 'in'
  p_format      => 'A4',     -- 'A4', 'A3', 'A5', 'Letter', 'Legal'
  p_encoding    => 'UTF-8'
);
```

Every document starts with `Init`. The state lives in the session (package-only,
no tables).

### Reset — clear everything

```sql
PL_FPDF.Reset;  -- frees temporary CLOBs and clears the state
```

Use it at the end of long-running jobs, or between documents in a loop.

### IsInitialized

```sql
IF NOT PL_FPDF.IsInitialized THEN PL_FPDF.Init; END IF;
```

---

## 2. Pages and positioning

| API | What it does |
|-----|-----------|
| `AddPage(p_orientation, p_format, p_rotation)` | New page; NULL parameters inherit from `Init`. Rotation: 0/90/180/270 |
| `SetPage(p_page_number)` | Go back to an existing page in order to write on it |
| `GetCurrentPage` / `PageNo` | Active page / running total |
| `SetMargins(left, top, right)` | Margins; also `SetLeftMargin`, `SetTopMargin`, `SetRightMargin` |
| `SetAutoPageBreak(pauto, pMargin)` | Automatic break on reaching the bottom margin |
| `Ln(h)` | Line break (height `h`, or the last one used) |
| `GetX`/`SetX`, `GetY`/`SetY`, `SetXY` | Writing cursor, in document units |

```sql
PL_FPDF.Init(p_orientation => 'P', p_unit => 'mm', p_format => 'A4');

PL_FPDF.SetMargins(
  left  => 20,                 -- left margin (mm, the Init unit)
  top   => 15,                 -- top margin
  right => 20                  -- omitted/-1 = same as the left one
);
PL_FPDF.SetAutoPageBreak(
  pauto   => TRUE,             -- break automatically on reaching the end
  pMargin => 15                -- distance from the bottom edge that triggers the break
);

PL_FPDF.AddPage;                                 -- page 1 (inherits everything from Init)
PL_FPDF.AddPage(p_orientation => 'L');           -- page 2 in landscape
PL_FPDF.AddPage(p_format => 'A5', p_rotation => 90);  -- page 3: A5, rotated

PL_FPDF.SetPage(1);            -- go back to writing on page 1
PL_FPDF.SetXY(x => 20, y => 40);   -- position the cursor
```

---

## 3. Fonts and UTF-8

### Standard fonts

```sql
PL_FPDF.SetFont('Arial', 'B', 16);   -- family, style ('', 'B', 'I', 'BI', 'U'), size in pt
PL_FPDF.SetFontSize(11);             -- change the size only
```

Core families: `Arial/Helvetica`, `Times`, `Courier`, `Symbol`, `ZapfDingbats`.

### TrueType fonts (full accents, corporate fonts)

```sql
-- Load a TTF from a BLOB (e.g. an assets table)
PL_FPDF.AddTTFFont(
  p_font_name => 'Roboto',
  p_font_blob => l_ttf_blob,
  p_encoding  => 'UTF-8',
  p_embed     => TRUE        -- embed it in the PDF
);

-- Or straight from an Oracle DIRECTORY
PL_FPDF.LoadTTFFromFile('Roboto', 'Roboto-Regular.ttf', 'FONTS_DIR');

PL_FPDF.SetFont('Roboto', '', 12);
```

Helpers: `IsTTFFontLoaded(name)`, `GetTTFFontInfo(name)`, `ClearTTFFontCache`.

### Accented text

With the standard PDF fonts — Helvetica, Times, Courier — accented text comes
out right with no call at all: the conversion to the encoding the document
declares happens on the way out.

```sql
PL_FPDF.SetFont('Helvetica', '', 12);
PL_FPDF.Cell(0, 10, 'Endereço de cobrança - São Paulo');
```

The reach is WinAnsi's: the western latin scripts, plus euro, em dash, curly
quotes and the like. A character outside that range — an ideograph, an emoji —
is **rejected** with `ORA-20203` and its position, rather than silently
becoming `?`. For those scripts, embed a TrueType font with
[AddTTFFont](API_REFERENCE_EN.md#addttffont).

---

## 4. Writing text

### Cell — rectangular block (the most used API)

```sql
PL_FPDF.Cell(
  pw      => 0,          -- width (0 = up to the right margin)
  ph      => 10,         -- height
  ptxt    => 'Hello!',
  pborder => '1',        -- '0' none, '1' a frame, or 'LTRB' combined
  pln     => 1,          -- 0 = cursor to the right | 1 = next line | 2 = below
  palign  => 'C',        -- 'L', 'C', 'R'
  pfill   => 0,          -- 1 = fill with the SetFillColor colour
  plink   => ''          -- URL or internal link
);
```

### MultiCell — paragraph with automatic wrapping

```sql
l_lines := PL_FPDF.MultiCell(0, 6, l_long_text, '1', 'J');  -- returns the line count
-- or the procedure version, which returns nothing
```

### Write — flowing text (inline, HTML-like)

```sql
PL_FPDF.Write(6, 'Text that carries on ');
PL_FPDF.SetFont('Arial','B');
PL_FPDF.Write(6, 'in bold');
```

### Rotated text

```sql
PL_FPDF.CellRotated(40, 10, 'VERTICAL', p_rotation => 90);   -- 0/90/180/270
PL_FPDF.WriteRotated(6, 'No diagonals; right angles only', p_rotation => 270);
```

### Others

| API | Use |
|-----|-----|
| `Text(px, py, ptxt)` | Text at an absolute position, without moving the cursor |
| `GetStringWidth(pstr)` | Width of the text in the current font (to centre or measure) |
| `SetLineSpacing(pls)` / `GetLineSpacing` | Line spacing |

---

## 5. Colours and drawing

```sql
PL_FPDF.SetDrawColor(200, 0, 0);      -- stroke (RGB 0-255)
PL_FPDF.SetFillColor(240, 240, 240);  -- fill
PL_FPDF.SetTextColor(0, 0, 0);        -- text
PL_FPDF.SetLineWidth(0.5);

PL_FPDF.Line(10, 30, 200, 30);
PL_FPDF.Rect(10, 40, 60, 25, 'DF');   -- '' outline | 'F' filled | 'DF' both
PL_FPDF.Triangle(50, 100, 20, 'up', 'D');  -- pointing up, outline only
                                      -- (the 4th argument is the ORIENTATION,
                                      --  the 5th is the style)
PL_FPDF.Poly(l_points, TRUE, 'D');    -- polygon from a table of points

PL_FPDF.SetDash(2, 2);                       -- simple dashes
PL_FPDF.SetLineDashPattern('[3 2] 0');       -- native PDF pattern
```

---

## 6. Images

```sql
PL_FPDF.Image(
  pFile   => 'logo.png',    -- file name (in a DIRECTORY) or a registered URL
  pX      => 10,            -- X position in the document unit
  pY      => 10,            -- Y position
  pWidth  => 40,            -- width; 0 = derive it from the height
  pHeight => 0,             -- height; 0 = keep the width's aspect ratio
  pType   => NULL,          -- 'PNG' | 'JPG' | NULL = auto-detect
  pLink   => NULL           -- optional URL/internal link (a clickable image)
);

-- An image fetched from a URL (via UTL_HTTP)
l_img := PL_FPDF.getImageFromUrl('https://example.com/logo.png');
```

Formats: **PNG** and **JPEG**. On this path, the one that builds the
document, a PNG must have no alpha channel, no interlacing and at most 8 bits
per component; the others are refused with `ORA-20100`. For those, re-save the
image or use the overlay, below, which accepts them.

### What the image overlay accepts

`OverlayImage` (section 13) takes the BLOB directly and covers more cases:

| Case | How it comes out |
|------|----------|
| JPEG | goes in whole, `/DCTDecode` — the reader is what decodes it |
| PNG in RGB, grey or indexed | passes straight through, compressed, from 1 to **16** bits |
| PNG with an **alpha channel** | the transparency becomes an `/SMask`, because PDF does not keep it inside the pixel |
| **Interlaced** PNG (Adam7) | the seven passes are reassembled |

The last two require reprocessing the pixels, and the image comes out
**uncompressed** — the file grows. That path has a ceiling of **4 megapixels**;
above it `ORA-20823` asks for the image to be saved again without alpha (or
flattened onto a background) and without interlacing.

Still refused: interlaced with fewer than 8 bits per component, and indexed
**and** interlaced at the same time.

---

## 7. Links

```sql
PL_FPDF.Cell(60, 8, 'Website', plink => 'https://maxwbh.github.io/pl_fpdf/');
PL_FPDF.Link(10, 10, 50, 12, 'https://...');   -- an arbitrary clickable area
```

**URL links only.** Internal links -- which would jump to another page of the
same document -- are **not supported**: `AddLink`, `SetLink` and a numeric
`plink` all raise `ORA-20601`. The internal destination (`/Dest`) was never
written to the file: the fragment that would write it was commented out in the
original port and never came back, and emitting it as it stood produced a
malformed PDF that readers refuse. `AddLink` itself had failed with `ORA-06531`
since the first version, because the internal collection was never initialised
-- that is, the function never once worked. Since 3.4.0 all three refuse with a
message that says what to use instead, rather than writing a broken file or
failing with no explanation.

One note on the clickable area: there is **one per page**. A second `Link` call
on the same page replaces the first.

---

## 8. Header and footer

Register procedures of your own to run on every page:

```sql
-- In your package:
PROCEDURE my_header(p1 IN VARCHAR2, p2 IN VARCHAR2) IS ...
PROCEDURE my_footer IS
BEGIN
  PL_FPDF.SetY(-15);
  PL_FPDF.SetFont('Arial','I',8);
  PL_FPDF.Cell(0, 10, 'Page ' || PL_FPDF.PageNo || '/{nb}', 0, 0, 'C');
END;

-- When generating:
-- tv4000a is an associative array indexed by the parameter NAME:
-- declare a variable and fill it by key (there is no tv4000a(...) constructor).
--   l_p PL_FPDF.tv4000a;
--   l_p('p_title') := 'Title';
PL_FPDF.SetHeaderProc('my_pkg.my_header', l_p);
PL_FPDF.SetFooterProc('my_pkg.my_footer');
PL_FPDF.SetAliasNbPages;   -- enables the {nb} placeholder = total pages
```

---

## 9. QR Code and barcode

### AddQRCode

```sql
PL_FPDF.AddQRCode(
  p_x => 150, p_y => 20, p_size => 40,
  p_data             => 'https://msbrasil.inf.br',
  p_format           => 'URL',   -- 'TEXT', 'URL', 'PIX', 'VCARD', 'WIFI', 'EMAIL'
  p_error_correction => 'M'      -- 'L'(7%) 'M'(15%) 'Q'(25%) 'H'(30%)
);
```

### AddBarcode

```sql
PL_FPDF.AddBarcode(
  p_x => 30, p_y => 50, p_width => 150, p_height => 20,
  p_code      => 'ABC123456',
  p_type      => 'CODE128',      -- 'CODE128', 'CODE39', 'EAN13', 'EAN8', 'ITF', 'ITF14'
  p_show_text => TRUE
);
```

`ITF` is the one used on the **Brazilian bank Boleto**: plain Interleaved 2 of 5,
any even number of digits, with no symbology check digit — the Boleto's own
control digit sits inside the 44, at position 5. `ITF14` is the particular
14-digit case, which has a check digit of its own.

> **`p_code` arrives ready-made.** `AddBarcode` draws the digits you hand it; it
> does not compute them. Building a Boleto's barcode out of bank, due date,
> amount and free field is a billing rule, and it lives outside this library.

> **Full example:** [`examples/boleto.sql`](../examples/boleto.sql) draws the
> layout of a whole Boleto — two copies, 50 boxes, three Helvetica variants and
> the 44-digit barcode — all in PL/SQL and without a single image.

> **QR and barcode together:** [`examples/ticket.sql`](../examples/ticket.sql)
> draws an event ticket carrying the same code in two symbologies — QR Code and
> Code 39 — across two pages, with colourful panels.

---

## 10. Metadata and document configuration

```sql
PL_FPDF.SetTitle('Monthly Report');
PL_FPDF.SetSubject('Period close');
PL_FPDF.SetAuthor('M&S do Brasil');
PL_FPDF.SetKeywords('report, oracle, pdf');
PL_FPDF.SetCreator('My ERP');

PL_FPDF.SetDisplayMode('fullpage', 'single');  -- initial zoom and layout in the reader
PL_FPDF.SetCompression(TRUE);                  -- compress the page content

-- In one go, via JSON:
PL_FPDF.SetDocumentConfig(JSON_OBJECT_T('{"title":"Report","author":"M&S"}'));

l_meta := PL_FPDF.GetDocumentMetadata;         -- JSON with the current metadata
l_info := PL_FPDF.GetPageInfo(1);              -- page dimensions/rotation
```

---

## 11. Output (producing the PDF)

| API | When to use it |
|-----|-------------|
| `OutputBlob` / `OutputBlob` **RETURN BLOB** | The default: returns the PDF to store in a table, e-mail, feed to APEX and so on |
| `OutputFile(p_filename, p_directory)` | Writes straight into an Oracle DIRECTORY |
| `ReturnBlob(pname, pdest)` | Compatibility with legacy code |
| `Output(pname, pdest)` | Classic FPDF compatibility |

```sql
l_pdf := PL_FPDF.OutputBlob;
INSERT INTO documents (pdf) VALUES (l_pdf);
-- or
PL_FPDF.OutputFile('report.pdf', 'PDF_DIR');
```

### Delivering the PDF to a browser

`Output` with `'I'`, `'D'` or `'S'` **no longer exists** as of 2.x: it raises
`ORA-20306`. Those modes used to send the HTTP headers for you. Now the library
returns the BLOB and **your application is what delivers it** — headers included.

This matters more than it looks. Without `Content-Type: application/pdf`, the
browser may treat the response as HTML and show the **PDF source on screen** —
`%PDF-1.3`, `3 0 obj`, `stream`. It looks like character corruption and it is
not: the file is perfect, it just arrived labelled wrong.

And the symptom misleads because **it may depend on the browser**: when the
type is missing or wrong, some sniff the `%PDF-` signature and fix it
themselves, others obey what was declared — and the behaviour changes from
version to version. The same report may open in one and break in the other, and
the `X-Content-Type-Options: nosniff` header turns sniffing off. Do not rely on
it: send the right `Content-Type`.

**Through the PL/SQL gateway (mod_plsql):**

<!-- exemplo-ilustrativo: needs the OWA gateway and a built document -->
```sql
DECLARE
  l_pdf BLOB;
BEGIN
  -- ... build the document ...
  l_pdf := PL_FPDF.OutputBlob();

  owa_util.mime_header('application/pdf', FALSE);
  htp.p('Content-Length: ' || DBMS_LOB.GETLENGTH(l_pdf));
  htp.p('Content-Disposition: inline; filename="report.pdf"');
  owa_util.http_header_close();
  wpg_docload.download_file(l_pdf);
END;
```

`inline` opens it in the browser; `attachment` forces a download.

**Through ORDS:** declare the handler as a media resource and return
`application/pdf` in the content type column.

**Through Oracle APEX:** see [Oracle APEX integration](#oracle-apex-integration), right below.

Two traps that produce exactly the same symptom:

| | |
|---|---|
| **Writing before the header** | A debugging `htp.p`, or a message from an `EXCEPTION`, goes into the buffer **before** the headers and corrupts the whole response |
| **A wrong `Content-Length`** | If it does not match the real size, or is missing, some browsers go back to guessing the type |

To check in ten seconds: F12 → **Network** tab → reload → click the request →
**Response Headers**. If `Content-Type` is not `application/pdf`, that is it.

### Oracle APEX integration

> **How these samples were checked.** Homologated on Oracle APEX 24.2, with
> ORDS 24.4 and Oracle 19c Autonomous Database (HU-08): opening and downloading the PDF, e-mailing it and storing
> it for later, with the PDF, the HTTP headers and the attachment right. In CI
> they run against *stubs* with APEX's own signatures, so APEX need not be
> installed.

Three patterns cover almost everything: open or download the PDF, send it by
e-mail, and store it for later. One rule applies to all three:

> **The whole document in a single request.** PL_FPDF state lives in the
> database session, and APEX serves each request with a pooled session, which
> may not be the same as the previous one. `Init`, the drawing, `OutputBlob` and
> `Reset` in the same process — never a document started on one click and
> finished on another (the symptom is `ORA-20005`).

If PL_FPDF lives in another schema, the application's *parsing schema* needs
`GRANT EXECUTE` and a synonym — see [Installation §6](INSTALLATION_EN.md#6-using-it-from-another-schema).

**1. Open or download: an "On Demand" Application Process.** In *Shared
Components → Application Processes*, create a `GENERATE_PDF` process, point
*Ajax Callback*, with an application item `AI_ORDER_ID` for the parameter:

<!-- exemplo-ilustrativo: needs an installed APEX -->
```sql
DECLARE
  l_pdf      BLOB;
  l_filename VARCHAR2(200);
BEGIN
  -- First the whole document. If anything fails here, no header has been
  -- written yet, and APEX shows the error as usual.
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.AddPage;
  PL_FPDF.SetFont('Helvetica', 'B', 14);
  PL_FPDF.Cell(0, 10, 'Order ' || :AI_ORDER_ID);
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  -- The file name does not come raw from the client
  l_filename := 'order_' || REGEXP_REPLACE(:AI_ORDER_ID, '[^0-9A-Za-z_-]', '_') || '.pdf';

  sys.htp.init;                                   -- drop whatever is in the buffer
  sys.owa_util.mime_header('application/pdf', FALSE);
  sys.htp.p('Content-Length: ' || DBMS_LOB.GETLENGTH(l_pdf));
  sys.htp.p('Content-Disposition: inline; filename="' || l_filename || '"');
  sys.owa_util.http_header_close;
  sys.wpg_docload.download_file(l_pdf);

  apex_application.stop_apex_engine;              -- APEX renders nothing else
EXCEPTION
  WHEN apex_application.e_stop_apex_engine THEN
    NULL;   -- the normal ending: stop_apex_engine finishes by raising this
  WHEN OTHERS THEN
    PL_FPDF.Reset;
    RAISE;
END;
```

Call it by URL — from a button (*Redirect to URL*), a link, or an `<iframe>` to
show it inside the page:

```
f?p=&APP_ID.:0:&APP_SESSION.:APPLICATION_PROCESS=GENERATE_PDF:::AI_ORDER_ID:123
```

`inline` opens it in the browser; `attachment` forces the download. An On
Demand process does **not inherit** the authorization of the page that calls
it: set the *Authorization Scheme* on the process itself.

The same code works in a page process fired by a button; `stop_apex_engine`
keeps the page from moving on to the *branch*.

**2. Send it by e-mail.** In a page process — no HTTP header at all:

<!-- exemplo-ilustrativo: needs an installed APEX -->
```sql
DECLARE
  l_pdf     BLOB;
  l_mail_id NUMBER;
BEGIN
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.AddPage;
  PL_FPDF.SetFont('Helvetica', '', 12);
  PL_FPDF.Cell(0, 10, 'Your order ' || :P10_ORDER_ID);
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  l_mail_id := apex_mail.send(
    p_to   => :P10_EMAIL,
    p_from => 'no-reply@company.com',
    p_subj => 'Order ' || :P10_ORDER_ID,
    p_body => 'Your order is attached.');

  apex_mail.add_attachment(
    p_mail_id    => l_mail_id,
    p_attachment => l_pdf,
    p_filename   => 'order.pdf',
    p_mime_type  => 'application/pdf');
END;
```

`apex_mail` puts the message in a queue, and it goes out after the page
transaction commits — the process does not `COMMIT`; APEX does.

**3. Store it for later.** Write the BLOB to a table of yours in the same
process (`INSERT ... VALUES (..., l_pdf)`) and serve it with pattern 1, reading
from the table instead of generating. That is the way for a document that must
be reissued identically — an invoice, a contract signed elsewhere.

> The APIs used are APEX's stable ones (`apex_application`, `apex_mail`) and the
> gateway's (`owa_util`, `htp`, `wpg_docload`).

---

## 12. Editing an existing PDF

The flow: `LoadPDF` → inspect/modify → `OutputModifiedPDF`.

It works with PDF 1.0 to 1.4 and also with **PDF 1.5+** — where the
cross-reference is a compressed stream and the objects sit inside *object
streams*. Page content is copied byte for byte, without re-rendering: fonts,
images and annotations arrive intact. There are limits: an encrypted PDF is
refused (`ORA-20867`), and forms and digital signatures are not handled — the
full list is in the
[compatibility guide](COMPATIBILITY_EN.md#5-the-pdf-read-loadpdf-and-manipulation).

<!-- exemplo-ilustrativo: reads from a user's table (documentos) -->
```sql
DECLARE
  l_pdf BLOB;
BEGIN
  SELECT pdf_blob INTO l_pdf FROM documents WHERE id = 1;
  PL_FPDF.LoadPDF(l_pdf);

  DBMS_OUTPUT.PUT_LINE('Pages: ' || PL_FPDF.GetPageCount);
  DBMS_OUTPUT.PUT_LINE(PL_FPDF.GetPDFInfo().to_string);   -- version, metadata…

  PL_FPDF.RotatePage(1, 90);            -- 0/90/180/270
  PL_FPDF.RemovePage(3);                -- logical removal
  PL_FPDF.AddWatermark(
    p_text     => 'CONFIDENTIAL',
    p_opacity  => 0.3,
    p_rotation => 45,
    p_pages    => 'ALL',                -- or '1,3-5'
    p_font     => 'Helvetica',
    p_size     => 48,
    p_color    => 'gray'
  );

  l_pdf := PL_FPDF.OutputModifiedPDF;   -- the final PDF, with the changes
  PL_FPDF.ClearPDFCache;                -- free the memory
END;
```

State queries: `GetActivePageCount`, `IsPageRemoved(n)`, `IsPDFModified`,
`GetWatermarks` (JSON with every watermark applied).

`OutputModifiedPDF` keeps the original's metadata (title, author, subject,
dates): the modified document is still the same document. Links and bookmarks
follow the rule in [section 14](#14-multi-pdf-merge-split-and-extraction).

---

## 13. Overlays

Puts content at exact positions on a loaded PDF (stamps, sign-off marks, logos).
Coordinates in **PDF points** (1 pt = 1/72"), with **Y counting from the bottom**.

### OverlayText

```sql
PL_FPDF.OverlayText(
  p_page_number => 1,
  p_text        => 'APPROVED',
  p_x => 400, p_y => 700,
  p_options     => JSON_OBJECT_T('{
    "font":"Helvetica", "fontSize":24, "color":"FF0000",
    "opacity":0.8, "rotation":0, "align":"left",
    "width":null, "bold":true, "zOrder":100
  }')
);
```

### OverlayImage

```sql
PL_FPDF.OverlayImage(
  p_page_number => 1,
  p_image_blob  => l_logo,        -- JPEG or PNG
  p_x => 450, p_y => 750,
  p_width => 100, p_height => 50, -- NULL = original size
  p_options => JSON_OBJECT_T('{"opacity":0.9,"maintainAspect":true}')
);
```

Management: `GetOverlays(page)` (a JSON list), `RemoveOverlay(id)`,
`ClearOverlays(page)`. The result comes out of the same `OutputModifiedPDF`.

---

## 14. Multi-PDF: merge, split and extraction

Several PDFs in memory at once, each with an ID:

```sql
PL_FPDF.LoadPDFWithID(l_cover,   'cover');
PL_FPDF.LoadPDFWithID(l_content, 'content');
PL_FPDF.LoadPDFWithID(l_annexes, 'annexes');

-- Merge in the order you want
l_final := PL_FPDF.MergePDFs(JSON_ARRAY_T('["cover","content","annexes"]'));

-- Split by range → an array of BLOBs (JSON with the results)
l_parts := PL_FPDF.SplitPDF('content', JSON_ARRAY_T('["1-10","11-20","21-"]'));

-- Extract specific pages into a new PDF
l_summary := PL_FPDF.ExtractPages('content', '1,5-10,15');

PL_FPDF.UnloadPDF('annexes');         -- free one of them
l_list := PL_FPDF.GetLoadedPDFs;      -- JSON with the loaded IDs
```

Metadata (title, author, subject, dates): each part from `SplitPDF` and the
result of `ExtractPages` carry the source's; `MergePDFs` carries the **first**
document's in the list.

Links and bookmarks, in every operation on a loaded PDF (`OutputModifiedPDF`,
`MergePDFs`, `SplitPDF`, `ExtractPages`):

| What | What happens |
|------|--------------|
| Link to a page that is in the result | stays, pointing to the same page |
| Link to a page left out (removed, not extracted) | is removed from the page |
| Named link (`/Dest (chapter)`, a catalog named destination) | is removed: the result does not carry the source's `/Names` or `/Dests` |
| Link to a URL, to another file, notes and other annotations | stay |
| Bookmarks (`/Outlines`) | are not carried: the result has no bookmarks |

No page outside the selection is pulled into the file by a link.

---

## 15. Security and encryption

### Protecting a finished PDF

```sql
DECLARE
  l_pdf       BLOB;
  l_protected BLOB;
  l_perms     JSON_OBJECT_T := JSON_OBJECT_T();
BEGIN
  -- The input PDF: generated here; it may come from a table or from LoadPDF
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.AddPage;
  PL_FPDF.SetFont('Helvetica', '', 12);
  PL_FPDF.Cell(0, 10, 'Confidential contract');
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  -- Accepted keys: print, modify, copy, annotate, fillForms, extract,
  -- assemble, printHighQuality. Any key left out is DENIED.
  l_perms.put('print', TRUE);
  l_perms.put('copy',  FALSE);
  l_perms.put('modify',FALSE);

  l_protected := PL_FPDF.EncryptPDF(
    p_pdf            => l_pdf,
    p_user_password  => 'readPassword',
    p_owner_password => 'adminPassword',  -- NULL = same as the user one
    p_permissions    => l_perms,
    p_encryption     => 'AES-256'         -- or 'AES-128', 'RC4-128', 'RC4-40'
  );

  IF NOT PL_FPDF.IsEncrypted(l_protected) THEN
    RAISE_APPLICATION_ERROR(-20000, 'the PDF should have come out protected');
  END IF;
  -- store l_protected wherever you need it, then free the temporaries
  IF DBMS_LOB.ISTEMPORARY(l_pdf) = 1 THEN DBMS_LOB.FREETEMPORARY(l_pdf); END IF;
  IF DBMS_LOB.ISTEMPORARY(l_protected) = 1 THEN DBMS_LOB.FREETEMPORARY(l_protected); END IF;
END;
/
```

> **Prefer AES.** RC4 has been broken for years and PDF 2.0 dropped it from the
> specification; new readers warn about it or refuse it. `'RC4-128'` is still the
> parameter's default purely for compatibility with code that already called it
> that way.
>
> A **PDF 1.5+** source is flattened: objects living inside *object streams*
> become top-level objects and the output carries a classic xref. It holds in
> both directions — when decrypting, the object stream is decrypted before it is
> decompressed.

### The remaining APIs

| API | What it does |
|-----|-----------|
| `DecryptPDF(p_pdf, p_password)` | Removes the protection (the password is required) |
| `IsEncrypted(p_pdf)` | TRUE if the BLOB is encrypted |
| `GetSecurityInfo(p_pdf)` | JSON: algorithm, key size, permissions |
| `SetEncryption(p_encryption, p_user_password, p_owner_password)` | Sets encryption **before** `OutputBlob` (for a new document) |
| `SetPermissions(p_print, p_modify, p_copy, p_annotate, p_fill_forms, p_extract, p_assemble, p_print_high)` | Permissions for the new document |
| `SetPDFVersion('1.7')` / `GetPDFVersion` | Version of the generated PDF file |

> **A password is not a signature.** The encryption above protects the file — who
> opens it, who prints it, who copies from it. It does not attest authorship and
> it does not detect tampering. Digital signatures are **out of scope** for the
> library; preparing the file for an external signer is under analysis on the
> [roadmap](ROADMAP.md). To detect tampering there is the
> [integrity stamp](#16-integrity-stamp).

---

## 16. Integrity stamp

The stamp proves that the delivered PDF is the one that was issued.
`StampPDF` appends to the file an **incremental update** with the visible
stamp — title, algorithm, hash, date and, if asked, a QR code — and a
dictionary with the size and the SHA-256 of the original. **Not a single byte
of the original changes.** `VerifyStamp` finds that revision, checks the hash
and **rebuilds the revision**, comparing byte by byte: a white rectangle over a
value, hidden in the stamp revision, is caught.

> **Full example:** [`examples/carimbo.sql`](../examples/carimbo.sql) builds a
> one-page report, stamps it at level B with a QR code and checks it with
> `VerifyStamp`.

| Level | How | What it guarantees |
|-------|-----|--------------------|
| A | no key | the file has not changed since the stamp — but anyone can recompute the hash and rebuild the stamp |
| B | key of 32 bytes or more | only who holds the key produces a stamp that matches: HMAC-SHA256 over the original and everything that shapes the stamp |
| C | the issuer's system | the record of the delivered file's hash, in a database of yours; the library stores nothing |

The three functions:

| Function | Does |
|----------|------|
| `StampPDF(p_pdf, p_options, p_key)` | returns the stamped PDF: the original followed by the stamp revision. Without `p_key`, level A; with it, level B |
| `GetStampInfo` | what the session's last `StampPDF` produced: hashes, sizes, date and level, as JSON. It is what goes into the level C record |
| `VerifyStamp(p_pdf, p_key, p_require)` | checks and returns `valid` and `reason` as JSON. A document that does not match does **not** raise an error |

### Getting started

```sql
DECLARE
  l_pdf   BLOB;
  l_doc   BLOB;
  -- in production the key comes from a vault or wallet, never written in code
  l_chave RAW(32) := HEXTORAW('000102030405060708090A0B0C0D0E0F'
                              || '101112131415161718191A1B1C1D1E1F');
  l_res   JSON_OBJECT_T;
BEGIN
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.AddPage;
  PL_FPDF.SetFont('Helvetica', '', 12);
  PL_FPDF.Cell(0, 10, 'Contract 2026/0042');
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  -- level B, with a QR of the original's hash at the foot of the last page
  l_doc := PL_FPDF.StampPDF(l_pdf, JSON_OBJECT_T('{"qr": {"enabled": true}}'), l_chave);
  DBMS_OUTPUT.PUT_LINE('original: '
    || PL_FPDF.GetStampInfo().get_string('original_sha256'));

  -- check, requiring level B
  l_res := PL_FPDF.VerifyStamp(l_doc, l_chave, 'B');
  DBMS_OUTPUT.PUT_LINE(l_res.get_string('reason'));                 -- OK
END;
/
```

### Implementing it in an application

**1. Pick the level.** Level A is enough when the question is "has the file
changed since it left here?" and whoever checks is you, or a third party who
trusts the published hash. Level B is for when the document travels and
someone could build a new PDF and stamp it again: without the key, their
stamp does not match. Level C is your own record, and works with either.

**2. Keep the key out of the code.** The level B key has at least 32 bytes
(`-20902` below that), is the same for stamping and for checking, and never
goes into the PDF nor stays in the package state. Read it, when needed, from
where your keys already live: a wallet, a vault, a table protected by grants.
Changing the key breaks the check of documents stamped with the old one; to
rotate, store with each document which key stamped it.

**3. Issue, stamp and record.** The stamp is the last step of issuing: any
change to the PDF after it shows up in the check.

```sql
DECLARE
  l_doc   BLOB;
  l_info  JSON_OBJECT_T;
  l_chave RAW(32) := HEXTORAW('000102030405060708090A0B0C0D0E0F'
                              || '101112131415161718191A1B1C1D1E1F');

  -- the whole issuing in one function: build, stamp and return the stamped PDF
  FUNCTION emitir(p_numero VARCHAR2, p_chave RAW) RETURN BLOB IS
    l_pdf BLOB;
  BEGIN
    PL_FPDF.Init('P', 'mm', 'A4');
    PL_FPDF.AddPage;
    PL_FPDF.SetFont('Helvetica', 'B', 16);
    PL_FPDF.Cell(0, 10, 'Certificate no. ' || p_numero);
    l_pdf := PL_FPDF.OutputBlob;
    PL_FPDF.Reset;

    RETURN PL_FPDF.StampPDF(l_pdf, JSON_OBJECT_T(
      '{"appearance": {"layout": "complete", "language": "en"},'
      || ' "qr": {"enabled": true,'
      || ' "url": "https://issuer.example/verify?h={hash}"}}'), p_chave);
  EXCEPTION
    WHEN OTHERS THEN
      PL_FPDF.Reset;
      RAISE;
  END emitir;
BEGIN
  l_doc  := emitir('2026/0042', l_chave);

  -- what to keep in your record (level C), right after StampPDF
  l_info := PL_FPDF.GetStampInfo;
  DBMS_OUTPUT.PUT_LINE('original_sha256: ' || l_info.get_string('original_sha256'));
  DBMS_OUTPUT.PUT_LINE('final_sha256:    ' || l_info.get_string('final_sha256'));
  DBMS_OUTPUT.PUT_LINE('final_size:      ' || l_info.get_number('final_size'));
  DBMS_OUTPUT.PUT_LINE('issued_at:       ' || l_info.get_string('issued_at'));
END;
/
```

The record is a table of yours. `original_sha256` is what the QR carries;
`final_sha256` identifies the **delivered** file:

<!-- exemplo-ilustrativo: writes to a user table -->
```sql
-- CREATE TABLE documento_emitido (
--   numero          VARCHAR2(30) PRIMARY KEY,
--   original_sha256 VARCHAR2(64) NOT NULL,
--   final_sha256    VARCHAR2(64) NOT NULL,
--   final_size      NUMBER       NOT NULL,
--   emitido_em      VARCHAR2(30) NOT NULL,
--   arquivo         BLOB
-- );
DECLARE
  l_doc  BLOB;
  l_info JSON_OBJECT_T;
BEGIN
  l_doc  := emitir('2026/0042', minha_chave);    -- the function from the sample above
  l_info := PL_FPDF.GetStampInfo;
  INSERT INTO documento_emitido
  VALUES ('2026/0042', l_info.get_string('original_sha256'),
          l_info.get_string('final_sha256'), l_info.get_number('final_size'),
          l_info.get_string('issued_at'), l_doc);
END;
```

**4. Deliver the stamped file.** It is a PDF like any other: download it from
APEX (§11, [Oracle APEX integration](#oracle-apex-integration)), e-mail it or
store it. Deliver the file **as it is**: a reader that saves over it, a tool
that compresses or optimises, a "print to PDF" all produce another file, and
that one no longer matches.

**5. The QR verification page.** With `qr.url`, the QR carries the issuer's
address, with `{hash}` replaced by the original's SHA-256. On the server side,
the page only looks the hash up in the record — in an APEX process, in an
ORDS handler:

<!-- exemplo-ilustrativo: reads a user table and a page bind -->
```sql
SELECT numero, emitido_em, final_size
  FROM documento_emitido
 WHERE original_sha256 = LOWER(:h);
```

Finding the hash proves you issued that document; to prove that the file the
person holds is that one, they send the file and you check it (see "Received
file", below).

**Implementation checklist:**

- [ ] The stamp is the last step: nothing changes the PDF after `StampPDF`
- [ ] The level B key has 32 bytes or more and is neither in the code nor in the PDF
- [ ] `GetStampInfo` is read right after `StampPDF`, in the same session
- [ ] The stamp's space is free on the last page (or `placement: new_page`)
- [ ] Documents above a few MB are stamped outside the request (see *Time*)
- [ ] The check (`VerifyStamp`) runs in a test case of your application

### How to verify

**In the database.** `VerifyStamp` returns a JSON with `valid` and `reason`
and, once it has read the stamp dictionary, `level`, `algorithm`,
`original_sha256`, `original_size`, `final_sha256`, `final_size` and
`issued_at`. To require level B, pass `p_require => 'B'`: a level A stamp does
not stand in for it. The block below shows the reasons that matter day to
day:

```sql
DECLARE
  l_pdf    BLOB;
  l_doc    BLOB;
  l_copia  BLOB;
  l_pos    INTEGER;
  -- in production the key comes from a vault or wallet, never written in code
  l_chave  RAW(32) := HEXTORAW('000102030405060708090A0B0C0D0E0F'
                               || '101112131415161718191A1B1C1D1E1F');
  l_outra  RAW(32) := HEXTORAW('FFFEFDFCFBFAF9F8F7F6F5F4F3F2F1F0'
                               || 'EFEEEDECEBEAE9E8E7E6E5E4E3E2E1E0');

  PROCEDURE mostra(p_caso VARCHAR2, p_res JSON_OBJECT_T) IS
  BEGIN
    DBMS_OUTPUT.PUT_LINE(RPAD(p_caso, 28) || p_res.get_string('reason'));
  END mostra;

  -- a copy of the stamped file, to tamper with without touching the original
  FUNCTION copia(p_blob BLOB) RETURN BLOB IS
    l_c BLOB;
  BEGIN
    DBMS_LOB.CREATETEMPORARY(l_c, TRUE);
    DBMS_LOB.COPY(l_c, p_blob, DBMS_LOB.GETLENGTH(p_blob));
    RETURN l_c;
  END copia;
BEGIN
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.AddPage;
  PL_FPDF.SetFont('Helvetica', '', 12);
  PL_FPDF.Cell(0, 10, 'Contract value: USD 1,000.00');
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  l_doc := PL_FPDF.StampPDF(l_pdf, NULL, l_chave);

  mostra('intact, with the key',  PL_FPDF.VerifyStamp(l_doc, l_chave));  -- OK
  mostra('without the key',       PL_FPDF.VerifyStamp(l_doc));           -- KEY_REQUIRED
  mostra('with another key',      PL_FPDF.VerifyStamp(l_doc, l_outra));  -- AUTHENTICATION_FAILED

  -- a value changed inside the original: 1,000 becomes 9,000
  l_copia := copia(l_doc);
  l_pos := DBMS_LOB.INSTR(l_copia, UTL_RAW.CAST_TO_RAW('1,000.00'));
  DBMS_LOB.WRITE(l_copia, 1, l_pos, UTL_RAW.CAST_TO_RAW('9'));
  mostra('tampered value',        PL_FPDF.VerifyStamp(l_copia, l_chave)); -- HASH_MISMATCH

  -- bytes appended after the stamp
  l_copia := copia(l_doc);
  DBMS_LOB.APPEND(l_copia, UTL_RAW.CAST_TO_RAW('% later revision' || CHR(10)));
  mostra('revision after the stamp', PL_FPDF.VerifyStamp(l_copia, l_chave)); -- LATER_REVISION

  -- file cut in the middle of the stamp revision
  l_copia := copia(l_doc);
  DBMS_LOB.TRIM(l_copia, DBMS_LOB.GETLENGTH(l_pdf) + 100);
  mostra('truncated file',        PL_FPDF.VerifyStamp(l_copia, l_chave)); -- TRUNCATED

  -- the PDF without a stamp
  mostra('PDF without a stamp',   PL_FPDF.VerifyStamp(l_pdf));            -- NO_STAMP

  -- a level A stamp when level B is required
  mostra('level A, requiring B',
         PL_FPDF.VerifyStamp(PL_FPDF.StampPDF(l_pdf), NULL, 'B'));        -- INSUFFICIENT_LEVEL
END;
/
```

The twelve reasons:

| `reason` | Means | What to do |
|----------|-------|------------|
| `OK` | the original and the stamp are the issued ones | nothing |
| `NO_STAMP` | the file has no stamp | it is another document, or the stamp was removed: check against the record |
| `INVALID_PDF` | the file does not read as a PDF, or the original was cut | ask for the file again |
| `UNSUPPORTED_FORMAT` | the stamp has a newer format than this version | upgrade PL_FPDF |
| `INVALID_STAMP` | the stamp dictionary has a field outside what `StampPDF` writes | tampered: reject it |
| `INSUFFICIENT_LEVEL` | a level A stamp, and a key was passed or level B was required | do not accept it as level B |
| `KEY_REQUIRED` | a level B stamp checked without a key | pass the key |
| `TRUNCATED` | the file was cut in the stamp revision, or is smaller than the declared original | ask for the file again |
| `HASH_MISMATCH` | the original changed after the stamp | tampered: reject it |
| `AUTHENTICATION_FAILED` | the key is not the one that stamped, or the stamp's date, size or options were changed | check the key is the one from that time; if it is, tampered |
| `STAMP_MODIFIED` | the stamp revision is not what `StampPDF` builds: something was drawn or swapped in it | tampered: reject it |
| `LATER_REVISION` | there are bytes after the stamp: someone saved, annotated or signed the file afterwards | the original matches, but the file is not the delivered one: ask for that one |

**By third parties, without PL_FPDF.** The original's hash is plain SHA-256,
and the original is the start of the file: the first `/Len` bytes, the size
the stamp dictionary declares. Anyone can check level A — and the hash the QR
or the stamp shows — with system tools:

```bash
N=$(grep -a -o '/Len [0-9]*' documento.pdf | tail -1 | cut -d' ' -f2)
head -c "$N" documento.pdf | sha256sum      # must be the stamp's hash
```

Level B cannot be checked that way: the HMAC needs the key, and the key never
leaves the issuer. For level B, the check is always `VerifyStamp`, in your
database.

**Received file.** Whoever receives a document of yours can send it back to
be checked — through an APEX page upload, for instance:

<!-- exemplo-ilustrativo: needs APEX installed -->
```sql
DECLARE
  l_arquivo BLOB;
  l_res     JSON_OBJECT_T;
BEGIN
  SELECT blob_content INTO l_arquivo
    FROM apex_application_temp_files
   WHERE name = :P20_ARQUIVO;

  l_res := PL_FPDF.VerifyStamp(l_arquivo, minha_chave, 'B');
  :P20_RESULTADO := CASE WHEN l_res.get_boolean('valid')
                         THEN 'Authentic document, issued at '
                              || l_res.get_string('issued_at')
                         ELSE 'Does not match: ' || l_res.get_string('reason')
                    END;
END;
```

### Visual layouts

With `appearance.layout`, the stamp takes one of three presentations — the
security is the same in all three, because the cryptographic level (A or B)
is something else:

| Layout | Appearance |
|--------|------------|
| `minimal` | one line, no frame: `SHA-256: <hash> • 2026-12-01 13:08:45.327 UTC` |
| `compact` | a frame with the title, the SHA-256 and the issue date |
| `complete` | a frame with title, algorithm, SHA-256 and issue date, and the QR code on the right |

In all three, the SHA-256 of the original goes **in full**, in upper case and
in Courier-Bold, as text that can be selected and copied (the `/Hash`, the
JSON and the QR stay in lower case: compare ignoring case), and the date
carries **milliseconds**. `appearance.language` picks the labels, `pt-BR`
(default) or `en`. Frame and QR follow the layout: asking for a `border` or a
`qr.enabled` that contradicts it is `-20901`.

```sql
DECLARE
  l_pdf BLOB;
  l_doc BLOB;
BEGIN
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.AddPage;
  PL_FPDF.SetFont('Helvetica', '', 12);
  PL_FPDF.Cell(0, 10, 'Contract 2026/0042');
  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  l_doc := PL_FPDF.StampPDF(l_pdf, JSON_OBJECT_T(
    '{"appearance": {"layout": "compact", "language": "en"}}'));
  DBMS_OUTPUT.PUT_LINE(PL_FPDF.VerifyStamp(l_doc).get_string('reason'));   -- OK
END;
/
```

Without `appearance.layout`, the stamp is written as it always was (format 1).

The options (`p_options`, as JSON) are validated one by one — an unknown key,
a wrong type or a value out of range is `-20901`:

| Option | Default |
|--------|---------|
| `placement` | `last_page`, the foot of the last page; `new_page` appends a page just for the stamp |
| `position` | `{x, y}` in mm, from the top left corner of the page as the reader shows it; without it, 10 mm from the bottom and left edges |
| `appearance` | `layout`, `language`, `title`, `font_size` (4 to 24), `show_date`, `show_size`, `show_full_hash`, `border` |
| `qr` | `{"enabled": true}` carries the original's SHA-256; `url` with `{hash}` carries the issuer's checking address |
| `date` | the moment of the call, in UTC; fixing the date reproduces the same file, byte by byte |

The stamp's space belongs to whoever generates the document: the library does
not look for free space, and a stamp that does not fit in the visible area is
refused. An encrypted or signed PDF (`-20904`) and an already stamped one
(`-20905`) are refused too.

### Time and limits

The cost is that of SHA-256, written in PL/SQL, and level B reads the original
twice (hash and HMAC). Measured with interpreted PL/SQL:

| Database | Level A | Level B | 50 MB, level A | 50 MB, level B |
|----------|---------|---------|----------------|----------------|
| Oracle 19c (Autonomous) | ~4.1 s/MB | ~8.2 s/MB | 3.5 min | 6.8 min |
| Oracle 26ai | ~3 s/MB | ~6 s/MB | 2.5 min | 4.8 min |

Session memory stays around 19 MB on 26ai: the LOBs go to the temporary
tablespace. The limit is 50 MB per document (`-20907`).

| Document | Typical size | Suggestion |
|----------|--------------|------------|
| Bank slip, certificate | up to 500 KB | within the request itself |
| Administrative report | up to 2 MB | within the request itself |
| Report, contract | up to 5 MB | check the request time |
| Image heavy | up to 10 MB | preferably in a job |
| Long | up to 50 MB | asynchronous, by the application |

The library creates no job or queue: running outside the request (an
application `DBMS_SCHEDULER` job, for instance) is the caller's decision.

> **A stamp is not a signature.** Level B detects tampering by whoever lacks
> the key, but does not attest authorship to third parties. A certificate
> signature (PAdES, ICP-Brasil) is something else, and the stamp refuses an
> already signed PDF: appending a revision after the signature would break it.

---

## 17. Status stamp

The status stamp marks the **state** of a document: approved, paid, void,
draft, confidential. It is drawn in the page content, not as an annotation: it
shows in every viewer, prints, and does not disappear when someone flattens
the PDF. It works on the document being generated (`StatusStamp`) and on a
PDF already issued (`AddStatusStamp`).

<p align="center">
  <img src="../site/assets/exemplo-status.png" alt="Four pages: purchase order with a green APROVADO stamp, draft with a grey diagonal RASCUNHO band, report with a blue circular CONFERIDO seal and debit note with a red CANCELADO stamp and an X from corner to corner" width="560">
</p>

> **Full example:** [`examples/carimbo_status.sql`](../examples/carimbo_status.sql)
> generates an approved order, a draft contract and a checked receiving
> report, and voids a debit note after it was issued.

| Function | Does |
|----------|------|
| `StatusStamp(p_status, p_options)` | draws the stamp on the current page of the document being generated. It does not touch the caller's cursor position, font or colours |
| `AddStatusStamp(p_status, p_options)` | requests the stamp on the PDF loaded with `LoadPDF`; it is drawn by `OutputModifiedPDF`, on the pages in `pages` (default: all) |

### Getting started

```sql
DECLARE
  l_pdf BLOB;
BEGIN
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.AddPage;
  PL_FPDF.SetFont('Helvetica', '', 12);
  PL_FPDF.Cell(0, 10, 'Purchase order 2026/4471', '0', 1);

  -- green stamp in the corner, with the date and who approved
  PL_FPDF.StatusStamp('APPROVED', JSON_OBJECT_T(
    '{"position": "top-right",'
    || ' "lines": ["' || TO_CHAR(SYSDATE, 'YYYY-MM-DD HH24:MI') || '",'
    || ' "by Finance Board"]}'));

  -- the text carries on where it was, with the same font
  PL_FPDF.Cell(0, 10, 'Order items...', '0', 1);

  -- on the next page, the diagonal draft band
  PL_FPDF.AddPage;
  PL_FPDF.Cell(0, 10, 'Draft contract', '0', 1);
  PL_FPDF.StatusStamp('DRAFT');

  l_pdf := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;
END;
/
```

### Ready-made statuses

Each status brings a colour, a style and a text. The language of the text
follows the name passed: `APPROVED` writes "APPROVED", `APROVADO` writes
"APROVADO". The `language` option changes the language without changing the
status.

| Status | Also accepted | Style | Colour | Text (pt-BR / en) |
|--------|---------------|-------|--------|-------------------|
| `APROVADO` | `APPROVED` | stamp | green `1E7B34` | APROVADO / APPROVED |
| `PAGO` | `PAID` | stamp | green `1E7B34` | PAGO / PAID |
| `REPROVADO` | `REJECTED` | stamp | red `C62828` | REPROVADO / REJECTED |
| `CANCELADO` | `VOID`, `CANCELLED`, `CANCELED` | stamp, worn and with an X | red `C62828` | CANCELADO / VOID |
| `VENCIDO` | `EXPIRED` | stamp | red `C62828` | VENCIDO / EXPIRED |
| `RASCUNHO` | `DRAFT` | diagonal band, opacity 0.18 | grey `6B7280` | RASCUNHO / DRAFT |
| `CONFIDENCIAL` | `CONFIDENTIAL` | stamp | blue `1F4E9C` | CONFIDENCIAL / CONFIDENTIAL |
| `PERSONALIZADO` | `CUSTOM` | stamp | blue `1F4E9C` | the one in `text`, required |

### Options

Everything in `p_options` is optional and overrides what the status brings. A
key that does not exist is rejected (`-20912`), so a typo does not go
unnoticed.

| Option | Values | Default |
|--------|--------|---------|
| `text` | up to 30 characters, WinAnsi | the status's |
| `language` | `pt-BR`, `en` | the one of the status name |
| `style` | `stamp` (`carimbo`), `seal` (`selo`, circular), `band` (`faixa`, diagonal) | the status's |
| `color` | `RRGGBB`, with or without `#` | the status's |
| `angle` | -90 to 90 degrees, anticlockwise | 12; for the band, the page diagonal |
| `border` | `double` (`dupla`), `single` (`simples`), `dashed` (`tracejada`), `none` (`nenhuma`) | `double`; for the band, `single` |
| `radius` | 0 to 40 pt, frame corners | 8 |
| `opacity` | 0.05 to 1 | 0.85; for DRAFT, 0.18 |
| `size` | title size in pt: stamp 10–120, seal 8–60, band 20–300 | 30; seal 14; band fitted to 62% of the diagonal |
| `lines` | up to 3 lines below the title (2 on the seal), 60 characters each | none |
| `texture` | `true`/`false`: ink gaps, like a rubber stamp | `true` only for VOID |
| `seed` | integer: the same seed gives the same wear, byte for byte | 1217 |
| `strike` | `true`/`false`: an X from corner to corner of the page | `true` only for VOID |
| `background` | `true`/`false`: translucent white background behind the stamp | `false` |
| `position` | `center`, `top-right`, `top-left`, `bottom-right`, `bottom-left` (in Portuguese: `centro`, `topo-direita`...), or `{"x": mm, "y": mm}` | `center` |
| `pages` | `AddStatusStamp` only: `"1"`, `"1,3"`, `"2-4"`, `"ALL"` | all |

The corner shortcuts leave a 12 mm margin to the box of the stamp **already
tilted**. With `{"x", "y"}`, the point is the **centre** of the stamp, in mm
from the top-left corner, as in the rest of the library. On a page with
`/Rotate`, everything is measured in reading orientation: the stamp comes out
upright for the reader.

### On a PDF already issued

```sql
DECLARE
  l_original BLOB;
  l_pdf      BLOB;
BEGIN
  PL_FPDF.Init('P', 'mm', 'A4');
  PL_FPDF.AddPage;
  PL_FPDF.SetFont('Helvetica', '', 12);
  PL_FPDF.Cell(0, 10, 'Debit note 2026/0007', '0', 1);
  l_original := PL_FPDF.OutputBlob;
  PL_FPDF.Reset;

  -- days later: the note was issued twice
  PL_FPDF.LoadPDF(l_original);
  PL_FPDF.AddStatusStamp('VOID', JSON_OBJECT_T(
    '{"pages": "1", "lines": ["issued twice"]}'));
  l_pdf := PL_FPDF.OutputModifiedPDF();
  PL_FPDF.ClearPDFCache;
END;
/
```

### With the integrity stamp

The status changes the page content; the integrity stamp proves the content
has not changed. So the status comes **first**, and `StampPDF` is the last
step:

<!-- exemplo-ilustrativo: fragment; l_pdf, l_doc and l_key come from the context -->
```sql
PL_FPDF.StatusStamp('APPROVED');                -- while generating
l_pdf := PL_FPDF.OutputBlob;
l_doc := PL_FPDF.StampPDF(l_pdf, NULL, l_key);  -- last
```

A status applied **after** `StampPDF` produces a new document: its
`VerifyStamp` no longer matches the old stamp, and that is how it should be.

### Limits

- **WinAnsi text**: Portuguese accents work; characters outside WinAnsi are
  rejected (`-20911`, `-20915`). The stamp uses the core Helvetica, with no
  embedded font.
- **Title** of up to 30 characters and up to 3 lines of 60 (2 on the seal).
- **32 KB of operators** per page in `AddStatusStamp`, adding up all the
  stamps on the page (`-20917`). A worn stamp takes about 7 KB.
- **One document at a time**: `AddStatusStamp` applies to the PDF loaded at
  the moment; loading another one with `LoadPDF` discards a request not yet
  output.

---

## 18. Diagnostics and utilities

```sql
PL_FPDF.SetLogLevel(3);              -- 0=off … verbosity levels
PL_FPDF.DebugEnabled;                -- shortcuts
PL_FPDF.DebugDisabled;
```

---

## 19. Migrating between versions

What changes from one version to the next — what stops compiling, what starts
raising an error, and what changes in the PDF with no error at all, from 0.9.4
to 3.4.0, and what has already changed on the branch for the next version —
is in [MIGRATION_EN.md](MIGRATION_EN.md).

---

## 20. Error codes

| Range | Area | Examples |
|-------|------|----------|
| -20005 | Life cycle | used before `Init` |
| -20101…-20107 | Pages | unknown format, orientation, rotation, page does not exist |
| -20110/-20111 | Text | invalid rotation (only 0/90/180/270) |
| -20301…-20303 | Images | invalid header, failure fetching from the URL, unsupported format |
| -20800…-20810 | LoadPDF | invalid PDF, corrupt header/xref/trailer; no PDF loaded |
| -20821…-20825 | Overlays | invalid coordinates, opacity, image or dimensions |
| -20831…-20844 | Multi-PDF | ID not found; invalid page specification |
| -20843/-20847/-20848 | PDF 1.5+ | an xref stream, object stream or predictor that cannot be read |
| -20850…-20867 | Security | password, encryption method, PDF already protected, encrypted PDF passed to `LoadPDF` |
| -20870…-20879 | QR Code | empty content, size, correction level, capacity |
| -20880…-20889 | Barcode | empty code, dimensions, symbology, digits |
| -20890…-20894 | `FlateDecode` | invalid stream, or output above the ceiling |
| -20900…-20909 | Integrity stamp | invalid options, short key, encrypted, signed or already stamped PDF, unsupported structure, operational limit |
| -20910…-20918 | Status stamp | unknown status, text, option, colour, value out of range, lines, no page or PDF, 32 KB per page, centre outside the page |

The complete list, error by error and API by API, is in
[API_REFERENCE_EN.md](API_REFERENCE_EN.md).

---

## Support

- **Author:** Maxwell da Silva Oliveira ([@maxwbh](https://github.com/maxwbh))
- **Support:** [M&S do Brasil](https://msbrasil.inf.br)
- **Issues:** [GitHub Issues](https://github.com/Maxwbh/pl_fpdf/issues) · **Questions:** [Discussions](https://github.com/Maxwbh/pl_fpdf/discussions)
- **E-mail:** contato@msbrasil.inf.br
