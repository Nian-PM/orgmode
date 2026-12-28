///|
fn d(y : Int32, m : Int32, day : Int32) -> @calendar.Date {
  @calendar.make_date(y, m, day).unwrap()
}

///|
fn titles_of(xs : Array[@query.QueryMatch]) -> Array[String] {
  xs.map(fn(m) { m.title })
}

///|
fn with_unconfigured(
  a : @orgmode.Analysis,
  idxs : Array[Int32],
) -> @orgmode.Analysis {
  let hs = a.headings.mapi(fn(i, s) {
    if idxs.contains(i) {
      @orgmode.CstSection::{ ..s, todo_state: Some(Unconfigured), }
    } else {
      s
    }
  })
  @orgmode.Analysis::{ ..a, headings: hs, }
}

///|
test "kleene 3-valued logic with unconfigured TODO and invalid deadline" {
  let src =
    #|#+TODO: TODO | DONE
    #|* TODO Alpha :work:
    #|* DONE Beta :work:
    #|* TODO Gamma :work:
    #|* TODO Delta :home:
  let a2 = @orgmode.analyze(src)
  assert_eq(titles_of(@query.query_headings(a2, Open).matches), [
    "Alpha", "Gamma", "Delta",
  ])
  let a3 = with_unconfigured(a2, [2, 3])
  let r_all = @query.query_headings(a3, All([Open, Tag("work")]))
  assert_eq(titles_of(r_all.matches), ["Alpha"])
  assert_eq(titles_of(r_all.unknowns), ["Gamma"])
  let r_any = @query.query_headings(a3, Any([Open, Tag("work")]))
  assert_eq(titles_of(r_any.matches), ["Alpha", "Beta", "Gamma"])
  assert_eq(titles_of(r_any.unknowns), ["Delta"])
  let r_not = @query.query_headings(a3, Not(Open))
  assert_eq(titles_of(r_not.matches), ["Beta"])
  assert_eq(titles_of(r_not.unknowns), ["Gamma", "Delta"])
  let r_inv = @query.query_headings(
    @orgmode.analyze("* Bad\nDEADLINE: <2026-02-30 Mon>\n"),
    DeadlineBefore(d(2026, 3, 1)),
  )
  assert_eq(titles_of(r_inv.unknowns), ["Bad"])
  assert_eq(r_inv.unknowns[0].evidence[0].kind, "invalid_deadline")
}

///|
test "COMMENT and ARCHIVE visibility mask for roots and tree predicates" {
  let src =
    #|* Project
    #|** COMMENT Secret
    #|*** HiddenTask
    #|** Old :ARCHIVE:
    #|*** ArchivedTask
    #|** Active :now:
    #|*** SubTask
  let a = @orgmode.analyze(src)
  let r_def = @query.query_headings(a, LevelAtLeast(1))
  assert_eq(titles_of(r_def.matches), ["Project", "Active", "SubTask"])
  assert_eq(r_def.excluded_commented, 2)
  assert_eq(r_def.excluded_archived, 2)
  assert_eq(titles_of(@query.query_headings(a, Ancestor(Commented)).matches), [])
  assert_eq(titles_of(@query.query_headings(a, Descendant(Archived)).matches), [])
  assert_eq(
    titles_of(
      @query.query_headings(a, Ancestor(Commented), include_commented=true).matches,
    ),
    ["HiddenTask"],
  )
  assert_eq(
    titles_of(
      @query.query_headings(a, Descendant(Archived), include_archived=true).matches,
    ),
    ["Project", "Old"],
  )
  assert_eq(titles_of(@query.query_headings(a, Ancestor(Tag("now"))).matches), [
    "SubTask",
  ])
}

///|
test "LinksToId org-roam backlinks and property queries" {
  let src =
    #|* Target Node
    #|:PROPERTIES:
    #|:ID: abc-123
    #|:OWNER: alice
    #|:END:
    #|* Referrer One
    #|See [[id:abc-123][target]] and [[id:abc-123][again]].
    #|* Other Note
    #|See [[id:xyz-999]].
  let a = @orgmode.analyze(src)
  assert_eq(
    titles_of(
      @query.query_headings(a, All([HasId, Property("owner", "alice")])).matches,
    ),
    ["Target Node"],
  )
  let r_back = @query.query_headings(a, LinksToId("abc-123"))
  assert_eq(titles_of(r_back.matches), ["Referrer One"])
  assert_eq(r_back.matches[0].evidence.length(), 1)
  assert_eq(r_back.matches[0].evidence[0].kind, "link_id")
}

///|
test "planning date predicates Overdue DueSoon ScheduledBetween DeadlineBefore" {
  let src =
    #|* TODO PastDue
    #|DEADLINE: <2026-04-01 Wed>
    #|* TODO SoonTask
    #|DEADLINE: <2026-04-12 Sun>
    #|* DONE ClosedPast
    #|DEADLINE: <2026-04-01 Wed>
    #|* ScheduledInWindow
    #|SCHEDULED: <2026-04-15 Wed>
    #|* FutureTask
    #|DEADLINE: <2026-05-01 Fri>
  let a = @orgmode.analyze(src)
  let today = d(2026, 4, 10)
  assert_eq(titles_of(@query.query_headings(a, Overdue(today)).matches), [
    "PastDue",
  ])
  assert_eq(titles_of(@query.query_headings(a, DueSoon(today, 3)).matches), [
    "SoonTask",
  ])
  assert_eq(
    titles_of(
      @query.query_headings(a, ScheduledBetween(d(2026, 4, 14), d(2026, 4, 16))).matches,
    ),
    ["ScheduledInWindow"],
  )
  assert_eq(
    titles_of(@query.query_headings(a, DeadlineBefore(d(2026, 4, 12))).matches),
    ["PastDue", "ClosedPast"],
  )
  assert_eq(
    titles_of(
      @query.query_headings(a, DeadlineOnOrBefore(d(2026, 4, 12))).matches,
    ),
    ["PastDue", "SoonTask", "ClosedPast"],
  )
  assert_eq(
    titles_of(@query.query_headings(a, TitleContains("window")).matches),
    ["ScheduledInWindow"],
  )
}

///|
test "deep chain memoized Ancestor and Descendant without blowup" {
  let buf = StringBuilder()
  let depth = 80
  for i = 0; i < depth; i = i + 1 {
    for j = 0; j <= i; j = j + 1 {
      buf.write_string("*")
    }
    buf.write_string(" Node" + i.to_string())
    if i == 0 {
      buf.write_string(" :root:")
    }
    if i == depth - 1 {
      buf.write_string(" :leaf:")
    }
    buf.write_string("\n")
  }
  let a = @orgmode.analyze(buf.to_string())
  assert_eq(
    @query.query_headings(a, Ancestor(OwnTag("root"))).matches.length(),
    depth - 1,
  )
  assert_eq(
    @query.query_headings(a, Descendant(OwnTag("leaf"))).matches.length(),
    depth - 1,
  )
  assert_eq(
    @query.query_headings(
      a,
      All([Ancestor(OwnTag("root")), Descendant(OwnTag("leaf"))]),
    ).matches.length(),
    depth - 2,
  )
}

///|
test "evidence dedup and Option JSON null encoding" {
  let a = @orgmode.analyze("* Plain Heading\n* TODO [#A] Urgent :urgent:\n")
  let r_dup = @query.query_headings(a, All([Tag("urgent"), Tag("urgent")]))
  assert_eq(r_dup.matches.length(), 1)
  assert_eq(r_dup.matches[0].evidence.length(), 1)
  let j = @query.query_report_to_json(
    @query.query_headings(a, TitleContains("plain")),
  )
  match j {
    Object(root) => {
      assert_eq(root.get("schema_version"), Some(Json::string("1.0")))
      match root.get("matches") {
        Some(Array(ms)) =>
          match ms[0] {
            Object(m) => {
              assert_eq(m.get("todo"), Some(Json::null()))
              assert_eq(m.get("todo_state"), Some(Json::null()))
              assert_eq(m.get("priority"), Some(Json::null()))
            }
            _ => fail("expected match object")
          }
        _ => fail("expected matches array")
      }
    }
    _ => fail("expected root object")
  }
}
