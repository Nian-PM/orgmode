# `Nian-PM/orgmode`

> **Zero-dependency, UTF-16 lossless CST Emacs Org-mode engine for MoonBit (`moonc >= 1.0.0-rc3`)** — targeting `wasm`, `wasm-gc`, `js`, and `native`.

`Nian-PM/orgmode` parses Emacs Org-mode documents over UTF-16 code units with
zero `Array[Char]` allocations (building a line/block index before a single
forward scan), produces a **byte-exact lossless Concrete Syntax Tree
(`CstDoc`)**, and drives AST projection, diagnostics, Org-roam link indexing,
calendar/clock rollups, Kleene three-valued queries, semantic diffs, guarded
surgical edits, and GFM Markdown / XSS-safe HTML / canonical Org / Agent JSON
outputs from that shared tree.

## Highlights (`v0.2.0`)

- **True Recursive Lossless CST**: `parse_cst(src).to_source() == src` across
  empty strings, CRLF/bare CR, emoji surrogate pairs, nested/unclosed
  `#+BEGIN_QUOTE`, `#+BEGIN_VERSE`, generic `#+BEGIN_<NAME>` special blocks,
  nested/description lists, malformed drawers, and orphaned affiliated keywords.
- **Shared CST, Zero `chars_of`**: Zero `Array[Char]` allocations anywhere in
  the repo. `calendar`, `query`, and `diff` consume `CstDoc` directly without
  re-scanning raw text; `edit` plans minimal CST span splices and re-parses the
  edited snapshot to verify post-edit invariants.
- **Rich Syntax & GFM Fidelity**:
  - Nested indented lists (`MAX_LIST_DEPTH = 16`), multi-line continuations, and
    description lists (`- term :: def`).
  - `#+BEGIN_VERSE`, generic `#+BEGIN_<NAME>` special blocks (lowering
    `NOTE`/`TIP`/`IMPORTANT`/`WARNING`/`CAUTION` to GFM alerts `> [!WARNING]`).
  - Org-roam `[[id:...]]` links render as `#org-id-...` anchors in HTML (matching
    emitted `<section id="org-id-...">`) and `[text](#org-id-...)` links in
    Markdown; `:ARCHIVE:` renders headline stub only.
  - Table code-span pipe preservation (`| ~a | b~ |`), negative cells (`|-1|2|`),
    and balanced `[...]` inside link descriptions (`[[url][link [1]]]`).
- **Measured Native `--release` Speed** (Apple M2 Pro, `moon bench`, identical inputs):
  - `parse_cst` (27,562 B, 100 sections): **61.03 MB/s** (`451.62 µs`); 1,000 sections (277,162 B): **61.18 MB/s** (`4.53 ms`, **84.7×** faster than startup-adjusted `pandoc -f org -t json` 3.11)
  - `analyze` (27,562 B / 277,162 B): **12.70× / 13.00×** faster than the archived `Array[Char]` prototype
  - `deep_unique_tags_500.org` (137,554 B standalone fixture; `verify_suite` generator is 133,534 B / 500 lines): **3.56 ms** (`parse_cst`) / **3.71 ms** (`analyze`, **12.57×** faster than prototype `46.63 ms`)
  - Inline scan (5,000 mixed tokens, 17,501 B): **119.85 MB/s** (`146.02 µs`); 20,000 `*a ` (60,001 B): **192.58 MB/s** (Pandoc **TIMEOUT >15 s**)
  - 512 unclosed `#+BEGIN_QUOTE` (7,168 B): **90.78 µs** `analyze` (**610×** faster than `v0.1.1`, **1,762×** faster than Pandoc adj); 4,096 unclosed (57,344 B): **696.43 µs** (Pandoc `-t gfm` **12.24 s**)
- **Compact Multi-Target Footprint** (`cmd/main` full 5-package CLI with `moonbitlang/core/env`):
  - `wasm-gc`: **201.5 KiB** raw / **76.3 KiB** gzip
  - `wasm`: **220.1 KiB** raw / **84.9 KiB** gzip
  - `js`: **770.6 KiB** raw / **105.4 KiB** gzip
  - `native`: **775.8 KiB** raw / **289.3 KiB** gzip
- **Verified (In-Repo & External)**:
  - **In-repo (reproducible from this clone)**: **92/92** tests green across all
    4 targets (`wasm`, `wasm-gc`, `js`, `native`, `--deny-warn`), including **8**
    seeded QuickCheck property suites, **7** geometric `N/2N/4N` scaling gates
    (auto-scaled `>= 1 ms`), and **8** `moon bench` workloads in `verify_suite`.
  - **External differential check** (harness maintained outside this package
    repo, see [Support Matrix](docs/SUPPORT_MATRIX.md)): **91/91** Pandoc 3.11
    differential & round-trip cases (**66/66** round-trip, **66/66**
    cross-oracle, **66/66** strict 8-invariant **GFM second-oracle**, **9/9**
    diagnostics, **2/2** security, **6/6** scaling, **0 failures**).

## Architecture

```text
source : String
  │
  ▼  build_source_buf (1 UTF-16 loop: line_starts/ends + FNV-1a 64-bit hash)
SourceBuf
  │
  ▼  ScanCtx (single forward sweep: verbatim shield, iterative quotes,
  │           special blocks, nested/desc lists, affiliated keywords,
  │           drawers, CLOCK:, JoinedLineMap inline links & diagnostics)
CstDoc  ──►  to_source() == source  (byte-exact recursive identity)
  ├──► cst_to_document  ──►  OrgDocument (all 24 v0.1.1 fns; extended ListItem/Block)
  │       ├──► format_org      (canonical idempotent Org)
  │       ├──► render_html     (strict URI allowlist, XSS-safe HTML, #org-id anchors)
  │       └──► render_markdown (2-layer MdBlock/MdInline IR + MdWriter + GFM alerts)
  ├──► export_agent_json / analysis_to_json (Schema 1.0, explicit JSON null)
  ├──► @calendar  (Int64 dates, +/++/.+ repeaters, zero-rescan CLOCK: rollup)
  ├──► @query     (Kleene 3-valued logic, memoized Ancestor/Descendant, LinksToId)
  ├──► @diff      (3-tier anchor matching, workflow | flip, diagnostic deltas)
  └──► @edit      (snapshot-locked pure CST slot-span splicer + re-parse guard)
```

## Subpackages

| Package | Role |
| --- | --- |
| `Nian-PM/orgmode` | Core UTF-16 `SourceBuf`, lossless `CstDoc`, extended `OrgDocument`, diagnostics, 3 renderers, Schema 1.0 JSON |
| `Nian-PM/orgmode/calendar` | Hinnant `Int64` Gregorian dates, `+`/`++`/`.+` repeaters with O(1) jumps, `CLOCK:` rollup |
| `Nian-PM/orgmode/query` | Typed `Predicate` AST, Kleene 3-valued logic, `LinksToId` Org-roam backlinks, provenance evidence |
| `Nian-PM/orgmode/diff` | `:ID:`/`:CUSTOM_ID:`/parent-anchored semantic diff, workflow `\|` flip & impact counters |
| `Nian-PM/orgmode/edit` | Pure CST span splicer with hash guard, repeater/logbook refusals, CRLF & UTF-16 safety |
| `Nian-PM/orgmode/cmd/main` | Cross-target CLI (`demo`, `md`, `html`, `fmt`, `json`, `check`, `clock`, `query`, `diff`, `edit`) |

## Quick Start

Requires MoonBit toolchain with `moonc >= 1.0.0-rc3`.

1. Add the package to your MoonBit module:

```bash
moon add Nian-PM/orgmode
```

2. Import it in your package's `moon.pkg`:

```moonbit
import {
  "Nian-PM/orgmode",
}
```

3. Parse, analyze, and render in a test or executable:

```moonbit
///|
test "orgmode quick start" {
  let src =
    #|#+TITLE: Sprint Plan
    #|#+TODO: OPEN | SHIPPED
    #|
    #|* OPEN [#A] Release v0.2.0 :core:
    #|:PROPERTIES:
    #|:ID: rel-020
    #|:END:
    #|See [[id:docs-01][Docs]] and *bold* ~code~.
    #|
  let cst = @orgmode.parse_cst(src)
  assert_eq(cst.to_source(), src)

  let json = @orgmode.export_agent_json(src)
  let doc = @orgmode.cst_to_document(cst)
  let md = @orgmode.render_markdown(doc)
  let html = @orgmode.render_html(doc)
  assert_true(json.contains("\"schema_version\":\"1.0\""))
  assert_true(md.contains("## [OPEN] Release v0.2.0"))
  assert_true(html.contains("<strong>bold</strong>"))
}
```

## Verification & Documentation

- [Support Matrix & Intentional Divergences](docs/SUPPORT_MATRIX.md)
- [Multi-Backend Benchmarks & Binary Sizes](docs/BENCHMARKS.md)
- [CLI Usage (`cmd/main`)](cmd/main/README.md)
- [Changelog](CHANGELOG.md)

```bash
git clone https://github.com/Nian-PM/orgmode.git && cd orgmode
moon fmt --check
moon check --target wasm-gc --deny-warn
moon build --target native --deny-warn
moon test --target native --deny-warn
moon run cmd/main --target native
moon run cmd/main --target native -- md "* Hello *bold*"
```

## License

MIT — Copyright (c) 2026 Nian-PM.
