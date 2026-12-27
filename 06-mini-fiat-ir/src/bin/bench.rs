use mini_fiat_ir::*;
use std::hint::black_box;
use std::time::Instant;

fn bench_fn<F: FnMut() -> f64>(label: &str, iters: usize, mut f: F) {
    // Warmup
    let mut sink = 0.0_f64;
    for _ in 0..(iters / 10).max(1) {
        sink += f();
    }
    black_box(sink);

    let start = Instant::now();
    let mut acc = 0.0_f64;
    for _ in 0..iters {
        acc += f();
    }
    let elapsed = start.elapsed();
    black_box(acc);
    let ns_per_iter = elapsed.as_nanos() as f64 / iters as f64;
    println!("{label:<32} {ns_per_iter:>10.2} ns/iter  (iters={iters})");
}

fn make_poly_9() -> [f64; 9] {
    let mut out = [0.0_f64; 9];
    for (i, slot) in out.iter_mut().enumerate() {
        let s = if i % 2 == 0 { 1.0 } else { -1.0 };
        *slot = s / (1.0 + (i as f64) * 0.25);
    }
    out
}

fn main() {
    let coeffs = make_poly_9();
    let x = black_box(0.75_f64);
    let iters = 5_000_000;
    println!("=== 06-mini-fiat-ir Phase 1 & 2: poly_eval (deg 8) ===");
    bench_fn("poly_horner_deg8 (unrolled)", iters, || {
        poly_horner_deg8(black_box(&coeffs), x)
    });
    bench_fn("poly_horner_fma_deg8 (unrolled)", iters, || {
        poly_horner_fma_deg8(black_box(&coeffs), x)
    });
    bench_fn("poly_horner (slice loop)", iters, || {
        poly_horner(black_box(&coeffs[..]), x)
    });
    bench_fn("poly_horner_fma (slice loop)", iters, || {
        poly_horner_fma(black_box(&coeffs[..]), x)
    });
}
