use oracle_baseline::*;
use std::hint::black_box;
use std::time::Instant;

fn bench_fn<F: FnMut() -> f64>(label: &str, iters: usize, mut f: F) {
    // Warmup
    let mut sink = 0.0_f64;
    for _ in 0..(iters / 10).max(1) {
        sink += f();
    }
    black_box(sink);

    const SAMPLES: usize = 7;
    let mut samples = [0.0_f64; SAMPLES];
    for slot in &mut samples {
        let start = Instant::now();
        let mut acc = 0.0_f64;
        for _ in 0..iters {
            acc += f();
        }
        let elapsed = start.elapsed();
        black_box(acc);
        *slot = elapsed.as_nanos() as f64 / iters as f64;
    }
    samples.sort_by(|a, b| a.partial_cmp(b).unwrap());
    let median = samples[SAMPLES / 2];
    let min = samples[0];
    let max = samples[SAMPLES - 1];
    println!("{label:<32} {median:>10.2} ns/iter  (median of {SAMPLES}, range {min:.2}-{max:.2}, iters={iters})");
}

fn make_poly(n: usize) -> Vec<f64> {
    (0..n)
        .map(|i| {
            let s = if i % 2 == 0 { 1.0 } else { -1.0 };
            s / (1.0 + (i as f64) * 0.25)
        })
        .collect()
}

fn make_vec(n: usize, seed: f64) -> Vec<f64> {
    (0..n)
        .map(|i| ((i as f64 * 0.618_033_988_749_895 + seed).sin()) * 1.5)
        .collect()
}

fn main() {
    println!("=== Perf A: poly_eval ===");
    for &(deg, iters) in &[(8, 5_000_000), (16, 2_000_000), (64, 500_000), (256, 100_000)] {
        let coeffs = make_poly(deg + 1);
        let x = black_box(0.75_f64);
        println!("-- degree {deg} --");
        bench_fn("poly_horner", iters, || poly_horner(black_box(&coeffs), x));
        bench_fn("poly_horner_fma", iters, || {
            poly_horner_fma(black_box(&coeffs), x)
        });
        bench_fn("poly_estrin", iters, || poly_estrin(black_box(&coeffs), x));
        bench_fn("poly_estrin_fma", iters, || {
            poly_estrin_fma(black_box(&coeffs), x)
        });
    }

    println!("\n=== Perf B: sum & dot ===");
    for &(len, iters) in &[(64, 1_000_000), (1024, 100_000), (16384, 10_000), (65536, 2_000)] {
        let xs = make_vec(len, 0.1);
        let ys = make_vec(len, 0.7);
        println!("-- len {len} --");
        bench_fn("sum_naive", iters, || sum_naive(black_box(&xs)));
        bench_fn("sum_lanes4", iters, || sum_lanes4(black_box(&xs)));
        bench_fn("sum_neumaier", iters, || sum_neumaier(black_box(&xs)));
        bench_fn("sum_neumaier_lanes4", iters, || {
            sum_neumaier_lanes4(black_box(&xs))
        });
        bench_fn("dot_naive", iters, || {
            dot_naive(black_box(&xs), black_box(&ys)).unwrap()
        });
        bench_fn("dot_lanes4_fma", iters, || {
            dot_lanes4_fma(black_box(&xs), black_box(&ys)).unwrap()
        });
        bench_fn("dot_neumaier", iters, || {
            dot_neumaier(black_box(&xs), black_box(&ys)).unwrap()
        });
    }
}
