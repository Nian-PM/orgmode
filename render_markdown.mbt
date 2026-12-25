///|
fn render_inlines_md(nodes : Array[Inline]) -> String {
  let sb = StringBuilder()
  for node in nodes {
    match node {
      Text(s) => sb.write_string(s)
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
      Code(s) | Verbatim(s) => {
        sb.write_char('`')
        sb.write_string(s)
        sb.write_char('`')
      }
      Link(target~, description~) =>
        match description {
          Some(d) => {
            sb.write_char('[')
            sb.write_string(d)
            sb.write_string("](")
            sb.write_string(target)
            sb.write_char(')')
          }
          None => {
            sb.write_char('<')
            sb.write_string(target)
            sb.write_char('>')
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
fn render_table_md(rows : Array[TableRow]) -> String {
  let sb = StringBuilder()
  let mut has_sep = false
  for r in rows {
    if r is Separator {
      has_sep = true
      break
    }
  }
  let mut first_data_emitted = false
  for r in rows {
    match r {
      Cells(cells) => {
        sb.write_char('|')
        for c in cells {
          sb.write_char(' ')
          sb.write_string(render_inlines_md(parse_inlines(c)))
          sb.write_string(" |")
        }
        sb.write_char('\n')
        if !first_data_emitted && !has_sep {
          sb.write_char('|')
          for _i = 0; _i < cells.length(); _i = _i + 1 {
            sb.write_string(" --- |")
          }
          sb.write_char('\n')
        }
        first_data_emitted = true
      }
      Separator => {
        // Infer column count from first Cells row
        let mut cols = 1
        for row2 in rows {
          if row2 is Cells(cs) {
            cols = cs.length()
            break
          }
        }
        sb.write_char('|')
        for _i = 0; _i < cols; _i = _i + 1 {
          sb.write_string(" --- |")
        }
        sb.write_char('\n')
      }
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
        sb.write_string("```")
        sb.write_string(language)
        sb.write_char('\n')
        sb.write_string(code)
        sb.write_string("\n```\n\n")
      }
      ExampleBlock(text) => {
        sb.write_string("```\n")
        sb.write_string(text)
        sb.write_string("\n```\n\n")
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
      sb.write_string(t)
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
