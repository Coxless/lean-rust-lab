# lean-rust-lab

A hands-on comparison lab for pairing **pure Rust numerical computing (`f64`)** with **Lean 4 formal verification**.

Goal: produce an honest **technical report** comparing multiple verification approaches on the **same standalone numerical subjects**, with **runtime performance and optimization freedom** (FMA, SIMD, operator reordering, accumulator unrolling, algorithm changes) as the primary evaluation axis. If another approach proves better, `thole` can adopt it later.

> This lab is **standalone**: it does **not** access or modify `../thole`.

See [README.ja.md](README.ja.md) for the Japanese mirror.

## Subjects

The first two subjects cover IEEE 754 edge cases and control flow; the next two specifically test **runtime performance and fine-grained code optimization**:

1. **Small (smoke / edge cases)**: `sign_change(u: f64, v: f64) -> bool`
   - No closure, no loop; tests `-0.0`, `±1e-200`, `±1e-300` (product underflow avoidance), `±Inf`.
2. **Medium (control flow / API)**: `bisect(f: impl FnMut(f64) -> f64, a: f64, b: f64, options: &Options) -> Result<Root, Error>`
   - Exercises closures, `f64::midpoint`, loop termination, `Result` error handling.
3. **Perf A (`poly_eval`)**: Polynomial evaluation — **Horner's method vs Estrin's method (with/without FMA)**
   - Mathematically identical, yet operator reordering, ILP, FMA, and SIMD directly affect runtime speed and rounding error proofs.
4. **Perf B (`sum_dot`)**: Summation & dot product — **naive sum vs Neumaier compensated sum / multi-lane accumulators**
   - Exercises array loops, auto-vectorization, and accumulator splitting — the classic tension between floating-point rigor and speed.

Optional later extensions: `brent` (division + branchy convergence) and Kepler's equation ($E - e\sin E - M = 0$, transcendental functions).

## Approaches

| Directory | Approach | Summary |
|---|---|---|
| [`01-oracle/`](01-oracle/) | **Baseline (oracle style)** | Hand-written Lean 4 spec & proofs + pure Rust + separate-process oracle (`bound` / invariant primary gate, selective `spec`) |
| [`02-floatlib/`](02-floatlib/) | **Lean 4 + `FloatLib`** | Same split as `01-oracle`, replacing ad-hoc `f64` model & assumed roundoff bounds with `FloatLib` (`float_decide`, `interval`, `roundoff`) |
| [`03-hax-aeneas/`](03-hax-aeneas/) | **Rust → Lean extraction** | Try both `cargo hax into lean` and `Charon` + `Aeneas` (optionally managed with `Keal`) |
| [`04-lean-to-rust/`](04-lean-to-rust/) | **Lean 4 → pure Rust codegen** | Use **existing** tools to emit dependency-free pure Rust (`f64`) from Lean 4 (+ `FloatLib`) |
| [`05-kani/`](05-kani/) | **`Kani` (complement)** | Bounded model checking harnesses for `NaN` / `Inf` / underflow / no-panic properties |

Shared reference values, negative tests, and benchmark inputs live in [`common/`](common/) and are referenced by relative path (no copying).

## Comparison Matrix (to be filled in)

| Approach | Runtime perf & opt freedom | Rust idiomaticity | Setup / DX | Proof / check strength | Notes |
|---|---|---|---|---|---|
| `01-oracle` | TBD | TBD | TBD | TBD | Baseline |
| `02-floatlib` | TBD | TBD | TBD | TBD | |
| `03-hax-aeneas` | TBD | TBD | TBD | TBD | Test both `hax` and `Charon`+`Aeneas` |
| `04-lean-to-rust` | TBD | TBD | TBD | TBD | Existing tooling only |
| `05-kani` | TBD | TBD | TBD | TBD | Complement for edge cases |

## Guarantee Template

For every approach, record these four buckets explicitly:

- **Proved**: machine-checked by Lean (no `sorry`)
- **Tested**: checked by oracle, `proptest`, or reference tests (not a proof)
- **Assumed**: bounds or semantics assumed from literature / tooling
- **Out of scope**: e.g., `NaN`, `Inf`, overflow, transcendental functions

## Working Principles

- Keep each approach directory **independent** so toolchains do not conflict (Ubuntu workshop environment).
- Subdirectory READMEs are written in **Japanese**.
- Record **failures and friction honestly** (what refused to extract, where `f64` rounding broke a check, how long proofs took, which optimizations were blocked) — that is the primary output of this lab.
- Include at least one **negative test** (deliberately broken result that must fail verification).
