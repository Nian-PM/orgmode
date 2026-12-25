///|
test "format_org satisfies AST round-trip invariant" {
  let src =
    #|#+TITLE: Round-Trip Spec
    #|#+AUTHOR: Nian-PM
    #|
    #|Lead paragraph with *bold*, /italic/, and ~code~.
    #|
    #|* TODO [#A] Build Formatter :core:org:
    #|DEADLINE: <2026-12-31 Thu> SCHEDULED: <2026-12-26 Sat +1w>
    #|:PROPERTIES:
    #|:ID: fmt-001
    #|:END:
    #|
    #|- [X] Parse AST
    #|- [ ] Format Org
    #|
    #|#+BEGIN_SRC moonbit
    #|let ok = true
    #|#+END_SRC
    #|
    #|** DONE Verify Round-Trip :test:
    #|| Item | Status |
    #||---+---|
    #|| Round-trip | Pass |
  let doc1 = @orgmode.parse(src)
  let formatted = @orgmode.format_org(doc1)
  let doc2 = @orgmode.parse(formatted)
  assert_eq(doc2, doc1)
}
