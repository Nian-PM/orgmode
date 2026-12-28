///|
fn escape_org_link_target(target : String) -> String {
  let mut needs = false
  for i = 0; i < target.length(); i = i + 1 {
    let cu = cu_at(target, i)
    if cu == 91 || cu == 93 || cu == 92 {
      needs = true
      break
    }
  }
  if !needs {
    return target
  }
  let sb = StringBuilder()
  let mut i = 0
  let n = target.length()
  while i < n {
    let (cp, w) = decode_utf16_at(target, i, n)
    if cp == 91 || cp == 93 || cp == 92 {
      sb.write_char('\\')
    }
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
fn write_indent(sb : StringBuilder, spaces : Int32) -> Unit {
  for _i = 0; _i < spaces; _i = _i + 1 {
    sb.write_char(' ')
  }
}

///|
fn render_list_org(
  items : Array[ListItem],
  depth : Int32,
  sb : StringBuilder,
) -> Unit {
  for item in items {
    write_indent(sb, depth * 2)
    sb.write_string(item.bullet)
    sb.write_char(' ')
    match item.checkbox {
      Some(Checked) => sb.write_string("[X] ")
      Some(Unchecked) => sb.write_string("[ ] ")
      Some(Partial) => sb.write_string("[-] ")
      None => ()
    }
    match item.term {
      Some(t) => {
        sb.write_string(render_inlines_org(t))
        sb.write_string(" :: ")
      }
      None => ()
    }
    sb.write_string(render_inlines_org(item.content))
    sb.write_char('\n')
    for ch in item.children {
      match ch {
        List(items=sub_items, ..) => render_list_org(sub_items, depth + 1, sb)
        _ => render_blocks_org([ch], sb)
      }
    }
  }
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
        if code.length() > 0 {
          sb.write_string(code)
          sb.write_char('\n')
        }
        sb.write_string("#+END_SRC\n\n")
      }
      ExampleBlock(text) => {
        sb.write_string("#+BEGIN_EXAMPLE\n")
        if text.length() > 0 {
          sb.write_string(text)
          sb.write_char('\n')
        }
        sb.write_string("#+END_EXAMPLE\n\n")
      }
      QuoteBlock(inner) => {
        sb.write_string("#+BEGIN_QUOTE\n")
        render_blocks_org(inner, sb)
        sb.write_string("#+END_QUOTE\n\n")
      }
      VerseBlock(text) => {
        sb.write_string("#+BEGIN_VERSE\n")
        if text.length() > 0 {
          sb.write_string(text)
          sb.write_char('\n')
        }
        sb.write_string("#+END_VERSE\n\n")
      }
      SpecialBlock(name~, children~) => {
        sb.write_string("#+BEGIN_")
        sb.write_string(name)
        sb.write_char('\n')
        render_blocks_org(children, sb)
        sb.write_string("#+END_")
        sb.write_string(name)
        sb.write_string("\n\n")
      }
      List(ordered=_, items~) => {
        render_list_org(items, 0, sb)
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
            Separator =>
              if max_cols > 32 {
                sb.write_string("|---|\n")
              } else {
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
      CommentBlock(text) => {
        sb.write_string("#+BEGIN_COMMENT\n")
        if text.length() > 0 {
          sb.write_string(text)
          sb.write_char('\n')
        }
        sb.write_string("#+END_COMMENT\n\n")
      }
      ExportBlock(backend~, content~) => {
        sb.write_string("#+BEGIN_EXPORT")
        if backend.length() > 0 {
          sb.write_char(' ')
          sb.write_string(backend)
        }
        sb.write_char('\n')
        if content.length() > 0 {
          sb.write_string(content)
          sb.write_char('\n')
        }
        sb.write_string("#+END_EXPORT\n\n")
      }
      PropertyDrawer(props) => {
        sb.write_string(":PROPERTIES:\n")
        for pair in props {
          sb.write_char(':')
          sb.write_string(pair.0)
          sb.write_string(": ")
          sb.write_string(pair.1)
          sb.write_char('\n')
        }
        sb.write_string(":END:\n")
      }
      Drawer(name~, content~) => {
        sb.write_char(':')
        sb.write_string(name)
        sb.write_string(":\n")
        if content.length() > 0 {
          sb.write_string(content)
          sb.write_char('\n')
        }
        sb.write_string(":END:\n\n")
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
fn block_starts_like_planning(blk : Block) -> Bool {
  match blk {
    Paragraph(inlines) => {
      let r = render_inlines_org(inlines)
      let sp = trim_span(r, 0, r.length())
      starts_like_planning_span(r, sp.start, sp.end)
    }
    _ => false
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
    let keep_adjacent = h.planning is None &&
      h.properties.length() == 0 &&
      block_starts_like_planning(h.body[0])
    if !keep_adjacent {
      sb.write_char('\n')
    }
    render_blocks_org(h.body, sb)
  }
  for child in h.children {
    render_heading_org(child, sb)
  }
}

///|
/// Formats an `OrgDocument` AST back into canonical, idempotent Org-mode text.
pub fn format_org(doc : OrgDocument) -> String {
  let sb = StringBuilder()
  let mut prefix_end = 0
  for i = 0; i < doc.preamble.length(); i = i + 1 {
    match doc.preamble[i] {
      Comment(_) => continue
      PropertyDrawer(_) => {
        prefix_end = i + 1
        break
      }
      _ => break
    }
  }
  if prefix_end > 0 {
    let leading : Array[Block] = []
    for i = 0; i < prefix_end; i = i + 1 {
      leading.push(doc.preamble[i])
    }
    render_blocks_org(leading, sb)
  }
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
  if prefix_end == 0 {
    render_blocks_org(doc.preamble, sb)
  } else if prefix_end < doc.preamble.length() {
    let rest : Array[Block] = []
    for i = prefix_end; i < doc.preamble.length(); i = i + 1 {
      rest.push(doc.preamble[i])
    }
    render_blocks_org(rest, sb)
  }
  for h in doc.headings {
    render_heading_org(h, sb)
  }
  sb.to_string()
}
