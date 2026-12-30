///|
fn measure_us(iters : Int32, f : () -> Unit) -> Double {
  let start = @bench.monotonic_clock_start()
  for _i = 0; _i < iters; _i = _i + 1 {
    f()
  }
  @bench.monotonic_clock_end(start)
}

///|
fn median_double(xs : Array[Double]) -> Double {
  let a = xs.copy()
  a.sort()
  a[a.length() / 2]
}

///|
/// Measures N/2N/4N scaling with zero noise-floor masking: automatically scales
/// iteration count until `t(N) >= 1,000 us` (1 ms), runs 5 interleaved rounds,
/// and enforces `median(t(4N)/t(N)) <= max_ratio` to filter single-sample VM/GC
/// pauses without relaxing the asymptotic bound.
fn assert_scaling(
  label : String,
  max_ratio : Double,
  f1 : () -> Unit,
  f2 : () -> Unit,
  f4 : () -> Unit,
) -> Unit raise {
  f1()
  f2()
  f4()
  let mut iters : Int32 = 3
  let mut t1 = measure_us(iters, f1)
  while t1 < 1000.0 && iters < 5000 {
    iters = iters * 4
    t1 = measure_us(iters, f1)
  }
  let t1s : Array[Double] = []
  let t2s : Array[Double] = []
  let t4s : Array[Double] = []
  let ratios : Array[Double] = []
  for _r = 0; _r < 5; _r = _r + 1 {
    let m1 = measure_us(iters, f1)
    let m2 = measure_us(iters, f2)
    let m4 = measure_us(iters, f4)
    t1s.push(m1)
    t2s.push(m2)
    t4s.push(m4)
    ratios.push(m4 / m1)
  }
  let ratio = median_double(ratios)
  if ratio > max_ratio {
    let med1 = median_double(t1s)
    let med2 = median_double(t2s)
    let med4 = median_double(t4s)
    fail(
      "Non-linear scaling for \{label}: iters=\{iters} med_t(N)=\{med1}us med_t(2N)=\{med2}us med_t(4N)=\{med4}us med_ratio=\{ratio} limit=\{max_ratio}",
    )
  }
}

///|
fn assert_linear(
  label : String,
  f1 : () -> Unit,
  f2 : () -> Unit,
  f4 : () -> Unit,
) -> Unit raise {
  assert_scaling(label, 8.0, f1, f2, f4)
}

///|
test "scaling 1/7: normal doc N/2N/4N" {
  let s1 = @verify_suite.build_normal_doc(30)
  let s2 = @verify_suite.build_normal_doc(60)
  let s4 = @verify_suite.build_normal_doc(120)
  assert_linear(
    "normal_doc",
    fn() { ignore(@orgmode.parse_cst(s1)) },
    fn() { ignore(@orgmode.parse_cst(s2)) },
    fn() { ignore(@orgmode.parse_cst(s4)) },
  )
}

///|
test "scaling 2/7: deep headings N/2N/4N" {
  let s1 = @verify_suite.build_deep_headings(16)
  let s2 = @verify_suite.build_deep_headings(32)
  let s4 = @verify_suite.build_deep_headings(64)
  assert_linear(
    "deep_headings",
    fn() { ignore(@orgmode.parse_cst(s1)) },
    fn() { ignore(@orgmode.parse_cst(s2)) },
    fn() { ignore(@orgmode.parse_cst(s4)) },
  )
}

///|
test "scaling 3/7: long inline paragraph N/2N/4N" {
  let s1 = @verify_suite.build_long_paragraph(2000)
  let s2 = @verify_suite.build_long_paragraph(4000)
  let s4 = @verify_suite.build_long_paragraph(8000)
  assert_linear(
    "long_paragraph",
    fn() { ignore(@orgmode.parse_cst(s1)) },
    fn() { ignore(@orgmode.parse_cst(s2)) },
    fn() { ignore(@orgmode.parse_cst(s4)) },
  )
}

///|
test "scaling 4/7: dense tags N/2N/4N" {
  let s1 = @verify_suite.build_dense_tags(40)
  let s2 = @verify_suite.build_dense_tags(80)
  let s4 = @verify_suite.build_dense_tags(160)
  assert_linear(
    "dense_tags",
    fn() { ignore(@orgmode.parse_cst(s1)) },
    fn() { ignore(@orgmode.parse_cst(s2)) },
    fn() { ignore(@orgmode.parse_cst(s4)) },
  )
}

///|
test "scaling 5/7: unclosed quotes N/2N/4N" {
  let s1 = @verify_suite.build_unclosed_quotes(128)
  let s2 = @verify_suite.build_unclosed_quotes(256)
  let s4 = @verify_suite.build_unclosed_quotes(512)
  assert_linear(
    "unclosed_quotes",
    fn() { ignore(@orgmode.analyze(s1)) },
    fn() { ignore(@orgmode.analyze(s2)) },
    fn() { ignore(@orgmode.analyze(s4)) },
  )
}

///|
test "scaling 6/7: dense timestamps & clocks N/2N/4N" {
  let s1 = @verify_suite.build_dense_timestamps(30)
  let s2 = @verify_suite.build_dense_timestamps(60)
  let s4 = @verify_suite.build_dense_timestamps(120)
  assert_linear(
    "dense_timestamps_clocks",
    fn() { ignore(@calendar.extract_clock_report(s1)) },
    fn() { ignore(@calendar.extract_clock_report(s2)) },
    fn() { ignore(@calendar.extract_clock_report(s4)) },
  )
}

///|
test "scaling 7/7: deep unique tags (125/250/500, Theta(D^2) output bound)" {
  // Output size itself is Theta(D^2) (D*(D+1)/2 tag entries), so 4x D yields ~16x output.
  // Pre-fix code was Theta(D^3) (~64x for 4x D). Enforce ratio <= 24.0 on quadratic output.
  let s1 = @verify_suite.build_deep_unique_tags(125)
  let s2 = @verify_suite.build_deep_unique_tags(250)
  let s4 = @verify_suite.build_deep_unique_tags(500)
  assert_scaling(
    "deep_unique_tags",
    24.0,
    fn() { ignore(@orgmode.parse_cst(s1)) },
    fn() { ignore(@orgmode.parse_cst(s2)) },
    fn() { ignore(@orgmode.parse_cst(s4)) },
  )
}

///|
test "bench: parse_cst normal doc (100 sections)" (b : @bench.T) {
  let src = @verify_suite.build_normal_doc(100)
  b.bench(fn() { b.keep(@orgmode.parse_cst(src).sections.length()) })
}

///|
test "bench: parse normal doc (100 sections)" (b : @bench.T) {
  let src = @verify_suite.build_normal_doc(100)
  b.bench(fn() { b.keep(@orgmode.parse(src).headings.length()) })
}

///|
test "bench: analyze normal doc (100 sections)" (b : @bench.T) {
  let src = @verify_suite.build_normal_doc(100)
  b.bench(fn() { b.keep(@orgmode.analyze(src).headings.length()) })
}

///|
test "bench: render org+html+markdown (100 sections)" (b : @bench.T) {
  let doc = @orgmode.parse(@verify_suite.build_normal_doc(100))
  b.bench(fn() {
    let o = @orgmode.format_org(doc)
    let h = @orgmode.render_html(doc)
    let m = @orgmode.render_markdown(doc)
    b.keep(o.length() + h.length() + m.length())
  })
}

///|
test "bench: 512 unclosed #+BEGIN_QUOTE" (b : @bench.T) {
  let src = @verify_suite.build_unclosed_quotes(512)
  b.bench(fn() {
    let a = @orgmode.analyze(src)
    b.keep(a.diagnostics.length())
  })
}

///|
test "bench: inline scan (5000 mixed tokens)" (b : @bench.T) {
  let src = @verify_suite.build_long_paragraph(5000)
  b.bench(fn() { b.keep(@orgmode.parse_cst(src).preamble.length()) })
}

///|
test "bench: calendar clock report & repeaters (100 tasks)" (b : @bench.T) {
  let src = @verify_suite.build_dense_timestamps(100)
  let today = @calendar.Date::{ year: 2026, month: 3, day: 15, }
  let end_d = @calendar.Date::{ year: 2026, month: 6, day: 15, }
  let ts = @orgmode.parse_timestamp("<2026-03-01 Sun +1w -3d>").unwrap()
  b.bench(fn() {
    let r = @calendar.extract_clock_report(src)
    let occ = @calendar.occurrences_in_range(ts, today, end_d)
    b.keep(r.total_minutes + occ.length().to_int64())
  })
}

///|
test "bench: deep unique tags (500 levels)" (b : @bench.T) {
  let src = @verify_suite.build_deep_unique_tags(500)
  b.bench(fn() {
    b.keep(@orgmode.parse_cst(src).sections[499].effective_tags.length())
  })
}
