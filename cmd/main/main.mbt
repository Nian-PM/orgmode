///|
let usage_text : String =
  #|orgmode v0.2.0 — Pure MoonBit single-pass lossless CST Org-mode CLI
  #|
  #|Usage:
  #|  orgmode [demo]
  #|  orgmode markdown|md <org-text>
  #|  orgmode html <org-text>
  #|  orgmode fmt|org <org-text>
  #|  orgmode json|analyze <org-text>
  #|  orgmode check <org-text>
  #|  orgmode clock <org-text>
  #|  orgmode query <spec> <org-text>
  #|  orgmode diff <before-org> <after-org>
  #|  orgmode edit <id> <op> <arg> <org-text>
  #|  orgmode --help|-h
  #|
  #|Query specs:
  #|  open | done | archived | has-id | tag:<t> | todo:<kw>
  #|  links-to:<id> | overdue:<YYYY-MM-DD> | title:<substr>
  #|
  #|Edit ops (targeted by :ID:):
  #|  set-todo <KW> <org-text>
  #|  add-tag <TAG> <org-text>
  #|  remove-tag <TAG> <org-text>
  #|  set-prop <KEY=VAL> <org-text>
  #|
  #|Exit codes: 0 success, 1 check/edit error, 2 invalid usage.
  #|

///|
fn run_demo() -> String {
  let sample_org =
    #|#+TITLE: Q1 Engineering Roadmap
    #|#+AUTHOR: Nian-PM
    #|#+DATE: 2026-12-28
    #|#+FILETAGS: :engineering:
    #|#+TODO: OPEN REVIEW | SHIPPED
    #|
    #|Welcome to *MoonBit* ~orgmode v0.2.0~ — see [[https://moonbitlang.com][MoonBit]].
    #|
    #|* OPEN [#A] Release orgmode v0.2.0 :moonbit:core:
    #|DEADLINE: <2026-12-20 Sun>
    #|:PROPERTIES:
    #|:ID: rel-020
    #|:OWNER: Nian-PM
    #|:END:
    #|:LOGBOOK:
    #|CLOCK: [2026-12-27 Sun 09:00]--[2026-12-27 Sun 11:15] =>  2:15
    #|:END:
    #|
    #|- [X] Single-pass UTF-16 lossless CST
    #|- [X] Calendar, query, diff & surgical edit
    #|- [ ] Publish v0.2.0 to mooncakes.io
    #|
    #|| Module   | Status |
    #||----------+--------|
    #|| calendar | Ready  |
    #|| query    | Ready  |
    #|| diff     | Ready  |
    #|| edit     | Ready  |
    #|
    #|* REVIEW Audit API docs :docs:
    #|Related: [[id:rel-020][Release Task]].
    #|
  let out = StringBuilder()
  let analysis = @orgmode.analyze(sample_org)
  let cst_exact = analysis.cst.to_source() == sample_org
  out.write_string("=== 1. Lossless CST & Analysis ===\n")
  out.write_string("cst_exact_round_trip: " + cst_exact.to_string() + "\n")
  out.write_string("source_hash: " + analysis.source_hash + "\n")
  out.write_string("headings: " + analysis.headings.length().to_string() + "\n")
  out.write_string("links: " + analysis.links.length().to_string() + "\n")
  out.write_string(
    "diagnostics: " + analysis.diagnostics.length().to_string() + "\n",
  )
  let today = @calendar.Date::{ year: 2026, month: 12, day: 28, }
  let overdue = @query.query_headings(
    analysis,
    @query.Predicate::All([
      @query.Predicate::Open,
      @query.Predicate::Overdue(today),
    ]),
  )
  let backlinks = @query.query_headings(
    analysis,
    @query.Predicate::LinksToId("rel-020"),
  )
  out.write_string("=== 2. Explainable Query ===\n")
  out.write_string(
    "overdue_matches: " + overdue.matches.length().to_string() + "\n",
  )
  out.write_string(
    "links_to_rel_020: " + backlinks.matches.length().to_string() + "\n",
  )
  out.write_string(
    "agent_json_utf16_units: " +
    @orgmode.export_agent_json(sample_org).length().to_string() +
    "\n",
  )
  let report = @calendar.extract_clock_report_cst(analysis.cst)
  out.write_string("=== 3. Calendar & Clock ===\n")
  out.write_string(
    "clock_total: " + @calendar.format_minutes_hm(report.total_minutes) + "\n",
  )
  match @orgmode.parse_timestamp("<2026-12-20 Sun +1w>") {
    Some(ts) =>
      match @calendar.advance_after_completion(ts, today) {
        Some(next_ts) =>
          out.write_string(
            "repeater_next: " + @orgmode.format_timestamp(next_ts) + "\n",
          )
        None => ()
      }
    None => ()
  }
  out.write_string("=== 4. Surgical Edit & Semantic Diff ===\n")
  match
    @edit.plan_edit(
      analysis,
      @edit.TargetRef::ById("rel-020"),
      @edit.EditOp::SetTodo("SHIPPED"),
    ) {
    Err(@edit.EditError::LogbookSideEffect(_)) =>
      out.write_string("guard_refused: LogbookSideEffect (as expected)\n")
    _ => out.write_string("guard_unexpected\n")
  }
  match
    @edit.plan_edit(
      analysis,
      @edit.TargetRef::ById("rel-020"),
      @edit.EditOp::SetProperty("OWNER", "CoreTeam"),
    ) {
    Ok(plan) =>
      match @edit.apply_checked(sample_org, plan) {
        Ok(res) => {
          out.write_string(
            "edit_preserved_prefix_suffix: " +
            res.unchanged_prefix_len.to_string() +
            "/" +
            res.unchanged_suffix_len.to_string() +
            "\n",
          )
          out.write_string(@diff.render_diff_summary(res.diff) + "\n")
        }
        Err(_) => out.write_string("edit_apply_error\n")
      }
    Err(_) => out.write_string("edit_plan_error\n")
  }
  let doc = analysis.document
  let canonical = @orgmode.format_org(doc)
  let ast_rt = @orgmode.parse(canonical) == doc
  out.write_string("=== 5. Renderers & Round-Trip ===\n")
  out.write_string("ast_round_trip: " + ast_rt.to_string() + "\n")
  out.write_string(
    "markdown_utf16_units: " +
    @orgmode.render_markdown(doc).length().to_string() +
    "\n",
  )
  out.write_string(
    "html_utf16_units: " + @orgmode.render_html(doc).length().to_string() + "\n",
  )
  out.to_string()
}

///|
fn parse_query_spec(spec : String) -> @query.Predicate? {
  match spec {
    "open" => Some(@query.Predicate::Open)
    "done" => Some(@query.Predicate::Done)
    "archived" => Some(@query.Predicate::Archived)
    "has-id" => Some(@query.Predicate::HasId)
    _ =>
      if spec.has_prefix("tag:") {
        Some(
          @query.Predicate::Tag(
            spec.unsafe_substring(start=4, end=spec.length()),
          ),
        )
      } else if spec.has_prefix("todo:") {
        Some(
          @query.Predicate::Todo(
            spec.unsafe_substring(start=5, end=spec.length()),
          ),
        )
      } else if spec.has_prefix("links-to:") {
        Some(
          @query.Predicate::LinksToId(
            spec.unsafe_substring(start=9, end=spec.length()),
          ),
        )
      } else if spec.has_prefix("title:") {
        Some(
          @query.Predicate::TitleContains(
            spec.unsafe_substring(start=6, end=spec.length()),
          ),
        )
      } else if spec.has_prefix("overdue:") {
        match
          @calendar.parse_iso(spec.unsafe_substring(start=8, end=spec.length())) {
          Some(d) => Some(@query.Predicate::Overdue(d))
          None => None
        }
      } else {
        None
      }
  }
}

///|
fn parse_edit_op(op : String, arg : String) -> @edit.EditOp? {
  match op {
    "set-todo" => Some(@edit.EditOp::SetTodo(arg))
    "add-tag" => Some(@edit.EditOp::AddTag(arg))
    "remove-tag" => Some(@edit.EditOp::RemoveTag(arg))
    "set-prop" =>
      match arg.find("=") {
        Some(idx) => {
          let k = arg.unsafe_substring(start=0, end=idx)
          let v = arg.unsafe_substring(start=idx + 1, end=arg.length())
          Some(@edit.EditOp::SetProperty(k, v))
        }
        None => None
      }
    _ => None
  }
}

///|
fn strip_trailing_nl(s : String) -> String {
  if s.has_suffix("\n") {
    s.unsafe_substring(start=0, end=s.length() - 1)
  } else {
    s
  }
}

///|
/// Pure, testable CLI dispatcher returning `(exit_code, output_text)`.
pub fn run_cli(args : Array[String]) -> (Int32, String) {
  if args.length() == 0 || (args.length() == 1 && args[0] == "demo") {
    return (0, strip_trailing_nl(run_demo()))
  }
  let cmd = args[0]
  match cmd {
    "--help" | "-h" | "help" => (0, strip_trailing_nl(usage_text))
    "markdown" | "md" =>
      if args.length() != 2 {
        (2, "error: markdown expects 1 argument <org-text>")
      } else {
        (
          0,
          strip_trailing_nl(@orgmode.render_markdown(@orgmode.parse(args[1]))),
        )
      }
    "html" =>
      if args.length() != 2 {
        (2, "error: html expects 1 argument <org-text>")
      } else {
        (0, strip_trailing_nl(@orgmode.render_html(@orgmode.parse(args[1]))))
      }
    "fmt" | "org" =>
      if args.length() != 2 {
        (2, "error: fmt expects 1 argument <org-text>")
      } else {
        (0, strip_trailing_nl(@orgmode.format_org(@orgmode.parse(args[1]))))
      }
    "json" | "analyze" =>
      if args.length() != 2 {
        (2, "error: json expects 1 argument <org-text>")
      } else {
        (0, @orgmode.export_agent_json(args[1]))
      }
    "check" =>
      if args.length() != 2 {
        (2, "error: check expects 1 argument <org-text>")
      } else {
        let a = @orgmode.analyze(args[1])
        let code : Int32 = if a.diagnostics.length() == 0 { 0 } else { 1 }
        (code, @orgmode.analysis_to_json(a).stringify())
      }
    "clock" =>
      if args.length() != 2 {
        (2, "error: clock expects 1 argument <org-text>")
      } else {
        let report = @calendar.extract_clock_report(args[1])
        (0, @json.to_json(report).stringify())
      }
    "query" =>
      if args.length() != 3 {
        (2, "error: query expects 2 arguments <spec> <org-text>")
      } else {
        match parse_query_spec(args[1]) {
          Some(pred) => {
            let a = @orgmode.analyze(args[2])
            let report = @query.query_headings(
              a,
              pred,
              include_archived=args[1] == "archived",
            )
            (0, @query.query_report_to_json(report).stringify())
          }
          None => (2, "error: unknown or invalid query spec: " + args[1])
        }
      }
    "diff" =>
      if args.length() != 3 {
        (2, "error: diff expects 2 arguments <before-org> <after-org>")
      } else {
        let d = @diff.diff_sources(args[1], args[2])
        (0, @diff.semantic_diff_to_json(d).stringify())
      }
    "edit" =>
      if args.length() != 5 {
        (2, "error: edit expects 4 arguments <id> <op> <arg> <org-text>")
      } else {
        let id = args[1]
        let op_name = args[2]
        let op_arg = args[3]
        let src = args[4]
        match parse_edit_op(op_name, op_arg) {
          Some(op) => {
            let a = @orgmode.analyze(src)
            match @edit.plan_edit(a, @edit.TargetRef::ById(id), op) {
              Ok(plan) =>
                match @edit.apply_checked(src, plan) {
                  Ok(res) => (0, @edit.edit_result_to_json(res).stringify())
                  Err(e) => (1, @edit.edit_error_to_json(e).stringify())
                }
              Err(e) => (1, @edit.edit_error_to_json(e).stringify())
            }
          }
          None => (2, "error: invalid edit op/arg: " + op_name + " " + op_arg)
        }
      }
    _ => (2, "error: unknown subcommand: " + cmd)
  }
}

///|
fn is_known_subcmd(s : String) -> Bool {
  match s {
    "demo"
    | "--help"
    | "-h"
    | "help"
    | "markdown"
    | "md"
    | "html"
    | "fmt"
    | "org"
    | "json"
    | "analyze"
    | "check"
    | "clock"
    | "query"
    | "diff"
    | "edit" => true
    _ => false
  }
}

///|
fn is_node_binary(p : String) -> Bool {
  p == "node" || p.has_suffix("/node") || p.has_suffix("\\node.exe")
}

///|
fn is_js_script(p : String) -> Bool {
  p.has_suffix(".js") || p.has_suffix(".mjs") || p.has_suffix(".cjs")
}

///|
fn strip_argv_prefix(raw : Array[String]) -> Array[String] {
  if raw.length() == 0 {
    return []
  }
  if is_known_subcmd(raw[0]) {
    return raw
  }
  let start = if raw.length() >= 2 &&
    is_node_binary(raw[0]) &&
    is_js_script(raw[1]) {
    2
  } else {
    1
  }
  let out : Array[String] = []
  for i = start; i < raw.length(); i = i + 1 {
    out.push(raw[i])
  }
  out
}

///|
fn main {
  let (code, output) = run_cli(strip_argv_prefix(@env.args()))
  println(output)
  if code != 0 {
    @env.exit(code)
  }
}
