# `Nian-PM/orgmode/query`

Explainable heading query engine for `Nian-PM/orgmode` built on Kleene 3-valued logic (`Match` / `NoMatch` / `Unknown`).

## Features

- Composable `Predicate` AST covering workflow states (`Open`, `Done`, `Todo`), tags (`Tag`, `OwnTag`), priorities, properties, heading levels, ASCII case-insensitive title search, calendar dates (`DeadlineBefore`, `DeadlineOnOrBefore`, `ScheduledBetween`, `Overdue`, `DueSoon`), Org-roam ID links (`HasId`, `LinksToId`), visibility flags (`Archived`, `Commented`), and tree queries (`Ancestor`, `Descendant`).
- Kleene 3-valued `All`, `Any`, and `Not` propagate `Unknown` accurately for unconfigured TODO keywords and invalid planning timestamps.
- Memoized linear-time `Ancestor` and `Descendant` evaluation across heading trees with default exclusion of `COMMENT` and `:ARCHIVE:` subtrees.
- Deduplicated `Evidence` records and `query_report_to_json` encoding (`schema_version: "1.0"`, explicit JSON `null` for absent `Option` fields).
