///|
/// Extracts custom TODO keywords declared via `#+TODO: TODO NEXT | DONE CANCELED`.
fn parse_todo_config(value : String) -> Array[String] {
  let out : Array[String] = []
  for tok in split_whitespace(value) {
    if tok != "|" && tok.length() > 0 {
      // Strip optional fast-selection shortcut like `TODO(t)`
      let cs = chars_of(tok)
      let mut end = cs.length()
      for i = 0; i < cs.length(); i = i + 1 {
        if cs[i] == '(' {
          end = i
          break
        }
      }
      if end > 0 {
        out.push(slice_str(cs, 0, end))
      }
    }
  }
  out
}

///|
/// Internal flat section before assembling the nested heading hierarchy.
priv struct FlatSection {
  header : HeadingHeader
  planning : Planning?
  properties : Array[(String, String)]
  body : Array[Block]
}

///|
/// Inserts a flat section into the heading tree stack preserving Org nesting semantics.
fn push_heading_into_tree(
  roots : Array[Heading],
  stack : Array[Heading],
  node : Heading,
) -> Unit {
  while stack.length() > 0 && stack[stack.length() - 1].level >= node.level {
    let completed = stack.pop().unwrap()
    if stack.length() == 0 {
      roots.push(completed)
    } else {
      stack[stack.length() - 1].children.push(completed)
    }
  }
  stack.push(node)
}

///|
/// Flushes any remaining open headings on the stack into `roots`.
fn flush_heading_stack(roots : Array[Heading], stack : Array[Heading]) -> Unit {
  while stack.length() > 0 {
    let completed = stack.pop().unwrap()
    if stack.length() == 0 {
      roots.push(completed)
    } else {
      stack[stack.length() - 1].children.push(completed)
    }
  }
}

///|
/// Parses a complete Emacs Org-mode document string into a hierarchical `OrgDocument` AST.
///
/// Supports:
/// - Document metadata (`#+TITLE`, `#+AUTHOR`, `#+DATE`, custom `#+TODO` keywords)
/// - Arbitrary-depth heading trees (skipping `*` lines inside verbatim/src blocks)
/// - Planning lines (`SCHEDULED:`, `DEADLINE:`, `CLOSED:`) and `:PROPERTIES:` drawers
/// - All Org block and inline elements
pub fn parse(input : String) -> OrgDocument {
  let lines = split_lines(input)
  let n = lines.length()
  // First pass: discover custom #+TODO keywords in preamble
  let custom_todos : Array[String] = []
  let mut in_verbatim_block = false
  for i = 0; i < n; i = i + 1 {
    let trimmed = trim_str(lines[i])
    let tcs = chars_of(trimmed)
    if !in_verbatim_block &&
      (
        match_ci_at(tcs, 0, "#+BEGIN_SRC") ||
        match_ci_at(tcs, 0, "#+BEGIN_EXAMPLE")
      ) {
      in_verbatim_block = true
      continue
    }
    if in_verbatim_block &&
      (match_ci_at(tcs, 0, "#+END_SRC") || match_ci_at(tcs, 0, "#+END_EXAMPLE")) {
      in_verbatim_block = false
      continue
    }
    if in_verbatim_block {
      continue
    }
    if parse_keyword_line(lines[i]) is Some((k, v)) {
      if k == "TODO" || k == "SEQ_TODO" || k == "TYP_TODO" {
        for kw in parse_todo_config(v) {
          custom_todos.push(kw)
        }
      }
    }
  }
  let todo_keywords = if custom_todos.length() > 0 {
    custom_todos
  } else {
    default_todo_keywords()
  }
  // Second pass: split into preamble lines and flat heading sections
  let preamble_lines : Array[String] = []
  let sections : Array[(HeadingHeader, Array[String])] = []
  let mut cur_header : HeadingHeader? = None
  let mut cur_lines : Array[String] = []
  in_verbatim_block = false
  for i = 0; i < n; i = i + 1 {
    let line = lines[i]
    let trimmed = trim_str(line)
    let tcs = chars_of(trimmed)
    if !in_verbatim_block &&
      (
        match_ci_at(tcs, 0, "#+BEGIN_SRC") ||
        match_ci_at(tcs, 0, "#+BEGIN_EXAMPLE")
      ) {
      in_verbatim_block = true
    } else if in_verbatim_block &&
      (match_ci_at(tcs, 0, "#+END_SRC") || match_ci_at(tcs, 0, "#+END_EXAMPLE")) {
      in_verbatim_block = false
    }
    if !in_verbatim_block {
      match parse_heading_line(line, todo_keywords~) {
        Some(hdr) => {
          match cur_header {
            Some(prev_hdr) => sections.push((prev_hdr, cur_lines))
            None => ()
          }
          cur_header = Some(hdr)
          cur_lines = []
          continue
        }
        None => ()
      }
    }
    match cur_header {
      Some(_) => cur_lines.push(line)
      None => preamble_lines.push(line)
    }
  }
  match cur_header {
    Some(prev_hdr) => sections.push((prev_hdr, cur_lines))
    None => ()
  }
  // Parse preamble and extract document keywords
  let preamble_blocks = parse_blocks(preamble_lines)
  let mut title : String? = None
  let mut author : String? = None
  let mut date : String? = None
  let keywords : Array[(String, String)] = []
  let filtered_preamble : Array[Block] = []
  for blk in preamble_blocks {
    match blk {
      Keyword(key~, value~) => {
        keywords.push((key, value))
        if key == "TITLE" {
          title = Some(value)
        } else if key == "AUTHOR" {
          author = Some(value)
        } else if key == "DATE" {
          date = Some(value)
        }
      }
      _ => filtered_preamble.push(blk)
    }
  }
  // Parse each section's optional planning line, property drawer, and body blocks
  let flat_sections : Array[FlatSection] = []
  for sec in sections {
    let (hdr, sec_lines) = sec
    let mut idx = 0
    // Skip leading blank lines only when looking for planning/drawer right after heading
    let mut planning : Planning? = None
    if idx < sec_lines.length() {
      match parse_planning_line(sec_lines[idx]) {
        Some(p) => {
          planning = Some(p)
          idx = idx + 1
        }
        None => ()
      }
    }
    let mut properties : Array[(String, String)] = []
    if idx < sec_lines.length() {
      match parse_property_drawer(sec_lines, idx) {
        Some((props, next_idx)) => {
          properties = props
          idx = next_idx
        }
        None => ()
      }
    }
    let body_lines : Array[String] = []
    for j = idx; j < sec_lines.length(); j = j + 1 {
      body_lines.push(sec_lines[j])
    }
    flat_sections.push(FlatSection::{
      header: hdr,
      planning,
      properties,
      body: parse_blocks(body_lines),
    })
  }
  // Build nested heading tree
  let roots : Array[Heading] = []
  let stack : Array[Heading] = []
  for fs in flat_sections {
    let node = Heading::{
      level: fs.header.level,
      todo: fs.header.todo,
      priority: fs.header.priority,
      title: fs.header.title,
      raw_title: fs.header.raw_title,
      tags: fs.header.tags,
      planning: fs.planning,
      properties: fs.properties,
      body: fs.body,
      children: [],
    }
    push_heading_into_tree(roots, stack, node)
  }
  flush_heading_stack(roots, stack)
  OrgDocument::{
    title,
    author,
    date,
    keywords,
    preamble: filtered_preamble,
    headings: roots,
  }
}
