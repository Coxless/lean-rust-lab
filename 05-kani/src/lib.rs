//! 05-kani: Bounded model checking harnesses complementing Lean 4 proofs.
//!
//! Focuses on IEEE 754 edge cases (`-0.0`, subnormals, `±1e-200`, `±1e-300`,
//! `±Inf`, `NaN`), index safety, and panic-freedom.

#[inline]
pub fn sign_change(u: f64, v: f64) -> bool {
    (u < 0.0 && v > 0.0) || (u > 0.0 && v < 0.0)
}

/// Deliberately broken variant for negative Kani proof harness.
#[inline]
pub fn sign_change_naive_product(u: f64, v: f64) -> bool {
    (u * v) < 0.0
}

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

pub fn bisect(
    mut f: impl FnMut(f64) -> f64,
    mut a: f64,
    mut b: f64,
    options: &Options,
) -> Result<Root, Error> {
    if !a.is_finite() || !b.is_finite() || !options.tol.is_finite() || options.tol < 0.0 {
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
            let _ = fb;
            fb = fm;
        } else {
            a = m;
            fa = fm;
        }
        let half_width = (b - a).abs() * 0.5;
        if half_width <= options.tol || (m == a && m == b) {
            let root_x = a.midpoint(b);
            return Ok(Root {
                x: root_x,
                fx: f(root_x),
                iterations: iter,
            });
        }
    }
    Err(Error::MaxIter)
}

#[inline]
pub fn poly_horner(coeffs: &[f64], x: f64) -> f64 {
    let mut acc = 0.0_f64;
    for &c in coeffs.iter().rev() {
        acc = acc * x + c;
    }
    acc
}

#[inline]
pub fn poly_estrin_small(coeffs: &[f64], x: f64) -> f64 {
    if coeffs.is_empty() {
        return 0.0;
    }
    if coeffs.len() == 1 {
        return coeffs[0];
    }
    let mut buf = [0.0_f64; 16];
    let n = coeffs.len().min(16);
    let mut len = 0;
    let mut xp = x;
    let mut i = 0;
    while i + 1 < n {
        buf[len] = coeffs[i] + coeffs[i + 1] * xp;
        len += 1;
        i += 2;
    }
    if i < n {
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
    buf[0]
}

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

#[cfg(kani)]
mod proofs {
    use super::*;

    #[kani::proof]
    fn check_sign_change_matches_spec_all_f64() {
        let u: f64 = kani::any();
        let v: f64 = kani::any();
        let got = sign_change(u, v);
        let spec = u != 0.0
            && v != 0.0
            && !u.is_nan()
            && !v.is_nan()
            && (u.is_sign_negative() != v.is_sign_negative());
        assert_eq!(got, spec);
        // Symmetry
        assert_eq!(sign_change(u, v), sign_change(v, u));
        // Irreflexivity
        assert!(!sign_change(u, u));
    }

    #[kani::proof]
    fn check_sign_change_neg_zero_and_nan() {
        let u: f64 = kani::any();
        assert!(!sign_change(-0.0, u));
        assert!(!sign_change(0.0, u));
        assert!(!sign_change(f64::NAN, u));
        assert!(!sign_change(u, f64::NAN));
    }

    #[kani::proof]
    #[kani::should_panic]
    fn negative_sign_change_naive_product_underflows() {
        let u: f64 = kani::any();
        let v: f64 = kani::any();
        kani::assume(!u.is_nan() && !v.is_nan());
        kani::assume(u != 0.0 && v != 0.0);
        kani::assume(u.is_finite() && v.is_finite());
        assert_eq!(sign_change_naive_product(u, v), sign_change(u, v));
    }

    #[kani::proof]
    #[kani::unwind(6)]
    fn check_bisect_no_panic_bounded() {
        let a: f64 = kani::any();
        let b: f64 = kani::any();
        let tol: f64 = kani::any();
        let max_iter: usize = kani::any();
        kani::assume(max_iter <= 4);
        let res = bisect(|x| x, a, b, &Options { tol, max_iter });
        if !a.is_finite() || !b.is_finite() || !tol.is_finite() || tol < 0.0 {
            assert_eq!(res, Err(Error::InvalidInput));
        }
    }

    #[kani::proof]
    #[kani::unwind(6)]
    fn check_poly_horner_no_panic() {
        let coeffs: [f64; 4] = kani::any();
        let n: usize = kani::any();
        kani::assume(n <= 4);
        let x: f64 = kani::any();
        let _ = poly_horner(&coeffs[..n], x);
    }

    #[kani::proof]
    #[kani::unwind(6)]
    fn check_poly_estrin_no_panic() {
        let coeffs: [f64; 4] = kani::any();
        let n: usize = kani::any();
        kani::assume(n <= 4);
        let x: f64 = kani::any();
        let _ = poly_estrin_small(&coeffs[..n], x);
    }

    #[kani::proof]
    #[kani::unwind(6)]
    fn check_sum_neumaier_no_panic() {
        let xs: [f64; 4] = kani::any();
        let n: usize = kani::any();
        kani::assume(n <= 4);
        let _ = sum_neumaier(&xs[..n]);
    }

    #[kani::proof]
    #[kani::unwind(6)]
    fn check_dot_neumaier_length_check() {
        let xs: [f64; 3] = kani::any();
        let ys: [f64; 3] = kani::any();
        let nx: usize = kani::any();
        let ny: usize = kani::any();
        kani::assume(nx <= 3 && ny <= 3);
        let res = dot_neumaier(&xs[..nx], &ys[..ny]);
        assert_eq!(res.is_none(), nx != ny);
    }
}
