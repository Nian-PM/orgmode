# Nian-PM/orgmode/edit

Guarded surgical UTF-16 span editor for analyzed Org-mode documents (`@orgmode.Analysis`).

## Features

- Plans minimal non-overlapping UTF-16 `TextEdit` splices directly from pre-parsed `CstSection` spans (`stars_span`, `todo_span`, `priority_span`, `title_span`, `tags_span`, `properties_span`, `prop_slots`).
- Guards against stale snapshots (`StaleSnapshot`), tampered `EditPlan.edits`, unknown workflow keywords, repeater/LOGBOOK side effects (unless `allow_force=true`), invalid tags/property keys, and newline injection in values.
- Preserves CRLF vs LF line endings when inserting new `:PROPERTIES:` drawers or entries.
- Re-parses edited source via `@orgmode.parse_cst` to verify heading count and post-edit semantic invariants (for example refusing `ClearTodo` when a title begins with `DONE ` or `COMMENT `).
- Computes `unchanged_prefix_len`, `unchanged_suffix_len`, and `@diff.SemanticDiff`, with JSON encoders (`edit_plan_to_json`, `edit_result_to_json`, `edit_error_to_json`).

## Usage

```moonbit nocheck
///|
test "guarded todo edit" {
  let src = "* TODO Ship parser\n:PROPERTIES:\n:ID: ship-1\n:END:\n"
  let analysis = @orgmode.analyze(src)
  let plan = @edit.plan_edit(analysis, ById("ship-1"), SetTodo("DONE")).unwrap()
  let res = @edit.apply_checked(src, plan).unwrap()
  assert_eq(res.diff.impact.tasks_left_open, 1)
}
```
