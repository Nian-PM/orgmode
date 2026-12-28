///|
test "identical documents yield empty diff and summary" {
  let src =
    #|#+TODO: TODO NEXT | DONE
    #|* TODO [#A] Ship parser :core:
    #|DEADLINE: <2026-12-31 Thu>
    #|:PROPERTIES:
    #|:ID: ship-1
    #|:END:
  let d = @diff.diff_sources(src, src)
  assert_eq(d.before_hash, d.after_hash)
  assert_eq(d.workflow_changes, [])
  assert_eq(d.heading_diffs, [])
  assert_eq(d.diagnostics.added, [])
  assert_eq(d.diagnostics.resolved, [])
  assert_eq(d.impact.tasks_entered_open, 0)
  assert_eq(d.impact.tasks_left_open, 0)
  assert_eq(d.impact.deadlines_affected, 0)
  assert_eq(d.impact.tags_impacted, 0)
  assert_eq(@diff.render_diff_summary(d), "No semantic changes.")
}

///|
test "workflow bar flip updates todo states and open impact counters" {
  let before =
    #|#+TODO: TODO REVIEW | DONE
    #|* REVIEW Check PR
  let after =
    #|#+TODO: TODO | REVIEW DONE
    #|* REVIEW Check PR
  let d = @diff.diff_sources(before, after)
  assert_eq(d.workflow_changes, [FlippedToDone("REVIEW")])
  assert_eq(d.impact.tasks_left_open, 1)
  assert_eq(d.impact.tasks_entered_open, 0)
  assert_eq(d.heading_diffs[0].changes, [
    TodoChanged(
      before_kw=Some("REVIEW"),
      after_kw=Some("REVIEW"),
      before_state=Some(@orgmode.Open),
      after_state=Some(@orgmode.Done),
    ),
  ])
  let back = @diff.diff_sources(after, before)
  assert_eq(back.workflow_changes, [FlippedToOpen("REVIEW")])
  assert_eq(back.impact.tasks_entered_open, 1)
  assert_eq(back.impact.tasks_left_open, 0)
}

///|
test "ID and CUSTOM_ID move across duplicate-named parents" {
  let before =
    #|* Group
    #|:PROPERTIES:
    #|:ID: g-1
    #|:END:
    #|** Move me
    #|:PROPERTIES:
    #|:ID: item-1
    #|:END:
    #|** Move custom
    #|:PROPERTIES:
    #|:CUSTOM_ID: custom-1
    #|:END:
    #|* Group
    #|:PROPERTIES:
    #|:ID: g-2
    #|:END:
  let after =
    #|* Group
    #|:PROPERTIES:
    #|:ID: g-1
    #|:END:
    #|* Group
    #|:PROPERTIES:
    #|:ID: g-2
    #|:END:
    #|** Move me
    #|:PROPERTIES:
    #|:ID: item-1
    #|:END:
    #|** Move custom
    #|:PROPERTIES:
    #|:CUSTOM_ID: custom-1
    #|:END:
  let d = @diff.diff_sources(before, after)
  assert_eq(d.impact.headings_added, 0)
  assert_eq(d.impact.headings_removed, 0)
  assert_eq(d.heading_diffs.length(), 2)
  assert_eq(d.heading_diffs[0].key, ById("item-1"))
  assert_eq(d.heading_diffs[0].changes, [
    HierarchyChanged(
      before_level=2,
      after_level=2,
      before_path=["Group"],
      after_path=["Group"],
      before_parent=Some(ById("g-1")),
      after_parent=Some(ById("g-2")),
    ),
  ])
  assert_eq(d.heading_diffs[1].key, ByCustomId("custom-1"))
  assert_eq(d.heading_diffs[1].changes, [
    HierarchyChanged(
      before_level=2,
      after_level=2,
      before_path=["Group"],
      after_path=["Group"],
      before_parent=Some(ById("g-1")),
      after_parent=Some(ById("g-2")),
    ),
  ])
}

///|
test "top-down duplicate parent keeps path children anchored and rename fallback works" {
  let before =
    #|* Sprint
    #|:PROPERTIES:
    #|:ID: s-1
    #|:END:
    #|** Sync
    #|* Sprint
    #|:PROPERTIES:
    #|:ID: s-2
    #|:END:
    #|** TODO Sync
    #|** Implement authentication flow
  let after =
    #|* Sprint
    #|:PROPERTIES:
    #|:ID: s-2
    #|:END:
    #|** DONE Sync
    #|** Implement OAuth2 authentication flow
    #|* Sprint
    #|:PROPERTIES:
    #|:ID: s-1
    #|:END:
    #|** Sync
  let d = @diff.diff_sources(before, after)
  assert_eq(d.impact.headings_added, 0)
  assert_eq(d.impact.headings_removed, 0)
  assert_eq(d.impact.tasks_left_open, 1)
  assert_eq(d.heading_diffs.length(), 2)
  assert_eq(d.heading_diffs[0].changes, [
    TodoChanged(
      before_kw=Some("TODO"),
      after_kw=Some("DONE"),
      before_state=Some(@orgmode.Open),
      after_state=Some(@orgmode.Done),
    ),
  ])
  assert_eq(d.heading_diffs[1].changes, [
    TitleChanged(
      before="Implement authentication flow",
      after="Implement OAuth2 authentication flow",
    ),
  ])
}

///|
test "tags, priority, planning, properties, archive, comment changes" {
  let before =
    #|* TODO [#B] Release v1 :alpha:
    #|DEADLINE: <2026-12-20 Sun>
    #|:PROPERTIES:
    #|:ID: rel-1
    #|:OWNER: alice
    #|:TEMP: drop
    #|:END:
  let after =
    #|* TODO [#A] COMMENT Release v1 :beta:ARCHIVE:
    #|DEADLINE: <2026-12-25 Fri>
    #|:PROPERTIES:
    #|:ID: rel-1
    #|:OWNER: bob
    #|:EXTRA: keep
    #|:END:
  let d = @diff.diff_sources(before, after)
  assert_eq(d.impact.deadlines_affected, 1)
  assert_eq(d.impact.tags_impacted, 3)
  let cs = d.heading_diffs[0].changes
  assert_true(
    cs.contains(
      PriorityChanged(before=Some(@orgmode.B), after=Some(@orgmode.A)),
    ),
  )
  assert_true(
    cs.contains(TagsChanged(added=["beta", "ARCHIVE"], removed=["alpha"])),
  )
  assert_true(
    cs.contains(
      PlanningChanged(
        scheduled_changed=false,
        deadline_changed=true,
        closed_changed=false,
      ),
    ),
  )
  assert_true(
    cs.contains(
      PropertiesChanged(added=[("EXTRA", "keep")], removed=[("TEMP", "drop")], updated=[
        ("OWNER", "alice", "bob"),
      ]),
    ),
  )
  assert_true(cs.contains(ArchiveChanged(before=false, after=true)))
  assert_true(cs.contains(CommentChanged(before=false, after=true)))
}

///|
test "diagnostic delta ignores line shifts and tracks added/resolved" {
  let before =
    #|* One
    #|#+BEGIN_SRC moonbit
    #|let x = 1
  let after =
    #|
    #|* 
    #|* One
    #|#+BEGIN_SRC moonbit
    #|let x = 1
  let d = @diff.diff_sources(before, after)
  assert_eq(d.diagnostics.resolved.length(), 0)
  assert_eq(d.diagnostics.added.length(), 1)
  assert_eq(d.diagnostics.added[0].code, @orgmode.EmptyHeadingTitle)
  let fixed =
    #|* One
    #|#+BEGIN_SRC moonbit
    #|let x = 1
    #|#+END_SRC
  let d2 = @diff.diff_sources(before, fixed)
  assert_eq(d2.diagnostics.resolved.length(), 1)
  assert_eq(d2.diagnostics.resolved[0].code, @orgmode.UnclosedBlock)
  assert_eq(d2.diagnostics.added.length(), 0)
}

///|
test "duplicate ID does not false-anchor and JSON encodes Option as null" {
  let dup =
    #|* First
    #|:PROPERTIES:
    #|:ID: same
    #|:END:
    #|* Second
    #|:PROPERTIES:
    #|:ID: same
    #|:END:
  let d_dup = @diff.diff_sources(dup, "* First\n* Second\n")
  assert_eq(d_dup.impact.headings_added, 0)
  assert_eq(d_dup.impact.headings_removed, 0)
  let d = @diff.diff_sources(
    "* Keep\n", "* Keep\n* TODO New task\nDEADLINE: <2026-12-30 Wed>\n",
  )
  let s = @diff.semantic_diff_to_json(d).stringify()
  assert_true(s.contains("\"before_line\":null"))
  assert_false(s.contains("\"before_line\":["))
  assert_true(s.contains("\"after_line\":2"))
  let sum = @diff.render_diff_summary(d)
  assert_true(sum.contains("Semantic diff"))
  assert_true(sum.contains("[+] New task"))
  let j_todo = @diff.semantic_diff_to_json(
    @diff.diff_sources("* A\n", "* TODO A\n"),
  ).stringify()
  assert_true(j_todo.contains("\"before_kw\":null"))
  assert_true(j_todo.contains("\"before_state\":null"))
  assert_false(j_todo.contains("\"after_kw\":["))
  assert_false(j_todo.contains("\"after_state\":["))
}
