///|
/// Converts a string into an array of Unicode scalar `Char`s for safe indexing.
fn chars_of(s : String) -> Array[Char] {
  let out : Array[Char] = []
  for ch in s {
    out.push(ch)
  }
  out
}

///|
/// Converts a slice `cs[start..end]` back into a `String`.
fn slice_str(cs : Array[Char], start : Int32, end : Int32) -> String {
  let sb = StringBuilder()
  let lo = if start < 0 { 0 } else { start }
  let hi = if end > cs.length() { cs.length() } else { end }
  for i = lo; i < hi; i = i + 1 {
    sb.write_char(cs[i])
  }
  sb.to_string()
}

///|
/// Returns true if `c` is an ASCII space or horizontal tab.
fn is_hspace(c : Char) -> Bool {
  c == ' ' || c == '\t'
}

///|
/// Returns true if `c` is an ASCII digit `'0'..'9'`.
fn is_digit(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

///|
/// Converts an ASCII letter to uppercase; leaves non-ASCII characters unchanged.
fn to_upper_char(c : Char) -> Char {
  if c >= 'a' && c <= 'z' {
    (c.to_int() - 32).unsafe_to_char()
  } else {
    c
  }
}

///|
/// Converts an entire string's ASCII characters to uppercase.
fn to_upper_ascii(s : String) -> String {
  let sb = StringBuilder()
  for ch in s {
    sb.write_char(to_upper_char(ch))
  }
  sb.to_string()
}

///|
/// Trims leading and trailing spaces/tabs/carriage returns.
fn trim_str(s : String) -> String {
  let cs = chars_of(s)
  let mut lo = 0
  let mut hi = cs.length()
  while lo < hi && (is_hspace(cs[lo]) || cs[lo] == '\r') {
    lo = lo + 1
  }
  while hi > lo && (is_hspace(cs[hi - 1]) || cs[hi - 1] == '\r') {
    hi = hi - 1
  }
  slice_str(cs, lo, hi)
}

///|
/// Splits a string into normalized lines (handling both `\r\n` and `\n`).
fn split_lines(s : String) -> Array[String] {
  let lines : Array[String] = []
  let sb = StringBuilder()
  let cs = chars_of(s)
  let mut i = 0
  while i < cs.length() {
    let c = cs[i]
    if c == '\r' {
      if i + 1 < cs.length() && cs[i + 1] == '\n' {
        i = i + 1
      }
      lines.push(sb.to_string())
      sb.reset()
    } else if c == '\n' {
      lines.push(sb.to_string())
      sb.reset()
    } else {
      sb.write_char(c)
    }
    i = i + 1
  }
  lines.push(sb.to_string())
  lines
}

///|
/// Parses a non-negative Int32 from `cs[start..end]` with overflow protection.
/// Returns `None` on empty slice, non-digits, or Int32 overflow (> 2147483647).
fn parse_uint_slice(cs : Array[Char], start : Int32, end : Int32) -> Int32? {
  if start >= end || start < 0 || end > cs.length() {
    return None
  }
  let max_div10 = 214748364
  let max_mod10 = 7
  let mut acc = 0
  for i = start; i < end; i = i + 1 {
    let c = cs[i]
    if !is_digit(c) {
      return None
    }
    let digit = c.to_int() - '0'.to_int()
    if acc > max_div10 || (acc == max_div10 && digit > max_mod10) {
      return None
    }
    acc = acc * 10 + digit
  }
  Some(acc)
}

///|
/// Checks whether `cs` starting at `pos` matches ASCII string `pat` case-insensitively.
fn match_ci_at(cs : Array[Char], pos : Int32, pat : String) -> Bool {
  let pcs = chars_of(pat)
  if pos < 0 || pos + pcs.length() > cs.length() {
    return false
  }
  for i = 0; i < pcs.length(); i = i + 1 {
    if to_upper_char(cs[pos + i]) != to_upper_char(pcs[i]) {
      return false
    }
  }
  true
}

///|
/// Checks whether a trimmed line matches an exact block directive such as
/// `#+BEGIN_SRC` (followed by end-of-line or horizontal whitespace).
fn match_directive(trimmed_cs : Array[Char], directive : String) -> Bool {
  let dlen = directive.length()
  if !match_ci_at(trimmed_cs, 0, directive) {
    return false
  }
  trimmed_cs.length() == dlen || is_hspace(trimmed_cs[dlen])
}

///|
/// Checks whether a trimmed line is an exact closing directive (no trailing garbage).
fn match_end_directive(trimmed_cs : Array[Char], directive : String) -> Bool {
  trimmed_cs.length() == directive.length() &&
  match_ci_at(trimmed_cs, 0, directive)
}

///|
/// Splits a trimmed string on ASCII spaces/tabs into non-empty tokens.
fn split_whitespace(s : String) -> Array[String] {
  let cs = chars_of(s)
  let out : Array[String] = []
  let mut i = 0
  while i < cs.length() {
    while i < cs.length() && is_hspace(cs[i]) {
      i = i + 1
    }
    let start = i
    while i < cs.length() && !is_hspace(cs[i]) {
      i = i + 1
    }
    if i > start {
      out.push(slice_str(cs, start, i))
    }
  }
  out
}

///|
/// Formats an integer with leading zeros to at least `width` digits.
fn pad_int(val : Int32, width : Int32) -> String {
  let s = val.to_string()
  let mut pad = width - s.length()
  if pad <= 0 {
    return s
  }
  let sb = StringBuilder()
  while pad > 0 {
    sb.write_char('0')
    pad = pad - 1
  }
  sb.write_string(s)
  sb.to_string()
}
