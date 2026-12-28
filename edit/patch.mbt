///|
/// Selector identifying a single target heading within an analyzed document.
#derive(Eq, Debug)
pub(all) enum TargetRef {
  ById(String)
  ByCustomId(String)
  ByHeadingIndex(Int32)
}

///|
/// High-level semantic edit operation on a target heading.
#derive(Eq, Debug)
pub(all) enum EditOp {
  SetTodo(String)
  ClearTodo
  SetPriority(@orgmode.Priority?)
  AddTag(String)
  RemoveTag(String)
  SetProperty(String, String)
}

///|
/// Single UTF-16 span replacement produced by `plan_edit`.
#derive(Eq, Debug)
pub(all) struct TextEdit {
  span : @orgmode.Span
  replacement : String
  description : String
}

///|
/// Guarded edit plan bound to a snapshot hash and private authorized edit copy.
#derive(Eq, Debug)
pub struct EditPlan {
  expected_source_hash : String
  target_heading_index : Int32
  target_line : Int32
  edits : Array[TextEdit]
  summary : String
  priv force_authorized : Bool
  priv authorized_edits : Array[TextEdit]
  priv authorized_op : EditOp
}

///|
/// Errors raised while planning, validating, or applying a guarded edit.
#derive(Eq, Debug)
pub(all) enum EditError {
  TargetNotFound(String)
  AmbiguousTarget(String)
  StaleSnapshot(expected~ : String, actual~ : String)
  UnknownTodoKeyword(String)
  UnsupportedRepeater(String)
  LogbookSideEffect(String)
  InvalidTag(String)
  InvalidPropertyKey(String)
  InvalidValue(String)
  OverlappingEdits
  SpanOutOfBounds
  PostEditVerificationFailed(String)
}

///|
/// Verified outcome returned by `apply_checked`.
#derive(Eq, Debug)
pub(all) struct EditResult {
  new_source : String
  before_hash : String
  after_hash : String
  diff : @diff.SemanticDiff
  unchanged_prefix_len : Int32
  unchanged_suffix_len : Int32
}

///|
fn cu(s : String, i : Int32) -> Int32 {
  s.code_unit_at(i).to_int()
}

///|
fn mk_edit(
  start : Int32,
  end : Int32,
  replacement : String,
  description : String,
) -> TextEdit {
  TextEdit::{ span: @orgmode.Span::{ start, end, }, replacement, description, }
}

///|
fn ins(pos : Int32, replacement : String, description : String) -> TextEdit {
  mk_edit(pos, pos, replacement, description)
}

///|
fn clone_edits(xs : Array[TextEdit]) -> Array[TextEdit] {
  xs.map(fn(e) {
    TextEdit::{
      span: e.span,
      replacement: e.replacement,
      description: e.description,
    }
  })
}

///|
fn prio_str(p : @orgmode.Priority) -> String {
  match p {
    @orgmode.A => "[#A]"
    @orgmode.B => "[#B]"
    @orgmode.C => "[#C]"
  }
}

///|
fn format_prop_line(key : String, val : String) -> String {
  if val.length() == 0 {
    ":" + key + ":"
  } else {
    ":" + key + ": " + val
  }
}

///|
fn trailing_eol(s : String, end : Int32) -> String {
  if end <= 0 || end > s.length() {
    return ""
  }
  match cu(s, end - 1) {
    10 => if end >= 2 && cu(s, end - 2) == 13 { "\r\n" } else { "\n" }
    13 => "\r"
    _ => ""
  }
}

///|
fn eol_or_doc(analysis : @orgmode.Analysis, end : Int32) -> (String, Bool) {
  let raw = trailing_eol(analysis.source, end)
  if raw.length() > 0 {
    return (raw, true)
  }
  let doc = match
    (analysis.line_index.line_span(1), analysis.line_index.line_full_span(1)) {
    (Some(sp), Some(fsp)) =>
      @orgmode.slice_source(analysis.source, @orgmode.Span::{
        start: sp.end,
        end: fsp.end,
      })
    _ => ""
  }
  (if doc.length() > 0 { doc } else { "\n" }, false)
}

///|
fn resolve_target(
  analysis : @orgmode.Analysis,
  target : TargetRef,
) -> Result[@orgmode.CstSection, EditError] {
  match target {
    ByHeadingIndex(idx) =>
      if idx >= 0 && idx < analysis.headings.length() {
        Ok(analysis.headings[idx])
      } else {
        Err(TargetNotFound("heading_index:" + idx.to_string()))
      }
    ById(id) =>
      pick_unique(
        analysis.headings.filter(fn(s) { s.id == Some(id) }),
        "id:" + id,
      )
    ByCustomId(cid) =>
      pick_unique(
        analysis.headings.filter(fn(s) { s.custom_id == Some(cid) }),
        "custom_id:" + cid,
      )
  }
}

///|
fn pick_unique(
  xs : Array[@orgmode.CstSection],
  label : String,
) -> Result[@orgmode.CstSection, EditError] {
  if xs.length() == 0 {
    Err(TargetNotFound(label))
  } else if xs.length() > 1 {
    Err(AmbiguousTarget(label))
  } else {
    Ok(xs[0])
  }
}

///|
fn validate_tag(tag : String) -> Result[Unit, EditError] {
  let len = tag.length()
  if len == 0 {
    return Err(InvalidTag("Tag must not be empty"))
  }
  let mut i = 0
  while i < len {
    let c1 = cu(tag, i)
    let (cp, step) = if c1 >= 0xD800 && c1 <= 0xDBFF {
      if i + 1 < len && cu(tag, i + 1) >= 0xDC00 && cu(tag, i + 1) <= 0xDFFF {
        (0x10000 + ((c1 - 0xD800) << 10) + (cu(tag, i + 1) - 0xDC00), 2)
      } else {
        return Err(InvalidTag("Unpaired UTF-16 surrogate in tag"))
      }
    } else if c1 >= 0xDC00 && c1 <= 0xDFFF {
      return Err(InvalidTag("Unpaired UTF-16 surrogate in tag"))
    } else {
      (c1, 1)
    }
    if !@orgmode.is_valid_tag_char(cp.unsafe_to_char()) {
      return Err(InvalidTag(tag))
    }
    i = i + step
  }
  Ok(())
}

///|
fn validate_prop_key(key : String) -> Result[Unit, EditError] {
  if key.length() == 0 {
    return Err(InvalidPropertyKey("Property key must not be empty"))
  }
  for i = 0; i < key.length(); i = i + 1 {
    let c = cu(key, i)
    if c <= 32 || c == 58 || c == 127 {
      return Err(InvalidPropertyKey(key))
    }
  }
  Ok(())
}

///|
fn validate_prop_value(val : String) -> Result[Unit, EditError] {
  for i = 0; i < val.length(); i = i + 1 {
    let c = cu(val, i)
    if c == 10 || c == 13 {
      return Err(InvalidValue("Property value must not contain newlines"))
    }
  }
  Ok(())
}

///|
fn find_prop_slot(
  slots : Array[@orgmode.PropSlot],
  key : String,
) -> @orgmode.PropSlot? {
  let target = @orgmode.to_upper_ascii(key)
  for slot in slots {
    if @orgmode.to_upper_ascii(slot.key) == target {
      return Some(slot)
    }
  }
  None
}

///|
fn check_todo_guards(
  sec : @orgmode.CstSection,
  allow_force : Bool,
) -> Result[Unit, EditError] {
  if sec.has_repeater && !allow_force {
    Err(
      UnsupportedRepeater(
        "Heading line " + sec.location.line.to_string() + " has a repeater",
      ),
    )
  } else if sec.has_logbook && !allow_force {
    Err(
      LogbookSideEffect(
        "Heading line " +
        sec.location.line.to_string() +
        " has a LOGBOOK drawer",
      ),
    )
  } else {
    Ok(())
  }
}

///|
fn after_todo_anchor(loc : @orgmode.HeadingLocation) -> (Int32, Bool) {
  match loc.priority_span {
    Some(ps) => (ps.start, true)
    None =>
      if loc.title_span.start < loc.title_span.end {
        (loc.title_span.start, true)
      } else {
        match loc.tags_span {
          Some(tgs) => (tgs.start, true)
          None => (loc.title_span.start, false)
        }
      }
  }
}

///|
fn after_prio_anchor(loc : @orgmode.HeadingLocation) -> (Int32, Bool) {
  if loc.title_span.start < loc.title_span.end {
    (loc.title_span.start, true)
  } else {
    match loc.tags_span {
      Some(tgs) => (tgs.start, true)
      None => (loc.title_span.start, false)
    }
  }
}

///|
fn build_todo_edit(
  analysis : @orgmode.Analysis,
  sec : @orgmode.CstSection,
  kw : String,
  allow_force : Bool,
) -> Result[(Array[TextEdit], String), EditError] {
  if !@orgmode.workflow_all_keywords(analysis.workflow).contains(kw) {
    return Err(UnknownTodoKeyword(kw))
  }
  match check_todo_guards(sec, allow_force) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let loc = sec.location
  let edit = match loc.todo_span {
    Some(ts) => mk_edit(ts.start, ts.end, kw, "Replace TODO keyword with " + kw)
    None => {
      let (pos, has_after) = after_todo_anchor(loc)
      ins(
        pos,
        if has_after {
          kw + " "
        } else {
          kw
        },
        "Insert TODO keyword " + kw,
      )
    }
  }
  Ok(([edit], "Set TODO to " + kw))
}

///|
fn build_clear_todo_edit(
  sec : @orgmode.CstSection,
  allow_force : Bool,
) -> Result[(Array[TextEdit], String), EditError] {
  match check_todo_guards(sec, allow_force) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let loc = sec.location
  match loc.todo_span {
    None => Ok(([], "No TODO keyword to clear"))
    Some(ts) => {
      let (pos, has_after) = after_todo_anchor(loc)
      Ok(
        (
          [
            mk_edit(
              ts.start,
              if has_after {
                pos
              } else {
                ts.end
              },
              "",
              "Clear TODO keyword",
            ),
          ],
          "Clear TODO keyword",
        ),
      )
    }
  }
}

///|
fn build_priority_edit(
  sec : @orgmode.CstSection,
  prio : @orgmode.Priority?,
) -> (Array[TextEdit], String) {
  let loc = sec.location
  match (prio, loc.priority_span) {
    (Some(p), Some(ps)) =>
      (
        [
          mk_edit(
            ps.start,
            ps.end,
            prio_str(p),
            "Set priority to " + prio_str(p),
          ),
        ],
        "Set priority to " + prio_str(p),
      )
    (Some(p), None) => {
      let txt = prio_str(p)
      let (pos, has_after) = after_prio_anchor(loc)
      let edit = if has_after {
        ins(pos, txt + " ", "Insert priority " + txt)
      } else {
        match loc.todo_span {
          Some(ts) => ins(ts.end, " " + txt, "Insert priority " + txt)
          None => ins(pos, txt, "Insert priority " + txt)
        }
      }
      ([edit], "Set priority to " + txt)
    }
    (None, Some(ps)) => {
      let (pos, has_after) = after_prio_anchor(loc)
      let (lo, hi) = if has_after {
        (ps.start, pos)
      } else {
        match loc.todo_span {
          Some(ts) => (ts.end, ps.end)
          None => (ps.start, ps.end)
        }
      }
      ([mk_edit(lo, hi, "", "Clear priority")], "Clear priority")
    }
    (None, None) => ([], "No priority to clear")
  }
}

///|
fn build_tag_edit(
  sec : @orgmode.CstSection,
  tag : String,
  add : Bool,
) -> Result[(Array[TextEdit], String), EditError] {
  match validate_tag(tag) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let loc = sec.location
  if add {
    if sec.own_tags.contains(tag) {
      return Ok(([], "Tag already present: " + tag))
    }
    let next = sec.own_tags.copy()
    next.push(tag)
    let txt = ":" + next.join(":") + ":"
    let edit = match loc.tags_span {
      Some(tgs) => mk_edit(tgs.start, tgs.end, txt, "Add tag :" + tag + ":")
      None => ins(loc.headline_span.end, " " + txt, "Add tag :" + tag + ":")
    }
    Ok(([edit], "Add tag :" + tag + ":"))
  } else {
    let tgs = match loc.tags_span {
      Some(s) => s
      None => return Ok(([], "Tag not present: " + tag))
    }
    if !sec.own_tags.contains(tag) {
      return Ok(([], "Tag not present: " + tag))
    }
    let next = sec.own_tags.filter(fn(t) { t != tag })
    let edit = if next.length() > 0 {
      mk_edit(
        tgs.start,
        tgs.end,
        ":" + next.join(":") + ":",
        "Remove tag :" + tag + ":",
      )
    } else {
      let lo = if loc.title_span.end > loc.title_span.start {
        loc.title_span.end
      } else {
        match loc.priority_span {
          Some(ps) => ps.end
          None =>
            match loc.todo_span {
              Some(ts) => ts.end
              None => tgs.start
            }
        }
      }
      mk_edit(lo, tgs.end, "", "Remove tag :" + tag + ":")
    }
    Ok(([edit], "Remove tag :" + tag + ":"))
  }
}

///|
fn build_property_edit(
  analysis : @orgmode.Analysis,
  sec : @orgmode.CstSection,
  key : String,
  val : String,
) -> Result[(Array[TextEdit], String), EditError] {
  match validate_prop_key(key) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match validate_prop_value(val) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match find_prop_slot(sec.prop_slots, key) {
    Some(slot) => {
      let edit = if slot.value.length() > 0 && val.length() > 0 {
        mk_edit(
          slot.value_span.start,
          slot.value_span.end,
          val,
          "Update property :" + key + ":",
        )
      } else {
        mk_edit(
          slot.key_span.end + 1,
          slot.value_span.end,
          if val.length() > 0 {
            " " + val
          } else {
            ""
          },
          "Update property :" + key + ":",
        )
      }
      Ok(([edit], "Set property :" + key + ":"))
    }
    None =>
      match sec.location.properties_span {
        Some(psp) => {
          let drawer_end = match sec.prop_drawer_full_span {
            Some(f) => f.end
            None => psp.end
          }
          let (eol, _) = eol_or_doc(analysis, drawer_end)
          let pos = if sec.prop_slots.length() > 0 {
            sec.prop_slots[sec.prop_slots.length() - 1].full_span.end
          } else {
            match
              analysis.line_index.line_span(
                analysis.line_index.offset_to_position(psp.end).line,
              ) {
              Some(lsp) => lsp.start
              None => psp.end
            }
          }
          Ok(
            (
              [
                ins(
                  pos,
                  format_prop_line(key, val) + eol,
                  "Insert property :" + key + ":",
                ),
              ],
              "Set property :" + key + ":",
            ),
          )
        }
        None => {
          let anchor = match sec.planning_full_span {
            Some(pf) => pf
            None => sec.headline_full_span
          }
          let (eol, has_eol) = eol_or_doc(analysis, anchor.end)
          let body = ":PROPERTIES:" +
            eol +
            format_prop_line(key, val) +
            eol +
            ":END:"
          Ok(
            (
              [
                ins(
                  anchor.end,
                  if has_eol {
                    body + eol
                  } else {
                    eol + body
                  },
                  "Create PROPERTIES drawer with :" + key + ":",
                ),
              ],
              "Set property :" + key + ":",
            ),
          )
        }
      }
  }
}

///|
/// Plans a guarded UTF-16 span edit directly from pre-parsed CST section spans.
pub fn plan_edit(
  analysis : @orgmode.Analysis,
  target : TargetRef,
  op : EditOp,
  allow_force~ : Bool = false,
) -> Result[EditPlan, EditError] {
  let sec = match resolve_target(analysis, target) {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  let res = match op {
    SetTodo(kw) => build_todo_edit(analysis, sec, kw, allow_force)
    ClearTodo => build_clear_todo_edit(sec, allow_force)
    SetPriority(p) => Ok(build_priority_edit(sec, p))
    AddTag(t) => build_tag_edit(sec, t, true)
    RemoveTag(t) => build_tag_edit(sec, t, false)
    SetProperty(k, v) => build_property_edit(analysis, sec, k, v)
  }
  let (edits, summary) = match res {
    Ok(pair) => pair
    Err(e) => return Err(e)
  }
  for e in edits {
    if e.span.start > e.span.end ||
      !@orgmode.is_valid_utf16_boundary(analysis.source, e.span.start) ||
      !@orgmode.is_valid_utf16_boundary(analysis.source, e.span.end) {
      return Err(SpanOutOfBounds)
    }
  }
  Ok(EditPlan::{
    expected_source_hash: analysis.source_hash,
    target_heading_index: sec.index,
    target_line: sec.location.line,
    edits,
    summary,
    force_authorized: allow_force,
    authorized_edits: clone_edits(edits),
    authorized_op: op,
  })
}

///|
fn apply_spans(
  source : String,
  edits : Array[TextEdit],
) -> Result[String, EditError] {
  if edits.length() == 0 {
    return Ok(source)
  }
  let sorted = clone_edits(edits)
  sorted.sort_by(fn(a, b) {
    if a.span.start != b.span.start {
      a.span.start - b.span.start
    } else {
      a.span.end - b.span.end
    }
  })
  let mut cursor = 0
  let sb = StringBuilder()
  for e in sorted {
    if e.span.start > e.span.end ||
      !@orgmode.is_valid_utf16_boundary(source, e.span.start) ||
      !@orgmode.is_valid_utf16_boundary(source, e.span.end) {
      return Err(SpanOutOfBounds)
    }
    if e.span.start < cursor {
      return Err(OverlappingEdits)
    }
    sb.write_string(
      source.clamped_view(start=cursor, end=e.span.start).to_owned(),
    )
    sb.write_string(e.replacement)
    cursor = e.span.end
  }
  sb.write_string(
    source.clamped_view(start=cursor, end=source.length()).to_owned(),
  )
  Ok(sb.to_string())
}

///|
fn unchanged_affix_lens(before : String, after : String) -> (Int32, Int32) {
  let min_len = if before.length() < after.length() {
    before.length()
  } else {
    after.length()
  }
  let mut prefix = 0
  while prefix < min_len && cu(before, prefix) == cu(after, prefix) {
    prefix = prefix + 1
  }
  while prefix > 0 &&
        (
          !@orgmode.is_valid_utf16_boundary(before, prefix) ||
          !@orgmode.is_valid_utf16_boundary(after, prefix)
        ) {
    prefix = prefix - 1
  }
  let mut suffix = 0
  while suffix < min_len - prefix &&
        cu(before, before.length() - 1 - suffix) ==
        cu(after, after.length() - 1 - suffix) {
    suffix = suffix + 1
  }
  while suffix > 0 &&
        (
          !@orgmode.is_valid_utf16_boundary(before, before.length() - suffix) ||
          !@orgmode.is_valid_utf16_boundary(after, after.length() - suffix)
        ) {
    suffix = suffix - 1
  }
  (prefix, suffix)
}

///|
fn verify_post_edit(
  b : @orgmode.CstSection,
  a : @orgmode.CstSection,
  op : EditOp,
) -> Result[Unit, EditError] {
  if a.level != b.level {
    return Err(PostEditVerificationFailed("Heading level changed unexpectedly"))
  }
  let ok = match op {
    SetTodo(kw) =>
      a.todo == Some(kw) &&
      a.raw_title == b.raw_title &&
      a.priority == b.priority &&
      a.own_tags == b.own_tags
    ClearTodo =>
      a.todo == None &&
      a.is_commented == b.is_commented &&
      a.raw_title == b.raw_title &&
      a.priority == b.priority &&
      a.own_tags == b.own_tags
    SetPriority(p) =>
      a.priority == p &&
      a.todo == b.todo &&
      a.raw_title == b.raw_title &&
      a.own_tags == b.own_tags
    AddTag(t) =>
      a.own_tags.contains(t) && a.todo == b.todo && a.raw_title == b.raw_title
    RemoveTag(t) =>
      !a.own_tags.contains(t) && a.todo == b.todo && a.raw_title == b.raw_title
    SetProperty(k, v) =>
      match find_prop_slot(a.prop_slots, k) {
        Some(slot) => slot.value == @orgmode.trim_ascii(v)
        None => false
      }
  }
  if ok {
    Ok(())
  } else {
    Err(
      PostEditVerificationFailed(
        "Post-edit heading state did not match planned operation",
      ),
    )
  }
}

///|
/// Applies a planned edit only if snapshot hash, authorized edits, and post-edit CST invariants hold.
pub fn apply_checked(
  source : String,
  plan : EditPlan,
) -> Result[EditResult, EditError] {
  let actual_hash = @orgmode.compute_source_hash(source)
  if actual_hash != plan.expected_source_hash {
    return Err(
      StaleSnapshot(expected=plan.expected_source_hash, actual=actual_hash),
    )
  }
  if plan.edits != plan.authorized_edits {
    return Err(
      PostEditVerificationFailed("EditPlan edits were mutated after planning"),
    )
  }
  let before_cst = @orgmode.parse_cst(source)
  if plan.target_heading_index < 0 ||
    plan.target_heading_index >= before_cst.sections.length() {
    return Err(
      TargetNotFound("heading_index:" + plan.target_heading_index.to_string()),
    )
  }
  let before_sec = before_cst.sections[plan.target_heading_index]
  match plan.authorized_op {
    SetTodo(_) | ClearTodo =>
      match check_todo_guards(before_sec, plan.force_authorized) {
        Err(e) => return Err(e)
        Ok(_) => ()
      }
    _ => ()
  }
  let new_source = match apply_spans(source, plan.authorized_edits) {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  let after_cst = @orgmode.parse_cst(new_source)
  if after_cst.sections.length() != before_cst.sections.length() {
    return Err(PostEditVerificationFailed("Section count changed after edit"))
  }
  match
    verify_post_edit(
      before_sec,
      after_cst.sections[plan.target_heading_index],
      plan.authorized_op,
    ) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let (unchanged_prefix_len, unchanged_suffix_len) = unchanged_affix_lens(
    source, new_source,
  )
  Ok(EditResult::{
    new_source,
    before_hash: before_cst.buf.source_hash,
    after_hash: after_cst.buf.source_hash,
    diff: @diff.diff_cst(before_cst, after_cst),
    unchanged_prefix_len,
    unchanged_suffix_len,
  })
}

///|
fn j_num(n : Int32) -> Json {
  Json::number(n.to_double())
}

///|
/// Encodes an `EditPlan` as JSON (public fields only).
pub fn edit_plan_to_json(plan : EditPlan) -> Json {
  let edits = plan.edits.map(fn(e) {
    Json::object(
      Map([
        ("span", @json.to_json(e.span)),
        ("replacement", Json::string(e.replacement)),
        ("description", Json::string(e.description)),
      ]),
    )
  })
  Json::object(
    Map([
      ("expected_source_hash", Json::string(plan.expected_source_hash)),
      ("target_heading_index", j_num(plan.target_heading_index)),
      ("target_line", j_num(plan.target_line)),
      ("edits", Json::array(edits)),
      ("summary", Json::string(plan.summary)),
    ]),
  )
}

///|
/// Encodes an `EditResult` as JSON, reusing `@diff.semantic_diff_to_json`.
pub fn edit_result_to_json(res : EditResult) -> Json {
  Json::object(
    Map([
      ("new_source", Json::string(res.new_source)),
      ("before_hash", Json::string(res.before_hash)),
      ("after_hash", Json::string(res.after_hash)),
      ("diff", @diff.semantic_diff_to_json(res.diff)),
      ("unchanged_prefix_len", j_num(res.unchanged_prefix_len)),
      ("unchanged_suffix_len", j_num(res.unchanged_suffix_len)),
    ]),
  )
}

///|
/// Encodes an `EditError` as JSON with explicit `null` for absent fields.
pub fn edit_error_to_json(err : EditError) -> Json {
  let (kind, msg, expected, actual) : (String, String?, String?, String?) = match
    err {
    TargetNotFound(m) => ("target_not_found", Some(m), None, None)
    AmbiguousTarget(m) => ("ambiguous_target", Some(m), None, None)
    StaleSnapshot(expected=e, actual=a) =>
      ("stale_snapshot", None, Some(e), Some(a))
    UnknownTodoKeyword(m) => ("unknown_todo_keyword", Some(m), None, None)
    UnsupportedRepeater(m) => ("unsupported_repeater", Some(m), None, None)
    LogbookSideEffect(m) => ("logbook_side_effect", Some(m), None, None)
    InvalidTag(m) => ("invalid_tag", Some(m), None, None)
    InvalidPropertyKey(m) => ("invalid_property_key", Some(m), None, None)
    InvalidValue(m) => ("invalid_value", Some(m), None, None)
    OverlappingEdits => ("overlapping_edits", None, None, None)
    SpanOutOfBounds => ("span_out_of_bounds", None, None, None)
    PostEditVerificationFailed(m) =>
      ("post_edit_verification_failed", Some(m), None, None)
  }
  Json::object(
    Map([
      ("kind", Json::string(kind)),
      ("message", @orgmode.opt_string_to_json(msg)),
      ("expected", @orgmode.opt_string_to_json(expected)),
      ("actual", @orgmode.opt_string_to_json(actual)),
    ]),
  )
}
