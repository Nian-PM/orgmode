///|
/// Looks up a property value on a `Heading` (case-insensitive key match).
pub fn get_property(heading : Heading, key : String) -> String? {
  let target = to_upper_ascii(key)
  for pair in heading.properties {
    if to_upper_ascii(pair.0) == target {
      return Some(pair.1)
    }
  }
  None
}

///|
fn extract_doc_filetags(doc : OrgDocument) -> Array[String] {
  let out : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  for pair in doc.keywords {
    if to_upper_ascii(pair.0) == "FILETAGS" {
      for t in parse_filetags_span(pair.1, 0, pair.1.length()) {
        if !seen.contains(t) {
          seen.set(t, true)
          out.push(t)
        }
      }
    }
  }
  out
}

///|
fn merge_unique_tags(
  base : Array[String],
  own : Array[String],
) -> Array[String] {
  if own.length() == 0 {
    return base
  }
  let out : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  for t in base {
    if !seen.contains(t) {
      seen.set(t, true)
      out.push(t)
    }
  }
  for t in own {
    if !seen.contains(t) {
      seen.set(t, true)
      out.push(t)
    }
  }
  out
}

///|
fn collect_agenda(
  h : Heading,
  inherited_tags : Array[String],
  parent_path : Array[String],
  inherit_tags : Bool,
  out : Array[AgendaItem],
) -> Unit {
  if is_comment_heading(h) {
    return
  }
  let eff_tags = if inherit_tags {
    merge_unique_tags(inherited_tags, h.tags)
  } else {
    h.tags
  }
  let plain = inlines_to_plain_text(h.title)
  if h.todo is Some(_) || h.planning is Some(_) {
    out.push(AgendaItem::{
      level: h.level,
      todo: h.todo,
      priority: h.priority,
      title: plain,
      tags: eff_tags,
      planning: h.planning,
      path: parent_path,
    })
  }
  let next_path : Array[String] = []
  for p in parent_path {
    next_path.push(p)
  }
  next_path.push(plain)
  for child in h.children {
    collect_agenda(child, eff_tags, next_path, inherit_tags, out)
  }
}

///|
/// Extracts actionable agenda items (headings with a TODO keyword or planning line).
pub fn extract_agenda(
  doc : OrgDocument,
  inherit_tags~ : Bool = true,
) -> Array[AgendaItem] {
  let base_tags = if inherit_tags { extract_doc_filetags(doc) } else { [] }
  let out : Array[AgendaItem] = []
  for h in doc.headings {
    collect_agenda(h, base_tags, [], inherit_tags, out)
  }
  out
}

///|
/// Extracts agenda items that have a `SCHEDULED:` or `DEADLINE:` timestamp.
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
/// Filters agenda items by exact tag match.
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
/// Filters agenda items by exact TODO keyword.
pub fn filter_by_todo(
  items : Array[AgendaItem],
  todo : String,
) -> Array[AgendaItem] {
  let out : Array[AgendaItem] = []
  for item in items {
    if item.todo == Some(todo) {
      out.push(item)
    }
  }
  out
}

///|
/// Filters agenda items by priority cookie (`[#A]`, `[#B]`, `[#C]`).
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
fn collect_toc(h : Heading, max_level : Int32?, out : Array[TocEntry]) -> Unit {
  if is_comment_heading(h) {
    return
  }
  let within = match max_level {
    Some(m) => h.level <= m
    None => true
  }
  if within {
    out.push(TocEntry::{
      level: h.level,
      title: inlines_to_plain_text(h.title),
      todo: h.todo,
      tags: h.tags,
    })
  }
  for child in h.children {
    collect_toc(child, max_level, out)
  }
}

///|
/// Extracts table-of-contents entries up to optional `max_level`.
pub fn extract_toc(
  doc : OrgDocument,
  max_level~ : Int32? = None,
) -> Array[TocEntry] {
  let out : Array[TocEntry] = []
  for h in doc.headings {
    collect_toc(h, max_level, out)
  }
  out
}
