///|
test "parse builds full hierarchical Org document with metadata and drawers" {
  let doc_text =
    #|#+TITLE: MoonBit Org Parser
    #|#+AUTHOR: Nian-PM
    #|#+DATE: 2026-12-25
    #|#+TODO: TODO(t) REVIEW(r) | DONE(d)
    #|
    #|Intro paragraph with *bold* text.
    #|
    #|* REVIEW [#A] Build Core Engine :core:moonbit:
    #|DEADLINE: <2026-12-31 Thu>
    #|:PROPERTIES:
    #|:OWNER: Nian-PM
    #|:END:
    #|
    #|#+BEGIN_SRC text
    #|* This star line inside a src block is NOT a heading
    #|#+END_SRC
    #|
    #|** TODO Write Unit Tests :test:
    #|SCHEDULED: <2026-12-26 Sat 10:00>
    #|- [X] Inline tests
    #|- [ ] Fuzz tests
    #|
    #|* DONE Release v0.1.0 :release:
    #|CLOSED: [2026-12-25 Fri 22:00]
  let doc = @orgmode.parse(doc_text)
  assert_eq(doc.title, Some("MoonBit Org Parser"))
  assert_eq(doc.author, Some("Nian-PM"))
  assert_eq(doc.date, Some("2026-12-25"))
  assert_eq(doc.preamble.length(), 1)
  assert_eq(doc.headings.length(), 2)
  let h0 = doc.headings[0]
  assert_eq(h0.level, 1)
  assert_eq(h0.todo, Some("REVIEW"))
  assert_eq(h0.priority, Some(@orgmode.Priority::A))
  assert_eq(h0.tags, ["core", "moonbit"])
  assert_eq(h0.properties, [("OWNER", "Nian-PM")])
  assert_true(h0.planning is Some(_))
  // Star line inside #+BEGIN_SRC must NOT have split heading children
  assert_eq(h0.children.length(), 1)
  assert_eq(h0.children[0].level, 2)
  assert_eq(h0.children[0].todo, Some("TODO"))
  assert_eq(doc.headings[1].todo, Some("DONE"))
}
