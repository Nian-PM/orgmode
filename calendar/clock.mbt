///|
/// Per-heading clock aggregation entry with own and rolled-up subtree totals.
#derive(Eq, Debug)
pub(all) struct HeadingClockSummary {
  level : Int32
  title : String
  own_minutes : Int64
  subtree_minutes : Int64
  entries : Array[@orgmode.ClockRecord]
  open_clocks : Int32
  mismatch_count : Int32
}

///|
/// Document-wide clock report derived from `CstDoc.sections`.
#derive(Eq, Debug)
pub(all) struct ClockReport {
  total_minutes : Int64
  open_clocks : Int32
  mismatch_count : Int32
  headings : Array[HeadingClockSummary]
}

///|
fn opt_int64_json(opt : Int64?) -> Json {
  match opt {
    Some(v) => Json::number(v.to_double())
    None => Json::null()
  }
}

///|
fn clock_record_json(rec : @orgmode.ClockRecord) -> Json {
  let o : Map[String, Json] = Map([])
  o["start"] = @orgmode.timestamp_to_json(rec.start)
  o["end"] = match rec.end {
    Some(ts) => @orgmode.timestamp_to_json(ts)
    None => Json::null()
  }
  o["declared_minutes"] = opt_int64_json(rec.declared_minutes)
  o["computed_minutes"] = opt_int64_json(rec.computed_minutes)
  o["mismatch"] = Json::boolean(rec.mismatch)
  o["span"] = @json.to_json(rec.span)
  o["line"] = Json::number(rec.line.to_double())
  Json::object(o)
}

///|
pub impl @json.ToJson for HeadingClockSummary with fn to_json(self) {
  let o : Map[String, Json] = Map([])
  o["level"] = Json::number(self.level.to_double())
  o["title"] = Json::string(self.title)
  o["own_minutes"] = Json::number(self.own_minutes.to_double())
  o["subtree_minutes"] = Json::number(self.subtree_minutes.to_double())
  o["formatted_own"] = Json::string(format_minutes_hm(self.own_minutes))
  o["formatted_subtree"] = Json::string(format_minutes_hm(self.subtree_minutes))
  let entries : Array[Json] = []
  for rec in self.entries {
    entries.push(clock_record_json(rec))
  }
  o["entries"] = Json::array(entries)
  o["open_clocks"] = Json::number(self.open_clocks.to_double())
  o["mismatch_count"] = Json::number(self.mismatch_count.to_double())
  Json::object(o)
}

///|
pub impl @json.ToJson for ClockReport with fn to_json(self) {
  let o : Map[String, Json] = Map([])
  o["total_minutes"] = Json::number(self.total_minutes.to_double())
  o["formatted_total"] = Json::string(format_minutes_hm(self.total_minutes))
  o["open_clocks"] = Json::number(self.open_clocks.to_double())
  o["mismatch_count"] = Json::number(self.mismatch_count.to_double())
  let hs : Array[Json] = []
  for h in self.headings {
    hs.push(@json.to_json(h))
  }
  o["headings"] = Json::array(hs)
  Json::object(o)
}

///|
/// Formats signed `Int64` minutes as `H:MM` (supports negative values and >24h totals).
pub fn format_minutes_hm(minutes : Int64) -> String {
  let raw_h = minutes / 60L
  let raw_m = minutes % 60L
  let h = if raw_h < 0L { -raw_h } else { raw_h }
  let m = if raw_m < 0L { -raw_m } else { raw_m }
  let core = h.to_string() + ":" + pad_digits(m, 2)
  if minutes < 0L {
    "-" + core
  } else {
    core
  }
}

///|
fn record_minutes(rec : @orgmode.ClockRecord) -> Int64 {
  match (rec.end, rec.computed_minutes, rec.declared_minutes) {
    (None, _, _) => 0L
    (Some(_), Some(m), _) => m
    (Some(_), None, Some(m)) => m
    (Some(_), None, None) => 0L
  }
}

///|
/// Builds a `ClockReport` directly from `cst.sections` and `sec.clocks` with bottom-up rollup.
pub fn extract_clock_report_cst(cst : @orgmode.CstDoc) -> ClockReport {
  let n = cst.sections.length()
  let own : Array[Int64] = Array::make(n, 0L)
  let subtree : Array[Int64] = Array::make(n, 0L)
  let opens : Array[Int32] = Array::make(n, 0)
  let mismatches : Array[Int32] = Array::make(n, 0)
  let mut total_minutes = 0L
  let mut total_open = 0
  let mut total_mismatch = 0
  for i = 0; i < n; i = i + 1 {
    for rec in cst.sections[i].clocks {
      if rec.end is None {
        opens[i] = opens[i] + 1
      } else {
        own[i] = own[i] + record_minutes(rec)
      }
      if rec.mismatch {
        mismatches[i] = mismatches[i] + 1
      }
    }
    subtree[i] = own[i]
    total_minutes = total_minutes + own[i]
    total_open = total_open + opens[i]
    total_mismatch = total_mismatch + mismatches[i]
  }
  for i = n - 1; i >= 0; i = i - 1 {
    match cst.sections[i].parent_index {
      Some(p) if p >= 0 && p < i => subtree[p] = subtree[p] + subtree[i]
      _ => ()
    }
  }
  let headings : Array[HeadingClockSummary] = []
  for i = 0; i < n; i = i + 1 {
    let sec = cst.sections[i]
    headings.push(HeadingClockSummary::{
      level: sec.level,
      title: @orgmode.inlines_to_plain_text(sec.title),
      own_minutes: own[i],
      subtree_minutes: subtree[i],
      entries: sec.clocks,
      open_clocks: opens[i],
      mismatch_count: mismatches[i],
    })
  }
  ClockReport::{
    total_minutes,
    open_clocks: total_open,
    mismatch_count: total_mismatch,
    headings,
  }
}

///|
pub fn extract_clock_report(source : String) -> ClockReport {
  extract_clock_report_cst(@orgmode.parse_cst(source))
}

///|
fn escape_md_cell(s : String) -> String {
  let sb = StringBuilder()
  let n = s.length()
  let mut i = 0
  while i < n {
    let cu = s.code_unit_at(i).to_int()
    if cu == 124 {
      sb.write_string("\\|")
      i = i + 1
    } else if cu == 10 || cu == 13 {
      sb.write_char(' ')
      i = i + 1
    } else if cu >= 0xD800 && cu <= 0xDBFF && i + 1 < n {
      let lo = s.code_unit_at(i + 1).to_int()
      if lo >= 0xDC00 && lo <= 0xDFFF {
        let cp = 0x10000 + ((cu - 0xD800) << 10) + (lo - 0xDC00)
        sb.write_char(cp.unsafe_to_char())
        i = i + 2
      } else {
        sb.write_char('\u{FFFD}')
        i = i + 1
      }
    } else if cu >= 0xDC00 && cu <= 0xDFFF {
      sb.write_char('\u{FFFD}')
      i = i + 1
    } else {
      sb.write_char(cu.unsafe_to_char())
      i = i + 1
    }
  }
  sb.to_string()
}

///|
/// Renders a `ClockReport` as a GitHub-flavored Markdown clocktable.
pub fn render_clocktable_markdown(report : ClockReport) -> String {
  let sb = StringBuilder()
  sb.write_string("| Headline | Own | Subtree | Open | Mismatches |\n")
  sb.write_string("| :--- | ---: | ---: | ---: | ---: |\n")
  for h in report.headings {
    if h.entries.length() == 0 &&
      h.subtree_minutes == 0L &&
      h.open_clocks == 0 &&
      h.mismatch_count == 0 {
      continue
    }
    sb.write_string("| ")
    for _k = 1; _k < h.level; _k = _k + 1 {
      sb.write_string("  ")
    }
    sb.write_string(escape_md_cell(h.title))
    sb.write_string(" | " + format_minutes_hm(h.own_minutes))
    sb.write_string(" | " + format_minutes_hm(h.subtree_minutes))
    sb.write_string(" | " + h.open_clocks.to_string())
    sb.write_string(" | " + h.mismatch_count.to_string() + " |\n")
  }
  sb.write_string(
    "| **Total** | **" + format_minutes_hm(report.total_minutes) + "**",
  )
  sb.write_string(" | **" + format_minutes_hm(report.total_minutes) + "**")
  sb.write_string(" | " + report.open_clocks.to_string())
  sb.write_string(" | " + report.mismatch_count.to_string() + " |\n")
  sb.to_string()
}
