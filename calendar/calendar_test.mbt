///|
fn unwrap_date(s : String) -> @calendar.Date raise {
  match @calendar.parse_iso(s) {
    Some(d) => d
    None => fail("invalid ISO date: " + s)
  }
}

///|
fn unwrap_ts(s : String) -> @orgmode.Timestamp raise {
  match @orgmode.parse_timestamp(s) {
    Some(ts) => ts
    None => fail("invalid timestamp: " + s)
  }
}

///|
test "leap years, days_in_month, and date validation bounds" {
  assert_true(@calendar.is_leap_year(2000))
  assert_true(@calendar.is_leap_year(2024))
  assert_true(!@calendar.is_leap_year(2100))
  assert_true(!@calendar.is_leap_year(1900))
  assert_eq(@calendar.days_in_month(2000, 2), 29)
  assert_eq(@calendar.days_in_month(2024, 2), 29)
  assert_eq(@calendar.days_in_month(2100, 2), 28)
  assert_true(@calendar.is_valid_date(-5800000, 1, 1))
  assert_true(@calendar.is_valid_date(5800000, 12, 31))
  assert_true(!@calendar.is_valid_date(-5800001, 12, 31))
  assert_true(!@calendar.is_valid_date(5800001, 1, 1))
  assert_true(!@calendar.is_valid_date(2026, 2, 29))
  assert_eq(@calendar.make_date(2026, 13, 1), None)
}

///|
test "epoch round-trips, weekdays, and extreme year bounds" {
  let samples = [
    (-5800000, 1, 1),
    (-1, 12, 31),
    (0, 1, 1),
    (1969, 12, 31),
    (1970, 1, 1),
    (2000, 2, 29),
    (2026, 12, 28),
    (5800000, 12, 31),
  ]
  for pair in samples {
    let d = @calendar.Date::{ year: pair.0, month: pair.1, day: pair.2, }
    let e = @calendar.to_epoch_days(d)
    assert_eq(@calendar.from_epoch_days(e), d)
    assert_eq(@calendar.parse_iso(@calendar.format_iso(d)), Some(d))
  }
  assert_eq(@calendar.to_epoch_days(unwrap_date("1970-01-01")), 0)
  assert_eq(@calendar.weekday(unwrap_date("1970-01-01")), @calendar.Thu)
  assert_eq(@calendar.weekday(unwrap_date("2026-12-28")), @calendar.Mon)
  assert_eq(@calendar.weekday_name(@calendar.Sun), "Sun")
  assert_eq(
    @calendar.add_days(unwrap_date("5800000-12-31"), 0),
    Some(unwrap_date("5800000-12-31")),
  )
  assert_eq(
    @calendar.add_days(unwrap_date("-5800000-01-01"), 0),
    Some(unwrap_date("-5800000-01-01")),
  )
  assert_eq(@calendar.add_days(unwrap_date("5800000-12-31"), 1), None)
  assert_eq(@calendar.add_days(unwrap_date("-5800000-01-01"), -1), None)
  assert_eq(
    @calendar.add_days(unwrap_date("5800000-12-30"), 1),
    Some(unwrap_date("5800000-12-31")),
  )
  assert_eq(
    @calendar.add_days(unwrap_date("-5800000-01-02"), -1),
    Some(unwrap_date("-5800000-01-01")),
  )
  assert_eq(
    @calendar.days_between(unwrap_date("2026-01-01"), unwrap_date("2026-01-11")),
    10,
  )
  assert_eq(
    @calendar.days_between(unwrap_date("2026-01-11"), unwrap_date("2026-01-01")),
    -10,
  )
  assert_eq(
    @calendar.compare_dates(
      unwrap_date("2026-01-01"),
      unwrap_date("2026-01-02"),
    ),
    -1,
  )
  assert_eq(
    @calendar.compare_dates(
      unwrap_date("2026-01-02"),
      unwrap_date("2026-01-02"),
    ),
    0,
  )
  assert_eq(
    @calendar.compare_dates(
      unwrap_date("2026-01-03"),
      unwrap_date("2026-01-02"),
    ),
    1,
  )
  assert_eq(@calendar.parse_iso("2026-1-5"), None)
  assert_eq(@calendar.parse_iso("2026-02-30"), None)
  assert_eq(@calendar.parse_iso("2026-12-28 extra"), None)
}

///|
test "month clamping and leap-year advancement" {
  let jan31 = unwrap_date("2023-01-31")
  assert_eq(
    @calendar.add_months_clamped(jan31, 1),
    Some(unwrap_date("2023-02-28")),
  )
  let jan31_leap = unwrap_date("2024-01-31")
  assert_eq(
    @calendar.add_months_clamped(jan31_leap, 1),
    Some(unwrap_date("2024-02-29")),
  )
  assert_eq(
    @calendar.add_months_clamped(unwrap_date("2024-03-31"), -1),
    Some(unwrap_date("2024-02-29")),
  )
  assert_eq(@calendar.add_months_clamped(unwrap_date("5800000-12-31"), 1), None)
  assert_eq(
    @calendar.add_months_clamped(unwrap_date("-5800000-01-01"), -1),
    None,
  )
  let ts_m = unwrap_ts("<2024-01-31 Wed +1m>")
  let occs = @calendar.occurrences_in_range(
    ts_m,
    unwrap_date("2024-01-01"),
    unwrap_date("2024-04-30"),
  )
  assert_eq(occs.length(), 4)
  assert_eq(@calendar.format_iso(occs[0].date), "2024-01-31")
  assert_eq(@calendar.format_iso(occs[1].date), "2024-02-29")
  assert_eq(@calendar.format_iso(occs[2].date), "2024-03-31")
  assert_eq(@calendar.format_iso(occs[3].date), "2024-04-30")
}

///|
test "repeaters +, ++, .+ and hour rollover" {
  let cum = unwrap_ts("<2026-01-10 Sat +1w>")
  let cum_next = @calendar.advance_after_completion(
    cum,
    unwrap_date("2026-02-20"),
  ).unwrap()
  assert_eq(@orgmode.format_timestamp(cum_next), "<2026-01-17 Sat +1w>")

  let catchup = unwrap_ts("<2026-01-10 Sat ++1w>")
  let catchup_next = @calendar.advance_after_completion(
    catchup,
    unwrap_date("2026-01-24"),
  ).unwrap()
  assert_eq(@orgmode.format_timestamp(catchup_next), "<2026-01-31 Sat ++1w>")

  let restart = unwrap_ts("<2026-01-10 Sat .+3d>")
  let restart_next = @calendar.advance_after_completion(
    restart,
    unwrap_date("2026-02-10"),
  ).unwrap()
  assert_eq(@orgmode.format_timestamp(restart_next), "<2026-02-13 Fri .+3d>")

  let hourly = unwrap_ts("<2026-12-31 Thu 22:30-23:45 +3h>")
  let hourly_next = @calendar.advance_once(hourly).unwrap()
  assert_eq(
    @orgmode.format_timestamp(hourly_next),
    "<2027-01-01 Fri 01:30-02:45 +3h>",
  )

  let catchup_same_day = unwrap_ts("<2026-01-10 Sat 09:00 ++4h>")
  let cs_next = @calendar.advance_after_completion(
    catchup_same_day,
    unwrap_date("2026-01-10"),
  ).unwrap()
  assert_eq(@orgmode.format_timestamp(cs_next), "<2026-01-11 Sun 01:00 ++4h>")

  let hourly_no_time = unwrap_ts("<2026-01-10 Sat +6h>")
  let hnt_next = @calendar.advance_once(hourly_no_time).unwrap()
  assert_eq(@orgmode.format_timestamp(hnt_next), "<2026-01-10 Sat 06:00 +6h>")

  let leap_year = unwrap_ts("<2024-02-29 Thu +1y>")
  let ly_occs = @calendar.occurrences_in_range(
    leap_year,
    unwrap_date("2024-01-01"),
    unwrap_date("2028-12-31"),
  )
  assert_eq(ly_occs.length(), 5)
  assert_eq(@calendar.format_iso(ly_occs[1].date), "2025-02-28")
  assert_eq(@calendar.format_iso(ly_occs[4].date), "2028-02-29")

  let non_rep = unwrap_ts("<2026-12-28 Mon>")
  assert_eq(@calendar.advance_once(non_rep), None)
  assert_eq(
    @calendar.date_from_timestamp(non_rep),
    Some(unwrap_date("2026-12-28")),
  )
}

///|
test "occurrences_in_range jumps 1000 years in O(1) without looping" {
  let daily = unwrap_ts("<2026-01-01 Thu +1d>")
  let far = @calendar.occurrences_in_range(
    daily,
    unwrap_date("3026-01-01"),
    unwrap_date("3026-01-05"),
  )
  assert_eq(far.length(), 5)
  assert_eq(@calendar.format_iso(far[0].date), "3026-01-01")
  assert_eq(@calendar.format_iso(far[4].date), "3026-01-05")
  assert_true(!far[0].is_projected_restart)

  let restart = unwrap_ts("<2026-01-01 Thu .+10d>")
  let r_occs = @calendar.occurrences_in_range(
    restart,
    unwrap_date("2026-01-01"),
    unwrap_date("2026-01-25"),
  )
  assert_eq(r_occs.length(), 3)
  assert_true(!r_occs[0].is_projected_restart)
  assert_true(r_occs[1].is_projected_restart)

  let hourly = unwrap_ts("<2026-01-01 Thu 23:00 +12h>")
  let h_far = @calendar.occurrences_in_range(
    hourly,
    unwrap_date("3026-01-01"),
    unwrap_date("3026-01-02"),
  )
  assert_eq(h_far.length(), 4)
  assert_eq(h_far[0].timestamp.time_start, Some("11:00"))
}

///|
test "evaluate_planning honors deadline warnings, scheduled, and closed" {
  let today = unwrap_date("2026-12-10")
  let closed = @orgmode.parse_planning_line(
    "CLOSED: [2026-12-09 Wed] DEADLINE: <2026-12-01 Tue>",
  ).unwrap()
  assert_eq(@calendar.evaluate_planning(closed, today), @calendar.Closed)

  let overdue = @orgmode.parse_planning_line("DEADLINE: <2026-12-07 Mon>").unwrap()
  assert_eq(@calendar.evaluate_planning(overdue, today), @calendar.Overdue(3))

  let due_today = @orgmode.parse_planning_line("DEADLINE: <2026-12-10 Thu>").unwrap()
  assert_eq(@calendar.evaluate_planning(due_today, today), @calendar.DueToday)

  let warn_5d = @orgmode.parse_planning_line("DEADLINE: <2026-12-14 Mon -5d>").unwrap()
  assert_eq(@calendar.evaluate_planning(warn_5d, today), @calendar.DueSoon(4))

  let warn_2d = @orgmode.parse_planning_line("DEADLINE: <2026-12-14 Mon -2d>").unwrap()
  assert_eq(@calendar.evaluate_planning(warn_2d, today), @calendar.Upcoming(4))

  let warn_2w = @orgmode.parse_planning_line("DEADLINE: <2026-12-22 Tue -2w>").unwrap()
  assert_eq(@calendar.evaluate_planning(warn_2w, today), @calendar.DueSoon(12))

  let warn_1m = @orgmode.parse_planning_line("DEADLINE: <2027-01-05 Tue -1m>").unwrap()
  assert_eq(@calendar.evaluate_planning(warn_1m, today), @calendar.DueSoon(26))

  let warn_1y = @orgmode.parse_planning_line("DEADLINE: <2027-11-01 Mon -1y>").unwrap()
  assert_eq(@calendar.evaluate_planning(warn_1y, today), @calendar.DueSoon(326))

  let sched_today = @orgmode.parse_planning_line("SCHEDULED: <2026-12-10 Thu>").unwrap()
  assert_eq(
    @calendar.evaluate_planning(sched_today, today),
    @calendar.ScheduledToday,
  )

  let sched_past = @orgmode.parse_planning_line("SCHEDULED: <2026-12-08 Tue>").unwrap()
  assert_eq(
    @calendar.evaluate_planning(sched_past, today),
    @calendar.ScheduledPast(2),
  )

  let unsched = @orgmode.Planning::{
    scheduled: None,
    deadline: None,
    closed: None,
  }
  assert_eq(@calendar.evaluate_planning(unsched, today), @calendar.Unscheduled)
}

///|
test "extract_clock_report rollup, multi-day, negative, open, mismatch, verbatim shield" {
  let src =
    #|* Project | Alpha
    #|CLOCK: [2026-12-01 Tue 09:00]--[2026-12-02 Wed 11:15] => 26:15
    #|#+BEGIN_SRC org
    #|CLOCK: [2026-12-01 Tue 00:00]--[2026-12-05 Sat 00:00] => 96:00
    #|#+END_SRC
    #|** Subtask A
    #|CLOCK: [2026-12-03 Thu 10:00]--[2026-12-03 Thu 11:00] => 2:00
    #|CLOCK: [2026-12-03 Thu 15:00]--[2026-12-03 Thu 13:30] => -1:30
    #|CLOCK: [2026-12-04 Fri 09:00]
    #|
  let report = @calendar.extract_clock_report(src)
  assert_eq(report.headings.length(), 2)
  assert_eq(report.headings[0].own_minutes, 1575L)
  assert_eq(report.headings[0].subtree_minutes, 1545L)
  assert_eq(report.headings[1].own_minutes, -30L)
  assert_eq(report.headings[1].open_clocks, 1)
  assert_eq(report.headings[1].mismatch_count, 2)
  assert_eq(report.total_minutes, 1545L)
  assert_eq(report.open_clocks, 1)
  assert_eq(report.mismatch_count, 2)
  assert_eq(@calendar.format_minutes_hm(1575L), "26:15")
  assert_eq(@calendar.format_minutes_hm(-90L), "-1:30")
  assert_eq(@calendar.format_minutes_hm(0L), "0:00")

  let md = @calendar.render_clocktable_markdown(report)
  assert_true(md.contains("Project \\| Alpha"))
  assert_true(md.contains("26:15"))
  assert_true(md.contains("25:45"))
  assert_true(md.contains("-0:30"))
  assert_true(md.contains("**Total**"))
}

///|
test "JSON encodes Option as null (never []) and DueStatus/Date as expected" {
  let src =
    #|* Open Task
    #|CLOCK: [2026-12-04 Fri 09:00]
    #|
  let report_json = @json.to_json(@calendar.extract_clock_report(src)).stringify()
  assert_true(report_json.contains("\"end\":null"))
  assert_true(report_json.contains("\"declared_minutes\":null"))
  assert_true(report_json.contains("\"computed_minutes\":null"))
  assert_true(!report_json.contains("\"end\":["))

  let d_json = @json.to_json(unwrap_date("2026-12-28")).stringify()
  assert_eq(d_json, "\"2026-12-28\"")
  let w_json = @json.to_json(@calendar.Mon).stringify()
  assert_eq(w_json, "\"Mon\"")
  let s_json = @json.to_json(@calendar.Overdue(4)).stringify()
  assert_true(s_json.contains("\"status\":\"overdue\""))
  assert_true(s_json.contains("\"days\":4"))
}
