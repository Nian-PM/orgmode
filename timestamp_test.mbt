///|
test "parse_timestamp active, inactive, range, repeater, and warning" {
  let active = @orgmode.parse_timestamp("<2026-12-25 Fri 14:00-15:30 +1w -2d>")
  match active {
    Some(ts) => {
      assert_true(ts.active)
      assert_eq(ts.year, 2026)
      assert_eq(ts.month, 12)
      assert_eq(ts.day, 25)
      assert_eq(ts.day_name, Some("Fri"))
      assert_eq(ts.time_start, Some("14:00"))
      assert_eq(ts.time_end, Some("15:30"))
      assert_eq(
        ts.repeater,
        Some(@orgmode.Repeater::{
          kind: @orgmode.RepeaterKind::Cumulative,
          value: 1,
          unit: @orgmode.TimeUnit::Week,
        }),
      )
      assert_eq(ts.warning, Some((2, @orgmode.TimeUnit::Day)))
      assert_eq(
        @orgmode.format_timestamp(ts),
        "<2026-12-25 Fri 14:00-15:30 +1w -2d>",
      )
    }
    None => fail("expected active timestamp")
  }
  let inactive = @orgmode.parse_timestamp("[2026-01-05 Mon ++2d]")
  match inactive {
    Some(ts) => {
      assert_true(!ts.active)
      assert_eq(@orgmode.format_timestamp(ts), "[2026-01-05 Mon ++2d]")
    }
    None => fail("expected inactive timestamp")
  }
  assert_eq(@orgmode.parse_timestamp("not-a-timestamp"), None)
}

///|
test "parse_planning_line handles SCHEDULED, DEADLINE, and CLOSED" {
  let line = "  SCHEDULED: <2026-12-26 Sat> DEADLINE: <2026-12-31 Thu 23:59>"
  match @orgmode.parse_planning_line(line) {
    Some(p) => {
      assert_true(p.scheduled is Some(_))
      assert_true(p.deadline is Some(_))
      assert_true(p.closed is None)
      assert_eq(
        @orgmode.format_planning(p),
        "DEADLINE: <2026-12-31 Thu 23:59> SCHEDULED: <2026-12-26 Sat>",
      )
    }
    None => fail("expected planning line")
  }
  assert_eq(@orgmode.parse_planning_line("regular paragraph text"), None)
}
