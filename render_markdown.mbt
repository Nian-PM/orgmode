///|
/// Escapes angle brackets in Markdown text to prevent unintended raw HTML injection.
fn escape_md_text(s : String) -> String {
  let sb = StringBuilder()
  for c in s {
    match c {
      '<' => sb.write_string("&lt;")
      '>' => sb.write_string("&gt;")
      _ => sb.write_char(c)
    }
  }
  sb.to_string()
}

///|
/// Escapes `|` inside Markdown table cells so cell content never splits columns.
fn escape_md_table_cell(s : String) -> String {
  let sb = StringBuilder()
  for c in s {
    if c == '|' {
      sb.write_string("\\|")
    } else {
      sb.write_char(c)
    }
  }
  sb.to_string()
}

///|
/// Computes a Markdown backtick fence longer than any consecutive backtick run in `content`.
fn compute_code_fence(content : String, min_len : Int32) -> String {
  let mut max_run = 0
  let mut cur = 0
  for c in content {
    if c == '`' {
      cur = cur + 1
      if cur > max_run {
        max_run = cur
      }
    } else {
      cur = 0
    }
  }
  let len = if max_run + 1 > min_len { max_run + 1 } else { min_len }
  let sb = StringBuilder()
  for _i = 0; _i < len; _i = _i + 1 {
    sb.write_char('`')
  }
  sb.to_string()
}

///|
/// Formats inline code safely even when `code` itself contains backticks.
fn format_md_inline_code(code : String) -> String {
  let fence = compute_code_fence(code, 1)
  let needs_pad = fence.length() > 1 ||
    code.has_prefix("`") ||
    code.has_suffix("`")
  if needs_pad {
    fence + " " + code + " " + fence
  } else {
    fence + code + fence
  }
}

///|
/// Encodes Markdown link destination characters so `)` or `<` can never break out of `[label](dest)`.
fn encode_md_link_dest(dest : String) -> String {
  let sb = StringBuilder()
  for c in dest {
    match c {
      '(' => sb.write_string("%28")
      ')' => sb.write_string("%29")
      '<' => sb.write_string("%3C")
      '>' => sb.write_string("%3E")
      ' ' => sb.write_string("%20")
      '\\' => sb.write_string("%5C")
      '"' => sb.write_string("%22")
      '\t' => sb.write_string("%09")
      '\n' => sb.write_string("%0A")
      '\r' => sb.write_string("%0D")
      _ => sb.write_char(c)
    }
  }
  sb.to_string()
}

///|
/// Escapes Markdown link label characters (`[`, `]`, `<`, `>`).
fn escape_md_link_label(label : String) -> String {
  let sb = StringBuilder()
  for c in label {
    match c {
      '<' => sb.write_string("&lt;")
      '>' => sb.write_string("&gt;")
      '[' => sb.write_string("\\[")
      ']' => sb.write_string("\\]")
      _ => sb.write_char(c)
    }
  }
  sb.to_string()
}

///|
fn is_valid_autolink_url(target : String) -> Bool {
  if !is_safe_url(target) {
    return false
  }
  let upper = to_upper_ascii(target)
  let has_scheme = upper.has_prefix("HTTP://") ||
    upper.has_prefix("HTTPS://") ||
    upper.has_prefix("MAILTO:")
  if !has_scheme {
    return false
  }
  for c in target {
    if is_hspace(c) ||
      c == '<' ||
      c == '>' ||
      c == '(' ||
      c == ')' ||
      c == '"' ||
      c == '\n' ||
      c == '\r' {
      return false
    }
  }
  true
}

///|
fn render_inlines_md(nodes : Array[Inline]) -> String {
  let sb = StringBuilder()
  for node in nodes {
    match node {
      Text(s) => sb.write_string(escape_md_text(s))
      Bold(xs) => {
        sb.write_string("**")
        sb.write_string(render_inlines_md(xs))
        sb.write_string("**")
      }
      Italic(xs) => {
        sb.write_char('*')
        sb.write_string(render_inlines_md(xs))
        sb.write_char('*')
      }
      Underline(xs) => {
        sb.write_string("<u>")
        sb.write_string(render_inlines_md(xs))
        sb.write_string("</u>")
      }
      Strike(xs) => {
        sb.write_string("~~")
        sb.write_string(render_inlines_md(xs))
        sb.write_string("~~")
      }
      Code(s) | Verbatim(s) => sb.write_string(format_md_inline_code(s))
      Link(target~, description~) => {
        let clean_target = trim_str(target)
        let encoded_target = encode_md_link_dest(clean_target)
        match description {
          Some(d) =>
            if is_safe_url(clean_target) {
              sb.write_char('[')
              sb.write_string(escape_md_link_label(d))
              sb.write_string("](")
              sb.write_string(encoded_target)
              sb.write_char(')')
            } else {
              sb.write_string(escape_md_text(d))
            }
          None =>
            if is_valid_autolink_url(clean_target) {
              sb.write_char('<')
              sb.write_string(clean_target)
              sb.write_char('>')
            } else if is_safe_url(clean_target) {
              sb.write_char('[')
              sb.write_string(escape_md_link_label(clean_target))
              sb.write_string("](")
              sb.write_string(encoded_target)
              sb.write_char(')')
            } else {
              sb.write_string(escape_md_text(clean_target))
            }
        }
      }
      InlineTimestamp(ts) => {
        sb.write_char('`')
        sb.write_string(format_timestamp(ts))
        sb.write_char('`')
      }
      FootnoteRef(label) => {
        sb.write_string("[^")
        sb.write_string(label)
        sb.write_char(']')
      }
    }
  }
  sb.to_string()
}

///|
/// Renders an Org table to valid GFM table syntax: pads only the header and
/// delimiter rows to `max_cols` so body rows never cause quadratic memory blowup
/// on ragged tables (GFM automatically pads shorter body rows).
fn render_table_md(rows : Array[TableRow]) -> String {
  let data_rows : Array[Array[String]] = []
  let mut max_cols = 0
  for r in rows {
    if r is Cells(cells) {
      data_rows.push(cells)
      if cells.length() > max_cols {
        max_cols = cells.length()
      }
    }
  }
  if data_rows.length() == 0 || max_cols == 0 {
    return ""
  }
  let sb = StringBuilder()
  for row_idx = 0; row_idx < data_rows.length(); row_idx = row_idx + 1 {
    let cells = data_rows[row_idx]
    let col_count = if row_idx == 0 { max_cols } else { cells.length() }
    sb.write_char('|')
    for col = 0; col < col_count; col = col + 1 {
      let cell_text = if col < cells.length() {
        escape_md_table_cell(render_inlines_md(parse_inlines(cells[col])))
      } else {
        ""
      }
      sb.write_char(' ')
      sb.write_string(cell_text)
      sb.write_string(" |")
    }
    sb.write_char('\n')
    if row_idx == 0 {
      sb.write_char('|')
      for _col = 0; _col < max_cols; _col = _col + 1 {
        sb.write_string(" --- |")
      }
      sb.write_char('\n')
    }
  }
  sb.to_string()
}

///|
fn render_blocks_md(blocks : Array[Block], sb : StringBuilder) -> Unit {
  for blk in blocks {
    match blk {
      Paragraph(inlines) => {
        sb.write_string(render_inlines_md(inlines))
        sb.write_string("\n\n")
      }
      SrcBlock(language~, code~, ..) => {
        let fence = compute_code_fence(code, 3)
        sb.write_string(fence)
        sb.write_string(language)
        sb.write_char('\n')
        sb.write_string(code)
        sb.write_char('\n')
        sb.write_string(fence)
        sb.write_string("\n\n")
      }
      ExampleBlock(text) => {
        let fence = compute_code_fence(text, 3)
        sb.write_string(fence)
        sb.write_char('\n')
        sb.write_string(text)
        sb.write_char('\n')
        sb.write_string(fence)
        sb.write_string("\n\n")
      }
      QuoteBlock(inner) => {
        let inner_sb = StringBuilder()
        render_blocks_md(inner, inner_sb)
        for line in split_lines(trim_str(inner_sb.to_string())) {
          sb.write_string("> ")
          sb.write_string(line)
          sb.write_char('\n')
        }
        sb.write_char('\n')
      }
      List(ordered~, items~) => {
        for idx = 0; idx < items.length(); idx = idx + 1 {
          let item = items[idx]
          if ordered {
            sb.write_string((idx + 1).to_string())
            sb.write_string(". ")
          } else {
            sb.write_string("- ")
          }
          match item.checkbox {
            Some(Checked) => sb.write_string("[x] ")
            Some(Unchecked) | Some(Partial) => sb.write_string("[ ] ")
            None => ()
          }
          sb.write_string(render_inlines_md(item.content))
          sb.write_char('\n')
        }
        sb.write_char('\n')
      }
      Table(rows) => {
        sb.write_string(render_table_md(rows))
        sb.write_char('\n')
      }
      HorizontalRule => sb.write_string("---\n\n")
      FootnoteDef(label~, content~) => {
        sb.write_string("[^")
        sb.write_string(label)
        sb.write_string("]: ")
        sb.write_string(render_inlines_md(content))
        sb.write_string("\n\n")
      }
      Keyword(..) | Comment(_) => ()
    }
  }
}

///|
fn render_heading_md(
  h : Heading,
  level_offset : Int32,
  sb : StringBuilder,
) -> Unit {
  let eff_level = h.level + level_offset
  let hashes = if eff_level > 6 { 6 } else { eff_level }
  for _i = 0; _i < hashes; _i = _i + 1 {
    sb.write_char('#')
  }
  sb.write_char(' ')
  match h.todo {
    Some(kw) => {
      sb.write_char('[')
      sb.write_string(kw)
      sb.write_string("] ")
    }
    None => ()
  }
  sb.write_string(render_inlines_md(h.title))
  sb.write_string("\n\n")
  render_blocks_md(h.body, sb)
  for child in h.children {
    render_heading_md(child, level_offset, sb)
  }
}

///|
/// Renders an `OrgDocument` AST to GitHub Flavored Markdown.
pub fn render_markdown(doc : OrgDocument) -> String {
  let sb = StringBuilder()
  let mut offset = 0
  match doc.title {
    Some(t) => {
      sb.write_string("# ")
      sb.write_string(escape_md_text(t))
      sb.write_string("\n\n")
      offset = 1
    }
    None => ()
  }
  render_blocks_md(doc.preamble, sb)
  for h in doc.headings {
    render_heading_md(h, offset, sb)
  }
  sb.to_string()
}
