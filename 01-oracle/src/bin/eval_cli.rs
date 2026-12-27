//! Simple line-oriented hex-f64 CLI exposing Rust implementations to the
//! separate-process Lean 4 oracle harness (`oracle_runner.py`).

use oracle_baseline::*;
use std::io::{self, BufRead, Write};

fn parse_hex(s: &str) -> f64 {
    f64::from_bits(u64::from_str_radix(s, 16).expect("valid 16-digit hex"))
}

fn fmt_hex(x: f64) -> String {
    format!("{:016x}", x.to_bits())
}

fn eval_bisect_fn(name: &str, x: f64) -> f64 {
    match name {
        "x^2_-_2" | "x^2-2" => x * x - 2.0,
        "x_-_1" | "x-1" => x - 1.0,
        "x_-_3" | "x-3" => x - 3.0,
        "x^2_+_1" | "x^2+1" => x * x + 1.0,
        "x" => x,
        _ => panic!("unknown bisect fn: {name}"),
    }
}

fn main() {
    let stdin = io::stdin();
    let stdout = io::stdout();
    let mut out = io::BufWriter::new(stdout.lock());

    for line in stdin.lock().lines() {
        let line = line.expect("read line");
        let line = line.trim();
        if line.is_empty() {
            continue;
        }
        let parts: Vec<&str> = line.split_whitespace().collect();
        match parts[0] {
            "sign_change" => {
                let u = parse_hex(parts[1]);
                let v = parse_hex(parts[2]);
                let r = sign_change(u, v);
                writeln!(out, "{r}").unwrap();
            }
            "sign_change_naive_product" => {
                let u = parse_hex(parts[1]);
                let v = parse_hex(parts[2]);
                writeln!(out, "{}", sign_change_naive_product(u, v)).unwrap();
            }
            "sign_change_sign_bit_only" => {
                let u = parse_hex(parts[1]);
                let v = parse_hex(parts[2]);
                writeln!(out, "{}", sign_change_sign_bit_only(u, v)).unwrap();
            }
            "bisect" => {
                let fname = parts[1];
                let a = parse_hex(parts[2]);
                let b = parse_hex(parts[3]);
                let tol = parse_hex(parts[4]);
                let max_iter: usize = parts[5].parse().unwrap();
                let res = bisect(|x| eval_bisect_fn(fname, x), a, b, &Options { tol, max_iter });
                match res {
                    Ok(root) => writeln!(
                        out,
                        "ok {} {} {}",
                        fmt_hex(root.x),
                        fmt_hex(root.fx),
                        root.iterations
                    )
                    .unwrap(),
                    Err(Error::NoBracket) => writeln!(out, "err_no_bracket").unwrap(),
                    Err(Error::MaxIter) => writeln!(out, "err_max_iter").unwrap(),
                    Err(Error::InvalidInput) => writeln!(out, "err_invalid_input").unwrap(),
                }
            }
            "poly" => {
                let impl_name = parts[1];
                let x = parse_hex(parts[2]);
                let coeffs: Vec<f64> = parts[3..].iter().map(|s| parse_hex(s)).collect();
                let r = match impl_name {
                    "horner" => poly_horner(&coeffs, x),
                    "horner_fma" => poly_horner_fma(&coeffs, x),
                    "estrin" => poly_estrin(&coeffs, x),
                    "estrin_fma" => poly_estrin_fma(&coeffs, x),
                    "reversed_bug" => poly_reversed_coeffs_bug(&coeffs, x),
                    "dropped_const_bug" => poly_dropped_constant_term_bug(&coeffs, x),
                    _ => panic!("unknown poly impl: {impl_name}"),
                };
                writeln!(out, "{}", fmt_hex(r)).unwrap();
            }
            "sum" => {
                let impl_name = parts[1];
                let xs: Vec<f64> = parts[2..].iter().map(|s| parse_hex(s)).collect();
                let r = match impl_name {
                    "naive" => sum_naive(&xs),
                    "lanes4" => sum_lanes4(&xs),
                    "neumaier" => sum_neumaier(&xs),
                    "neumaier_lanes4" => sum_neumaier_lanes4(&xs),
                    _ => panic!("unknown sum impl: {impl_name}"),
                };
                writeln!(out, "{}", fmt_hex(r)).unwrap();
            }
            "dot" => {
                let impl_name = parts[1];
                let nx: usize = parts[2].parse().unwrap();
                let xs: Vec<f64> = parts[3..3 + nx].iter().map(|s| parse_hex(s)).collect();
                let ys: Vec<f64> = parts[3 + nx..].iter().map(|s| parse_hex(s)).collect();
                let r = match impl_name {
                    "naive" => dot_naive(&xs, &ys),
                    "lanes4_fma" => dot_lanes4_fma(&xs, &ys),
                    "neumaier" => dot_neumaier(&xs, &ys),
                    _ => panic!("unknown dot impl: {impl_name}"),
                };
                match r {
                    Some(v) => writeln!(out, "ok {}", fmt_hex(v)).unwrap(),
                    None => writeln!(out, "none").unwrap(),
                }
            }
            other => panic!("unknown command: {other}"),
        }
        out.flush().unwrap();
    }
}
