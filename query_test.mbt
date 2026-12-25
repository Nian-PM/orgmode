///|
test "extract_agenda with tag inheritance, filtering, and TOC" {
  let src =
    #|* Project Alpha :work:
    #|:PROPERTIES:
    #|:OWNER: Alice
    #|:END:
    #|** TODO [#A] Design API :backend:
    #|DEADLINE: <2026-12-30 Wed>
    #|** DONE Write Spec :docs:
    #|CLOSED: [2026-12-25 Fri]
    #|*** TODO Add Examples
    #|* Personal :home:
    #|** TODO [#B] Buy groceries
  let doc = @orgmode.parse(src)
  assert_eq(@orgmode.get_property(doc.headings[0], "owner"), Some("Alice"))
  let agenda = @orgmode.extract_agenda(doc)
  assert_eq(agenda.length(), 4)
  // Tag inheritance: child under Project Alpha (:work:) inherits :work:
  let work_items = @orgmode.filter_by_tag(agenda, "work")
  assert_eq(work_items.length(), 3)
  let todos = @orgmode.filter_by_todo(agenda, "TODO")
  assert_eq(todos.length(), 3)
  let pri_a = @orgmode.filter_by_priority(agenda, @orgmode.Priority::A)
  assert_eq(pri_a.length(), 1)
  assert_eq(pri_a[0].title, "Design API")
  assert_eq(pri_a[0].path, ["Project Alpha"])
  let scheduled = @orgmode.extract_scheduled_or_deadlines(doc)
  assert_eq(scheduled.length(), 1)
  // TOC limited to depth 2
  let toc2 = @orgmode.extract_toc(doc, max_level=Some(2))
  assert_eq(toc2.length(), 5)
}
