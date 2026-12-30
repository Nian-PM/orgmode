///|
test "run_cli demo and help" {
  let (c0, out0) = run_cli([])
  assert_eq(c0, 0)
  assert_true(out0.contains("cst_exact_round_trip: true"))
  assert_true(out0.contains("ast_round_trip: true"))
  let (cd, outd) = run_cli(["demo"])
  assert_eq(cd, 0)
  assert_eq(out0, outd)
  let (ch, outh) = run_cli(["--help"])
  assert_eq(ch, 0)
  assert_true(outh.contains("Usage:"))
}

///|
test "run_cli markdown, html, fmt, json, check, clock" {
  let org = "* TODO Task :work:\n:PROPERTIES:\n:ID: t1\n:END:\n:LOGBOOK:\nCLOCK: [2026-12-27 Sun 09:00]--[2026-12-27 Sun 10:30] =>  1:30\n:END:\nHello *bold*.\n"
  let (cm, md) = run_cli(["md", org])
  assert_eq(cm, 0)
  assert_true(md.contains("**bold**"))
  let (ch, html) = run_cli(["html", org])
  assert_eq(ch, 0)
  assert_true(html.contains("<strong>bold</strong>"))
  let (cf, fmt) = run_cli(["fmt", org])
  assert_eq(cf, 0)
  assert_true(fmt.contains("* TODO Task :work:"))
  let (cj, js) = run_cli(["json", org])
  assert_eq(cj, 0)
  assert_true(js.contains("\"schema_version\":\"1.0\""))
  let (cc0, _) = run_cli(["check", org])
  assert_eq(cc0, 0)
  let (cc1, _) = run_cli(["check", "#+BEGIN_QUOTE\nunclosed\n"])
  assert_eq(cc1, 1)
  let (ck, ck_out) = run_cli(["clock", org])
  assert_eq(ck, 0)
  assert_true(ck_out.contains("\"total_minutes\":90"))
}

///|
test "run_cli query, diff, edit, and error exit codes" {
  let org = "* OPEN Item :core:\nDEADLINE: <2026-12-20 Sun>\n:PROPERTIES:\n:ID: i1\n:OWNER: a\n:END:\n"
  let (cq, qout) = run_cli(["query", "overdue:2026-12-28", org])
  assert_eq(cq, 0)
  assert_true(qout.contains("\"heading_index\":0"))
  let (cqa, qaout) = run_cli(["query", "archived", "* Old :ARCHIVE:\n* Live\n"])
  assert_eq(cqa, 0)
  assert_true(qaout.contains("\"title\":\"Old\""))
  assert_true(qaout.contains("\"excluded_archived\":0"))
  let (cd, dout) = run_cli(["diff", "* TODO A\n", "* DONE A\n"])
  assert_eq(cd, 0)
  assert_true(dout.contains("tasks_left_open"))
  let (ce, eout) = run_cli(["edit", "i1", "set-prop", "OWNER=b", org])
  assert_eq(ce, 0)
  assert_true(eout.contains(":OWNER: b"))
  let (ce_bad, _) = run_cli(["edit", "missing", "add-tag", "x", org])
  assert_eq(ce_bad, 1)
  let (cu, _) = run_cli(["unknown"])
  assert_eq(cu, 2)
  let (ca, _) = run_cli(["markdown"])
  assert_eq(ca, 2)
}

///|
test "strip_argv_prefix handles empty, binary, node, and bare subcommand forms" {
  assert_eq(strip_argv_prefix([]), [])
  assert_eq(strip_argv_prefix(["/bin/orgmode"]), [])
  assert_eq(
    strip_argv_prefix(["/usr/local/bin/node", "/app/main.js", "md", "* Hi"]),
    ["md", "* Hi"],
  )
  assert_eq(strip_argv_prefix(["/bin/orgmode", "md", "* Hi"]), ["md", "* Hi"])
  assert_eq(strip_argv_prefix(["md", "* Hi"]), ["md", "* Hi"])
}
