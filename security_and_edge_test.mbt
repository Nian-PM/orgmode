///|
test "HTML renderer blocks javascript:, vbscript:, data:, and obfuscated URL schemes" {
  let payloads = [
    "[[javascript:alert(1)][Click]]", "[[JaVaScRiPt:alert(1)][Mixed]]", "[[java\tscript:alert(1)][Tab]]",
    "[[  vbscript:msgbox(1)][VB]]", "[[data:text/html,<script>alert(1)</script>][Data]]",
  ]
  for src in payloads {
    let html = @orgmode.render_html(@orgmode.parse(src))
    assert_true(!html.contains("href="))
    assert_true(!html.contains("<script>"))
    assert_true(html.contains("org-unsafe-link"))
  }
  // Safe URLs still render as anchors
  let safe = @orgmode.render_html(
    @orgmode.parse(
      "[[https://moonbitlang.com][MoonBit]] [[#section-1][Jump]] [[./docs/guide.org][Local]]",
    ),
  )
  assert_true(safe.contains("<a href=\"https://moonbitlang.com\">MoonBit</a>"))
  assert_true(safe.contains("<a href=\"#section-1\">Jump</a>"))
  assert_true(safe.contains("<a href=\"./docs/guide.org\">Local</a>"))
}

///|
test "Markdown renderer escapes raw HTML, handles dynamic fences, and pads ragged GFM tables" {
  let src =
    #|Plain <img src=x onerror=alert(1)> and [[img src=x]] and [[javascript:alert(1)][bad]].
    #|
    #|#+BEGIN_SRC markdown
    #|```js
    #|console.log("nested backticks")
    #|```
    #|#+END_SRC
    #|
    #|| A |
    #||---|
    #|| B | C |
    #||---+---|
    #|| D | E |
  let md = @orgmode.render_markdown(@orgmode.parse(src))
  assert_true(!md.contains("<img src=x"))
  assert_true(md.contains("&lt;img src=x"))
  assert_true(!md.contains("javascript:alert(1)"))
  // Code block must use 4-backtick fence because inner code contains ```
  assert_true(md.contains("````markdown\n```js"))
  assert_true(md.contains("```\n````"))
  // Ragged table normalized to 2 columns with exactly one GFM delimiter row
  assert_true(md.contains("| A |  |\n| --- | --- |\n| B | C |\n| D | E |"))
}

///|
test "verbatim state machine prevents mismatched END_EXAMPLE/END_QUOTE and BEGIN_SRCX" {
  let src =
    #|* Real
    #|#+BEGIN_SRC text
    #|#+END_EXAMPLE
    #|* Fake heading inside src
    #|#+TODO: BOGUS | FAKE
    #|#+END_SRC
    #|* Next
  let doc = @orgmode.parse(src)
  assert_eq(doc.headings.length(), 2)
  assert_eq(doc.headings[0].raw_title, "Real")
  assert_eq(doc.headings[1].raw_title, "Next")
  // BEGIN_SRCX must not start a source block and swallow headings
  let src2 =
    #|#+BEGIN_SRCX
    #|* Still a real heading
  let doc2 = @orgmode.parse(src2)
  assert_eq(doc2.headings.length(), 1)
  assert_eq(doc2.headings[0].raw_title, "Still a real heading")
  // Quote block containing a SRC block with #+END_QUOTE inside code
  let quote_src =
    #|#+BEGIN_QUOTE
    #|#+BEGIN_SRC text
    #|#+END_QUOTE
    #|#+END_SRC
    #|After inner src inside quote.
    #|#+END_QUOTE
  let qblocks = @orgmode.parse_blocks(
    quote_src.split("\n").map(fn(s) { s.to_owned() }).collect(),
  )
  assert_eq(qblocks.length(), 1)
  match qblocks[0] {
    @orgmode.Block::QuoteBlock(inner) => assert_eq(inner.length(), 2)
    _ => fail("expected QuoteBlock")
  }
}

///|
test "timestamp strict calendar, time bounds, and Int32 overflow checks" {
  // Leap year 2024-02-29 valid; non-leap 2026-02-29 and 2026-02-31 rejected
  assert_true(@orgmode.parse_timestamp("<2024-02-29 Thu>") is Some(_))
  assert_eq(@orgmode.parse_timestamp("<2026-02-29 Sun>"), None)
  assert_eq(@orgmode.parse_timestamp("<2026-02-31 Fri>"), None)
  // Invalid time 25:99 rejected instead of silently dropped
  assert_eq(@orgmode.parse_timestamp("<2026-12-25 Fri 25:99>"), None)
  // Int32 overflow in repeater rejected instead of wrapping around
  assert_eq(@orgmode.parse_timestamp("<2026-12-25 Fri +4294967297d>"), None)
  // Double-dash warning rejected for lossless AST semantics
  assert_eq(@orgmode.parse_timestamp("<2026-12-25 Fri --2d>"), None)
}

///|
test "property drawer rejects negative start index and malformed inner lines without data loss" {
  assert_eq(@orgmode.parse_property_drawer([], -1), None)
  let bad_drawer = [
    ":PROPERTIES:", ":ID: 1", "Important text that must not vanish", ":END:",
  ]
  assert_eq(@orgmode.parse_property_drawer(bad_drawer, 0), None)
}

///|
test "FILETAGS inheritance in extract_agenda" {
  let src =
    #|#+FILETAGS: :work:q1:
    #|
    #|* TODO Ship v0.1.0 :moonbit:
  let doc = @orgmode.parse(src)
  let agenda = @orgmode.extract_agenda(doc)
  assert_eq(agenda.length(), 1)
  assert_eq(@orgmode.filter_by_tag(agenda, "work").length(), 1)
  assert_eq(@orgmode.filter_by_tag(agenda, "q1").length(), 1)
  assert_eq(@orgmode.filter_by_tag(agenda, "moonbit").length(), 1)
}

///|
test "escaped link target and pathological bracket input run in linear time" {
  let nodes = @orgmode.parse_inlines("[[file:a\\]b.txt][file]]")
  assert_eq(nodes, [
    @orgmode.Inline::Link(target="file:a]b.txt", description=Some("file")),
  ])
  // 20,000 consecutive `[` characters must complete in O(n) without timing out
  let sb = StringBuilder()
  for _i = 0; _i < 20000; _i = _i + 1 {
    sb.write_char('[')
  }
  let raw = sb.to_string()
  let parsed = @orgmode.parse_inlines(raw)
  assert_eq(parsed, [@orgmode.Inline::Text(raw)])
}

///|
test "round-trip AST fidelity for plus/paren bullets, indented star paragraphs, escaped links, and multi-col tables" {
  let cases = [
    "+ first\n+ second\n", "3) third\n4) fourth\n", "  * indented line stays paragraph\n",
    "* Heading\n\nSee [[file:a\\]b.txt][escaped]].\n\n| A | B |\n|---+---|\n| 1 | 2 |\n",
  ]
  for src in cases {
    let doc1 = @orgmode.parse(src)
    let formatted = @orgmode.format_org(doc1)
    let doc2 = @orgmode.parse(formatted)
    assert_eq(doc2, doc1)
  }
  // Verify indented star line actually stayed a Paragraph (not a Heading)
  let indented_doc = @orgmode.parse("  * indented line stays paragraph\n")
  assert_eq(indented_doc.headings.length(), 0)
  assert_eq(indented_doc.preamble.length(), 1)
}

///|
test "Markdown link destination encoding blocks paren breakout and HTML injection" {
  let src = "[[https://example.org/)<img src=x onerror=alert(1)>][Click [now]]]"
  let md = @orgmode.render_markdown(@orgmode.parse(src))
  assert_true(!md.contains("<img src=x"))
  assert_true(
    md.contains(
      "[Click \\[now\\]](https://example.org/%29%3Cimg%20src=x%20onerror=alert%281%29%3E)",
    ),
  )
}

///|
test "linear-time emphasis scanning on repeated unclosed markers and escaped left bracket round-trip" {
  let sb = StringBuilder()
  for _i = 0; _i < 20000; _i = _i + 1 {
    sb.write_string("*a ")
  }
  let raw = sb.to_string()
  let parsed = @orgmode.parse_inlines(raw)
  assert_eq(parsed, [@orgmode.Inline::Text(raw)])
  // Escaped `[` and `]` round-trip cleanly
  let link_src = "See [[file:a\\[b\\]c.txt][brackets]].\n"
  let d1 = @orgmode.parse(link_src)
  let d2 = @orgmode.parse(@orgmode.format_org(d1))
  assert_eq(d2, d1)
}

///|
test "ragged GFM table pads header only without quadratic body row blowup" {
  let src =
    #|| H1 | H2 | H3 |
    #||----+----+----|
    #|| only_one |
  let md = @orgmode.render_markdown(@orgmode.parse(src))
  assert_true(
    md.contains("| H1 | H2 | H3 |\n| --- | --- | --- |\n| only_one |\n"),
  )
}
