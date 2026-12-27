# AGENTS.md

Guidance for AI agents working in `lean-rust-lab`.

## Purpose

This repository compares multiple **Lean 4 × pure Rust (`f64`)** verification approaches on the exact same small subjects from the sibling repository `../thole` (`sign_change` and `bisect` from `thole-roots`).

Read [README.md](README.md) first (or [README.ja.md](README.ja.md)).

## Rules

- **Keep approaches isolated**: `01-oracle/`, `02-floatlib/`, `03-hax-aeneas/`, `04-lean-to-rust/`, and `05-kani/` should each stay self-contained so Lean, Rust, `hax`, `Charon`, `Aeneas`, and `Kani` versions do not conflict.
- **No `sorry` in finished proofs**: document anything left unproved under **Assumed** or **Out of scope**.
- **Document the 4 guarantee buckets** in every approach's `README.md`: **Proved / Tested / Assumed / Out of scope**.
- **Include negative tests**: verify that each approach catches a deliberately broken implementation/result.
- **Do not hide friction**: record exact commands, toolchain versions, compiler/extractor errors, proof times, and Rust code compromises in each approach's `README.md` so the top-level comparison table is grounded in real measurements.
- **Do not modify `../thole`**: treat `../thole` as read-only reference input.

## Recommended Order

1. `common/` — lock down shared test vectors (including `-0.0`, `1e-200`, `Inf`, `x^2 - 2`, and negative cases).
2. `01-oracle/` — copy/trim `sign_change` + `bisect` from `../thole` as the baseline.
3. `02-floatlib/` — test replacing ad-hoc `f64` model / assumed bounds with `FloatLib`.
4. `03-hax-aeneas/` — test extracting `sign_change` and `bisect` with `cargo hax into lean` / `Charon` + `Aeneas`.
5. `04-lean-to-rust/` — prototype Lean 4 → pure Rust codegen for `sign_change` and `bisect`.
6. `05-kani/` — optional edge-case verification harness.
7. Update the comparison matrix in [README.md](README.md) and [README.ja.md](README.ja.md).
