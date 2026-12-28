///|
/// Default TODO keywords recognized when no custom workflow is declared.
pub fn default_todo_keywords() -> Array[String] {
  ["TODO", "NEXT", "IN-PROGRESS", "WAITING", "HOLD", "DONE", "CANCELED"]
}

///|
/// Default Org-mode workflow configuration split into active and done states.
pub fn default_workflow_config() -> WorkflowConfig {
  WorkflowConfig::{
    active: ["TODO", "NEXT", "IN-PROGRESS", "WAITING", "HOLD"],
    done: ["DONE", "CANCELED"],
  }
}

///|
/// Returns all recognized TODO keywords (`active` followed by `done`, deduplicated).
pub fn workflow_all_keywords(config : WorkflowConfig) -> Array[String] {
  let out : Array[String] = []
  for kw in config.active {
    if !out.contains(kw) {
      out.push(kw)
    }
  }
  for kw in config.done {
    if !out.contains(kw) {
      out.push(kw)
    }
  }
  out
}

///|
/// Strips optional fast-access/logging suffixes like `(t)` or `(d@/!)` from a keyword span.
fn strip_todo_shortcut_span(s : String, lo : Int32, hi : Int32) -> String {
  let mut end = hi
  for i = lo; i < hi; i = i + 1 {
    if cu_at(s, i) == 40 {
      // '('
      end = i
      break
    }
  }
  if end > lo {
    slice_range(s, lo, end)
  } else {
    ""
  }
}

///|
/// Parses a single `#+TODO:` / `#+SEQ_TODO:` / `#+TYP_TODO:` value span into
/// active/done keyword lists and whether multiple `|` separators appeared.
/// Per Emacs Org-mode spec, when `|` is omitted, the last raw keyword is `Done`
/// (split BEFORE deduplicating so duplicate conflicts like `OPEN REVIEW OPEN` surface).
fn parse_workflow_value_span(
  s : String,
  lo : Int32,
  hi : Int32,
) -> (Array[String], Array[String], Array[String], Bool) {
  let raw_before : Array[String] = []
  let raw_after : Array[String] = []
  let ordered_unique : Array[String] = []
  let mut bar_count = 0
  for tok in split_ws_spans(s, lo, hi) {
    if tok.end - tok.start == 1 && cu_at(s, tok.start) == 124 {
      // '|'
      bar_count = bar_count + 1
      continue
    }
    let kw = strip_todo_shortcut_span(s, tok.start, tok.end)
    if kw.length() == 0 {
      continue
    }
    if !ordered_unique.contains(kw) {
      ordered_unique.push(kw)
    }
    if bar_count == 0 {
      raw_before.push(kw)
    } else {
      raw_after.push(kw)
    }
  }
  if bar_count == 0 && raw_before.length() > 0 {
    let last = raw_before.pop().unwrap()
    raw_after.push(last)
  }
  let active : Array[String] = []
  for kw in raw_before {
    if !active.contains(kw) {
      active.push(kw)
    }
  }
  let done : Array[String] = []
  for kw in raw_after {
    if !done.contains(kw) {
      done.push(kw)
    }
  }
  (active, done, ordered_unique, bar_count > 1)
}

///|
/// Parses the value of a single `#+TODO:`, `#+SEQ_TODO:`, or `#+TYP_TODO:` line.
pub fn parse_workflow_line(value : String) -> WorkflowConfig {
  let (active, done, _, _) = parse_workflow_value_span(value, 0, value.length())
  WorkflowConfig::{ active, done, }
}

///|
/// Classifies a TODO keyword under `config`.
pub fn classify_todo(config : WorkflowConfig, kw : String) -> TodoState {
  if config.done.contains(kw) {
    TodoState::Done
  } else if config.active.contains(kw) {
    TodoState::Open
  } else {
    TodoState::Unconfigured
  }
}

///|
/// Incremental accumulator invoked by the single-pass scanner whenever a
/// top-level `#+TODO`, `#+SEQ_TODO`, or `#+TYP_TODO` keyword is seen outside verbatim blocks.
priv struct WorkflowBuilder {
  active : Array[String]
  done : Array[String]
  lines : Array[(String, Int32)]
  conflicts : Array[(Int32, String, Span)]
}

///|
fn WorkflowBuilder::new() -> WorkflowBuilder {
  WorkflowBuilder::{ active: [], done: [], lines: [], conflicts: [], }
}

///|
fn WorkflowBuilder::add_directive(
  self : WorkflowBuilder,
  s : String,
  key : String,
  val_lo : Int32,
  val_hi : Int32,
  line_idx_0 : Int32,
  line_span : Span,
) -> Unit {
  let (la, ld, unique_on_line, multi_bar) = parse_workflow_value_span(
    s, val_lo, val_hi,
  )
  let line_1 = line_idx_0 + 1
  for kw in unique_on_line {
    self.lines.push((kw, line_1))
  }
  if multi_bar {
    self.conflicts.push(
      (
        line_idx_0,
        "Multiple '|' separators in #+" + key + " workflow directive",
        line_span,
      ),
    )
  }
  for kw in la {
    if self.done.contains(kw) || ld.contains(kw) {
      self.conflicts.push(
        (
          line_idx_0,
          "Workflow keyword '" +
          kw +
          "' is declared in both active and done states",
          line_span,
        ),
      )
    }
    if !self.active.contains(kw) {
      self.active.push(kw)
    }
  }
  for kw in ld {
    if self.active.contains(kw) && !la.contains(kw) {
      self.conflicts.push(
        (
          line_idx_0,
          "Workflow keyword '" +
          kw +
          "' is declared in both active and done states",
          line_span,
        ),
      )
    }
    if !self.done.contains(kw) {
      self.done.push(kw)
    }
  }
}

///|
fn WorkflowBuilder::build(self : WorkflowBuilder) -> WorkflowConfig {
  if self.active.length() > 0 || self.done.length() > 0 {
    WorkflowConfig::{ active: self.active, done: self.done, }
  } else {
    default_workflow_config()
  }
}
