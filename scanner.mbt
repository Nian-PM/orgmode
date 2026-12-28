///|
/// Maximum nesting depth for `#+BEGIN_QUOTE` / special blocks.
const MAX_QUOTE_DEPTH : Int32 = 32

///|
/// Maximum nesting depth for indented Org lists.
const MAX_LIST_DEPTH : Int32 = 16

///|
priv enum FrameKind {
  QuoteFrameKind
  SpecialFrameKind(String)
}

///|
priv struct BlockFrame {
  kind : FrameKind
  open_line : Int32
  open_span : Span
  affiliated : Array[AffiliatedKw]
  children : Array[CstElement]
}

///|
priv struct RawSection {
  index : Int32
  line_idx : Int32
  headline_span : Span
  headline_full_span : Span
  planning_full_span : Span?
  planning_span : Span?
  planning_slots : Array[PlanningSlot]
  planning : Planning?
  invalid_planning_line : Int32?
  prop_drawer_full_span : Span?
  prop_span : Span?
  prop_slots : Array[PropSlot]
  body : Array[CstElement]
  clocks : Array[ClockRecord]
  has_logbook : Bool
  end_line_excl : Int32
}

///|
priv struct ScanCtx {
  buf : SourceBuf
  s : String
  lines : LineIndex
  n : Int32
  last_end_line : Int32
  wf : WorkflowBuilder
  diags : Array[Diagnostic]
  links : Array[OrgLink]
  file_tags : Array[String]
  file_tag_set : Map[String, Bool]
  filetag_lines : Array[(String, Int32)]
  mut file_properties : Array[PropSlot]
  mut file_props_start : Int32
  mut has_file_props : Bool
  mut file_props_allowed : Bool
  preamble : Array[CstElement]
  raw_sections : Array[RawSection]
  frame_stack : Array[BlockFrame]
  mut quote_depth : Int32
  pending_aff : Array[AffiliatedKw]
  mut cur_body : Array[CstElement]
  mut sec_idx : Int32?
  mut sec_line : Int32
  mut sec_hsp : Span
  mut sec_hfsp : Span
  mut sec_plan_fsp : Span?
  mut sec_plan_sp : Span?
  mut sec_plan_slots : Array[PlanningSlot]
  mut sec_plan : Planning?
  mut sec_invalid_plan_line : Int32?
  mut sec_prop_fsp : Span?
  mut sec_prop_sp : Span?
  mut sec_prop_slots : Array[PropSlot]
  mut sec_clocks : Array[ClockRecord]
  mut sec_has_logbook : Bool
  mut excess_quotes : Int32
  excess_quote_lines : Array[Int32]
  mut prop_fail_until : Int32
  mut drawer_fail_until : Int32
  heading_lines : Array[Int32]
  verb_end_lines : Map[String, Array[Int32]]
  end_lines : Map[String, Array[Int32]]
  mut i : Int32
}

///|
fn parse_end_directive_name(s : String, lo : Int32, hi : Int32) -> String? {
  if !starts_with_ci(s, lo, hi, "#+END_") {
    return None
  }
  let nstart = lo + 6
  if hi <= nstart {
    return None
  }
  for j = nstart; j < hi; j = j + 1 {
    let cu = cu_at(s, j)
    if !(is_ascii_alnum_cu(cu) || cu == 95 || cu == 45) {
      return None
    }
  }
  Some(to_upper_range(s, nstart, hi))
}

///|
fn push_line_idx(
  m : Map[String, Array[Int32]],
  key : String,
  ln : Int32,
) -> Unit {
  match m.get(key) {
    Some(arr) => arr.push(ln)
    None => m.set(key, [ln])
  }
}

///|
fn next_line_ge(arr_opt : Array[Int32]?, target : Int32) -> Int32? {
  match arr_opt {
    None => None
    Some(arr) => {
      let mut lo = 0
      let mut hi = arr.length()
      while lo < hi {
        let mid = lo + (hi - lo) / 2
        if arr[mid] < target {
          lo = mid + 1
        } else {
          hi = mid
        }
      }
      if lo < arr.length() {
        Some(arr[lo])
      } else {
        None
      }
    }
  }
}

///|
fn is_builtin_verb_key(key : String) -> Bool {
  key == "SRC" ||
  key == "EXAMPLE" ||
  key == "COMMENT" ||
  key == "VERSE" ||
  key == "EXPORT"
}

///|
/// Single O(n) pre-pass indexing heading lines, raw verbatim end lines, and
/// unshielded `#+END_<NAME>` lines (verbatim bodies skipped identically to scanning).
fn build_block_index(
  s : String,
  lines : LineIndex,
) -> (Array[Int32], Map[String, Array[Int32]], Map[String, Array[Int32]]) {
  let n = lines.line_count()
  let heading_lines : Array[Int32] = []
  let verb_end_lines : Map[String, Array[Int32]] = Map([])
  for k = 0; k < n; k = k + 1 {
    let lo = lines.line_starts[k]
    let hi = lines.line_ends[k]
    if heading_star_level(s, lo, hi) > 0 {
      heading_lines.push(k)
    } else {
      let sp = trim_span(s, lo, hi)
      match parse_end_directive_name(s, sp.start, sp.end) {
        Some(name) if is_builtin_verb_key(name) =>
          push_line_idx(verb_end_lines, name, k)
        _ => ()
      }
    }
  }
  let end_lines : Map[String, Array[Int32]] = Map([])
  let mut k = 0
  while k < n {
    let lo = lines.line_starts[k]
    let hi = lines.line_ends[k]
    let sp = trim_span(s, lo, hi)
    match parse_verbatim_opener(s, sp.start, sp.end) {
      Some((_, end_key, _, _)) => {
        match next_line_ge(verb_end_lines.get(end_key), k + 1) {
          Some(el) => k = el + 1
          None =>
            k = match next_line_ge(Some(heading_lines), k + 1) {
              Some(hl) => hl
              None => n
            }
        }
        continue
      }
      None => ()
    }
    match parse_end_directive_name(s, sp.start, sp.end) {
      Some(name) => push_line_idx(end_lines, name, k)
      None => ()
    }
    k = k + 1
  }
  (heading_lines, verb_end_lines, end_lines)
}

///|
fn make_diag(
  severity : DiagnosticSeverity,
  code : DiagnosticCode,
  message : String,
  span : Span,
  line : Int32,
) -> Diagnostic {
  Diagnostic::{ severity, code, message, span, line, }
}

///|
fn make_elem(
  full_span : Span,
  affiliated : Array[AffiliatedKw],
  kind : CstElementKind,
) -> CstElement {
  CstElement::{ full_span, affiliated, kind, }
}

///|
fn elem_start_with_aff(aff : Array[AffiliatedKw], fallback : Int32) -> Int32 {
  if aff.length() > 0 {
    aff[0].full_span.start
  } else {
    fallback
  }
}

///|
fn find_last_end_line(s : String, lines : LineIndex) -> Int32 {
  let mut last = -1
  for i = 0; i < lines.line_count(); i = i + 1 {
    let sp = trim_span(s, lines.line_starts[i], lines.line_ends[i])
    if eq_ascii_ci(s, sp.start, sp.end, ":END:") {
      last = i
    }
  }
  last
}

///|
fn starts_like_planning_span(s : String, lo : Int32, hi : Int32) -> Bool {
  starts_with_ci(s, lo, hi, "SCHEDULED:") ||
  starts_with_ci(s, lo, hi, "DEADLINE:") ||
  starts_with_ci(s, lo, hi, "CLOSED:")
}

///|
fn is_block_starter_line(s : String, lo : Int32, hi : Int32) -> Bool {
  let sp = trim_span(s, lo, hi)
  sp.start == sp.end ||
  is_verbatim_opener(s, sp.start, sp.end) ||
  match_directive_span(s, sp.start, sp.end, "#+BEGIN_QUOTE") is Some(_) ||
  parse_keyword_span(s, sp.start, sp.end) is Some(_) ||
  is_comment_line_span(s, sp.start, sp.end) ||
  is_hr_span(s, sp.start, sp.end) ||
  parse_table_row_with_spans(s, sp.start, sp.end) is Some(_) ||
  parse_list_item_header_span(s, sp.start, sp.end) is Some(_) ||
  parse_footnote_def_span(s, sp.start, sp.end) is Some(_) ||
  is_clock_line_span(s, sp.start, sp.end)
}

///|
fn parse_src_header_span(
  s : String,
  lo : Int32,
  hi : Int32,
) -> (String, String) {
  let sp = trim_span(s, lo, hi)
  let toks = split_ws_spans(s, sp.start, sp.end)
  if toks.length() == 0 {
    return ("", "")
  }
  let lang = slice_range(s, toks[0].start, toks[0].end)
  if toks.length() == 1 {
    return (lang, "")
  }
  let sb = StringBuilder()
  for k = 1; k < toks.length(); k = k + 1 {
    if k > 1 {
      sb.write_char(' ')
    }
    sb.write_string(slice_range(s, toks[k].start, toks[k].end))
  }
  (lang, sb.to_string())
}

///|
fn ScanCtx::new(source : String) -> ScanCtx {
  let buf = build_source_buf(source)
  let preamble : Array[CstElement] = []
  let (heading_lines, verb_end_lines, end_lines) = build_block_index(
    buf.source,
    buf.lines,
  )
  ScanCtx::{
    buf,
    s: buf.source,
    lines: buf.lines,
    n: buf.lines.line_count(),
    last_end_line: find_last_end_line(buf.source, buf.lines),
    wf: WorkflowBuilder::new(),
    diags: [],
    links: [],
    file_tags: [],
    file_tag_set: Map([]),
    filetag_lines: [],
    file_properties: [],
    file_props_start: -1,
    has_file_props: false,
    file_props_allowed: true,
    preamble,
    raw_sections: [],
    frame_stack: [],
    quote_depth: 0,
    pending_aff: [],
    cur_body: preamble,
    sec_idx: None,
    sec_line: 0,
    sec_hsp: Span::{ start: 0, end: 0, },
    sec_hfsp: Span::{ start: 0, end: 0, },
    sec_plan_fsp: None,
    sec_plan_sp: None,
    sec_plan_slots: [],
    sec_plan: None,
    sec_invalid_plan_line: None,
    sec_prop_fsp: None,
    sec_prop_sp: None,
    sec_prop_slots: [],
    sec_clocks: [],
    sec_has_logbook: false,
    excess_quotes: 0,
    excess_quote_lines: [],
    prop_fail_until: -1,
    drawer_fail_until: -1,
    heading_lines,
    verb_end_lines,
    end_lines,
    i: 0,
  }
}

///|
fn ScanCtx::next_heading_line(self : ScanCtx, from_line : Int32) -> Int32 {
  match next_line_ge(Some(self.heading_lines), from_line) {
    Some(hl) => hl
    None => self.n
  }
}

///|
fn ScanCtx::flush_affiliated(self : ScanCtx) -> Unit {
  for ak in self.pending_aff {
    self.cur_body.push(
      make_elem(ak.full_span, [], Keyword(key=ak.key, value=ak.value)),
    )
  }
  self.pending_aff.clear()
}

///|
fn ScanCtx::take_affiliated(self : ScanCtx) -> Array[AffiliatedKw] {
  if self.pending_aff.length() == 0 {
    return []
  }
  let out : Array[AffiliatedKw] = []
  for ak in self.pending_aff {
    out.push(ak)
  }
  self.pending_aff.clear()
  out
}

///|
fn ScanCtx::emit_malformed_prop(
  self : ScanCtx,
  line_idx : Int32,
  next_or_fail : Int32,
  span : Span,
) -> Unit {
  let msg = if line_idx >= self.last_end_line {
    "Malformed :PROPERTIES: drawer: missing :END:"
  } else {
    "Malformed :PROPERTIES: drawer: invalid entry at line " +
    (next_or_fail + 1).to_string()
  }
  self.diags.push(
    make_diag(Error, MalformedPropertyDrawer, msg, span, line_idx + 1),
  )
}

///|
fn ScanCtx::unwind_frames(self : ScanCtx) -> Unit {
  for ql in self.excess_quote_lines {
    self.diags.push(
      make_diag(
        Error,
        UnclosedBlock,
        "Unclosed #+BEGIN_QUOTE block",
        line_span_0(self.lines, ql),
        ql + 1,
      ),
    )
  }
  self.excess_quote_lines.clear()
  self.excess_quotes = 0
  while self.frame_stack.length() > 0 {
    let frame = self.frame_stack.pop().unwrap()
    let end_off = if self.cur_body.length() > 0 {
      self.cur_body[self.cur_body.length() - 1].full_span.end
    } else {
      frame.open_span.end
    }
    let start_off = elem_start_with_aff(frame.affiliated, frame.open_span.start)
    match frame.kind {
      QuoteFrameKind => {
        self.diags.push(
          make_diag(
            Error,
            UnclosedBlock,
            "Unclosed #+BEGIN_QUOTE block",
            line_span_0(self.lines, frame.open_line),
            frame.open_line + 1,
          ),
        )
        frame.children.push(
          make_elem(
            Span::{ start: start_off, end: end_off, },
            frame.affiliated,
            Quote(
              open_span=frame.open_span,
              children=self.cur_body,
              close_span=None,
              closed=false,
            ),
          ),
        )
      }
      SpecialFrameKind(name) => {
        self.diags.push(
          make_diag(
            Error,
            UnclosedBlock,
            "Unclosed #+BEGIN_" + name + " block",
            line_span_0(self.lines, frame.open_line),
            frame.open_line + 1,
          ),
        )
        frame.children.push(
          make_elem(
            Span::{ start: start_off, end: end_off, },
            frame.affiliated,
            Special(name~, open_span=frame.open_span, children=self.cur_body, close_span=Span::{
              start: end_off,
              end: end_off,
            }),
          ),
        )
      }
    }
    self.cur_body = frame.children
  }
  self.quote_depth = 0
}

///|
fn ScanCtx::close_section(self : ScanCtx, end_line_excl : Int32) -> Unit {
  self.flush_affiliated()
  self.unwind_frames()
  match self.sec_idx {
    Some(idx) =>
      self.raw_sections.push(RawSection::{
        index: idx,
        line_idx: self.sec_line,
        headline_span: self.sec_hsp,
        headline_full_span: self.sec_hfsp,
        planning_full_span: self.sec_plan_fsp,
        planning_span: self.sec_plan_sp,
        planning_slots: self.sec_plan_slots,
        planning: self.sec_plan,
        invalid_planning_line: self.sec_invalid_plan_line,
        prop_drawer_full_span: self.sec_prop_fsp,
        prop_span: self.sec_prop_sp,
        prop_slots: self.sec_prop_slots,
        body: self.cur_body,
        clocks: self.sec_clocks,
        has_logbook: self.sec_has_logbook,
        end_line_excl,
      })
    None => ()
  }
}

///|
fn ScanCtx::scan_heading_start(
  self : ScanCtx,
  lo : Int32,
  hi : Int32,
  fsp : Span,
) -> Unit {
  self.close_section(self.i)
  self.sec_idx = Some(self.raw_sections.length())
  self.sec_line = self.i
  self.sec_hsp = Span::{ start: lo, end: hi, }
  self.sec_hfsp = fsp
  self.sec_plan_fsp = None
  self.sec_plan_sp = None
  self.sec_plan_slots = []
  self.sec_plan = None
  self.sec_invalid_plan_line = None
  self.sec_prop_fsp = None
  self.sec_prop_sp = None
  self.sec_prop_slots = []
  self.sec_clocks = []
  self.sec_has_logbook = false
  self.cur_body = []
  self.i = self.i + 1
  if self.i < self.n {
    let plo = self.lines.line_starts[self.i]
    let phi = self.lines.line_ends[self.i]
    let psp = trim_span(self.s, plo, phi)
    if starts_like_planning_span(self.s, psp.start, psp.end) {
      self.sec_plan_sp = Some(Span::{ start: plo, end: phi, })
      self.sec_plan_fsp = Some(line_full_span_0(self.lines, self.i))
      match parse_planning_span(self.s, psp.start, psp.end) {
        Some((p, slots)) => {
          self.sec_plan = Some(p)
          self.sec_plan_slots = slots
        }
        None => {
          self.sec_invalid_plan_line = Some(self.i + 1)
          self.diags.push(
            make_diag(
              Error,
              InvalidTimestamp,
              "Invalid planning line or timestamp",
              Span::{ start: plo, end: phi, },
              self.i + 1,
            ),
          )
        }
      }
      self.i = self.i + 1
    }
  }
  if self.i < self.n {
    let dlo = self.lines.line_starts[self.i]
    let dhi = self.lines.line_ends[self.i]
    let dsp = trim_span(self.s, dlo, dhi)
    if eq_ascii_ci(self.s, dsp.start, dsp.end, ":PROPERTIES:") {
      let (slots_opt, nf) = try_parse_prop_drawer_lines(
        self.s,
        self.lines,
        self.i,
        self.last_end_line,
      )
      match slots_opt {
        Some(slots) => {
          self.sec_prop_slots = slots
          self.sec_prop_sp = Some(span_of_lines_content(self.lines, self.i, nf))
          self.sec_prop_fsp = Some(span_of_lines_full(self.lines, self.i, nf))
          self.i = nf
        }
        None => {
          self.emit_malformed_prop(self.i, nf, Span::{ start: dlo, end: dhi, })
          self.prop_fail_until = nf
        }
      }
    }
  }
}

///|
fn ScanCtx::try_scan_verbatim(self : ScanCtx, sp : Span, fsp : Span) -> Bool {
  match parse_verbatim_opener(self.s, sp.start, sp.end) {
    None => false
    Some((vkind, end_key, begin_name, after_dir)) => {
      self.file_props_allowed = false
      let aff = self.take_affiliated()
      let start_off = elem_start_with_aff(aff, fsp.start)
      let open_line = self.i
      let body_start = self.i + 1
      let (closed, body_end) = match
        next_line_ge(self.verb_end_lines.get(end_key), body_start) {
        Some(el) => (true, el)
        None => (false, self.next_heading_line(body_start))
      }
      self.i = if closed { body_end + 1 } else { body_end }
      if !closed {
        self.diags.push(
          make_diag(
            Error,
            UnclosedBlock,
            "Unclosed " + begin_name + " block",
            line_span_0(self.lines, open_line),
            open_line + 1,
          ),
        )
      }
      let full_end = span_of_lines_full(self.lines, open_line, self.i).end
      let body_span = span_of_lines_content(self.lines, body_start, body_end)
      let kind = match vkind {
        0 => {
          let (language, args) = parse_src_header_span(
            self.s,
            after_dir,
            sp.end,
          )
          CstElementKind::Src(language~, args~, body_span~, closed~)
        }
        1 => CstElementKind::Example(body_span~, closed~)
        2 => CstElementKind::CommentBlk(body_span~, closed~)
        3 => {
          for vl = body_start; vl < body_end; vl = vl + 1 {
            let vlo = self.lines.line_starts[vl]
            let vhi = self.lines.line_ends[vl]
            let _ = parse_inlines_span(
              self.s,
              vlo,
              vhi,
              0,
              vl + 1,
              self.sec_idx,
              Some(self.diags),
              Some(self.links),
            )
          }
          CstElementKind::Verse(body_span~, closed~)
        }
        _ => {
          let bsp = trim_span(self.s, after_dir, sp.end)
          CstElementKind::Export(
            backend=slice_range(self.s, bsp.start, bsp.end),
            body_span~,
            closed~,
          )
        }
      }
      self.cur_body.push(
        make_elem(Span::{ start: start_off, end: full_end, }, aff, kind),
      )
      true
    }
  }
}

///|
/// O(log n) lookup verifying an unshielded `#+END_<NAME>` exists before the next heading.
fn ScanCtx::has_matching_special_end_at(
  self : ScanCtx,
  name_upper : String,
  from_line : Int32,
) -> Bool {
  let next_h = self.next_heading_line(from_line + 1)
  match next_line_ge(self.end_lines.get(name_upper), from_line + 1) {
    Some(el) => el < next_h
    None => false
  }
}

///|
fn ScanCtx::has_matching_special_end(
  self : ScanCtx,
  name_upper : String,
) -> Bool {
  self.has_matching_special_end_at(name_upper, self.i)
}

///|
fn ScanCtx::try_close_frame(self : ScanCtx, sp : Span, fsp : Span) -> Bool {
  if self.excess_quotes > 0 &&
    match_end_directive_span(self.s, sp.start, sp.end, "#+END_QUOTE") {
    self.flush_affiliated()
    self.excess_quotes = self.excess_quotes - 1
    if self.excess_quote_lines.length() > 0 {
      let _ = self.excess_quote_lines.pop()
    }
    self.cur_body.push(
      make_elem(
        fsp,
        [],
        Paragraph([Text(slice_range(self.s, sp.start, sp.end))]),
      ),
    )
    self.i = self.i + 1
    return true
  }
  if self.frame_stack.length() == 0 {
    return false
  }
  let top = self.frame_stack[self.frame_stack.length() - 1]
  let matches = match top.kind {
    QuoteFrameKind =>
      match_end_directive_span(self.s, sp.start, sp.end, "#+END_QUOTE")
    SpecialFrameKind(name) =>
      match_end_directive_span(self.s, sp.start, sp.end, "#+END_" + name)
  }
  if !matches {
    return false
  }
  self.flush_affiliated()
  let frame = self.frame_stack.pop().unwrap()
  let start_off = elem_start_with_aff(frame.affiliated, frame.open_span.start)
  let elem = match frame.kind {
    QuoteFrameKind => {
      self.quote_depth = self.quote_depth - 1
      make_elem(
        Span::{ start: start_off, end: fsp.end, },
        frame.affiliated,
        Quote(
          open_span=frame.open_span,
          children=self.cur_body,
          close_span=Some(fsp),
          closed=true,
        ),
      )
    }
    SpecialFrameKind(name) =>
      make_elem(
        Span::{ start: start_off, end: fsp.end, },
        frame.affiliated,
        Special(
          name~,
          open_span=frame.open_span,
          children=self.cur_body,
          close_span=fsp,
        ),
      )
  }
  frame.children.push(elem)
  self.cur_body = frame.children
  self.i = self.i + 1
  true
}

///|
fn ScanCtx::try_scan_drawer(
  self : ScanCtx,
  sp : Span,
  fsp : Span,
  lo : Int32,
  hi : Int32,
) -> Bool {
  if eq_ascii_ci(self.s, sp.start, sp.end, ":PROPERTIES:") {
    if self.i < self.last_end_line && self.i >= self.prop_fail_until {
      let (slots_opt, nf) = try_parse_prop_drawer_lines(
        self.s,
        self.lines,
        self.i,
        self.last_end_line,
      )
      match slots_opt {
        Some(slots) => {
          if self.sec_idx is None &&
            !self.has_file_props &&
            self.file_props_allowed &&
            self.frame_stack.length() == 0 {
            self.file_properties = slots
            self.file_props_start = fsp.start
            self.has_file_props = true
          }
          let aff = self.take_affiliated()
          let start_off = elem_start_with_aff(aff, fsp.start)
          let end_off = span_of_lines_full(self.lines, self.i, nf).end
          self.cur_body.push(
            make_elem(
              Span::{ start: start_off, end: end_off, },
              aff,
              PropertyDrawer(slots),
            ),
          )
          self.i = nf
          return true
        }
        None => {
          self.emit_malformed_prop(self.i, nf, Span::{ start: lo, end: hi, })
          self.prop_fail_until = nf
        }
      }
    } else if self.i >= self.prop_fail_until && self.i >= self.last_end_line {
      self.emit_malformed_prop(self.i, self.n, Span::{ start: lo, end: hi, })
    }
  }
  if self.i < self.last_end_line && self.i >= self.drawer_fail_until {
    match parse_drawer_name_span(self.s, sp.start, sp.end) {
      Some(dname) => {
        let (res_opt, stop_idx) = try_parse_generic_drawer_lines(
          self.s,
          self.lines,
          self.i,
          self.last_end_line,
        )
        match res_opt {
          Some(next_idx) => {
            let clocks : Array[ClockRecord] = []
            for k = self.i + 1; k < next_idx - 1; k = k + 1 {
              self.collect_clock_in_line(k, clocks)
            }
            if eq_ascii_ci(dname, 0, dname.length(), "LOGBOOK") &&
              self.sec_idx is Some(_) &&
              self.quote_depth == 0 &&
              self.excess_quotes == 0 {
              self.sec_has_logbook = true
            }
            let aff = self.take_affiliated()
            let start_off = elem_start_with_aff(aff, fsp.start)
            let full_end = span_of_lines_full(self.lines, self.i, next_idx).end
            let body_span = span_of_lines_content(
              self.lines,
              self.i + 1,
              next_idx - 1,
            )
            self.cur_body.push(
              make_elem(
                Span::{ start: start_off, end: full_end, },
                aff,
                Drawer(name=dname, body_span~, clocks~),
              ),
            )
            self.file_props_allowed = false
            self.i = next_idx
            return true
          }
          None => self.drawer_fail_until = stop_idx
        }
      }
      None => ()
    }
  }
  false
}

///|
fn ScanCtx::collect_clock_in_line(
  self : ScanCtx,
  k : Int32,
  out : Array[ClockRecord],
) -> Unit {
  let klo = self.lines.line_starts[k]
  let khi = self.lines.line_ends[k]
  if !is_clock_line_span(self.s, klo, khi) {
    return
  }
  let (crec_opt, diag_msg) = parse_clock_span(self.s, klo, khi, k + 1)
  if self.quote_depth > 0 || self.excess_quotes > 0 {
    return
  }
  match diag_msg {
    Some(msg) =>
      self.diags.push(
        make_diag(
          Warning,
          ClockMismatch,
          msg,
          Span::{ start: klo, end: khi, },
          k + 1,
        ),
      )
    None => ()
  }
  match crec_opt {
    Some(crec) => {
      out.push(crec)
      if self.sec_idx is Some(_) {
        self.sec_clocks.push(crec)
        self.sec_has_logbook = true
      }
    }
    None => ()
  }
}

///|
/// Scans an indent-aware Org list (supporting nested sublists, description lists,
/// and indented multi-line continuation lines with exact line mapping).
fn ScanCtx::scan_list_at(
  self : ScanCtx,
  base_indent : Int32,
  ordered : Bool,
  depth : Int32,
) -> (Array[ListItem], Int32) {
  let items : Array[ListItem] = []
  while self.i < self.n {
    let lo = self.lines.line_starts[self.i]
    let hi = self.lines.line_ends[self.i]
    if heading_star_level(self.s, lo, hi) > 0 {
      break
    }
    let sp = trim_span(self.s, lo, hi)
    if sp.start == sp.end {
      break
    }
    let indent = line_indent_cols(self.s, lo, sp.start)
    match parse_list_item_header_span(self.s, sp.start, sp.end) {
      Some((item_ord, bullet, checkbox, term_sp, body_sp)) => {
        if indent < base_indent {
          break
        }
        if indent == base_indent && item_ord != ordered {
          break
        }
        if indent > base_indent {
          if items.length() == 0 {
            break
          }
          if depth >= MAX_LIST_DEPTH {
            if item_ord != ordered {
              break
            }
          } else {
            let (child_items, _) = self.scan_list_at(
              indent,
              item_ord,
              depth + 1,
            )
            let last_idx = items.length() - 1
            let prev = items[last_idx]
            prev.children.push(Block::List(ordered=item_ord, items=child_items))
            items[last_idx] = prev
            continue
          }
        }
        let item_line = self.i + 1
        let term = match term_sp {
          Some(tsp) =>
            Some(
              parse_inlines_span(
                self.s,
                tsp.start,
                tsp.end,
                0,
                item_line,
                self.sec_idx,
                Some(self.diags),
                Some(self.links),
              ),
            )
          None => None
        }
        // Gather indented plain continuation lines for this list item
        let cont_segs : Array[(Int32, Int32, Int32)] = [
          (body_sp.start, body_sp.end, item_line),
        ]
        self.i = self.i + 1
        while self.i < self.n {
          let nlo = self.lines.line_starts[self.i]
          let nhi = self.lines.line_ends[self.i]
          if heading_star_level(self.s, nlo, nhi) > 0 {
            break
          }
          let nsp = trim_span(self.s, nlo, nhi)
          if nsp.start == nsp.end {
            break
          }
          let nind = line_indent_cols(self.s, nlo, nsp.start)
          if nind <= indent || is_block_starter_line(self.s, nsp.start, nsp.end) {
            break
          }
          cont_segs.push((nsp.start, nsp.end, self.i + 1))
          self.i = self.i + 1
        }
        let content = if cont_segs.length() == 1 {
          parse_inlines_span(
            self.s,
            cont_segs[0].0,
            cont_segs[0].1,
            0,
            cont_segs[0].2,
            self.sec_idx,
            Some(self.diags),
            Some(self.links),
          )
        } else {
          let sb = StringBuilder()
          let jstarts : Array[Int32] = []
          let sstarts : Array[Int32] = []
          let lns : Array[Int32] = []
          let mut jpos = 0
          for k = 0; k < cont_segs.length(); k = k + 1 {
            if k > 0 {
              sb.write_char(' ')
              jpos = jpos + 1
            }
            jstarts.push(jpos)
            sstarts.push(cont_segs[k].0)
            lns.push(cont_segs[k].2)
            let seg = slice_range(self.s, cont_segs[k].0, cont_segs[k].1)
            sb.write_string(seg)
            jpos = jpos + seg.length()
          }
          let joined = sb.to_string()
          let lmap = JoinedLineMap::{
            joined_starts: jstarts,
            src_starts: sstarts,
            lines_1based: lns,
          }
          parse_inlines_span(
            joined,
            0,
            joined.length(),
            0,
            item_line,
            self.sec_idx,
            Some(self.diags),
            Some(self.links),
            lmap=Some(lmap),
          )
        }
        items.push(ListItem::{ bullet, checkbox, term, content, children: [], })
      }
      None => break
    }
  }
  (items, self.i)
}

///|
fn ScanCtx::scan_paragraph(
  self : ScanCtx,
  lo : Int32,
  sp : Span,
  fsp : Span,
) -> Unit {
  let aff = self.take_affiliated()
  let start_off = elem_start_with_aff(aff, fsp.start)
  let needs_lead = lo < sp.start &&
    (
      heading_star_level(self.s, sp.start, sp.end) > 0 ||
      parse_footnote_def_span(self.s, sp.start, sp.end) is Some(_)
    )
  let first_lo = if needs_lead { sp.start - 1 } else { sp.start }
  let first_hi = sp.end
  let para : Array[(Int32, Int32, Int32)] = [(first_lo, first_hi, self.i + 1)]
  let mut end_line = self.i + 1
  while end_line < self.n {
    let nlo = self.lines.line_starts[end_line]
    let nhi = self.lines.line_ends[end_line]
    if heading_star_level(self.s, nlo, nhi) > 0 {
      break
    }
    let nsp = trim_span(self.s, nlo, nhi)
    if nsp.start == nsp.end || is_block_starter_line(self.s, nsp.start, nsp.end) {
      break
    }
    if self.excess_quotes > 0 &&
      match_end_directive_span(self.s, nsp.start, nsp.end, "#+END_QUOTE") {
      break
    }
    if self.frame_stack.length() > 0 {
      let top = self.frame_stack[self.frame_stack.length() - 1]
      let closes = match top.kind {
        QuoteFrameKind =>
          match_end_directive_span(self.s, nsp.start, nsp.end, "#+END_QUOTE")
        SpecialFrameKind(name) =>
          match_end_directive_span(self.s, nsp.start, nsp.end, "#+END_" + name)
      }
      if closes {
        break
      }
    }
    match parse_special_block_opener(self.s, nsp.start, nsp.end) {
      Some(sname) =>
        if self.has_matching_special_end_at(sname, end_line) {
          break
        }
      None => ()
    }
    if end_line < self.last_end_line &&
      end_line >= self.prop_fail_until &&
      eq_ascii_ci(self.s, nsp.start, nsp.end, ":PROPERTIES:") {
      let (ok, nf) = try_parse_prop_drawer_lines(
        self.s,
        self.lines,
        end_line,
        self.last_end_line,
      )
      if ok is Some(_) {
        break
      } else {
        self.prop_fail_until = nf
      }
    }
    if end_line < self.last_end_line &&
      end_line >= self.drawer_fail_until &&
      parse_drawer_name_span(self.s, nsp.start, nsp.end) is Some(_) {
      let (ok, nf) = try_parse_generic_drawer_lines(
        self.s,
        self.lines,
        end_line,
        self.last_end_line,
      )
      if ok is Some(_) {
        break
      } else {
        self.drawer_fail_until = nf
      }
    }
    if para.length() == 1 {
      let first_text = slice_range(self.s, para[0].0, para[0].1)
      let nxt_text = slice_range(self.s, nsp.start, nsp.end)
      let merged = first_text + " " + nxt_text
      if heading_star_level(merged, 0, merged.length()) > 0 ||
        is_block_starter_line(merged, 0, merged.length()) {
        break
      }
    }
    if para.length() >= 2 &&
      para.length() <= 16 &&
      starts_with_ci(self.s, para[0].0, para[0].1, "#+") {
      let nxt_text = slice_range(self.s, nsp.start, nsp.end)
      if nxt_text.contains("]:") {
        let sb = StringBuilder()
        for k = 0; k < para.length(); k = k + 1 {
          if k > 0 {
            sb.write_char(' ')
          }
          sb.write_string(slice_range(self.s, para[k].0, para[k].1))
        }
        sb.write_char(' ')
        sb.write_string(nxt_text)
        let cand = sb.to_string()
        if parse_keyword_span(cand, 0, cand.length()) is Some(_) {
          break
        }
      }
    }
    para.push((nsp.start, nsp.end, end_line + 1))
    end_line = end_line + 1
  }
  let inlines = if para.length() == 1 {
    let skip_ts = self.sec_idx is Some(_) &&
      self.i == self.sec_line + 1 &&
      starts_like_planning_span(self.s, sp.start, sp.end)
    parse_inlines_span(
      self.s,
      para[0].0,
      para[0].1,
      0,
      para[0].2,
      self.sec_idx,
      if skip_ts {
        None
      } else {
        Some(self.diags)
      },
      Some(self.links),
    )
  } else {
    let sb = StringBuilder()
    let jstarts : Array[Int32] = []
    let sstarts : Array[Int32] = []
    let lns : Array[Int32] = []
    let mut jpos = 0
    for k = 0; k < para.length(); k = k + 1 {
      if k > 0 {
        sb.write_char(' ')
        jpos = jpos + 1
      }
      jstarts.push(jpos)
      sstarts.push(para[k].0)
      lns.push(para[k].2)
      let seg = slice_range(self.s, para[k].0, para[k].1)
      sb.write_string(seg)
      jpos = jpos + seg.length()
    }
    let joined = sb.to_string()
    let lmap = JoinedLineMap::{
      joined_starts: jstarts,
      src_starts: sstarts,
      lines_1based: lns,
    }
    parse_inlines_span(
      joined,
      0,
      joined.length(),
      0,
      para[0].2,
      self.sec_idx,
      Some(self.diags),
      Some(self.links),
      lmap=Some(lmap),
    )
  }
  let full_end = span_of_lines_full(self.lines, self.i, end_line).end
  self.cur_body.push(
    make_elem(
      Span::{ start: start_off, end: full_end, },
      aff,
      Paragraph(inlines),
    ),
  )
  self.i = end_line
}

///|
fn ScanCtx::scan_step(self : ScanCtx) -> Unit {
  let lo = self.lines.line_starts[self.i]
  let hi = self.lines.line_ends[self.i]
  let fsp = line_full_span_0(self.lines, self.i)
  if heading_star_level(self.s, lo, hi) > 0 {
    self.scan_heading_start(lo, hi, fsp)
    return
  }
  let sp = trim_span(self.s, lo, hi)
  if sp.start == sp.end {
    self.flush_affiliated()
    self.cur_body.push(make_elem(fsp, [], BlankLines))
    self.i = self.i + 1
    return
  }
  if self.try_close_frame(sp, fsp) {
    return
  }
  if self.try_scan_verbatim(sp, fsp) {
    return
  }
  if match_directive_span(self.s, sp.start, sp.end, "#+BEGIN_QUOTE") is Some(_) {
    self.file_props_allowed = false
    let aff = self.take_affiliated()
    if self.frame_stack.length() < MAX_QUOTE_DEPTH {
      self.frame_stack.push(BlockFrame::{
        kind: QuoteFrameKind,
        open_line: self.i,
        open_span: fsp,
        affiliated: aff,
        children: self.cur_body,
      })
      self.quote_depth = self.quote_depth + 1
      self.cur_body = []
    } else {
      self.excess_quotes = self.excess_quotes + 1
      self.excess_quote_lines.push(self.i)
      let start_off = elem_start_with_aff(aff, fsp.start)
      self.cur_body.push(
        make_elem(
          Span::{ start: start_off, end: fsp.end, },
          aff,
          Paragraph([Text(slice_range(self.s, sp.start, sp.end))]),
        ),
      )
    }
    self.i = self.i + 1
    return
  }
  match parse_special_block_opener(self.s, sp.start, sp.end) {
    Some(sname) =>
      if self.has_matching_special_end(sname) {
        if self.frame_stack.length() < MAX_QUOTE_DEPTH {
          self.file_props_allowed = false
          let aff = self.take_affiliated()
          self.frame_stack.push(BlockFrame::{
            kind: SpecialFrameKind(sname),
            open_line: self.i,
            open_span: fsp,
            affiliated: aff,
            children: self.cur_body,
          })
          self.cur_body = []
          self.i = self.i + 1
          return
        }
      } else {
        self.diags.push(
          make_diag(
            Error,
            UnclosedBlock,
            "Unclosed #+BEGIN_" + sname + " block",
            line_span_0(self.lines, self.i),
            self.i + 1,
          ),
        )
      }
    None => ()
  }
  match parse_keyword_span(self.s, sp.start, sp.end) {
    Some((key, value, vsp)) => {
      if self.frame_stack.length() == 0 &&
        (key == "TODO" || key == "SEQ_TODO" || key == "TYP_TODO") {
        self.wf.add_directive(self.s, key, vsp.start, vsp.end, self.i, Span::{
          start: lo,
          end: hi,
        })
      }
      if self.sec_idx is None &&
        self.frame_stack.length() == 0 &&
        key == "FILETAGS" {
        for t in parse_filetags_span(self.s, vsp.start, vsp.end) {
          if self.file_tag_set.get(t) is None {
            self.file_tag_set.set(t, true)
            self.file_tags.push(t)
          }
          self.filetag_lines.push((t, self.i + 1))
        }
      }
      if is_affiliated_keyword(key) {
        self.pending_aff.push(AffiliatedKw::{
          key,
          value,
          line_span: Span::{ start: lo, end: hi, },
          full_span: fsp,
        })
      } else {
        self.flush_affiliated()
        self.cur_body.push(make_elem(fsp, [], Keyword(key~, value~)))
      }
      self.i = self.i + 1
      return
    }
    None => ()
  }
  if is_comment_line_span(self.s, sp.start, sp.end) {
    self.flush_affiliated()
    let tsp = if sp.end > sp.start + 1 {
      trim_span(self.s, sp.start + 1, sp.end)
    } else {
      Span::{ start: sp.end, end: sp.end, }
    }
    self.cur_body.push(
      make_elem(fsp, [], CommentLine(slice_range(self.s, tsp.start, tsp.end))),
    )
    self.i = self.i + 1
    return
  }
  if self.try_scan_drawer(sp, fsp, lo, hi) {
    return
  }
  self.file_props_allowed = false
  if is_hr_span(self.s, sp.start, sp.end) {
    let aff = self.take_affiliated()
    self.cur_body.push(
      make_elem(
        Span::{ start: elem_start_with_aff(aff, fsp.start), end: fsp.end, },
        aff,
        HorizontalRule,
      ),
    )
    self.i = self.i + 1
    return
  }
  match parse_table_row_with_spans(self.s, sp.start, sp.end) {
    Some((first_row, first_spans)) => {
      let aff = self.take_affiliated()
      let rows : Array[TableRow] = [first_row]
      let mut has_rep = false
      for csp in first_spans {
        let cell_inlines = parse_inlines_span(
          self.s,
          csp.start,
          csp.end,
          0,
          self.i + 1,
          self.sec_idx,
          Some(self.diags),
          Some(self.links),
        )
        if !has_rep && inlines_have_repeater(cell_inlines) {
          has_rep = true
        }
      }
      let mut end_line = self.i + 1
      while end_line < self.n {
        let rlo = self.lines.line_starts[end_line]
        let rhi = self.lines.line_ends[end_line]
        match parse_table_row_with_spans(self.s, rlo, rhi) {
          Some((row, spans)) => {
            rows.push(row)
            for csp in spans {
              let cell_inlines = parse_inlines_span(
                self.s,
                csp.start,
                csp.end,
                0,
                end_line + 1,
                self.sec_idx,
                Some(self.diags),
                Some(self.links),
              )
              if !has_rep && inlines_have_repeater(cell_inlines) {
                has_rep = true
              }
            }
            end_line = end_line + 1
          }
          None => break
        }
      }
      let full_end = span_of_lines_full(self.lines, self.i, end_line).end
      self.cur_body.push(
        make_elem(
          Span::{ start: elem_start_with_aff(aff, fsp.start), end: full_end, },
          aff,
          Table(rows~, has_repeater=has_rep),
        ),
      )
      self.i = end_line
      return
    }
    None => ()
  }
  match parse_list_item_header_span(self.s, sp.start, sp.end) {
    Some((ordered, _, _, _, _)) => {
      let aff = self.take_affiliated()
      let start_line = self.i
      let base_indent = line_indent_cols(self.s, lo, sp.start)
      let (items, end_line) = self.scan_list_at(base_indent, ordered, 0)
      let full_end = span_of_lines_full(self.lines, start_line, end_line).end
      self.cur_body.push(
        make_elem(
          Span::{ start: elem_start_with_aff(aff, fsp.start), end: full_end, },
          aff,
          List(ordered~, items~),
        ),
      )
      return
    }
    None => ()
  }
  match parse_footnote_def_span(self.s, sp.start, sp.end) {
    Some((label, rest_sp)) => {
      let aff = self.take_affiliated()
      let content = parse_inlines_span(
        self.s,
        rest_sp.start,
        rest_sp.end,
        0,
        self.i + 1,
        self.sec_idx,
        Some(self.diags),
        Some(self.links),
      )
      self.cur_body.push(
        make_elem(
          Span::{ start: elem_start_with_aff(aff, fsp.start), end: fsp.end, },
          aff,
          FootnoteDef(label~, content~),
        ),
      )
      self.i = self.i + 1
      return
    }
    None => ()
  }
  if is_clock_line_span(self.s, sp.start, sp.end) {
    let clocks : Array[ClockRecord] = []
    self.collect_clock_in_line(self.i, clocks)
    let aff = self.take_affiliated()
    let start_off = elem_start_with_aff(aff, fsp.start)
    let kind = if clocks.length() > 0 {
      CstElementKind::Clock(clocks[0])
    } else {
      CstElementKind::Paragraph(
        parse_inlines_span(
          self.s,
          lo,
          hi,
          0,
          self.i + 1,
          self.sec_idx,
          Some(self.diags),
          Some(self.links),
        ),
      )
    }
    self.cur_body.push(
      make_elem(Span::{ start: start_off, end: fsp.end, }, aff, kind),
    )
    self.i = self.i + 1
    return
  }
  self.scan_paragraph(lo, sp, fsp)
}

///|
fn inlines_have_repeater(nodes : Array[Inline]) -> Bool {
  for node in nodes {
    match node {
      InlineTimestamp(ts) if ts.repeater is Some(_) => return true
      Bold(xs) | Italic(xs) | Underline(xs) | Strike(xs) =>
        if inlines_have_repeater(xs) {
          return true
        }
      _ => ()
    }
  }
  false
}

///|
fn blocks_have_repeater(blocks : Array[Block]) -> Bool {
  for blk in blocks {
    match blk {
      List(items~, ..) =>
        for item in items {
          if (match item.term {
              Some(t) => inlines_have_repeater(t)
              None => false
            }) ||
            inlines_have_repeater(item.content) ||
            blocks_have_repeater(item.children) {
            return true
          }
        }
      _ => ()
    }
  }
  false
}

///|
fn cst_elements_have_repeater(els : Array[CstElement]) -> Bool {
  for el in els {
    match el.kind {
      Paragraph(xs) | FootnoteDef(content=xs, ..) =>
        if inlines_have_repeater(xs) {
          return true
        }
      Quote(children~, ..) | Special(children~, ..) =>
        if cst_elements_have_repeater(children) {
          return true
        }
      List(items~, ..) =>
        for item in items {
          if (match item.term {
              Some(t) => inlines_have_repeater(t)
              None => false
            }) ||
            inlines_have_repeater(item.content) ||
            blocks_have_repeater(item.children) {
            return true
          }
        }
      Table(has_repeater~, ..) => if has_repeater { return true }
      _ => ()
    }
  }
  false
}

///|
fn check_duplicate_ids(
  slots : Array[PropSlot],
  seen : Map[String, Int32],
  diags : Array[Diagnostic],
) -> Unit {
  for slot in slots {
    if eq_ascii_ci(slot.key, 0, slot.key.length(), "ID") &&
      slot.value.length() > 0 {
      match seen.get(slot.value) {
        Some(prev_line) =>
          diags.push(
            make_diag(
              Error,
              DuplicateId,
              "Duplicate :ID: '" +
              slot.value +
              "' (first declared at line " +
              prev_line.to_string() +
              ")",
              slot.value_span,
              slot.line,
            ),
          )
        None => seen.set(slot.value, slot.line)
      }
    }
  }
}

///|
fn check_body_duplicate_ids(
  els : Array[CstElement],
  skip_start : Int32,
  seen : Map[String, Int32],
  diags : Array[Diagnostic],
) -> Unit {
  for el in els {
    match el.kind {
      PropertyDrawer(slots) => {
        let own_start = if el.affiliated.length() > 0 {
          el.affiliated[el.affiliated.length() - 1].full_span.end
        } else {
          el.full_span.start
        }
        if skip_start < 0 || own_start != skip_start {
          check_duplicate_ids(slots, seen, diags)
        }
      }
      Special(children~, ..) =>
        check_body_duplicate_ids(children, -1, seen, diags)
      Quote(..) => ()
      _ => ()
    }
  }
}

///|
/// O(|inherited| + |own_tags|) merge eliminating the previous Theta(D^3) blowup.
fn merge_tag_sources(
  inherited : Array[(String, TagOrigin)],
  own_tags : Array[String],
) -> (Array[String], Array[(String, TagOrigin)]) {
  let eff : Array[String] = []
  let srcs : Array[(String, TagOrigin)] = []
  if own_tags.length() == 0 {
    for pair in inherited {
      eff.push(pair.0)
      srcs.push(pair)
    }
    return (eff, srcs)
  }
  if own_tags.length() == 1 {
    let own0 = own_tags[0]
    let mut seen0 = false
    for pair in inherited {
      eff.push(pair.0)
      if pair.0 == own0 {
        seen0 = true
        srcs.push((pair.0, Own))
      } else {
        srcs.push(pair)
      }
    }
    if !seen0 {
      eff.push(own0)
      srcs.push((own0, Own))
    }
    return (eff, srcs)
  }
  let own_set : Map[String, Bool] = Map([])
  for t in own_tags {
    own_set.set(t, true)
  }
  let in_inh : Map[String, Bool] = Map([])
  for pair in inherited {
    let t = pair.0
    in_inh.set(t, true)
    eff.push(t)
    srcs.push((t, if own_set.get(t) is Some(true) { Own } else { pair.1 }))
  }
  for t in own_tags {
    if in_inh.get(t) is None {
      in_inh.set(t, true)
      eff.push(t)
      srcs.push((t, Own))
    }
  }
  (eff, srcs)
}

///|
fn find_prop_value(slots : Array[PropSlot], key_upper : String) -> String? {
  for slot in slots {
    if eq_ascii_ci(slot.key, 0, slot.key.length(), key_upper) {
      return Some(slot.value)
    }
  }
  None
}

///|
fn ScanCtx::finalize_doc(self : ScanCtx) -> CstDoc {
  for c in self.wf.conflicts {
    self.diags.push(make_diag(Warning, WorkflowConflict, c.1, c.2, c.0 + 1))
  }
  let workflow = self.wf.build()
  let todo_map : Map[String, TodoState] = Map([])
  for kw in workflow.active {
    todo_map.set(kw, TodoState::Open)
  }
  for kw in workflow.done {
    todo_map.set(kw, TodoState::Done)
  }
  let seen_ids : Map[String, Int32] = Map([])
  check_duplicate_ids(self.file_properties, seen_ids, self.diags)
  check_body_duplicate_ids(
    self.preamble,
    self.file_props_start,
    seen_ids,
    self.diags,
  )
  let sections : Array[CstSection] = []
  let file_tag_origins : Array[(String, TagOrigin)] = []
  for t in self.file_tags {
    file_tag_origins.push((t, TagOrigin::FileTag))
  }
  let anc : Array[
    (Int32, Int32, Array[String], Array[(String, TagOrigin)], Bool, Bool),
  ] = []
  for rs in self.raw_sections {
    let (hdr, base_loc) = match
      parse_heading_span_with_map(
        self.s,
        rs.headline_span.start,
        rs.headline_span.end,
        rs.line_idx + 1,
        Some(rs.index),
        todo_map,
        Some(self.diags),
        Some(self.links),
      ) {
      Some(pair) => pair
      None => continue
    }
    if trim_str(hdr.raw_title).length() == 0 {
      self.diags.push(
        make_diag(
          Warning,
          EmptyHeadingTitle,
          "Heading has an empty title",
          rs.headline_span,
          rs.line_idx + 1,
        ),
      )
    }
    check_duplicate_ids(rs.prop_slots, seen_ids, self.diags)
    check_body_duplicate_ids(rs.body, -1, seen_ids, self.diags)
    while anc.length() > 0 && anc[anc.length() - 1].1 >= hdr.level {
      let _ = anc.pop()
    }
    let parent_index = if anc.length() > 0 {
      Some(anc[anc.length() - 1].0)
    } else {
      None
    }
    let parent_path = if anc.length() > 0 {
      anc[anc.length() - 1].2
    } else {
      []
    }
    let base_tags = if anc.length() > 0 {
      anc[anc.length() - 1].3
    } else {
      file_tag_origins
    }
    let is_commented = (anc.length() > 0 && anc[anc.length() - 1].4) ||
      is_comment_title(hdr.raw_title)
    let is_archived = (anc.length() > 0 && anc[anc.length() - 1].5) ||
      hdr.tags.contains("ARCHIVE")
    let (eff_tags, tag_sources) = merge_tag_sources(base_tags, hdr.tags)
    let cur_path : Array[String] = []
    for p in parent_path {
      cur_path.push(p)
    }
    cur_path.push(inlines_to_plain_text(hdr.title))
    let todo_state = match hdr.todo {
      Some(kw) => todo_map.get(kw)
      None => None
    }
    let has_rep = (match rs.planning {
        Some(p) =>
          (p.scheduled is Some(ts) && ts.repeater is Some(_)) ||
          (p.deadline is Some(ts) && ts.repeater is Some(_)) ||
          (p.closed is Some(ts) && ts.repeater is Some(_))
        None => false
      }) ||
      inlines_have_repeater(hdr.title) ||
      cst_elements_have_repeater(rs.body)
    let loc = HeadingLocation::{
      full_span: span_of_lines_full(self.lines, rs.line_idx, rs.end_line_excl),
      headline_span: base_loc.headline_span,
      stars_span: base_loc.stars_span,
      todo_span: base_loc.todo_span,
      priority_span: base_loc.priority_span,
      title_span: base_loc.title_span,
      tags_span: base_loc.tags_span,
      planning_span: rs.planning_span,
      properties_span: rs.prop_span,
      line: rs.line_idx + 1,
    }
    sections.push(CstSection::{
      index: rs.index,
      parent_index,
      headline_full_span: rs.headline_full_span,
      planning_full_span: rs.planning_full_span,
      planning_slots: rs.planning_slots,
      planning: rs.planning,
      invalid_planning_line: rs.invalid_planning_line,
      prop_drawer_full_span: rs.prop_drawer_full_span,
      prop_slots: rs.prop_slots,
      body: rs.body,
      clocks: rs.clocks,
      location: loc,
      level: hdr.level,
      todo: hdr.todo,
      todo_state,
      priority: hdr.priority,
      raw_title: hdr.raw_title,
      title: hdr.title,
      own_tags: hdr.tags,
      effective_tags: eff_tags,
      tag_sources,
      is_commented,
      is_archived,
      id: find_prop_value(rs.prop_slots, "ID"),
      custom_id: find_prop_value(rs.prop_slots, "CUSTOM_ID"),
      path: parent_path,
      has_repeater: has_rep,
      has_logbook: rs.has_logbook,
    })
    let child_tags : Array[(String, TagOrigin)] = []
    for pair in tag_sources {
      match pair.1 {
        Own => child_tags.push((pair.0, TagOrigin::Inherited(rs.index)))
        other => child_tags.push((pair.0, other))
      }
    }
    anc.push(
      (rs.index, hdr.level, cur_path, child_tags, is_commented, is_archived),
    )
  }
  CstDoc::{
    buf: self.buf,
    workflow,
    workflow_lines: self.wf.lines,
    file_properties: self.file_properties,
    file_tags: self.file_tags,
    filetag_lines: self.filetag_lines,
    preamble: self.preamble,
    sections,
    links: self.links,
    diagnostics: self.diags,
  }
}

///|
/// Scans a complete Org document in a single UTF-16 pass producing a byte-exact lossless `CstDoc`.
pub fn parse_cst(source : String) -> CstDoc {
  let ctx = ScanCtx::new(source)
  while ctx.i < ctx.n {
    ctx.scan_step()
  }
  ctx.close_section(ctx.n)
  ctx.finalize_doc()
}

///|
fn cst_element_to_blocks(
  src : String,
  el : CstElement,
  out : Array[Block],
) -> Unit {
  for ak in el.affiliated {
    out.push(Block::Keyword(key=ak.key, value=ak.value))
  }
  match el.kind {
    BlankLines | Clock(_) => ()
    Paragraph(xs) => out.push(Block::Paragraph(xs))
    Src(language~, args~, body_span~, ..) =>
      out.push(
        Block::SrcBlock(
          language~,
          args~,
          code=slice_range(src, body_span.start, body_span.end),
        ),
      )
    Example(body_span~, ..) =>
      out.push(
        Block::ExampleBlock(slice_range(src, body_span.start, body_span.end)),
      )
    CommentBlk(body_span~, ..) =>
      out.push(
        Block::CommentBlock(slice_range(src, body_span.start, body_span.end)),
      )
    Verse(body_span~, ..) =>
      out.push(
        Block::VerseBlock(slice_range(src, body_span.start, body_span.end)),
      )
    Export(backend~, body_span~, ..) =>
      out.push(
        Block::ExportBlock(
          backend~,
          content=slice_range(src, body_span.start, body_span.end),
        ),
      )
    Quote(children~, ..) => {
      let inner : Array[Block] = []
      for ch in children {
        cst_element_to_blocks(src, ch, inner)
      }
      out.push(Block::QuoteBlock(inner))
    }
    Special(name~, children~, ..) => {
      let inner : Array[Block] = []
      for ch in children {
        cst_element_to_blocks(src, ch, inner)
      }
      out.push(Block::SpecialBlock(name~, children=inner))
    }
    PropertyDrawer(slots) => {
      let pairs : Array[(String, String)] = []
      for sl in slots {
        pairs.push((sl.key, sl.value))
      }
      out.push(Block::PropertyDrawer(pairs))
    }
    Drawer(name~, body_span~, ..) =>
      out.push(
        Block::Drawer(
          name~,
          content=slice_range(src, body_span.start, body_span.end),
        ),
      )
    Table(rows~, ..) => out.push(Block::Table(rows))
    List(ordered~, items~) => out.push(Block::List(ordered~, items~))
    HorizontalRule => out.push(Block::HorizontalRule)
    Keyword(key~, value~) => out.push(Block::Keyword(key~, value~))
    CommentLine(t) => out.push(Block::Comment(t))
    FootnoteDef(label~, content~) =>
      out.push(Block::FootnoteDef(label~, content~))
  }
}

///|
/// Projects a lossless `CstDoc` into the `v0.1.1`-compatible `OrgDocument` AST.
pub fn cst_to_document(cst : CstDoc) -> OrgDocument {
  let src = cst.buf.source
  let mut title : String? = None
  let mut author : String? = None
  let mut date : String? = None
  let keywords : Array[(String, String)] = []
  let preamble : Array[Block] = []
  for el in cst.preamble {
    match el.kind {
      Keyword(key~, value~) if is_document_keyword(key) => {
        keywords.push((key, value))
        if key == "TITLE" {
          title = Some(value)
        } else if key == "AUTHOR" {
          author = Some(value)
        } else if key == "DATE" {
          date = Some(value)
        }
      }
      _ => cst_element_to_blocks(src, el, preamble)
    }
  }
  let roots : Array[Heading] = []
  let stack : Array[Heading] = []
  for sec in cst.sections {
    let props : Array[(String, String)] = []
    for sl in sec.prop_slots {
      props.push((sl.key, sl.value))
    }
    let body : Array[Block] = []
    if sec.planning is None {
      match sec.location.planning_span {
        Some(psp) => {
          let trimmed = trim_span(src, psp.start, psp.end)
          body.push(
            Block::Paragraph(
              parse_inlines_span(
                src,
                trimmed.start,
                trimmed.end,
                0,
                sec.location.line + 1,
                Some(sec.index),
                None,
                None,
              ),
            ),
          )
        }
        None => ()
      }
    }
    for el in sec.body {
      cst_element_to_blocks(src, el, body)
    }
    let node = Heading::{
      level: sec.level,
      todo: sec.todo,
      priority: sec.priority,
      title: sec.title,
      raw_title: sec.raw_title,
      tags: sec.own_tags,
      planning: sec.planning,
      properties: props,
      body,
      children: [],
    }
    while stack.length() > 0 && stack[stack.length() - 1].level >= node.level {
      let done = stack.pop().unwrap()
      if stack.length() == 0 {
        roots.push(done)
      } else {
        stack[stack.length() - 1].children.push(done)
      }
    }
    stack.push(node)
  }
  while stack.length() > 0 {
    let done = stack.pop().unwrap()
    if stack.length() == 0 {
      roots.push(done)
    } else {
      stack[stack.length() - 1].children.push(done)
    }
  }
  OrgDocument::{ title, author, date, keywords, preamble, headings: roots, }
}

///|
/// Parses an Org document into a `v0.1.1`-compatible `OrgDocument` AST.
pub fn parse(input : String) -> OrgDocument {
  cst_to_document(parse_cst(input))
}

///|
/// Parses an Org document into a unified `Analysis` snapshot backed by `CstDoc`.
pub fn analyze(input : String) -> Analysis {
  let cst = parse_cst(input)
  let document = cst_to_document(cst)
  Analysis::{
    source: input,
    cst,
    document,
    line_index: cst.buf.lines,
    workflow: cst.workflow,
    workflow_lines: cst.workflow_lines,
    file_properties: cst.file_properties,
    file_tags: cst.file_tags,
    filetag_lines: cst.filetag_lines,
    headings: cst.sections,
    links: cst.links,
    diagnostics: cst.diagnostics,
    source_hash: cst.buf.source_hash,
  }
}

///|
/// Parses a sequence of non-heading section lines into `Block` AST nodes.
pub fn parse_blocks(lines : Array[String]) -> Array[Block] {
  if lines.length() == 0 {
    return []
  }
  let sb = StringBuilder()
  for i = 0; i < lines.length(); i = i + 1 {
    if i > 0 {
      sb.write_char('\n')
    }
    sb.write_string(lines[i])
  }
  let joined = sb.to_string()
  let cst = parse_cst(joined)
  let out : Array[Block] = []
  for el in cst.preamble {
    cst_element_to_blocks(joined, el, out)
  }
  out
}
