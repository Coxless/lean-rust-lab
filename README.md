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
| [`01-oracle`](01-oracle/) | **Best (zero restriction)**: native FMA `poly_horner_fma` 2.56ns (deg 8), `sum_lanes4` 6.58ns (len 64) | **Best**: dependency-free pure Rust (`impl FnMut`, `midpoint`, `mul_add`, `chunks_exact`) | **Good**: Lean `4.37.1` build **0.96s**, zero deps | **Medium**: `Int`-model algebraic/invariant proofs (no `sorry`) + exact `Dyadic` oracle (58 checks, 8/8 neg caught). Rust↔Lean & `f64` error bounds unproved | **Best baseline for hot-path numerical Rust** |
| [`02-floatlib`](02-floatlib/) | **Best (zero restriction)**: Rust code completely decoupled | **Best**: same as `01-oracle` | **Heavy**: initial `lake update` **1m31s** + `lake build` **6m31s** (10,163 jobs). Incremental **4.48s** | **Strong (concrete IEEE 754 + add spec)**: `Binary64` + `float_decide` kernel-checks `-0.0`/`±1e-200`/`±5e-324`/cancellation/negative bugs (no `sorry`) | Kernel-checked regression tests + `ExecFloat.Proof.add_eq_spec` |
| [`03-hax-aeneas`](03-hax-aeneas/) | **Blocked (`f64` unsupported)**: emits `sorry` stubs | **Very low**: `f64` literals/binops, early loop `return`, `#[derive(Debug)]` fail | **Hard**: pinned nightly (`rustc 1.102.0-nightly`), `--preset=aeneas` required | **Int-only**: control `sign_change_i64` extracts cleanly (0.32s); all `f64` functions fail | `hax 0.5.1` delegates Lean backend to `Charon`+`Aeneas`. Not viable for `f64` numerics yet |
| [`04-lean-to-rust`](04-lean-to-rust/) | **Low (9–142x slower)**: `poly_horner` deg 8 = 160ns, `sum_naive` len 64 = 932ns (`Vec::clone()` is only 0.2%–4.0%) | **Low**: 32 lines Lean → **5,623 lines** `unsafe` code (requires `Vec<f64>`, 1,424 warnings) | **Medium**: `leanfran v0.29.0` (Lean `4.35.0`), codegen **0.24s**. 66 Cargo deps | **Medium** (preserves Lean-side proofs) | Not dependency-free; `rt::Obj` boxing accounts for 96%–99.8% of runtime |
| [`05-kani`](05-kani/) | **High (zero runtime cost)**: harnesses live in `#[cfg(kani)]` | **High**: checks `impl FnMut`, `midpoint`, slices without rewriting | **Good**: setup **36s**. `sign_change` **0.11s**, bounded loops **1–25s** | **Strong (edge cases)**: exhaustive across all $2^{128}$ `(f64, f64)` pairs for `sign_change` + auto counterexample for underflow bug | **Excellent complement to Lean proofs** for `f64` edges & panic freedom |

## Conclusion

For hot-path `f64` numerical code where FMA, Estrin, multi-lane accumulators, and SIMD freedom are essential, the strongest practical stack is a **hybrid workflow**:

1. **[`01-oracle/`](01-oracle/)** as the main loop: dependency-free pure Rust with full optimization freedom, gated by an exact `Oracle.Dyadic` Lean 4 oracle.
2. **[`02-floatlib/`](02-floatlib/)** to replace IEEE 754 assumptions with kernel-checked `Binary64` proofs (`float_decide`, no `sorry`).
3. **[`05-kani/`](05-kani/)** as a fast complement for exhaustive `f64` edge-case checks (`sign_change` in 0.11s) and bounded memory/panic safety.

In contrast, current **Rust→Lean extraction (`hax 0.5.1` / `Charon`+`Aeneas`)** fails on `f64` literals/operations, and **Lean→Rust codegen (`leanfran v0.29.0`)** introduces a runtime dependency and 10–136× slowdown on numerical loops.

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
