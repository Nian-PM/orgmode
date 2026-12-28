///|
/// Builds a realistic mixed Org-mode document with `sections` headings,
/// custom workflow config, affiliated tables, source blocks, lists, and planning lines.
pub fn build_normal_doc(sections : Int32) -> String {
  let sb = StringBuilder()
  sb.write_string(":PROPERTIES:\n:ID: bench-root-doc\n:END:\n")
  sb.write_string("#+TITLE: Engineering Verification Spec\n")
  sb.write_string("#+AUTHOR: VerifySuite\n")
  sb.write_string("#+FILETAGS: :org:bench:\n")
  sb.write_string("#+TODO: OPEN REVIEW | SHIPPED DROPPED\n\n")
  sb.write_string(
    "Overview with *bold*, /italic/, ~code~, and [[https://example.org][link]].\n\n",
  )
  for i = 0; i < sections; i = i + 1 {
    let mod4 = i % 4
    let kw = if mod4 == 0 {
      "OPEN"
    } else if mod4 == 1 {
      "REVIEW"
    } else if mod4 == 2 {
      "SHIPPED"
    } else {
      "DROPPED"
    }
    let pri = if i % 3 == 0 {
      "[#A] "
    } else if i % 3 == 1 {
      "[#B] "
    } else {
      ""
    }
    let stars = if i % 5 == 0 { "*" } else if i % 5 == 4 { "***" } else { "**" }
    sb.write_string(stars)
    sb.write_char(' ')
    sb.write_string(kw)
    sb.write_char(' ')
    sb.write_string(pri)
    sb.write_string("Task Section ")
    sb.write_string(i.to_string())
    sb.write_string(" :mod")
    sb.write_string((i % 7).to_string())
    sb.write_string(":core:\n")
    sb.write_string(
      "DEADLINE: <2026-12-31 Thu -3d> SCHEDULED: <2026-12-26 Sat +1w>\n",
    )
    sb.write_string(":PROPERTIES:\n:ID: task-")
    sb.write_string(i.to_string())
    sb.write_string("\n:OWNER: team\n:END:\n\n")
    sb.write_string(
      "Paragraph with *emphasis*, =verbatim=, and [fn:n" +
      i.to_string() +
      "].\n\n",
    )
    sb.write_string("- [X] Completed item\n- [ ] Pending item\n\n")
    if i % 4 == 0 {
      sb.write_string("#+NAME: tbl-")
      sb.write_string(i.to_string())
      sb.write_string("\n| Key | Val |\n|-----+-----|\n| k1 | v1 |\n\n")
    }
    if i % 4 == 2 {
      sb.write_string("#+NAME: src-")
      sb.write_string(i.to_string())
      sb.write_string("\n#+BEGIN_SRC moonbit\nlet x = ")
      sb.write_string(i.to_string())
      sb.write_string("\n#+END_SRC\n\n")
    }
  }
  sb.to_string()
}

///|
/// Builds a deep heading chain of `depth` nested levels followed by `depth` siblings.
pub fn build_deep_headings(depth : Int32) -> String {
  let sb = StringBuilder()
  for lvl = 1; lvl <= depth; lvl = lvl + 1 {
    for _s = 0; _s < lvl; _s = _s + 1 {
      sb.write_char('*')
    }
    sb.write_string(" Level ")
    sb.write_string(lvl.to_string())
    sb.write_string(" :t")
    sb.write_string((lvl % 5).to_string())
    sb.write_string(":\nBody at depth ")
    sb.write_string(lvl.to_string())
    sb.write_string(".\n")
  }
  for i = 0; i < depth; i = i + 1 {
    sb.write_string("* Sibling ")
    sb.write_string(i.to_string())
    sb.write_char('\n')
  }
  sb.to_string()
}

///|
/// Builds a deep nested chain of `depth` headings where every level introduces a unique tag
/// (regression gate for the pre-fix Theta(D^3) tag-inheritance bug).
pub fn build_deep_unique_tags(depth : Int32) -> String {
  let sb = StringBuilder()
  for lvl = 1; lvl <= depth; lvl = lvl + 1 {
    for _s = 0; _s < lvl; _s = _s + 1 {
      sb.write_char('*')
    }
    sb.write_string(" Node ")
    sb.write_string(lvl.to_string())
    sb.write_string(" :t")
    sb.write_string(lvl.to_string())
    sb.write_string(":\n")
  }
  sb.to_string()
}

///|
/// Builds a long inline paragraph combining unclosed emphasis markers, brackets, and links.
pub fn build_long_paragraph(tokens : Int32) -> String {
  let sb = StringBuilder()
  for i = 0; i < tokens; i = i + 1 {
    let m = i % 4
    if m == 0 {
      sb.write_string("*a ")
    } else if m == 1 {
      sb.write_string("[[")
    } else if m == 2 {
      sb.write_string("word ")
    } else {
      sb.write_string("~c~ ")
    }
  }
  sb.write_char('\n')
  sb.to_string()
}

///|
/// Builds `headings` nested/sibling headings with dense FILETAGS + own + inherited tags.
pub fn build_dense_tags(headings : Int32) -> String {
  let sb = StringBuilder()
  sb.write_string("#+FILETAGS: :global1:global2:global3:\n\n")
  for i = 0; i < headings; i = i + 1 {
    let lvl = i % 4 + 1
    for _s = 0; _s < lvl; _s = _s + 1 {
      sb.write_char('*')
    }
    sb.write_string(" TODO Tagged Node ")
    sb.write_string(i.to_string())
    sb.write_string(" :alpha:beta:gamma:n")
    sb.write_string((i % 13).to_string())
    sb.write_string(":\n")
  }
  sb.to_string()
}

///|
/// Builds `lines` consecutive unclosed `#+BEGIN_QUOTE` directives (O(n) scaling gate).
pub fn build_unclosed_quotes(lines : Int32) -> String {
  let sb = StringBuilder()
  for _i = 0; _i < lines; _i = _i + 1 {
    sb.write_string("#+BEGIN_QUOTE\n")
  }
  sb.to_string()
}

///|
/// Builds `count` headings each carrying planning timestamps (with repeaters/warnings)
/// and a closed `:LOGBOOK:` `CLOCK:` entry (90 minutes each).
pub fn build_dense_timestamps(count : Int32) -> String {
  let sb = StringBuilder()
  for i = 0; i < count; i = i + 1 {
    let day = i % 28 + 1
    let day_str = if day < 10 { "0" + day.to_string() } else { day.to_string() }
    let rep = if i % 3 == 0 {
      "+1w"
    } else if i % 3 == 1 {
      "++2d"
    } else {
      ".+1m"
    }
    sb.write_string("* TODO Scheduled Task ")
    sb.write_string(i.to_string())
    sb.write_char('\n')
    sb.write_string("DEADLINE: <2026-03-")
    sb.write_string(day_str)
    sb.write_string(" Thu ")
    sb.write_string(rep)
    sb.write_string(" -3d> SCHEDULED: <2026-03-")
    sb.write_string(day_str)
    sb.write_string(" Thu 09:00-10:30>\n")
    sb.write_string(":LOGBOOK:\n")
    sb.write_string("CLOCK: [2026-03-")
    sb.write_string(day_str)
    sb.write_string(" Thu 10:00]--[2026-03-")
    sb.write_string(day_str)
    sb.write_string(" Thu 11:30] =>  1:30\n")
    sb.write_string(":END:\n")
    sb.write_string("Inline ref <2026-03-")
    sb.write_string(day_str)
    sb.write_string(" Thu> and [2026-03-")
    sb.write_string(day_str)
    sb.write_string(" Thu].\n")
  }
  sb.to_string()
}
