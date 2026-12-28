///|
test "lossless CST exact identity across edge cases" {
  let samples = [
    "", "\r", "\r\n\r\n", "#+NAME: orphan-eof\n", "#+NAME: orphan-blank\n\nBody\n",
    "#+NAME: before-heading\n* Heading 🚀\r\n", "#+NAME: q1\n#+BEGIN_QUOTE\nOuter\n#+BEGIN_QUOTE\nInner\n#+END_QUOTE\n#+END_QUOTE\n",
    "#+BEGIN_QUOTE\nUnclosed outer\n#+BEGIN_QUOTE\nUnclosed inner\n* Next Heading\n",
    "#+BEGIN_SRC moonbit\n* fake\n", ":PROPERTIES:\n:ID: abc\n:END:\r\n#+TITLE: File Props\r\n",
  ]
  for s in samples {
    let cst = @orgmode.parse_cst(s)
    assert_eq(cst.to_source(), s)
  }
}

///|
test "excess quote depth (>32) preserves exact lossless CST source" {
  let sb = StringBuilder()
  for _i = 0; _i < 40; _i = _i + 1 {
    sb.write_string("#+BEGIN_QUOTE\n")
  }
  sb.write_string("Deep text\n")
  for _i = 0; _i < 40; _i = _i + 1 {
    sb.write_string("#+END_QUOTE\n")
  }
  let s = sb.to_string()
  assert_eq(@orgmode.parse_cst(s).to_source(), s)
}

///|
test "export_agent_json emits null for Options and indexes Org-roam links" {
  let src =
    #|* Note A
    #|:PROPERTIES:
    #|:ID: uuid-a
    #|:END:
    #|Links: [[id:uuid-b][Note B]] and [[#sec-c][Sec C]].
    #|
  let json_str = @orgmode.export_agent_json(src)
  assert_true(json_str.contains("\"title\":null"))
  assert_true(json_str.contains("\"todo\":null"))
  assert_true(json_str.contains("\"priority\":null"))
  assert_true(json_str.contains("\"custom_id\":null"))
  assert_true(json_str.contains("\"id:uuid-b\""))
  assert_true(json_str.contains("\"custom_id:sec-c\""))
  let cst = @orgmode.parse_cst(src)
  assert_eq(cst.links.length(), 2)
  assert_eq(cst.links[0].kind, @orgmode.LinkKind::Id("uuid-b"))
  assert_eq(cst.links[1].kind, @orgmode.LinkKind::CustomId("sec-c"))
}

///|
test "UTF-16 surrogate pair boundary, utf8 offset, and LineIndex position" {
  let s = "a🚀b\r\nc"
  assert_true(@orgmode.is_valid_utf16_boundary(s, 0))
  assert_true(@orgmode.is_valid_utf16_boundary(s, 1))
  assert_true(!@orgmode.is_valid_utf16_boundary(s, 2))
  assert_true(@orgmode.is_valid_utf16_boundary(s, 3))
  assert_eq(@orgmode.utf16_to_utf8_offset(s, 3), 5)
  assert_eq(@orgmode.utf16_to_utf8_offset(s, 4), 6)
  let li = @orgmode.build_line_index(s)
  assert_eq(li.line_count(), 2)
  assert_eq(li.offset_to_position(6), @orgmode.Position::{ line: 2, column: 1, })
}

///|
test "table cell inline code containing emoji surrogate pair renders cleanly" {
  let doc = @orgmode.parse("| A |\n|---|\n| ~a🚀b~ |\n")
  let md = @orgmode.render_markdown(doc)
  assert_true(md.contains("`a🚀b`"))
  assert_true(!md.contains("\u{FFFD}"))
}

///|
test "audit regressions: no dup malformed prop diag, clean quote & spaced code span" {
  let bad_prop = "* H\n:PROPERTIES:\n:BAD\n:END:\n"
  let a = @orgmode.analyze(bad_prop)
  let prop_diags = a.diagnostics.filter(fn(d) {
    d.code == @orgmode.DiagnosticCode::MalformedPropertyDrawer
  })
  assert_eq(prop_diags.length(), 1)
  let no_end_diags = @orgmode.analyze("* H\n:PROPERTIES:\n:BAD\n").diagnostics.filter(fn(
      d,
    ) {
      d.code == @orgmode.DiagnosticCode::MalformedPropertyDrawer
    },
  )
  assert_eq(no_end_diags.length(), 1)
  let q_md = @orgmode.render_markdown(
    @orgmode.parse("#+BEGIN_QUOTE\nhello\n#+END_QUOTE\n"),
  )
  assert_eq(q_md, "> hello\n\n")
  let sp_md = @orgmode.render_markdown(@orgmode.OrgDocument::{
    title: None,
    author: None,
    date: None,
    keywords: [],
    preamble: [@orgmode.Block::Paragraph([@orgmode.Inline::Code(" foo ")])],
    headings: [],
  })
  assert_eq(sp_md, "`  foo  `\n\n")
}

///|
test "Wave A/B: deep unique tags stay fast and lossless" {
  let sb = StringBuilder()
  for lvl = 1; lvl <= 500; lvl = lvl + 1 {
    for _k = 0; _k < lvl; _k = _k + 1 {
      sb.write_char('*')
    }
    sb.write_string(" Node ")
    sb.write_string(lvl.to_string())
    sb.write_string(" :t")
    sb.write_string(lvl.to_string())
    sb.write_string(":\n")
  }
  let src = sb.to_string()
  let cst = @orgmode.parse_cst(src)
  assert_eq(cst.to_source(), src)
  assert_eq(cst.sections.length(), 500)
  assert_eq(cst.sections[499].effective_tags.length(), 500)
}

///|
test "Wave A/B: multi-line code span suppresses fake timestamp and keeps link line" {
  let src = "Start ~code <2026-99-99 bad>\nstill code~ [[id:abc][line2\nlink]]\n"
  let a = @orgmode.analyze(src)
  assert_eq(a.cst.to_source(), src)
  let bad_ts = a.diagnostics.filter(fn(d) {
    d.code == @orgmode.DiagnosticCode::InvalidTimestamp
  })
  assert_eq(bad_ts.length(), 0)
  assert_eq(a.links.length(), 1)
  assert_eq(a.links[0].line, 2)
  assert_eq(a.links[0].kind, @orgmode.LinkKind::Id("abc"))
}

///|
test "Wave A/B: indented single-line paragraph is not GFM CodeBlock" {
  let src = "    not a code block in org\n"
  let doc = @orgmode.parse(src)
  let md = @orgmode.render_markdown(doc)
  assert_true(!md.has_prefix("    "))
  assert_eq(md, "not a code block in org\n\n")
  assert_eq(@orgmode.parse_cst(src).to_source(), src)
}

///|
test "Wave A/B: invalid planning line keeps attached PROPERTIES and typed flag" {
  let src = "* TODO Task\nSCHEDULED: <2026-99-99 Bad>\n:PROPERTIES:\n:ID: keep-me\n:END:\n"
  let a = @orgmode.analyze(src)
  assert_eq(a.cst.to_source(), src)
  assert_eq(a.headings.length(), 1)
  assert_eq(a.headings[0].id, Some("keep-me"))
  assert_eq(a.headings[0].invalid_planning_line, Some(2))
  assert_true(a.headings[0].body.length() >= 1)
}

///|
test "Wave A/B: CLOCK inside BEGIN_QUOTE is ignored" {
  let src = "* Task\n#+BEGIN_QUOTE\nCLOCK: [2026-12-27 Sun 09:00]--[2026-12-27 Sun 11:00] =>  2:00\n#+END_QUOTE\n"
  let cst = @orgmode.parse_cst(src)
  assert_eq(cst.to_source(), src)
  assert_eq(cst.sections[0].clocks.length(), 0)
}

///|
test "Wave A/B: table negative cell, code-span pipe, and nested link brackets" {
  let src = "|-1|2|\n| ~a | b~ | [[https://example.org/a(b)][link [1]]] |\n"
  let cst = @orgmode.parse_cst(src)
  assert_eq(cst.to_source(), src)
  assert_eq(cst.links.length(), 1)
  assert_eq(cst.links[0].target, "https://example.org/a(b)")
  let md = @orgmode.render_markdown(@orgmode.cst_to_document(cst))
  assert_true(md.contains("`a \\| b`"))
  assert_true(md.contains("[link \\[1\\]](https://example.org/a%28b%29)"))
}

///|
test "Wave A/B: id links render anchors and ARCHIVE renders headline stub" {
  let src = "* Parent :ARCHIVE:\n:PROPERTIES:\n:ID: p-1\n:END:\nHidden body [[id:p-1][Self]]\n** Hidden child\n* Visible\nSee [[id:p-1][Docs]].\n"
  let doc = @orgmode.parse(src)
  let html = @orgmode.render_html(doc)
  let md = @orgmode.render_markdown(doc)
  assert_true(html.contains("id=\"org-id-p-1\""))
  assert_true(html.contains("href=\"#org-id-p-1\""))
  assert_true(!html.contains("Hidden body"))
  assert_true(!html.contains("Hidden child"))
  assert_true(md.contains("[Docs](#org-id-p-1)"))
  assert_true(!md.contains("Hidden body"))
  assert_true(!md.contains("Hidden child"))
}

///|
test "Wave A/B: nested, multiline, description lists and VERSE/CENTER/WARNING" {
  let src = "- parent\n  - child 1\n  - child 2\n- Term A :: Definition A\n  continued\n\n#+BEGIN_VERSE\nLine one\nLine two\n#+END_VERSE\n\n#+BEGIN_CENTER\nCentered\n#+END_CENTER\n\n#+BEGIN_WARNING\nBe careful\n#+END_WARNING\n"
  let cst = @orgmode.parse_cst(src)
  assert_eq(cst.to_source(), src)
  let doc = @orgmode.cst_to_document(cst)
  let md = @orgmode.render_markdown(doc)
  let html = @orgmode.render_html(doc)
  assert_true(md.contains("- parent\n  - child 1\n  - child 2\n"))
  assert_true(md.contains("**Term A**: Definition A"))
  assert_true(md.contains("> Line one  \n> Line two"))
  assert_true(md.contains("> Centered"))
  assert_true(md.contains("> [!WARNING]"))
  assert_true(html.contains("<dl>"))
  assert_true(html.contains("org-verse"))
  assert_true(html.contains("org-center"))
  assert_true(html.contains("org-warning"))
  assert_eq(@orgmode.parse(@orgmode.format_org(doc)), doc)
}

///|
test "Wave A/B: 512 unclosed quotes emit 512 diagnostics; body dup ID; empty SRC" {
  let sb = StringBuilder()
  for _i = 0; _i < 512; _i = _i + 1 {
    sb.write_string("#+BEGIN_QUOTE\n")
  }
  let qsrc = sb.to_string()
  let qa = @orgmode.analyze(qsrc)
  assert_eq(qa.cst.to_source(), qsrc)
  let unclosed = qa.diagnostics.filter(fn(d) {
    d.code == @orgmode.DiagnosticCode::UnclosedBlock
  })
  assert_eq(unclosed.length(), 512)
  let dup_src = "* A\n:PROPERTIES:\n:ID: dup\n:END:\nBody\n:PROPERTIES:\n:ID: dup\n:END:\n"
  let da = @orgmode.analyze(dup_src)
  let dup_diags = da.diagnostics.filter(fn(d) {
    d.code == @orgmode.DiagnosticCode::DuplicateId
  })
  assert_eq(dup_diags.length(), 1)
  let empty_src = "#+BEGIN_SRC python\n#+END_SRC\n"
  let edoc = @orgmode.parse(empty_src)
  assert_eq(@orgmode.format_org(edoc), "#+BEGIN_SRC python\n#+END_SRC\n\n")
  assert_eq(@orgmode.render_markdown(edoc), "```python\n```\n\n")
}

///|
test "Re-audit regressions: dual CUSTOM_ID+ID, pipe-adjacent code cell, special/verse diags, desc emph" {
  // P1-1: heading with BOTH :CUSTOM_ID: and :ID: keeps both anchors in HTML
  let dual_src = "* Dual\n:PROPERTIES:\n:CUSTOM_ID: my-custom\n:ID: my-id\n:END:\nSee [[id:my-id][Link]].\n"
  let dual_html = @orgmode.render_html(@orgmode.parse(dual_src))
  assert_true(dual_html.contains("id=\"my-custom\""))
  assert_true(dual_html.contains("id=\"org-id-my-id\""))
  assert_true(dual_html.contains("href=\"#org-id-my-id\""))
  assert_eq(@orgmode.parse_cst(dual_src).to_source(), dual_src)

  // P1-2: |~a | b~|c| preserves code span containing pipe without surrounding spaces
  let tbl_src = "|~a | b~|c|\n"
  let tbl_cst = @orgmode.parse_cst(tbl_src)
  assert_eq(tbl_cst.to_source(), tbl_src)
  let tbl_row = @orgmode.parse_table_row("|~a | b~|c|")
  assert_eq(tbl_row, Some(@orgmode.TableRow::Cells(["~a | b~", "c"])))

  // P1-3: unclosed & crossed Special blocks emit UnclosedBlock diagnostics
  let unclosed_center = "#+BEGIN_CENTER\nhello\n"
  let uc_a = @orgmode.analyze(unclosed_center)
  assert_eq(uc_a.cst.to_source(), unclosed_center)
  assert_eq(
    uc_a.diagnostics
    .filter(fn(d) { d.code == @orgmode.DiagnosticCode::UnclosedBlock })
    .length(),
    1,
  )
  let crossed = "#+BEGIN_FOO\n#+BEGIN_QUOTE\ninner\n#+END_FOO\n"
  let cr_a = @orgmode.analyze(crossed)
  assert_eq(cr_a.cst.to_source(), crossed)
  assert_eq(
    cr_a.diagnostics
    .filter(fn(d) { d.code == @orgmode.DiagnosticCode::UnclosedBlock })
    .length(),
    2,
  )
  let nested_unclosed = "#+BEGIN_FOO\n#+BEGIN_FOO\ninner\n#+END_FOO\n"
  let nu_a = @orgmode.analyze(nested_unclosed)
  assert_eq(nu_a.cst.to_source(), nested_unclosed)
  assert_eq(
    nu_a.diagnostics
    .filter(fn(d) { d.code == @orgmode.DiagnosticCode::UnclosedBlock })
    .length(),
    1,
  )

  // P1-4: VERSE indexes links/diags and escapes leading # in Markdown
  let verse_src = "#+BEGIN_VERSE\n# fake heading [[id:v1][VerseLink]] <2026-99-99 bad>\n#+END_VERSE\n"
  let v_a = @orgmode.analyze(verse_src)
  assert_eq(v_a.cst.to_source(), verse_src)
  assert_eq(v_a.links.length(), 1)
  assert_eq(v_a.links[0].kind, @orgmode.LinkKind::Id("v1"))
  assert_eq(
    v_a.diagnostics
    .filter(fn(d) { d.code == @orgmode.DiagnosticCode::InvalidTimestamp })
    .length(),
    1,
  )
  let v_md = @orgmode.render_markdown(v_a.document)
  assert_true(v_md.contains("> \\# fake heading"))

  // P2-2 & P2-3: emphasis protects `::` inside description list; plain item gets <dt></dt>
  let desc_src = "- *bold :: inside*\n- Term :: Def\n- Plain item in dl\n"
  let d_cst = @orgmode.parse_cst(desc_src)
  assert_eq(d_cst.to_source(), desc_src)
  let d_doc = @orgmode.cst_to_document(d_cst)
  match d_doc.preamble[0] {
    @orgmode.Block::List(items~, ..) => {
      assert_eq(items.length(), 3)
      assert_eq(items[0].term, None)
      assert_true(items[1].term is Some(_))
      assert_eq(items[2].term, None)
    }
    _ => fail("expected List")
  }
  let d_html = @orgmode.render_html(d_doc)
  assert_true(d_html.contains("<dt></dt>"))

  // P2-8: :PROPERTIES: inside #+BEGIN_QUOTE does not trigger false DuplicateId
  let q_dup = "* Real\n:PROPERTIES:\n:ID: dup-q\n:END:\n#+BEGIN_QUOTE\n:PROPERTIES:\n:ID: dup-q\n:END:\n#+END_QUOTE\n"
  let qd_a = @orgmode.analyze(q_dup)
  assert_eq(qd_a.cst.to_source(), q_dup)
  assert_eq(
    qd_a.diagnostics
    .filter(fn(d) { d.code == @orgmode.DiagnosticCode::DuplicateId })
    .length(),
    0,
  )

  // Excess validly-closed special blocks (>32) emit 0 false UnclosedBlock diagnostics
  let csb = StringBuilder()
  for _i = 0; _i < 40; _i = _i + 1 {
    csb.write_string("#+BEGIN_CENTER\n")
  }
  csb.write_string("ok\n")
  for _i = 0; _i < 40; _i = _i + 1 {
    csb.write_string("#+END_CENTER\n")
  }
  let c40 = csb.to_string()
  let c40_a = @orgmode.analyze(c40)
  assert_eq(c40_a.cst.to_source(), c40)
  assert_eq(
    c40_a.diagnostics
    .filter(fn(d) { d.code == @orgmode.DiagnosticCode::UnclosedBlock })
    .length(),
    0,
  )
}

///|
test "Opus 5.5 regressions: unclosed src/drawer preserve headings; special end index is O(n log n)" {
  // P1-1a: unclosed #+BEGIN_SRC stops at next heading so later headings survive
  let unclosed_src = "* A\n#+BEGIN_SRC sh\n* B\n* C\n"
  let us_a = @orgmode.analyze(unclosed_src)
  assert_eq(us_a.cst.to_source(), unclosed_src)
  assert_eq(us_a.headings.length(), 3)
  assert_eq(
    us_a.diagnostics
    .filter(fn(d) { d.code == @orgmode.DiagnosticCode::UnclosedBlock })
    .length(),
    1,
  )
  // P1-1b: closed #+BEGIN_SRC still shields fake heading lines (Pandoc parity)
  let closed_src = "* A\n#+BEGIN_SRC sh\n* B\n#+END_SRC\n"
  let cs_a = @orgmode.analyze(closed_src)
  assert_eq(cs_a.cst.to_source(), closed_src)
  assert_eq(cs_a.headings.length(), 1)
  // P1-1c: generic drawer breaks at heading line (Emacs Org precedence)
  let drw_hdr = "* A\n:NOTES:\ntext\n* B\n:END:\n"
  let dh_a = @orgmode.analyze(drw_hdr)
  assert_eq(dh_a.cst.to_source(), drw_hdr)
  assert_eq(dh_a.headings.length(), 2)
  // P1-2a: many unmatched unique #+BEGIN_X<i> stay O(n log n) & lossless
  let sb = StringBuilder()
  for k = 0; k < 2000; k = k + 1 {
    sb.write_string("text\n#+BEGIN_X")
    sb.write_string(k.to_string())
    sb.write_string("\n\n")
  }
  let uniq_sp = sb.to_string()
  let up_a = @orgmode.analyze(uniq_sp)
  assert_eq(up_a.cst.to_source(), uniq_sp)
  // Without blank lines, scan_paragraph merges them in O(n log n) too
  let sb_nb = StringBuilder()
  for k = 0; k < 2000; k = k + 1 {
    sb_nb.write_string("text\n#+BEGIN_X")
    sb_nb.write_string(k.to_string())
    sb_nb.write_char('\n')
  }
  let uniq_nb = sb_nb.to_string()
  assert_eq(@orgmode.parse_cst(uniq_nb).to_source(), uniq_nb)
  // P1-2b: nested same-name special blocks stay O(n log n) & lossless
  let sb2 = StringBuilder()
  for _k = 0; _k < 1000; _k = _k + 1 {
    sb2.write_string("#+BEGIN_FOO\n")
  }
  for _k = 0; _k < 1000; _k = _k + 1 {
    sb2.write_string("#+END_FOO\n")
  }
  let nest_sp = sb2.to_string()
  assert_eq(@orgmode.parse_cst(nest_sp).to_source(), nest_sp)
  // P1-2c: #+ followed by many lines containing ]: stays bounded
  let sb3 = StringBuilder()
  sb3.write_string("#+START\n")
  for _k = 0; _k < 2000; _k = _k + 1 {
    sb3.write_string("foo ]: bar\n")
  }
  let kw_trap = sb3.to_string()
  assert_eq(@orgmode.parse_cst(kw_trap).to_source(), kw_trap)
}
