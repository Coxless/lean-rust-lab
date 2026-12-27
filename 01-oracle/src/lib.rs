//! 01-oracle baseline: pure Rust `f64` implementations for all 4 lab subjects.
//!
//! Includes intentionally broken variants for negative testing.

// ---------------------------------------------------------------------------
// 1. sign_change
// ---------------------------------------------------------------------------

/// Strict sign change: true iff one argument is strictly negative and the other
/// is strictly positive. Returns false for `0.0`, `-0.0`, and `NaN`.
/// Compares `+/-Inf` by sign. Avoids product underflow (`u * v < 0.0`).
#[inline]
pub fn sign_change(u: f64, v: f64) -> bool {
    (u < 0.0 && v > 0.0) || (u > 0.0 && v < 0.0)
}

/// Intentionally broken variant: product underflows for tiny values like `±1e-200`, `±1e-300`.
#[inline]
pub fn sign_change_naive_product(u: f64, v: f64) -> bool {
    (u * v) < 0.0
}

/// Intentionally broken variant: checks sign bit only, mis-handles `-0.0` and `NaN`.
#[inline]
pub fn sign_change_sign_bit_only(u: f64, v: f64) -> bool {
    u.is_sign_negative() != v.is_sign_negative()
}

// ---------------------------------------------------------------------------
// 2. bisect
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Options {
    pub tol: f64,
    pub max_iter: usize,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Root {
    pub x: f64,
    pub fx: f64,
    pub iterations: usize,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Error {
    InvalidInput,
    NoBracket,
    MaxIter,
}

/// Bisection root-finder using `f64::midpoint` to avoid endpoint-sum overflow.
pub fn bisect(
    mut f: impl FnMut(f64) -> f64,
    mut a: f64,
    mut b: f64,
    options: &Options,
) -> Result<Root, Error> {
    if !a.is_finite()
        || !b.is_finite()
        || !options.tol.is_finite()
        || options.tol < 0.0
    {
        return Err(Error::InvalidInput);
    }

    let mut fa = f(a);
    if fa == 0.0 {
        return Ok(Root {
            x: a,
            fx: fa,
            iterations: 0,
        });
    }
    let mut fb = f(b);
    if fb == 0.0 {
        return Ok(Root {
            x: b,
            fx: fb,
            iterations: 0,
        });
    }
    if fa.is_nan() || fb.is_nan() {
        return Err(Error::InvalidInput);
    }
    if !sign_change(fa, fb) {
        return Err(Error::NoBracket);
    }

    for iter in 1..=options.max_iter {
        let m = a.midpoint(b);
        let fm = f(m);
        if fm.is_nan() {
            return Err(Error::InvalidInput);
        }
        if fm == 0.0 {
            return Ok(Root {
                x: m,
                fx: fm,
                iterations: iter,
            });
        }
        if sign_change(fa, fm) {
            b = m;
            fb = fm;
        } else {
            a = m;
            fa = fm;
        }
        let half_width = (b - a).abs() * 0.5;
        if half_width <= options.tol || (m == a && m == b) {
            let root_x = a.midpoint(b);
            let root_fx = f(root_x);
            return Ok(Root {
                x: root_x,
                fx: root_fx,
                iterations: iter,
            });
        }
        let _ = fb;
    }

    Err(Error::MaxIter)
}

/// Intentionally broken bisect variant that ignores missing bracket check.
pub fn bisect_ignore_no_bracket(
    mut f: impl FnMut(f64) -> f64,
    a: f64,
    b: f64,
    _options: &Options,
) -> Result<Root, Error> {
    let m = a.midpoint(b);
    Ok(Root {
        x: m,
        fx: f(m),
        iterations: 0,
    })
}

// ---------------------------------------------------------------------------
// 3. poly_eval (Perf A: Horner vs Estrin, with/without FMA)
// ---------------------------------------------------------------------------

/// Horner's method without FMA. Coefficients are ascending: `coeffs[0] + coeffs[1]*x + ...`.
#[inline]
pub fn poly_horner(coeffs: &[f64], x: f64) -> f64 {
    let mut acc = 0.0_f64;
    for &c in coeffs.iter().rev() {
        acc = acc * x + c;
    }
    acc
}

/// Horner's method using `f64::mul_add` (FMA).
#[inline]
pub fn poly_horner_fma(coeffs: &[f64], x: f64) -> f64 {
    let mut acc = 0.0_f64;
    for &c in coeffs.iter().rev() {
        acc = acc.mul_add(x, c);
    }
    acc
}

/// Estrin's method (no FMA) for higher ILP by pairing terms and squaring `x`.
#[inline]
pub fn poly_estrin(coeffs: &[f64], x: f64) -> f64 {
    if coeffs.is_empty() {
        return 0.0;
    }
    if coeffs.len() == 1 {
        return coeffs[0];
    }
    // Small-stack fixed buffer avoids heap allocation for typical degrees (<= 64).
    const STACK_CAP: usize = 64;
    if coeffs.len() <= STACK_CAP {
        let mut buf = [0.0_f64; STACK_CAP];
        let mut len = 0;
        let mut xp = x;
        let mut i = 0;
        while i + 1 < coeffs.len() {
            buf[len] = coeffs[i] + coeffs[i + 1] * xp;
            len += 1;
            i += 2;
        }
        if i < coeffs.len() {
            buf[len] = coeffs[i];
            len += 1;
        }
        xp = xp * xp;
        while len > 1 {
            let mut next_len = 0;
            let mut j = 0;
            while j + 1 < len {
                buf[next_len] = buf[j] + buf[j + 1] * xp;
                next_len += 1;
                j += 2;
            }
            if j < len {
                buf[next_len] = buf[j];
                next_len += 1;
            }
            len = next_len;
            xp = xp * xp;
        }
        return buf[0];
    }
    // Heap fallback for large degrees.
    let mut buf = Vec::with_capacity(coeffs.len().div_ceil(2));
    let mut xp = x;
    let mut i = 0;
    while i + 1 < coeffs.len() {
        buf.push(coeffs[i] + coeffs[i + 1] * xp);
        i += 2;
    }
    if i < coeffs.len() {
        buf.push(coeffs[i]);
    }
    xp = xp * xp;
    let mut len = buf.len();
    while len > 1 {
        let mut next_len = 0;
        let mut j = 0;
        while j + 1 < len {
            buf[next_len] = buf[j] + buf[j + 1] * xp;
            next_len += 1;
            j += 2;
        }
        if j < len {
            buf[next_len] = buf[j];
            next_len += 1;
        }
        len = next_len;
        xp = xp * xp;
    }
    buf[0]
}

/// Estrin's method using `f64::mul_add` (FMA).
#[inline]
pub fn poly_estrin_fma(coeffs: &[f64], x: f64) -> f64 {
    if coeffs.is_empty() {
        return 0.0;
    }
    if coeffs.len() == 1 {
        return coeffs[0];
    }
    const STACK_CAP: usize = 64;
    if coeffs.len() <= STACK_CAP {
        let mut buf = [0.0_f64; STACK_CAP];
        let mut len = 0;
        let mut xp = x;
        let mut i = 0;
        while i + 1 < coeffs.len() {
            buf[len] = coeffs[i + 1].mul_add(xp, coeffs[i]);
            len += 1;
            i += 2;
        }
        if i < coeffs.len() {
            buf[len] = coeffs[i];
            len += 1;
        }
        xp = xp * xp;
        while len > 1 {
            let mut next_len = 0;
            let mut j = 0;
            while j + 1 < len {
                buf[next_len] = buf[j + 1].mul_add(xp, buf[j]);
                next_len += 1;
                j += 2;
            }
            if j < len {
                buf[next_len] = buf[j];
                next_len += 1;
            }
            len = next_len;
            xp = xp * xp;
        }
        return buf[0];
    }
    let mut buf = Vec::with_capacity(coeffs.len().div_ceil(2));
    let mut xp = x;
    let mut i = 0;
    while i + 1 < coeffs.len() {
        buf.push(coeffs[i + 1].mul_add(xp, coeffs[i]));
        i += 2;
    }
    if i < coeffs.len() {
        buf.push(coeffs[i]);
    }
    xp = xp * xp;
    let mut len = buf.len();
    while len > 1 {
        let mut next_len = 0;
        let mut j = 0;
        while j + 1 < len {
            buf[next_len] = buf[j + 1].mul_add(xp, buf[j]);
            next_len += 1;
            j += 2;
        }
        if j < len {
            buf[next_len] = buf[j];
            next_len += 1;
        }
        len = next_len;
        xp = xp * xp;
    }
    buf[0]
}

/// Intentionally broken variant: evaluates coefficients in reversed order.
pub fn poly_reversed_coeffs_bug(coeffs: &[f64], x: f64) -> f64 {
    let mut acc = 0.0_f64;
    for &c in coeffs.iter() {
        acc = acc * x + c;
    }
    acc
}

/// Intentionally broken variant: drops constant term when `coeffs.len() == 1`.
pub fn poly_dropped_constant_term_bug(coeffs: &[f64], x: f64) -> f64 {
    if coeffs.len() <= 1 {
        return 0.0;
    }
    poly_horner(coeffs, x)
}

// ---------------------------------------------------------------------------
// 4. sum_dot (Perf B: naive vs Neumaier compensated vs multi-lane)
// ---------------------------------------------------------------------------

/// Naive left-to-right summation (susceptible to catastrophic cancellation).
#[inline]
pub fn sum_naive(xs: &[f64]) -> f64 {
    let mut acc = 0.0_f64;
    for &x in xs {
        acc += x;
    }
    acc
}

/// 4-lane accumulator summation (improves ILP, enables auto-vectorization).
#[inline]
pub fn sum_lanes4(xs: &[f64]) -> f64 {
    let mut a0 = 0.0_f64;
    let mut a1 = 0.0_f64;
    let mut a2 = 0.0_f64;
    let mut a3 = 0.0_f64;
    let chunks = xs.chunks_exact(4);
    let rem = chunks.remainder();
    for c in chunks {
        a0 += c[0];
        a1 += c[1];
        a2 += c[2];
        a3 += c[3];
    }
    let mut tail = 0.0_f64;
    for &x in rem {
        tail += x;
    }
    (a0 + a1) + (a2 + a3) + tail
}

/// Neumaier compensated summation (robust against `|x| > |sum|` cancellation).
#[inline]
pub fn sum_neumaier(xs: &[f64]) -> f64 {
    let mut sum = 0.0_f64;
    let mut c = 0.0_f64;
    for &x in xs {
        let t = sum + x;
        if sum.abs() >= x.abs() {
            c += (sum - t) + x;
        } else {
            c += (x - t) + sum;
        }
        sum = t;
    }
    sum + c
}

/// 4-lane Neumaier compensated summation (combines ILP with compensation).
#[inline]
pub fn sum_neumaier_lanes4(xs: &[f64]) -> f64 {
    let mut s = [0.0_f64; 4];
    let mut c = [0.0_f64; 4];
    let chunks = xs.chunks_exact(4);
    let rem = chunks.remainder();
    for ch in chunks {
        for lane in 0..4 {
            let x = ch[lane];
            let t = s[lane] + x;
            if s[lane].abs() >= x.abs() {
                c[lane] += (s[lane] - t) + x;
            } else {
                c[lane] += (x - t) + s[lane];
            }
            s[lane] = t;
        }
    }
    // Merge the 4 lanes + remainder with Neumaier.
    let mut sum = 0.0_f64;
    let mut comp = 0.0_f64;
    for lane in 0..4 {
        let terms = [s[lane], c[lane]];
        for x in terms {
            let t = sum + x;
            if sum.abs() >= x.abs() {
                comp += (sum - t) + x;
            } else {
                comp += (x - t) + sum;
            }
            sum = t;
        }
    }
    for &x in rem {
        let t = sum + x;
        if sum.abs() >= x.abs() {
            comp += (sum - t) + x;
        } else {
            comp += (x - t) + sum;
        }
        sum = t;
    }
    sum + comp
}

/// Naive dot product. Returns `None` on length mismatch.
#[inline]
pub fn dot_naive(xs: &[f64], ys: &[f64]) -> Option<f64> {
    if xs.len() != ys.len() {
        return None;
    }
    let mut acc = 0.0_f64;
    for (&x, &y) in xs.iter().zip(ys.iter()) {
        acc += x * y;
    }
    Some(acc)
}

/// 4-lane FMA dot product. Returns `None` on length mismatch.
#[inline]
pub fn dot_lanes4_fma(xs: &[f64], ys: &[f64]) -> Option<f64> {
    if xs.len() != ys.len() {
        return None;
    }
    let mut a0 = 0.0_f64;
    let mut a1 = 0.0_f64;
    let mut a2 = 0.0_f64;
    let mut a3 = 0.0_f64;
    let n = xs.len();
    let full = n - (n % 4);
    let mut i = 0;
    while i < full {
        a0 = xs[i].mul_add(ys[i], a0);
        a1 = xs[i + 1].mul_add(ys[i + 1], a1);
        a2 = xs[i + 2].mul_add(ys[i + 2], a2);
        a3 = xs[i + 3].mul_add(ys[i + 3], a3);
        i += 4;
    }
    let mut tail = 0.0_f64;
    while i < n {
        tail = xs[i].mul_add(ys[i], tail);
        i += 1;
    }
    Some((a0 + a1) + (a2 + a3) + tail)
}

/// Neumaier compensated dot product. Returns `None` on length mismatch.
#[inline]
pub fn dot_neumaier(xs: &[f64], ys: &[f64]) -> Option<f64> {
    if xs.len() != ys.len() {
        return None;
    }
    let mut sum = 0.0_f64;
    let mut c = 0.0_f64;
    for (&x, &y) in xs.iter().zip(ys.iter()) {
        let p = x * y;
        let t = sum + p;
        if sum.abs() >= p.abs() {
            c += (sum - t) + p;
        } else {
            c += (p - t) + sum;
        }
        sum = t;
    }
    Some(sum + c)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sign_change_edges() {
        assert!(!sign_change(1.0, 2.0));
        assert!(!sign_change(-1.0, -2.0));
        assert!(sign_change(-1.0, 2.0));
        assert!(sign_change(1.0, -2.0));
        assert!(!sign_change(0.0, 1.0));
        assert!(!sign_change(-0.0, 1.0));
        assert!(!sign_change(-0.0, -1.0));
        assert!(!sign_change(-0.0, 0.0));
        assert!(sign_change(-1e-200, 1e-200));
        assert!(sign_change(1e-300, -1e-300));
        assert!(sign_change(-5e-324, 5e-324));
        assert!(sign_change(f64::INFINITY, -1.0));
        assert!(sign_change(f64::NEG_INFINITY, f64::INFINITY));
        assert!(!sign_change(f64::NEG_INFINITY, -1.0));
        assert!(!sign_change(f64::NAN, 1.0));
        assert!(!sign_change(-1.0, f64::NAN));
    }

    #[test]
    fn sign_change_negative_cases_caught() {
        assert!(!sign_change_naive_product(-1e-200, 1e-200));
        assert!(!sign_change_naive_product(1e-300, -1e-300));
        assert!(!sign_change_naive_product(-5e-324, 5e-324));
        assert!(sign_change_sign_bit_only(-0.0, 1.0));
        assert!(sign_change_sign_bit_only(-0.0, 0.0));
        // Quiet NaN has sign bit 0, so it fails against -1.0 (not 1.0).
        assert!(sign_change_sign_bit_only(f64::NAN, -1.0));
    }

    #[test]
    fn bisect_cases() {
        let r = bisect(
            |x| x * x - 2.0,
            0.0,
            2.0,
            &Options {
                tol: 1e-12,
                max_iter: 100,
            },
        )
        .unwrap();
        assert!((r.x - std::f64::consts::SQRT_2).abs() <= 1e-12);

        let r_rev = bisect(
            |x| x * x - 2.0,
            2.0,
            0.0,
            &Options {
                tol: 1e-12,
                max_iter: 100,
            },
        )
        .unwrap();
        assert!((r_rev.x - std::f64::consts::SQRT_2).abs() <= 1e-12);

        assert_eq!(
            bisect(
                |x| x * x + 1.0,
                -2.0,
                2.0,
                &Options {
                    tol: 1e-12,
                    max_iter: 50,
                },
            ),
            Err(Error::NoBracket)
        );
        assert_eq!(
            bisect(
                |x| x * x - 2.0,
                0.0,
                2.0,
                &Options {
                    tol: 1e-15,
                    max_iter: 3,
                },
            ),
            Err(Error::MaxIter)
        );
        let huge = bisect(
            |x| x,
            -1e308,
            1e308,
            &Options {
                tol: 1e-6,
                max_iter: 100,
            },
        )
        .unwrap();
        assert!(huge.x.abs() <= 1e-6);
    }

    #[test]
    fn poly_eval_variants() {
        let coeffs = [1.0, 2.0, 3.0, 4.0];
        assert_eq!(poly_horner(&coeffs, 2.0), 49.0);
        assert_eq!(poly_horner_fma(&coeffs, 2.0), 49.0);
        assert_eq!(poly_estrin(&coeffs, 2.0), 49.0);
        assert_eq!(poly_estrin_fma(&coeffs, 2.0), 49.0);
        // Negative cases must differ
        assert_ne!(poly_reversed_coeffs_bug(&coeffs, 2.0), 49.0);
        assert_ne!(poly_dropped_constant_term_bug(&[42.0], 123.0), 42.0);
    }

    #[test]
    fn sum_dot_variants() {
        let xs = [1.0, 1e100, 1.0, -1e100];
        assert_eq!(sum_naive(&xs), 0.0); // expected cancellation failure
        assert_eq!(sum_neumaier(&xs), 2.0);
        assert_eq!(sum_neumaier_lanes4(&xs), 2.0);

        let dx = [1.0, 1e50, 1.0, -1e50];
        let dy = [1.0, 1e50, 1.0, 1e50];
        assert_eq!(dot_naive(&dx, &dy), Some(0.0)); // expected cancellation failure
        assert_eq!(dot_neumaier(&dx, &dy), Some(2.0));
        assert_eq!(dot_naive(&[1.0, 2.0], &[1.0]), None);
    }
}
