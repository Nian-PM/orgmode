# orgmode

Zero-dependency Emacs Org-mode parser, AST, Agenda query engine, and Markdown / HTML / Org renderer for MoonBit (`Nian-PM/orgmode`).

## Quick Start

```moonbit nocheck
///|
test "parse, query agenda, render markdown/html, and round-trip" {
  let src =
    #|#+TITLE: Sprint Plan
    #|#+FILETAGS: :engineering:
    #|
    #|* TODO [#A] Ship parser :moonbit:
    #|DEADLINE: <2026-12-31 Thu>
    #|- [X] Core AST
    #|- [ ] Publish

  let doc = @orgmode.parse(src)
  assert_eq(doc.title, Some("Sprint Plan"))

  let agenda = @orgmode.extract_agenda(doc)
  assert_eq(@orgmode.filter_by_tag(agenda, "engineering").length(), 1)
  assert_eq(@orgmode.filter_by_tag(agenda, "moonbit").length(), 1)

  let md = @orgmode.render_markdown(doc)
  assert_true(md.contains("# Sprint Plan"))
  assert_true(md.contains("- [x] Core AST"))

  let html = @orgmode.render_html(doc)
  assert_true(html.contains("<h1>Sprint Plan</h1>"))

  let round_tripped = @orgmode.parse(@orgmode.format_org(doc))
  assert_eq(round_tripped, doc)
}
```

See [README.md](README.md) for full documentation and run `moon run cmd/main` for an end-to-end demo.
