///|
test "parse_property_drawer and parse_keyword_line" {
  let lines = [
    ":PROPERTIES:",
    ":ID: 2026-moonbit-01",
    ":EFFORT: 2:00",
    ":END:",
    "after",
  ]
  match @orgmode.parse_property_drawer(lines, 0) {
    Some((props, next_idx)) => {
      assert_eq(next_idx, 4)
      assert_eq(props, [("ID", "2026-moonbit-01"), ("EFFORT", "2:00")])
    }
    None => fail("expected property drawer")
  }
  assert_eq(
    @orgmode.parse_keyword_line("#+title: My Org Doc"),
    Some(("TITLE", "My Org Doc")),
  )
  assert_eq(@orgmode.parse_keyword_line("#+BEGIN_SRC moonbit"), None)
}

///|
test "parse_blocks handles src, quote, table, checkbox list, rule, and footnote" {
  let lines = [
    "#+BEGIN_SRC moonbit",
    "fn main { println(\"hi\") }",
    "#+END_SRC",
    "",
    "| Language | Backend |",
    "|----------+---------|",
    "| MoonBit  | Wasm    |",
    "",
    "- [X] Parser",
    "- [ ] Renderer",
    "",
    "-----",
    "[fn:1] Org syntax reference.",
  ]
  let blocks = @orgmode.parse_blocks(lines)
  assert_eq(blocks.length(), 5)
  assert_true(
    blocks[0] is @orgmode.Block::SrcBlock(language="moonbit", ..),
  )
  assert_true(blocks[1] is @orgmode.Block::Table(_))
  assert_true(blocks[2] is @orgmode.Block::List(ordered=false, ..))
  assert_eq(blocks[3], @orgmode.Block::HorizontalRule)
  assert_true(blocks[4] is @orgmode.Block::FootnoteDef(label="1", ..))
}
