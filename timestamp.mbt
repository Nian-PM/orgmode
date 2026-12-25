///|
fn parse_time_unit(c : Char) -> TimeUnit? {
  match c {
    'h' => Some(Hour)
    'd' => Some(Day)
    'w' => Some(Week)
    'm' => Some(Month)
    'y' => Some(Year)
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
fn days_in_month(year : Int32, month : Int32) -> Int32 {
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
fn is_valid_day_name(tok : String) -> Bool {
  let cs = chars_of(tok)
  if cs.length() == 0 {
    return false
  }
  for c in cs {
    let ok = (c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') ||
      c == '.' ||
      c.to_int() > 127
    if !ok {
      return false
    }
  }
  true
}

///|
fn parse_repeater_token(tok : String) -> Repeater? {
  let cs = chars_of(tok)
  let n = cs.length()
  if n < 3 {
    return None
  }
  let (kind, idx) = if cs[0] == '+' && cs[1] == '+' {
    (CatchUp, 2)
  } else if cs[0] == '.' && cs[1] == '+' {
    (Restart, 2)
  } else if cs[0] == '+' {
    (Cumulative, 1)
  } else {
    return None
  }
  if idx >= n - 1 {
    return None
  }
  match (parse_uint_slice(cs, idx, n - 1), parse_time_unit(cs[n - 1])) {
    (Some(v), Some(u)) if v > 0 => Some(Repeater::{ kind, value: v, unit: u, })
    _ => None
  }
}

///|
fn parse_warning_token(tok : String) -> (Int32, TimeUnit)? {
  let cs = chars_of(tok)
  let n = cs.length()
  // Only accept single-dash `-Nd` warnings so AST round-trips losslessly
  if n < 3 || cs[0] != '-' || cs[1] == '-' {
    return None
  }
  match (parse_uint_slice(cs, 1, n - 1), parse_time_unit(cs[n - 1])) {
    (Some(v), Some(u)) if v > 0 => Some((v, u))
    _ => None
  }
}

///|
fn is_hhmm(s : String) -> Bool {
  let cs = chars_of(s)
  if cs.length() != 5 || cs[2] != ':' {
    return false
  }
  match (parse_uint_slice(cs, 0, 2), parse_uint_slice(cs, 3, 5)) {
    (Some(h), Some(m)) => h <= 23 && m <= 59
    _ => false
  }
}

///|
/// Parses an Org timestamp such as `<2026-12-25 Fri 14:00-15:30 +1w -2d>`
/// or an inactive timestamp `[2026-12-25 Fri]`.
/// Strictly validates Gregorian calendar dates, HH:MM bounds, and rejects unknown tokens.
pub fn parse_timestamp(input : String) -> Timestamp? {
  let s = trim_str(input)
  let cs = chars_of(s)
  let n = cs.length()
  if n < 12 {
    return None
  }
  let active = if cs[0] == '<' && cs[n - 1] == '>' {
    true
  } else if cs[0] == '[' && cs[n - 1] == ']' {
    false
  } else {
    return None
  }
  let inner = trim_str(slice_str(cs, 1, n - 1))
  let tokens = split_whitespace(inner)
  if tokens.length() == 0 {
    return None
  }
  // Parse YYYY-MM-DD with real calendar validation
  let dcs = chars_of(tokens[0])
  if dcs.length() != 10 || dcs[4] != '-' || dcs[7] != '-' {
    return None
  }
  let (year, month, day) = match
    (
      parse_uint_slice(dcs, 0, 4),
      parse_uint_slice(dcs, 5, 7),
      parse_uint_slice(dcs, 8, 10),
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
    let tcs = chars_of(tok)
    if parse_repeater_token(tok) is Some(rep) {
      if repeater is Some(_) {
        return None
      }
      repeater = Some(rep)
    } else if parse_warning_token(tok) is Some(warn) {
      if warning is Some(_) {
        return None
      }
      warning = Some(warn)
    } else if tcs.length() == 11 &&
      tcs[5] == '-' &&
      is_hhmm(slice_str(tcs, 0, 5)) &&
      is_hhmm(slice_str(tcs, 6, 11)) {
      if time_start is Some(_) {
        return None
      }
      time_start = Some(slice_str(tcs, 0, 5))
      time_end = Some(slice_str(tcs, 6, 11))
    } else if is_hhmm(tok) {
      if time_start is Some(_) {
        return None
      }
      time_start = Some(tok)
    } else if day_name is None &&
      time_start is None &&
      repeater is None &&
      warning is None &&
      is_valid_day_name(tok) {
      day_name = Some(tok)
    } else {
      // Reject malformed time (e.g., 25:99), overflowed repeaters, or extraneous tokens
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
/// Parses a planning line (`SCHEDULED:`, `DEADLINE:`, `CLOSED:`) containing one
/// or more Org timestamps.
pub fn parse_planning_line(line : String) -> Planning? {
  let cs = chars_of(trim_str(line))
  let n = cs.length()
  let mut i = 0
  let mut scheduled : Timestamp? = None
  let mut deadline : Timestamp? = None
  let mut closed : Timestamp? = None
  let mut found = false
  while i < n {
    while i < n && is_hspace(cs[i]) {
      i = i + 1
    }
    if i >= n {
      break
    }
    let kind = if match_ci_at(cs, i, "SCHEDULED:") {
      i = i + 10
      0
    } else if match_ci_at(cs, i, "DEADLINE:") {
      i = i + 9
      1
    } else if match_ci_at(cs, i, "CLOSED:") {
      i = i + 7
      2
    } else {
      return None
    }
    while i < n && is_hspace(cs[i]) {
      i = i + 1
    }
    if i >= n {
      return None
    }
    let open = cs[i]
    let close = if open == '<' {
      '>'
    } else if open == '[' {
      ']'
    } else {
      return None
    }
    let start = i
    i = i + 1
    while i < n && cs[i] != close {
      i = i + 1
    }
    if i >= n {
      return None
    }
    i = i + 1
    let ts_str = slice_str(cs, start, i)
    match parse_timestamp(ts_str) {
      Some(ts) => {
        found = true
        if kind == 0 {
          scheduled = Some(ts)
        } else if kind == 1 {
          deadline = Some(ts)
        } else {
          closed = Some(ts)
        }
      }
      None => return None
    }
  }
  if found {
    Some(Planning::{ scheduled, deadline, closed, })
  } else {
    None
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
