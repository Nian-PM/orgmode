///|
test "parse_inlines emphasis, code, verbatim, link, footnote, and timestamp" {
  let nodes = @orgmode.parse_inlines(
    "Hello *bold* /italic/ ~code~ =raw= [[https://moonbitlang.com][MoonBit]] [fn:1] <2026-12-25 Fri>",
  )
  assert_true(
    nodes.contains(@orgmode.Inline::Bold([@orgmode.Inline::Text("bold")])),
  )
  assert_true(
    nodes.contains(@orgmode.Inline::Italic([@orgmode.Inline::Text("italic")])),
  )
  assert_true(nodes.contains(@orgmode.Inline::Code("code")))
  assert_true(nodes.contains(@orgmode.Inline::Verbatim("raw")))
  assert_true(
    nodes.contains(
      @orgmode.Inline::Link(
        target="https://moonbitlang.com",
        description=Some("MoonBit"),
      ),
    ),
  )
  assert_true(nodes.contains(@orgmode.Inline::FootnoteRef("1")))
  let plain = @orgmode.inlines_to_plain_text(nodes)
  assert_eq(plain, "Hello bold italic code raw MoonBit [fn:1] <2026-12-25 Fri>")
}

///|
test "parse_inlines respects word boundaries for snake_case and math" {
  let nodes = @orgmode.parse_inlines("foo_bar_baz and 2*3*4 stay plain")
  assert_eq(nodes, [@orgmode.Inline::Text("foo_bar_baz and 2*3*4 stay plain")])
}
