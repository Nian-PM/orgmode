///|
fn escape_org_link_target(target : String) -> String {
  let sb = StringBuilder()
  for c in target {
    if c == '[' || c == ']' || c == '\\' {
      sb.write_char('\\')
    }
    sb.write_char(c)
  }
  sb.to_string()
}

///|
fn render_inlines_org(nodes : Array[Inline]) -> String {
  let sb = StringBuilder()
  for node in nodes {
    match node {
      Text(s) => sb.write_string(s)
      Bold(xs) => {
        sb.write_char('*')
        sb.write_string(render_inlines_org(xs))
        sb.write_char('*')
      }
      Italic(xs) => {
        sb.write_char('/')
        sb.write_string(render_inlines_org(xs))
        sb.write_char('/')
      }
      Underline(xs) => {
        sb.write_char('_')
        sb.write_string(render_inlines_org(xs))
        sb.write_char('_')
      }
      Strike(xs) => {
        sb.write_char('+')
        sb.write_string(render_inlines_org(xs))
        sb.write_char('+')
      }
      Code(s) => {
        sb.write_char('~')
        sb.write_string(s)
        sb.write_char('~')
      }
      Verbatim(s) => {
        sb.write_char('=')
        sb.write_string(s)
        sb.write_char('=')
      }
      Link(target~, description~) => {
        sb.write_string("[[")
        sb.write_string(escape_org_link_target(target))
        match description {
          Some(d) => {
            sb.write_string("][")
            sb.write_string(d)
            sb.write_string("]]")
          }
          None => sb.write_string("]]")
        }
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

///|
fn render_blocks_org(blocks : Array[Block], sb : StringBuilder) -> Unit {
  for blk in blocks {
    match blk {
      Paragraph(inlines) => {
        sb.write_string(render_inlines_org(inlines))
        sb.write_string("\n\n")
      }
      SrcBlock(language~, args~, code~) => {
        sb.write_string("#+BEGIN_SRC")
        if language.length() > 0 {
          sb.write_char(' ')
          sb.write_string(language)
        }
        if args.length() > 0 {
          sb.write_char(' ')
          sb.write_string(args)
        }
        sb.write_char('\n')
        sb.write_string(code)
        sb.write_string("\n#+END_SRC\n\n")
      }
      ExampleBlock(text) => {
        sb.write_string("#+BEGIN_EXAMPLE\n")
        sb.write_string(text)
        sb.write_string("\n#+END_EXAMPLE\n\n")
      }
      QuoteBlock(inner) => {
        sb.write_string("#+BEGIN_QUOTE\n")
        render_blocks_org(inner, sb)
        sb.write_string("#+END_QUOTE\n\n")
      }
      List(ordered=_, items~) => {
        for item in items {
          // Preserve original bullet (`-`, `+`, `1.`, `3)`, etc.) for lossless round-trip
          sb.write_string(item.bullet)
          sb.write_char(' ')
          match item.checkbox {
            Some(Checked) => sb.write_string("[X] ")
            Some(Unchecked) => sb.write_string("[ ] ")
            Some(Partial) => sb.write_string("[-] ")
            None => ()
          }
          sb.write_string(render_inlines_org(item.content))
          sb.write_char('\n')
        }
        sb.write_char('\n')
      }
      Table(rows) => {
        let mut max_cols = 1
        for r in rows {
          if r is Cells(cells) && cells.length() > max_cols {
            max_cols = cells.length()
          }
        }
        for r in rows {
          match r {
            Cells(cells) => {
              sb.write_char('|')
              for c in cells {
                sb.write_char(' ')
                sb.write_string(c)
                sb.write_string(" |")
              }
              sb.write_char('\n')
            }
            Separator => {
              sb.write_char('|')
              for col = 0; col < max_cols; col = col + 1 {
                if col > 0 {
                  sb.write_char('+')
                }
                sb.write_string("---")
              }
              sb.write_string("|\n")
            }
          }
        }
        sb.write_char('\n')
      }
      HorizontalRule => sb.write_string("-----\n\n")
      Keyword(key~, value~) => {
        sb.write_string("#+")
        sb.write_string(key)
        sb.write_string(": ")
        sb.write_string(value)
        sb.write_char('\n')
      }
      Comment(text) => {
        sb.write_string("# ")
        sb.write_string(text)
        sb.write_char('\n')
      }
      FootnoteDef(label~, content~) => {
        sb.write_string("[fn:")
        sb.write_string(label)
        sb.write_string("] ")
        sb.write_string(render_inlines_org(content))
        sb.write_string("\n\n")
      }
    }
  }
}

///|
fn render_heading_org(h : Heading, sb : StringBuilder) -> Unit {
  for _i = 0; _i < h.level; _i = _i + 1 {
    sb.write_char('*')
  }
  sb.write_char(' ')
  match h.todo {
    Some(kw) => {
      sb.write_string(kw)
      sb.write_char(' ')
    }
    None => ()
  }
  match h.priority {
    Some(A) => sb.write_string("[#A] ")
    Some(B) => sb.write_string("[#B] ")
    Some(C) => sb.write_string("[#C] ")
    None => ()
  }
  sb.write_string(render_inlines_org(h.title))
  if h.tags.length() > 0 {
    sb.write_string(" :")
    for t in h.tags {
      sb.write_string(t)
      sb.write_char(':')
    }
  }
  sb.write_char('\n')
  match h.planning {
    Some(p) => {
      sb.write_string(format_planning(p))
      sb.write_char('\n')
    }
    None => ()
  }
  if h.properties.length() > 0 {
    sb.write_string(":PROPERTIES:\n")
    for pair in h.properties {
      sb.write_char(':')
      sb.write_string(pair.0)
      sb.write_string(": ")
      sb.write_string(pair.1)
      sb.write_char('\n')
    }
    sb.write_string(":END:\n")
  }
  if h.body.length() > 0 {
    sb.write_char('\n')
    render_blocks_org(h.body, sb)
  }
  for child in h.children {
    render_heading_org(child, sb)
  }
}

///|
/// Formats an `OrgDocument` AST back into canonical Org-mode text.
pub fn format_org(doc : OrgDocument) -> String {
  let sb = StringBuilder()
  for pair in doc.keywords {
    sb.write_string("#+")
    sb.write_string(pair.0)
    sb.write_string(": ")
    sb.write_string(pair.1)
    sb.write_char('\n')
  }
  if doc.keywords.length() > 0 {
    sb.write_char('\n')
  }
  render_blocks_org(doc.preamble, sb)
  for h in doc.headings {
    render_heading_org(h, sb)
  }
  sb.to_string()
}
