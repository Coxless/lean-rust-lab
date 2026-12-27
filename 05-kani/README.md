# 05-kani (Optional)

Complement for edge-case verification using Kani (bounded model checker for Rust):

- Check `sign_change` for no panic, `-0.0` handling, and agreement with exact sign logic on finite `f64` (including subnormals and `±1e-200`)
- Check `bisect` argument validation / no-panic properties on bounded loops

## Findings

- **Toolchain / setup**: TBD
- **Rust compromises**: TBD
- **Verification time**: TBD
- **Proved / Tested / Assumed / Out of scope**: TBD
