///|
fn parse_time_unit_cu(cu : Int32) -> TimeUnit? {
  match cu {
    104 => Some(Hour) // 'h'
    100 => Some(Day) // 'd'
    119 => Some(Week) // 'w'
    109 => Some(Month) // 'm'
    121 => Some(Year) // 'y'
    _ => None
  }
}

///|
fn format_time_unit(u : TimeUnit) -> String {
  match u {
    Hour => "h"
    Day => "d"
    Week => "w"
    Month => "m"
    Year => "y"
  }
}

///|
/// Returns the number of days in a Gregorian calendar month, accounting for leap years.
pub fn days_in_month(year : Int32, month : Int32) -> Int32 {
  match month {
    1 | 3 | 5 | 7 | 8 | 10 | 12 => 31
    4 | 6 | 9 | 11 => 30
    2 => {
      let is_leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
      if is_leap {
        29
      } else {
        28
      }
    }
    _ => 0
  }
}

///|
fn is_valid_day_name_span(s : String, lo : Int32, hi : Int32) -> Bool {
  if lo >= hi {
    return false
  }
  let mut i = lo
  while i < hi {
    let (cp, w) = decode_utf16_at(s, i, hi)
    let ok = (cp >= 97 && cp <= 122) ||
      (cp >= 65 && cp <= 90) ||
      cp == 46 ||
      cp > 127
    if !ok {
      return false
    }
    i = i + w
  }
  true
}

///|
fn parse_repeater_span(s : String, lo : Int32, hi : Int32) -> Repeater? {
  if hi - lo < 3 {
    return None
  }
  let c0 = cu_at(s, lo)
  let c1 = cu_at(s, lo + 1)
  let (kind, idx) = if c0 == 43 && c1 == 43 {
    (CatchUp, lo + 2)
  } else if c0 == 46 && c1 == 43 {
    (Restart, lo + 2)
  } else if c0 == 43 {
    (Cumulative, lo + 1)
  } else {
    return None
  }
  if idx >= hi - 1 {
    return None
  }
  match
    (parse_uint32_span(s, idx, hi - 1), parse_time_unit_cu(cu_at(s, hi - 1))) {
    (Some(v), Some(u)) if v > 0 => Some(Repeater::{ kind, value: v, unit: u, })
    _ => None
  }
}

///|
fn parse_warning_span(s : String, lo : Int32, hi : Int32) -> (Int32, TimeUnit)? {
  // Single-dash `-Nd` only so AST round-trips losslessly.
  if hi - lo < 3 || cu_at(s, lo) != 45 || cu_at(s, lo + 1) == 45 {
    return None
  }
  match
    (parse_uint32_span(s, lo + 1, hi - 1), parse_time_unit_cu(cu_at(s, hi - 1))) {
    (Some(v), Some(u)) if v > 0 => Some((v, u))
    _ => None
  }
}

///|
fn parse_hhmm_span(s : String, lo : Int32, hi : Int32) -> (Int32, Int32)? {
  if hi - lo != 5 || cu_at(s, lo + 2) != 58 {
    return None
  }
  match (parse_uint32_span(s, lo, lo + 2), parse_uint32_span(s, lo + 3, hi)) {
    (Some(h), Some(m)) if h <= 23 && m <= 59 => Some((h, m))
    _ => None
  }
}

///|
/// Parses an Org timestamp directly from UTF-16 slice `s[lo..hi]`.
/// Strictly validates Gregorian dates, HH:MM bounds, and rejects overflow/unknown tokens.
fn parse_timestamp_span(s : String, lo : Int32, hi : Int32) -> Timestamp? {
  let sp = trim_span(s, lo, hi)
  let a = sp.start
  let b = sp.end
  if b - a < 12 {
    return None
  }
  let open = cu_at(s, a)
  let close = cu_at(s, b - 1)
  let active = if open == 60 && close == 62 {
    true
  } else if open == 91 && close == 93 {
    false
  } else {
    return None
  }
  let inner = trim_span(s, a + 1, b - 1)
  let tokens = split_ws_spans(s, inner.start, inner.end)
  if tokens.length() == 0 {
    return None
  }
  let dt = tokens[0]
  if dt.end - dt.start != 10 ||
    cu_at(s, dt.start + 4) != 45 ||
    cu_at(s, dt.start + 7) != 45 {
    return None
  }
  let (year, month, day) = match
    (
      parse_uint32_span(s, dt.start, dt.start + 4),
      parse_uint32_span(s, dt.start + 5, dt.start + 7),
      parse_uint32_span(s, dt.start + 8, dt.start + 10),
    ) {
    (Some(y), Some(m), Some(d)) if m >= 1 &&
      m <= 12 &&
      d >= 1 &&
      d <= days_in_month(y, m) => (y, m, d)
    _ => return None
  }
  let mut day_name : String? = None
  let mut time_start : String? = None
  let mut time_end : String? = None
  let mut repeater : Repeater? = None
  let mut warning : (Int32, TimeUnit)? = None
  for i = 1; i < tokens.length(); i = i + 1 {
    let tok = tokens[i]
    let tlen = tok.end - tok.start
    if parse_repeater_span(s, tok.start, tok.end) is Some(rep) {
      if repeater is Some(_) {
        return None
      }
      repeater = Some(rep)
    } else if parse_warning_span(s, tok.start, tok.end) is Some(warn) {
      if warning is Some(_) {
        return None
      }
      warning = Some(warn)
    } else if tlen == 11 &&
      cu_at(s, tok.start + 5) == 45 &&
      parse_hhmm_span(s, tok.start, tok.start + 5) is Some(_) &&
      parse_hhmm_span(s, tok.start + 6, tok.end) is Some(_) {
      if time_start is Some(_) {
        return None
      }
      time_start = Some(slice_range(s, tok.start, tok.start + 5))
      time_end = Some(slice_range(s, tok.start + 6, tok.end))
    } else if parse_hhmm_span(s, tok.start, tok.end) is Some(_) {
      if time_start is Some(_) {
        return None
      }
      time_start = Some(slice_range(s, tok.start, tok.end))
    } else if day_name is None &&
      time_start is None &&
      repeater is None &&
      warning is None &&
      is_valid_day_name_span(s, tok.start, tok.end) {
      day_name = Some(slice_range(s, tok.start, tok.end))
    } else {
      return None
    }
  }
  Some(Timestamp::{
    active,
    year,
    month,
    day,
    day_name,
    time_start,
    time_end,
    repeater,
    warning,
  })
}

///|
/// Parses an Org timestamp such as `<2026-12-25 Fri 14:00-15:30 +1w -2d>`.
pub fn parse_timestamp(input : String) -> Timestamp? {
  parse_timestamp_span(input, 0, input.length())
}

///|
/// Formats a structured `Timestamp` back into canonical Org-mode syntax.
pub fn format_timestamp(ts : Timestamp) -> String {
  let sb = StringBuilder()
  sb.write_char(if ts.active { '<' } else { '[' })
  sb.write_string(pad_int(ts.year, 4))
  sb.write_char('-')
  sb.write_string(pad_int(ts.month, 2))
  sb.write_char('-')
  sb.write_string(pad_int(ts.day, 2))
  match ts.day_name {
    Some(dn) => {
      sb.write_char(' ')
      sb.write_string(dn)
    }
    None => ()
  }
  match ts.time_start {
    Some(start) => {
      sb.write_char(' ')
      sb.write_string(start)
      match ts.time_end {
        Some(end) => {
          sb.write_char('-')
          sb.write_string(end)
        }
        None => ()
      }
    }
    None => ()
  }
  match ts.repeater {
    Some(rep) => {
      sb.write_char(' ')
      let prefix = match rep.kind {
        Cumulative => "+"
        CatchUp => "++"
        Restart => ".+"
      }
      sb.write_string(prefix)
      sb.write_string(rep.value.to_string())
      sb.write_string(format_time_unit(rep.unit))
    }
    None => ()
  }
  match ts.warning {
    Some((val, unit)) => {
      sb.write_string(" -")
      sb.write_string(val.to_string())
      sb.write_string(format_time_unit(unit))
    }
    None => ()
  }
  sb.write_char(if ts.active { '>' } else { ']' })
  sb.to_string()
}

///|
/// Parses a planning line (`SCHEDULED:`, `DEADLINE:`, `CLOSED:`) from `s[lo..hi]`.
/// Rejects duplicate keys so repeaters are never silently overwritten.
fn parse_planning_span(
  s : String,
  lo : Int32,
  hi : Int32,
) -> (Planning, Array[PlanningSlot])? {
  let sp = trim_span(s, lo, hi)
  let mut i = sp.start
  let end = sp.end
  let mut scheduled : Timestamp? = None
  let mut deadline : Timestamp? = None
  let mut closed : Timestamp? = None
  let slots : Array[PlanningSlot] = []
  while i < end {
    i = trim_left_hspace(s, i, end)
    if i >= end {
      break
    }
    let kw_start = i
    let kind = if starts_with_ci(s, i, end, "SCHEDULED:") {
      i = i + 10
      PlanningKind::Scheduled
    } else if starts_with_ci(s, i, end, "DEADLINE:") {
      i = i + 9
      PlanningKind::Deadline
    } else if starts_with_ci(s, i, end, "CLOSED:") {
      i = i + 7
      PlanningKind::Closed
    } else {
      return None
    }
    let kw_span = Span::{ start: kw_start, end: i, }
    i = trim_left_hspace(s, i, end)
    if i >= end {
      return None
    }
    let open = cu_at(s, i)
    let close = if open == 60 {
      62
    } else if open == 91 {
      93
    } else {
      return None
    }
    let ts_start = i
    i = i + 1
    while i < end && cu_at(s, i) != close {
      i = i + 1
    }
    if i >= end {
      return None
    }
    i = i + 1
    let ts_span = Span::{ start: ts_start, end: i, }
    match parse_timestamp_span(s, ts_start, i) {
      Some(ts) => {
        match kind {
          Scheduled => {
            if scheduled is Some(_) {
              return None
            }
            scheduled = Some(ts)
          }
          Deadline => {
            if deadline is Some(_) {
              return None
            }
            deadline = Some(ts)
          }
          Closed => {
            if closed is Some(_) {
              return None
            }
            closed = Some(ts)
          }
        }
        slots.push(PlanningSlot::{ kind, kw_span, ts_span, timestamp: ts, })
      }
      None => return None
    }
  }
  if slots.length() > 0 {
    Some((Planning::{ scheduled, deadline, closed, }, slots))
  } else {
    None
  }
}

///|
/// Parses a planning line (`SCHEDULED:`, `DEADLINE:`, `CLOSED:`).
pub fn parse_planning_line(line : String) -> Planning? {
  match parse_planning_span(line, 0, line.length()) {
    Some((p, _)) => Some(p)
    None => None
  }
}

///|
/// Formats a `Planning` struct back into a canonical Org planning line.
pub fn format_planning(p : Planning) -> String {
  let parts : Array[String] = []
  match p.closed {
    Some(ts) => parts.push("CLOSED: " + format_timestamp(ts))
    None => ()
  }
  match p.deadline {
    Some(ts) => parts.push("DEADLINE: " + format_timestamp(ts))
    None => ()
  }
  match p.scheduled {
    Some(ts) => parts.push("SCHEDULED: " + format_timestamp(ts))
    None => ()
  }
  let sb = StringBuilder()
  for i = 0; i < parts.length(); i = i + 1 {
    if i > 0 {
      sb.write_char(' ')
    }
    sb.write_string(parts[i])
  }
  sb.to_string()
}

///|
fn is_clock_line_span(s : String, lo : Int32, hi : Int32) -> Bool {
  let sp = trim_span(s, lo, hi)
  match_directive_span(s, sp.start, sp.end, "CLOCK:") is Some(_)
}

///|
fn civil_epoch_days64(year : Int32, month : Int32, day : Int32) -> Int64 {
  let y0 = year.to_int64() - (if month <= 2 { 1L } else { 0L })
  let era = if y0 >= 0L { y0 / 400L } else { (y0 - 399L) / 400L }
  let yoe = y0 - era * 400L
  let m64 = month.to_int64()
  let mp = if m64 > 2L { m64 - 3L } else { m64 + 9L }
  let doy = (153L * mp + 2L) / 5L + day.to_int64() - 1L
  let doe = yoe * 365L + yoe / 4L - yoe / 100L + doy
  era * 146097L + doe - 719468L
}

///|
fn timestamp_epoch_minutes64(ts : Timestamp) -> Int64? {
  let mins_in_day = match ts.time_start {
    None => 0L
    Some(hhmm) =>
      match parse_hhmm_span(hhmm, 0, hhmm.length()) {
        Some((h, m)) => h.to_int64() * 60L + m.to_int64()
        None => return None
      }
  }
  let days = civil_epoch_days64(ts.year, ts.month, ts.day)
  Some(days * 1440L + mins_in_day)
}

///|
/// Formats signed minutes as `H:MM` or `-H:MM`.
fn format_minutes_signed64(mins : Int64) -> String {
  let neg = mins < 0L
  let abs_m = if neg { -mins } else { mins }
  let h = abs_m / 60L
  let m = (abs_m % 60L).to_int()
  let m_str = if m < 10 { "0" + m.to_string() } else { m.to_string() }
  if neg {
    "-" + h.to_string() + ":" + m_str
  } else {
    h.to_string() + ":" + m_str
  }
}

///|
/// Parses `[-]H:MM` declared clock duration using Int64 arithmetic.
fn parse_declared_duration_span(s : String, lo : Int32, hi : Int32) -> Int64? {
  let sp = trim_span(s, lo, hi)
  let mut a = sp.start
  let b = sp.end
  if a >= b {
    return None
  }
  let neg = cu_at(s, a) == 45
  if neg {
    a = a + 1
  }
  let mut colon = -1
  for i = a; i < b; i = i + 1 {
    if cu_at(s, i) == 58 {
      colon = i
      break
    }
  }
  if colon <= a || colon + 1 >= b {
    return None
  }
  match (parse_uint64_span(s, a, colon), parse_uint64_span(s, colon + 1, b)) {
    (Some(h), Some(m)) if m < 60L => {
      if h > 153722867280912L {
        return None
      }
      let total = h * 60L + m
      Some(if neg { -total } else { total })
    }
    _ => None
  }
}

///|
/// Parses a `CLOCK:` line span into a `ClockRecord` and optional mismatch diagnostic message.
fn parse_clock_span(
  s : String,
  lo : Int32,
  hi : Int32,
  line_1based : Int32,
) -> (ClockRecord?, String?) {
  let sp = trim_span(s, lo, hi)
  let after_kw = match match_directive_span(s, sp.start, sp.end, "CLOCK:") {
    Some(idx) => trim_left_hspace(s, idx, sp.end)
    None => return (None, None)
  }
  if after_kw >= sp.end {
    return (None, None)
  }
  let open1 = cu_at(s, after_kw)
  let close1 = if open1 == 91 {
    93
  } else if open1 == 60 {
    62
  } else {
    return (None, None)
  }
  let mut i = after_kw + 1
  while i < sp.end && cu_at(s, i) != close1 {
    i = i + 1
  }
  if i >= sp.end {
    return (None, None)
  }
  let ts1_end = i + 1
  let start_ts = match parse_timestamp_span(s, after_kw, ts1_end) {
    Some(ts) => ts
    None => return (None, None)
  }
  let mut cur = ts1_end
  // Check closed clock `--[end]`
  if cur + 2 <= sp.end && cu_at(s, cur) == 45 && cu_at(s, cur + 1) == 45 {
    cur = cur + 2
    if cur >= sp.end {
      return (None, None)
    }
    let open2 = cu_at(s, cur)
    let close2 = if open2 == 91 {
      93
    } else if open2 == 60 {
      62
    } else {
      return (None, None)
    }
    let end_ts_start = cur
    cur = cur + 1
    while cur < sp.end && cu_at(s, cur) != close2 {
      cur = cur + 1
    }
    if cur >= sp.end {
      return (None, None)
    }
    let end_ts_end = cur + 1
    let end_ts = match parse_timestamp_span(s, end_ts_start, end_ts_end) {
      Some(ts) => ts
      None => return (None, None)
    }
    let computed_opt = match
      (timestamp_epoch_minutes64(start_ts), timestamp_epoch_minutes64(end_ts)) {
      (Some(a), Some(b)) => Some(b - a)
      _ => None
    }
    let mut declared_opt : Int64? = None
    let mut mismatch = false
    let mut diag_msg : String? = None
    let rest = trim_left_hspace(s, end_ts_end, sp.end)
    if rest + 2 <= sp.end && cu_at(s, rest) == 61 && cu_at(s, rest + 1) == 62 {
      // '=>'
      let decl_sp = trim_span(s, rest + 2, sp.end)
      let decl_raw = slice_range(s, decl_sp.start, decl_sp.end)
      match parse_declared_duration_span(s, decl_sp.start, decl_sp.end) {
        None => {
          mismatch = true
          diag_msg = Some(
            "Malformed CLOCK duration after '=>': '" + decl_raw + "'",
          )
        }
        Some(dmins) => {
          declared_opt = Some(dmins)
          match computed_opt {
            Some(cmins) if cmins < 0L || cmins != dmins => {
              mismatch = true
              diag_msg = Some(
                "CLOCK duration mismatch: declared " +
                decl_raw +
                ", computed " +
                format_minutes_signed64(cmins),
              )
            }
            _ => ()
          }
        }
      }
    } else {
      match computed_opt {
        Some(cmins) if cmins < 0L => {
          mismatch = true
          diag_msg = Some(
            "CLOCK end timestamp precedes start timestamp (" +
            format_minutes_signed64(cmins) +
            ")",
          )
        }
        _ => ()
      }
    }
    (
      Some(ClockRecord::{
        start: start_ts,
        end: Some(end_ts),
        declared_minutes: declared_opt,
        computed_minutes: computed_opt,
        mismatch,
        span: sp,
        line: line_1based,
      }),
      diag_msg,
    )
  } else {
    (
      Some(ClockRecord::{
        start: start_ts,
        end: None,
        declared_minutes: None,
        computed_minutes: None,
        mismatch: false,
        span: sp,
        line: line_1based,
      }),
      None,
    )
  }
}
