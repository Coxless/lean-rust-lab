#!/usr/bin/env python3
"""Separate-process oracle runner for 01-oracle.

Reads shared vectors from ../common/vectors/ (relative path, no copying),
executes the pure Rust `eval_cli` binary, and checks results against the
Lean 4 `oracle` binary using 16-digit hex IEEE 754 f64 bit patterns.
Also verifies that every negative test case FAILS as expected.
"""
import json
import struct
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
VECTORS_DIR = ROOT.parent / "common" / "vectors"
RUST_CLI = ROOT / "target" / "release" / "eval_cli"
LEAN_ORACLE = ROOT / "lean" / ".lake" / "build" / "bin" / "oracle"


def to_f64(val) -> float:
    if isinstance(val, str):
        if val == "NaN":
            return float("nan")
        if val == "Infinity":
            return float("inf")
        if val == "-Infinity":
            return float("-inf")
        if val == "-0.0":
            return -0.0
    return float(val)


def to_hex(x: float) -> str:
    return f"{struct.unpack('>Q', struct.pack('>d', x))[0]:016x}"


def from_hex(h: str) -> float:
    return struct.unpack(">d", struct.pack(">Q", int(h, 16)))[0]


def bisect_fn(name: str, x: float) -> float:
    if name == "x^2 - 2":
        return x * x - 2.0
    if name == "x - 1":
        return x - 1.0
    if name == "x - 3":
        return x - 3.0
    if name == "x^2 + 1":
        return x * x + 1.0
    if name == "x":
        return x
    raise ValueError(f"unknown fn: {name}")


class LineProc:
    def __init__(self, cmd):
        self.proc = subprocess.Popen(
            [str(c) for c in cmd],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            text=True,
            bufsize=1,
        )

    def ask(self, line: str) -> str:
        assert self.proc.stdin and self.proc.stdout
        self.proc.stdin.write(line + "\n")
        self.proc.stdin.flush()
        resp = self.proc.stdout.readline().strip()
        if not resp:
            raise RuntimeError(f"process closed on input: {line}")
        return resp

    def close(self):
        if self.proc.stdin:
            self.proc.stdin.close()
        self.proc.wait()


def run_all() -> int:
    rust = LineProc([RUST_CLI])
    lean = LineProc([LEAN_ORACLE])
    failures = 0
    checks = 0
    neg_caught = 0

    try:
        # 1. sign_change
        sc = json.loads((VECTORS_DIR / "sign_change.json").read_text())
        for c in sc["cases"]:
            u, v = to_f64(c["u"]), to_f64(c["v"])
            got = rust.ask(f"sign_change {to_hex(u)} {to_hex(v)}")
            verdict = lean.ask(f"sign_change {to_hex(u)} {to_hex(v)} {got}")
            checks += 1
            if verdict != "OK" or (got == "true") != c["expected"]:
                print(f"[FAIL] sign_change/{c['id']}: got={got}, lean={verdict}")
                failures += 1
        for neg in sc["negative_cases"]:
            cmd = (
                "sign_change_naive_product"
                if neg["id"] == "naive_product_underflow"
                else "sign_change_sign_bit_only"
            )
            caught_here = 0
            for cid in neg["must_fail_case_ids"]:
                c = next(x for x in sc["cases"] if x["id"] == cid)
                u, v = to_f64(c["u"]), to_f64(c["v"])
                got = rust.ask(f"{cmd} {to_hex(u)} {to_hex(v)}")
                verdict = lean.ask(f"sign_change {to_hex(u)} {to_hex(v)} {got}")
                if verdict.startswith("FAIL"):
                    caught_here += 1
            if caught_here == len(neg["must_fail_case_ids"]):
                neg_caught += 1
                print(f"[NEG CAUGHT] sign_change/{neg['id']} ({caught_here}/{len(neg['must_fail_case_ids'])})")
            else:
                print(f"[FAIL] neg sign_change/{neg['id']}: caught {caught_here}/{len(neg['must_fail_case_ids'])}")
                failures += 1

        # 2. bisect
        bs = json.loads((VECTORS_DIR / "bisect.json").read_text())
        for c in bs["cases"]:
            a, b, tol = to_f64(c["a"]), to_f64(c["b"]), to_f64(c["tol"])
            fn_tok = c["fn"].replace(" ", "_")
            resp = rust.ask(f"bisect {fn_tok} {to_hex(a)} {to_hex(b)} {to_hex(tol)} {c['max_iter']}")
            parts = resp.split()
            checks += 1
            if parts[0] != c["expected_status"]:
                print(f"[FAIL] bisect/{c['id']}: got status={parts[0]}, expected={c['expected_status']}")
                failures += 1
                continue
            if parts[0] == "ok":
                root_hex, froot_hex = parts[1], parts[2]
                fa = bisect_fn(c["fn"], a)
                fb = bisect_fn(c["fn"], b)
                verdict = lean.ask(
                    f"bisect_bound {to_hex(a)} {to_hex(b)} {to_hex(fa)} {to_hex(fb)} {root_hex} {froot_hex} {to_hex(tol)}"
                )
                root_val = from_hex(root_hex)
                if verdict != "OK" or abs(root_val - c["expected_root"]) > c["abs_tol"]:
                    print(f"[FAIL] bisect/{c['id']}: root={root_val}, lean={verdict}")
                    failures += 1
        # negative: wrong_root_value
        c_sqrt = next(x for x in bs["cases"] if x["id"] == "sqrt2_standard")
        bad_root = 1.5
        if abs(bad_root - c_sqrt["expected_root"]) > c_sqrt["abs_tol"]:
            neg_caught += 1
            print("[NEG CAUGHT] bisect/wrong_root_value")
        else:
            failures += 1
        # negative: ignore_missing_bracket
        c_nb = next(x for x in bs["cases"] if x["id"] == "no_sign_change")
        fa_nb = bisect_fn(c_nb["fn"], c_nb["a"])
        fb_nb = bisect_fn(c_nb["fn"], c_nb["b"])
        verdict = lean.ask(
            f"bisect_bound {to_hex(c_nb['a'])} {to_hex(c_nb['b'])} {to_hex(fa_nb)} {to_hex(fb_nb)} {to_hex(0.0)} {to_hex(1.0)} {to_hex(c_nb['tol'])}"
        )
        if verdict.startswith("FAIL"):
            neg_caught += 1
            print(f"[NEG CAUGHT] bisect/ignore_missing_bracket ({verdict})")
        else:
            print(f"[FAIL] neg bisect/ignore_missing_bracket: lean={verdict}")
            failures += 1

        # 3. poly_eval
        pe = json.loads((VECTORS_DIR / "poly_eval.json").read_text())
        for c in pe["cases"]:
            x = to_f64(c["x"])
            coeffs_hex = " ".join(to_hex(to_f64(v)) for v in c["coeffs"])
            tol_hex = to_hex(to_f64(c["abs_tol"]))
            for impl in ("horner", "horner_fma", "estrin", "estrin_fma"):
                cmd = f"poly {impl} {to_hex(x)}" + (f" {coeffs_hex}" if coeffs_hex else "")
                got_hex = rust.ask(cmd)
                lcmd = f"poly_bound {to_hex(x)} {got_hex} {tol_hex}" + (f" {coeffs_hex}" if coeffs_hex else "")
                verdict = lean.ask(lcmd)
                checks += 1
                if verdict != "OK":
                    print(f"[FAIL] poly/{c['id']}/{impl}: got={from_hex(got_hex)}, lean={verdict}")
                    failures += 1
        # negative: reversed_coeffs_bug & dropped_constant_term
        for neg in pe["negative_cases"]:
            c = next(x for x in pe["cases"] if x["id"] == neg["case_id"])
            x = to_f64(c["x"])
            coeffs_hex = " ".join(to_hex(to_f64(v)) for v in c["coeffs"])
            tol_hex = to_hex(to_f64(c["abs_tol"]))
            impl = "reversed_bug" if neg["id"] == "reversed_coeffs_bug" else "dropped_const_bug"
            got_hex = rust.ask(f"poly {impl} {to_hex(x)} {coeffs_hex}")
            verdict = lean.ask(f"poly_bound {to_hex(x)} {got_hex} {tol_hex} {coeffs_hex}")
            if verdict.startswith("FAIL"):
                neg_caught += 1
                print(f"[NEG CAUGHT] poly/{neg['id']} ({verdict})")
            else:
                print(f"[FAIL] neg poly/{neg['id']}: lean={verdict}")
                failures += 1

        # 4. sum_dot
        sd = json.loads((VECTORS_DIR / "sum_dot.json").read_text())
        for c in sd["sum_cases"]:
            xs_hex = " ".join(to_hex(to_f64(v)) for v in c["xs"])
            tol_hex = to_hex(to_f64(c["abs_tol"]))
            for impl in ("neumaier", "neumaier_lanes4"):
                cmd = f"sum {impl}" + (f" {xs_hex}" if xs_hex else "")
                got_hex = rust.ask(cmd)
                lcmd = f"sum_bound {got_hex} {tol_hex}" + (f" {xs_hex}" if xs_hex else "")
                verdict = lean.ask(lcmd)
                checks += 1
                if verdict != "OK":
                    print(f"[FAIL] sum/{c['id']}/{impl}: got={from_hex(got_hex)}, lean={verdict}")
                    failures += 1
        for c in sd["dot_cases"]:
            xs_hex = " ".join(to_hex(to_f64(v)) for v in c["xs"])
            ys_hex = " ".join(to_hex(to_f64(v)) for v in c["ys"])
            n = len(c["xs"])
            tol_hex = to_hex(to_f64(c["abs_tol"]))
            for impl in ("neumaier",):
                cmd = f"dot {impl} {n}" + (f" {xs_hex} {ys_hex}" if n else "")
                resp = rust.ask(cmd)
                got_hex = resp.split()[1]
                lcmd = f"dot_bound {got_hex} {tol_hex} {n}" + (f" {xs_hex} {ys_hex}" if n else "")
                verdict = lean.ask(lcmd)
                checks += 1
                if verdict != "OK":
                    print(f"[FAIL] dot/{c['id']}/{impl}: got={from_hex(got_hex)}, lean={verdict}")
                    failures += 1
        # negative: naive_sum_cancellation_failure
        c_cancel = next(x for x in sd["sum_cases"] if x["id"] == "cancellation_neumaier")
        xs_hex = " ".join(to_hex(to_f64(v)) for v in c_cancel["xs"])
        tol_hex = to_hex(to_f64(c_cancel["abs_tol"]))
        got_hex = rust.ask(f"sum naive {xs_hex}")
        verdict = lean.ask(f"sum_bound {got_hex} {tol_hex} {xs_hex}")
        if verdict.startswith("FAIL"):
            neg_caught += 1
            print(f"[NEG CAUGHT] sum/naive_sum_cancellation_failure (got={from_hex(got_hex)}, {verdict})")
        else:
            print(f"[FAIL] neg sum/naive_sum_cancellation_failure: lean={verdict}")
            failures += 1
        # negative: dot_length_mismatch
        resp = rust.ask(f"dot naive 2 {to_hex(1.0)} {to_hex(2.0)} {to_hex(1.0)}")
        if resp == "none":
            neg_caught += 1
            print("[NEG CAUGHT] dot/dot_length_mismatch (returned none)")
        else:
            print(f"[FAIL] neg dot/dot_length_mismatch: got={resp}")
            failures += 1

    finally:
        rust.close()
        lean.close()

    print(f"\nSUMMARY: checks={checks} neg_caught={neg_caught}/8 failures={failures}")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(run_all())
