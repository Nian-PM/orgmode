# `Nian-PM/orgmode` v0.2.0 — Changelog

## v0.2.0 (2026-12-28)

Architectural rebuild from `v0.1.1` (`1b5d79d`) into a **single-pass, zero-`chars_of`, UTF-16 lossless CST** Org-mode engine.

### Core Engine (`Nian-PM/orgmode`)
- **Zero `Array[Char]` / Zero `chars_of` allocation**: Replaced all full-string character arrays and `split_lines` passes with direct UTF-16 `String::code_unit_at` and `String::clamped_view` (`StringView`) span scanning.
- **Byte-exact Lossless CST (`CstDoc`)**: `parse_cst(source)` partitions every UTF-16 code unit into contiguous spans (`preamble` + `sections`, including `BlankLines` trivia, recursive `Quote` frames, and `Special` blocks), satisfying `parse_cst(s).to_source() == s` across empty strings, CRLF, bare CR, emoji surrogate pairs, unclosed blocks, and malformed drawers.
- **Single-pass `SourceBuf` & unified analysis**: Line indexing and 64-bit FNV-1a `source_hash` are computed in one pass. `parse`, `analyze`, `calendar`, `query`, `diff`, and `edit` all consume `CstDoc` without re-scanning raw text.
- **Org syntax & semantic fidelity fixes over `v0.1.1`**:
  - Preserves `|` separator in `#+TODO:`, `#+SEQ_TODO:`, `#+TYP_TODO:` (no-`|` splits last keyword as `Done` before deduplication to surface conflicts).
  - `O(|I| + |O|)` tag-source merging eliminating `Θ(D³)` blowup on deeply nested unique tags (`deep_unique_tags_500.org`, 137,554 B: `40.17 ms` → `3.56 ms`; `verify_suite` generator is 133,534 B / 500 lines).
  - Nested indented lists (`MAX_LIST_DEPTH = 16`), multi-line item continuations, and description lists (`- term :: def`).
  - `#+BEGIN_VERSE`, `#+BEGIN_COMMENT`, `#+BEGIN_EXPORT`, and section-bounded `O(n)` generic `#+BEGIN_<NAME>` special blocks (lowering `NOTE`/`TIP`/`IMPORTANT`/`WARNING`/`CAUTION` to GFM alerts).
  - Keeps affiliated keywords (`#+NAME:`, `#+CAPTION:`, `#+ATTR_*`, `#+HEADER:`, `#+RESULTS:`) attached to their target blocks; preserves `:PROPERTIES:` attachment after failed planning lines with typed `invalid_planning_line` tracking.
  - Ignores `CLOCK:` lines inside `#+BEGIN_QUOTE`; detects duplicate `:ID:` in both header and body drawers; emits all unclosed `#+BEGIN_QUOTE` diagnostics in `O(n)`.
  - Strict table separator detection (`|-1|2|` negative cells), inline code-span `|` preservation (`| ~a | b~ |`), table-cell link/repeater indexing, and balanced `[...]` inside link descriptions (`[[url][link [1]]]`).
  - `JoinedLineMap` threads exact source line numbers through multi-line inline parsing and suppresses fake timestamp diagnostics inside multi-line code spans.
  - Excludes `COMMENT` heading subtrees and `CommentBlock` from HTML/Markdown exports; renders `:ARCHIVE:` headings as headline stubs only; lowers `[[id:...]]` to `#org-id-...` anchors.
- **Two-layer Markdown IR & `MdWriter`**: Adaptive `` ` `` / `~` fences, intraword-aware `_`, entity-aware `&`, link destination percent-encoding, footnote link-ref §4.7 protection, single-line indented-paragraph guard, empty `#+BEGIN_SRC` handling, and GFM alerts.
- **Built-in Schema 1.0 JSON Export**: `document_to_json`, `cst_to_json`, `analysis_to_json`, and `export_agent_json` encode every `Option` explicitly as scalar/object or `null`.
- **API evolution (semver `0.2.0`)**: Retains all 24 `v0.1.1` public functions and 16 original type names; semver `0.2.0` extends `ListItem` (`+term`, `+children`) and `Block` (`+6` variants: `CommentBlock`, `VerseBlock`, `ExportBlock`, `SpecialBlock`, `PropertyDrawer`, `Drawer`).

### Subpackages & Cross-Target CLI
- **`Nian-PM/orgmode/calendar`**: Proleptic Gregorian `Int64` civil-day arithmetic, `+`/`++`/`.+` repeaters with `O(1)` window jumping, deadline warning evaluation, and zero-rescan `CLOCK:` rollup from `CstDoc`.
- **`Nian-PM/orgmode/query`**: Typed `Predicate` AST with Kleene three-valued logic (`Match` / `NoMatch` / `Unknown`), typed `invalid_planning_line` handling, memoized `O(N)` `Ancestor`/`Descendant` traversal, `LinksToId` Org-roam backlinks, and `O(1)`-deduplicated provenance evidence.
- **`Nian-PM/orgmode/diff`**: Three-tier heading anchor matching (`:ID:` -> `:CUSTOM_ID:` -> top-down parent-matched path + bounded `Int64` token-overlap fallback), workflow `|` flip detection, and multiset diagnostic deltas.
- **`Nian-PM/orgmode/edit`**: Pure CST slot-span splicer with snapshot hash guard, immutable `EditPlan`, repeater/logbook safety refusals, CRLF preservation, UTF-16 boundary checks, and post-edit re-parse semantic verification.
- **`Nian-PM/orgmode/cmd/main`**: Cross-target CLI (`demo`, `md`, `html`, `fmt`, `json`, `check`, `clock`, `query`, `diff`, `edit`, `--help`) powered by `moonbitlang/core/env` with deterministic exit codes (`0`/`1`/`2`).

### Verification & Packaging
- **92/92** tests passing on `wasm`, `wasm-gc`, `js`, and `native` (`--deny-warn`, `moon fmt --check`, `0 chars_of`).
- **8** seeded QuickCheck property suites, **7** geometric `N/2N/4N` scaling gates (auto-scaled `>= 1 ms`, zero floor masking), and **91-case** external Pandoc 3.11 + strict 8-invariant **GFM second-oracle** differential harness (`0` failures).
- Removed compiled frontend bundles and ground-truth fixtures from the publishable package archive.
