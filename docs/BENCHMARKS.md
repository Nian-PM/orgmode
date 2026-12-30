# Multi-Backend Benchmarks & Binary Sizes (`Nian-PM/orgmode v0.2.0`)

All numbers below are freshly measured on identical inputs with MoonBit's built-in `moonbitlang/core/bench` harness (`verify_suite/scaling_and_bench_test.mbt`) across **Native (`native`)**, **JavaScript (`js`)**, and **WebAssembly (`wasm`)** `--release` builds, plus an identical-input comparison against `v0.1.1`, the archived `Array[Char]` prototype, and **Pandoc 3.11**.

## 1. Environment

- **Hardware**: Apple M2 Pro (`arm64`)
- **OS**: macOS (`Darwin arm64`)
- **MoonBit Toolchain**: `moon 0.1.20261218`
- **Node.js (`js` target)**: `v24.20.0`
- **External Oracle**: `pandoc 3.11` (empty-input JSON startup median: `32.97 ms` over 5 runs)
- **Build Mode**: `--release`

## 2. Three-Backend Benchmark Results (`moon bench verify_suite --release`)

| Workload | Input Size | `wasm` (mean ± σ) | `js` (mean ± σ) | `native` (mean ± σ) | Native Throughput |
| --- | ---: | ---: | ---: | ---: | ---: |
| `parse_cst` normal doc (100 sections) | 27,562 B (1,460 lines) | 1.36 ms ± 7.30 µs | 671.42 µs ± 34.88 µs | **451.62 µs ± 2.95 µs** | **61.03 MB/s** |
| `parse` normal doc (100 sections) | 27,562 B (1,460 lines) | 1.46 ms ± 67.49 µs | 677.91 µs ± 4.87 µs | **490.89 µs ± 15.03 µs** | **56.15 MB/s** |
| `analyze` normal doc (100 sections) | 27,562 B (1,460 lines) | 1.45 ms ± 12.05 µs | 728.53 µs ± 39.95 µs | **493.06 µs ± 6.64 µs** | **55.90 MB/s** |
| `format_org` + `render_html` + `render_markdown` (100 sections) | 27,562 B AST | 585.42 µs ± 2.45 µs | 433.43 µs ± 7.34 µs | **250.82 µs ± 5.00 µs** | **109.89 MB/s** |
| 512 unclosed `#+BEGIN_QUOTE` (`analyze`) | 7,168 B (512 lines) | 312.25 µs ± 15.88 µs | 126.08 µs ± 1.71 µs | **95.04 µs ± 3.00 µs** | **75.42 MB/s** |
| Inline scan (5,000 mixed `*a `, `[[`, `word `, `~c~ `) | 17,501 B (1 line) | 424.23 µs ± 2.49 µs | 283.79 µs ± 3.44 µs | **146.02 µs ± 479.97 ns** | **119.85 MB/s** |
| Calendar `CLOCK:` report & repeaters (100 tasks) | 22,956 B (600 lines) | 967.23 µs ± 7.14 µs | 480.57 µs ± 7.83 µs | **318.29 µs ± 3.49 µs** | **72.12 MB/s** |
| Deep unique tags (500 nested levels, `Θ(D²)` output) | 133,534 B (500 lines) | 8.70 ms ± 267.08 µs | 14.00 ms ± 528.27 µs | **3.84 ms ± 142.33 µs** | **34.77 MB/s** |

## 3. Identical-Input Comparison (`native --release` vs `v0.1.1`, Prototype, & Pandoc 3.11)

Every row compares the **exact same byte-for-byte input file**. Pandoc columns show raw median latency and startup-adjusted latency (`minus empty 32.97 ms` for `-t json`, or `30.44 ms` measured in the `-t gfm`/`-t html` batch).

| Workload (exact bytes) | `v0.1.1` | Archived Prototype (`Array[Char]`) | `v0.2.0` (single-pass CST) | Pandoc 3.11 (raw / startup-adj) | `v0.2.0` Speedup |
| --- | ---: | ---: | ---: | ---: | --- |
| `proto_normal_100.org` (27,562 B) — `parse` / `parse_cst` | 2.73 ms | 3.26 ms | **495.67 µs** (`parse_cst`: **469.54 µs**) | `-t json`: 68.73 / 35.76 ms | **5.51×** vs `v0.1.1`, **6.58×** vs proto, **76.2×** vs Pandoc adj (`parse_cst`) |
| `proto_normal_100.org` (27,562 B) — `analyze` | — | 6.34 ms | **499.24 µs** | — | **12.70×** vs proto |
| `proto_normal_1000.org` (277,162 B) — `parse` / `parse_cst` | 27.49 ms | 33.15 ms | **4.94 ms** (`parse_cst`: **4.53 ms**, 61.18 MB/s) | `-t json`: 416.64 / 383.68 ms | **5.56×** vs `v0.1.1`, **6.71×** vs proto, **84.7×** vs Pandoc adj (`parse_cst`) |
| `proto_normal_1000.org` (277,162 B) — `analyze` | — | 64.24 ms | **4.94 ms** | — | **13.00×** vs proto |
| `unclosed_quotes_512.org` (7,168 B) — `analyze` | 55.38 ms (`parse`) | 2.03 ms | **90.78 µs** | `-t json`: 192.90 / 159.93 ms | **610×** vs `v0.1.1`, **22.4×** vs proto, **1,762×** vs Pandoc adj |
| `unclosed_quotes_4096.org` (57,344 B) — `parse_cst` / `analyze` | skipped (cubic risk) | 9.25 / 16.02 ms | **696.43 / 830.71 µs** | `-t gfm`: 12,270.48 / 12,240.05 ms | **13.3×** / **19.3×** vs proto; **17,575×** vs Pandoc `-t gfm` adj (`parse_cst`) |
| `inline_5000_mixed.org` (17,501 B) — `parse_cst` / `analyze` | 865.96 µs | 1.42 / 2.04 ms | **147.24 / 150.73 µs** | **TIMEOUT (>15 s)** | **5.88×** vs `v0.1.1`, **9.64×** / **13.5×** vs proto |
| `inline_20000_star_a.org` (60,001 B) — `parse_cst` / `analyze` | 2.53 ms | 4.17 / 6.05 ms | **311.56 / 311.03 µs** (192.58 MB/s) | **TIMEOUT (>15 s)** | **8.12×** vs `v0.1.1`, **13.4×** / **19.5×** vs proto |
| `deep_unique_tags_500.org` (137,554 B, 502 lines; incl. `#+FILETAGS: :root:` & `TODO`) — `parse_cst` / `analyze` | 3.43 ms (`parse`, no CST) | 3.48 / 46.63 ms | **3.56 / 3.71 ms** | `-t json`: 104.86 / 71.89 ms | **12.57×** vs proto `analyze` (**11.28×** vs pre-Wave-A `v0.2.0` `40.17 ms`), **20.2×** vs Pandoc adj |
| `proto_clocks_100.org` (22,956 B) — `CLOCK:` + repeaters | — | 1.37 ms | **311.60 µs** | — | **4.40×** vs proto |
| `table_inline_500.org` (44,120 B) — `parse_cst` | 2.00 ms | 3.87 ms | **627.98 µs** | `-t json`: 155.20 / 124.77 ms | **3.18×** vs `v0.1.1`, **6.16×** vs proto, **199×** vs Pandoc adj |
| `table_inline_1000.org` (88,620 B) — `parse_cst` | 3.98 ms | 7.57 ms | **1.26 ms** | `-t json`: 265.15 / 234.72 ms | **3.16×** vs `v0.1.1`, **6.01×** vs proto, **186×** vs Pandoc adj |
| `render_all` (`proto_normal_100.org`, 27,562 B AST) | 346.44 µs | 414.03 µs | **251.68 µs** | — | **1.38×** vs `v0.1.1`, **1.65×** vs proto |
| `render_all` (`table_inline_500.org`, 44,120 B AST) | 3.71 ms | 3.96 ms | **1.51 ms** | — | **2.46×** vs `v0.1.1`, **2.62×** vs proto |

**Notes & caveats**:
- `v0.1.1` builds only a lossy `OrgDocument` (no CST, no diagnostics, no link index, no `source_hash`, no `LineIndex`).
- `deep_unique_tags_500.org` produces $\sum_{d=1}^{500} d = 125{,}250$ inherited tag entries ($\Theta(D^2)$ output size); `v0.2.0` previously suffered a $\Theta(D^3)$ tag-merge regression (`40.17 ms`), now fixed to `O(|I| + |O|)` merge (`3.56 ms`).
- `unclosed_quotes_4096.org` compares `v0.2.0` `parse_cst` (`696.43 µs`) against `pandoc -f org -t gfm` (`12,240.05 ms` startup-adjusted).
- Pandoc spawns a full Haskell CLI process and handles a broader format matrix (LaTeX/PDF/DOCX/ODT/Org-Babel citations), so steady-state `proto_normal_1000.org` (277 KB) startup-adjusted timing (`84.7×`) is the fairest normal-document comparison.

## 4. Release Binary Sizes (`cmd/main`, full 5-package CLI via `moonbitlang/core/env`)

| Target | Artifact | Raw Size | Gzipped Size |
| --- | --- | ---: | ---: |
| `wasm-gc` | `_build/wasm-gc/release/build/cmd/main/main.wasm` | **206,380 B (201.5 KiB)** | **78,137 B (76.3 KiB)** |
| `wasm` | `_build/wasm/release/build/cmd/main/main.wasm` | **225,398 B (220.1 KiB)** | **86,914 B (84.9 KiB)** |
| `js` | `_build/js/release/build/cmd/main/main.js` | **789,100 B (770.6 KiB)** | **107,887 B (105.4 KiB)** |
| `native` | `_build/native/release/build/cmd/main/main.exe` | **794,456 B (775.8 KiB)** | **296,288 B (289.3 KiB)** |

## 5. Reproduction

- **In-repo benchmarks (Section 2)**: directly reproducible from a fresh clone of this repository:

```bash
export PATH="$HOME/.moon/bin:$PATH"
moon bench verify_suite --target native --release
moon bench verify_suite --target js --release
moon bench verify_suite --target wasm --release
```

- **External baseline comparisons (Section 3)**: `v0.1.1` (`1b5d79d`), the archived `Array[Char]` prototype, and `pandoc 3.11` (`-f org -t json` / `-t gfm`) were measured externally on identical byte fixtures outside the published package archive.
