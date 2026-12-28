///|
const MIN_YEAR : Int32 = -5800000

///|
const MAX_YEAR : Int32 = 5800000

///|
const MIN_EPOCH_DAYS64 : Int64 = -2119126028L

///|
const MAX_EPOCH_DAYS64 : Int64 = 2117687337L

///|
/// Day of week in ISO order (`Mon` .. `Sun`).
#derive(Eq, Debug)
pub(all) enum Weekday {
  Mon
  Tue
  Wed
  Thu
  Fri
  Sat
  Sun
}

///|
pub fn weekday_name(w : Weekday) -> String {
  match w {
    Mon => "Mon"
    Tue => "Tue"
    Wed => "Wed"
    Thu => "Thu"
    Fri => "Fri"
    Sat => "Sat"
    Sun => "Sun"
  }
}

///|
pub impl @json.ToJson for Weekday with fn to_json(self) {
  Json::string(weekday_name(self))
}

///|
/// Validated proleptic Gregorian calendar date.
#derive(Eq, Debug)
pub(all) struct Date {
  year : Int32
  month : Int32
  day : Int32
}

///|
pub impl @json.ToJson for Date with fn to_json(self) {
  Json::string(format_iso(self))
}

///|
pub fn is_leap_year(year : Int32) -> Bool {
  (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
}

///|
pub fn days_in_month(year : Int32, month : Int32) -> Int32 {
  @orgmode.days_in_month(year, month)
}

///|
pub fn is_valid_date(year : Int32, month : Int32, day : Int32) -> Bool {
  year >= MIN_YEAR &&
  year <= MAX_YEAR &&
  month >= 1 &&
  month <= 12 &&
  day >= 1 &&
  day <= days_in_month(year, month)
}

///|
pub fn make_date(year : Int32, month : Int32, day : Int32) -> Date? {
  if is_valid_date(year, month, day) {
    Some(Date::{ year, month, day, })
  } else {
    None
  }
}

///|
/// Hinnant's `Int64` civil-to-days conversion (`1970-01-01` = 0).
fn to_epoch_days64(d : Date) -> Int64 {
  let y0 = d.year.to_int64() - (if d.month <= 2 { 1L } else { 0L })
  let era = if y0 >= 0L { y0 / 400L } else { (y0 - 399L) / 400L }
  let yoe = y0 - era * 400L
  let m64 = d.month.to_int64()
  let mp = if m64 > 2L { m64 - 3L } else { m64 + 9L }
  let doy = (153L * mp + 2L) / 5L + d.day.to_int64() - 1L
  let doe = yoe * 365L + yoe / 4L - yoe / 100L + doy
  era * 146097L + doe - 719468L
}

///|
/// Hinnant's `Int64` days-to-civil conversion.
fn civil_from_days64(z : Int64) -> Date {
  let z1 = z + 719468L
  let era = if z1 >= 0L { z1 / 146097L } else { (z1 - 146096L) / 146097L }
  let doe = z1 - era * 146097L
  let yoe = (doe - doe / 1460L + doe / 36524L - doe / 146096L) / 365L
  let y = yoe + era * 400L
  let doy = doe - (365L * yoe + yoe / 4L - yoe / 100L)
  let mp = (5L * doy + 2L) / 153L
  let d = doy - (153L * mp + 2L) / 5L + 1L
  let m = if mp < 10L { mp + 3L } else { mp - 9L }
  let year = y + (if m <= 2L { 1L } else { 0L })
  Date::{ year: year.to_int(), month: m.to_int(), day: d.to_int(), }
}

///|
fn from_epoch_days64(z : Int64) -> Date? {
  if z < MIN_EPOCH_DAYS64 || z > MAX_EPOCH_DAYS64 {
    None
  } else {
    Some(civil_from_days64(z))
  }
}

///|
pub fn to_epoch_days(d : Date) -> Int32 {
  to_epoch_days64(d).to_int()
}

///|
pub fn from_epoch_days(days : Int32) -> Date {
  civil_from_days64(days.to_int64())
}

///|
fn days_between64(a : Date, b : Date) -> Int64 {
  to_epoch_days64(b) - to_epoch_days64(a)
}

///|
fn clamp_i64_to_int(v : Int64) -> Int32 {
  if v > 2147483647L {
    2147483647
  } else if v < -2147483648L {
    -2147483648
  } else {
    v.to_int()
  }
}

///|
pub fn days_between(a : Date, b : Date) -> Int32 {
  clamp_i64_to_int(days_between64(a, b))
}

///|
pub fn weekday(d : Date) -> Weekday {
  match ((to_epoch_days64(d) % 7L + 7L + 3L) % 7L).to_int() {
    0 => Mon
    1 => Tue
    2 => Wed
    3 => Thu
    4 => Fri
    5 => Sat
    _ => Sun
  }
}

///|
fn add_days64(d : Date, delta : Int64) -> Date? {
  let base = to_epoch_days64(d)
  if delta > MAX_EPOCH_DAYS64 - base || delta < MIN_EPOCH_DAYS64 - base {
    return None
  }
  from_epoch_days64(base + delta)
}

///|
pub fn add_days(d : Date, delta : Int32) -> Date? {
  add_days64(d, delta.to_int64())
}

///|
fn add_months_clamped64(d : Date, delta_months : Int64) -> Date? {
  let base_m = d.year.to_int64() * 12L + (d.month - 1).to_int64()
  let min_m = MIN_YEAR.to_int64() * 12L
  let max_m = MAX_YEAR.to_int64() * 12L + 11L
  if delta_months > max_m - base_m || delta_months < min_m - base_m {
    return None
  }
  let total = base_m + delta_months
  let ny = if total >= 0L { total / 12L } else { (total - 11L) / 12L }
  let nm = (total - ny * 12L + 1L).to_int()
  let y = ny.to_int()
  let max_d = days_in_month(y, nm)
  make_date(y, nm, if d.day > max_d { max_d } else { d.day })
}

///|
pub fn add_months_clamped(d : Date, delta_months : Int32) -> Date? {
  add_months_clamped64(d, delta_months.to_int64())
}

///|
pub fn compare_dates(a : Date, b : Date) -> Int32 {
  if a.year != b.year {
    if a.year < b.year {
      -1
    } else {
      1
    }
  } else if a.month != b.month {
    if a.month < b.month {
      -1
    } else {
      1
    }
  } else if a.day != b.day {
    if a.day < b.day {
      -1
    } else {
      1
    }
  } else {
    0
  }
}

///|
fn pad_digits(v : Int64, width : Int32) -> String {
  let digits = v.to_string()
  if digits.length() >= width {
    return digits
  }
  let sb = StringBuilder()
  for _i = 0; _i < width - digits.length(); _i = _i + 1 {
    sb.write_char('0')
  }
  sb.write_string(digits)
  sb.to_string()
}

///|
pub fn format_iso(d : Date) -> String {
  let y64 = d.year.to_int64()
  let ys = if y64 < 0L { "-" + pad_digits(-y64, 4) } else { pad_digits(y64, 4) }
  ys +
  "-" +
  pad_digits(d.month.to_int64(), 2) +
  "-" +
  pad_digits(d.day.to_int64(), 2)
}

///|
/// Parses ISO-8601 `[-]YYYY...-MM-DD` (ASCII-trimmed, strict 2-digit month/day, 4+ digit year).
pub fn parse_iso(input : String) -> Date? {
  let s = @orgmode.trim_ascii(input)
  let len = s.length()
  let neg = len > 0 && s.code_unit_at(0).to_int() == 45
  let y_start = if neg { 1 } else { 0 }
  if len - y_start < 10 ||
    s.code_unit_at(len - 3).to_int() != 45 ||
    s.code_unit_at(len - 6).to_int() != 45 {
    return None
  }
  match
    (
      @orgmode.parse_uint32_ascii(s, y_start, len - 6),
      @orgmode.parse_uint32_ascii(s, len - 5, len - 3),
      @orgmode.parse_uint32_ascii(s, len - 2, len),
    ) {
    (Some(y_abs), Some(m), Some(d)) => {
      let y64 = if neg { -y_abs.to_int64() } else { y_abs.to_int64() }
      if y64 < MIN_YEAR.to_int64() || y64 > MAX_YEAR.to_int64() {
        return None
      }
      make_date(y64.to_int(), m, d)
    }
    _ => None
  }
}

///|
pub fn date_from_timestamp(ts : @orgmode.Timestamp) -> Date? {
  make_date(ts.year, ts.month, ts.day)
}
