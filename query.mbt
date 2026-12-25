///|
fn merge_inherited_tags(
  inherited : Array[String],
  own : Array[String],
) -> Array[String] {
  let out : Array[String] = []
  for t in inherited {
    if !out.contains(t) {
      out.push(t)
    }
  }
  for t in own {
    if !out.contains(t) {
      out.push(t)
    }
  }
  out
}

///|
/// Extracts document-level tags declared via `#+FILETAGS: :work:urgent:` (or space-separated).
fn extract_filetags(doc : OrgDocument) -> Array[String] {
  let out : Array[String] = []
  for pair in doc.keywords {
    if pair.0 == "FILETAGS" {
      for tok in split_whitespace(pair.1) {
        let cs = chars_of(tok)
        let mut i = 0
        while i < cs.length() {
          while i < cs.length() && cs[i] == ':' {
            i = i + 1
          }
          let start = i
          while i < cs.length() && cs[i] != ':' {
            i = i + 1
          }
          if i > start {
            let tag = slice_str(cs, start, i)
            if !out.contains(tag) {
              out.push(tag)
            }
          }
        }
      }
    }
  }
  out
}

///|
fn collect_agenda(
  headings : Array[Heading],
  parent_path : Array[String],
  inherited_tags : Array[String],
  inherit_tags : Bool,
  out : Array[AgendaItem],
) -> Unit {
  for h in headings {
    let plain_title = inlines_to_plain_text(h.title)
    let eff_tags = if inherit_tags {
      merge_inherited_tags(inherited_tags, h.tags)
    } else {
      h.tags.copy()
    }
    if h.todo is Some(_) || h.planning is Some(_) {
      out.push(AgendaItem::{
        level: h.level,
        todo: h.todo,
        priority: h.priority,
        title: plain_title,
        tags: eff_tags,
        planning: h.planning,
        path: parent_path.copy(),
      })
    }
    let next_path = parent_path.copy()
    next_path.push(plain_title)
    collect_agenda(h.children, next_path, eff_tags, inherit_tags, out)
  }
}

///|
/// Extracts all agenda items (headings with a TODO keyword or planning timestamps)
/// in document order. Supports Org-mode tag inheritance (including `#+FILETAGS:`) by default.
pub fn extract_agenda(
  doc : OrgDocument,
  inherit_tags~ : Bool = true,
) -> Array[AgendaItem] {
  let out : Array[AgendaItem] = []
  let file_tags = if inherit_tags { extract_filetags(doc) } else { [] }
  collect_agenda(doc.headings, [], file_tags, inherit_tags, out)
  out
}

///|
/// Filters agenda items by exact TODO keyword (e.g., `"TODO"`, `"DONE"`).
pub fn filter_by_todo(
  items : Array[AgendaItem],
  keyword : String,
) -> Array[AgendaItem] {
  let out : Array[AgendaItem] = []
  for item in items {
    if item.todo == Some(keyword) {
      out.push(item)
    }
  }
  out
}

///|
/// Filters agenda items that carry a specific tag (including inherited tags).
pub fn filter_by_tag(
  items : Array[AgendaItem],
  tag : String,
) -> Array[AgendaItem] {
  let out : Array[AgendaItem] = []
  for item in items {
    if item.tags.contains(tag) {
      out.push(item)
    }
  }
  out
}

///|
/// Filters agenda items matching a given priority cookie (`A`, `B`, or `C`).
pub fn filter_by_priority(
  items : Array[AgendaItem],
  priority : Priority,
) -> Array[AgendaItem] {
  let out : Array[AgendaItem] = []
  for item in items {
    if item.priority == Some(priority) {
      out.push(item)
    }
  }
  out
}

///|
/// Extracts only agenda items that have a `SCHEDULED` or `DEADLINE` timestamp.
pub fn extract_scheduled_or_deadlines(doc : OrgDocument) -> Array[AgendaItem] {
  let out : Array[AgendaItem] = []
  for item in extract_agenda(doc) {
    match item.planning {
      Some(p) if p.scheduled is Some(_) || p.deadline is Some(_) =>
        out.push(item)
      _ => ()
    }
  }
  out
}

///|
fn collect_toc(
  headings : Array[Heading],
  max_level : Int32?,
  out : Array[TocEntry],
) -> Unit {
  for h in headings {
    let include_node = match max_level {
      Some(limit) => h.level <= limit
      None => true
    }
    if include_node {
      out.push(TocEntry::{
        level: h.level,
        title: inlines_to_plain_text(h.title),
        todo: h.todo,
        tags: h.tags.copy(),
      })
    }
    collect_toc(h.children, max_level, out)
  }
}

///|
/// Extracts a flattened table of contents from an `OrgDocument`, optionally
/// limiting depth to `max_level`.
pub fn extract_toc(
  doc : OrgDocument,
  max_level~ : Int32? = None,
) -> Array[TocEntry] {
  let out : Array[TocEntry] = []
  collect_toc(doc.headings, max_level, out)
  out
}

///|
/// Case-insensitively looks up a property value in a heading's `:PROPERTIES:` drawer.
pub fn get_property(heading : Heading, key : String) -> String? {
  let target = to_upper_ascii(key)
  for pair in heading.properties {
    if to_upper_ascii(pair.0) == target {
      return Some(pair.1)
    }
  }
  None
}
