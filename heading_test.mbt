///|
test "parse_heading_line full syntax with TODO, priority, inline title, and tags" {
  let h = @orgmode.parse_heading_line(
    "*** TODO [#A] Ship *orgmode* parser :moonbit:release:",
  )
  match h {
    Some(hdr) => {
      assert_eq(hdr.level, 3)
      assert_eq(hdr.todo, Some("TODO"))
      assert_eq(hdr.priority, Some(@orgmode.Priority::A))
      assert_eq(hdr.raw_title, "Ship *orgmode* parser")
      assert_eq(hdr.tags, ["moonbit", "release"])
      assert_eq(
        @orgmode.inlines_to_plain_text(hdr.title),
        "Ship orgmode parser",
      )
    }
    None => fail("expected heading header")
  }
}

///|
test "parse_heading_line ignores non-headings and supports custom TODO keywords" {
  assert_eq(@orgmode.parse_heading_line("*bold* text at line start"), None)
  let custom = @orgmode.parse_heading_line(
    "* REVIEW Check PR #42 :code:",
    todo_keywords=["REVIEW", "MERGED"],
  )
  match custom {
    Some(hdr) => {
      assert_eq(hdr.todo, Some("REVIEW"))
      assert_eq(hdr.raw_title, "Check PR #42")
      assert_eq(hdr.tags, ["code"])
    }
    None => fail("expected custom TODO heading")
  }
}
