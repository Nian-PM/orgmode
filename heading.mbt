///|
/// Default TODO keywords recognized when no custom keyword list is provided.
pub fn default_todo_keywords() -> Array[String] {
  ["TODO", "NEXT", "IN-PROGRESS", "WAITING", "HOLD", "DONE", "CANCELED"]
}

///|
fn is_valid_tag_char(c : Char) -> Bool {
  (c >= 'a' && c <= 'z') ||
  (c >= 'A' && c <= 'Z') ||
  (c >= '0' && c <= '9') ||
  c == '_' ||
  c == '@' ||
  c == '#' ||
  c == '%' ||
  c.to_int() > 127
}

///|
/// Splits trailing `:tag1:tag2:` suffix off a heading text if valid.
fn extract_heading_tags(text : String) -> (String, Array[String]) {
  let trimmed = trim_str(text)
  let cs = chars_of(trimmed)
  let n = cs.length()
  if n < 3 || cs[n - 1] != ':' {
    return (trimmed, [])
  }
  // Walk backwards to find the start of the tag block
  let mut i = n - 1
  while i > 0 && !is_hspace(cs[i - 1]) {
    i = i - 1
  }
  if cs[i] != ':' {
    return (trimmed, [])
  }
  // Must be preceded by whitespace (or cover the whole heading title)
  if i > 0 && !is_hspace(cs[i - 1]) {
    return (trimmed, [])
  }
  let tags : Array[String] = []
  let mut j = i + 1
  while j < n {
    let start = j
    while j < n && cs[j] != ':' {
      if !is_valid_tag_char(cs[j]) {
        return (trimmed, [])
      }
      j = j + 1
    }
    if j >= n || j == start {
      return (trimmed, [])
    }
    tags.push(slice_str(cs, start, j))
    j = j + 1
  }
  if tags.length() == 0 {
    return (trimmed, [])
  }
  let rest = trim_str(slice_str(cs, 0, i))
  (rest, tags)
}

///|
/// Parsed components of a single Org heading line (`*+ [TODO] [#P] Title :tags:`).
#derive(Eq, Debug)
pub(all) struct HeadingHeader {
  level : Int32
  todo : String?
  priority : Priority?
  raw_title : String
  title : Array[Inline]
  tags : Array[String]
}

///|
/// Parses a single Org heading line into its structural components.
/// Returns `None` if `line` does not start with one or more `*` followed by whitespace.
pub fn parse_heading_line(
  line : String,
  todo_keywords~ : Array[String] = default_todo_keywords(),
) -> HeadingHeader? {
  let cs = chars_of(line)
  let n = cs.length()
  let mut level = 0
  while level < n && cs[level] == '*' {
    level = level + 1
  }
  if level == 0 || level >= n || !is_hspace(cs[level]) {
    return None
  }
  let rest0 = trim_str(slice_str(cs, level + 1, n))
  let (without_tags, tags) = extract_heading_tags(rest0)
  let mut rem = without_tags
  // Optional TODO keyword (first token)
  let mut todo : String? = None
  let rcs = chars_of(rem)
  if rcs.length() > 0 {
    let mut sp = 0
    while sp < rcs.length() && !is_hspace(rcs[sp]) {
      sp = sp + 1
    }
    let first_tok = slice_str(rcs, 0, sp)
    let mut matched = false
    for kw in todo_keywords {
      if first_tok == kw {
        matched = true
        break
      }
    }
    if matched {
      todo = Some(first_tok)
      rem = trim_str(slice_str(rcs, sp, rcs.length()))
    }
  }
  // Optional priority cookie [#A], [#B], [#C]
  let mut priority : Priority? = None
  let pcs = chars_of(rem)
  if pcs.length() >= 4 &&
    pcs[0] == '[' &&
    pcs[1] == '#' &&
    pcs[3] == ']' &&
    (pcs.length() == 4 || is_hspace(pcs[4])) {
    let p_opt = match pcs[2] {
      'A' => Some(Priority::A)
      'B' => Some(Priority::B)
      'C' => Some(Priority::C)
      _ => None
    }
    match p_opt {
      Some(p) => {
        priority = Some(p)
        rem = trim_str(slice_str(pcs, 4, pcs.length()))
      }
      None => ()
    }
  }
  Some(HeadingHeader::{
    level,
    todo,
    priority,
    raw_title: rem,
    title: parse_inlines(rem),
    tags,
  })
}
