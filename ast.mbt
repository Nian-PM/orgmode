///|
/// Priority cookie attached to an Org heading (`[#A]`, `[#B]`, `[#C]`).
#derive(Eq, Debug)
pub(all) enum Priority {
  A
  B
  C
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
/// Single item inside an ordered or unordered Org list.
#derive(Eq, Debug)
pub(all) struct ListItem {
  bullet : String
  checkbox : CheckboxState?
  content : Array[Inline]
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
  FootnoteDef(label~ : String, content~ : Array[Inline])
}

///|
/// Hierarchical Org heading node with optional TODO keyword, priority, tags,
/// planning line, property drawer, body blocks, and nested child headings.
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
/// Top-level parsed Org-mode document.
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
