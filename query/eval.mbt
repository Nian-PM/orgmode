///|
/// Kleene 3-valued truth outcome for predicate evaluation.
#derive(Eq, Debug)
pub(all) enum TruthVal {
  Match
  NoMatch
  Unknown
}

///|
/// Single explainability record explaining why a heading matched or was unknown.
#derive(Eq, Debug)
pub(all) struct Evidence {
  kind : String
  line : Int32
  detail : String
}

///|
/// Matched or unknown heading returned inside a `QueryReport`.
#derive(Eq, Debug)
pub(all) struct QueryMatch {
  heading_index : Int32
  level : Int32
  title : String
  todo : String?
  todo_state : @orgmode.TodoState?
  priority : @orgmode.Priority?
  line : Int32
  evidence : Array[Evidence]
}

///|
/// Explainable query evaluation report with explicit visibility accounting.
#derive(Eq, Debug)
pub(all) struct QueryReport {
  schema_version : String
  source_hash : String
  matches : Array[QueryMatch]
  unknowns : Array[QueryMatch]
  total_headings : Int32
  excluded_commented : Int32
  excluded_archived : Int32
}

///|
priv struct EvBuf {
  items : Array[Evidence]
  seen : Map[String, Bool]
}

///|
fn EvBuf::push(
  self : EvBuf,
  kind : String,
  line : Int32,
  detail : String,
) -> Unit {
  let key = kind + "\n" + line.to_string() + "\n" + detail
  if self.seen.get(key) is None {
    self.seen[key] = true
    self.items.push(Evidence::{ kind, line, detail, })
  }
}

///|
priv struct QueryCtx {
  analysis : @orgmode.Analysis
  visible : Array[Bool]
  children : Array[Array[Int32]]
  links_by_heading : Map[Int32, Array[(String, Int32)]]
  titles : Array[String]
  invalid_plan_line : Array[Int32]
}

///|
priv enum DateSlot {
  Present(@calendar.Date, Int32)
  Absent
  Invalid(Int32, String)
}

///|
fn tag_origin_label(sec : @orgmode.CstSection, tag : String) -> String {
  for pair in sec.tag_sources {
    if pair.0 == tag {
      return match pair.1 {
        Own => "own:" + tag
        Inherited(_) => "inherited:" + tag
        FileTag => "filetag:" + tag
      }
    }
  }
  tag
}

///|
fn lookup_date(
  ctx : QueryCtx,
  i : Int32,
  kind : @orgmode.PlanningKind,
) -> DateSlot {
  let sec = ctx.analysis.headings[i]
  for sl in sec.planning_slots {
    if sl.kind == kind {
      let ln = ctx.analysis.line_index.offset_to_position(sl.ts_span.start).line
      return match @calendar.date_from_timestamp(sl.timestamp) {
        Some(d) => Present(d, ln)
        None => Invalid(ln, @orgmode.format_timestamp(sl.timestamp))
      }
    }
  }
  match sec.planning {
    Some(p) =>
      match
        (match kind {
          Scheduled => p.scheduled
          Deadline => p.deadline
          Closed => p.closed
        }) {
        Some(ts) =>
          match @calendar.date_from_timestamp(ts) {
            Some(d) => Present(d, sec.location.line)
            None => Invalid(sec.location.line, @orgmode.format_timestamp(ts))
          }
        None => Absent
      }
    None =>
      if ctx.invalid_plan_line[i] >= 0 {
        Invalid(ctx.invalid_plan_line[i], "invalid planning")
      } else {
        Absent
      }
  }
}

///|
fn eval_due(
  ctx : QueryCtx,
  i : Int32,
  today : @calendar.Date,
  window : Int32?,
  ev : EvBuf,
) -> TruthVal {
  let sec = ctx.analysis.headings[i]
  if sec.todo_state == Some(Done) ||
    (window is Some(w) && w < 0) ||
    (sec.planning is Some(p) && p.closed is Some(_)) {
    return NoMatch
  }
  match lookup_date(ctx, i, Deadline) {
    Absent => NoMatch
    Invalid(ln, raw) => {
      ev.push("invalid_deadline", ln, raw)
      Unknown
    }
    Present(dd, ln) => {
      let hit = match (window, sec.planning) {
        (None, Some(p)) =>
          match @calendar.evaluate_planning(p, today) {
            Overdue(d) => Some(("overdue", "-" + d.to_string() + "d"))
            _ => None
          }
        (Some(w), _) => {
          let diff = @calendar.days_between(today, dd)
          if diff >= 0 && diff <= w {
            Some(("due_soon", "+" + diff.to_string() + "d"))
          } else {
            None
          }
        }
        _ => None
      }
      match hit {
        None => NoMatch
        Some((kind, delta)) => {
          ev.push(kind, ln, @calendar.format_iso(dd) + " (" + delta + ")")
          if sec.todo_state == Some(Unconfigured) {
            ev.push(
              "todo_unconfigured",
              sec.location.line,
              sec.todo.unwrap_or(""),
            )
            Unknown
          } else {
            Match
          }
        }
      }
    }
  }
}

///|
fn eval_date_range(
  ctx : QueryCtx,
  i : Int32,
  kind : @orgmode.PlanningKind,
  label : String,
  lo : @calendar.Date?,
  hi : @calendar.Date,
  inclusive_hi : Bool,
  ev : EvBuf,
) -> TruthVal {
  match lookup_date(ctx, i, kind) {
    Absent => NoMatch
    Invalid(ln, raw) => {
      ev.push("invalid_" + label, ln, raw)
      Unknown
    }
    Present(d, ln) => {
      let ok_lo = match lo {
        Some(l) => @calendar.compare_dates(d, l) >= 0
        None => true
      }
      let c = @calendar.compare_dates(d, hi)
      let ok_hi = if inclusive_hi { c <= 0 } else { c < 0 }
      if ok_lo && ok_hi {
        ev.push(label, ln, @calendar.format_iso(d))
        Match
      } else {
        NoMatch
      }
    }
  }
}

///|
fn eval_prop(
  sec : @orgmode.CstSection,
  key : String,
  val : String?,
  ev : EvBuf,
) -> TruthVal {
  let uk = @orgmode.to_upper_ascii(key)
  for sl in sec.prop_slots {
    if @orgmode.to_upper_ascii(sl.key) == uk {
      match val {
        None => {
          ev.push("property", sl.line, sl.key)
          return Match
        }
        Some(v) if sl.value == v => {
          ev.push("property", sl.line, sl.key + "=" + v)
          return Match
        }
        _ => ()
      }
    }
  }
  NoMatch
}

///|
fn eval_todo_state(
  sec : @orgmode.CstSection,
  want : @orgmode.TodoState,
  ev : EvBuf,
) -> TruthVal {
  match sec.todo_state {
    Some(Unconfigured) => {
      ev.push("todo_unconfigured", sec.location.line, sec.todo.unwrap_or(""))
      Unknown
    }
    Some(st) if st == want => {
      ev.push("todo", sec.location.line, sec.todo.unwrap_or(""))
      Match
    }
    _ => NoMatch
  }
}

///|
fn eval_leaf(
  ctx : QueryCtx,
  i : Int32,
  pred : Predicate,
  ev : EvBuf,
) -> TruthVal {
  let sec = ctx.analysis.headings[i]
  let ln = sec.location.line
  match pred {
    Open => eval_todo_state(sec, Open, ev)
    Done => eval_todo_state(sec, Done, ev)
    Todo(kw) =>
      if sec.todo == Some(kw) {
        ev.push("todo", ln, kw)
        Match
      } else {
        NoMatch
      }
    Tag(t) =>
      if sec.effective_tags.contains(t) {
        ev.push("tag", ln, tag_origin_label(sec, t))
        Match
      } else {
        NoMatch
      }
    OwnTag(t) =>
      if sec.own_tags.contains(t) {
        ev.push("own_tag", ln, t)
        Match
      } else {
        NoMatch
      }
    Priority(p) =>
      if sec.priority == Some(p) {
        ev.push(
          "priority",
          ln,
          match p {
            A => "[#A]"
            B => "[#B]"
            C => "[#C]"
          },
        )
        Match
      } else {
        NoMatch
      }
    Property(k, v) => eval_prop(sec, k, Some(v), ev)
    HasProperty(k) => eval_prop(sec, k, None, ev)
    Level(lv) =>
      if sec.level == lv {
        ev.push("level", ln, lv.to_string())
        Match
      } else {
        NoMatch
      }
    LevelAtMost(lv) =>
      if sec.level <= lv {
        ev.push("level", ln, sec.level.to_string())
        Match
      } else {
        NoMatch
      }
    LevelAtLeast(lv) =>
      if sec.level >= lv {
        ev.push("level", ln, sec.level.to_string())
        Match
      } else {
        NoMatch
      }
    TitleContains(sub) =>
      if @orgmode.contains_ascii_ci(ctx.titles[i], sub) {
        ev.push("title", ln, sub)
        Match
      } else {
        NoMatch
      }
    DeadlineBefore(d) =>
      eval_date_range(ctx, i, Deadline, "deadline", None, d, false, ev)
    DeadlineOnOrBefore(d) =>
      eval_date_range(ctx, i, Deadline, "deadline", None, d, true, ev)
    ScheduledBetween(lo, hi) =>
      eval_date_range(ctx, i, Scheduled, "scheduled", Some(lo), hi, true, ev)
    Overdue(today) => eval_due(ctx, i, today, None, ev)
    DueSoon(today, days) => eval_due(ctx, i, today, Some(days), ev)
    HasPlanning =>
      if sec.planning is Some(_) {
        ev.push("planning", ln, "present")
        Match
      } else {
        NoMatch
      }
    Archived =>
      if sec.is_archived {
        ev.push("archived", ln, "archived")
        Match
      } else {
        NoMatch
      }
    Commented =>
      if sec.is_commented {
        ev.push("commented", ln, "commented")
        Match
      } else {
        NoMatch
      }
    HasId =>
      match sec.id {
        Some(id) => {
          ev.push("id", ln, id)
          Match
        }
        None => NoMatch
      }
    LinksToId(target) => {
      let mut found = false
      match ctx.links_by_heading.get(sec.index) {
        Some(lks) =>
          for pair in lks {
            if pair.0 == target {
              ev.push("link_id", pair.1, target)
              found = true
            }
          }
        None => ()
      }
      if found {
        Match
      } else {
        NoMatch
      }
    }
    Ancestor(_) | Descendant(_) | All(_) | Any(_) | Not(_) => NoMatch
  }
}

///|
fn pick_wit(
  best : TruthVal,
  w : Int32,
  cand : TruthVal,
  cw : Int32,
) -> (TruthVal, Int32) {
  match (cand, best) {
    (Match, NoMatch) | (Match, Unknown) => (Match, cw)
    (Unknown, NoMatch) => (Unknown, cw)
    _ => (best, w)
  }
}

///|
fn eval_tree(
  ctx : QueryCtx,
  sub : Predicate,
  is_ancestor : Bool,
) -> (Array[TruthVal], Array[Array[Evidence]]) {
  let n = ctx.analysis.headings.length()
  let (sub_vals, _) = eval_vec(ctx, sub)
  let vals = Array::make(n, NoMatch)
  let evs : Array[Array[Evidence]] = Array::make(n, [])
  let wit = Array::make(n, -1)
  let kind = if is_ancestor { "ancestor" } else { "descendant" }
  if is_ancestor {
    for i = 0; i < n; i = i + 1 {
      match ctx.analysis.headings[i].parent_index {
        Some(p) if p >= 0 && p < n => {
          let (b, w) = if ctx.visible[p] {
            pick_wit(vals[p], wit[p], sub_vals[p], p)
          } else {
            (vals[p], wit[p])
          }
          vals[i] = b
          wit[i] = w
          if ctx.visible[i] && b != NoMatch && w >= 0 {
            evs[i] = [
              Evidence::{
                kind,
                line: ctx.analysis.headings[w].location.line,
                detail: ctx.titles[w],
              },
            ]
          }
        }
        _ => ()
      }
    }
  } else {
    for i = n - 1; i >= 0; i = i - 1 {
      let mut best = NoMatch
      let mut w = -1
      for c in ctx.children[i] {
        if !ctx.visible[c] {
          continue
        }
        let (b1, w1) = pick_wit(best, w, sub_vals[c], c)
        let (b2, w2) = pick_wit(b1, w1, vals[c], wit[c])
        best = b2
        w = w2
      }
      vals[i] = best
      wit[i] = w
      if ctx.visible[i] && best != NoMatch && w >= 0 {
        evs[i] = [
          Evidence::{
            kind,
            line: ctx.analysis.headings[w].location.line,
            detail: ctx.titles[w],
          },
        ]
      }
    }
  }
  (vals, evs)
}

///|
fn eval_bool_op(
  ctx : QueryCtx,
  preds : Array[Predicate],
  is_all : Bool,
) -> (Array[TruthVal], Array[Array[Evidence]]) {
  let n = ctx.analysis.headings.length()
  let res = preds.map(fn(p) { eval_vec(ctx, p) })
  let vals = Array::make(n, NoMatch)
  let evs : Array[Array[Evidence]] = Array::make(n, [])
  for i = 0; i < n; i = i + 1 {
    if !ctx.visible[i] {
      continue
    }
    let mut t = false
    let mut f = false
    let mut u = false
    for pair in res {
      match pair.0[i] {
        Match => t = true
        NoMatch => f = true
        Unknown => u = true
      }
    }
    let v = if is_all {
      if f {
        NoMatch
      } else if u {
        Unknown
      } else {
        Match
      }
    } else if t {
      Match
    } else if u {
      Unknown
    } else {
      NoMatch
    }
    vals[i] = v
    if v != NoMatch {
      let buf = EvBuf::{ items: [], seen: Map([]), }
      for pair in res {
        if pair.0[i] == v {
          for e in pair.1[i] {
            buf.push(e.kind, e.line, e.detail)
          }
        }
      }
      evs[i] = buf.items
    }
  }
  (vals, evs)
}

///|
fn eval_vec(
  ctx : QueryCtx,
  pred : Predicate,
) -> (Array[TruthVal], Array[Array[Evidence]]) {
  let n = ctx.analysis.headings.length()
  match pred {
    Ancestor(sub) => eval_tree(ctx, sub, true)
    Descendant(sub) => eval_tree(ctx, sub, false)
    All(preds) => eval_bool_op(ctx, preds, true)
    Any(preds) => eval_bool_op(ctx, preds, false)
    Not(sub) => {
      let (sv, se) = eval_vec(ctx, sub)
      let vals = Array::make(n, NoMatch)
      let evs : Array[Array[Evidence]] = Array::make(n, [])
      for i = 0; i < n; i = i + 1 {
        if !ctx.visible[i] {
          continue
        }
        vals[i] = match sv[i] {
          Match => NoMatch
          NoMatch => Match
          Unknown => Unknown
        }
        match vals[i] {
          Unknown => evs[i] = se[i]
          Match =>
            evs[i] = [
              Evidence::{
                kind: "not",
                line: ctx.analysis.headings[i].location.line,
                detail: "negated predicate did not match",
              },
            ]
          NoMatch => ()
        }
      }
      (vals, evs)
    }
    _ => {
      let vals = Array::make(n, NoMatch)
      let evs : Array[Array[Evidence]] = Array::make(n, [])
      for i = 0; i < n; i = i + 1 {
        if !ctx.visible[i] {
          continue
        }
        let buf = EvBuf::{ items: [], seen: Map([]), }
        let v = eval_leaf(ctx, i, pred, buf)
        vals[i] = v
        if v != NoMatch {
          evs[i] = buf.items
        }
      }
      (vals, evs)
    }
  }
}

///|
/// Evaluates `predicate` across `analysis.headings` with Kleene 3-valued logic
/// and default visibility filtering (`include_commented=false`, `include_archived=false`).
pub fn query_headings(
  analysis : @orgmode.Analysis,
  predicate : Predicate,
  include_commented~ : Bool = false,
  include_archived~ : Bool = false,
) -> QueryReport {
  let n = analysis.headings.length()
  let visible = Array::make(n, true)
  let children : Array[Array[Int32]] = Array::makei(n, fn(_) { [] })
  let invalid_plan_line = Array::make(n, -1)
  let titles : Array[String] = []
  let line_to_idx : Map[Int32, Int32] = Map([])
  let mut excluded_commented = 0
  let mut excluded_archived = 0
  for i = 0; i < n; i = i + 1 {
    let sec = analysis.headings[i]
    let hide_c = !include_commented && sec.is_commented
    let hide_a = !include_archived && sec.is_archived
    if hide_c {
      excluded_commented = excluded_commented + 1
    }
    if hide_a {
      excluded_archived = excluded_archived + 1
    }
    visible[i] = !hide_c && !hide_a
    titles.push(@orgmode.inlines_to_plain_text(sec.title))
    line_to_idx[sec.location.line] = i
    match sec.invalid_planning_line {
      Some(ln) => invalid_plan_line[i] = ln
      None => ()
    }
    match sec.parent_index {
      Some(p) if p >= 0 && p < n => children[p].push(i)
      _ => ()
    }
  }
  let links_by_heading : Map[Int32, Array[(String, Int32)]] = Map([])
  for lk in analysis.links {
    match (lk.kind, lk.heading_index) {
      (Id(id), Some(hi)) =>
        match links_by_heading.get(hi) {
          Some(arr) => arr.push((id, lk.line))
          None => links_by_heading[hi] = [(id, lk.line)]
        }
      _ => ()
    }
  }
  let ctx = QueryCtx::{
    analysis,
    visible,
    children,
    links_by_heading,
    titles,
    invalid_plan_line,
  }
  let (vals, evs) = eval_vec(ctx, predicate)
  let matches : Array[QueryMatch] = []
  let unknowns : Array[QueryMatch] = []
  for i = 0; i < n; i = i + 1 {
    if !visible[i] {
      continue
    }
    let s = analysis.headings[i]
    let qm = QueryMatch::{
      heading_index: s.index,
      level: s.level,
      title: titles[i],
      todo: s.todo,
      todo_state: s.todo_state,
      priority: s.priority,
      line: s.location.line,
      evidence: evs[i],
    }
    match vals[i] {
      Match => matches.push(qm)
      Unknown => unknowns.push(qm)
      NoMatch => ()
    }
  }
  QueryReport::{
    schema_version: "1.0",
    source_hash: analysis.source_hash,
    matches,
    unknowns,
    total_headings: n,
    excluded_commented,
    excluded_archived,
  }
}

///|
fn query_match_to_json(m : QueryMatch) -> Json {
  let evs = m.evidence.map(fn(e) {
    Json::object(
      Map([
        ("kind", Json::string(e.kind)),
        ("line", Json::number(e.line.to_double())),
        ("detail", Json::string(e.detail)),
      ]),
    )
  })
  let todo_state = match m.todo_state {
    Some(s) => @json.to_json(s)
    None => Json::null()
  }
  let priority = match m.priority {
    Some(p) => @json.to_json(p)
    None => Json::null()
  }
  Json::object(
    Map([
      ("heading_index", Json::number(m.heading_index.to_double())),
      ("level", Json::number(m.level.to_double())),
      ("title", Json::string(m.title)),
      ("todo", @orgmode.opt_string_to_json(m.todo)),
      ("todo_state", todo_state),
      ("priority", priority),
      ("line", Json::number(m.line.to_double())),
      ("evidence", Json::array(evs)),
    ]),
  )
}

///|
/// Encodes a `QueryReport` as JSON (`schema_version: "1.0"`), emitting explicit
/// `null` for all absent `Option` fields.
pub fn query_report_to_json(report : QueryReport) -> Json {
  Json::object(
    Map([
      ("schema_version", Json::string(report.schema_version)),
      ("source_hash", Json::string(report.source_hash)),
      ("matches", Json::array(report.matches.map(query_match_to_json))),
      ("unknowns", Json::array(report.unknowns.map(query_match_to_json))),
      ("total_headings", Json::number(report.total_headings.to_double())),
      (
        "excluded_commented",
        Json::number(report.excluded_commented.to_double()),
      ),
      ("excluded_archived", Json::number(report.excluded_archived.to_double())),
    ]),
  )
}
