use lean_to_rust_bench::subjects;
use std::hint::black_box;
use std::time::Instant;

fn bench_fn<F: FnMut() -> f64>(label: &str, iters: usize, mut f: F) {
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
    println!("{label:<36} {ns_per_iter:>10.2} ns/iter  (iters={iters})");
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
    // 1. Functional checks + negative tests
    assert!(!subjects::sign_change(1.0, 2.0));
    assert!(subjects::sign_change(-1e-200, 1e-200));
    assert!(subjects::sign_change(1e-300, -1e-300));
    assert!(!subjects::sign_change(-0.0, 1.0));
    assert!(!subjects::sign_change(f64::NAN, 1.0));
    assert!(subjects::sign_change(f64::INFINITY, -1.0));
    assert_eq!(subjects::poly_horner(vec![1.0, 2.0, 3.0, 4.0], 2.0), 49.0);
    assert_eq!(subjects::sum_naive(vec![1.0, 1e100, 1.0, -1e100]), 0.0); // negative: cancellation failure
    assert_eq!(subjects::sum_neumaier(vec![1.0, 1e100, 1.0, -1e100]), 2.0);
    println!("Functional & negative checks: OK");

    // 2. Performance comparison (note: leanfran public API takes owned Vec<f64>,
    //    so we also measure raw Vec::clone() overhead to isolate runtime boxing cost).
    println!("\n=== leanfran generated Rust: Vec::clone() baseline ===");
    for &(len, iters) in &[(9, 500_000), (17, 200_000), (65, 100_000), (257, 20_000), (64, 200_000), (1024, 20_000), (16384, 2_000)] {
        let v = make_vec(len, 0.3);
        let start = Instant::now();
        let mut sink = 0.0_f64;
        for _ in 0..iters {
            let cloned = black_box(v.clone());
            sink += cloned[0];
        }
        let elapsed = start.elapsed();
        black_box(sink);
        let ns_per_iter = elapsed.as_nanos() as f64 / iters as f64;
        println!("{:<36} {ns_per_iter:>10.2} ns/iter  (iters={iters})", format!("vec_clone_len{len}"));
    }

    println!("\n=== leanfran generated Rust: Perf A (poly_horner) ===");
    for &(deg, iters) in &[(8, 500_000), (16, 200_000), (64, 100_000), (256, 20_000)] {
        let coeffs = make_poly(deg + 1);
        let x = black_box(0.75_f64);
        bench_fn(&format!("leanfran_poly_horner_deg{deg}"), iters, || {
            subjects::poly_horner(black_box(coeffs.clone()), x)
        });
    }

    println!("\n=== leanfran generated Rust: Perf B (sum) ===");
    for &(len, iters) in &[(64, 200_000), (1024, 20_000), (16384, 2_000)] {
        let xs = make_vec(len, 0.1);
        bench_fn(&format!("leanfran_sum_naive_len{len}"), iters, || {
            subjects::sum_naive(black_box(xs.clone()))
        });
        bench_fn(&format!("leanfran_sum_neumaier_len{len}"), iters, || {
            subjects::sum_neumaier(black_box(xs.clone()))
        });
    }
}
