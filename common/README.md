# common

Shared inputs used across all approaches:

- Reference test cases for `sign_change(u, v)` (`-0.0`, `+0.0`, `±1e-200`, `±1e-300`, `±2.0`, `±Inf`)
- Reference test cases for `bisect` (e.g., `x^2 - 2 = 0` on `[0, 2]`, sign-change at endpoint, `max_iter` hit)
- Negative test cases (deliberately wrong return values / broken `sign_change` that must fail verification)
- Optional benchmark: root finding for Kepler's equation $E - e\sin E - M = 0$ across eccentricities $e \in [0, 0.9999]$
