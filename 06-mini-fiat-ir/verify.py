#!/usr/bin/env python3
"""Differential verifier for 06-mini-fiat-ir Phase 1 & 2 against ../common/vectors/."""

import json
import struct
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
POLY_VECTORS = ROOT.parent / "common" / "vectors" / "poly_eval.json"
SIGN_VECTORS = ROOT.parent / "common" / "vectors" / "sign_change.json"
SUM_VECTORS = ROOT.parent / "common" / "vectors" / "sum_dot.json"
EVAL_CLI = ROOT / "target" / "release" / "eval_cli"


def parse_json_f64(val) -> float:
    if isinstance(val, str):
        return float(val)
    return float(val)


def f64_to_hex(val: float) -> str:
    return struct.pack(">d", val).hex()


def hex_to_f64(h: str) -> float:
    return struct.unpack(">d", bytes.fromhex(h))[0]


def run_eval_cli(requests: list[str]) -> list[str]:
    proc = subprocess.run(
        [str(EVAL_CLI)],
        input="\n".join(requests) + "\n",
        text=True,
        capture_output=True,
        check=True,
    )
    return [line.strip() for line in proc.stdout.strip().splitlines()]


def verify_poly_eval() -> tuple[int, int, int]:
    data = json.loads(POLY_VECTORS.read_text(encoding="utf-8"))
    cases_by_id = {c["id"]: c for c in data["cases"]}

    requests: list[str] = []
    meta: list[tuple[str, float, float, bool]] = []

    for c in data["cases"]:
        c_hex = " ".join(f64_to_hex(v) for v in c["coeffs"])
        x_hex = f64_to_hex(c["x"])
        # Phase 2 slice loop handles all lengths including empty_poly
        for fn in ("poly_horner_loop", "poly_horner_fma_loop"):
            req = f"{fn} {x_hex}" + (f" {c_hex}" if c_hex else "")
            requests.append(req)
            meta.append((f"poly:{c['id']}:{fn}", c["expected"], c["abs_tol"], False))
        # Phase 1 fixed-degree unrolled kernels (non-empty only)
        if len(c["coeffs"]) > 0:
            for fn in ("poly_horner", "poly_horner_fma"):
                requests.append(f"{fn} {x_hex} {c_hex}")
                meta.append((f"poly:{c['id']}:{fn}", c["expected"], c["abs_tol"], False))

    for neg in data["negative_cases"]:
        c = cases_by_id[neg["case_id"]]
        c_hex = " ".join(f64_to_hex(v) for v in c["coeffs"])
        x_hex = f64_to_hex(c["x"])
        # Phase 1 fixed-degree negative
        requests.append(f"{neg['id']} {x_hex} {c_hex}")
        meta.append((f"NEG:poly:{neg['id']}", c["expected"], c["abs_tol"], True))
        # Phase 2 loop negative
        requests.append(f"{neg['id']}_loop {x_hex} {c_hex}")
        meta.append((f"NEG:poly:{neg['id']}_loop", c["expected"], c["abs_tol"], True))

    raw = run_eval_cli(requests)
    passed = neg_caught = failed = 0
    for (label, expected, abs_tol, is_neg), out in zip(meta, raw):
        got = hex_to_f64(out)
        err = abs(got - expected)
        ok = err <= abs_tol
        if is_neg:
            if not ok:
                neg_caught += 1
                print(f"[CAUGHT] {label}: got={got!r}, expected={expected!r}, err={err:.3e}")
            else:
                failed += 1
                print(f"[FAIL]   {label}: negative case unexpectedly passed (got={got!r})")
        else:
            if ok:
                passed += 1
                print(f"[PASS]   {label}: got={got!r}, expected={expected!r}, err={err:.3e}, tol={abs_tol:.3e}")
            else:
                failed += 1
                print(f"[FAIL]   {label}: got={got!r}, expected={expected!r}, err={err:.3e} > tol={abs_tol:.3e}")
    return passed, neg_caught, failed


def verify_sign_change() -> tuple[int, int, int]:
    data = json.loads(SIGN_VECTORS.read_text(encoding="utf-8"))
    cases_by_id = {c["id"]: c for c in data["cases"]}

    requests: list[str] = []
    meta: list[tuple[str, bool, bool]] = []  # (label, expected, is_neg)

    for c in data["cases"]:
        u_hex = f64_to_hex(parse_json_f64(c["u"]))
        v_hex = f64_to_hex(parse_json_f64(c["v"]))
        requests.append(f"sign_change {u_hex} {v_hex}")
        meta.append((f"sign:{c['id']}", c["expected"], False))

    neg_fn_map = {
        "naive_product_underflow": "sign_change_naive_product_bug",
        "sign_bit_only_neg_zero": "sign_change_sign_bit_only_bug",
    }
    for neg in data["negative_cases"]:
        fn = neg_fn_map[neg["id"]]
        for cid in neg["must_fail_case_ids"]:
            c = cases_by_id[cid]
            u_hex = f64_to_hex(parse_json_f64(c["u"]))
            v_hex = f64_to_hex(parse_json_f64(c["v"]))
            requests.append(f"{fn} {u_hex} {v_hex}")
            meta.append((f"NEG:sign:{neg['id']}:{cid}", c["expected"], True))

    raw = run_eval_cli(requests)
    passed = neg_caught = failed = 0
    for (label, expected, is_neg), out in zip(meta, raw):
        got = out == "true"
        ok = got == expected
        if is_neg:
            if not ok:
                neg_caught += 1
                print(f"[CAUGHT] {label}: got={got}, expected={expected}")
            else:
                failed += 1
                print(f"[FAIL]   {label}: negative case unexpectedly passed (got={got})")
        else:
            if ok:
                passed += 1
                print(f"[PASS]   {label}: got={got}, expected={expected}")
            else:
                failed += 1
                print(f"[FAIL]   {label}: got={got}, expected={expected}")
    return passed, neg_caught, failed


def verify_sum() -> tuple[int, int, int]:
    data = json.loads(SUM_VECTORS.read_text(encoding="utf-8"))
    cases_by_id = {c["id"]: c for c in data["sum_cases"]}

    requests: list[str] = []
    meta: list[tuple[str, float, float, bool]] = []

    for c in data["sum_cases"]:
        xs_hex = " ".join(f64_to_hex(parse_json_f64(v)) for v in c["xs"])
        # Compensated sums must pass all cases including cancellation.
        for fn in ("sum_neumaier", "sum_neumaier_lanes4"):
            req = fn + (f" {xs_hex}" if xs_hex else "")
            requests.append(req)
            meta.append((f"sum:{c['id']}:{fn}", c["expected"], c["abs_tol"], False))
        # Naive/lanes4 must pass non-cancellation cases.
        if c["id"] in ("empty_sum", "simple_integers"):
            for fn in ("sum_naive", "sum_lanes4"):
                req = fn + (f" {xs_hex}" if xs_hex else "")
                requests.append(req)
                meta.append((f"sum:{c['id']}:{fn}", c["expected"], c["abs_tol"], False))

    # Negative case from sum_dot.json: naive left-to-right sum fails cancellation_neumaier.
    cancel = cases_by_id["cancellation_neumaier"]
    xs_hex = " ".join(f64_to_hex(parse_json_f64(v)) for v in cancel["xs"])
    requests.append(f"sum_naive {xs_hex}")
    meta.append(("NEG:sum:naive_sum_cancellation_failure:cancellation_neumaier", cancel["expected"], cancel["abs_tol"], True))
    mixed = cases_by_id["mixed_magnitudes"]
    xs_hex = " ".join(f64_to_hex(parse_json_f64(v)) for v in mixed["xs"])
    requests.append(f"sum_naive {xs_hex}")
    meta.append(("NEG:sum:naive_sum_cancellation_failure:mixed_magnitudes", mixed["expected"], mixed["abs_tol"], True))

    raw = run_eval_cli(requests)
    passed = neg_caught = failed = 0
    for (label, expected, abs_tol, is_neg), out in zip(meta, raw):
        got = hex_to_f64(out)
        err = abs(got - expected)
        ok = err <= abs_tol
        if is_neg:
            if not ok:
                neg_caught += 1
                print(f"[CAUGHT] {label}: got={got!r}, expected={expected!r}, err={err:.3e}")
            else:
                failed += 1
                print(f"[FAIL]   {label}: negative case unexpectedly passed (got={got!r})")
        else:
            if ok:
                passed += 1
                print(f"[PASS]   {label}: got={got!r}, expected={expected!r}, err={err:.3e}, tol={abs_tol:.3e}")
            else:
                failed += 1
                print(f"[FAIL]   {label}: got={got!r}, expected={expected!r}, err={err:.3e} > tol={abs_tol:.3e}")
    return passed, neg_caught, failed


def main() -> int:
    p1, n1, f1 = verify_poly_eval()
    print()
    p2, n2, f2 = verify_sign_change()
    print()
    p3, n3, f3 = verify_sum()
    print(
        f"\nSummary: poly_eval ({p1} pass, {n1} neg caught, {f1} fail) | "
        f"sign_change ({p2} pass, {n2} neg caught, {f2} fail) | "
        f"sum ({p3} pass, {n3} neg caught, {f3} fail)"
    )
    return 1 if (f1 + f2 + f3) else 0


if __name__ == "__main__":
    sys.exit(main())
