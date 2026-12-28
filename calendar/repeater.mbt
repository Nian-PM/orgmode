///|
const INT64_MAX : Int64 = 9223372036854775807L

///|
/// Expanded occurrence produced by `occurrences_in_range`.
#derive(Eq, Debug)
pub(all) struct Occurrence {
  date : Date
  timestamp : @orgmode.Timestamp
  is_projected_restart : Bool
}

///|
pub impl @json.ToJson for Occurrence with fn to_json(self) {
  let o : Map[String, Json] = Map([])
  o["date"] = @json.to_json(self.date)
  o["timestamp"] = @orgmode.timestamp_to_json(self.timestamp)
  o["formatted"] = Json::string(@orgmode.format_timestamp(self.timestamp))
  o["is_projected_restart"] = Json::boolean(self.is_projected_restart)
  Json::object(o)
}

///|
/// Due/schedule evaluation status of a planning line relative to a reference date.
#derive(Eq, Debug)
pub(all) enum DueStatus {
  Overdue(Int32)
  DueToday
  DueSoon(Int32)
  ScheduledToday
  ScheduledPast(Int32)
  Upcoming(Int32)
  Closed
  Unscheduled
}

///|
pub impl @json.ToJson for DueStatus with fn to_json(self) {
  let o : Map[String, Json] = Map([])
  let (status, days) = match self {
    Overdue(d) => ("overdue", Some(d))
    DueToday => ("due_today", Some(0))
    DueSoon(d) => ("due_soon", Some(d))
    ScheduledToday => ("scheduled_today", Some(0))
    ScheduledPast(d) => ("scheduled_past", Some(d))
    Upcoming(d) => ("upcoming", Some(d))
    Closed => ("closed", None)
    Unscheduled => ("unscheduled", None)
  }
  o["status"] = Json::string(status)
  match days {
    Some(d) => o["days"] = Json::number(d.to_double())
    None => ()
  }
  Json::object(o)
}

///|
fn checked_mul_pos64(a : Int64, b : Int64) -> Int64? {
  if a < 0L || b < 0L {
    None
  } else if a == 0L || b == 0L {
    Some(0L)
  } else if a > INT64_MAX / b {
    None
  } else {
    Some(a * b)
  }
}

///|
fn floor_div_1440(mins : Int64) -> Int64 {
  if mins >= 0L {
    mins / 1440L
  } else {
    (mins - 1439L) / 1440L
  }
}

///|
fn parse_hhmm_minutes(s : String) -> Int64? {
  if s.length() != 5 || s.code_unit_at(2).to_int() != 58 {
    return None
  }
  match
    (@orgmode.parse_uint32_ascii(s, 0, 2), @orgmode.parse_uint32_ascii(s, 3, 5)) {
    (Some(h), Some(m)) if h <= 23 && m <= 59 =>
      Some(h.to_int64() * 60L + m.to_int64())
    _ => None
  }
}

///|
fn format_hhmm_minutes(mins : Int64) -> String {
  let w = (mins % 1440L + 1440L) % 1440L
  pad_digits(w / 60L, 2) + ":" + pad_digits(w % 60L, 2)
}

///|
fn with_date_and_times(
  ts : @orgmode.Timestamp,
  new_date : Date,
  time_start : String?,
  time_end : String?,
) -> @orgmode.Timestamp {
  let day_name = match ts.day_name {
    Some(_) => Some(weekday_name(weekday(new_date)))
    None => None
  }
  @orgmode.Timestamp::{
    active: ts.active,
    year: new_date.year,
    month: new_date.month,
    day: new_date.day,
    day_name,
    time_start,
    time_end,
    repeater: ts.repeater,
    warning: ts.warning,
  }
}

///|
fn advance_hours(
  ts : @orgmode.Timestamp,
  base : Date,
  hours : Int64,
) -> @orgmode.Timestamp? {
  let delta_mins = match checked_mul_pos64(hours, 60L) {
    Some(m) => m
    None => return None
  }
  let start_mins = match ts.time_start {
    Some(s) =>
      match parse_hhmm_minutes(s) {
        Some(m) => m
        None => return None
      }
    None => 0L
  }
  let total_start = start_mins + delta_mins
  let day_shift = floor_div_1440(total_start)
  let new_date = match add_days64(base, day_shift) {
    Some(d) => d
    None => return None
  }
  let rem = total_start - day_shift * 1440L
  let new_start = if ts.time_start is Some(_) || rem != 0L {
    Some(format_hhmm_minutes(rem))
  } else {
    None
  }
  let new_end = match ts.time_end {
    Some(e) =>
      match parse_hhmm_minutes(e) {
        Some(em) => Some(format_hhmm_minutes(em + delta_mins % 1440L))
        None => return None
      }
    None => None
  }
  Some(with_date_and_times(ts, new_date, new_start, new_end))
}

///|
fn advance_by_steps(
  ts : @orgmode.Timestamp,
  rep : @orgmode.Repeater,
  steps : Int64,
) -> @orgmode.Timestamp? {
  if rep.value <= 0 || steps < 0L {
    return None
  }
  let base = match date_from_timestamp(ts) {
    Some(d) => d
    None => return None
  }
  if steps == 0L {
    return Some(ts)
  }
  let scaled = match checked_mul_pos64(steps, rep.value.to_int64()) {
    Some(s) => s
    None => return None
  }
  let new_date_opt = match rep.unit {
    Hour => return advance_hours(ts, base, scaled)
    Day => add_days64(base, scaled)
    Week =>
      match checked_mul_pos64(scaled, 7L) {
        Some(d) => add_days64(base, d)
        None => None
      }
    Month => add_months_clamped64(base, scaled)
    Year =>
      match checked_mul_pos64(scaled, 12L) {
        Some(m) => add_months_clamped64(base, m)
        None => None
      }
  }
  match new_date_opt {
    Some(d) => Some(with_date_and_times(ts, d, ts.time_start, ts.time_end))
    None => None
  }
}

///|
pub fn advance_once(ts : @orgmode.Timestamp) -> @orgmode.Timestamp? {
  match ts.repeater {
    Some(rep) => advance_by_steps(ts, rep, 1L)
    None => None
  }
}

///|
fn first_month_step(
  ts : @orgmode.Timestamp,
  base : Date,
  rep : @orgmode.Repeater,
  target : Date,
  min_step : Int64,
) -> Int64? {
  let val = rep.value.to_int64()
  let unit_m = if rep.unit is Month {
    Some(val)
  } else {
    checked_mul_pos64(val, 12L)
  }
  let um = match unit_m {
    Some(m) => m
    None => return None
  }
  let m_diff = (target.year.to_int64() - base.year.to_int64()) * 12L +
    (target.month - base.month).to_int64()
  let mut k = if m_diff > 0L && m_diff / um > min_step {
    m_diff / um
  } else {
    min_step
  }
  for _i = 0; _i < 3; _i = _i + 1 {
    let next_ts = match advance_by_steps(ts, rep, k) {
      Some(t) => t
      None => return None
    }
    let next_d = match date_from_timestamp(next_ts) {
      Some(d) => d
      None => return None
    }
    if compare_dates(next_d, target) >= 0 {
      break
    }
    k = k + 1L
  }
  Some(k)
}

///|
fn first_step_at_or_after(
  ts : @orgmode.Timestamp,
  base : Date,
  rep : @orgmode.Repeater,
  target : Date,
  min_step : Int64,
) -> Int64? {
  let val = rep.value.to_int64()
  if val <= 0L {
    return None
  }
  match rep.unit {
    Month | Year => first_month_step(ts, base, rep, target, min_step)
    Day | Week => {
      let step = if rep.unit is Day {
        Some(val)
      } else {
        checked_mul_pos64(val, 7L)
      }
      let st = match step {
        Some(s) => s
        None => return None
      }
      let diff = days_between64(base, target)
      let needed = if diff > 0L { (diff + st - 1L) / st } else { 0L }
      Some(if needed > min_step { needed } else { min_step })
    }
    Hour => {
      let step_min = match checked_mul_pos64(val, 60L) {
        Some(s) => s
        None => return None
      }
      let start_min = match ts.time_start {
        Some(s) =>
          match parse_hhmm_minutes(s) {
            Some(m) => m
            None => return None
          }
        None => 0L
      }
      let base_min = to_epoch_days64(base) * 1440L + start_min
      let target_min = to_epoch_days64(target) * 1440L
      let needed = if target_min > base_min {
        (target_min - base_min + step_min - 1L) / step_min
      } else {
        0L
      }
      Some(if needed > min_step { needed } else { min_step })
    }
  }
}

///|
/// Advances a repeating timestamp after completion on `completion` (`+`, `++` strictly after, `.+`).
pub fn advance_after_completion(
  ts : @orgmode.Timestamp,
  completion : Date,
) -> @orgmode.Timestamp? {
  let rep = match ts.repeater {
    Some(r) if r.value > 0 => r
    _ => return None
  }
  let base = match date_from_timestamp(ts) {
    Some(d) => d
    None => return None
  }
  match rep.kind {
    Cumulative => advance_by_steps(ts, rep, 1L)
    CatchUp =>
      match add_days64(completion, 1L) {
        Some(after) =>
          match first_step_at_or_after(ts, base, rep, after, 1L) {
            Some(k) => advance_by_steps(ts, rep, k)
            None => None
          }
        None => None
      }
    Restart =>
      advance_by_steps(
        with_date_and_times(ts, completion, ts.time_start, ts.time_end),
        rep,
        1L,
      )
  }
}

///|
/// Expands timestamp occurrences inside `[window_start, window_end]` with O(1) `Int64` jump.
pub fn occurrences_in_range(
  ts : @orgmode.Timestamp,
  window_start : Date,
  window_end : Date,
  max_count~ : Int32 = 512,
) -> Array[Occurrence] {
  let out : Array[Occurrence] = []
  if compare_dates(window_start, window_end) > 0 || max_count <= 0 {
    return out
  }
  let base = match date_from_timestamp(ts) {
    Some(d) => d
    None => return out
  }
  let rep = match ts.repeater {
    Some(r) if r.value > 0 => r
    _ => {
      if compare_dates(base, window_start) >= 0 &&
        compare_dates(base, window_end) <= 0 {
        out.push(Occurrence::{
          date: base,
          timestamp: ts,
          is_projected_restart: false,
        })
      }
      return out
    }
  }
  let mut k = match first_step_at_or_after(ts, base, rep, window_start, 0L) {
    Some(s) => s
    None => return out
  }
  let is_restart = rep.kind is Restart
  while out.length() < max_count {
    let occ_ts = match advance_by_steps(ts, rep, k) {
      Some(t) => t
      None => break
    }
    let occ_date = match date_from_timestamp(occ_ts) {
      Some(d) => d
      None => break
    }
    if compare_dates(occ_date, window_end) > 0 {
      break
    }
    if compare_dates(occ_date, window_start) >= 0 {
      out.push(Occurrence::{
        date: occ_date,
        timestamp: occ_ts,
        is_projected_restart: is_restart && k > 0L,
      })
    }
    if k == INT64_MAX {
      break
    }
    k = k + 1L
  }
  out
}

///|
fn deadline_warning_days64(
  dl_ts : @orgmode.Timestamp,
  dl_date : Date,
  default_warning_days : Int32,
) -> Int64 {
  match dl_ts.warning {
    None =>
      if default_warning_days > 0 {
        default_warning_days.to_int64()
      } else {
        0L
      }
    Some((v, unit)) => {
      if v <= 0 {
        return 0L
      }
      let v64 = v.to_int64()
      match unit {
        Hour => (v64 + 23L) / 24L
        Day => v64
        Week => v64 * 7L
        Month =>
          match add_months_clamped64(dl_date, -v64) {
            Some(s) => days_between64(s, dl_date)
            None => v64 * 30L
          }
        Year =>
          match checked_mul_pos64(v64, 12L) {
            Some(ms) =>
              match add_months_clamped64(dl_date, -ms) {
                Some(s) => days_between64(s, dl_date)
                None => v64 * 365L
              }
            None => v64 * 365L
          }
      }
    }
  }
}

///|
/// Evaluates a `Planning` record relative to `today`, honoring deadline `-Nd/w/m/y` warnings.
pub fn evaluate_planning(
  planning : @orgmode.Planning,
  today : Date,
  default_warning_days~ : Int32 = 14,
) -> DueStatus {
  if planning.closed is Some(_) {
    return Closed
  }
  let mut upcoming_dl : Int64? = None
  match planning.deadline {
    Some(dl_ts) =>
      match date_from_timestamp(dl_ts) {
        Some(dl_date) => {
          let diff = days_between64(today, dl_date)
          if diff < 0L {
            return Overdue(clamp_i64_to_int(-diff))
          }
          if diff == 0L {
            return DueToday
          }
          if diff <=
            deadline_warning_days64(dl_ts, dl_date, default_warning_days) {
            return DueSoon(clamp_i64_to_int(diff))
          }
          upcoming_dl = Some(diff)
        }
        None => ()
      }
    None => ()
  }
  let sc_diff = match planning.scheduled {
    Some(sc_ts) =>
      match date_from_timestamp(sc_ts) {
        Some(d) => Some(days_between64(today, d))
        None => None
      }
    None => None
  }
  match (sc_diff, upcoming_dl) {
    (Some(d), _) if d < 0L => ScheduledPast(clamp_i64_to_int(-d))
    (Some(0L), _) => ScheduledToday
    (Some(d), Some(dl)) if dl < d => Upcoming(clamp_i64_to_int(dl))
    (Some(d), _) => Upcoming(clamp_i64_to_int(d))
    (None, Some(dl)) => Upcoming(clamp_i64_to_int(dl))
    (None, None) => Unscheduled
  }
}
