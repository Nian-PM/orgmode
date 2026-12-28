///|
/// Layer 1: Minimal Markdown intermediate representation decoupling Org semantics
/// from CommonMark/GFM lexical escaping and boundary guards.
priv enum MdInline {
  Plain(String)
  Strong(Array[MdInline])
  Emph(Array[MdInline])
  Underline(Array[MdInline])
  Strike(Array[MdInline])
  CodeSpan(String)
  SafeLink(label~ : String, dest~ : String, autolink~ : Bool)
  FnRef(String)
}

///|
priv struct MdListItem {
  checkbox : CheckboxState?
  term : Array[MdInline]?
  content : Array[MdInline]
  children : Array[MdBlock]
}

///|
priv enum MdBlock {
  Heading(level~ : Int32, todo~ : String?, content~ : Array[MdInline])
  Para(Array[MdInline])
  Fence(info~ : String, body~ : String)
  Quote(Array[MdBlock])
  Alert(kind~ : String, inner~ : Array[MdBlock])
  Verse(String)
  List(ordered~ : Bool, items~ : Array[MdListItem])
  Grid(header~ : Array[Array[MdInline]], rows~ : Array[Array[Array[MdInline]]])
  Rule
  FnDef(label~ : String, body~ : Array[MdInline])
}

///|
fn is_valid_autolink_url(target : String) -> Bool {
  if !is_safe_url(target) {
    return false
  }
  let len = target.length()
  let has_scheme = starts_with_ci(target, 0, len, "HTTP://") ||
    starts_with_ci(target, 0, len, "HTTPS://") ||
    starts_with_ci(target, 0, len, "MAILTO:")
  if !has_scheme {
    return false
  }
  for i = 0; i < len; i = i + 1 {
    let cu = cu_at(target, i)
    if cu <= 0x20 ||
      cu == 0x7F ||
      cu == 60 ||
      cu == 62 ||
      cu == 40 ||
      cu == 41 ||
      cu == 34 ||
      cu == 124 {
      return false
    }
  }
  true
}

///|
fn is_gfm_alert_name(upper : String) -> Bool {
  upper == "NOTE" ||
  upper == "TIP" ||
  upper == "IMPORTANT" ||
  upper == "WARNING" ||
  upper == "CAUTION"
}

///|
fn lower_inlines(nodes : Array[Inline]) -> Array[MdInline] {
  let out : Array[MdInline] = []
  for node in nodes {
    match node {
      Text(s) => if s.length() > 0 { out.push(MdInline::Plain(s)) }
      Bold(xs) => out.push(MdInline::Strong(lower_inlines(xs)))
      Italic(xs) => out.push(MdInline::Emph(lower_inlines(xs)))
      Underline(xs) => out.push(MdInline::Underline(lower_inlines(xs)))
      Strike(xs) => out.push(MdInline::Strike(lower_inlines(xs)))
      Code(s) | Verbatim(s) => out.push(MdInline::CodeSpan(s))
      InlineTimestamp(ts) => out.push(MdInline::CodeSpan(format_timestamp(ts)))
      FootnoteRef(label) => out.push(MdInline::FnRef(label))
      Link(target~, description~) => {
        let dest = trim_str(target)
        match extract_org_id_target(dest) {
          Some(id_val) => {
            let label = match description {
              Some(d) => d
              None => dest
            }
            out.push(
              MdInline::SafeLink(
                label~,
                dest="#org-id-" + id_val,
                autolink=false,
              ),
            )
          }
          None =>
            if is_safe_url(dest) {
              match description {
                Some(d) =>
                  out.push(MdInline::SafeLink(label=d, dest~, autolink=false))
                None =>
                  out.push(
                    MdInline::SafeLink(
                      label=dest,
                      dest~,
                      autolink=is_valid_autolink_url(dest),
                    ),
                  )
              }
            } else {
              let fallback = match description {
                Some(d) => d
                None => dest
              }
              if fallback.length() > 0 {
                out.push(MdInline::Plain(fallback))
              }
            }
        }
      }
    }
  }
  out
}

///|
fn lower_blocks(blocks : Array[Block], out : Array[MdBlock]) -> Unit {
  for blk in blocks {
    match blk {
      Paragraph(xs) => out.push(MdBlock::Para(lower_inlines(xs)))
      SrcBlock(language~, code~, ..) =>
        out.push(MdBlock::Fence(info=language, body=code))
      ExampleBlock(text) => out.push(MdBlock::Fence(info="", body=text))
      QuoteBlock(inner) => {
        let sub : Array[MdBlock] = []
        lower_blocks(inner, sub)
        out.push(MdBlock::Quote(sub))
      }
      VerseBlock(text) => out.push(MdBlock::Verse(text))
      SpecialBlock(name~, children~) => {
        let sub : Array[MdBlock] = []
        lower_blocks(children, sub)
        if is_gfm_alert_name(name) {
          out.push(MdBlock::Alert(kind=name, inner=sub))
        } else {
          out.push(MdBlock::Quote(sub))
        }
      }
      List(ordered~, items~) => {
        let lowered : Array[MdListItem] = []
        for item in items {
          let sub : Array[MdBlock] = []
          lower_blocks(item.children, sub)
          let term = match item.term {
            Some(t) => Some(lower_inlines(t))
            None => None
          }
          lowered.push(MdListItem::{
            checkbox: item.checkbox,
            term,
            content: lower_inlines(item.content),
            children: sub,
          })
        }
        out.push(MdBlock::List(ordered~, items=lowered))
      }
      Table(rows) => {
        let data : Array[Array[Array[MdInline]]] = []
        let mut max_cols = 0
        for r in rows {
          if r is Cells(cells) {
            if cells.length() > max_cols {
              max_cols = cells.length()
            }
            let row_inlines : Array[Array[MdInline]] = []
            for c in cells {
              row_inlines.push(lower_inlines(parse_inlines(c)))
            }
            data.push(row_inlines)
          }
        }
        if data.length() > 0 && max_cols > 0 {
          let header : Array[Array[MdInline]] = []
          for col = 0; col < max_cols; col = col + 1 {
            if col < data[0].length() {
              header.push(data[0][col])
            } else {
              header.push([])
            }
          }
          let body : Array[Array[Array[MdInline]]] = []
          for r = 1; r < data.length(); r = r + 1 {
            body.push(data[r])
          }
          out.push(MdBlock::Grid(header~, rows=body))
        }
      }
      HorizontalRule => out.push(MdBlock::Rule)
      FootnoteDef(label~, content~) =>
        out.push(MdBlock::FnDef(label~, body=lower_inlines(content)))
      Keyword(..)
      | Comment(_)
      | CommentBlock(_)
      | ExportBlock(..)
      | PropertyDrawer(_)
      | Drawer(..) => ()
    }
  }
}

///|
fn lower_heading(h : Heading, offset : Int32, out : Array[MdBlock]) -> Unit {
  if is_comment_heading(h) {
    return
  }
  let lvl = if h.level + offset > 6 { 6 } else { h.level + offset }
  out.push(
    MdBlock::Heading(level=lvl, todo=h.todo, content=lower_inlines(h.title)),
  )
  // Emacs Org-mode / Pandoc default: :ARCHIVE: keeps headline stub, omits body & children
  if !h.tags.contains("ARCHIVE") {
    lower_blocks(h.body, out)
    for child in h.children {
      lower_heading(child, offset, out)
    }
  }
}

///|
priv enum PrevTok {
  CodeSpan
  FnRef
  Other
}

///|
priv struct MdWriter {
  sb : StringBuilder
  mut in_table_cell : Bool
  mut prev : PrevTok
}

///|
fn MdWriter::new() -> MdWriter {
  MdWriter::{ sb: StringBuilder(), in_table_cell: false, prev: Other, }
}

///|
fn starts_md_entity_span(s : String, pos : Int32, hi : Int32) -> Bool {
  if pos + 2 >= hi || cu_at(s, pos) != 38 {
    return false
  }
  let c1 = cu_at(s, pos + 1)
  if c1 == 35 {
    if pos + 3 >= hi {
      return false
    }
    let mut j = pos + 2
    if cu_at(s, j) == 120 || cu_at(s, j) == 88 {
      j = j + 1
      let st = j
      while j < hi && j - st < 7 && is_ascii_hex_cu(cu_at(s, j)) {
        j = j + 1
      }
      j > st && j < hi && cu_at(s, j) == 59
    } else {
      let st = j
      while j < hi && j - st < 8 && is_digit_cu(cu_at(s, j)) {
        j = j + 1
      }
      j > st && j < hi && cu_at(s, j) == 59
    }
  } else if is_ascii_alpha_cu(c1) {
    let mut j = pos + 2
    while j < hi && j - pos <= 33 && is_ascii_alnum_cu(cu_at(s, j)) {
      j = j + 1
    }
    j < hi && cu_at(s, j) == 59
  } else {
    false
  }
}

///|
fn MdWriter::write_escaped(
  self : MdWriter,
  s : String,
  next_is_link_or_fn : Bool,
) -> Unit {
  let n = s.length()
  if n == 0 {
    return
  }
  let esc_lead = self.prev is FnRef && (cu_at(s, 0) == 40 || cu_at(s, 0) == 58)
  let esc_trail = next_is_link_or_fn && cu_at(s, n - 1) == 33
  let lo = if esc_lead { 1 } else { 0 }
  let hi = if esc_trail { n - 1 } else { n }
  if esc_lead {
    self.sb.write_char('\\')
    self.sb.write_char(cu_at(s, 0).unsafe_to_char())
  }
  let mut run = lo
  for i = lo; i < hi; i = i + 1 {
    let cu = cu_at(s, i)
    let repl : String? = match cu {
      92 => Some("\\\\")
      60 => Some("&lt;")
      62 => Some("&gt;")
      91 => Some("\\[")
      93 => Some("\\]")
      42 => Some("\\*")
      96 => Some("\\`")
      126 => Some("\\~")
      95 =>
        if i > 0 &&
          i + 1 < n &&
          is_ascii_alnum_cu(cu_at(s, i - 1)) &&
          is_ascii_alnum_cu(cu_at(s, i + 1)) {
          None
        } else {
          Some("\\_")
        }
      38 => if starts_md_entity_span(s, i, n) { Some("\\&") } else { None }
      124 => if self.in_table_cell { Some("\\|") } else { None }
      _ => None
    }
    match repl {
      Some(r) => {
        if i > run {
          self.sb.write_string(slice_range(s, run, i))
        }
        self.sb.write_string(r)
        run = i + 1
      }
      None => ()
    }
  }
  if hi > run {
    self.sb.write_string(slice_range(s, run, hi))
  }
  if esc_trail {
    self.sb.write_string("\\!")
  }
}

///|
fn write_link_dest_encoded(sb : StringBuilder, dest : String) -> Unit {
  let n = dest.length()
  let mut run = 0
  for i = 0; i < n; i = i + 1 {
    let cu = cu_at(dest, i)
    let repl = match cu {
      40 => Some("%28")
      41 => Some("%29")
      60 => Some("%3C")
      62 => Some("%3E")
      32 => Some("%20")
      92 => Some("%5C")
      34 => Some("%22")
      38 => Some("\\&")
      9 => Some("%09")
      10 => Some("%0A")
      13 => Some("%0D")
      _ =>
        if cu < 0x20 || cu == 0x7F {
          let hex = "0123456789ABCDEF"
          Some(
            "%" +
            slice_range(hex, (cu >> 4) & 0xF, ((cu >> 4) & 0xF) + 1) +
            slice_range(hex, cu & 0xF, (cu & 0xF) + 1),
          )
        } else {
          None
        }
    }
    match repl {
      Some(r) => {
        if i > run {
          sb.write_string(slice_range(dest, run, i))
        }
        sb.write_string(r)
        run = i + 1
      }
      None => ()
    }
  }
  if n > run {
    sb.write_string(slice_range(dest, run, n))
  }
}

///|
fn max_char_run(s : String, target_cu : Int32) -> Int32 {
  let mut best = 0
  let mut cur = 0
  for i = 0; i < s.length(); i = i + 1 {
    if cu_at(s, i) == target_cu {
      cur = cur + 1
      if cur > best {
        best = cur
      }
    } else {
      cur = 0
    }
  }
  best
}

///|
fn make_fence(ch : Char, min_len : Int32, body : String) -> String {
  let run = max_char_run(body, ch.to_int())
  let len = if run + 1 > min_len { run + 1 } else { min_len }
  let sb = StringBuilder()
  for _i = 0; _i < len; _i = _i + 1 {
    sb.write_char(ch)
  }
  sb.to_string()
}

///|
fn sanitize_info_string(raw : String) -> String {
  let sb = StringBuilder()
  let n = raw.length()
  let mut i = 0
  while i < n {
    let cu = cu_at(raw, i)
    if cu == 13 || cu == 10 {
      i = i + 1
      continue
    }
    let (cp, w) = decode_utf16_at(raw, i, n)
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
fn is_all_ascii_spaces(s : String) -> Bool {
  for i = 0; i < s.length(); i = i + 1 {
    if cu_at(s, i) != 32 {
      return false
    }
  }
  true
}

///|
fn MdWriter::write_code_span(self : MdWriter, code : String) -> Unit {
  if self.prev is CodeSpan {
    self.sb.write_char(' ')
  }
  let fence = make_fence('`', 1, code)
  let needs_pad = fence.length() > 1 ||
    code.has_prefix("`") ||
    code.has_suffix("`") ||
    (code.has_prefix(" ") && code.has_suffix(" ") && !is_all_ascii_spaces(code))
  self.sb.write_string(fence)
  if needs_pad {
    self.sb.write_char(' ')
  }
  if self.in_table_cell {
    let clen = code.length()
    let mut i = 0
    while i < clen {
      let (cp, w) = decode_utf16_at(code, i, clen)
      if cp == 124 {
        self.sb.write_string("\\|")
      } else if cp >= 0xD800 && cp <= 0xDFFF {
        self.sb.write_char('\u{FFFD}')
      } else {
        self.sb.write_char(cp.unsafe_to_char())
      }
      i = i + w
    }
  } else {
    self.sb.write_string(code)
  }
  if needs_pad {
    self.sb.write_char(' ')
  }
  self.sb.write_string(fence)
  self.prev = CodeSpan
}

///|
fn is_next_link_or_fn(nodes : Array[MdInline], idx : Int32) -> Bool {
  if idx + 1 >= nodes.length() {
    return false
  }
  match nodes[idx + 1] {
    SafeLink(..) | FnRef(_) => true
    _ => false
  }
}

///|
fn MdWriter::write_inlines(self : MdWriter, nodes : Array[MdInline]) -> Unit {
  for idx = 0; idx < nodes.length(); idx = idx + 1 {
    match nodes[idx] {
      Plain(s) => {
        self.write_escaped(s, is_next_link_or_fn(nodes, idx))
        self.prev = Other
      }
      Strong(xs) => {
        self.sb.write_string("**")
        self.prev = Other
        self.write_inlines(xs)
        self.sb.write_string("**")
        self.prev = Other
      }
      Emph(xs) => {
        self.sb.write_char('*')
        self.prev = Other
        self.write_inlines(xs)
        self.sb.write_char('*')
        self.prev = Other
      }
      Underline(xs) => {
        self.sb.write_string("<u>")
        self.prev = Other
        self.write_inlines(xs)
        self.sb.write_string("</u>")
        self.prev = Other
      }
      Strike(xs) => {
        self.sb.write_string("~~")
        self.prev = Other
        self.write_inlines(xs)
        self.sb.write_string("~~")
        self.prev = Other
      }
      CodeSpan(code) => self.write_code_span(code)
      SafeLink(label~, dest~, autolink~) => {
        if autolink {
          self.sb.write_char('<')
          self.sb.write_string(dest)
          self.sb.write_char('>')
        } else {
          self.sb.write_char('[')
          let saved = self.prev
          self.prev = Other
          self.write_escaped(label, false)
          self.prev = saved
          self.sb.write_string("](")
          write_link_dest_encoded(self.sb, dest)
          self.sb.write_char(')')
        }
        self.prev = Other
      }
      FnRef(label) => {
        self.sb.write_string("[^")
        let saved = self.prev
        self.prev = Other
        self.write_escaped(label, false)
        self.prev = saved
        self.sb.write_char(']')
        self.prev = FnRef
      }
    }
  }
}

///|
fn is_md_thematic_break_dashes(s : String) -> Bool {
  let mut dashes = 0
  for i = 0; i < s.length(); i = i + 1 {
    let cu = cu_at(s, i)
    if cu == 45 {
      dashes = dashes + 1
    } else if !is_hspace_cu(cu) {
      return false
    }
  }
  dashes >= 3
}

///|
fn looks_like_cm_link_ref_body(body : String) -> Bool {
  let sp = trim_span(body, 0, body.length())
  let a = sp.start
  let b = sp.end
  if a >= b {
    return false
  }
  if cu_at(body, a) == 60 {
    return true
  }
  let mut i = a
  while i < b {
    let cu = cu_at(body, i)
    if is_hspace_cu(cu) || cu == 10 || cu == 13 {
      break
    }
    i = i + 1
  }
  if i >= b {
    return true
  }
  while i < b {
    let cu = cu_at(body, i)
    if !is_hspace_cu(cu) && cu != 10 && cu != 13 {
      break
    }
    i = i + 1
  }
  if i >= b {
    return true
  }
  let ch = cu_at(body, i)
  ch == 34 || ch == 39 || ch == 40
}

///|
fn trim_trailing_ws_all(s : String) -> String {
  let mut end = s.length()
  while end > 0 {
    let cu = cu_at(s, end - 1)
    if cu == 32 || cu == 9 || cu == 10 || cu == 13 {
      end = end - 1
    } else {
      break
    }
  }
  slice_range(s, 0, end)
}

///|
fn MdWriter::write_rendered_inlines(
  self : MdWriter,
  nodes : Array[MdInline],
) -> String {
  let tmp = MdWriter::new()
  tmp.in_table_cell = self.in_table_cell
  tmp.write_inlines(nodes)
  tmp.sb.to_string()
}

///|
fn MdWriter::write_quoted(
  self : MdWriter,
  header : String?,
  inner : Array[MdBlock],
) -> Unit {
  let sub = MdWriter::new()
  sub.write_blocks(inner)
  let raw = trim_trailing_ws_all(sub.sb.to_string())
  match header {
    Some(h) => {
      self.sb.write_string("> ")
      self.sb.write_string(h)
      self.sb.write_char('\n')
    }
    None => ()
  }
  if raw.length() == 0 {
    if header is None {
      self.sb.write_string(">\n")
    }
    self.sb.write_char('\n')
    return
  }
  let mut line_start = 0
  let rlen = raw.length()
  for i = 0; i <= rlen; i = i + 1 {
    if i == rlen || cu_at(raw, i) == 10 {
      let line_end = if i > line_start && cu_at(raw, i - 1) == 13 {
        i - 1
      } else {
        i
      }
      self.sb.write_string("> ")
      self.sb.write_string(slice_range(raw, line_start, line_end))
      self.sb.write_char('\n')
      line_start = i + 1
    }
  }
  self.sb.write_char('\n')
}

///|
fn MdWriter::write_list(
  self : MdWriter,
  ordered : Bool,
  items : Array[MdListItem],
  indent : Int32,
) -> Unit {
  for idx = 0; idx < items.length(); idx = idx + 1 {
    let item = items[idx]
    write_indent(self.sb, indent)
    let marker_w = if ordered {
      let prefix = (idx + 1).to_string() + ". "
      self.sb.write_string(prefix)
      prefix.length()
    } else {
      self.sb.write_string("- ")
      2
    }
    match item.checkbox {
      Some(Checked) => self.sb.write_string("[x] ")
      Some(Unchecked) | Some(Partial) => self.sb.write_string("[ ] ")
      None => ()
    }
    match item.term {
      Some(t) => {
        self.sb.write_string("**")
        self.prev = Other
        self.write_inlines(t)
        self.sb.write_string("**: ")
      }
      None => ()
    }
    self.prev = Other
    self.write_inlines(item.content)
    self.sb.write_char('\n')
    for ch in item.children {
      match ch {
        List(ordered=sub_ord, items=sub_items) =>
          self.write_list(sub_ord, sub_items, indent + marker_w)
        _ => {
          let sub = MdWriter::new()
          sub.write_blocks([ch])
          let raw = trim_trailing_ws_all(sub.sb.to_string())
          if raw.length() > 0 {
            let mut ls = 0
            for k = 0; k <= raw.length(); k = k + 1 {
              if k == raw.length() || cu_at(raw, k) == 10 {
                write_indent(self.sb, indent + marker_w)
                self.sb.write_string(slice_range(raw, ls, k))
                self.sb.write_char('\n')
                ls = k + 1
              }
            }
          }
        }
      }
    }
  }
}

///|
fn MdWriter::write_blocks(self : MdWriter, blocks : Array[MdBlock]) -> Unit {
  for blk in blocks {
    match blk {
      Heading(level~, todo~, content~) => {
        for _i = 0; _i < level; _i = _i + 1 {
          self.sb.write_char('#')
        }
        self.sb.write_char(' ')
        match todo {
          Some(kw) => {
            self.sb.write_char('[')
            self.prev = Other
            self.write_escaped(kw, false)
            self.sb.write_string("] ")
          }
          None => ()
        }
        self.prev = Other
        self.write_inlines(content)
        self.sb.write_string("\n\n")
      }
      Para(inlines) => {
        let rendered = self.write_rendered_inlines(inlines)
        if rendered.has_prefix("#") || is_md_thematic_break_dashes(rendered) {
          self.sb.write_char('\\')
        }
        self.sb.write_string(rendered)
        self.sb.write_string("\n\n")
      }
      Fence(info~, body~) => {
        let safe_info = sanitize_info_string(info)
        let use_tilde = safe_info.contains("`")
        let fence = if use_tilde {
          make_fence('~', 3, body)
        } else {
          make_fence('`', 3, body)
        }
        self.sb.write_string(fence)
        if use_tilde && safe_info.has_prefix("~") {
          self.sb.write_char(' ')
        }
        self.sb.write_string(safe_info)
        self.sb.write_char('\n')
        if body.length() > 0 {
          self.sb.write_string(body)
          self.sb.write_char('\n')
        }
        self.sb.write_string(fence)
        self.sb.write_string("\n\n")
      }
      Quote(inner) => self.write_quoted(None, inner)
      Alert(kind~, inner~) => self.write_quoted(Some("[!" + kind + "]"), inner)
      Verse(text) => {
        let n = text.length()
        let mut ls = 0
        for i = 0; i <= n; i = i + 1 {
          if i == n || cu_at(text, i) == 10 {
            let le = if i > ls && cu_at(text, i - 1) == 13 { i - 1 } else { i }
            let rendered = self.write_rendered_inlines(
              lower_inlines(parse_inlines(slice_range(text, ls, le))),
            )
            self.sb.write_string("> ")
            if rendered.has_prefix("#") || is_md_thematic_break_dashes(rendered) {
              self.sb.write_char('\\')
            }
            self.sb.write_string(rendered)
            if i < n {
              self.sb.write_string("  ")
            }
            self.sb.write_char('\n')
            ls = i + 1
          }
        }
        self.sb.write_char('\n')
      }
      List(ordered~, items~) => {
        self.write_list(ordered, items, 0)
        self.sb.write_char('\n')
      }
      Grid(header~, rows~) => {
        self.in_table_cell = true
        self.sb.write_char('|')
        for cell in header {
          self.sb.write_char(' ')
          self.prev = Other
          self.write_inlines(cell)
          self.sb.write_string(" |")
        }
        self.sb.write_char('\n')
        self.sb.write_char('|')
        for _col = 0; _col < header.length(); _col = _col + 1 {
          self.sb.write_string(" --- |")
        }
        self.sb.write_char('\n')
        for row in rows {
          self.sb.write_char('|')
          for cell in row {
            self.sb.write_char(' ')
            self.prev = Other
            self.write_inlines(cell)
            self.sb.write_string(" |")
          }
          self.sb.write_char('\n')
        }
        self.in_table_cell = false
        self.sb.write_char('\n')
      }
      Rule => self.sb.write_string("---\n\n")
      FnDef(label~, body~) => {
        let body_str = self.write_rendered_inlines(body)
        self.sb.write_string("[^")
        self.prev = Other
        self.write_escaped(label, false)
        if looks_like_cm_link_ref_body(body_str) {
          self.sb.write_string("]:\n\n    ")
          self.sb.write_string(body_str)
          self.sb.write_string("\n\n")
        } else {
          self.sb.write_string("]: ")
          self.sb.write_string(body_str)
          self.sb.write_string("\n\n")
        }
      }
    }
  }
}

///|
/// Renders an `OrgDocument` AST to GitHub Flavored Markdown via the two-layer IR + `MdWriter`.
pub fn render_markdown(doc : OrgDocument) -> String {
  let ir : Array[MdBlock] = []
  let mut offset = 0
  match doc.title {
    Some(t) => {
      ir.push(
        MdBlock::Heading(level=1, todo=None, content=[MdInline::Plain(t)]),
      )
      offset = 1
    }
    None => ()
  }
  lower_blocks(doc.preamble, ir)
  for h in doc.headings {
    lower_heading(h, offset, ir)
  }
  let w = MdWriter::new()
  w.write_blocks(ir)
  w.sb.to_string()
}
