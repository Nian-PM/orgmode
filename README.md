# orgmode

Zero-dependency Emacs Org-mode parser, hierarchical AST, Agenda query engine, and Markdown / HTML / Org renderer for [MoonBit](https://www.moonbitlang.com/).

`Nian-PM/orgmode` brings pure-MoonBit Org-mode parsing, structured task extraction, and safe multi-format rendering to WebAssembly, JavaScript, and Native backends with zero external dependencies.

## Features

| Module | Public API | Capabilities |
| --- | --- | --- |
| **Document Parser** | `parse`, `parse_heading_line`, `parse_blocks`, `parse_inlines` | Heading trees, custom `#+TODO:` keywords, priorities `[#A]`–`[#C]`, tags, `:PROPERTIES:` drawers, src/quote/example blocks, tables, flat checkbox lists, footnotes |
| **Timestamps & Planning** | `parse_timestamp`, `format_timestamp`, `parse_planning_line`, `format_planning` | Active `<...>` and inactive `[...]` timestamps with Gregorian calendar validation, time ranges, repeaters (`+`, `++`, `.+`), `-Nd` warnings, `SCHEDULED:` / `DEADLINE:` / `CLOSED:` |
| **Agenda & Outline Query** | `extract_agenda`, `filter_by_todo`, `filter_by_tag`, `filter_by_priority`, `extract_scheduled_or_deadlines`, `extract_toc`, `get_property` | Org-mode tag inheritance (including `#+FILETAGS:`), breadcrumb paths, TODO/priority/schedule filtering, TOC extraction |
| **Multi-Format Renderers** | `render_markdown`, `render_html`, `format_org`, `inlines_to_plain_text` | GFM Markdown export (dynamic code fences & normalized column counts), XSS-safe HTML export (HTML escaping + safe URL scheme allowlist), and canonical Org formatter |

## Installation

Add `Nian-PM/orgmode` to your MoonBit project:

```bash
moon add Nian-PM/orgmode
```

Then import it in your package's `moon.pkg`:

```
import {
  "Nian-PM/orgmode",
}
```

## Quick Start

```moonbit
let src =
  #|#+TITLE: Sprint Plan
  #|#+FILETAGS: :engineering:
  #|
  #|* TODO [#A] Ship parser :moonbit:
  #|DEADLINE: <2026-12-31 Thu>
  #|- [X] AST & inline markup
  #|- [ ] Publish package

let doc = @orgmode.parse(src)

// Extract agenda tasks with FILETAGS + ancestor tag inheritance
let agenda = @orgmode.extract_agenda(doc)
let high_pri = @orgmode.filter_by_priority(agenda, @orgmode.Priority::A)

// Export to Markdown or XSS-safe HTML
let md = @orgmode.render_markdown(doc)
let html = @orgmode.render_html(doc)

// Canonical round-trip Org formatting
let canonical = @orgmode.format_org(doc)
```

## Run Example & Tests

Clone the repository and reproduce all checks across `wasm`, `js`, and `native` backends:

```bash
git clone https://github.com/Nian-PM/orgmode.git
cd orgmode
moon check
moon test --target wasm
moon test --target js
moon test --target native
moon run cmd/main
```

## Supported Scope & Design Notes (v0.1.0)

- **Security**: `render_html` escapes HTML entities and validates link targets against a safe scheme allowlist (`http`, `https`, `mailto`, `file`, `#anchor`, and relative paths), downgrading `javascript:` / `vbscript:` / `data:` payloads to plain text. `render_markdown` escapes raw angle brackets and chooses dynamic backtick fence lengths.
- **Parser & Round-Trip Fidelity**: Uses a typed verbatim block state machine (`Outside` / `InSrc` / `InExample`) with exact directive word boundaries, strict Gregorian date/time validation, Int32 overflow checks, and `O(n)` bracket scanning. Canonical `format_org` preserves list bullet styles (`-`, `+`, `1.`, `3)`), escaped link targets, and multi-column table separators across supported AST constructs.
- **Current Scope Boundaries**: Plain lists are modeled as flat lists in v0.1.0 (nested sublists are planned for a future release); Markdown/HTML exports focus on document structure, headings, TODO labels, tables, code blocks, and inline markup while planning timestamps and property drawers are queried via the structured AST / Agenda API.

## License

MIT License — see [LICENSE](LICENSE).
