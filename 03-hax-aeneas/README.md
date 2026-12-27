# 03-hax-aeneas

Rust → Lean 4 extraction using `cargo hax into lean` / `Charon` + `Aeneas` (optionally orchestrated with `Keal`).

Things to measure:

- How much `sign_change` and `bisect` must be reshaped to extract cleanly (`impl FnMut`, `f64::midpoint`, `loop`, `Result`)
- Toolchain version pinning pain (`rustc`, `hax`, `charon`, `aeneas`, `lean`, `mathlib`)
- How well `f64` operations translate and what goes into a gap report

## Findings

- **Toolchain / setup**: TBD
- **Rust compromises**: TBD
- **Build / proof time**: TBD
- **Proved / Tested / Assumed / Out of scope**: TBD
