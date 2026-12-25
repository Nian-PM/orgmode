///|
test "ast core constructors and equality" {
  let ts = @orgmode.Timestamp::{
    active: true,
    year: 2026,
    month: 12,
    day: 25,
    day_name: Some("Fri"),
    time_start: Some("14:00"),
    time_end: None,
    repeater: Some(@orgmode.Repeater::{
      kind: @orgmode.RepeaterKind::Cumulative,
      value: 1,
      unit: @orgmode.TimeUnit::Week,
    }),
    warning: None,
  }
  assert_eq(ts.year, 2026)
  assert_eq(ts.month, 12)
  assert_eq(ts.day, 25)
  assert_eq(@orgmode.Priority::A, @orgmode.Priority::A)
  assert_true(
    @orgmode.CheckboxState::Checked != @orgmode.CheckboxState::Unchecked,
  )
}
