///|
/// Composable query predicate AST evaluated over `@orgmode.Analysis` headings.
#derive(Eq, Debug)
pub(all) enum Predicate {
  Open
  Done
  Todo(String)
  Tag(String)
  OwnTag(String)
  Priority(@orgmode.Priority)
  Property(String, String)
  HasProperty(String)
  Level(Int32)
  LevelAtMost(Int32)
  LevelAtLeast(Int32)
  TitleContains(String)
  DeadlineBefore(@calendar.Date)
  DeadlineOnOrBefore(@calendar.Date)
  ScheduledBetween(@calendar.Date, @calendar.Date)
  Overdue(@calendar.Date)
  DueSoon(@calendar.Date, Int32)
  HasPlanning
  Archived
  Commented
  HasId
  LinksToId(String)
  Ancestor(Predicate)
  Descendant(Predicate)
  All(Array[Predicate])
  Any(Array[Predicate])
  Not(Predicate)
}
