///|
fn escape_html(s : String) -> String {
  let sb = StringBuilder()
  for c in s {
    match c {
      '&' => sb.write_string("&amp;")
      '<' => sb.write_string("&lt;")
      '>' => sb.write_string("&gt;")
      '"' => sb.write_string("&quot;")
      '\'' => sb.write_string("&#39;")
      _ => sb.write_char(c)
    }
  }
  sb.to_string()
}

///|
/// Validates that a link target URL uses a safe scheme (http, https, mailto, file)
/// or is a safe relative path / fragment anchor. Rejects javascript:, vbscript:,
/// data:, and obfuscated control-character/mixed-case scheme payloads.
fn is_safe_url(raw : String) -> Bool {
  // Strip ASCII whitespace and control characters to defeat obfuscation like "java\tscript:"
  let cleaned = StringBuilder()
  for c in raw {
    let code = c.to_int()
    if code <= 0x20 || code == 0x7F {
      continue
    }
    cleaned.write_char(to_upper_char(c))
  }
  let norm = cleaned.to_string()
  if norm.length() == 0 {
    return false
  }
  let cs = chars_of(norm)
  // Relative fragments and paths without an explicit scheme before `/`, `?`, `#`
  if cs[0] == '#' || cs[0] == '/' || cs[0] == '.' {
    // Reject protocol-relative `//...`? Safe in http(s) contexts, allow single or relative path
    return true
  }
  let mut colon = -1
  for i = 0; i < cs.length(); i = i + 1 {
    let c = cs[i]
    if c == ':' {
      colon = i
      break
    }
    if c == '/' || c == '?' || c == '#' {
      return true
    }
  }
  if colon < 0 {
    return true
  }
  let scheme = slice_str(cs, 0, colon)
  scheme == "HTTP" ||
  scheme == "HTTPS" ||
  scheme == "MAILTO" ||
  scheme == "FILE"
}

///|
fn render_inlines_html(nodes : Array[Inline]) -> String {
  let sb = StringBuilder()
  for node in nodes {
    match node {
      Text(s) => sb.write_string(escape_html(s))
      Bold(xs) => {
        sb.write_string("<strong>")
        sb.write_string(render_inlines_html(xs))
        sb.write_string("</strong>")
      }
      Italic(xs) => {
        sb.write_string("<em>")
        sb.write_string(render_inlines_html(xs))
        sb.write_string("</em>")
      }
      Underline(xs) => {
        sb.write_string("<u>")
        sb.write_string(render_inlines_html(xs))
        sb.write_string("</u>")
      }
      Strike(xs) => {
        sb.write_string("<del>")
        sb.write_string(render_inlines_html(xs))
        sb.write_string("</del>")
      }
      Code(s) | Verbatim(s) => {
        sb.write_string("<code>")
        sb.write_string(escape_html(s))
        sb.write_string("</code>")
      }
      Link(target~, description~) => {
        let label = match description {
          Some(d) => d
          None => target
        }
        if is_safe_url(target) {
          sb.write_string("<a href=\"")
          sb.write_string(escape_html(trim_str(target)))
          sb.write_string("\">")
          sb.write_string(escape_html(label))
          sb.write_string("</a>")
        } else {
          sb.write_string("<span class=\"org-unsafe-link\">")
          sb.write_string(escape_html(label))
          sb.write_string("</span>")
        }
      }
      InlineTimestamp(ts) => {
        sb.write_string("<time class=\"org-timestamp\">")
        sb.write_string(escape_html(format_timestamp(ts)))
        sb.write_string("</time>")
      }
      FootnoteRef(label) => {
        sb.write_string("<sup><a href=\"#fn-")
        sb.write_string(escape_html(label))
        sb.write_string("\">[")
        sb.write_string(escape_html(label))
        sb.write_string("]</a></sup>")
      }
    }
  }
  sb.to_string()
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
          sb.write_string(render_inlines_html(parse_inlines(c)))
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
        sb.write_string(render_inlines_html(parse_inlines(c)))
        sb.write_string("</td>")
      }
      sb.write_string("</tr>\n")
    }
  }
  sb.write_string("</tbody>\n</table>\n")
}

///|
fn render_blocks_html(blocks : Array[Block], sb : StringBuilder) -> Unit {
  for blk in blocks {
    match blk {
      Paragraph(inlines) => {
        sb.write_string("<p>")
        sb.write_string(render_inlines_html(inlines))
        sb.write_string("</p>\n")
      }
      SrcBlock(language~, code~, ..) => {
        sb.write_string("<pre><code")
        if language.length() > 0 {
          sb.write_string(" class=\"language-")
          sb.write_string(escape_html(language))
          sb.write_char('"')
        }
        sb.write_char('>')
        sb.write_string(escape_html(code))
        sb.write_string("</code></pre>\n")
      }
      ExampleBlock(text) => {
        sb.write_string("<pre class=\"org-example\">")
        sb.write_string(escape_html(text))
        sb.write_string("</pre>\n")
      }
      QuoteBlock(inner) => {
        sb.write_string("<blockquote>\n")
        render_blocks_html(inner, sb)
        sb.write_string("</blockquote>\n")
      }
      List(ordered~, items~) => {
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
          sb.write_string(render_inlines_html(item.content))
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
        sb.write_string(escape_html(label))
        sb.write_string("\"><sup>")
        sb.write_string(escape_html(label))
        sb.write_string("</sup> ")
        sb.write_string(render_inlines_html(content))
        sb.write_string("</div>\n")
      }
      Keyword(..) | Comment(_) => ()
    }
  }
}

///|
fn render_heading_html(
  h : Heading,
  level_offset : Int32,
  sb : StringBuilder,
) -> Unit {
  let eff = h.level + level_offset
  let lvl = if eff > 6 { 6 } else { eff }
  sb.write_string("<section>\n<h")
  sb.write_string(lvl.to_string())
  sb.write_char('>')
  match h.todo {
    Some(kw) => {
      sb.write_string("<span class=\"org-todo\">")
      sb.write_string(escape_html(kw))
      sb.write_string("</span> ")
    }
    None => ()
  }
  sb.write_string(render_inlines_html(h.title))
  if h.tags.length() > 0 {
    sb.write_string(" <span class=\"org-tags\">:")
    for t in h.tags {
      sb.write_string(escape_html(t))
      sb.write_char(':')
    }
    sb.write_string("</span>")
  }
  sb.write_string("</h")
  sb.write_string(lvl.to_string())
  sb.write_string(">\n")
  render_blocks_html(h.body, sb)
  for child in h.children {
    render_heading_html(child, level_offset, sb)
  }
  sb.write_string("</section>\n")
}

///|
/// Renders an `OrgDocument` AST to semantic, XSS-safe HTML.
/// All text nodes are HTML-escaped and link targets are validated against a safe URL allowlist.
pub fn render_html(doc : OrgDocument) -> String {
  let sb = StringBuilder()
  sb.write_string("<article class=\"org-document\">\n")
  let mut offset = 0
  match doc.title {
    Some(t) => {
      sb.write_string("<h1>")
      sb.write_string(escape_html(t))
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
