///|
/// End-to-end runnable CLI demo showcasing:
/// 1. Parsing a rich Org-mode document into a hierarchical AST
/// 2. Extracting TOC outline and tag-inherited Agenda items (including FILETAGS)
/// 3. Rendering to GitHub Flavored Markdown and XSS-safe HTML
/// 4. Enforcing canonical Org round-trip serialization with non-zero exit on mismatch
fn main {
  let sample_org =
    #|#+TITLE: Q1 Engineering Roadmap
    #|#+AUTHOR: Nian-PM
    #|#+DATE: 2026-12-25
    #|#+FILETAGS: :engineering:
    #|
    #|Welcome to the *MoonBit* Org-mode demo — visit [[https://moonbitlang.com][MoonBit]].
    #|
    #|* TODO [#A] Ship Org-mode Parser :moonbit:core:
    #|DEADLINE: <2026-12-31 Thu 23:59> SCHEDULED: <2026-12-26 Sat +1w>
    #|:PROPERTIES:
    #|:OWNER: Nian-PM
    #|:EFFORT: 4:00
    #|:END:
    #|
    #|Support ~parse~, ~extract_agenda~, and multi-format rendering.
    #|
    #|- [X] Core AST & timestamps
    #|- [X] Markdown & HTML renderers
    #|- [ ] Publish to mooncakes.io
    #|
    #|| Format   | Status |
    #||----------+--------|
    #|| Markdown | Ready  |
    #|| HTML     | Ready  |
    #|| Org      | Ready  |
    #|
    #|** DONE Write Round-Trip Tests :test:
    #|CLOSED: [2026-12-25 Fri 22:00]
    #|
    #|#+BEGIN_SRC moonbit
    #|let doc = @orgmode.parse("* Hello")
    #|#+END_SRC

  let doc = @orgmode.parse(sample_org)
  println("=== MoonBit orgmode: End-to-End Demo ===")
  let title = doc.title.unwrap_or("(untitled)")
  let author = doc.author.unwrap_or("(unknown)")
  println("Title: \{title}")
  println("Author: \{author}")

  println("\n--- [1] Table of Contents ---")
  for entry in @orgmode.extract_toc(doc) {
    let status = entry.todo.unwrap_or("-")
    println("  L\{entry.level} [\{status}] \{entry.title}")
  }

  println(
    "\n--- [2] Agenda Items (with FILETAGS + heading tag inheritance) ---",
  )
  let agenda = @orgmode.extract_agenda(doc)
  for item in agenda {
    let status = item.todo.unwrap_or("NOTE")
    println("  [\{status}] \{item.title} (tags=\{item.tags.length()})")
  }
  let eng_items = @orgmode.filter_by_tag(agenda, "engineering")
  println("  Tasks inheriting :engineering:: \{eng_items.length()}")

  println("\n--- [3] Rendered Markdown Preview ---")
  println(@orgmode.render_markdown(doc))

  println("--- [4] Rendered HTML Preview ---")
  println(@orgmode.render_html(doc))

  println("--- [5] Round-Trip AST Verification ---")
  let round_tripped = @orgmode.parse(@orgmode.format_org(doc))
  if round_tripped != doc {
    abort("Round-trip AST mismatch!")
  }
  println("  parse(format_org(doc)) == doc -> true")
}
