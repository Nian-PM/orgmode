///|
fn write_escaped_html(sb : StringBuilder, s : String) -> Unit {
  let n = s.length()
  let mut run = 0
  for i = 0; i < n; i = i + 1 {
    let esc = match cu_at(s, i) {
      38 => Some("&amp;")
      60 => Some("&lt;")
      62 => Some("&gt;")
      34 => Some("&quot;")
      39 => Some("&#39;")
      _ => None
    }
    match esc {
      Some(ent) => {
        if i > run {
          sb.write_string(slice_range(s, run, i))
        }
        sb.write_string(ent)
        run = i + 1
      }
      None => ()
    }
  }
  if n > run {
    sb.write_string(slice_range(s, run, n))
  }
}

///|
/// Extracts a safe Org-roam `id:` value (returns `None` for other schemes or control chars).
fn extract_org_id_target(raw : String) -> String? {
  let t = trim_str(raw)
  let len = t.length()
  if !starts_with_ci(t, 0, len, "ID:") {
    return None
  }
  let val = trim_str(slice_range(t, 3, len))
  if val.length() == 0 {
    return None
  }
  for i = 0; i < val.length(); i = i + 1 {
    let cu = cu_at(val, i)
    if cu <= 0x20 || cu == 0x7F {
      return None
    }
  }
  Some(val)
}

///|
fn to_lower_ascii_str(s : String) -> String {
  let sb = StringBuilder()
  let n = s.length()
  let mut i = 0
  while i < n {
    let (cp, w) = decode_utf16_at(s, i, n)
    if cp >= 65 && cp <= 90 {
      sb.write_char((cp + 32).unsafe_to_char())
    } else if cp >= 0xD800 && cp <= 0xDFFF {
      sb.write_char('\u{FFFD}')
    } else {
      sb.write_char(cp.unsafe_to_char())
    }
    i = i + w
  }
  sb.to_string()
}

///|
/// Validates a link URL against a strict safe-scheme allowlist (`http`, `https`,
/// `mailto`, `file`, or relative path/fragment), stripping control chars and
/// whitespace to defeat scheme obfuscation like `java\tscript:`.
fn is_safe_url(raw : String) -> Bool {
  let sb = StringBuilder()
  let n = raw.length()
  let mut i = 0
  while i < n {
    let cu = cu_at(raw, i)
    if cu <= 0x20 || cu == 0x7F {
      i = i + 1
      continue
    }
    let (cp, w) = decode_utf16_at(raw, i, n)
    if cp >= 97 && cp <= 122 {
      sb.write_char((cp - 32).unsafe_to_char())
    } else if cp >= 0xD800 && cp <= 0xDFFF {
      sb.write_char('\u{FFFD}')
    } else {
      sb.write_char(cp.unsafe_to_char())
    }
    i = i + w
  }
  let norm = sb.to_string()
  let nlen = norm.length()
  if nlen == 0 {
    return false
  }
  let c0 = cu_at(norm, 0)
  if c0 == 35 || c0 == 47 || c0 == 46 {
    return true
  }
  let mut colon = -1
  for k = 0; k < nlen; k = k + 1 {
    let c = cu_at(norm, k)
    if c == 58 {
      colon = k
      break
    }
    if c == 47 || c == 63 || c == 35 {
      return true
    }
  }
  if colon < 0 {
    return true
  }
  eq_ascii_ci(norm, 0, colon, "HTTP") ||
  eq_ascii_ci(norm, 0, colon, "HTTPS") ||
  eq_ascii_ci(norm, 0, colon, "MAILTO") ||
  eq_ascii_ci(norm, 0, colon, "FILE")
}

///|
fn render_inlines_html(nodes : Array[Inline], sb : StringBuilder) -> Unit {
  for node in nodes {
    match node {
      Text(s) => write_escaped_html(sb, s)
      Bold(xs) => {
        sb.write_string("<strong>")
        render_inlines_html(xs, sb)
        sb.write_string("</strong>")
      }
      Italic(xs) => {
        sb.write_string("<em>")
        render_inlines_html(xs, sb)
        sb.write_string("</em>")
      }
      Underline(xs) => {
        sb.write_string("<u>")
        render_inlines_html(xs, sb)
        sb.write_string("</u>")
      }
      Strike(xs) => {
        sb.write_string("<del>")
        render_inlines_html(xs, sb)
        sb.write_string("</del>")
      }
      Code(s) | Verbatim(s) => {
        sb.write_string("<code>")
        write_escaped_html(sb, s)
        sb.write_string("</code>")
      }
      Link(target~, description~) => {
        let label = match description {
          Some(d) => d
          None => target
        }
        match extract_org_id_target(target) {
          Some(id_val) => {
            sb.write_string("<a href=\"#org-id-")
            write_escaped_html(sb, id_val)
            sb.write_string("\" class=\"org-id-link\">")
            write_escaped_html(sb, label)
            sb.write_string("</a>")
          }
          None =>
            if is_safe_url(target) {
              sb.write_string("<a href=\"")
              write_escaped_html(sb, trim_str(target))
              sb.write_string("\">")
              write_escaped_html(sb, label)
              sb.write_string("</a>")
            } else {
              sb.write_string("<span class=\"org-unsafe-link\">")
              write_escaped_html(sb, label)
              sb.write_string("</span>")
            }
        }
      }
      InlineTimestamp(ts) => {
        sb.write_string("<time class=\"org-timestamp\">")
        write_escaped_html(sb, format_timestamp(ts))
        sb.write_string("</time>")
      }
      FootnoteRef(label) => {
        sb.write_string("<sup><a href=\"#fn-")
        write_escaped_html(sb, label)
        sb.write_string("\">[")
        write_escaped_html(sb, label)
        sb.write_string("]</a></sup>")
      }
    }
  }
}

///|
fn render_table_html(rows : Array[TableRow], sb : StringBuilder) -> Unit {
  sb.write_string("<table>\n")
  let mut sep_idx = -1
  for i = 0; i < rows.length(); i = i + 1 {
    if rows[i] is Separator {
      sep_idx = i
      break
    }
  }
  if sep_idx > 0 {
    sb.write_string("<thead>\n")
    for i = 0; i < sep_idx; i = i + 1 {
      if rows[i] is Cells(cells) {
        sb.write_string("<tr>")
        for c in cells {
          sb.write_string("<th>")
          render_inlines_html(parse_inlines(c), sb)
          sb.write_string("</th>")
        }
        sb.write_string("</tr>\n")
      }
    }
    sb.write_string("</thead>\n")
  }
  sb.write_string("<tbody>\n")
  let body_start = if sep_idx > 0 { sep_idx + 1 } else { 0 }
  for i = body_start; i < rows.length(); i = i + 1 {
    if rows[i] is Cells(cells) {
      sb.write_string("<tr>")
      for c in cells {
        sb.write_string("<td>")
        render_inlines_html(parse_inlines(c), sb)
        sb.write_string("</td>")
      }
      sb.write_string("</tr>\n")
    }
  }
  sb.write_string("</tbody>\n</table>\n")
}

///|
fn render_verse_html(text : String, sb : StringBuilder) -> Unit {
  sb.write_string("<blockquote class=\"org-verse\">")
  let n = text.length()
  let mut start = 0
  for i = 0; i <= n; i = i + 1 {
    if i == n || cu_at(text, i) == 10 {
      if start > 0 {
        sb.write_string("<br />\n")
      }
      let end = if i > start && cu_at(text, i - 1) == 13 { i - 1 } else { i }
      render_inlines_html(parse_inlines(slice_range(text, start, end)), sb)
      start = i + 1
    }
  }
  sb.write_string("</blockquote>\n")
}

///|
fn list_is_description(items : Array[ListItem]) -> Bool {
  for item in items {
    if item.term is Some(_) {
      return true
    }
  }
  false
}

///|
fn render_blocks_html(blocks : Array[Block], sb : StringBuilder) -> Unit {
  for blk in blocks {
    match blk {
      Paragraph(inlines) => {
        sb.write_string("<p>")
        render_inlines_html(inlines, sb)
        sb.write_string("</p>\n")
      }
      SrcBlock(language~, code~, ..) => {
        sb.write_string("<pre><code")
        if language.length() > 0 {
          sb.write_string(" class=\"language-")
          write_escaped_html(sb, language)
          sb.write_char('"')
        }
        sb.write_char('>')
        write_escaped_html(sb, code)
        sb.write_string("</code></pre>\n")
      }
      ExampleBlock(text) => {
        sb.write_string("<pre class=\"org-example\">")
        write_escaped_html(sb, text)
        sb.write_string("</pre>\n")
      }
      QuoteBlock(inner) => {
        sb.write_string("<blockquote>\n")
        render_blocks_html(inner, sb)
        sb.write_string("</blockquote>\n")
      }
      VerseBlock(text) => render_verse_html(text, sb)
      SpecialBlock(name~, children~) => {
        sb.write_string("<div class=\"org-special-block org-")
        write_escaped_html(sb, to_lower_ascii_str(name))
        sb.write_string("\">\n")
        render_blocks_html(children, sb)
        sb.write_string("</div>\n")
      }
      List(ordered~, items~) =>
        if !ordered && list_is_description(items) {
          sb.write_string("<dl>\n")
          for item in items {
            match item.term {
              Some(t) => {
                sb.write_string("<dt>")
                render_inlines_html(t, sb)
                sb.write_string("</dt>\n")
              }
              None => sb.write_string("<dt></dt>\n")
            }
            sb.write_string("<dd>")
            render_inlines_html(item.content, sb)
            if item.children.length() > 0 {
              sb.write_char('\n')
              render_blocks_html(item.children, sb)
            }
            sb.write_string("</dd>\n")
          }
          sb.write_string("</dl>\n")
        } else {
          let tag = if ordered { "ol" } else { "ul" }
          sb.write_char('<')
          sb.write_string(tag)
          sb.write_string(">\n")
          for item in items {
            sb.write_string("<li>")
            match item.checkbox {
              Some(Checked) =>
                sb.write_string("<input type=\"checkbox\" checked disabled /> ")
              Some(Unchecked) | Some(Partial) =>
                sb.write_string("<input type=\"checkbox\" disabled /> ")
              None => ()
            }
            render_inlines_html(item.content, sb)
            if item.children.length() > 0 {
              sb.write_char('\n')
              render_blocks_html(item.children, sb)
            }
            sb.write_string("</li>\n")
          }
          sb.write_string("</")
          sb.write_string(tag)
          sb.write_string(">\n")
        }
      Table(rows) => render_table_html(rows, sb)
      HorizontalRule => sb.write_string("<hr />\n")
      FootnoteDef(label~, content~) => {
        sb.write_string("<div class=\"org-footnote\" id=\"fn-")
        write_escaped_html(sb, label)
        sb.write_string("\"><sup>")
        write_escaped_html(sb, label)
        sb.write_string("</sup> ")
        render_inlines_html(content, sb)
        sb.write_string("</div>\n")
      }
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
fn render_heading_html(
  h : Heading,
  level_offset : Int32,
  sb : StringBuilder,
) -> Unit {
  if is_comment_heading(h) {
    return
  }
  let eff = h.level + level_offset
  let lvl = if eff > 6 { 6 } else { eff }
  let mut extra_id_anchor : String? = None
  sb.write_string("<section")
  match get_property(h, "CUSTOM_ID") {
    Some(cid) if cid.length() > 0 => {
      sb.write_string(" id=\"")
      write_escaped_html(sb, cid)
      sb.write_char('"')
      match get_property(h, "ID") {
        Some(id_val) if id_val.length() > 0 => extra_id_anchor = Some(id_val)
        _ => ()
      }
    }
    _ =>
      match get_property(h, "ID") {
        Some(id_val) if id_val.length() > 0 => {
          sb.write_string(" id=\"org-id-")
          write_escaped_html(sb, id_val)
          sb.write_char('"')
        }
        _ => ()
      }
  }
  sb.write_string(">\n")
  match extra_id_anchor {
    Some(id_val) => {
      sb.write_string("<span id=\"org-id-")
      write_escaped_html(sb, id_val)
      sb.write_string("\" class=\"org-id-anchor\"></span>\n")
    }
    None => ()
  }
  sb.write_string("<h")
  sb.write_string(lvl.to_string())
  sb.write_char('>')
  match h.todo {
    Some(kw) => {
      sb.write_string("<span class=\"org-todo\">")
      write_escaped_html(sb, kw)
      sb.write_string("</span> ")
    }
    None => ()
  }
  render_inlines_html(h.title, sb)
  if h.tags.length() > 0 {
    sb.write_string(" <span class=\"org-tags\">:")
    for t in h.tags {
      write_escaped_html(sb, t)
      sb.write_char(':')
    }
    sb.write_string("</span>")
  }
  sb.write_string("</h")
  sb.write_string(lvl.to_string())
  sb.write_string(">\n")
  // Emacs Org-mode / Pandoc default: :ARCHIVE: keeps headline stub, omits body & children
  if !h.tags.contains("ARCHIVE") {
    render_blocks_html(h.body, sb)
    for child in h.children {
      render_heading_html(child, level_offset, sb)
    }
  }
  sb.write_string("</section>\n")
}

///|
/// Renders an `OrgDocument` AST to semantic, XSS-safe HTML.
pub fn render_html(doc : OrgDocument) -> String {
  let sb = StringBuilder()
  sb.write_string("<article class=\"org-document\">\n")
  let mut offset = 0
  match doc.title {
    Some(t) => {
      sb.write_string("<h1>")
      write_escaped_html(sb, t)
      sb.write_string("</h1>\n")
      offset = 1
    }
    None => ()
  }
  render_blocks_html(doc.preamble, sb)
  for h in doc.headings {
    render_heading_html(h, offset, sb)
  }
  sb.write_string("</article>\n")
  sb.to_string()
}
