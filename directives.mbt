///|
/// Returns true if `c` is a valid character inside an Org heading tag.
pub fn is_valid_tag_char(c : Char) -> Bool {
  is_valid_tag_cp(c.to_int())
}

///|
fn is_valid_tag_cp(cp : Int32) -> Bool {
  (cp >= 97 && cp <= 122) ||
  (cp >= 65 && cp <= 90) ||
  (cp >= 48 && cp <= 57) ||
  cp == 95 ||
  cp == 64 ||
  cp == 35 ||
  cp == 37 ||
  cp > 127
}

///|
/// Returns true if `key` is a true document-level metadata keyword.
pub fn is_document_keyword(key : String) -> Bool {
  let k = to_upper_ascii(key)
  k == "TITLE" ||
  k == "SUBTITLE" ||
  k == "AUTHOR" ||
  k == "EMAIL" ||
  k == "DATE" ||
  k == "FILETAGS" ||
  k == "TODO" ||
  k == "SEQ_TODO" ||
  k == "TYP_TODO" ||
  k == "OPTIONS" ||
  k == "LANGUAGE" ||
  k == "DESCRIPTION" ||
  k == "KEYWORDS" ||
  k == "STARTUP" ||
  k == "PROPERTY" ||
  k == "SETUPFILE" ||
  k == "CATEGORY" ||
  k.has_prefix("EXPORT_")
}

///|
/// Returns true if `key` is an Org affiliated/positional keyword attached to a block.
pub fn is_affiliated_keyword(key : String) -> Bool {
  let k = to_upper_ascii(key)
  k == "NAME" ||
  k == "CAPTION" ||
  k.has_prefix("CAPTION[") ||
  k.has_prefix("ATTR_") ||
  k == "HEADER" ||
  k == "RESULTS" ||
  k == "PLOT" ||
  k == "TBLNAME" ||
  k == "CALL" ||
  k == "TBLFM" ||
  k == "DATA" ||
  k == "LABEL" ||
  k == "RESNAME" ||
  k == "SOURCE" ||
  k == "SRCNAME"
}

///|
fn is_comment_title(raw_title : String) -> Bool {
  let len = raw_title.length()
  (len == 7 && raw_title == "COMMENT") ||
  (
    len > 7 &&
    raw_title.has_prefix("COMMENT") &&
    is_hspace_cu(cu_at(raw_title, 7))
  )
}

///|
/// Returns true if `heading` carries the Org `COMMENT` keyword prefix.
pub fn is_comment_heading(heading : Heading) -> Bool {
  is_comment_title(heading.raw_title)
}

///|
fn heading_star_level(s : String, lo : Int32, hi : Int32) -> Int32 {
  let mut k = lo
  while k < hi && cu_at(s, k) == 42 {
    k = k + 1
  }
  let level = k - lo
  if level > 0 && k < hi && is_hspace_cu(cu_at(s, k)) {
    level
  } else {
    0
  }
}

///|
/// Returns visual leading indentation columns (`' '` = 1, `'\t'` = tab stop 8).
fn line_indent_cols(s : String, lo : Int32, hi : Int32) -> Int32 {
  let mut cols = 0
  for i = lo; i < hi; i = i + 1 {
    let cu = cu_at(s, i)
    if cu == 32 {
      cols = cols + 1
    } else if cu == 9 {
      cols = cols + 8 - cols % 8
    } else {
      break
    }
  }
  cols
}

///|
/// Parses a keyword line `#+KEY: value` or dual keyword `#+KEY[opt]: value`.
fn parse_keyword_span(
  s : String,
  lo : Int32,
  hi : Int32,
) -> (String, String, Span)? {
  let sp = trim_span(s, lo, hi)
  let a = sp.start
  let b = sp.end
  if b - a < 4 || cu_at(s, a) != 35 || cu_at(s, a + 1) != 43 {
    return None
  }
  if starts_with_ci(s, a, b, "#+BEGIN_") || starts_with_ci(s, a, b, "#+END_") {
    return None
  }
  let mut colon = -1
  let mut bracket_start = -1
  let mut bracket_depth = 0
  let mut i = a + 2
  while i < b {
    let cu = cu_at(s, i)
    if bracket_depth == 0 {
      if cu == 58 {
        colon = i
        break
      }
      if cu == 91 {
        if i <= a + 2 {
          return None
        }
        bracket_start = i
        bracket_depth = 1
        i = i + 1
        continue
      }
      if cu == 93 || is_hspace_cu(cu) {
        return None
      }
    } else if cu == 91 {
      bracket_depth = bracket_depth + 1
    } else if cu == 93 {
      bracket_depth = bracket_depth - 1
      if bracket_depth == 0 {
        if i + 1 < b && cu_at(s, i + 1) == 58 {
          colon = i + 1
          break
        } else {
          return None
        }
      }
    }
    i = i + 1
  }
  if colon <= a + 2 || bracket_depth != 0 {
    return None
  }
  let key = if bracket_start > a + 2 {
    to_upper_range(s, a + 2, bracket_start) +
    slice_range(s, bracket_start, colon)
  } else {
    to_upper_range(s, a + 2, colon)
  }
  let vsp = trim_span(s, colon + 1, b)
  Some((key, slice_range(s, vsp.start, vsp.end), vsp))
}

///|
/// Parses an Org keyword line `#+KEY: value` (excluding `#+BEGIN_*` / `#+END_*`).
pub fn parse_keyword_line(line : String) -> (String, String)? {
  match parse_keyword_span(line, 0, line.length()) {
    Some((k, v, _)) => Some((k, v))
    None => None
  }
}

///|
fn parse_filetags_span(s : String, lo : Int32, hi : Int32) -> Array[String] {
  let out : Array[String] = []
  let mut i = lo
  while i < hi {
    while i < hi && (is_hspace_cu(cu_at(s, i)) || cu_at(s, i) == 58) {
      i = i + 1
    }
    let start = i
    while i < hi && !is_hspace_cu(cu_at(s, i)) && cu_at(s, i) != 58 {
      i = i + 1
    }
    if i > start {
      out.push(slice_range(s, start, i))
    }
  }
  out
}

///|
fn is_comment_line_span(s : String, lo : Int32, hi : Int32) -> Bool {
  let sp = trim_span(s, lo, hi)
  sp.end > sp.start &&
  cu_at(s, sp.start) == 35 &&
  (sp.end == sp.start + 1 || is_hspace_cu(cu_at(s, sp.start + 1)))
}

///|
fn is_hr_span(s : String, lo : Int32, hi : Int32) -> Bool {
  let sp = trim_span(s, lo, hi)
  if sp.end - sp.start < 5 {
    return false
  }
  for i = sp.start; i < sp.end; i = i + 1 {
    if cu_at(s, i) != 45 {
      return false
    }
  }
  true
}

///|
fn is_table_separator_span(s : String, a : Int32, b : Int32) -> Bool {
  if b - a < 2 || cu_at(s, a) != 124 || cu_at(s, a + 1) != 45 {
    return false
  }
  for i = a + 2; i < b; i = i + 1 {
    let cu = cu_at(s, i)
    if cu != 45 && cu != 43 && cu != 124 && !is_hspace_cu(cu) {
      return false
    }
  }
  true
}

///|
fn skip_table_inline_atom(
  s : String,
  i : Int32,
  end : Int32,
  exhausted : Array[Bool],
  allow_pipe_pre~ : Bool = true,
  allow_emph~ : Bool = false,
) -> Int32? {
  let cu = cu_at(s, i)
  if cu == 91 && i + 1 < end && cu_at(s, i + 1) == 91 {
    match try_parse_link_span(s, i, end) {
      Some((_, nxt)) => return Some(nxt)
      None => ()
    }
  }
  let is_delim = cu == 126 ||
    cu == 61 ||
    (allow_emph && (cu == 42 || cu == 47 || cu == 95 || cu == 43))
  if is_delim {
    let prev = if i > 0 { cu_at(s, i - 1) } else { 0 }
    let pre_ok = i == 0 ||
      is_pre_emphasis_cu(prev) ||
      (allow_pipe_pre && prev == 124)
    if pre_ok {
      match
        find_emphasis_close_span(
          s,
          i,
          end,
          cu,
          exhausted,
          allow_pipe_post=allow_pipe_pre,
        ) {
        Some(end_i) => return Some(end_i + 1)
        None => ()
      }
    }
  }
  None
}

///|
/// Splits a table row into `(TableRow, cell_spans)` preserving `~a | b~` and `[[...]]`.
fn parse_table_row_with_spans(
  s : String,
  lo : Int32,
  hi : Int32,
) -> (TableRow, Array[Span])? {
  let sp = trim_span(s, lo, hi)
  let a = sp.start
  let b = sp.end
  if b - a < 2 || cu_at(s, a) != 124 {
    return None
  }
  if is_table_separator_span(s, a, b) {
    return Some((TableRow::Separator, []))
  }
  let end = if cu_at(s, b - 1) == 124 { b - 1 } else { b }
  let cells : Array[String] = []
  let spans : Array[Span] = []
  let exhausted : Array[Bool] = Array::make(6, false)
  let mut start = a + 1
  let mut i = a + 1
  while i < end {
    match skip_table_inline_atom(s, i, end, exhausted) {
      Some(nxt) => {
        i = nxt
        continue
      }
      None => ()
    }
    if cu_at(s, i) == 124 {
      let csp = trim_span(s, start, i)
      cells.push(slice_range(s, csp.start, csp.end))
      spans.push(csp)
      start = i + 1
    }
    i = i + 1
  }
  let csp = trim_span(s, start, end)
  cells.push(slice_range(s, csp.start, csp.end))
  spans.push(csp)
  Some((TableRow::Cells(cells), spans))
}

///|
/// Parses a single Org table row (`| cell | cell |` or `|---+---|`).
pub fn parse_table_row(line : String) -> TableRow? {
  match parse_table_row_with_spans(line, 0, line.length()) {
    Some((row, _)) => Some(row)
    None => None
  }
}

///|
/// Finds ` :: ` description-list separator outside links and inline code/verbatim.
fn find_desc_sep_span(s : String, lo : Int32, hi : Int32) -> (Int32, Int32)? {
  let exhausted : Array[Bool] = Array::make(6, false)
  let mut i = lo
  while i + 2 < hi {
    match
      skip_table_inline_atom(
        s,
        i,
        hi,
        exhausted,
        allow_pipe_pre=false,
        allow_emph=true,
      ) {
      Some(nxt) => {
        i = nxt
        continue
      }
      None => ()
    }
    if is_hspace_cu(cu_at(s, i)) &&
      cu_at(s, i + 1) == 58 &&
      cu_at(s, i + 2) == 58 &&
      (i + 3 == hi || is_hspace_cu(cu_at(s, i + 3))) {
      return Some((i, i + 3))
    }
    i = i + 1
  }
  None
}

///|
/// Parses a list item header, returning `(ordered, bullet, checkbox, term_span?, body_span)`.
fn parse_list_item_header_span(
  s : String,
  lo : Int32,
  hi : Int32,
) -> (Bool, String, CheckboxState?, Span?, Span)? {
  let sp = trim_span(s, lo, hi)
  let a = sp.start
  let b = sp.end
  if b - a < 2 {
    return None
  }
  let c0 = cu_at(s, a)
  let (ordered, bullet, cstart) = if (c0 == 45 || c0 == 43) &&
    is_hspace_cu(cu_at(s, a + 1)) {
    (false, slice_range(s, a, a + 1), a + 2)
  } else if is_digit_cu(c0) {
    let mut j = a
    while j < b && is_digit_cu(cu_at(s, j)) {
      j = j + 1
    }
    if j + 1 < b &&
      (cu_at(s, j) == 46 || cu_at(s, j) == 41) &&
      is_hspace_cu(cu_at(s, j + 1)) {
      (true, slice_range(s, a, j + 1), j + 2)
    } else {
      return None
    }
  } else {
    return None
  }
  let rem = trim_span(s, cstart, b)
  let mut rlo = rem.start
  let rhi = rem.end
  let mut checkbox : CheckboxState? = None
  if rhi - rlo >= 3 &&
    cu_at(s, rlo) == 91 &&
    cu_at(s, rlo + 2) == 93 &&
    (rhi == rlo + 3 || is_hspace_cu(cu_at(s, rlo + 3))) {
    let cb_opt = match cu_at(s, rlo + 1) {
      32 => Some(CheckboxState::Unchecked)
      88 | 120 => Some(CheckboxState::Checked)
      45 => Some(CheckboxState::Partial)
      _ => None
    }
    match cb_opt {
      Some(cb) => {
        checkbox = Some(cb)
        rlo = trim_left_hspace(s, rlo + 3, rhi)
      }
      None => ()
    }
  }
  if !ordered && checkbox is None {
    match find_desc_sep_span(s, rlo, rhi) {
      Some((sep_lo, sep_hi)) => {
        let term_sp = trim_span(s, rlo, sep_lo)
        let body_sp = trim_span(s, sep_hi, rhi)
        if term_sp.end > term_sp.start {
          return Some((ordered, bullet, checkbox, Some(term_sp), body_sp))
        }
      }
      None => ()
    }
  }
  Some((ordered, bullet, checkbox, None, Span::{ start: rlo, end: rhi, }))
}

///|
fn parse_list_item_span(
  s : String,
  lo : Int32,
  hi : Int32,
  line_1 : Int32,
  hidx : Int32?,
  diags : Array[Diagnostic]?,
  links : Array[OrgLink]?,
) -> (Bool, ListItem)? {
  match parse_list_item_header_span(s, lo, hi) {
    None => None
    Some((ordered, bullet, checkbox, term_sp, body_sp)) => {
      let term = match term_sp {
        Some(tsp) =>
          Some(
            parse_inlines_span(
              s,
              tsp.start,
              tsp.end,
              0,
              line_1,
              hidx,
              diags,
              links,
            ),
          )
        None => None
      }
      let content = parse_inlines_span(
        s,
        body_sp.start,
        body_sp.end,
        0,
        line_1,
        hidx,
        diags,
        links,
      )
      Some(
        (ordered, ListItem::{ bullet, checkbox, term, content, children: [], }),
      )
    }
  }
}

///|
/// Parses a single Org list item line (`-`, `+`, `1.`, `1)`) with optional checkbox.
pub fn parse_list_item_line(line : String) -> (Bool, ListItem)? {
  parse_list_item_span(line, 0, line.length(), 1, None, None, None)
}

///|
fn parse_footnote_def_span(
  s : String,
  lo : Int32,
  hi : Int32,
) -> (String, Span)? {
  if hi - lo < 6 ||
    cu_at(s, lo) != 91 ||
    cu_at(s, lo + 1) != 102 ||
    cu_at(s, lo + 2) != 110 ||
    cu_at(s, lo + 3) != 58 {
    return None
  }
  let mut i = lo + 4
  while i < hi && cu_at(s, i) != 93 && !is_hspace_cu(cu_at(s, i)) {
    i = i + 1
  }
  if i < hi && cu_at(s, i) == 93 && i > lo + 4 {
    return Some((slice_range(s, lo + 4, i), trim_span(s, i + 1, hi)))
  }
  None
}

///|
fn parse_drawer_name_span(s : String, lo : Int32, hi : Int32) -> String? {
  let sp = trim_span(s, lo, hi)
  if sp.end - sp.start < 3 ||
    cu_at(s, sp.start) != 58 ||
    cu_at(s, sp.end - 1) != 58 {
    return None
  }
  for i = sp.start + 1; i < sp.end - 1; i = i + 1 {
    let cu = cu_at(s, i)
    if !(is_ascii_alnum_cu(cu) || cu == 95 || cu == 45) {
      return None
    }
  }
  if eq_ascii_ci(s, sp.start + 1, sp.end - 1, "PROPERTIES") ||
    eq_ascii_ci(s, sp.start + 1, sp.end - 1, "END") {
    return None
  }
  Some(slice_range(s, sp.start + 1, sp.end - 1))
}

///|
fn parse_prop_entry_span(
  s : String,
  lo : Int32,
  hi : Int32,
) -> (Span, Span, String, String)? {
  let sp = trim_span(s, lo, hi)
  if sp.end - sp.start < 3 || cu_at(s, sp.start) != 58 {
    return None
  }
  let mut second = -1
  for j = sp.start + 1; j < sp.end; j = j + 1 {
    let cu = cu_at(s, j)
    if cu == 58 {
      second = j
      break
    }
    if is_hspace_cu(cu) {
      return None
    }
  }
  if second <= sp.start + 1 {
    return None
  }
  let ksp = Span::{ start: sp.start + 1, end: second, }
  let vsp = trim_span(s, second + 1, sp.end)
  Some(
    (
      ksp,
      vsp,
      slice_range(s, ksp.start, ksp.end),
      slice_range(s, vsp.start, vsp.end),
    ),
  )
}

///|
fn try_parse_prop_drawer_lines(
  s : String,
  lines : LineIndex,
  start : Int32,
  last_end_line : Int32,
) -> (Array[PropSlot]?, Int32) {
  let total = lines.line_count()
  if start < 0 || start >= last_end_line {
    return (None, total)
  }
  let hsp = trim_span(s, lines.line_starts[start], lines.line_ends[start])
  if !eq_ascii_ci(s, hsp.start, hsp.end, ":PROPERTIES:") {
    return (None, start)
  }
  let slots : Array[PropSlot] = []
  for i = start + 1; i <= last_end_line; i = i + 1 {
    let sp = trim_span(s, lines.line_starts[i], lines.line_ends[i])
    if eq_ascii_ci(s, sp.start, sp.end, ":END:") {
      return (Some(slots), i + 1)
    }
    if eq_ascii_ci(s, sp.start, sp.end, ":PROPERTIES:") {
      return (None, i)
    }
    match parse_prop_entry_span(s, sp.start, sp.end) {
      Some((key_span, value_span, key, value)) =>
        slots.push(PropSlot::{
          key,
          value,
          key_span,
          value_span,
          full_span: line_full_span_0(lines, i),
          line: i + 1,
        })
      None => return (None, i)
    }
  }
  (None, total)
}

///|
/// Parses a `:PROPERTIES: ... :END:` drawer starting at `lines[start]`.
pub fn parse_property_drawer(
  lines : Array[String],
  start : Int32,
) -> (Array[(String, String)], Int32)? {
  if start < 0 || start >= lines.length() {
    return None
  }
  let sp0 = trim_span(lines[start], 0, lines[start].length())
  if !eq_ascii_ci(lines[start], sp0.start, sp0.end, ":PROPERTIES:") {
    return None
  }
  let props : Array[(String, String)] = []
  for i = start + 1; i < lines.length(); i = i + 1 {
    let ln = lines[i]
    let sp = trim_span(ln, 0, ln.length())
    if eq_ascii_ci(ln, sp.start, sp.end, ":END:") {
      return Some((props, i + 1))
    }
    if eq_ascii_ci(ln, sp.start, sp.end, ":PROPERTIES:") {
      return None
    }
    match parse_prop_entry_span(ln, sp.start, sp.end) {
      Some((_, _, k, v)) => props.push((k, v))
      None => return None
    }
  }
  None
}

///|
/// Single source of truth for built-in verbatim block openers.
/// Returns `(vkind, end_key, begin_name, after_dir)` where `end_key` is the uppercase
/// suffix after `#+END_` (e.g. `"SRC"`).
fn parse_verbatim_opener(
  s : String,
  lo : Int32,
  hi : Int32,
) -> (Int32, String, String, Int32)? {
  match match_directive_span(s, lo, hi, "#+BEGIN_SRC") {
    Some(a) => Some((0, "SRC", "#+BEGIN_SRC", a))
    None =>
      match match_directive_span(s, lo, hi, "#+BEGIN_EXAMPLE") {
        Some(a) => Some((1, "EXAMPLE", "#+BEGIN_EXAMPLE", a))
        None =>
          match match_directive_span(s, lo, hi, "#+BEGIN_COMMENT") {
            Some(a) => Some((2, "COMMENT", "#+BEGIN_COMMENT", a))
            None =>
              match match_directive_span(s, lo, hi, "#+BEGIN_VERSE") {
                Some(a) => Some((3, "VERSE", "#+BEGIN_VERSE", a))
                None =>
                  match match_directive_span(s, lo, hi, "#+BEGIN_EXPORT") {
                    Some(a) => Some((4, "EXPORT", "#+BEGIN_EXPORT", a))
                    None => None
                  }
              }
          }
      }
  }
}

///|
fn is_verbatim_opener(s : String, lo : Int32, hi : Int32) -> Bool {
  parse_verbatim_opener(s, lo, hi) is Some(_)
}

///|
/// Matches a custom special block directive `#+BEGIN_<NAME>` (not built-in).
fn parse_special_block_opener(s : String, lo : Int32, hi : Int32) -> String? {
  if !starts_with_ci(s, lo, hi, "#+BEGIN_") {
    return None
  }
  let nstart = lo + 8
  let mut j = nstart
  while j < hi && !is_hspace_cu(cu_at(s, j)) {
    let cu = cu_at(s, j)
    if !(is_ascii_alnum_cu(cu) || cu == 95 || cu == 45) {
      return None
    }
    j = j + 1
  }
  if j <= nstart {
    return None
  }
  let upper = to_upper_range(s, nstart, j)
  if upper == "SRC" ||
    upper == "EXAMPLE" ||
    upper == "COMMENT" ||
    upper == "VERSE" ||
    upper == "EXPORT" ||
    upper == "QUOTE" {
    return None
  }
  Some(upper)
}

///|
fn try_parse_generic_drawer_lines(
  s : String,
  lines : LineIndex,
  start : Int32,
  last_end_line : Int32,
) -> (Int32?, Int32) {
  let total = lines.line_count()
  if start < 0 || start >= last_end_line {
    return (None, total)
  }
  for j = start + 1; j <= last_end_line; j = j + 1 {
    let lo = lines.line_starts[j]
    let hi = lines.line_ends[j]
    if heading_star_level(s, lo, hi) > 0 {
      return (None, j)
    }
    let sp = trim_span(s, lo, hi)
    if eq_ascii_ci(s, sp.start, sp.end, ":END:") {
      return (Some(j + 1), j + 1)
    }
    if eq_ascii_ci(s, sp.start, sp.end, ":PROPERTIES:") ||
      is_verbatim_opener(s, sp.start, sp.end) {
      return (None, j)
    }
  }
  (None, total)
}

///|
fn parse_heading_tags(
  s : String,
  cur : Int32,
  end : Int32,
) -> (Array[String], Span?, Int32) {
  if end - cur < 3 || cu_at(s, end - 1) != 58 {
    return ([], None, end)
  }
  let mut tstart = end - 1
  while tstart > cur && !is_hspace_cu(cu_at(s, tstart - 1)) {
    tstart = tstart - 1
  }
  if cu_at(s, tstart) != 58 ||
    (tstart != cur && !is_hspace_cu(cu_at(s, tstart - 1))) {
    return ([], None, end)
  }
  let tags : Array[String] = []
  let mut j = tstart + 1
  while j < end {
    let a = j
    while j < end && cu_at(s, j) != 58 {
      let (cp, w) = decode_utf16_at(s, j, end)
      if !is_valid_tag_cp(cp) {
        return ([], None, end)
      }
      j = j + w
    }
    if j >= end || j == a {
      return ([], None, end)
    }
    tags.push(slice_range(s, a, j))
    j = j + 1
  }
  if tags.length() == 0 {
    ([], None, end)
  } else {
    (
      tags,
      Some(Span::{ start: tstart, end, }),
      trim_right_hspace(s, cur, tstart),
    )
  }
}

///|
fn parse_heading_span_with_map(
  s : String,
  lo : Int32,
  hi : Int32,
  line_1 : Int32,
  hidx : Int32?,
  todo_map : Map[String, TodoState],
  diags : Array[Diagnostic]?,
  links : Array[OrgLink]?,
) -> (HeadingHeader, HeadingLocation)? {
  let level = heading_star_level(s, lo, hi)
  if level == 0 {
    return None
  }
  let headline_span = Span::{ start: lo, end: hi, }
  let stars_span = Span::{ start: lo, end: lo + level, }
  let mut cur = trim_left_hspace(s, lo + level + 1, hi)
  let trimmed_end = trim_right_hspace(s, cur, hi)
  let (tags, tags_span, content_end) = parse_heading_tags(s, cur, trimmed_end)
  let mut todo : String? = None
  let mut todo_span : Span? = None
  if cur < content_end {
    let mut sp = cur
    while sp < content_end && !is_hspace_cu(cu_at(s, sp)) {
      sp = sp + 1
    }
    let tok = slice_range(s, cur, sp)
    if todo_map.get(tok) is Some(_) {
      todo = Some(tok)
      todo_span = Some(Span::{ start: cur, end: sp, })
      cur = trim_left_hspace(s, sp, content_end)
    }
  }
  let mut priority : Priority? = None
  let mut priority_span : Span? = None
  if cur + 4 <= content_end &&
    cu_at(s, cur) == 91 &&
    cu_at(s, cur + 1) == 35 &&
    cu_at(s, cur + 3) == 93 &&
    (cur + 4 == content_end || is_hspace_cu(cu_at(s, cur + 4))) {
    let p_opt = match cu_at(s, cur + 2) {
      65 => Some(Priority::A)
      66 => Some(Priority::B)
      67 => Some(Priority::C)
      _ => None
    }
    match p_opt {
      Some(p) => {
        priority = Some(p)
        priority_span = Some(Span::{ start: cur, end: cur + 4, })
        cur = trim_left_hspace(s, cur + 4, content_end)
      }
      None => ()
    }
  }
  let raw_title = slice_range(s, cur, content_end)
  let title_span = Span::{ start: cur, end: content_end, }
  let title = parse_inlines_span(
    s, cur, content_end, 0, line_1, hidx, diags, links,
  )
  let hdr = HeadingHeader::{ level, todo, priority, raw_title, title, tags, }
  let loc = HeadingLocation::{
    full_span: headline_span,
    headline_span,
    stars_span,
    todo_span,
    priority_span,
    title_span,
    tags_span,
    planning_span: None,
    properties_span: None,
    line: line_1,
  }
  Some((hdr, loc))
}

///|
/// Parses a single Org heading line into its structural components.
pub fn parse_heading_line(
  line : String,
  todo_keywords~ : Array[String] = default_todo_keywords(),
) -> HeadingHeader? {
  let map : Map[String, TodoState] = Map([])
  for kw in todo_keywords {
    map.set(kw, TodoState::Open)
  }
  match
    parse_heading_span_with_map(
      line,
      0,
      line.length(),
      1,
      None,
      map,
      None,
      None,
    ) {
    Some((hdr, _)) => Some(hdr)
    None => None
  }
}
