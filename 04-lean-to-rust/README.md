# 04-lean-to-rust

Reverse direction: write and prove `sign_change` and `bisect` in Lean 4 (+ `FloatLib`), then emit dependency-free pure Rust (`f64`) with fixed operation order.

Things to measure:

- Readability of generated Rust compared to `../thole/crates/thole-roots/src/`
- How hard it is to change the algorithm or apply optimizations (FMA, SIMD, reordering)
- Runtime performance compared to hand-written Rust

## Findings

- **Toolchain / setup**: TBD
- **Rust compromises**: TBD
- **Build / proof time**: TBD
- **Proved / Tested / Assumed / Out of scope**: TBD
