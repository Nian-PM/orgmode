///|
/// Half-open UTF-16 code-unit span `[start, end)` into the original source string.
#derive(Eq, Debug)
pub(all) struct Span {
  start : Int32
  end : Int32
}

///|
pub impl ToJson for Span with fn to_json(self) {
  let obj : Map[String, Json] = Map([])
  obj["start"] = Json::number(self.start.to_double())
  obj["end"] = Json::number(self.end.to_double())
  Json::object(obj)
}

///|
/// 1-based line number and 1-based UTF-16 column offset.
#derive(Eq, Debug)
pub(all) struct Position {
  line : Int32
  column : Int32
}

///|
pub impl ToJson for Position with fn to_json(self) {
  let obj : Map[String, Json] = Map([])
  obj["line"] = Json::number(self.line.to_double())
  obj["column"] = Json::number(self.column.to_double())
  Json::object(obj)
}

///|
/// Precomputed line start and content-end UTF-16 offsets across LF, CRLF, and bare CR.
#derive(Eq, Debug)
pub(all) struct LineIndex {
  source_length : Int32
  line_starts : Array[Int32]
  line_ends : Array[Int32]
}

///|
/// Single-pass indexed source buffer bundling the raw string, line offsets,
/// and 64-bit FNV-1a content hash computed in one UTF-16 code-unit sweep.
#derive(Eq, Debug)
pub(all) struct SourceBuf {
  source : String
  lines : LineIndex
  source_hash : String
}

///|
fn hex_nibble(n : Int32) -> Char {
  if n < 10 {
    ('0'.to_int() + n).unsafe_to_char()
  } else {
    ('a'.to_int() + (n - 10)).unsafe_to_char()
  }
}

///|
fn format_hash_hex(hash : UInt64) -> String {
  let sb = StringBuilder()
  for shift = 60; shift >= 0; shift = shift - 4 {
    sb.write_char(hex_nibble(((hash >> shift) & 0xFUL).to_int()))
  }
  sb.to_string()
}

///|
fn fnv1a_step(hash : UInt64, cu : Int32) -> UInt64 {
  let prime : UInt64 = 0x100000001b3UL
  let lo = (cu & 0xFF).to_uint64()
  let hi = ((cu >> 8) & 0xFF).to_uint64()
  (((hash ^ lo) * prime) ^ hi) * prime
}

///|
/// Builds a `SourceBuf` (line table + 64-bit FNV-1a hash) in a single pass
/// over UTF-16 code units with zero intermediate string allocations.
pub fn build_source_buf(source : String) -> SourceBuf {
  let len = source.length()
  let line_starts : Array[Int32] = [0]
  let line_ends : Array[Int32] = []
  let mut hash : UInt64 = 0xcbf29ce484222325UL
  let mut i = 0
  while i < len {
    let cu = source.code_unit_at(i).to_int()
    hash = fnv1a_step(hash, cu)
    if cu == 13 {
      line_ends.push(i)
      if i + 1 < len && source.code_unit_at(i + 1).to_int() == 10 {
        hash = fnv1a_step(hash, 10)
        i = i + 2
      } else {
        i = i + 1
      }
      line_starts.push(i)
    } else if cu == 10 {
      line_ends.push(i)
      i = i + 1
      line_starts.push(i)
    } else {
      i = i + 1
    }
  }
  line_ends.push(len)
  SourceBuf::{
    source,
    lines: LineIndex::{ source_length: len, line_starts, line_ends, },
    source_hash: format_hash_hex(hash),
  }
}

///|
/// Builds a `LineIndex` mapping every 0-based line to its UTF-16 content range.
pub fn build_line_index(source : String) -> LineIndex {
  build_source_buf(source).lines
}

///|
/// Computes a deterministic 64-bit FNV-1a hex hash over UTF-16 code units.
pub fn compute_source_hash(source : String) -> String {
  let len = source.length()
  let mut hash : UInt64 = 0xcbf29ce484222325UL
  for i = 0; i < len; i = i + 1 {
    hash = fnv1a_step(hash, source.code_unit_at(i).to_int())
  }
  format_hash_hex(hash)
}

///|
/// Returns the total number of lines indexed.
pub fn LineIndex::line_count(self : LineIndex) -> Int32 {
  self.line_starts.length()
}

///|
/// Returns the content UTF-16 span (excluding trailing line ending) for a 1-based line.
pub fn LineIndex::line_span(self : LineIndex, line : Int32) -> Span? {
  if line < 1 || line > self.line_starts.length() {
    return None
  }
  let idx = line - 1
  Some(Span::{ start: self.line_starts[idx], end: self.line_ends[idx], })
}

///|
/// Returns the full UTF-16 span (including trailing `\r\n`, `\n`, or `\r`) for a 1-based line.
pub fn LineIndex::line_full_span(self : LineIndex, line : Int32) -> Span? {
  if line < 1 || line > self.line_starts.length() {
    return None
  }
  let idx = line - 1
  let end = if idx + 1 < self.line_starts.length() {
    self.line_starts[idx + 1]
  } else {
    self.source_length
  }
  Some(Span::{ start: self.line_starts[idx], end, })
}

///|
/// Returns the full UTF-16 span for a 0-based line index.
fn line_full_span_0(lines : LineIndex, idx : Int32) -> Span {
  let end = if idx + 1 < lines.line_starts.length() {
    lines.line_starts[idx + 1]
  } else {
    lines.source_length
  }
  Span::{ start: lines.line_starts[idx], end, }
}

///|
/// Returns the content UTF-16 span for a 0-based line index.
fn line_span_0(lines : LineIndex, idx : Int32) -> Span {
  if idx >= 0 && idx < lines.line_starts.length() {
    Span::{ start: lines.line_starts[idx], end: lines.line_ends[idx], }
  } else {
    Span::{ start: lines.source_length, end: lines.source_length, }
  }
}

///|
/// Converts a clamped UTF-16 offset into a 1-based `(line, column)` `Position`.
pub fn LineIndex::offset_to_position(
  self : LineIndex,
  offset : Int32,
) -> Position {
  let clamped = if offset < 0 {
    0
  } else if offset > self.source_length {
    self.source_length
  } else {
    offset
  }
  let mut lo = 0
  let mut hi = self.line_starts.length() - 1
  while lo < hi {
    let mid = lo + (hi - lo + 1) / 2
    if self.line_starts[mid] <= clamped {
      lo = mid
    } else {
      hi = mid - 1
    }
  }
  Position::{ line: lo + 1, column: clamped - self.line_starts[lo] + 1, }
}

///|
/// Converts a UTF-16 code-unit offset in `source` to the corresponding UTF-8 byte offset.
pub fn utf16_to_utf8_offset(source : String, utf16_offset : Int32) -> Int32 {
  let len = source.length()
  let target = if utf16_offset < 0 {
    0
  } else if utf16_offset > len {
    len
  } else {
    utf16_offset
  }
  let mut i = 0
  let mut utf8 = 0
  while i < target {
    let cu = source.code_unit_at(i).to_int()
    if cu >= 0xD800 &&
      cu <= 0xDBFF &&
      i + 1 < len &&
      source.code_unit_at(i + 1).to_int() >= 0xDC00 &&
      source.code_unit_at(i + 1).to_int() <= 0xDFFF {
      if i + 2 <= target {
        utf8 = utf8 + 4
        i = i + 2
      } else {
        break
      }
    } else {
      if cu <= 0x7F {
        utf8 = utf8 + 1
      } else if cu <= 0x7FF {
        utf8 = utf8 + 2
      } else {
        utf8 = utf8 + 3
      }
      i = i + 1
    }
  }
  utf8
}

///|
/// Returns true if `offset` is inside `[0, source.length()]` and does not split a surrogate pair.
pub fn is_valid_utf16_boundary(source : String, offset : Int32) -> Bool {
  let len = source.length()
  if offset < 0 || offset > len {
    return false
  }
  if offset == 0 || offset == len {
    return true
  }
  let prev = source.code_unit_at(offset - 1).to_int()
  let cur = source.code_unit_at(offset).to_int()
  !(prev >= 0xD800 && prev <= 0xDBFF && cur >= 0xDC00 && cur <= 0xDFFF)
}

///|
/// Slices `source` by a clamped UTF-16 `Span`.
pub fn slice_source(source : String, span : Span) -> String {
  let len = source.length()
  let lo = if span.start < 0 {
    0
  } else if span.start > len {
    len
  } else {
    span.start
  }
  let hi = if span.end < lo {
    lo
  } else if span.end > len {
    len
  } else {
    span.end
  }
  if lo >= hi {
    return ""
  }
  source.clamped_view(start=lo, end=hi).to_owned()
}

///|
fn slice_range(s : String, lo : Int32, hi : Int32) -> String {
  if lo >= hi {
    return ""
  }
  s.clamped_view(start=lo, end=hi).to_owned()
}

///|
fn cu_at(s : String, idx : Int32) -> Int32 {
  s.code_unit_at(idx).to_int()
}

///|
fn is_hspace_cu(cu : Int32) -> Bool {
  cu == 32 || cu == 9
}

///|
fn is_ws_or_cr_cu(cu : Int32) -> Bool {
  cu == 32 || cu == 9 || cu == 13
}

///|
fn is_digit_cu(cu : Int32) -> Bool {
  cu >= 48 && cu <= 57
}

///|
fn is_ascii_alpha_cu(cu : Int32) -> Bool {
  (cu >= 65 && cu <= 90) || (cu >= 97 && cu <= 122)
}

///|
fn is_ascii_alnum_cu(cu : Int32) -> Bool {
  is_ascii_alpha_cu(cu) || is_digit_cu(cu)
}

///|
fn is_ascii_hex_cu(cu : Int32) -> Bool {
  is_digit_cu(cu) || (cu >= 65 && cu <= 70) || (cu >= 97 && cu <= 102)
}

///|
fn to_upper_cu(cu : Int32) -> Int32 {
  if cu >= 97 && cu <= 122 {
    cu - 32
  } else {
    cu
  }
}

///|
fn to_upper_char(c : Char) -> Char {
  if c >= 'a' && c <= 'z' {
    (c.to_int() - 32).unsafe_to_char()
  } else {
    c
  }
}

///|
/// Converts an entire string's ASCII letters to uppercase.
pub fn to_upper_ascii(s : String) -> String {
  let len = s.length()
  let mut needs_change = false
  for i = 0; i < len; i = i + 1 {
    let cu = cu_at(s, i)
    if cu >= 97 && cu <= 122 {
      needs_change = true
      break
    }
  }
  if !needs_change {
    return s
  }
  let sb = StringBuilder()
  for ch in s {
    sb.write_char(to_upper_char(ch))
  }
  sb.to_string()
}

///|
fn to_upper_range(s : String, lo : Int32, hi : Int32) -> String {
  let mut needs_change = false
  for i = lo; i < hi; i = i + 1 {
    let cu = cu_at(s, i)
    if cu >= 97 && cu <= 122 {
      needs_change = true
      break
    }
  }
  if !needs_change {
    return slice_range(s, lo, hi)
  }
  let sb = StringBuilder()
  let mut i = lo
  while i < hi {
    let (cp, w) = decode_utf16_at(s, i, hi)
    if cp >= 97 && cp <= 122 {
      sb.write_char((cp - 32).unsafe_to_char())
    } else if cp >= 0xD800 && cp <= 0xDFFF {
      sb.write_char('\u{FFFD}')
    } else {
      sb.write_char(cp.unsafe_to_char())
    }
    i = i + w
  }
  sb.to_string()
}

///|
/// Decodes one Unicode scalar value (or lone surrogate code unit) at `pos < hi`.
/// Returns `(codepoint_or_unit, utf16_width)`.
fn decode_utf16_at(s : String, pos : Int32, hi : Int32) -> (Int32, Int32) {
  let c1 = cu_at(s, pos)
  if c1 >= 0xD800 && c1 <= 0xDBFF && pos + 1 < hi {
    let c2 = cu_at(s, pos + 1)
    if c2 >= 0xDC00 && c2 <= 0xDFFF {
      let cp = 0x10000 + ((c1 - 0xD800) << 10) + (c2 - 0xDC00)
      return (cp, 2)
    }
  }
  (c1, 1)
}

///|
fn trim_left_hspace(s : String, lo : Int32, hi : Int32) -> Int32 {
  let mut i = lo
  while i < hi && is_hspace_cu(cu_at(s, i)) {
    i = i + 1
  }
  i
}

///|
fn trim_right_hspace(s : String, lo : Int32, hi : Int32) -> Int32 {
  let mut j = hi
  while j > lo && is_ws_or_cr_cu(cu_at(s, j - 1)) {
    j = j - 1
  }
  j
}

///|
fn trim_span(s : String, lo : Int32, hi : Int32) -> Span {
  let mut a = lo
  let mut b = hi
  while a < b && is_ws_or_cr_cu(cu_at(s, a)) {
    a = a + 1
  }
  while b > a && is_ws_or_cr_cu(cu_at(s, b - 1)) {
    b = b - 1
  }
  Span::{ start: a, end: b, }
}

///|
/// Trims leading and trailing ASCII spaces, tabs, and carriage returns.
pub fn trim_ascii(s : String) -> String {
  let sp = trim_span(s, 0, s.length())
  slice_range(s, sp.start, sp.end)
}

///|
/// Parses a non-negative 32-bit integer from UTF-16 slice `s[lo..hi]` with overflow checks.
pub fn parse_uint32_ascii(s : String, lo : Int32, hi : Int32) -> Int32? {
  parse_uint32_span(s, lo, hi)
}

///|
/// Returns true if `haystack` contains `needle` under ASCII case-insensitive matching.
pub fn contains_ascii_ci(haystack : String, needle : String) -> Bool {
  let hlen = haystack.length()
  let nlen = needle.length()
  if nlen == 0 {
    return true
  }
  if nlen > hlen {
    return false
  }
  let limit = hlen - nlen
  for i = 0; i <= limit; i = i + 1 {
    let mut matched = true
    for j = 0; j < nlen; j = j + 1 {
      if to_upper_cu(cu_at(haystack, i + j)) != to_upper_cu(cu_at(needle, j)) {
        matched = false
        break
      }
    }
    if matched {
      return true
    }
  }
  false
}

///|
fn trim_str(s : String) -> String {
  trim_ascii(s)
}

///|
fn starts_with_ci(
  s : String,
  lo : Int32,
  hi : Int32,
  pat_upper : String,
) -> Bool {
  let plen = pat_upper.length()
  if lo < 0 || lo + plen > hi {
    return false
  }
  for i = 0; i < plen; i = i + 1 {
    if to_upper_cu(cu_at(s, lo + i)) != cu_at(pat_upper, i) {
      return false
    }
  }
  true
}

///|
fn eq_ascii_ci(s : String, lo : Int32, hi : Int32, pat_upper : String) -> Bool {
  hi - lo == pat_upper.length() && starts_with_ci(s, lo, hi, pat_upper)
}

///|
/// Matches an exact ASCII directive at `lo` followed by end-of-range or horizontal whitespace.
/// Returns the offset immediately after the directive name on match.
fn match_directive_span(
  s : String,
  lo : Int32,
  hi : Int32,
  directive_upper : String,
) -> Int32? {
  let dlen = directive_upper.length()
  if !starts_with_ci(s, lo, hi, directive_upper) {
    return None
  }
  let after = lo + dlen
  if after == hi || is_hspace_cu(cu_at(s, after)) {
    Some(after)
  } else {
    None
  }
}

///|
/// Matches an exact closing directive (no trailing non-whitespace tokens).
fn match_end_directive_span(
  s : String,
  lo : Int32,
  hi : Int32,
  directive_upper : String,
) -> Bool {
  eq_ascii_ci(s, lo, hi, directive_upper)
}

///|
/// Parses a non-negative Int32 from `s[lo..hi]` with strict overflow protection.
fn parse_uint32_span(s : String, lo : Int32, hi : Int32) -> Int32? {
  if lo >= hi || lo < 0 || hi > s.length() {
    return None
  }
  let mut acc = 0
  for i = lo; i < hi; i = i + 1 {
    let cu = cu_at(s, i)
    if !is_digit_cu(cu) {
      return None
    }
    let d = cu - 48
    if acc > 214748364 || (acc == 214748364 && d > 7) {
      return None
    }
    acc = acc * 10 + d
  }
  Some(acc)
}

///|
/// Parses a non-negative Int64 from `s[lo..hi]` with strict overflow protection.
fn parse_uint64_span(s : String, lo : Int32, hi : Int32) -> Int64? {
  if lo >= hi || lo < 0 || hi > s.length() {
    return None
  }
  let max_div10 : Int64 = 922337203685477580L
  let max_mod10 : Int64 = 7L
  let mut acc : Int64 = 0L
  for i = lo; i < hi; i = i + 1 {
    let cu = cu_at(s, i)
    if !is_digit_cu(cu) {
      return None
    }
    let d = (cu - 48).to_int64()
    if acc > max_div10 || (acc == max_div10 && d > max_mod10) {
      return None
    }
    acc = acc * 10L + d
  }
  Some(acc)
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

///|
fn split_ws_spans(s : String, lo : Int32, hi : Int32) -> Array[Span] {
  let out : Array[Span] = []
  let mut i = lo
  while i < hi {
    while i < hi && is_hspace_cu(cu_at(s, i)) {
      i = i + 1
    }
    let start = i
    while i < hi && !is_hspace_cu(cu_at(s, i)) {
      i = i + 1
    }
    if i > start {
      out.push(Span::{ start, end: i, })
    }
  }
  out
}

///|
/// Computes the `Span` spanning `lines[start_line..end_line_excl]` without trailing line ending.
fn span_of_lines_content(
  lines : LineIndex,
  start_line : Int32,
  end_line_excl : Int32,
) -> Span {
  if start_line >= end_line_excl {
    let off = if start_line < lines.line_starts.length() {
      lines.line_starts[start_line]
    } else {
      lines.source_length
    }
    return Span::{ start: off, end: off, }
  }
  Span::{
    start: lines.line_starts[start_line],
    end: lines.line_ends[end_line_excl - 1],
  }
}

///|
/// Computes the `Span` spanning full lines `lines[start_line..end_line_excl]` incl. line endings.
fn span_of_lines_full(
  lines : LineIndex,
  start_line : Int32,
  end_line_excl : Int32,
) -> Span {
  if start_line >= end_line_excl {
    let off = if start_line < lines.line_starts.length() {
      lines.line_starts[start_line]
    } else {
      lines.source_length
    }
    return Span::{ start: off, end: off, }
  }
  let end = if end_line_excl < lines.line_starts.length() {
    lines.line_starts[end_line_excl]
  } else {
    lines.source_length
  }
  Span::{ start: lines.line_starts[start_line], end, }
}
