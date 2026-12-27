# lean-rust-lab

A hands-on comparison lab for pairing **pure Rust numerical computing (`f64`)** with **Lean 4 formal verification**.

Goal: produce an honest **technical report** comparing multiple verification approaches on the **same standalone numerical subjects**, with **runtime performance and optimization freedom** (FMA, SIMD, operator reordering, accumulator unrolling, algorithm changes) as the primary evaluation axis.

> This lab is **standalone**.

See [README.ja.md](README.ja.md) for the Japanese mirror.

## Subjects

Each approach is compared on the following four numerical functions:

1. **`sign_change(u: f64, v: f64) -> bool`** — opposite-sign check (`-0.0`, tiny values, `±Inf` edge cases)
2. **`bisect(f: impl FnMut(f64) -> f64, a: f64, b: f64, options: &Options) -> Result<Root, Error>`** — bisection method (closures, `f64::midpoint`, termination, error handling)
3. **`poly_eval`** — polynomial evaluation (Horner vs Estrin, with/without FMA: speed vs rounding error)
4. **`sum_dot`** — summation & dot product (naive sum vs Neumaier compensated sum / multi-lane accumulators: speed vs accuracy)

## Approaches

| Directory | Approach | Summary |
|---|---|---|
| [`01-oracle/`](01-oracle/) | **Baseline (oracle style)** | Hand-written Lean 4 spec & proofs + pure Rust + separate-process oracle (`bound` / invariant primary gate, selective `spec`) |
| [`02-floatlib/`](02-floatlib/) | **Lean 4 + `FloatLib`** | Same split as `01-oracle`, replacing ad-hoc `f64` model & assumed roundoff bounds with `FloatLib` (`float_decide`, `interval`, `roundoff`) |
| [`03-hax-aeneas/`](03-hax-aeneas/) | **Rust → Lean extraction** | Try both `cargo hax into lean` and `Charon` + `Aeneas` (optionally managed with `Keal`) |
| [`04-lean-to-rust/`](04-lean-to-rust/) | **Lean 4 → pure Rust codegen** | Use **existing** tools to emit dependency-free pure Rust (`f64`) from Lean 4 (+ `FloatLib`) |
| [`05-kani/`](05-kani/) | **`Kani` (complement)** | Bounded model checking harnesses for `NaN` / `Inf` / underflow / no-panic properties |

Shared reference values, negative tests, and benchmark inputs live in [`common/`](common/) and are referenced by relative path (no copying).

## Comparison Matrix (Measured)

See [`ARTICLE.ja.md`](ARTICLE.ja.md) for the Japanese technical article draft.

### Coverage Matrix (4 Subjects × 5 Approaches)

| Subject | `01-oracle` | `02-floatlib` | `03-hax-aeneas` | `04-lean-to-rust` | `05-kani` |
|---|---|---|---|---|---|
| `sign_change` | Yes (`Int` proofs + `Dyadic`/`Float`) | Yes (concrete `float_decide`) | No (`f64` literal fails; `i64` control passes) | Yes (runs; slow) | Yes (all $2^{128}$ pairs, 0.11s) |
| `bisect` | Yes (`Int` invariant + oracle) | No (not implemented) | No (early loop `return` unsupported) | No (closures untested) | Partial (`\|x\| x`, `max_iter <= 4`) |
| `poly_eval` | Yes (Horner/Estrin, FMA ±, `Int` proofs) | Partial (concrete Horner/FMA `float_decide`) | No (`f64` literal fails) | Partial (Horner only; 9–63x slower) | Partial (bounded panic-freedom) |
| `sum_dot` | Yes (naive/Neumaier/lanes4, `Int` proofs) | Partial (concrete sum `float_decide` + `add_eq_spec`) | No (`f64` literal fails) | Partial (sum only; 14–142x slower) | Partial (bounded / length check) |

### Summary

| Approach | Runtime perf & opt freedom | Rust idiomaticity | Setup / DX | Proof / check strength | Notes |
|---|---|---|---|---|---|
| [`01-oracle`](01-oracle/) | **Best (zero restriction)**: native FMA `poly_horner_fma` 2.56ns (deg 8), `sum_lanes4` 6.58ns (len 64) | **Best**: dependency-free pure Rust (`impl FnMut`, `midpoint`, `mul_add`, `chunks_exact`) | **Good**: Lean `4.37.1` build **0.96s**, zero deps | **Medium**: `Int`-model algebraic/invariant proofs (no `sorry`) + exact `Dyadic` oracle (58 checks, 8/8 neg caught). Rust↔Lean & `f64` error bounds unproved | **Suited for performance-critical numerical Rust** |
| [`02-floatlib`](02-floatlib/) | **Best (zero restriction)**: Rust code completely decoupled | **Best**: same as `01-oracle` | **Heavy**: initial `lake update` **1m31s** + `lake build` **6m31s** (10,163 jobs). Incremental **4.48s** | **Strong (concrete IEEE 754 + add spec)**: `Binary64` + `float_decide` kernel-checks `-0.0`/`±1e-200`/`±5e-324`/cancellation/negative bugs (no `sorry`) | Kernel-checked regression tests + `ExecFloat.Proof.add_eq_spec` |
| [`03-hax-aeneas`](03-hax-aeneas/) | **Blocked (`f64` unsupported)**: emits `sorry` stubs | **Very low**: `f64` literals/binops, early loop `return`, `#[derive(Debug)]` fail | **Hard**: pinned nightly (`rustc 1.102.0-nightly`), `--preset=aeneas` required | **Int-only**: control `sign_change_i64` extracts cleanly (0.32s); all `f64` functions fail | `hax 0.5.1` delegates Lean backend to `Charon`+`Aeneas`. Better suited to integer-only Rust |
| [`04-lean-to-rust`](04-lean-to-rust/) | **Low (9–142x slower)**: `poly_horner` deg 8 = 160ns, `sum_naive` len 64 = 932ns (`Vec::clone()` is only 0.2%–4.0%) | **Low**: 32 lines Lean → **5,623 lines** `unsafe` code (requires `Vec<f64>`, 1,424 warnings) | **Medium**: `leanfran v0.29.0` (Lean `4.35.0`), codegen **0.24s**. 66 Cargo deps | **Medium** (preserves Lean-side proofs) | Not dependency-free; `rt::Obj` boxing accounts for 96%–99.8%. Better suited when reusing Lean defs off the hot path |
| [`05-kani`](05-kani/) | **High (zero runtime cost)**: harnesses live in `#[cfg(kani)]` | **High**: checks `impl FnMut`, `midpoint`, slices without rewriting | **Good**: setup **36s**. `sign_change` **0.11s**, bounded loops **1–25s** | **Strong (edge cases)**: exhaustive across all $2^{128}$ `(f64, f64)` pairs for `sign_change` + auto counterexample for underflow bug | **Well suited for `f64` edge cases & panic freedom** |

## Trade-offs & Where Each Approach Fits

Each approach has different strengths and constraints depending on the verification goal and performance requirements:

- **[`01-oracle/`](01-oracle/)**: Keeps dependency-free pure Rust with full FMA/ILP/SIMD freedom and fast builds. Fits cases where runtime performance is the priority and an out-of-process `Oracle.Dyadic` check is sufficient, while Rust↔Lean correspondence and `f64` error bounds remain unproved.
- **[`02-floatlib/`](02-floatlib/)**: Has a heavier initial build, but kernel-checks concrete IEEE 754 `Binary64` behavior, cancellation, and negative cases via `float_decide` without `sorry`. Fits cases where stronger machine-checked backing for numerical semantics is needed without constraining Rust code.
- **[`03-hax-aeneas/`](03-hax-aeneas/)**: Failed on the `f64` subjects here, but cleanly extracted the `sign_change_i64` control in 0.32s. Remains a candidate for integer-focused Rust code without floating-point arithmetic.
- **[`04-lean-to-rust/`](04-lean-to-rust/)**: Adds runtime dependencies and a 9–142× slowdown (`rt::Obj` boxing), making it unsuitable for hot loops, but it preserves Lean-side definitions and can fit non-critical paths that want to execute Lean code directly from Rust.
- **[`05-kani/`](05-kani/)**: Integrates under `#[cfg(kani)]` without modifying production code, exhaustively checking all $2^{128}$ bit patterns of `sign_change` in 0.11s and verifying bounded panic freedom. Complements Lean proofs well for `f64` boundary conditions.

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
