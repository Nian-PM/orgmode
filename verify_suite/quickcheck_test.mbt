///|
#derive(Debug)
priv struct AdvOrg(String)

///|
impl @quickcheck.Arbitrary for AdvOrg with fn arbitrary(size, rs) {
  let toks = [
    "* TODO Title :a:b:\n", "** DONE Sub [#A]\r\n", "#+TITLE: Hello 🚀\n", "#+BEGIN_SRC python\n* fake\n#+END_SRC\n",
    "#+BEGIN_QUOTE\ntext\n#+END_QUOTE\n", "#+BEGIN_QUOTE\n", ":PROPERTIES:\n:ID: x\n:END:\n",
    ":PROPERTIES:\n:BAD\n", "- [X] ok\n- [ ] no\n", "| a | b |\n|---+---|\n| 1 | 2 |\n",
    "  * indented\r\n", "*\nhello\n", "[[javascript:alert(1)][xss]]\n", "[[https://example.org][ok]]\n",
    "<2026-12-28 Mon +1w>\n", "CLOCK: [2026-12-28 Mon 09:00]--[2026-12-28 Mon 10:00] => 1:00\n",
    "中文 café 👨‍👩‍👧‍👦\n", "\n", "-----\n", "foo_bar *bold* ~code~\n",
    "#+BEGIN_COMMENT\nsecret\n#+END_COMMENT\n", "#+NAME: tbl1\n", "[fn:1] https://x.org\n",
    "plain\r", "bare",
  ]
  let n = rs.next_positive_int() % (size % 12 + 1) + 1
  let sb = StringBuilder()
  for _i = 0; _i < n; _i = _i + 1 {
    sb.write_string(toks[rs.next_positive_int() % toks.length()])
  }
  AdvOrg(sb.to_string())
}

///|
impl @shrink.Shrink for AdvOrg with fn shrink(_x) {
  Iter::empty()
}

///|
#derive(Debug)
priv struct StructuredOrg(String)

///|
impl @quickcheck.Arbitrary for StructuredOrg with fn arbitrary(_size, rs) {
  let sb = StringBuilder()
  let n = rs.next_positive_int() % 4 + 1
  for i = 0; i < n; i = i + 1 {
    let kw = if i % 2 == 0 { "TODO" } else { "DONE" }
    sb.write_string("* \{kw} Heading \{i} :t\{i}:\n")
    sb.write_string(
      "Text *bold* and ~code~ and [[file:a\\[b\\]c.txt][ok]].\n\n",
    )
  }
  StructuredOrg(sb.to_string())
}

///|
impl @shrink.Shrink for StructuredOrg with fn shrink(_x) {
  Iter::empty()
}

///|
#derive(Debug)
priv struct RawSoup(String)

///|
impl @quickcheck.Arbitrary for RawSoup with fn arbitrary(_size, rs) {
  let alpha = "*#+-:|[]<>_~=`!()&\\ \t\r\nabc1🚀中"
  let n = rs.next_positive_int() % 48 + 1
  let sb = StringBuilder()
  for _i = 0; _i < n; _i = _i + 1 {
    let idx = rs.next_positive_int() % alpha.length()
    let cu = alpha.code_unit_at(idx).to_int()
    if cu >= 0xD800 && cu <= 0xDBFF && idx + 1 < alpha.length() {
      sb.write_string(alpha.clamped_view(start=idx, end=idx + 2).to_owned())
    } else if cu >= 0xDC00 && cu <= 0xDFFF {
      sb.write_char('x')
    } else {
      sb.write_char(cu.unsafe_to_char())
    }
  }
  RawSoup(sb.to_string())
}

///|
impl @shrink.Shrink for RawSoup with fn shrink(_x) {
  Iter::empty()
}

///|
test "qc 1/8: lossless CST exact identity (300 adversarial inputs)" {
  @quickcheck.check(
    fn(x : AdvOrg) { @orgmode.parse_cst(x.0).to_source() == x.0 },
    count=300,
    seed=101UL,
  )
}

///|
test "qc 2/8: totality & lossless CST on raw char soup (300 inputs)" {
  @quickcheck.check(
    fn(x : RawSoup) {
      let cst = @orgmode.parse_cst(x.0)
      if cst.to_source() != x.0 {
        return false
      }
      let doc = @orgmode.cst_to_document(cst)
      ignore(@orgmode.format_org(doc))
      ignore(@orgmode.render_html(doc))
      ignore(@orgmode.render_markdown(doc))
      ignore(@orgmode.export_agent_json(x.0))
      ignore(@calendar.extract_clock_report_cst(cst))
      true
    },
    count=300,
    seed=202UL,
  )
}

///|
test "qc 3/8: structured AST round-trip (250 inputs)" {
  @quickcheck.check(
    fn(x : StructuredOrg) {
      let d1 = @orgmode.parse(x.0)
      @orgmode.parse(@orgmode.format_org(d1)) == d1
    },
    count=250,
    seed=303UL,
  )
}

///|
test "qc 4/8: canonical format_org idempotence (250 inputs)" {
  @quickcheck.check(
    fn(x : AdvOrg) {
      let f1 = @orgmode.format_org(@orgmode.parse(x.0))
      let f2 = @orgmode.format_org(@orgmode.parse(f1))
      f1 == f2
    },
    count=250,
    seed=404UL,
  )
}

///|
test "qc 5/8: UTF-16 span bounds & monotonic utf8 offsets (250 inputs)" {
  @quickcheck.check(
    fn(x : AdvOrg) {
      let s = x.0
      let len = s.length()
      let cst = @orgmode.parse_cst(s)
      for sec in cst.sections {
        if sec.location.full_span.start < 0 ||
          sec.location.full_span.end > len ||
          !@orgmode.is_valid_utf16_boundary(s, sec.location.headline_span.start) ||
          !@orgmode.is_valid_utf16_boundary(s, sec.location.headline_span.end) {
          return false
        }
      }
      let mut prev = -1
      for off = 0; off <= len; off = off + 1 {
        if !@orgmode.is_valid_utf16_boundary(s, off) {
          continue
        }
        let u8 = @orgmode.utf16_to_utf8_offset(s, off)
        if u8 < prev {
          return false
        }
        prev = u8
      }
      true
    },
    count=250,
    seed=505UL,
  )
}

///|
test "qc 6/8: HTML XSS & Markdown non-escalation (250 inputs)" {
  @quickcheck.check(
    fn(x : RawSoup) {
      let doc = @orgmode.OrgDocument::{
        title: None,
        author: None,
        date: None,
        keywords: [],
        preamble: [@orgmode.Block::Paragraph([@orgmode.Inline::Text(x.0)])],
        headings: [],
      }
      let html = @orgmode.render_html(doc)
      let md = @orgmode.render_markdown(doc)
      !html.contains("<script>") &&
      !html.contains("href=\"javascript:") &&
      !md.contains("<script>") &&
      !md.has_prefix("# ")
    },
    count=250,
    seed=606UL,
  )
}

///|
test "qc 7/8: calendar epoch & repeater algebra (200 inputs)" {
  @quickcheck.check(
    fn(offset : Int32) {
      let days = offset % 100000
      let d = @calendar.from_epoch_days(days)
      if @calendar.to_epoch_days(d) != days {
        return false
      }
      match @calendar.parse_iso(@calendar.format_iso(d)) {
        Some(d2) => d2 == d
        None => false
      }
    },
    count=200,
    seed=707UL,
  )
}

///|
test "qc 8/8: surgical edit byte-exact prefix & suffix preservation (150 inputs)" {
  @quickcheck.check(
    fn(seed : Int32) {
      let tag = "t" + ((seed & 0x7FFFFFFF) % 90 + 10).to_string()
      let src = "* First\nBody 🚀\n* TODO Second :keep:\nTail text.\n"
      let a = @orgmode.analyze(src)
      match
        @edit.plan_edit(
          a,
          @edit.TargetRef::ByHeadingIndex(1),
          @edit.EditOp::AddTag(tag),
        ) {
        Ok(plan) =>
          match @edit.apply_checked(src, plan) {
            Ok(res) =>
              res.unchanged_prefix_len > 0 &&
              res.unchanged_suffix_len > 0 &&
              @orgmode.parse_cst(res.new_source).to_source() == res.new_source
            Err(_) => false
          }
        Err(_) => false
      }
    },
    count=150,
    seed=808UL,
  )
}
