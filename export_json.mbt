///|
/// Encodes `Option[T]` as a scalar/object JSON value or `null` (never `[val]`).
pub fn opt_string_to_json(opt : String?) -> Json {
  match opt {
    Some(s) => Json::string(s)
    None => Json::null()
  }
}

///|
fn str_array_json(items : Array[String]) -> Json {
  let out : Array[Json] = []
  for s in items {
    out.push(Json::string(s))
  }
  Json::array(out)
}

///|
fn kv_pairs_json(pairs : Array[(String, String)]) -> Json {
  let out : Array[Json] = []
  for p in pairs {
    let o : Map[String, Json] = Map([])
    o["key"] = Json::string(p.0)
    o["value"] = Json::string(p.1)
    out.push(Json::object(o))
  }
  Json::array(out)
}

///|
fn time_unit_str(u : TimeUnit) -> String {
  match u {
    Hour => "hour"
    Day => "day"
    Week => "week"
    Month => "month"
    Year => "year"
  }
}

///|
fn repeater_kind_str(k : RepeaterKind) -> String {
  match k {
    Cumulative => "cumulative"
    CatchUp => "catch_up"
    Restart => "restart"
  }
}

///|
/// Encodes a `Timestamp` as structured JSON (nullable fields emitted as `null`).
pub fn timestamp_to_json(ts : Timestamp) -> Json {
  let o : Map[String, Json] = Map([])
  o["raw"] = Json::string(format_timestamp(ts))
  o["active"] = Json::boolean(ts.active)
  o["year"] = Json::number(ts.year.to_double())
  o["month"] = Json::number(ts.month.to_double())
  o["day"] = Json::number(ts.day.to_double())
  o["day_name"] = opt_string_to_json(ts.day_name)
  o["time_start"] = opt_string_to_json(ts.time_start)
  o["time_end"] = opt_string_to_json(ts.time_end)
  o["repeater"] = match ts.repeater {
    Some(r) => {
      let ro : Map[String, Json] = Map([])
      ro["kind"] = Json::string(repeater_kind_str(r.kind))
      ro["value"] = Json::number(r.value.to_double())
      ro["unit"] = Json::string(time_unit_str(r.unit))
      Json::object(ro)
    }
    None => Json::null()
  }
  o["warning"] = match ts.warning {
    Some((val, unit)) => {
      let wo : Map[String, Json] = Map([])
      wo["value"] = Json::number(val.to_double())
      wo["unit"] = Json::string(time_unit_str(unit))
      Json::object(wo)
    }
    None => Json::null()
  }
  Json::object(o)
}

///|
fn opt_ts_json(opt : Timestamp?) -> Json {
  match opt {
    Some(ts) => timestamp_to_json(ts)
    None => Json::null()
  }
}

///|
/// Encodes a `Planning` record as structured JSON.
pub fn planning_to_json(p : Planning) -> Json {
  let o : Map[String, Json] = Map([])
  o["scheduled"] = opt_ts_json(p.scheduled)
  o["deadline"] = opt_ts_json(p.deadline)
  o["closed"] = opt_ts_json(p.closed)
  Json::object(o)
}

///|
fn opt_planning_json(opt : Planning?) -> Json {
  match opt {
    Some(p) => planning_to_json(p)
    None => Json::null()
  }
}

///|
fn link_to_json(lk : OrgLink) -> Json {
  let o : Map[String, Json] = Map([])
  o["target"] = Json::string(lk.target)
  o["description"] = opt_string_to_json(lk.description)
  o["kind"] = match lk.kind {
    Id(id) => Json::string("id:" + id)
    CustomId(cid) => Json::string("custom_id:" + cid)
    File(p) => Json::string("file:" + p)
    External(u) => Json::string("external:" + u)
    Internal(s) => Json::string("internal:" + s)
  }
  o["line"] = Json::number(lk.line.to_double())
  o["heading_index"] = match lk.heading_index {
    Some(idx) => Json::number(idx.to_double())
    None => Json::null()
  }
  Json::object(o)
}

///|
fn prop_slot_json(slot : PropSlot) -> Json {
  let o : Map[String, Json] = Map([])
  o["key"] = Json::string(slot.key)
  o["value"] = Json::string(slot.value)
  o["line"] = Json::number(slot.line.to_double())
  o["value_span"] = @json.to_json(slot.value_span)
  Json::object(o)
}

///|
fn heading_location_json(loc : HeadingLocation) -> Json {
  let o : Map[String, Json] = Map([])
  o["line"] = Json::number(loc.line.to_double())
  o["full_span"] = @json.to_json(loc.full_span)
  o["headline_span"] = @json.to_json(loc.headline_span)
  o["stars_span"] = @json.to_json(loc.stars_span)
  o["todo_span"] = match loc.todo_span {
    Some(s) => @json.to_json(s)
    None => Json::null()
  }
  o["priority_span"] = match loc.priority_span {
    Some(s) => @json.to_json(s)
    None => Json::null()
  }
  o["title_span"] = @json.to_json(loc.title_span)
  o["tags_span"] = match loc.tags_span {
    Some(s) => @json.to_json(s)
    None => Json::null()
  }
  o["planning_span"] = match loc.planning_span {
    Some(s) => @json.to_json(s)
    None => Json::null()
  }
  o["properties_span"] = match loc.properties_span {
    Some(s) => @json.to_json(s)
    None => Json::null()
  }
  Json::object(o)
}

///|
fn section_to_json(sec : CstSection) -> Json {
  let o : Map[String, Json] = Map([])
  o["index"] = Json::number(sec.index.to_double())
  o["parent_index"] = match sec.parent_index {
    Some(p) => Json::number(p.to_double())
    None => Json::null()
  }
  o["level"] = Json::number(sec.level.to_double())
  o["todo"] = opt_string_to_json(sec.todo)
  o["todo_state"] = match sec.todo_state {
    Some(st) => @json.to_json(st)
    None => Json::null()
  }
  o["priority"] = match sec.priority {
    Some(p) => @json.to_json(p)
    None => Json::null()
  }
  o["title"] = Json::string(inlines_to_plain_text(sec.title))
  o["raw_title"] = Json::string(sec.raw_title)
  o["own_tags"] = str_array_json(sec.own_tags)
  o["effective_tags"] = str_array_json(sec.effective_tags)
  o["path"] = str_array_json(sec.path)
  o["id"] = opt_string_to_json(sec.id)
  o["custom_id"] = opt_string_to_json(sec.custom_id)
  o["is_commented"] = Json::boolean(sec.is_commented)
  o["is_archived"] = Json::boolean(sec.is_archived)
  o["has_repeater"] = Json::boolean(sec.has_repeater)
  o["has_logbook"] = Json::boolean(sec.has_logbook)
  o["planning"] = opt_planning_json(sec.planning)
  let props : Array[Json] = []
  for sl in sec.prop_slots {
    props.push(prop_slot_json(sl))
  }
  o["properties"] = Json::array(props)
  o["location"] = heading_location_json(sec.location)
  Json::object(o)
}

///|
/// Encodes a lossless `CstDoc` metadata snapshot as Schema 1.0 JSON.
pub fn cst_to_json(cst : CstDoc) -> Json {
  let o : Map[String, Json] = Map([])
  o["schema_version"] = Json::string("1.0")
  o["source_hash"] = Json::string(cst.buf.source_hash)
  o["line_count"] = Json::number(cst.buf.lines.line_count().to_double())
  o["workflow"] = @json.to_json(cst.workflow)
  let fp : Array[Json] = []
  for sl in cst.file_properties {
    fp.push(prop_slot_json(sl))
  }
  o["file_properties"] = Json::array(fp)
  o["file_tags"] = str_array_json(cst.file_tags)
  let secs : Array[Json] = []
  for sec in cst.sections {
    secs.push(section_to_json(sec))
  }
  o["headings"] = Json::array(secs)
  let ls : Array[Json] = []
  for lk in cst.links {
    ls.push(link_to_json(lk))
  }
  o["links"] = Json::array(ls)
  let ds : Array[Json] = []
  for d in cst.diagnostics {
    ds.push(@json.to_json(d))
  }
  o["diagnostics"] = Json::array(ds)
  Json::object(o)
}

///|
fn heading_ast_json(h : Heading) -> Json {
  let o : Map[String, Json] = Map([])
  o["level"] = Json::number(h.level.to_double())
  o["todo"] = opt_string_to_json(h.todo)
  o["priority"] = match h.priority {
    Some(p) => @json.to_json(p)
    None => Json::null()
  }
  o["title"] = Json::string(inlines_to_plain_text(h.title))
  o["raw_title"] = Json::string(h.raw_title)
  o["tags"] = str_array_json(h.tags)
  o["planning"] = opt_planning_json(h.planning)
  o["properties"] = kv_pairs_json(h.properties)
  let ch : Array[Json] = []
  for c in h.children {
    ch.push(heading_ast_json(c))
  }
  o["children"] = Json::array(ch)
  Json::object(o)
}

///|
/// Encodes an `OrgDocument` AST as structured JSON.
pub fn document_to_json(doc : OrgDocument) -> Json {
  let o : Map[String, Json] = Map([])
  o["schema_version"] = Json::string("1.0")
  o["title"] = opt_string_to_json(doc.title)
  o["author"] = opt_string_to_json(doc.author)
  o["date"] = opt_string_to_json(doc.date)
  o["keywords"] = kv_pairs_json(doc.keywords)
  let hs : Array[Json] = []
  for h in doc.headings {
    hs.push(heading_ast_json(h))
  }
  o["headings"] = Json::array(hs)
  Json::object(o)
}

///|
/// Encodes a full `Analysis` snapshot as Schema 1.0 JSON for AI Agents.
pub fn analysis_to_json(analysis : Analysis) -> Json {
  let o : Map[String, Json] = Map([])
  o["schema_version"] = Json::string("1.0")
  o["source_hash"] = Json::string(analysis.source_hash)
  o["title"] = opt_string_to_json(analysis.document.title)
  o["author"] = opt_string_to_json(analysis.document.author)
  o["date"] = opt_string_to_json(analysis.document.date)
  o["workflow"] = @json.to_json(analysis.workflow)
  let fp : Array[Json] = []
  for sl in analysis.file_properties {
    fp.push(prop_slot_json(sl))
  }
  o["file_properties"] = Json::array(fp)
  o["file_tags"] = str_array_json(analysis.file_tags)
  let secs : Array[Json] = []
  for sec in analysis.headings {
    secs.push(section_to_json(sec))
  }
  o["headings"] = Json::array(secs)
  let ls : Array[Json] = []
  for lk in analysis.links {
    ls.push(link_to_json(lk))
  }
  o["links"] = Json::array(ls)
  let ds : Array[Json] = []
  for d in analysis.diagnostics {
    ds.push(@json.to_json(d))
  }
  o["diagnostics"] = Json::array(ds)
  Json::object(o)
}

///|
/// One-shot Agent JSON export convenience helper (`schema_version: "1.0"`).
pub fn export_agent_json(source : String) -> String {
  analysis_to_json(analyze(source)).stringify()
}
