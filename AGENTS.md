# AGENTS.md

Guidance for AI agents working in `lean-rust-lab`.

## Purpose

This repository produces a pure **technical report** comparing multiple **Lean 4 × pure Rust (`f64`)** verification approaches on the same standalone subjects:

1. `sign_change` (edge-case smoke test)
2. `bisect` (closures, `f64::midpoint`, loops, `Result`, termination)
3. `poly_eval` (Perf A: Horner vs Estrin, FMA, reordering, ILP/SIMD)
4. `sum_dot` (Perf B: naive sum vs Neumaier compensated sum / multi-lane accumulators)

The **primary evaluation axis** is **runtime performance and fine-grained optimization freedom**.

Read [README.ja.md](README.ja.md) (or [README.md](README.md)) first.

## Rules

- **Do NOT access `../thole`**: keep this repository completely standalone.
- **Keep approaches isolated**: `01-oracle/`, `02-floatlib/`, `03-hax-aeneas/`, `04-lean-to-rust/`, and `05-kani/` should each stay self-contained so Lean, Rust, `hax`, `Charon`, `Aeneas`, and `Kani` versions do not conflict.
- **Reference `common/` by relative path**: do not duplicate shared test vectors into each approach directory.
- **No `sorry` in finished proofs**: document anything left unproved under **Assumed** or **Out of scope**.
- **Document the 4 guarantee buckets** in every approach's `README.md`: **Proved / Tested / Assumed / Out of scope**.
- **Language**: write subdirectory READMEs in **Japanese**.
- **Include negative tests**: verify that each approach catches a deliberately broken implementation/result.
- **Do not hide friction**: record exact commands, toolchain versions, compiler/extractor errors, proof times, blocked optimizations, and Rust code compromises in each approach's `README.md` so the top-level comparison table is grounded in real measurements.
- **`03-hax-aeneas/`**: test **both** `cargo hax into lean` and `Charon` + `Aeneas` (optionally `Keal`).
- **`04-lean-to-rust/`**: use **existing** Lean 4 → Rust tooling only (do not write a custom transpiler; document gaps honestly if existing tools fall short).

## Recommended Order

1. `common/` — lock down shared test vectors & negative cases for `sign_change`, `bisect`, `poly_eval`, and `sum_dot`.
2. `01-oracle/` — standalone baseline (hand-written Lean 4 spec + pure Rust + separate-process oracle).
3. `02-floatlib/` — replace ad-hoc `f64` model / assumed bounds with `FloatLib`.
4. `03-hax-aeneas/` — test extracting the subjects with both `cargo hax into lean` and `Charon` + `Aeneas`.
5. `04-lean-to-rust/` — test existing Lean 4 → pure Rust codegen tools.
6. `05-kani/` — edge-case verification harnesses.
7. Update the comparison matrix and final report in [README.md](README.md) and [README.ja.md](README.ja.md).
