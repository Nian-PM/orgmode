///|
fn is_pre_emphasis_boundary(c : Char) -> Bool {
  c == ' ' ||
  c == '\t' ||
  c == '\n' ||
  c == '-' ||
  c == '(' ||
  c == '{' ||
  c == '\'' ||
  c == '"'
}

///|
fn is_post_emphasis_boundary(c : Char) -> Bool {
  c == ' ' ||
  c == '\t' ||
  c == '\n' ||
  c == '-' ||
  c == '.' ||
  c == ',' ||
  c == ';' ||
  c == ':' ||
  c == '!' ||
  c == '?' ||
  c == '\'' ||
  c == ')' ||
  c == '}' ||
  c == '[' ||
  c == '"'
}

///|
fn is_emphasis_marker(c : Char) -> Bool {
  c == '*' || c == '/' || c == '_' || c == '+' || c == '~' || c == '='
}

///|
fn push_text(nodes : Array[Inline], buf : StringBuilder) -> Unit {
  let s = buf.to_string()
  if s.length() > 0 {
    nodes.push(Text(s))
    buf.reset()
  }
}

///|
/// Finds matching closing emphasis marker according to Org syntax rules.
fn find_emphasis_close(
  cs : Array[Char],
  start : Int32,
  marker : Char,
) -> Int32? {
  let n = cs.length()
  if start + 2 >= n {
    return None
  }
  // Character immediately after opening marker cannot be whitespace
  if is_hspace(cs[start + 1]) {
    return None
  }
  let mut i = start + 2
  while i < n {
    if cs[i] == marker && !is_hspace(cs[i - 1]) {
      let post_ok = i + 1 == n || is_post_emphasis_boundary(cs[i + 1])
      if post_ok {
        return Some(i)
      }
    }
    i = i + 1
  }
  None
}

///|
/// Attempts to parse an Org link `[[target][desc]]` or `[[target]]` at `pos`.
/// Returns `(node, next_index)` on match.
fn try_parse_link(cs : Array[Char], pos : Int32) -> (Inline, Int32)? {
  let n = cs.length()
  if pos + 4 >= n || cs[pos] != '[' || cs[pos + 1] != '[' {
    return None
  }
  let mut i = pos + 2
  while i < n && cs[i] != ']' {
    i = i + 1
  }
  if i + 1 >= n || cs[i] != ']' {
    return None
  }
  let target = slice_str(cs, pos + 2, i)
  if target.length() == 0 {
    return None
  }
  if cs[i + 1] == ']' {
    return Some((Link(target~, description=None), i + 2))
  }
  if cs[i + 1] == '[' {
    let desc_start = i + 2
    let mut j = desc_start
    while j + 1 < n && !(cs[j] == ']' && cs[j + 1] == ']') {
      j = j + 1
    }
    if j + 1 < n && cs[j] == ']' && cs[j + 1] == ']' {
      let desc = slice_str(cs, desc_start, j)
      return Some((Link(target~, description=Some(desc)), j + 2))
    }
  }
  None
}

///|
/// Attempts to parse a footnote reference `[fn:label]` at `pos`.
fn try_parse_footnote_ref(cs : Array[Char], pos : Int32) -> (Inline, Int32)? {
  let n = cs.length()
  if pos + 5 >= n ||
    cs[pos] != '[' ||
    cs[pos + 1] != 'f' ||
    cs[pos + 2] != 'n' ||
    cs[pos + 3] != ':' {
    return None
  }
  let mut i = pos + 4
  while i < n && cs[i] != ']' && !is_hspace(cs[i]) {
    i = i + 1
  }
  if i < n && cs[i] == ']' && i > pos + 4 {
    let label = slice_str(cs, pos + 4, i)
    return Some((FootnoteRef(label), i + 1))
  }
  None
}

///|
/// Attempts to parse an inline active `<...>` or inactive `[...]` timestamp at `pos`.
fn try_parse_inline_timestamp(
  cs : Array[Char],
  pos : Int32,
) -> (Inline, Int32)? {
  let n = cs.length()
  let open = cs[pos]
  let close = if open == '<' {
    '>'
  } else if open == '[' {
    ']'
  } else {
    return None
  }
  let mut i = pos + 1
  while i < n && cs[i] != close {
    i = i + 1
  }
  if i >= n {
    return None
  }
  let candidate = slice_str(cs, pos, i + 1)
  match parse_timestamp(candidate) {
    Some(ts) => Some((InlineTimestamp(ts), i + 1))
    None => None
  }
}

///|
/// Parses Org-mode inline markup into an array of `Inline` AST nodes.
pub fn parse_inlines(input : String) -> Array[Inline] {
  let cs = chars_of(input)
  let n = cs.length()
  let nodes : Array[Inline] = []
  let buf = StringBuilder()
  let mut i = 0
  while i < n {
    let c = cs[i]
    // 1. Links [[target][desc]] or [[target]]
    if c == '[' && i + 1 < n && cs[i + 1] == '[' {
      match try_parse_link(cs, i) {
        Some((node, next_i)) => {
          push_text(nodes, buf)
          nodes.push(node)
          i = next_i
          continue
        }
        None => ()
      }
    }
    // 2. Footnote references [fn:label]
    if c == '[' {
      match try_parse_footnote_ref(cs, i) {
        Some((node, next_i)) => {
          push_text(nodes, buf)
          nodes.push(node)
          i = next_i
          continue
        }
        None => ()
      }
    }
    // 3. Inline timestamps <YYYY-MM-DD ...> or [YYYY-MM-DD ...]
    if c == '<' || c == '[' {
      match try_parse_inline_timestamp(cs, i) {
        Some((node, next_i)) => {
          push_text(nodes, buf)
          nodes.push(node)
          i = next_i
          continue
        }
        None => ()
      }
    }
    // 4. Org emphasis markers (* / _ + ~ =)
    if is_emphasis_marker(c) {
      let pre_ok = i == 0 || is_pre_emphasis_boundary(cs[i - 1])
      if pre_ok {
        match find_emphasis_close(cs, i, c) {
          Some(end_i) => {
            let inner = slice_str(cs, i + 1, end_i)
            push_text(nodes, buf)
            let node = match c {
              '*' => Bold(parse_inlines(inner))
              '/' => Italic(parse_inlines(inner))
              '_' => Underline(parse_inlines(inner))
              '+' => Strike(parse_inlines(inner))
              '~' => Code(inner)
              _ => Verbatim(inner)
            }
            nodes.push(node)
            i = end_i + 1
            continue
          }
          None => ()
        }
      }
    }
    buf.write_char(c)
    i = i + 1
  }
  push_text(nodes, buf)
  nodes
}

///|
/// Extracts plain readable text from an array of `Inline` AST nodes.
pub fn inlines_to_plain_text(nodes : Array[Inline]) -> String {
  let sb = StringBuilder()
  for node in nodes {
    match node {
      Text(s) => sb.write_string(s)
      Bold(xs) => sb.write_string(inlines_to_plain_text(xs))
      Italic(xs) => sb.write_string(inlines_to_plain_text(xs))
      Underline(xs) => sb.write_string(inlines_to_plain_text(xs))
      Strike(xs) => sb.write_string(inlines_to_plain_text(xs))
      Code(s) => sb.write_string(s)
      Verbatim(s) => sb.write_string(s)
      Link(target~, description~) =>
        match description {
          Some(d) => sb.write_string(d)
          None => sb.write_string(target)
        }
      InlineTimestamp(ts) => sb.write_string(format_timestamp(ts))
      FootnoteRef(label) => {
        sb.write_string("[fn:")
        sb.write_string(label)
        sb.write_char(']')
      }
    }
  }
  sb.to_string()
}
