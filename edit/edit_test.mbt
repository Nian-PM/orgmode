///|
fn must_plan(
  src : String,
  target : @edit.TargetRef,
  op : @edit.EditOp,
  allow_force~ : Bool = false,
) -> @edit.EditPlan {
  match @edit.plan_edit(@orgmode.analyze(src), target, op, allow_force~) {
    Ok(p) => p
    Err(e) =>
      abort("expected plan Ok, got " + @edit.edit_error_to_json(e).stringify())
  }
}

///|
fn must_apply(src : String, plan : @edit.EditPlan) -> @edit.EditResult {
  match @edit.apply_checked(src, plan) {
    Ok(r) => r
    Err(e) =>
      abort("expected apply Ok, got " + @edit.edit_error_to_json(e).stringify())
  }
}

///|
test "SetTodo updates existing keyword and inserts missing one" {
  let src = "* TODO Alpha\n:PROPERTIES:\n:ID: a1\n:END:\n* Beta\n:PROPERTIES:\n:CUSTOM_ID: b2\n:END:\n"
  let r1 = must_apply(src, must_plan(src, ById("a1"), SetTodo("DONE")))
  assert_eq(
    r1.new_source,
    "* DONE Alpha\n:PROPERTIES:\n:ID: a1\n:END:\n* Beta\n:PROPERTIES:\n:CUSTOM_ID: b2\n:END:\n",
  )
  assert_eq(r1.diff.impact.tasks_left_open, 1)
  let r2 = must_apply(src, must_plan(src, ByCustomId("b2"), SetTodo("TODO")))
  assert_true(r2.new_source.contains("* TODO Beta\n"))
  assert_true(
    @edit.plan_edit(@orgmode.analyze(src), ById("a1"), SetTodo("NOPE"))
    is Err(UnknownTodoKeyword("NOPE")),
  )
}

///|
test "ClearTodo succeeds normally and refuses accidental DONE activation" {
  let ok_src = "* TODO [#A] Clean task :work:\n"
  let r = must_apply(ok_src, must_plan(ok_src, ByHeadingIndex(0), ClearTodo))
  assert_eq(r.new_source, "* [#A] Clean task :work:\n")
  let done_src = "* TODO DONE shadow\n"
  let p_done = must_plan(done_src, ByHeadingIndex(0), ClearTodo)
  assert_true(
    @edit.apply_checked(done_src, p_done) is Err(PostEditVerificationFailed(_)),
  )
  let cmt_src = "* TODO COMMENT secret\n"
  let before_cmt = @orgmode.analyze(cmt_src).headings[0].is_commented
  let r_cmt = must_apply(
    cmt_src,
    must_plan(cmt_src, ByHeadingIndex(0), ClearTodo),
  )
  assert_eq(
    @orgmode.analyze(r_cmt.new_source).headings[0].is_commented,
    before_cmt,
  )
  assert_eq(r_cmt.new_source, "* COMMENT secret\n")
}

///|
test "SetPriority adds changes and clears priority" {
  let base = "* TODO Task\n"
  let r_add = must_apply(
    base,
    must_plan(base, ByHeadingIndex(0), SetPriority(Some(@orgmode.A))),
  )
  assert_eq(r_add.new_source, "* TODO [#A] Task\n")
  let r_chg = must_apply(
    r_add.new_source,
    must_plan(
      r_add.new_source,
      ByHeadingIndex(0),
      SetPriority(Some(@orgmode.C)),
    ),
  )
  assert_eq(r_chg.new_source, "* TODO [#C] Task\n")
  let r_clr = must_apply(
    r_chg.new_source,
    must_plan(r_chg.new_source, ByHeadingIndex(0), SetPriority(None)),
  )
  assert_eq(r_clr.new_source, "* TODO Task\n")
}

///|
test "AddTag and RemoveTag handle creation append and full removal" {
  let src = "* Task\n"
  let r1 = must_apply(src, must_plan(src, ByHeadingIndex(0), AddTag("core")))
  assert_eq(r1.new_source, "* Task :core:\n")
  let r2 = must_apply(
    r1.new_source,
    must_plan(r1.new_source, ByHeadingIndex(0), AddTag("urgent")),
  )
  assert_eq(r2.new_source, "* Task :core:urgent:\n")
  let r3 = must_apply(
    r2.new_source,
    must_plan(r2.new_source, ByHeadingIndex(0), RemoveTag("core")),
  )
  assert_eq(r3.new_source, "* Task :urgent:\n")
  let r4 = must_apply(
    r3.new_source,
    must_plan(r3.new_source, ByHeadingIndex(0), RemoveTag("urgent")),
  )
  assert_eq(r4.new_source, "* Task\n")
  assert_true(
    @edit.plan_edit(@orgmode.analyze(src), ByHeadingIndex(0), AddTag("bad:tag"))
    is Err(InvalidTag(_)),
  )
  assert_true(
    @edit.plan_edit(
      @orgmode.analyze(src),
      ByHeadingIndex(0),
      AddTag("bad\ntag"),
    )
    is Err(InvalidTag(_)),
  )
}

///|
test "SetProperty updates existing slot inserts into drawer and creates CRLF drawer" {
  let existing = "* Task\n:PROPERTIES:\n:ID: p1\n:EMPTY:\n:END:\n"
  let r_upd = must_apply(
    existing,
    must_plan(existing, ById("p1"), SetProperty("ID", "p2")),
  )
  assert_eq(r_upd.new_source, "* Task\n:PROPERTIES:\n:ID: p2\n:EMPTY:\n:END:\n")
  let r_empty = must_apply(
    existing,
    must_plan(existing, ById("p1"), SetProperty("EMPTY", "filled")),
  )
  assert_eq(
    r_empty.new_source,
    "* Task\n:PROPERTIES:\n:ID: p1\n:EMPTY: filled\n:END:\n",
  )
  let r_ins = must_apply(
    existing,
    must_plan(existing, ById("p1"), SetProperty("OWNER", "alice")),
  )
  assert_eq(
    r_ins.new_source,
    "* Task\n:PROPERTIES:\n:ID: p1\n:EMPTY:\n:OWNER: alice\n:END:\n",
  )
  let crlf = "* Task\r\nSCHEDULED: <2026-12-28 Mon>\r\nBody\r\n"
  let r_new = must_apply(
    crlf,
    must_plan(crlf, ByHeadingIndex(0), SetProperty("CUSTOM_ID", "c1")),
  )
  assert_eq(
    r_new.new_source,
    "* Task\r\nSCHEDULED: <2026-12-28 Mon>\r\n:PROPERTIES:\r\n:CUSTOM_ID: c1\r\n:END:\r\nBody\r\n",
  )
  assert_true(
    @edit.plan_edit(
      @orgmode.analyze(existing),
      ById("p1"),
      SetProperty("BAD KEY", "x"),
    )
    is Err(InvalidPropertyKey(_)),
  )
  assert_true(
    @edit.plan_edit(
      @orgmode.analyze(existing),
      ById("p1"),
      SetProperty("NOTE", "a\nb"),
    )
    is Err(InvalidValue(_)),
  )
}

///|
test "StaleSnapshot tampered plan repeater and logbook guards" {
  let src = "* TODO Task\n"
  let plan = must_plan(src, ByHeadingIndex(0), SetTodo("DONE"))
  assert_true(
    @edit.apply_checked("* TODO Changed\n", plan) is Err(StaleSnapshot(_)),
  )
  plan.edits.push(@edit.TextEdit::{
    span: @orgmode.Span::{ start: 0, end: 0, },
    replacement: "!",
    description: "tamper",
  })
  assert_true(
    @edit.apply_checked(src, plan) is Err(PostEditVerificationFailed(_)),
  )
  let rep_src = "* TODO Daily\nSCHEDULED: <2026-12-28 Mon +1d>\n"
  assert_true(
    @edit.plan_edit(
      @orgmode.analyze(rep_src),
      ByHeadingIndex(0),
      SetTodo("DONE"),
    )
    is Err(UnsupportedRepeater(_)),
  )
  let r_rep = must_apply(
    rep_src,
    must_plan(rep_src, ByHeadingIndex(0), SetTodo("DONE"), allow_force=true),
  )
  assert_true(r_rep.new_source.has_prefix("* DONE Daily"))
  let log_src = "* TODO Logged\n:LOGBOOK:\nCLOCK: [2026-12-28 Mon 09:00]--[2026-12-28 Mon 10:00] =>  1:00\n:END:\n"
  assert_true(
    @edit.plan_edit(@orgmode.analyze(log_src), ByHeadingIndex(0), ClearTodo)
    is Err(LogbookSideEffect(_)),
  )
  let r_log = must_apply(
    log_src,
    must_plan(log_src, ByHeadingIndex(0), ClearTodo, allow_force=true),
  )
  assert_true(r_log.new_source.has_prefix("* Logged\n"))
}

///|
test "TargetNotFound and AmbiguousTarget" {
  let dup = "* One\n:PROPERTIES:\n:ID: same\n:END:\n* Two\n:PROPERTIES:\n:ID: same\n:END:\n"
  let a = @orgmode.analyze(dup)
  assert_true(
    @edit.plan_edit(a, ById("missing"), ClearTodo) is Err(TargetNotFound(_)),
  )
  assert_true(
    @edit.plan_edit(a, ById("same"), ClearTodo) is Err(AmbiguousTarget(_)),
  )
  assert_true(
    @edit.plan_edit(a, ByHeadingIndex(5), ClearTodo) is Err(TargetNotFound(_)),
  )
}

///|
test "UTF-16 emoji prefix and suffix preservation" {
  let src = "🚀 preamble 🎉\n* TODO Launch 🌟\n尾巴 ✅\n"
  let plan = must_plan(src, ByHeadingIndex(0), SetTodo("DONE"))
  let res = must_apply(src, plan)
  assert_eq(
    res.new_source,
    "🚀 preamble 🎉\n* DONE Launch 🌟\n尾巴 ✅\n",
  )
  let prefix = src
    .clamped_view(start=0, end=res.unchanged_prefix_len)
    .to_owned()
  let suffix = src
    .clamped_view(
      start=src.length() - res.unchanged_suffix_len,
      end=src.length(),
    )
    .to_owned()
  assert_eq(prefix, "🚀 preamble 🎉\n* ")
  assert_eq(suffix, " Launch 🌟\n尾巴 ✅\n")
}

///|
test "JSON encoders emit explicit nulls for absent fields" {
  let src = "* TODO JSON task\n"
  let plan = must_plan(src, ByHeadingIndex(0), SetTodo("DONE"))
  let res = must_apply(src, plan)
  let pj = @edit.edit_plan_to_json(plan).stringify()
  let rj = @edit.edit_result_to_json(res).stringify()
  let ej = @edit.edit_error_to_json(OverlappingEdits).stringify()
  let sj = @edit.edit_error_to_json(StaleSnapshot(expected="a", actual="b")).stringify()
  assert_true(pj.contains("\"expected_source_hash\":"))
  assert_true(rj.contains("\"unchanged_prefix_len\":"))
  assert_true(ej.contains("\"message\":null"))
  assert_true(ej.contains("\"expected\":null"))
  assert_true(sj.contains("\"message\":null"))
  assert_true(sj.contains("\"expected\":\"a\""))
}
