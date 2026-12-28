# `Nian-PM/orgmode`

Zero-dependency, single-pass UTF-16 **lossless CST** Emacs Org-mode parser,
semantic analyzer, calendar/clock engine, explainable query engine, semantic
diff, guarded surgical editor, and Org/HTML/GFM Markdown/JSON renderer in pure
MoonBit.

## Quick Start

```mbt check
///|
test "lossless CST, analysis, rendering, and Agent JSON" {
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
  let analysis = @orgmode.analyze(src)
  assert_eq(analysis.headings.length(), 1)
  assert_eq(analysis.headings[0].todo_state, Some(@orgmode.TodoState::Open))
  assert_eq(analysis.links.length(), 1)
  let doc = analysis.document
  assert_eq(@orgmode.parse(@orgmode.format_org(doc)), doc)
  assert_true(
    @orgmode.render_markdown(doc).contains("## [OPEN] Release v0.2.0"),
  )
  assert_true(@orgmode.render_html(doc).contains("<strong>bold</strong>"))
  assert_true(
    @orgmode.export_agent_json(src).contains("\"schema_version\":\"1.0\""),
  )
}
```

## Subpackages

- `Nian-PM/orgmode` — Single-pass UTF-16 `SourceBuf`, byte-exact lossless `CstDoc`, extended `OrgDocument` (all 24 `v0.1.1` fns), diagnostics, Org/HTML/Markdown renderers, Schema 1.0 JSON export.
- `Nian-PM/orgmode/calendar` — Proleptic Gregorian `Int64` dates, `+`/`++`/`.+` repeaters with O(1) window jumps, deadline warnings, and zero-rescan `CLOCK:` rollup.
- `Nian-PM/orgmode/query` — Kleene three-valued predicates (`Match`/`NoMatch`/`Unknown`), memoized `Ancestor`/`Descendant`, `LinksToId` Org-roam backlinks, deduplicated provenance evidence.
- `Nian-PM/orgmode/diff` — Three-tier heading anchor matching, workflow `|` flip detection, diagnostic deltas, and impact metrics.
- `Nian-PM/orgmode/edit` — Snapshot-locked pure CST slot-span splicer with safety refusals and post-edit re-parse verification.
- `Nian-PM/orgmode/cmd/main` — Cross-target CLI (`demo`, `md`, `html`, `fmt`, `json`, `check`, `clock`, `query`, `diff`, `edit`) via `moonbitlang/core/env`.
