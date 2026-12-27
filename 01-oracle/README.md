# 01-oracle (Baseline)

Baseline approach copied/trimmed from `../thole`:

- Hand-written Lean 4 spec over any linearly ordered field (`Defs.lean`) + proofs over `ℝ`
- Hand-written pure Rust (`sign_change`, `bisect`)
- Separate-process oracle exchanging 16-hex-digit `f64` bit patterns over `stdin`/`stdout`
- Primary contract: `bound` / invariants; selective `spec` where `f64` is exact

## Findings

- **Toolchain / setup**: TBD
- **Rust compromises**: TBD
- **Build / proof time**: TBD
- **Proved / Tested / Assumed / Out of scope**: TBD
