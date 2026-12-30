# Org-mode Syntax & Semantic Support Matrix

Honest, empirically verified feature comparison across **Emacs Org-mode (`org-element`)**, **Pandoc 3.11 (`-f org`)**, **`Nian-PM/orgmode v0.1.1`** (archived baseline), and **`Nian-PM/orgmode v0.2.0`** (single-pass lossless CST).

Verified against the in-repo **92-test** suite (`verify_suite` QuickCheck + scaling gates) plus an external **91-case** Pandoc 3.11 differential + **GFM second-oracle** harness maintained outside the publishable package archive (`harness/run_diff.py` + `harness/corpus/`).

**Legend**: **Full** = faithful parsing, structured CST/AST, canonical round-trip · **Partial** = subset or degraded · **No** = unsupported · **Out of Scope** = intentionally excluded.

## 1. Core Architecture & Parsing Guarantees

| Capability | `orgmode v0.1.1` | `orgmode v0.2.0` |
| --- | --- | --- |
| Scanning strategy | Multi-pass `String -> Array[Char]` + `split_lines` | Indexed UTF-16 `code_unit_at` / `clamped_view` scan (0 `chars_of`) |
| Lossless CST round-trip (`parse_cst(s).to_source() == s`) | No (lossy AST only) | **Full** (recursive `Quote`, `Special`, `BlankLines` trivia; tested via seeded QuickCheck suites) |
| Org-roam link index (`[[id:...]]`, `[[#...]]`, `[[file:...]]`) | No | **Full** (`CstDoc.links`, indexed during parse pass incl. table cells & multi-line links) |
| Structured `Diagnostic` list (7 codes + UTF-16 spans) | No | **Full** (`UnclosedBlock`, `MalformedPropertyDrawer`, `DuplicateId`, `InvalidTimestamp`, `WorkflowConflict`, `EmptyHeadingTitle`, `ClockMismatch`) |
| Subpackage reuse (`calendar`, `query`, `diff`, `edit`) | N/A | **Full** (`calendar`, `query`, `diff` consume `CstDoc` directly; `edit` plans from `CstDoc` and re-parses the edited snapshot to verify invariants) |

## 2. Headings, Workflow, Affiliated Keywords & Blocks

| Feature | Org (`org-element`) | Pandoc 3.11 | `orgmode v0.1.1` | `orgmode v0.2.0` |
| --- | --- | --- | --- | --- |
| Hierarchical heading tree & skipped levels | Full | Full | Full | Full |
| `#+TODO` / `SEQ_TODO` / `TYP_TODO` with `\|` & no-`\|` rule | Full | Full | Partial (dropped `\|`) | **Full** (splits last keyword before dedup) |
| Priority cookies (`[#A]`, `[#B]`, `[#C]`) & tags / `FILETAGS` | Full | Partial | Full | **Full** (`own_tags`, `effective_tags`, `O(\|I\|+\|O\|)` merge) |
| `COMMENT` headings & `:ARCHIVE:` subtree inheritance | Full | Full / Partial | No | **Full** (`COMMENT` omitted; `:ARCHIVE:` renders headline stub only) |
| Positional `#+NAME:` / `#+CAPTION:` / `#+ATTR_*` / `#+HEADER:` / `#+RESULTS:` | Full | Full / Partial | Broken in preamble | **Full** (attached directly to target `CstElement`) |
| `#+BEGIN_SRC` / `EXAMPLE` / `COMMENT` / `EXPORT` / `VERSE` | Full | Full | Missing `COMMENT`/`EXPORT`/`VERSE` | **Full** (verbatim shielded, `O(n)` unclosed recovery, `VerseBlock`) |
| Generic `#+BEGIN_<NAME>` special blocks (`CENTER`, `NOTE`..`CAUTION`, etc.) | Full | Full | No | **Full** (section-bounded `O(n)`, HTML `<div>`, GFM alerts `[!NOTE]`..`[!CAUTION]`) |
| `#+BEGIN_QUOTE` (incl. unclosed adversarial streams) | Full | Full | Fail (`Θ(n²)`–`Θ(n³)`) | **Full** (iterative stack, capped depth 32, emits all unclosed diagnostics, strictly `O(n)`) |
| File-level & heading `:PROPERTIES:` + `:LOGBOOK:` / `CLOCK:` | Full | Partial / stripped | Missing file props & clocks | **Full** (duplicate `:ID:` incl. body drawers, invalid planning keeps `:PROPERTIES:`, `CLOCK:` ignored inside quotes) |
| Lists (nested, multi-line continuation, checkboxes, description `term :: desc`) | Full | Full | Flat only | **Full** (`MAX_LIST_DEPTH = 16`, recursive HTML `<ul>/<ol>/<dl>`, GFM indentation) |
| Tables (negative cells, code-span `\|` preservation, links indexed) | Full | Full | Basic | **Full** (strict separator check `\|-1\|2\|`, `skip_table_inline_atom`) |

## 3. Inline Markup, Security & Time Semantics

| Feature | `orgmode v0.1.1` | `orgmode v0.2.0` |
| --- | --- | --- |
| All 6 emphasis markers (`* / _ + ~ =`) | `O(n)` | `O(n)` depth-bounded (`MAX_INLINE_DEPTH = 16`), multi-line `JoinedLineMap` |
| Escaped brackets & balanced `[...]` in links | Partial | **Full** (`[[url][link [1]]]` preserved; `[[id:...]]` renders `#org-id-...` anchor) |
| HTML XSS allowlist & control-char obfuscation defense | Full | Full (`javascript:`/`vbscript:`/`data:` downgraded; `<section id="org-id-...">`) |
| Markdown 2-layer IR + `MdWriter` | String concat | Full (adaptive `` ` ``/`~` fences, intraword `_`, entity `&`, §4.7 footnote guard, `%XX` dest encoding, indented-para guard, GFM alerts) |
| Repeaters (`+`, `++`, `.+`) & warnings (`-Nd/w/m/y`) | Parse only | **Full** (`calendar`: `Int64`, `O(1)` window jump) |
| Clock rollup (>24h, negative, open, verbatim-shielded) | No | **Full** (`calendar`: reads `CstDoc.sections[i].clocks`) |

## 4. Known Intentional Divergences & Honest Caveats

1. **Default TODO keywords**: `TODO`, `NEXT`, `IN-PROGRESS`, `WAITING`, `HOLD` (active) | `DONE`, `CANCELED` (done) when no `#+TODO:` is declared. Explicit `#+TODO:` overrides identically to Emacs/Pandoc.
2. **HTML security allowlist**: Unsafe URI schemes downgrade to `<span class="org-unsafe-link">` instead of passing raw `href`s through.
3. **Org-roam `[[id:...]]` lowering**: HTML emits `<a href="#org-id-..." class="org-id-link">` matching emitted `<section id="org-id-...">` anchors; Markdown lowers links to `[text](#org-id-...)` without injecting raw HTML heading anchors.
4. **GFM structural lowerings & `Special` header args**: `#+BEGIN_WARNING`/`NOTE`/`TIP`/`IMPORTANT`/`CAUTION` emit GFM alerts (`> [!WARNING]`); other special blocks (`CENTER`, etc.) lower to blockquotes; `#+BEGIN_VERSE` lowers to blockquote with hard line breaks (while indexing inline links/diags in `scanner.mbt` and escaping leading `#`/`---` in Markdown); description lists lower to `- **term**: def`. Extra arguments on `#+BEGIN_<NAME> args` are preserved byte-for-byte in `CstDoc.to_source()` while canonical `format_org` normalizes the opener to `#+BEGIN_<NAME>`.
5. **Escaped/nested brackets in links**: `[[file:a\]b.txt][desc]]` unescapes per Org manual §4.2, and `[[https://example.org/a(b)][link [1]]]` preserves balanced brackets (where Pandoc 3.11 drops the trailing `]`).
6. **Verbatim quote shielding & unclosed blocks**: `#+BEGIN_SRC` inside `#+BEGIN_QUOTE` shields literal `#+END_QUOTE`. Closed verbatim blocks (`#+BEGIN_SRC`/`EXAMPLE`/`COMMENT`/`VERSE`/`EXPORT` with matching `#+END_*`) shield `*` lines inside them (matching Pandoc 3.11); unclosed verbatim blocks stop at the next heading line with an `UnclosedBlock` diagnostic so subsequent headings are preserved. Generic drawers (`:NOTES:`, `:LOGBOOK:`) stop at heading lines.
7. **Table cell AST contract**: `OrgDocument` preserves `v0.1.1`'s `TableRow::Cells(Array[String])` signature for backward compatibility; `parse_cst` parses table cells once to index links, diagnostics, and repeaters, while `render_html` / `render_markdown` parse cell inline spans on render.
8. **Standalone `CLOCK:` lines vs `:LOGBOOK:` drawers**: All `CLOCK:` entries (both inside `:LOGBOOK:` and standalone) are preserved byte-for-byte in `CstDoc.to_source()` and rolled up by `@calendar`. During lossy `OrgDocument` projection (`format_org`, `render_html`, `render_markdown`), `:LOGBOOK:` drawers are preserved as `Block::Drawer`, while bare standalone `CLOCK:` lines outside drawers are omitted (matching `OrgDocument`'s `Block` schema and Pandoc export).
9. **Out of scope**: Emacs Lisp execution, Org-Babel evaluation/tangling, filesystem/network `#+INCLUDE:` I/O, spreadsheet `#+TBLFM:` evaluation, and LaTeX/PDF/Beamer/ODT typesetting.

## 5. Reproducing External Pandoc 3.11 & GFM Second-Oracle Checks

```bash
# Run from the workspace containing both orgmode/ and harness/
(cd harness/driver && moon build --target js --release)
python3 harness/run_diff.py --mode compare --batch \
  --corpus-dir harness/corpus \
  --cmd "node harness/run_v020.mjs"
```
