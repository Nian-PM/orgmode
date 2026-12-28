# Nian-PM/orgmode/diff

Semantic diff engine for parsed Org-mode CST documents (`@orgmode.CstDoc`).

## Features

- Workflow keyword diffing, detecting `|` state flips between active and done states.
- 3-tier heading matching:
  1. Unique `:ID:` match
  2. Unique `:CUSTOM_ID:` match
  3. Top-down parent-matched path + normalized title + ordinal, with a bounded token-overlap fallback (`left * right <= 40000`) for renamed headings under the same parent
- Change detection for title, hierarchy (including reparenting across duplicate-named parents), TODO keyword/state, priority, effective tags, planning timestamps, properties, archive flag, and comment flag.
- Multiset diagnostic delta (`added` / `resolved`) resilient to line shifts.
- Summary rendering (`render_diff_summary`) and JSON encoding (`semantic_diff_to_json`) with explicit `null` values for absent `Option` fields.

## Usage

```moonbit nocheck
///|
test "semantic diff" {
  let before = "* TODO Ship parser\n"
  let after = "* DONE Ship parser\n"
  let diff = @diff.diff_sources(before, after)
  assert_eq(diff.impact.tasks_left_open, 1)
  let _summary = @diff.render_diff_summary(diff)
  let _json = @diff.semantic_diff_to_json(diff)
}
```
