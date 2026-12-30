# `Nian-PM/orgmode/cmd/main`

Cross-target CLI for `Nian-PM/orgmode v0.2.0` (`wasm`, `wasm-gc`, `js`,
`native`) powered by `moonbitlang/core/env`.

## Commands

```text
orgmode [demo]
orgmode markdown|md <org-text>
orgmode html <org-text>
orgmode fmt|org <org-text>
orgmode json|analyze <org-text>
orgmode check <org-text>
orgmode clock <org-text>
orgmode query <spec> <org-text>
orgmode diff <before-org> <after-org>
orgmode edit <id> <op> <arg> <org-text>
orgmode --help|-h|help
```

## Run

```bash
moon run cmd/main --target wasm
moon run cmd/main --target wasm-gc
moon run cmd/main --target js
moon run cmd/main --target native

# Example subcommands (native / js):
moon run cmd/main --target native -- --help
moon run cmd/main --target native -- md "* Hello *bold*"
moon run cmd/main --target native -- check $'#+BEGIN_QUOTE\nunclosed\n'
moon run cmd/main --target native -- query open $'* TODO Task A\n* DONE Task B\n'
moon run cmd/main --target native -- query archived $'* Old :ARCHIVE:\n* Live\n'
moon run cmd/main --target native -- edit t1 set-todo DONE $'* TODO Task\n:PROPERTIES:\n:ID: t1\n:END:\n'
```

Exit codes: `0` success, `1` diagnostics/edit refusal, `2` invalid CLI usage.
Default `demo` stdout is byte-for-byte identical across all four targets.
