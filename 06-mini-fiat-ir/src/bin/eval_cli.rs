use mini_fiat_ir::*;
use std::io::{self, BufRead, Write};

fn parse_hex_f64(s: &str) -> f64 {
    let bits = u64::from_str_radix(s, 16).expect("valid 16-digit hex f64");
    f64::from_bits(bits)
}

fn fmt_hex_f64(v: f64) -> String {
    format!("{:016x}", v.to_bits())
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
        let name = parts[0];

        if matches!(
            name,
            "sign_change" | "sign_change_naive_product_bug" | "sign_change_sign_bit_only_bug"
        ) {
            let u = parse_hex_f64(parts[1]);
            let v = parse_hex_f64(parts[2]);
            let b = match name {
                "sign_change" => sign_change(u, v),
                "sign_change_naive_product_bug" => sign_change_naive_product_bug(u, v),
                "sign_change_sign_bit_only_bug" => sign_change_sign_bit_only_bug(u, v),
                _ => unreachable!(),
            };
            writeln!(out, "{b}").expect("write line");
            continue;
        }

        if matches!(
            name,
            "sum_naive" | "sum_lanes4" | "sum_neumaier" | "sum_neumaier_lanes4"
        ) {
            let xs: Vec<f64> = parts[1..].iter().map(|s| parse_hex_f64(s)).collect();
            let result = match name {
                "sum_naive" => sum_naive(&xs),
                "sum_lanes4" => sum_lanes4(&xs),
                "sum_neumaier" => sum_neumaier(&xs),
                "sum_neumaier_lanes4" => sum_neumaier_lanes4(&xs),
                _ => unreachable!(),
            };
            writeln!(out, "{}", fmt_hex_f64(result)).expect("write line");
            continue;
        }

        let x = parse_hex_f64(parts[1]);
        let coeffs: Vec<f64> = parts[2..].iter().map(|s| parse_hex_f64(s)).collect();

        let result = match (name, coeffs.len()) {
            // Phase 2 arbitrary-degree slice loop kernels
            ("poly_horner_loop", _) => poly_horner(&coeffs, x),
            ("poly_horner_fma_loop", _) => poly_horner_fma(&coeffs, x),
            ("reversed_coeffs_bug_loop", _) => poly_reversed_coeffs_bug(&coeffs, x),
            ("dropped_constant_term_loop", _) => poly_dropped_constant_term_bug(&coeffs, x),
            // Phase 1 fixed-degree unrolled kernels
            ("poly_horner", 1) => poly_horner_deg0(&[coeffs[0]], x),
            ("poly_horner_fma", 1) => poly_horner_fma_deg0(&[coeffs[0]], x),
            ("poly_horner", 4) => poly_horner_deg3(&coeffs.try_into().unwrap(), x),
            ("poly_horner_fma", 4) => poly_horner_fma_deg3(&coeffs.try_into().unwrap(), x),
            ("poly_horner", 6) => poly_horner_deg5(&coeffs.try_into().unwrap(), x),
            ("poly_horner_fma", 6) => poly_horner_fma_deg5(&coeffs.try_into().unwrap(), x),
            ("poly_horner", 9) => poly_horner_deg8(&coeffs.try_into().unwrap(), x),
            ("poly_horner_fma", 9) => poly_horner_fma_deg8(&coeffs.try_into().unwrap(), x),
            ("poly_horner", 16) => poly_horner_deg15(&coeffs.try_into().unwrap(), x),
            ("poly_horner_fma", 16) => poly_horner_fma_deg15(&coeffs.try_into().unwrap(), x),
            ("reversed_coeffs_bug", 4) => {
                poly_reversed_coeffs_bug_deg3(&coeffs.try_into().unwrap(), x)
            }
            ("dropped_constant_term", 1) => {
                poly_dropped_constant_term_bug_deg0(&[coeffs[0]], x)
            }
            _ => panic!("unsupported kernel/len: {name} len={}", coeffs.len()),
        };

        writeln!(out, "{}", fmt_hex_f64(result)).expect("write line");
    }
}
