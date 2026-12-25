///|
test "render_markdown produces valid GFM headings, tables, code blocks, and tasks" {
  let src =
    #|#+TITLE: Demo Doc
    #|
    #|* TODO Ship *Parser*
    #|
    #|Visit [[https://moonbitlang.com][MoonBit]] and run ~moon test~.
    #|
    #|- [X] Core AST
    #|- [ ] Publish
    #|
    #|| Key | Value |
    #||-----+-------|
    #|| Lang | MoonBit |
    #|
    #|#+BEGIN_SRC moonbit
    #|let x = 42
    #|#+END_SRC
  let doc = @orgmode.parse(src)
  let md = @orgmode.render_markdown(doc)
  assert_true(md.contains("# Demo Doc"))
  assert_true(md.contains("## [TODO] Ship **Parser**"))
  assert_true(md.contains("[MoonBit](https://moonbitlang.com)"))
  assert_true(md.contains("`moon test`"))
  assert_true(md.contains("- [x] Core AST"))
  assert_true(md.contains("- [ ] Publish"))
  assert_true(md.contains("| Key | Value |"))
  assert_true(md.contains("| --- | --- |"))
  assert_true(md.contains("```moonbit\nlet x = 42\n```"))
}
