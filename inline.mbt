///|
/// Maximum nesting depth for recursive Org inline emphasis (`*`, `/`, `_`, `+`).
const MAX_INLINE_DEPTH : Int32 = 16

///|
/// Maps offsets inside a space-joined multi-line paragraph or list item back to
/// their exact original UTF-16 source offsets and 1-based physical line numbers.
priv struct JoinedLineMap {
  joined_starts : Array[Int32]
  src_starts : Array[Int32]
  lines_1based : Array[Int32]
}

///|
fn map_joined_pos(
  lmap : JoinedLineMap?,
  pos : Int32,
  fallback_line : Int32,
) -> (Int32, Int32) {
  match lmap {
    None => (pos, fallback_line)
    Some(m) => {
      let mut idx = 0
      for k = 1; k < m.joined_starts.length(); k = k + 1 {
        if m.joined_starts[k] <= pos {
          idx = k
        } else {
          break
        }
      }
      (m.src_starts[idx] + (pos - m.joined_starts[idx]), m.lines_1based[idx])
    }
  }
}

///|
fn is_pre_emphasis_cu(cu : Int32) -> Bool {
  cu == 32 ||
  cu == 9 ||
  cu == 10 ||
  cu == 45 ||
  cu == 40 ||
  cu == 123 ||
  cu == 39 ||
  cu == 34
}

///|
fn is_post_emphasis_cu(cu : Int32) -> Bool {
  cu == 32 ||
  cu == 9 ||
  cu == 10 ||
  cu == 45 ||
  cu == 46 ||
  cu == 44 ||
  cu == 59 ||
  cu == 58 ||
  cu == 33 ||
  cu == 63 ||
  cu == 39 ||
  cu == 41 ||
  cu == 125 ||
  cu == 91 ||
  cu == 34
}

///|
fn emphasis_marker_idx(cu : Int32) -> Int32 {
  match cu {
    42 => 0 // '*'
    47 => 1 // '/'
    95 => 2 // '_'
    43 => 3 // '+'
    126 => 4 // '~'
    61 => 5 // '='
    _ => -1
  }
}

///|
fn flush_text_slice(
  nodes : Array[Inline],
  s : String,
  run_start : Int32,
  run_end : Int32,
) -> Unit {
  if run_end > run_start {
    nodes.push(Text(slice_range(s, run_start, run_end)))
  }
}

///|
/// Finds matching closing emphasis marker in `s[start..hi]` using `exhausted`
/// flags to guarantee strict O(n) worst-case time.
fn find_emphasis_close_span(
  s : String,
  start : Int32,
  hi : Int32,
  marker_cu : Int32,
  exhausted : Array[Bool],
  allow_pipe_post~ : Bool = false,
) -> Int32? {
  let idx = emphasis_marker_idx(marker_cu)
  if idx >= 0 && exhausted[idx] {
    return None
  }
  if start + 2 >= hi || is_hspace_cu(cu_at(s, start + 1)) {
    return None
  }
  let mut i = start + 2
  while i < hi {
    if cu_at(s, i) == marker_cu && !is_hspace_cu(cu_at(s, i - 1)) {
      if i + 1 == hi ||
        is_post_emphasis_cu(cu_at(s, i + 1)) ||
        (allow_pipe_post && cu_at(s, i + 1) == 124) {
        return Some(i)
      }
    }
    i = i + 1
  }
  if idx >= 0 {
    exhausted[idx] = true
  }
  None
}

///|
/// Unescapes `\[`, `\]`, and `\\` inside Org link targets without intermediate arrays.
fn unescape_link_target_span(s : String, lo : Int32, hi : Int32) -> String {
  let mut has_escape = false
  for i = lo; i + 1 < hi; i = i + 1 {
    if cu_at(s, i) == 92 {
      let nxt = cu_at(s, i + 1)
      if nxt == 91 || nxt == 93 || nxt == 92 {
        has_escape = true
        break
      }
    }
  }
  if !has_escape {
    return slice_range(s, lo, hi)
  }
  let sb = StringBuilder()
  let mut i = lo
  while i < hi {
    let cu = cu_at(s, i)
    if cu == 92 && i + 1 < hi {
      let nxt = cu_at(s, i + 1)
      if nxt == 91 || nxt == 93 || nxt == 92 {
        sb.write_char(nxt.unsafe_to_char())
        i = i + 2
        continue
      }
    }
    let (cp, w) = decode_utf16_at(s, i, hi)
    if cp >= 0xD800 && cp <= 0xDFFF {
      sb.write_char('\u{FFFD}')
    } else {
      sb.write_char(cp.unsafe_to_char())
    }
    i = i + w
  }
  sb.to_string()
}

///|
fn classify_link_kind(target : String) -> LinkKind {
  let t = trim_str(target)
  let len = t.length()
  if starts_with_ci(t, 0, len, "ID:") {
    return LinkKind::Id(trim_str(slice_range(t, 3, len)))
  }
  if len > 0 && cu_at(t, 0) == 35 {
    return LinkKind::CustomId(slice_range(t, 1, len))
  }
  if starts_with_ci(t, 0, len, "FILE:") {
    return LinkKind::File(slice_range(t, 5, len))
  }
  if starts_with_ci(t, 0, len, "HTTP://") ||
    starts_with_ci(t, 0, len, "HTTPS://") ||
    starts_with_ci(t, 0, len, "MAILTO:") {
    return LinkKind::External(t)
  }
  if len > 0 && (cu_at(t, 0) == 46 || cu_at(t, 0) == 47) {
    return LinkKind::File(t)
  }
  LinkKind::Internal(t)
}

///|
fn try_parse_link_span(s : String, pos : Int32, hi : Int32) -> (Inline, Int32)? {
  if pos + 4 >= hi || cu_at(s, pos) != 91 || cu_at(s, pos + 1) != 91 {
    return None
  }
  let mut i = pos + 2
  while i < hi {
    let cu = cu_at(s, i)
    if cu == 92 && i + 1 < hi {
      i = i + 2
      continue
    }
    if cu == 91 {
      return None
    }
    if cu == 93 {
      break
    }
    i = i + 1
  }
  if i + 1 >= hi || cu_at(s, i) != 93 {
    return None
  }
  let target = unescape_link_target_span(s, pos + 2, i)
  if target.length() == 0 {
    return None
  }
  if cu_at(s, i + 1) == 93 {
    return Some((Link(target~, description=None), i + 2))
  }
  if cu_at(s, i + 1) == 91 {
    let desc_start = i + 2
    let mut j = desc_start
    let mut bracket_depth = 0
    while j + 1 < hi {
      let cu = cu_at(s, j)
      if cu == 91 {
        if cu_at(s, j + 1) == 91 {
          return None
        }
        bracket_depth = bracket_depth + 1
        j = j + 1
        continue
      }
      if cu == 93 {
        if bracket_depth == 0 && cu_at(s, j + 1) == 93 {
          let desc = slice_range(s, desc_start, j)
          return Some((Link(target~, description=Some(desc)), j + 2))
        }
        if bracket_depth > 0 {
          bracket_depth = bracket_depth - 1
        }
      }
      j = j + 1
    }
  }
  None
}

///|
fn try_parse_footnote_ref_span(
  s : String,
  pos : Int32,
  hi : Int32,
) -> (Inline, Int32)? {
  if pos + 5 >= hi ||
    cu_at(s, pos) != 91 ||
    cu_at(s, pos + 1) != 102 ||
    cu_at(s, pos + 2) != 110 ||
    cu_at(s, pos + 3) != 58 {
    return None
  }
  let mut i = pos + 4
  while i < hi {
    let cu = cu_at(s, i)
    if cu == 93 || cu == 91 || is_hspace_cu(cu) {
      break
    }
    i = i + 1
  }
  if i < hi && cu_at(s, i) == 93 && i > pos + 4 {
    return Some((FootnoteRef(slice_range(s, pos + 4, i)), i + 1))
  }
  None
}

///|
fn has_ts_date_prefix_span(s : String, pos : Int32, hi : Int32) -> Bool {
  if pos + 11 >= hi {
    return false
  }
  is_digit_cu(cu_at(s, pos + 1)) &&
  is_digit_cu(cu_at(s, pos + 2)) &&
  is_digit_cu(cu_at(s, pos + 3)) &&
  is_digit_cu(cu_at(s, pos + 4)) &&
  cu_at(s, pos + 5) == 45 &&
  is_digit_cu(cu_at(s, pos + 6)) &&
  is_digit_cu(cu_at(s, pos + 7)) &&
  cu_at(s, pos + 8) == 45 &&
  is_digit_cu(cu_at(s, pos + 9)) &&
  is_digit_cu(cu_at(s, pos + 10))
}

///|
fn try_parse_inline_ts_span(
  s : String,
  pos : Int32,
  hi : Int32,
  ts_exhausted : Array[Bool],
  line_1based : Int32,
  diags : Array[Diagnostic]?,
  lmap : JoinedLineMap?,
) -> (Inline, Int32)? {
  if !has_ts_date_prefix_span(s, pos, hi) {
    return None
  }
  let open = cu_at(s, pos)
  let (close, ex_idx) = if open == 60 {
    (62, 0)
  } else if open == 91 {
    (93, 1)
  } else {
    return None
  }
  if ts_exhausted[ex_idx] {
    return None
  }
  let after_date = cu_at(s, pos + 11)
  let looks_like_ts = after_date == close || is_hspace_cu(after_date)
  let mut i = pos + 11
  while i < hi {
    let cu = cu_at(s, i)
    if cu == close {
      break
    }
    if cu == 60 || cu == 91 || cu == 10 || cu == 13 {
      match diags {
        Some(ds) if looks_like_ts => {
          let (s_start, s_line) = map_joined_pos(lmap, pos, line_1based)
          let (s_end, _) = map_joined_pos(lmap, i, line_1based)
          ds.push(Diagnostic::{
            severity: DiagnosticSeverity::Error,
            code: DiagnosticCode::InvalidTimestamp,
            message: "Unclosed Org timestamp",
            span: Span::{ start: s_start, end: s_end, },
            line: s_line,
          })
        }
        _ => ()
      }
      return None
    }
    i = i + 1
  }
  if i >= hi || cu_at(s, i) != close {
    ts_exhausted[ex_idx] = true
    match diags {
      Some(ds) if looks_like_ts => {
        let (s_start, s_line) = map_joined_pos(lmap, pos, line_1based)
        let (s_end, _) = map_joined_pos(lmap, hi, line_1based)
        ds.push(Diagnostic::{
          severity: DiagnosticSeverity::Error,
          code: DiagnosticCode::InvalidTimestamp,
          message: "Unclosed Org timestamp",
          span: Span::{ start: s_start, end: s_end, },
          line: s_line,
        })
      }
      _ => ()
    }
    return None
  }
  match parse_timestamp_span(s, pos, i + 1) {
    Some(ts) => Some((InlineTimestamp(ts), i + 1))
    None => {
      match diags {
        Some(ds) if looks_like_ts => {
          let (s_start, s_line) = map_joined_pos(lmap, pos, line_1based)
          let (s_end, _) = map_joined_pos(lmap, i + 1, line_1based)
          ds.push(Diagnostic::{
            severity: DiagnosticSeverity::Error,
            code: DiagnosticCode::InvalidTimestamp,
            message: "Invalid Org timestamp: " + slice_range(s, pos, i + 1),
            span: Span::{ start: s_start, end: s_end, },
            line: s_line,
          })
        }
        _ => ()
      }
      None
    }
  }
}

///|
/// Zero-copy UTF-16 span inline parser bounded to `MAX_INLINE_DEPTH`.
/// Simultaneously indexes links and (optionally) records `InvalidTimestamp` diagnostics.
fn parse_inlines_span(
  s : String,
  lo : Int32,
  hi : Int32,
  depth : Int32,
  line_1based : Int32,
  heading_idx : Int32?,
  diags : Array[Diagnostic]?,
  links : Array[OrgLink]?,
  lmap~ : JoinedLineMap? = None,
) -> Array[Inline] {
  if lo >= hi {
    return []
  }
  if depth >= MAX_INLINE_DEPTH {
    return [Text(slice_range(s, lo, hi))]
  }
  let nodes : Array[Inline] = []
  let exhausted : Array[Bool] = Array::make(6, false)
  let ts_exhausted : Array[Bool] = [false, false]
  let mut run_start = lo
  let mut i = lo
  while i < hi {
    let cu = cu_at(s, i)
    if cu == 91 && i + 1 < hi && cu_at(s, i + 1) == 91 {
      match try_parse_link_span(s, i, hi) {
        Some((node, next_i)) => {
          flush_text_slice(nodes, s, run_start, i)
          match (node, links) {
            (Link(target~, description~), Some(ls)) => {
              let (_, link_line) = map_joined_pos(lmap, i, line_1based)
              ls.push(OrgLink::{
                target,
                description,
                kind: classify_link_kind(target),
                line: link_line,
                heading_index: heading_idx,
              })
            }
            _ => ()
          }
          nodes.push(node)
          i = next_i
          run_start = i
          continue
        }
        None => ()
      }
    }
    if cu == 91 {
      match try_parse_footnote_ref_span(s, i, hi) {
        Some((node, next_i)) => {
          flush_text_slice(nodes, s, run_start, i)
          nodes.push(node)
          i = next_i
          run_start = i
          continue
        }
        None => ()
      }
    }
    if cu == 60 || cu == 91 {
      match
        try_parse_inline_ts_span(
          s, i, hi, ts_exhausted, line_1based, diags, lmap,
        ) {
        Some((node, next_i)) => {
          flush_text_slice(nodes, s, run_start, i)
          nodes.push(node)
          i = next_i
          run_start = i
          continue
        }
        None => ()
      }
    }
    if emphasis_marker_idx(cu) >= 0 {
      let pre_ok = i == lo || is_pre_emphasis_cu(cu_at(s, i - 1))
      if pre_ok {
        match find_emphasis_close_span(s, i, hi, cu, exhausted) {
          Some(end_i) => {
            flush_text_slice(nodes, s, run_start, i)
            let node = match cu {
              42 =>
                Bold(
                  parse_inlines_span(
                    s,
                    i + 1,
                    end_i,
                    depth + 1,
                    line_1based,
                    heading_idx,
                    diags,
                    links,
                    lmap~,
                  ),
                )
              47 =>
                Italic(
                  parse_inlines_span(
                    s,
                    i + 1,
                    end_i,
                    depth + 1,
                    line_1based,
                    heading_idx,
                    diags,
                    links,
                    lmap~,
                  ),
                )
              95 =>
                Underline(
                  parse_inlines_span(
                    s,
                    i + 1,
                    end_i,
                    depth + 1,
                    line_1based,
                    heading_idx,
                    diags,
                    links,
                    lmap~,
                  ),
                )
              43 =>
                Strike(
                  parse_inlines_span(
                    s,
                    i + 1,
                    end_i,
                    depth + 1,
                    line_1based,
                    heading_idx,
                    diags,
                    links,
                    lmap~,
                  ),
                )
              126 => Code(slice_range(s, i + 1, end_i))
              _ => Verbatim(slice_range(s, i + 1, end_i))
            }
            nodes.push(node)
            i = end_i + 1
            run_start = i
            continue
          }
          None => ()
        }
      }
    }
    i = i + 1
  }
  flush_text_slice(nodes, s, run_start, hi)
  nodes
}

///|
/// Parses Org-mode inline markup into an array of `Inline` AST nodes.
pub fn parse_inlines(input : String) -> Array[Inline] {
  parse_inlines_span(input, 0, input.length(), 0, 1, None, None, None)
}

///|
/// Extracts plain readable text from an array of `Inline` AST nodes.
pub fn inlines_to_plain_text(nodes : Array[Inline]) -> String {
  let sb = StringBuilder()
  for node in nodes {
    match node {
      Text(s) => sb.write_string(s)
      Bold(xs) | Italic(xs) | Underline(xs) | Strike(xs) =>
        sb.write_string(inlines_to_plain_text(xs))
      Code(s) | Verbatim(s) => sb.write_string(s)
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
