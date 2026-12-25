///|
/// Tracks verbatim block state across document and quote scanners so
/// `#+BEGIN_SRC` can only be closed by `#+END_SRC` and `#+BEGIN_EXAMPLE`
/// can only be closed by `#+END_EXAMPLE`.
priv enum VerbatimState {
  Outside
  InSrc
  InExample
}

///|
fn step_verbatim_state(state : VerbatimState, line : String) -> VerbatimState {
  let tcs = chars_of(trim_str(line))
  match state {
    Outside =>
      if match_directive(tcs, "#+BEGIN_SRC") {
        InSrc
      } else if match_directive(tcs, "#+BEGIN_EXAMPLE") {
        InExample
      } else {
        Outside
      }
    InSrc => if match_end_directive(tcs, "#+END_SRC") { Outside } else { InSrc }
    InExample =>
      if match_end_directive(tcs, "#+END_EXAMPLE") {
        Outside
      } else {
        InExample
      }
  }
}

///|
/// Parses an Org keyword line `#+KEY: value` (excluding `#+BEGIN_*` / `#+END_*`).
pub fn parse_keyword_line(line : String) -> (String, String)? {
  let trimmed = trim_str(line)
  let cs = chars_of(trimmed)
  let n = cs.length()
  if n < 4 || cs[0] != '#' || cs[1] != '+' {
    return None
  }
  if match_ci_at(cs, 0, "#+BEGIN_") || match_ci_at(cs, 0, "#+END_") {
    return None
  }
  let mut colon = -1
  for i = 2; i < n; i = i + 1 {
    if cs[i] == ':' {
      colon = i
      break
    }
    if is_hspace(cs[i]) {
      return None
    }
  }
  if colon <= 2 {
    return None
  }
  let key = to_upper_ascii(slice_str(cs, 2, colon))
  let value = trim_str(slice_str(cs, colon + 1, n))
  Some((key, value))
}

///|
/// Parses a `:PROPERTIES: ... :END:` drawer starting at `lines[start]`.
/// Returns `(properties, next_line_index)` only if every inner line is a valid
/// `:KEY: value` entry (preventing silent data loss on malformed drawers).
pub fn parse_property_drawer(
  lines : Array[String],
  start : Int32,
) -> (Array[(String, String)], Int32)? {
  if start < 0 || start >= lines.length() {
    return None
  }
  if to_upper_ascii(trim_str(lines[start])) != ":PROPERTIES:" {
    return None
  }
  let props : Array[(String, String)] = []
  let mut i = start + 1
  while i < lines.length() {
    let trimmed = trim_str(lines[i])
    if to_upper_ascii(trimmed) == ":END:" {
      return Some((props, i + 1))
    }
    let cs = chars_of(trimmed)
    if cs.length() < 3 || cs[0] != ':' {
      return None
    }
    let mut second = -1
    for j = 1; j < cs.length(); j = j + 1 {
      if cs[j] == ':' {
        second = j
        break
      }
      if is_hspace(cs[j]) {
        return None
      }
    }
    if second <= 1 {
      return None
    }
    let key = slice_str(cs, 1, second)
    let val = trim_str(slice_str(cs, second + 1, cs.length()))
    props.push((key, val))
    i = i + 1
  }
  None
}

///|
/// Parses a single Org table row (`| cell | cell |` or `|---+---|`).
pub fn parse_table_row(line : String) -> TableRow? {
  let trimmed = trim_str(line)
  let cs = chars_of(trimmed)
  let n = cs.length()
  if n < 2 || cs[0] != '|' {
    return None
  }
  if cs[1] == '-' {
    return Some(TableRow::Separator)
  }
  let end = if cs[n - 1] == '|' { n - 1 } else { n }
  let cells : Array[String] = []
  let mut start = 1
  for i = 1; i < end; i = i + 1 {
    if cs[i] == '|' {
      cells.push(trim_str(slice_str(cs, start, i)))
      start = i + 1
    }
  }
  cells.push(trim_str(slice_str(cs, start, end)))
  Some(TableRow::Cells(cells))
}

///|
/// Parses a single Org list item line (`-`, `+`, `1.`, `1)`) with optional checkbox.
/// Returns `(ordered, item)` if matched.
pub fn parse_list_item_line(line : String) -> (Bool, ListItem)? {
  let trimmed = trim_str(line)
  let cs = chars_of(trimmed)
  let n = cs.length()
  if n < 2 {
    return None
  }
  let (ordered, bullet, content_start) = if (cs[0] == '-' || cs[0] == '+') &&
    is_hspace(cs[1]) {
    (false, slice_str(cs, 0, 1), 2)
  } else if is_digit(cs[0]) {
    let mut j = 0
    while j < n && is_digit(cs[j]) {
      j = j + 1
    }
    if j + 1 < n && (cs[j] == '.' || cs[j] == ')') && is_hspace(cs[j + 1]) {
      (true, slice_str(cs, 0, j + 1), j + 2)
    } else {
      return None
    }
  } else {
    return None
  }
  let mut rem = trim_str(slice_str(cs, content_start, n))
  let rcs = chars_of(rem)
  let mut checkbox : CheckboxState? = None
  if rcs.length() >= 3 &&
    rcs[0] == '[' &&
    rcs[2] == ']' &&
    (rcs.length() == 3 || is_hspace(rcs[3])) {
    let cb_opt = match rcs[1] {
      ' ' => Some(CheckboxState::Unchecked)
      'X' | 'x' => Some(CheckboxState::Checked)
      '-' => Some(CheckboxState::Partial)
      _ => None
    }
    match cb_opt {
      Some(cb) => {
        checkbox = Some(cb)
        rem = trim_str(slice_str(rcs, 3, rcs.length()))
      }
      None => ()
    }
  }
  Some((ordered, ListItem::{ bullet, checkbox, content: parse_inlines(rem), }))
}

///|
fn parse_footnote_def_line(line : String) -> (String, String)? {
  let cs = chars_of(line)
  let n = cs.length()
  if n < 6 || cs[0] != '[' || cs[1] != 'f' || cs[2] != 'n' || cs[3] != ':' {
    return None
  }
  let mut i = 4
  while i < n && cs[i] != ']' && !is_hspace(cs[i]) {
    i = i + 1
  }
  if i < n && cs[i] == ']' && i > 4 {
    let label = slice_str(cs, 4, i)
    let rest = trim_str(slice_str(cs, i + 1, n))
    return Some((label, rest))
  }
  None
}

///|
fn is_horizontal_rule(line : String) -> Bool {
  let trimmed = trim_str(line)
  let cs = chars_of(trimmed)
  if cs.length() < 5 {
    return false
  }
  for c in cs {
    if c != '-' {
      return false
    }
  }
  true
}

///|
fn join_lines_with_nl(lines : Array[String]) -> String {
  let sb = StringBuilder()
  for i = 0; i < lines.length(); i = i + 1 {
    if i > 0 {
      sb.write_char('\n')
    }
    sb.write_string(lines[i])
  }
  sb.to_string()
}

///|
/// Returns true if a trimmed line looks like a `*+ ...` heading prefix, so
/// leading indentation in a raw paragraph line must be preserved for round-trip safety.
fn starts_like_heading(trimmed : String) -> Bool {
  let cs = chars_of(trimmed)
  let mut k = 0
  while k < cs.length() && cs[k] == '*' {
    k = k + 1
  }
  k > 0 && k < cs.length() && is_hspace(cs[k])
}

///|
/// Normalizes a paragraph line while preserving one leading space if trimming
/// would turn an indented plain line (such as `  * item`) into a heading.
fn normalize_paragraph_line(raw : String) -> String {
  let trimmed = trim_str(raw)
  let rcs = chars_of(raw)
  let has_leading_space = rcs.length() > 0 && is_hspace(rcs[0])
  if has_leading_space && starts_like_heading(trimmed) {
    " " + trimmed
  } else {
    trimmed
  }
}

///|
/// Parses a sequence of non-heading section lines into structured `Block` AST nodes.
pub fn parse_blocks(lines : Array[String]) -> Array[Block] {
  let blocks : Array[Block] = []
  let n = lines.length()
  let mut i = 0
  while i < n {
    let raw = lines[i]
    let trimmed = trim_str(raw)
    if trimmed.length() == 0 {
      i = i + 1
      continue
    }
    let tcs = chars_of(trimmed)
    // 1. Source block: exact `#+BEGIN_SRC` directive
    if match_directive(tcs, "#+BEGIN_SRC") {
      let header = trim_str(slice_str(tcs, 11, tcs.length()))
      let toks = split_whitespace(header)
      let language = if toks.length() > 0 { toks[0] } else { "" }
      let args = if toks.length() > 1 {
        let sb = StringBuilder()
        for k = 1; k < toks.length(); k = k + 1 {
          if k > 1 {
            sb.write_char(' ')
          }
          sb.write_string(toks[k])
        }
        sb.to_string()
      } else {
        ""
      }
      let code_lines : Array[String] = []
      i = i + 1
      while i < n &&
            !match_end_directive(chars_of(trim_str(lines[i])), "#+END_SRC") {
        code_lines.push(lines[i])
        i = i + 1
      }
      if i < n {
        i = i + 1
      }
      blocks.push(
        SrcBlock(language~, args~, code=join_lines_with_nl(code_lines)),
      )
      continue
    }
    // 2. Quote block: exact `#+BEGIN_QUOTE`, respecting nested verbatim blocks
    if match_directive(tcs, "#+BEGIN_QUOTE") {
      let inner_lines : Array[String] = []
      let mut vstate = VerbatimState::Outside
      i = i + 1
      while i < n {
        let cur_tcs = chars_of(trim_str(lines[i]))
        if vstate is Outside && match_end_directive(cur_tcs, "#+END_QUOTE") {
          break
        }
        vstate = step_verbatim_state(vstate, lines[i])
        inner_lines.push(lines[i])
        i = i + 1
      }
      if i < n {
        i = i + 1
      }
      blocks.push(QuoteBlock(parse_blocks(inner_lines)))
      continue
    }
    // 3. Example block: exact `#+BEGIN_EXAMPLE`
    if match_directive(tcs, "#+BEGIN_EXAMPLE") {
      let ex_lines : Array[String] = []
      i = i + 1
      while i < n &&
            !match_end_directive(chars_of(trim_str(lines[i])), "#+END_EXAMPLE") {
        ex_lines.push(lines[i])
        i = i + 1
      }
      if i < n {
        i = i + 1
      }
      blocks.push(ExampleBlock(join_lines_with_nl(ex_lines)))
      continue
    }
    // 4. Keyword line: #+KEY: value
    if parse_keyword_line(raw) is Some((key, value)) {
      blocks.push(Keyword(key~, value~))
      i = i + 1
      continue
    }
    // 5. Comment line: # ...
    if tcs[0] == '#' && (tcs.length() == 1 || is_hspace(tcs[1])) {
      let comment_text = if tcs.length() > 1 {
        trim_str(slice_str(tcs, 1, tcs.length()))
      } else {
        ""
      }
      blocks.push(Comment(comment_text))
      i = i + 1
      continue
    }
    // 6. Horizontal rule: -----
    if is_horizontal_rule(raw) {
      blocks.push(HorizontalRule)
      i = i + 1
      continue
    }
    // 7. Org table
    if parse_table_row(raw) is Some(first_row) {
      let rows : Array[TableRow] = [first_row]
      i = i + 1
      while i < n {
        match parse_table_row(lines[i]) {
          Some(row) => {
            rows.push(row)
            i = i + 1
          }
          None => break
        }
      }
      blocks.push(Table(rows))
      continue
    }
    // 8. Plain list (ordered or unordered)
    if parse_list_item_line(raw) is Some((ordered, first_item)) {
      let items : Array[ListItem] = [first_item]
      i = i + 1
      while i < n {
        match parse_list_item_line(lines[i]) {
          Some((next_ordered, next_item)) if next_ordered == ordered => {
            items.push(next_item)
            i = i + 1
          }
          _ => break
        }
      }
      blocks.push(List(ordered~, items~))
      continue
    }
    // 9. Footnote definition: [fn:label] content
    if parse_footnote_def_line(raw) is Some((label, rest)) {
      blocks.push(FootnoteDef(label~, content=parse_inlines(rest)))
      i = i + 1
      continue
    }
    // 10. Paragraph (merge contiguous plain text lines)
    let para_lines : Array[String] = [normalize_paragraph_line(raw)]
    i = i + 1
    while i < n {
      let nxt = lines[i]
      let nxt_trim = trim_str(nxt)
      if nxt_trim.length() == 0 {
        break
      }
      let ncs = chars_of(nxt_trim)
      if match_directive(ncs, "#+BEGIN_SRC") ||
        match_directive(ncs, "#+BEGIN_QUOTE") ||
        match_directive(ncs, "#+BEGIN_EXAMPLE") ||
        parse_keyword_line(nxt) is Some(_) ||
        (ncs[0] == '#' && (ncs.length() == 1 || is_hspace(ncs[1]))) ||
        is_horizontal_rule(nxt) ||
        parse_table_row(nxt) is Some(_) ||
        parse_list_item_line(nxt) is Some(_) ||
        parse_footnote_def_line(nxt) is Some(_) {
        break
      }
      para_lines.push(nxt_trim)
      i = i + 1
    }
    let sb = StringBuilder()
    for k = 0; k < para_lines.length(); k = k + 1 {
      if k > 0 {
        sb.write_char(' ')
      }
      sb.write_string(para_lines[k])
    }
    blocks.push(Paragraph(parse_inlines(sb.to_string())))
  }
  blocks
}
