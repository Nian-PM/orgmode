///|
/// Priority cookie attached to an Org heading (`[#A]`, `[#B]`, `[#C]`).
#derive(Eq, Debug)
pub(all) enum Priority {
  A
  B
  C
}

///|
pub impl ToJson for Priority with fn to_json(self) {
  match self {
    A => Json::string("A")
    B => Json::string("B")
    C => Json::string("C")
  }
}

///|
/// Checkbox state inside an Org plain list item (`[ ]`, `[X]`, `[-]`).
#derive(Eq, Debug)
pub(all) enum CheckboxState {
  Unchecked
  Checked
  Partial
}

///|
/// Repeater mode on an Org timestamp (`+`, `++`, `.+`).
#derive(Eq, Debug)
pub(all) enum RepeaterKind {
  Cumulative
  CatchUp
  Restart
}

///|
/// Time unit for repeaters and warning delays (`h`, `d`, `w`, `m`, `y`).
#derive(Eq, Debug)
pub(all) enum TimeUnit {
  Hour
  Day
  Week
  Month
  Year
}

///|
/// Structured Org repeater specification such as `+1w`, `++2d`, or `.+1m`.
#derive(Eq, Debug)
pub(all) struct Repeater {
  kind : RepeaterKind
  value : Int32
  unit : TimeUnit
}

///|
/// Structured Org timestamp (`<2026-12-25 Fri 14:00-15:30 +1w>` or `[2026-12-25 Fri]`).
#derive(Eq, Debug)
pub(all) struct Timestamp {
  active : Bool
  year : Int32
  month : Int32
  day : Int32
  day_name : String?
  time_start : String?
  time_end : String?
  repeater : Repeater?
  warning : (Int32, TimeUnit)?
}

///|
/// Planning line immediately following a heading (`SCHEDULED:`, `DEADLINE:`, `CLOSED:`).
#derive(Eq, Debug)
pub(all) struct Planning {
  scheduled : Timestamp?
  deadline : Timestamp?
  closed : Timestamp?
}

///|
/// Inline Org markup AST node.
#derive(Eq, Debug)
pub(all) enum Inline {
  Text(String)
  Bold(Array[Inline])
  Italic(Array[Inline])
  Underline(Array[Inline])
  Strike(Array[Inline])
  Code(String)
  Verbatim(String)
  Link(target~ : String, description~ : String?)
  InlineTimestamp(Timestamp)
  FootnoteRef(String)
}

///|
/// Single item inside an ordered, unordered, or description Org list.
#derive(Eq, Debug)
pub(all) struct ListItem {
  bullet : String
  checkbox : CheckboxState?
  term : Array[Inline]?
  content : Array[Inline]
  children : Array[Block]
}

///|
/// Single row inside an Org table: either a data row or a horizontal rule (`|---+---|`).
#derive(Eq, Debug)
pub(all) enum TableRow {
  Cells(Array[String])
  Separator
}

///|
/// Block-level AST element within a section or top-level preamble.
#derive(Eq, Debug)
pub(all) enum Block {
  Paragraph(Array[Inline])
  SrcBlock(language~ : String, args~ : String, code~ : String)
  QuoteBlock(Array[Block])
  ExampleBlock(String)
  List(ordered~ : Bool, items~ : Array[ListItem])
  Table(Array[TableRow])
  HorizontalRule
  Keyword(key~ : String, value~ : String)
  Comment(String)
  CommentBlock(String)
  VerseBlock(String)
  ExportBlock(backend~ : String, content~ : String)
  SpecialBlock(name~ : String, children~ : Array[Block])
  PropertyDrawer(Array[(String, String)])
  Drawer(name~ : String, content~ : String)
  FootnoteDef(label~ : String, content~ : Array[Inline])
}

///|
/// Parsed components of a single Org heading line (`*+ [TODO] [#P] Title :tags:`).
#derive(Eq, Debug)
pub(all) struct HeadingHeader {
  level : Int32
  todo : String?
  priority : Priority?
  raw_title : String
  title : Array[Inline]
  tags : Array[String]
}

///|
/// Hierarchical Org heading node (`v0.1.1`-compatible value AST).
#derive(Eq, Debug)
pub(all) struct Heading {
  level : Int32
  todo : String?
  priority : Priority?
  title : Array[Inline]
  raw_title : String
  tags : Array[String]
  planning : Planning?
  properties : Array[(String, String)]
  body : Array[Block]
  children : Array[Heading]
}

///|
/// Top-level parsed Org-mode document (`v0.1.1`-compatible value AST).
#derive(Eq, Debug)
pub(all) struct OrgDocument {
  title : String?
  author : String?
  date : String?
  keywords : Array[(String, String)]
  preamble : Array[Block]
  headings : Array[Heading]
}

///|
/// Flattened agenda task view returned by query helpers.
#derive(Eq, Debug)
pub(all) struct AgendaItem {
  level : Int32
  todo : String?
  priority : Priority?
  title : String
  tags : Array[String]
  planning : Planning?
  path : Array[String]
}

///|
/// Table-of-contents outline entry.
#derive(Eq, Debug)
pub(all) struct TocEntry {
  level : Int32
  title : String
  todo : String?
  tags : Array[String]
}

///|
/// Classification of a heading's TODO keyword under a `WorkflowConfig`.
#derive(Eq, Debug)
pub(all) enum TodoState {
  Open
  Done
  Unconfigured
}

///|
pub impl ToJson for TodoState with fn to_json(self) {
  match self {
    Open => Json::string("open")
    Done => Json::string("done")
    Unconfigured => Json::string("unconfigured")
  }
}

///|
/// Document TODO workflow keywords split into active (before `|`) and done (after `|`).
#derive(Eq, Debug)
pub(all) struct WorkflowConfig {
  active : Array[String]
  done : Array[String]
}

///|
pub impl ToJson for WorkflowConfig with fn to_json(self) {
  let obj : Map[String, Json] = Map([])
  obj["active"] = @json.to_json(self.active)
  obj["done"] = @json.to_json(self.done)
  Json::object(obj)
}

///|
/// Severity level for a structured analysis diagnostic.
#derive(Eq, Debug)
pub(all) enum DiagnosticSeverity {
  Error
  Warning
  Info
}

///|
pub impl ToJson for DiagnosticSeverity with fn to_json(self) {
  match self {
    Error => Json::string("error")
    Warning => Json::string("warning")
    Info => Json::string("info")
  }
}

///|
/// Machine-readable diagnostic category for Org syntax and semantic checks.
#derive(Eq, Debug)
pub(all) enum DiagnosticCode {
  UnclosedBlock
  MalformedPropertyDrawer
  DuplicateId
  InvalidTimestamp
  WorkflowConflict
  EmptyHeadingTitle
  ClockMismatch
}

///|
pub impl ToJson for DiagnosticCode with fn to_json(self) {
  match self {
    UnclosedBlock => Json::string("unclosed_block")
    MalformedPropertyDrawer => Json::string("malformed_property_drawer")
    DuplicateId => Json::string("duplicate_id")
    InvalidTimestamp => Json::string("invalid_timestamp")
    WorkflowConflict => Json::string("workflow_conflict")
    EmptyHeadingTitle => Json::string("empty_heading_title")
    ClockMismatch => Json::string("clock_mismatch")
  }
}

///|
/// Structured source diagnostic with UTF-16 span and 1-based line number.
#derive(Eq, Debug)
pub(all) struct Diagnostic {
  severity : DiagnosticSeverity
  code : DiagnosticCode
  message : String
  span : Span
  line : Int32
}

///|
pub impl ToJson for Diagnostic with fn to_json(self) {
  let obj : Map[String, Json] = Map([])
  obj["severity"] = @json.to_json(self.severity)
  obj["code"] = @json.to_json(self.code)
  obj["message"] = Json::string(self.message)
  obj["line"] = Json::number(self.line.to_double())
  obj["span"] = @json.to_json(self.span)
  Json::object(obj)
}

///|
/// Provenance of an effective tag on a heading.
#derive(Eq, Debug)
pub(all) enum TagOrigin {
  Own
  Inherited(Int32)
  FileTag
}

///|
pub impl ToJson for TagOrigin with fn to_json(self) {
  let obj : Map[String, Json] = Map([])
  match self {
    Own => obj["kind"] = Json::string("own")
    Inherited(idx) => {
      obj["kind"] = Json::string("inherited")
      obj["from_heading_index"] = Json::number(idx.to_double())
    }
    FileTag => obj["kind"] = Json::string("file_tag")
  }
  Json::object(obj)
}

///|
/// Affiliated/positional keyword (`#+NAME:`, `#+CAPTION:`, `#+ATTR_*`, etc.)
/// stored directly on the target CST element with its exact source span.
#derive(Eq, Debug)
pub(all) struct AffiliatedKw {
  key : String
  value : String
  line_span : Span
  full_span : Span
}

///|
/// Single `:KEY: value` slot inside a `:PROPERTIES:` drawer with exact UTF-16 spans.
#derive(Eq, Debug)
pub(all) struct PropSlot {
  key : String
  value : String
  key_span : Span
  value_span : Span
  full_span : Span
  line : Int32
}

///|
/// Parsed `CLOCK:` entry stored directly inside the lossless CST.
#derive(Eq, Debug)
pub(all) struct ClockRecord {
  start : Timestamp
  end : Timestamp?
  declared_minutes : Int64?
  computed_minutes : Int64?
  mismatch : Bool
  span : Span
  line : Int32
}

///|
/// Kind of planning keyword inside a heading planning line.
#derive(Eq, Debug)
pub(all) enum PlanningKind {
  Scheduled
  Deadline
  Closed
}

///|
/// Single planning entry (`SCHEDULED:`, `DEADLINE:`, `CLOSED:`) with exact spans.
#derive(Eq, Debug)
pub(all) struct PlanningSlot {
  kind : PlanningKind
  kw_span : Span
  ts_span : Span
  timestamp : Timestamp
}

///|
/// Exact semantic category of a link extracted during CST parsing.
#derive(Eq, Debug)
pub(all) enum LinkKind {
  Id(String)
  CustomId(String)
  File(String)
  External(String)
  Internal(String)
}

///|
/// Indexed link reference (supports Org-roam `id:` graph & backlink queries).
#derive(Eq, Debug)
pub(all) struct OrgLink {
  target : String
  description : String?
  kind : LinkKind
  line : Int32
  heading_index : Int32?
}

///|
/// Lossless CST element node whose `full_span` covers exact source code units
/// (including any attached `affiliated` keyword lines and trailing line ending).
#derive(Eq, Debug)
pub(all) struct CstElement {
  full_span : Span
  affiliated : Array[AffiliatedKw]
  kind : CstElementKind
}

///|
/// Payload variants of a lossless `CstElement`.
#derive(Eq, Debug)
pub(all) enum CstElementKind {
  BlankLines
  Paragraph(Array[Inline])
  Src(language~ : String, args~ : String, body_span~ : Span, closed~ : Bool)
  Example(body_span~ : Span, closed~ : Bool)
  CommentBlk(body_span~ : Span, closed~ : Bool)
  Verse(body_span~ : Span, closed~ : Bool)
  Export(backend~ : String, body_span~ : Span, closed~ : Bool)
  Quote(
    open_span~ : Span,
    children~ : Array[CstElement],
    close_span~ : Span?,
    closed~ : Bool,
  )
  Special(
    name~ : String,
    open_span~ : Span,
    children~ : Array[CstElement],
    close_span~ : Span,
  )
  PropertyDrawer(Array[PropSlot])
  Drawer(name~ : String, body_span~ : Span, clocks~ : Array[ClockRecord])
  Clock(ClockRecord)
  Table(rows~ : Array[TableRow], has_repeater~ : Bool)
  List(ordered~ : Bool, items~ : Array[ListItem])
  HorizontalRule
  Keyword(key~ : String, value~ : String)
  CommentLine(String)
  FootnoteDef(label~ : String, content~ : Array[Inline])
}

///|
/// Exact UTF-16 source spans for a heading, its headline slots, planning line,
/// property drawer, and this heading's own section range (up to the next heading
/// of any level or EOF, excluding child headings).
#derive(Eq, Debug)
pub(all) struct HeadingLocation {
  full_span : Span
  headline_span : Span
  stars_span : Span
  todo_span : Span?
  priority_span : Span?
  title_span : Span
  tags_span : Span?
  planning_span : Span?
  properties_span : Span?
  line : Int32
}

///|
/// Flat pre-order heading section inside the lossless `CstDoc`.
#derive(Eq, Debug)
pub(all) struct CstSection {
  index : Int32
  parent_index : Int32?
  headline_full_span : Span
  planning_full_span : Span?
  planning_slots : Array[PlanningSlot]
  planning : Planning?
  invalid_planning_line : Int32?
  prop_drawer_full_span : Span?
  prop_slots : Array[PropSlot]
  body : Array[CstElement]
  clocks : Array[ClockRecord]
  location : HeadingLocation
  level : Int32
  todo : String?
  todo_state : TodoState?
  priority : Priority?
  raw_title : String
  title : Array[Inline]
  own_tags : Array[String]
  effective_tags : Array[String]
  tag_sources : Array[(String, TagOrigin)]
  is_commented : Bool
  is_archived : Bool
  id : String?
  custom_id : String?
  path : Array[String]
  has_repeater : Bool
  has_logbook : Bool
}

///|
/// Byte-exact lossless Concrete Syntax Tree (CST) and single source of truth
/// for all parsing, analysis, querying, diffing, surgical editing, and rendering.
#derive(Eq, Debug)
pub(all) struct CstDoc {
  buf : SourceBuf
  workflow : WorkflowConfig
  workflow_lines : Array[(String, Int32)]
  file_properties : Array[PropSlot]
  file_tags : Array[String]
  filetag_lines : Array[(String, Int32)]
  preamble : Array[CstElement]
  sections : Array[CstSection]
  links : Array[OrgLink]
  diagnostics : Array[Diagnostic]
}

///|
/// Unified analysis view bundling the lossless `CstDoc`, compatible `OrgDocument`
/// AST, and convenient top-level metadata fields.
#derive(Eq, Debug)
pub(all) struct Analysis {
  source : String
  cst : CstDoc
  document : OrgDocument
  line_index : LineIndex
  workflow : WorkflowConfig
  workflow_lines : Array[(String, Int32)]
  file_properties : Array[PropSlot]
  file_tags : Array[String]
  filetag_lines : Array[(String, Int32)]
  headings : Array[CstSection]
  links : Array[OrgLink]
  diagnostics : Array[Diagnostic]
  source_hash : String
}

///|
fn write_cst_element_source(
  src : String,
  el : CstElement,
  sb : StringBuilder,
) -> Unit {
  match el.kind {
    Quote(open_span~, children~, close_span~, ..) => {
      for ak in el.affiliated {
        if ak.full_span.end > ak.full_span.start {
          sb.write_string(
            slice_range(src, ak.full_span.start, ak.full_span.end),
          )
        }
      }
      if open_span.end > open_span.start {
        sb.write_string(slice_range(src, open_span.start, open_span.end))
      }
      for child in children {
        write_cst_element_source(src, child, sb)
      }
      match close_span {
        Some(cs) =>
          if cs.end > cs.start {
            sb.write_string(slice_range(src, cs.start, cs.end))
          }
        None => ()
      }
    }
    Special(open_span~, children~, close_span~, ..) => {
      for ak in el.affiliated {
        if ak.full_span.end > ak.full_span.start {
          sb.write_string(
            slice_range(src, ak.full_span.start, ak.full_span.end),
          )
        }
      }
      if open_span.end > open_span.start {
        sb.write_string(slice_range(src, open_span.start, open_span.end))
      }
      for child in children {
        write_cst_element_source(src, child, sb)
      }
      if close_span.end > close_span.start {
        sb.write_string(slice_range(src, close_span.start, close_span.end))
      }
    }
    _ =>
      if el.full_span.end > el.full_span.start {
        sb.write_string(slice_range(src, el.full_span.start, el.full_span.end))
      }
  }
}

///|
/// Reconstructs the exact original source string from the lossless CST.
/// Satisfies `parse_cst(src).to_source() == src` for every input string.
pub fn CstDoc::to_source(self : CstDoc) -> String {
  let src = self.buf.source
  let sb = StringBuilder()
  for el in self.preamble {
    write_cst_element_source(src, el, sb)
  }
  for sec in self.sections {
    sb.write_string(
      slice_range(src, sec.headline_full_span.start, sec.headline_full_span.end),
    )
    match sec.planning_full_span {
      Some(sp) => sb.write_string(slice_range(src, sp.start, sp.end))
      None => ()
    }
    match sec.prop_drawer_full_span {
      Some(sp) => sb.write_string(slice_range(src, sp.start, sp.end))
      None => ()
    }
    for el in sec.body {
      write_cst_element_source(src, el, sb)
    }
  }
  sb.to_string()
}
