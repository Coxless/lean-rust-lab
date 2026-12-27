# lean-rust-lab

A hands-on comparison lab for pairing **pure Rust numerical computing (`f64`)** with **Lean 4 formal verification**.

Goal: implement the **same small numerical subjects** taken from [`thole`](../thole) under multiple verification approaches, and compare:

- How natural and idiomatic the Rust code remains
- How much freedom remains for optimization (FMA, SIMD, reordering, algorithm changes)
- Developer experience (toolchain setup, build/proof times, cost of small edits, AI-agent ergonomics)
- What is actually **Proved / Tested / Assumed / Out of scope**
- Runtime performance on shared benchmarks

See [README.ja.md](README.ja.md) for the Japanese mirror.

## Subjects (from `thole`)

Start small with two targets from `thole-roots`:

1. **Small (pure helper)**: `sign_change(u: f64, v: f64) -> bool`
   - Source: `thole/crates/thole-roots/src/bracket.rs`
   - No closure, no loop; tests `-0.0`, `±1e-200` (product underflow avoidance), `Inf`.
2. **Medium (real algorithm)**: `bisect(f: impl FnMut(f64) -> f64, a: f64, b: f64, options: &Options) -> Result<Root, Error>`
   - Source: `thole/crates/thole-roots/src/bisection.rs`
   - ~45 lines of core logic; exercises closures, `f64::midpoint`, loop termination, `Result` error handling.

Optional later target: `brent` (adds division, where naive exact `ℚ` comparisons stop working) and Kepler's equation ($E - e\sin E - M = 0$) as a transcendental benchmark.

## Approaches

| Directory | Approach | Summary |
|---|---|---|
| [`01-oracle/`](01-oracle/) | **Baseline (`thole` style)** | Hand-written Lean 4 spec & proofs + pure Rust + separate-process `thole-oracle` (`bound` / invariant primary gate, selective `spec`) |
| [`02-floatlib/`](02-floatlib/) | **Lean 4 + `FloatLib`** | Same split as `01-oracle`, replacing ad-hoc `f64` model & assumed roundoff bounds with `FloatLib` (`float_decide`, `interval`, `roundoff`) |
| [`03-hax-aeneas/`](03-hax-aeneas/) | **Rust → Lean extraction** | Extract Rust to Lean 4 via `cargo hax into lean` / `Charon` + `Aeneas` (optionally managed with `Keal`) |
| [`04-lean-to-rust/`](04-lean-to-rust/) | **Lean 4 → pure Rust codegen** | Write & prove in Lean 4 (+ `FloatLib`) and emit dependency-free pure Rust (`f64`) |
| [`05-kani/`](05-kani/) | **Optional: `Kani`** | Bounded model checking harnesses for `NaN` / `Inf` / underflow / no-panic properties |

Shared reference values, negative tests, and benchmarks live in [`common/`](common/).

## Comparison Matrix (to be filled in)

| Approach | Rust idiomaticity | Optimization freedom | Setup / DX | Proof / check strength | Notes |
|---|---|---|---|---|---|
| `01-oracle` | TBD | TBD | TBD | TBD | Baseline copied from `thole` |
| `02-floatlib` | TBD | TBD | TBD | TBD | |
| `03-hax-aeneas` | TBD | TBD | TBD | TBD | |
| `04-lean-to-rust` | TBD | TBD | TBD | TBD | |
| `05-kani` | TBD | TBD | TBD | TBD | Complement for edge cases |

## Guarantee Template

For every approach, record these four buckets explicitly:

- **Proved**: machine-checked by Lean (no `sorry`)
- **Tested**: checked by oracle, `proptest`, or reference tests (not a proof)
- **Assumed**: bounds or semantics assumed from literature / tooling
- **Out of scope**: e.g., `NaN`, `Inf`, overflow, transcendental functions

## Working Principles

- Keep each approach directory **independent** so toolchains do not fight each other.
- Record **failures and friction honestly** (what refused to extract, where `f64` rounding broke a check, how long proofs took) — that is the primary output of this lab.
- Include at least one **negative test** (deliberately broken result that must fail verification).
