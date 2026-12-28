///|
/// Anchor identity used to correlate headings across document revisions.
#derive(Eq, Debug)
pub(all) enum MatchKey {
  ById(String)
  ByCustomId(String)
  ByPath(Array[String], String, Int32)
}

///|
/// Change to a single TODO workflow keyword between two revisions.
#derive(Eq, Debug)
pub(all) enum WorkflowKeywordChange {
  AddedActive(String)
  AddedDone(String)
  Removed(String)
  FlippedToDone(String)
  FlippedToOpen(String)
}

///|
/// Individual semantic change observed on a heading.
#derive(Eq, Debug)
pub(all) enum HeadingChangeKind {
  Added
  Removed
  TitleChanged(before~ : String, after~ : String)
  HierarchyChanged(
    before_level~ : Int32,
    after_level~ : Int32,
    before_path~ : Array[String],
    after_path~ : Array[String],
    before_parent~ : MatchKey?,
    after_parent~ : MatchKey?,
  )
  TodoChanged(
    before_kw~ : String?,
    after_kw~ : String?,
    before_state~ : @orgmode.TodoState?,
    after_state~ : @orgmode.TodoState?,
  )
  PriorityChanged(before~ : @orgmode.Priority?, after~ : @orgmode.Priority?)
  TagsChanged(added~ : Array[String], removed~ : Array[String])
  PlanningChanged(
    scheduled_changed~ : Bool,
    deadline_changed~ : Bool,
    closed_changed~ : Bool,
  )
  PropertiesChanged(
    added~ : Array[(String, String)],
    removed~ : Array[(String, String)],
    updated~ : Array[(String, String, String)],
  )
  ArchiveChanged(before~ : Bool, after~ : Bool)
  CommentChanged(before~ : Bool, after~ : Bool)
}

///|
/// Aggregated semantic changes for a single heading across revisions.
#derive(Eq, Debug)
pub(all) struct HeadingDiff {
  key : MatchKey
  title : String
  before_line : Int32?
  after_line : Int32?
  changes : Array[HeadingChangeKind]
}

///|
/// Diagnostics added or resolved between revisions (multiset-diffed).
#derive(Eq, Debug)
pub(all) struct DiagnosticDelta {
  added : Array[@orgmode.Diagnostic]
  resolved : Array[@orgmode.Diagnostic]
}

///|
/// High-level semantic impact counters suitable for CI and AI agents.
#derive(Eq, Debug)
pub(all) struct ImpactSummary {
  tasks_entered_open : Int32
  tasks_left_open : Int32
  deadlines_affected : Int32
  tags_impacted : Int32
  headings_added : Int32
  headings_removed : Int32
  diagnostics_added : Int32
  diagnostics_resolved : Int32
}

///|
/// Complete semantic diff between two parsed Org CST documents.
#derive(Eq, Debug)
pub(all) struct SemanticDiff {
  before_hash : String
  after_hash : String
  workflow_changes : Array[WorkflowKeywordChange]
  heading_diffs : Array[HeadingDiff]
  diagnostics : DiagnosticDelta
  impact : ImpactSummary
}

///|
priv struct MatchState {
  b_secs : Array[@orgmode.CstSection]
  a_secs : Array[@orgmode.CstSection]
  b_match : Array[Int32]
  a_match : Array[Int32]
  b_key : Array[MatchKey?]
  a_key : Array[MatchKey?]
}

///|
fn is_ws(cu : Int32) -> Bool {
  cu == 32 || cu == 9 || cu == 10 || cu == 13 || cu == 12
}

///|
fn is_tok(cu : Int32) -> Bool {
  (cu >= 48 && cu <= 57) ||
  (cu >= 65 && cu <= 90) ||
  (cu >= 97 && cu <= 122) ||
  cu >= 128
}

///|
fn sec_title(sec : @orgmode.CstSection) -> String {
  @orgmode.trim_ascii(@orgmode.inlines_to_plain_text(sec.title))
}

///|
fn norm_title(raw : String) -> String {
  let u = @orgmode.to_upper_ascii(@orgmode.trim_ascii(raw))
  let sb = StringBuilder()
  let mut i = 0
  let mut gap = false
  let mut wrote = false
  while i < u.length() {
    if is_ws(u.code_unit_at(i).to_int()) {
      gap = wrote
      i = i + 1
      continue
    }
    let lo = i
    while i < u.length() && !is_ws(u.code_unit_at(i).to_int()) {
      i = i + 1
    }
    if gap {
      sb.write_string(" ")
      gap = false
    }
    sb.write_string(
      @orgmode.slice_source(u, @orgmode.Span::{ start: lo, end: i, }),
    )
    wrote = true
  }
  sb.to_string()
}

///|
fn title_tokens(raw : String) -> Array[String] {
  let u = @orgmode.to_upper_ascii(raw)
  let seen : Map[String, Bool] = Map([])
  let out : Array[String] = []
  let mut i = 0
  while i < u.length() {
    while i < u.length() && !is_tok(u.code_unit_at(i).to_int()) {
      i = i + 1
    }
    let lo = i
    while i < u.length() && is_tok(u.code_unit_at(i).to_int()) {
      i = i + 1
    }
    if i > lo {
      let t = @orgmode.slice_source(u, @orgmode.Span::{ start: lo, end: i, })
      if !seen.contains(t) {
        seen[t] = true
        out.push(t)
      }
    }
  }
  out
}

///|
fn token_overlap(a : Array[String], b : Array[String]) -> (Int32, Int32) {
  let set_a : Map[String, Bool] = Map([])
  for t in a {
    set_a[t] = true
  }
  let mut inter = 0
  for t in b {
    if set_a.contains(t) {
      inter = inter + 1
    }
  }
  (inter, a.length() + b.length() - inter)
}

///|
fn diff_workflow(
  before : @orgmode.WorkflowConfig,
  after : @orgmode.WorkflowConfig,
) -> Array[WorkflowKeywordChange] {
  let seen : Map[String, Bool] = Map([])
  let out : Array[WorkflowKeywordChange] = []
  for
    list in [
      @orgmode.workflow_all_keywords(before),
      @orgmode.workflow_all_keywords(after),
    ] {
    for kw in list {
      if seen.contains(kw) {
        continue
      }
      seen[kw] = true
      match
        (@orgmode.classify_todo(before, kw), @orgmode.classify_todo(after, kw)) {
        (@orgmode.Unconfigured, @orgmode.Open) => out.push(AddedActive(kw))
        (@orgmode.Unconfigured, @orgmode.Done) => out.push(AddedDone(kw))
        (@orgmode.Open, @orgmode.Unconfigured)
        | (@orgmode.Done, @orgmode.Unconfigured) => out.push(Removed(kw))
        (@orgmode.Open, @orgmode.Done) => out.push(FlippedToDone(kw))
        (@orgmode.Done, @orgmode.Open) => out.push(FlippedToOpen(kw))
        _ => ()
      }
    }
  }
  out
}

///|
fn link(st : MatchState, bi : Int32, ai : Int32, key : MatchKey) -> Unit {
  st.b_match[bi] = ai
  st.a_match[ai] = bi
  st.b_key[bi] = Some(key)
  st.a_key[ai] = Some(key)
}

///|
fn count_unique(
  secs : Array[@orgmode.CstSection],
  pick : (@orgmode.CstSection) -> String?,
) -> (Map[String, Int32], Map[String, Int32]) {
  let counts : Map[String, Int32] = Map([])
  let first : Map[String, Int32] = Map([])
  for i = 0; i < secs.length(); i = i + 1 {
    if pick(secs[i]) is Some(raw) {
      let v = @orgmode.trim_ascii(raw)
      if v.length() > 0 {
        let c = counts.get(v).unwrap_or(0)
        counts[v] = c + 1
        if c == 0 {
          first[v] = i
        }
      }
    }
  }
  (counts, first)
}

///|
fn match_anchor(
  st : MatchState,
  pick : (@orgmode.CstSection) -> String?,
  wrap : (String) -> MatchKey,
) -> Unit {
  let (bc, bf) = count_unique(st.b_secs, pick)
  let (ac, af) = count_unique(st.a_secs, pick)
  bc.each(fn(val, n) {
    if n == 1 && ac.get(val) == Some(1) {
      let bi = bf.get(val).unwrap()
      let ai = af.get(val).unwrap()
      if st.b_match[bi] < 0 && st.a_match[ai] < 0 {
        link(st, bi, ai, wrap(val))
      }
    }
  })
}

///|
fn b_parent_sig(st : MatchState, sec : @orgmode.CstSection) -> String {
  match sec.parent_index {
    None => "<root>"
    Some(p) =>
      if st.b_match[p] >= 0 {
        "P:" + st.b_match[p].to_string()
      } else {
        "UB:" + p.to_string()
      }
  }
}

///|
fn a_parent_sig(sec : @orgmode.CstSection) -> String {
  match sec.parent_index {
    None => "<root>"
    Some(p) => "P:" + p.to_string()
  }
}

///|
fn rename_bucket(
  st : MatchState,
  b_ids : Array[Int32],
  a_ids : Array[Int32],
) -> Unit {
  let prod = b_ids.length().to_int64() * a_ids.length().to_int64()
  if prod == 0L || prod > 40000L {
    return
  }
  let bt = b_ids.map(fn(bi) { title_tokens(sec_title(st.b_secs[bi])) })
  let at = a_ids.map(fn(ai) { title_tokens(sec_title(st.a_secs[ai])) })
  let cands : Array[(Int32, Int32, Int32, Int32)] = []
  for i = 0; i < b_ids.length(); i = i + 1 {
    for j = 0; j < a_ids.length(); j = j + 1 {
      let (inter, union) = token_overlap(bt[i], at[j])
      if inter > 0 && inter.to_int64() * 2L >= union.to_int64() {
        cands.push((b_ids[i], a_ids[j], inter, union))
      }
    }
  }
  let used = Array::make(cands.length(), false)
  while true {
    let mut best = -1
    for i = 0; i < cands.length(); i = i + 1 {
      if used[i] {
        continue
      }
      let (bi, ai, inter, union) = cands[i]
      if st.b_match[bi] >= 0 || st.a_match[ai] >= 0 {
        used[i] = true
        continue
      }
      if best < 0 ||
        inter.to_int64() * cands[best].3.to_int64() >
        cands[best].2.to_int64() * union.to_int64() {
        best = i
      }
    }
    if best < 0 {
      break
    }
    let (bi, ai, _, _) = cands[best]
    used[best] = true
    link(
      st,
      bi,
      ai,
      ByPath(st.a_secs[ai].path, norm_title(sec_title(st.a_secs[ai])), 0),
    )
  }
}

///|
fn match_level(st : MatchState, level : Int32) -> Unit {
  let a_ord : Map[String, Int32] = Map([])
  let a_idx : Map[String, Int32] = Map([])
  for ai = 0; ai < st.a_secs.length(); ai = ai + 1 {
    if st.a_secs[ai].level == level && st.a_match[ai] < 0 {
      let base = a_parent_sig(st.a_secs[ai]) +
        "\u{0}" +
        norm_title(sec_title(st.a_secs[ai]))
      let ord = a_ord.get(base).unwrap_or(0)
      a_ord[base] = ord + 1
      a_idx[base + "\u{0}" + ord.to_string()] = ai
    }
  }
  let b_ord : Map[String, Int32] = Map([])
  for bi = 0; bi < st.b_secs.length(); bi = bi + 1 {
    if st.b_secs[bi].level == level && st.b_match[bi] < 0 {
      let norm = norm_title(sec_title(st.b_secs[bi]))
      let base = b_parent_sig(st, st.b_secs[bi]) + "\u{0}" + norm
      let ord = b_ord.get(base).unwrap_or(0)
      b_ord[base] = ord + 1
      if a_idx.get(base + "\u{0}" + ord.to_string()) is Some(ai) &&
        st.a_match[ai] < 0 {
        link(st, bi, ai, ByPath(st.a_secs[ai].path, norm, ord))
      }
    }
  }
  let bb : Map[String, Array[Int32]] = Map([])
  let ab : Map[String, Array[Int32]] = Map([])
  for bi = 0; bi < st.b_secs.length(); bi = bi + 1 {
    if st.b_secs[bi].level == level && st.b_match[bi] < 0 {
      let s = b_parent_sig(st, st.b_secs[bi])
      match bb.get(s) {
        Some(v) => v.push(bi)
        None => bb[s] = [bi]
      }
    }
  }
  for ai = 0; ai < st.a_secs.length(); ai = ai + 1 {
    if st.a_secs[ai].level == level && st.a_match[ai] < 0 {
      let s = a_parent_sig(st.a_secs[ai])
      match ab.get(s) {
        Some(v) => v.push(ai)
        None => ab[s] = [ai]
      }
    }
  }
  bb.each(fn(s, bids) {
    if ab.get(s) is Some(aids) {
      rename_bucket(st, bids, aids)
    }
  })
}

///|
fn fill_fallback_keys(
  secs : Array[@orgmode.CstSection],
  keys : Array[MatchKey?],
) -> Unit {
  let ords : Map[String, Int32] = Map([])
  for i = 0; i < secs.length(); i = i + 1 {
    if keys[i] is None {
      let norm = norm_title(sec_title(secs[i]))
      let p = match secs[i].parent_index {
        None => "<root>"
        Some(x) => x.to_string()
      }
      let sig = p + "\u{0}" + norm
      let ord = ords.get(sig).unwrap_or(0)
      ords[sig] = ord + 1
      keys[i] = Some(ByPath(secs[i].path, norm, ord))
    }
  }
}

///|
fn match_sections(
  b_secs : Array[@orgmode.CstSection],
  a_secs : Array[@orgmode.CstSection],
) -> MatchState {
  let st = MatchState::{
    b_secs,
    a_secs,
    b_match: Array::make(b_secs.length(), -1),
    a_match: Array::make(a_secs.length(), -1),
    b_key: Array::make(b_secs.length(), None),
    a_key: Array::make(a_secs.length(), None),
  }
  match_anchor(st, fn(s) { s.id }, fn(v) { ById(v) })
  match_anchor(st, fn(s) { s.custom_id }, fn(v) { ByCustomId(v) })
  let mut max_lvl = 0
  for s in b_secs {
    if s.level > max_lvl {
      max_lvl = s.level
    }
  }
  for s in a_secs {
    if s.level > max_lvl {
      max_lvl = s.level
    }
  }
  for lvl = 1; lvl <= max_lvl; lvl = lvl + 1 {
    match_level(st, lvl)
  }
  fill_fallback_keys(b_secs, st.b_key)
  fill_fallback_keys(a_secs, st.a_key)
  st
}

///|
fn diff_tags(
  before : Array[String],
  after : Array[String],
) -> (Array[String], Array[String]) {
  let added : Array[String] = []
  let removed : Array[String] = []
  for t in after {
    if !before.contains(t) && !added.contains(t) {
      added.push(t)
    }
  }
  for t in before {
    if !after.contains(t) && !removed.contains(t) {
      removed.push(t)
    }
  }
  (added, removed)
}

///|
fn diff_props(
  before : Array[@orgmode.PropSlot],
  after : Array[@orgmode.PropSlot],
) -> (
  Array[(String, String)],
  Array[(String, String)],
  Array[(String, String, String)],
) {
  let bm : Map[String, String] = Map([])
  let am : Map[String, String] = Map([])
  for sl in before {
    bm[@orgmode.to_upper_ascii(@orgmode.trim_ascii(sl.key))] = sl.value
  }
  for sl in after {
    am[@orgmode.to_upper_ascii(@orgmode.trim_ascii(sl.key))] = sl.value
  }
  let added : Array[(String, String)] = []
  let removed : Array[(String, String)] = []
  let updated : Array[(String, String, String)] = []
  bm.each(fn(k, bv) {
    match am.get(k) {
      None => removed.push((k, bv))
      Some(av) => if bv != av { updated.push((k, bv, av)) }
    }
  })
  am.each(fn(k, av) { if !bm.contains(k) { added.push((k, av)) } })
  (added, removed, updated)
}

///|
fn planning_tuple(
  p : @orgmode.Planning?,
) -> (@orgmode.Timestamp?, @orgmode.Timestamp?, @orgmode.Timestamp?) {
  match p {
    Some(x) => (x.scheduled, x.deadline, x.closed)
    None => (None, None, None)
  }
}

///|
fn diff_pair(
  st : MatchState,
  b : @orgmode.CstSection,
  a : @orgmode.CstSection,
) -> Array[HeadingChangeKind] {
  let cs : Array[HeadingChangeKind] = []
  let (bt, at) = (sec_title(b), sec_title(a))
  if bt != at {
    cs.push(TitleChanged(before=bt, after=at))
  }
  let bp = match b.parent_index {
    Some(i) => st.b_key[i]
    None => None
  }
  let ap = match a.parent_index {
    Some(i) => st.a_key[i]
    None => None
  }
  if b.level != a.level || b.path != a.path || bp != ap {
    cs.push(
      HierarchyChanged(
        before_level=b.level,
        after_level=a.level,
        before_path=b.path,
        after_path=a.path,
        before_parent=bp,
        after_parent=ap,
      ),
    )
  }
  if b.todo != a.todo || b.todo_state != a.todo_state {
    cs.push(
      TodoChanged(
        before_kw=b.todo,
        after_kw=a.todo,
        before_state=b.todo_state,
        after_state=a.todo_state,
      ),
    )
  }
  if b.priority != a.priority {
    cs.push(PriorityChanged(before=b.priority, after=a.priority))
  }
  let (ta, tr) = diff_tags(b.effective_tags, a.effective_tags)
  if ta.length() > 0 || tr.length() > 0 {
    cs.push(TagsChanged(added=ta, removed=tr))
  }
  let (bs, bd, bc) = planning_tuple(b.planning)
  let (as_, ad, ac) = planning_tuple(a.planning)
  if bs != as_ || bd != ad || bc != ac {
    cs.push(
      PlanningChanged(
        scheduled_changed=bs != as_,
        deadline_changed=bd != ad,
        closed_changed=bc != ac,
      ),
    )
  }
  let (pa, pr, pu) = diff_props(b.prop_slots, a.prop_slots)
  if pa.length() > 0 || pr.length() > 0 || pu.length() > 0 {
    cs.push(PropertiesChanged(added=pa, removed=pr, updated=pu))
  }
  if b.is_archived != a.is_archived {
    cs.push(ArchiveChanged(before=b.is_archived, after=a.is_archived))
  }
  if b.is_commented != a.is_commented {
    cs.push(CommentChanged(before=b.is_commented, after=a.is_commented))
  }
  cs
}

///|
fn diag_code_str(code : @orgmode.DiagnosticCode) -> String {
  match code {
    @orgmode.UnclosedBlock => "UnclosedBlock"
    @orgmode.MalformedPropertyDrawer => "MalformedPropertyDrawer"
    @orgmode.DuplicateId => "DuplicateId"
    @orgmode.InvalidTimestamp => "InvalidTimestamp"
    @orgmode.WorkflowConflict => "WorkflowConflict"
    @orgmode.EmptyHeadingTitle => "EmptyHeadingTitle"
    @orgmode.ClockMismatch => "ClockMismatch"
  }
}

///|
fn diff_diagnostics(
  before : Array[@orgmode.Diagnostic],
  after : Array[@orgmode.Diagnostic],
) -> DiagnosticDelta {
  let rem : Map[String, Int32] = Map([])
  let a_counts : Map[String, Int32] = Map([])
  for d in before {
    let k = diag_code_str(d.code) + "\u{0}" + d.message
    rem[k] = rem.get(k).unwrap_or(0) + 1
  }
  let added : Array[@orgmode.Diagnostic] = []
  for d in after {
    let k = diag_code_str(d.code) + "\u{0}" + d.message
    a_counts[k] = a_counts.get(k).unwrap_or(0) + 1
    let c = rem.get(k).unwrap_or(0)
    if c > 0 {
      rem[k] = c - 1
    } else {
      added.push(d)
    }
  }
  let resolved : Array[@orgmode.Diagnostic] = []
  for d in before {
    let k = diag_code_str(d.code) + "\u{0}" + d.message
    let c = a_counts.get(k).unwrap_or(0)
    if c > 0 {
      a_counts[k] = c - 1
    } else {
      resolved.push(d)
    }
  }
  DiagnosticDelta::{ added, resolved, }
}

///|
fn has_deadline(sec : @orgmode.CstSection) -> Bool {
  match sec.planning {
    Some(p) => p.deadline is Some(_)
    None => false
  }
}

///|
fn collect_heading_diffs(
  st : MatchState,
  diagnostics : DiagnosticDelta,
) -> (Array[HeadingDiff], ImpactSummary) {
  let hds : Array[HeadingDiff] = []
  let mut enter = 0
  let mut leave = 0
  let mut dl = 0
  let mut tg = 0
  let mut add_n = 0
  let mut rem_n = 0
  for bi = 0; bi < st.b_secs.length(); bi = bi + 1 {
    let b = st.b_secs[bi]
    let ai = st.b_match[bi]
    if ai < 0 {
      rem_n = rem_n + 1
      if b.todo_state == Some(@orgmode.Open) {
        leave = leave + 1
      }
      if has_deadline(b) {
        dl = dl + 1
      }
      hds.push(HeadingDiff::{
        key: st.b_key[bi].unwrap(),
        title: sec_title(b),
        before_line: Some(b.location.line),
        after_line: None,
        changes: [Removed],
      })
    } else {
      let a = st.a_secs[ai]
      let cs = diff_pair(st, b, a)
      if cs.length() == 0 {
        continue
      }
      let (bo, ao) = (
        b.todo_state == Some(@orgmode.Open),
        a.todo_state == Some(@orgmode.Open),
      )
      if !bo && ao {
        enter = enter + 1
      } else if bo && !ao {
        leave = leave + 1
      }
      for c in cs {
        match c {
          PlanningChanged(deadline_changed=true, ..) => dl = dl + 1
          TagsChanged(added=ta, removed=tr) =>
            tg = tg + ta.length() + tr.length()
          _ => ()
        }
      }
      hds.push(HeadingDiff::{
        key: st.a_key[ai].unwrap(),
        title: sec_title(a),
        before_line: Some(b.location.line),
        after_line: Some(a.location.line),
        changes: cs,
      })
    }
  }
  for ai = 0; ai < st.a_secs.length(); ai = ai + 1 {
    if st.a_match[ai] < 0 {
      let a = st.a_secs[ai]
      add_n = add_n + 1
      if a.todo_state == Some(@orgmode.Open) {
        enter = enter + 1
      }
      if has_deadline(a) {
        dl = dl + 1
      }
      hds.push(HeadingDiff::{
        key: st.a_key[ai].unwrap(),
        title: sec_title(a),
        before_line: None,
        after_line: Some(a.location.line),
        changes: [Added],
      })
    }
  }
  let impact = ImpactSummary::{
    tasks_entered_open: enter,
    tasks_left_open: leave,
    deadlines_affected: dl,
    tags_impacted: tg,
    headings_added: add_n,
    headings_removed: rem_n,
    diagnostics_added: diagnostics.added.length(),
    diagnostics_resolved: diagnostics.resolved.length(),
  }
  (hds, impact)
}

///|
/// Computes a structural and semantic diff between two parsed Org CST documents.
pub fn diff_cst(
  before : @orgmode.CstDoc,
  after : @orgmode.CstDoc,
) -> SemanticDiff {
  let st = match_sections(before.sections, after.sections)
  let workflow_changes = diff_workflow(before.workflow, after.workflow)
  let diagnostics = diff_diagnostics(before.diagnostics, after.diagnostics)
  let (heading_diffs, impact) = collect_heading_diffs(st, diagnostics)
  SemanticDiff::{
    before_hash: before.buf.source_hash,
    after_hash: after.buf.source_hash,
    workflow_changes,
    heading_diffs,
    diagnostics,
    impact,
  }
}

///|
/// Convenience helper that parses both Org sources and computes their semantic diff.
pub fn diff_sources(before : String, after : String) -> SemanticDiff {
  diff_cst(@orgmode.parse_cst(before), @orgmode.parse_cst(after))
}

///|
fn fmt_change(c : HeadingChangeKind) -> String {
  match c {
    Added => "added"
    Removed => "removed"
    TitleChanged(before=b, after=a) => "title: '" + b + "' -> '" + a + "'"
    HierarchyChanged(before_level=bl, after_level=al, ..) =>
      "hierarchy: level " + bl.to_string() + " -> " + al.to_string()
    TodoChanged(before_kw=bk, after_kw=ak, ..) =>
      "todo: " + bk.unwrap_or("<none>") + " -> " + ak.unwrap_or("<none>")
    PriorityChanged(before=bp, after=ap) => {
      let fp = fn(p : @orgmode.Priority?) {
        match p {
          Some(@orgmode.A) => "[#A]"
          Some(@orgmode.B) => "[#B]"
          Some(@orgmode.C) => "[#C]"
          None => "<none>"
        }
      }
      "priority: " + fp(bp) + " -> " + fp(ap)
    }
    TagsChanged(added=ta, removed=tr) => {
      let ps : Array[String] = []
      for t in ta {
        ps.push("+" + t)
      }
      for t in tr {
        ps.push("-" + t)
      }
      "tags: " + ps.join(", ")
    }
    PlanningChanged(
      scheduled_changed=sc,
      deadline_changed=dc,
      closed_changed=cc,
    ) => {
      let ps : Array[String] = []
      if sc {
        ps.push("scheduled")
      }
      if dc {
        ps.push("deadline")
      }
      if cc {
        ps.push("closed")
      }
      "planning: " + ps.join(", ")
    }
    PropertiesChanged(added=pa, removed=pr, updated=pu) =>
      "properties: +" +
      pa.length().to_string() +
      " -" +
      pr.length().to_string() +
      " ~" +
      pu.length().to_string()
    ArchiveChanged(before=b, after=a) =>
      "archived: " + b.to_string() + " -> " + a.to_string()
    CommentChanged(before=b, after=a) =>
      "commented: " + b.to_string() + " -> " + a.to_string()
  }
}

///|
/// Renders a concise human- and agent-readable summary of a `SemanticDiff`.
pub fn render_diff_summary(diff : SemanticDiff) -> String {
  if diff.workflow_changes.length() == 0 &&
    diff.heading_diffs.length() == 0 &&
    diff.diagnostics.added.length() == 0 &&
    diff.diagnostics.resolved.length() == 0 {
    return "No semantic changes."
  }
  let im = diff.impact
  let out : Array[String] = [
    "Semantic diff " + diff.before_hash + " -> " + diff.after_hash,
    "Impact: +" +
    im.headings_added.to_string() +
    " -" +
    im.headings_removed.to_string() +
    " headings, open +" +
    im.tasks_entered_open.to_string() +
    "/-" +
    im.tasks_left_open.to_string() +
    ", deadlines " +
    im.deadlines_affected.to_string() +
    ", tags " +
    im.tags_impacted.to_string() +
    ", diagnostics +" +
    im.diagnostics_added.to_string() +
    "/-" +
    im.diagnostics_resolved.to_string(),
  ]
  if diff.workflow_changes.length() > 0 {
    out.push("Workflow:")
    for wc in diff.workflow_changes {
      let s = match wc {
        AddedActive(kw) => "  +active " + kw
        AddedDone(kw) => "  +done " + kw
        Removed(kw) => "  -removed " + kw
        FlippedToDone(kw) => "  flip->done " + kw
        FlippedToOpen(kw) => "  flip->open " + kw
      }
      out.push(s)
    }
  }
  if diff.heading_diffs.length() > 0 {
    out.push("Headings:")
    for hd in diff.heading_diffs {
      let tag = match (hd.before_line, hd.after_line) {
        (None, Some(_)) => "[+]"
        (Some(_), None) => "[-]"
        _ => "[~]"
      }
      out.push(
        "  " +
        tag +
        " " +
        hd.title +
        " (" +
        hd.changes.map(fmt_change).join("; ") +
        ")",
      )
    }
  }
  if diff.diagnostics.added.length() > 0 ||
    diff.diagnostics.resolved.length() > 0 {
    out.push("Diagnostics:")
    for d in diff.diagnostics.added {
      out.push("  + " + diag_code_str(d.code) + ": " + d.message)
    }
    for d in diff.diagnostics.resolved {
      out.push("  - " + diag_code_str(d.code) + ": " + d.message)
    }
  }
  out.join("\n")
}

///|
fn j_num(n : Int32) -> Json {
  Json::number(n.to_double())
}

///|
fn j_opt_int(opt : Int32?) -> Json {
  match opt {
    Some(v) => j_num(v)
    None => Json::null()
  }
}

///|
fn j_strs(xs : Array[String]) -> Json {
  Json::array(xs.map(fn(s) { Json::string(s) }))
}

///|
fn j_key(k : MatchKey) -> Json {
  match k {
    ById(v) =>
      Json::object(
        Map([("kind", Json::string("id")), ("value", Json::string(v))]),
      )
    ByCustomId(v) =>
      Json::object(
        Map([("kind", Json::string("custom_id")), ("value", Json::string(v))]),
      )
    ByPath(p, t, o) =>
      Json::object(
        Map([
          ("kind", Json::string("path")),
          ("path", j_strs(p)),
          ("title", Json::string(t)),
          ("ordinal", j_num(o)),
        ]),
      )
  }
}

///|
fn j_opt_key(opt : MatchKey?) -> Json {
  match opt {
    Some(k) => j_key(k)
    None => Json::null()
  }
}

///|
fn j_opt_state(opt : @orgmode.TodoState?) -> Json {
  match opt {
    Some(s) => @json.to_json(s)
    None => Json::null()
  }
}

///|
fn j_opt_prio(opt : @orgmode.Priority?) -> Json {
  match opt {
    Some(p) => @json.to_json(p)
    None => Json::null()
  }
}

///|
fn j_change(c : HeadingChangeKind) -> Json {
  match c {
    Added => Json::object(Map([("kind", Json::string("added"))]))
    Removed => Json::object(Map([("kind", Json::string("removed"))]))
    TitleChanged(before=b, after=a) =>
      Json::object(
        Map([
          ("kind", Json::string("title_changed")),
          ("before", Json::string(b)),
          ("after", Json::string(a)),
        ]),
      )
    HierarchyChanged(
      before_level=bl,
      after_level=al,
      before_path=bp,
      after_path=ap,
      before_parent=bpar,
      after_parent=apar,
    ) =>
      Json::object(
        Map([
          ("kind", Json::string("hierarchy_changed")),
          ("before_level", j_num(bl)),
          ("after_level", j_num(al)),
          ("before_path", j_strs(bp)),
          ("after_path", j_strs(ap)),
          ("before_parent", j_opt_key(bpar)),
          ("after_parent", j_opt_key(apar)),
        ]),
      )
    TodoChanged(before_kw=bk, after_kw=ak, before_state=bs, after_state=as_) =>
      Json::object(
        Map([
          ("kind", Json::string("todo_changed")),
          ("before_kw", @orgmode.opt_string_to_json(bk)),
          ("after_kw", @orgmode.opt_string_to_json(ak)),
          ("before_state", j_opt_state(bs)),
          ("after_state", j_opt_state(as_)),
        ]),
      )
    PriorityChanged(before=bp, after=ap) =>
      Json::object(
        Map([
          ("kind", Json::string("priority_changed")),
          ("before", j_opt_prio(bp)),
          ("after", j_opt_prio(ap)),
        ]),
      )
    TagsChanged(added=ta, removed=tr) =>
      Json::object(
        Map([
          ("kind", Json::string("tags_changed")),
          ("added", j_strs(ta)),
          ("removed", j_strs(tr)),
        ]),
      )
    PlanningChanged(
      scheduled_changed=sc,
      deadline_changed=dc,
      closed_changed=cc,
    ) =>
      Json::object(
        Map([
          ("kind", Json::string("planning_changed")),
          ("scheduled_changed", Json::boolean(sc)),
          ("deadline_changed", Json::boolean(dc)),
          ("closed_changed", Json::boolean(cc)),
        ]),
      )
    PropertiesChanged(added=pa, removed=pr, updated=pu) => {
      let kv = fn(p : (String, String)) {
        Json::object(
          Map([("key", Json::string(p.0)), ("value", Json::string(p.1))]),
        )
      }
      let up = fn(p : (String, String, String)) {
        Json::object(
          Map([
            ("key", Json::string(p.0)),
            ("before", Json::string(p.1)),
            ("after", Json::string(p.2)),
          ]),
        )
      }
      Json::object(
        Map([
          ("kind", Json::string("properties_changed")),
          ("added", Json::array(pa.map(kv))),
          ("removed", Json::array(pr.map(kv))),
          ("updated", Json::array(pu.map(up))),
        ]),
      )
    }
    ArchiveChanged(before=b, after=a) =>
      Json::object(
        Map([
          ("kind", Json::string("archive_changed")),
          ("before", Json::boolean(b)),
          ("after", Json::boolean(a)),
        ]),
      )
    CommentChanged(before=b, after=a) =>
      Json::object(
        Map([
          ("kind", Json::string("comment_changed")),
          ("before", Json::boolean(b)),
          ("after", Json::boolean(a)),
        ]),
      )
  }
}

///|
/// Encodes a `SemanticDiff` as JSON with explicit `null` for every absent `Option`.
pub fn semantic_diff_to_json(diff : SemanticDiff) -> Json {
  let wf = diff.workflow_changes.map(fn(wc) {
    let (kind, kw) = match wc {
      AddedActive(k) => ("added_active", k)
      AddedDone(k) => ("added_done", k)
      Removed(k) => ("removed", k)
      FlippedToDone(k) => ("flipped_to_done", k)
      FlippedToOpen(k) => ("flipped_to_open", k)
    }
    Json::object(
      Map([("kind", Json::string(kind)), ("keyword", Json::string(kw))]),
    )
  })
  let hds = diff.heading_diffs.map(fn(hd) {
    Json::object(
      Map([
        ("key", j_key(hd.key)),
        ("title", Json::string(hd.title)),
        ("before_line", j_opt_int(hd.before_line)),
        ("after_line", j_opt_int(hd.after_line)),
        ("changes", Json::array(hd.changes.map(j_change))),
      ]),
    )
  })
  let im = diff.impact
  Json::object(
    Map([
      ("before_hash", Json::string(diff.before_hash)),
      ("after_hash", Json::string(diff.after_hash)),
      ("workflow_changes", Json::array(wf)),
      ("heading_diffs", Json::array(hds)),
      (
        "diagnostics",
        Json::object(
          Map([
            (
              "added",
              Json::array(
                diff.diagnostics.added.map(fn(d) { @json.to_json(d) }),
              ),
            ),
            (
              "resolved",
              Json::array(
                diff.diagnostics.resolved.map(fn(d) { @json.to_json(d) }),
              ),
            ),
          ]),
        ),
      ),
      (
        "impact",
        Json::object(
          Map([
            ("tasks_entered_open", j_num(im.tasks_entered_open)),
            ("tasks_left_open", j_num(im.tasks_left_open)),
            ("deadlines_affected", j_num(im.deadlines_affected)),
            ("tags_impacted", j_num(im.tags_impacted)),
            ("headings_added", j_num(im.headings_added)),
            ("headings_removed", j_num(im.headings_removed)),
            ("diagnostics_added", j_num(im.diagnostics_added)),
            ("diagnostics_resolved", j_num(im.diagnostics_resolved)),
          ]),
        ),
      ),
    ]),
  )
}
