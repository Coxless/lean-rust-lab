//! Subjects for testing Rust -> Lean 4 extraction via:
//! 1. `cargo hax into lean`
//! 2. `Charon` + `Aeneas`
//!
//! Kept intentionally idiomatic first so we can record exact extraction errors
//! and see which Rust constructs (f64, closures, f64::midpoint, loops, slices,
//! mul_add) fail or require rewriting.

#[inline]
pub fn sign_change(u: f64, v: f64) -> bool {
    (u < 0.0 && v > 0.0) || (u > 0.0 && v < 0.0)
}

#[inline]
pub fn sign_change_broken(u: f64, v: f64) -> bool {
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
        return Ok(Root { x: a, fx: fa, iterations: 0 });
    }
    let mut fb = f(b);
    if fb == 0.0 {
        return Ok(Root { x: b, fx: fb, iterations: 0 });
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
            return Ok(Root { x: m, fx: fm, iterations: iter });
        }
        if sign_change(fa, fm) {
            b = m;
            fb = fm;
        } else {
            a = m;
            fa = fm;
        }
        let _ = fb;
        let half_width = (b - a).abs() * 0.5;
        if half_width <= options.tol || (m == a && m == b) {
            let root_x = a.midpoint(b);
            return Ok(Root { x: root_x, fx: f(root_x), iterations: iter });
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
pub fn poly_horner_fma(coeffs: &[f64], x: f64) -> f64 {
    let mut acc = 0.0_f64;
    for &c in coeffs.iter().rev() {
        acc = acc.mul_add(x, c);
    }
    acc
}

#[inline]
pub fn sum_naive(xs: &[f64]) -> f64 {
    let mut acc = 0.0_f64;
    for &x in xs {
        acc += x;
    }
    acc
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
    let mut i = 0;
    while i < xs.len() {
        let p = xs[i] * ys[i];
        let t = sum + p;
        if sum.abs() >= p.abs() {
            c += (sum - t) + p;
        } else {
            c += (p - t) + sum;
        }
        sum = t;
        i += 1;
    }
    Some(sum + c)
}

/// Integer-only control subject to confirm whether the extractor works at all
/// when `f64` is absent (e.g., exact sign_change on `i64`).
#[inline]
pub fn sign_change_i64(u: i64, v: i64) -> bool {
    (u < 0 && v > 0) || (u > 0 && v < 0)
}
