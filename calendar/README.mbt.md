# calendar (`Nian-PM/orgmode/calendar`)

Proleptic Gregorian date math, Org-mode repeater expansion, planning due-status evaluation, and CST-backed `CLOCK:` reporting using `Int64` arithmetic throughout.

## Modules

- `date.mbt`: `Weekday`, `Date`, leap-year/month helpers (delegating to `@orgmode.days_in_month`), bounded `[-5800000, 5800000]` validation, Hinnant `Int64` epoch-day conversion, ISO-8601 parse/format, and month-clamping arithmetic.
- `repeater.mbt`: `advance_once`, `advance_after_completion` (`+`, `++`, `.+`), $O(1)$ window-jumping `occurrences_in_range`, and `evaluate_planning` (honoring deadline `-Nd/w/m/y` warnings).
- `clock.mbt`: `extract_clock_report_cst` (reads `cst.sections` and `sec.clocks` directly with bottom-up subtree rollup), `extract_clock_report`, `format_minutes_hm`, and `render_clocktable_markdown`.

## Quick Start

```moonbit nocheck
///|
test "calendar overview" {
  let d = @calendar.parse_iso("2026-01-31").unwrap()
  assert_eq(
    @calendar.format_iso(@calendar.add_months_clamped(d, 1).unwrap()),
    "2026-02-28",
  )
  let ts = @orgmode.parse_timestamp("<2026-12-28 Mon +1w>").unwrap()
  let next = @calendar.advance_once(ts).unwrap()
  assert_eq(@orgmode.format_timestamp(next), "<2027-01-04 Mon +1w>")
}
```
