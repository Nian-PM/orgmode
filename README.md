# orgmode

Zero-dependency Emacs Org-mode parser, hierarchical AST, Agenda query engine, and Markdown / HTML / Org renderer for [MoonBit](https://www.moonbitlang.com/).

`Nian-PM/orgmode` brings first-class Org-mode support to the MoonBit ecosystem—targeting WebAssembly, JavaScript, and Native backends with zero external dependencies.

## Features

| Module | Public API | Capabilities |
| --- | --- | --- |
| **Document Parser** | `parse`, `parse_heading_line`, `parse_blocks`, `parse_inlines` | Full heading tree, custom `#+TODO:` keywords, priorities `[#A]`–`[#C]`, tags, `:PROPERTIES:` drawers, src/quote/example blocks, tables, checkbox lists, footnotes |
| **Timestamps & Planning** | `parse_timestamp`, `format_timestamp`, `parse_planning_line`, `format_planning` | Active `<...>` and inactive `[...]` timestamps, time ranges, repeaters (`+`, `++`, `.+`), warning delays, `SCHEDULED:` / `DEADLINE:` / `CLOSED:` |
| **Agenda & Outline Query** | `extract_agenda`, `filter_by_todo`, `filter_by_tag`, `filter_by_priority`, `extract_scheduled_or_deadlines`, `extract_toc`, `get_property` | Org-mode tag inheritance, breadcrumb paths, TODO/priority/schedule filtering, TOC extraction |
| **Multi-Format Renderers** | `render_markdown`, `render_html`, `format_org`, `inlines_to_plain_text` | GFM Markdown export, XSS-safe semantic HTML export, and canonical Org formatter satisfying `parse(format_org(doc)) == doc` |

## Installation

Add `Nian-PM/orgmode` to your MoonBit project:

```bash
moon add Nian-PM/orgmode
```

Then import it in your package's `moon.pkg`:

```
import {
  "Nian-PM/orgmode" @orgmode,
}
```

## Quick Start

```moonbit
let src =
  #|#+TITLE: Sprint Plan
  #|
  #|* TODO [#A] Ship parser :moonbit:
  #|DEADLINE: <2026-12-31 Thu>
  #|- [X] AST & inline markup
  #|- [ ] Publish package

let doc = @orgmode.parse(src)

// Extract agenda tasks with tag inheritance
let agenda = @orgmode.extract_agenda(doc)
let high_pri = @orgmode.filter_by_priority(agenda, @orgmode.Priority::A)

// Export to Markdown or XSS-safe HTML
let md = @orgmode.render_markdown(doc)
let html = @orgmode.render_html(doc)

// Canonical round-trip Org formatting
let canonical = @orgmode.format_org(doc)
```

## Run Example & Tests

Clone the repository and reproduce all checks locally:

```bash
git clone https://github.com/Nian-PM/orgmode.git
cd orgmode
moon check
moon build
moon test
moon run cmd/main
```

## Design Highlights

- **Unicode-safe pure MoonBit**: Zero external dependencies; indexes Unicode scalar characters cleanly across CJK and ASCII text.
- **Verbatim-aware tree construction**: Correctly ignores `*` lines inside `#+BEGIN_SRC` and `#+BEGIN_EXAMPLE` blocks while assembling arbitrary-depth heading hierarchies.
- **Verified round-trip invariant**: Automated unit tests assert `parse(format_org(doc)) == doc`, XSS escaping in HTML output, tag inheritance, and custom `#+TODO` workflow states.

## License

MIT License — see [LICENSE](LICENSE).
