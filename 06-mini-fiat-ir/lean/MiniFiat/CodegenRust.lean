import MiniFiat.IR

/-!
# MiniFiat.CodegenRust

Direct pretty-printer from `MiniFiat.Expr .f64` to zero-dependency,
`unsafe`-free, warning-free pure Rust.
Uses explicit parentheses and `f64::from_bits(0x...)` literals to avoid
operator-precedence or decimal-rounding bugs.
-/

namespace MiniFiat

private def hexDigit (n : Nat) : Char :=
  match n with
  | 0 => '0' | 1 => '1' | 2 => '2' | 3 => '3' | 4 => '4'
  | 5 => '5' | 6 => '6' | 7 => '7' | 8 => '8' | 9 => '9'
  | 10 => 'a' | 11 => 'b' | 12 => 'c' | 13 => 'd' | 14 => 'e'
  | _ => 'f'

/-- Format a `UInt64` as 16 lowercase hexadecimal digits. -/
def toHex16 (v : UInt64) : String :=
  let rec go (k : Nat) (acc : List Char) : List Char :=
    match k with
    | 0 => acc
    | k' + 1 =>
      let shift : UInt64 := UInt64.ofNat ((15 - k') * 4)
      let nib := ((v >>> shift) &&& 0xf).toNat
      go k' (acc ++ [hexDigit nib])
  String.ofList (go 16 [])

/-- Replace a variable name according to a binding table (falls back to the original name). -/
private def lookupVar (env : List (String × String)) (name : String) : String :=
  match env.find? (fun p => p.1 == name) with
  | some (_, v) => v
  | none => name

mutual
/-- Emit a pure Rust expression string from `Expr .f64` with explicit variable renaming. -/
def emitExprRustWith (env : List (String × String)) : Expr .f64 → String
  | .var name .f64 => lookupVar env name
  | .litF64 bits => s!"f64::from_bits(0x{toHex16 bits}_u64)"
  | .coeff i => s!"coeffs[{i}]"
  | .addF64 a b => s!"({emitExprRustWith env a} + {emitExprRustWith env b})"
  | .subF64 a b => s!"({emitExprRustWith env a} - {emitExprRustWith env b})"
  | .mulF64 a b => s!"({emitExprRustWith env a} * {emitExprRustWith env b})"
  | .fmaF64 a b c => s!"({emitExprRustWith env a}).mul_add({emitExprRustWith env b}, {emitExprRustWith env c})"
  | .absF64 a => s!"({emitExprRustWith env a}).abs()"
  | .ifF64 cond t e => s!"(if {emitBoolRustTopWith env cond} \{ {emitExprRustTopWith env t} } else \{ {emitExprRustTopWith env e} })"
  | .foldSliceF64 _ _ _ _ _ => panic! "foldSliceF64 must be emitted as a function body"

/-- Emit a pure Rust expression string from `Expr .f64` without outer parentheses at top level. -/
def emitExprRustTopWith (env : List (String × String)) : Expr .f64 → String
  | .addF64 a b => s!"{emitExprRustWith env a} + {emitExprRustWith env b}"
  | .subF64 a b => s!"{emitExprRustWith env a} - {emitExprRustWith env b}"
  | .mulF64 a b => s!"{emitExprRustWith env a} * {emitExprRustWith env b}"
  | .ifF64 cond t e => s!"if {emitBoolRustTopWith env cond} \{ {emitExprRustTopWith env t} } else \{ {emitExprRustTopWith env e} }"
  | e => emitExprRustWith env e

/-- Emit a pure Rust boolean expression string from `Expr .bool` with explicit variable renaming. -/
def emitBoolRustWith (env : List (String × String)) : Expr .bool → String
  | .var name .bool => lookupVar env name
  | .ltF64 a b => s!"({emitExprRustWith env a} < {emitExprRustWith env b})"
  | .gtF64 a b => s!"({emitExprRustWith env a} > {emitExprRustWith env b})"
  | .geF64 a b => s!"({emitExprRustWith env a} >= {emitExprRustWith env b})"
  | .isSignNeg a => s!"({emitExprRustWith env a}).is_sign_negative()"
  | .andBool a b => s!"({emitBoolRustWith env a} && {emitBoolRustWith env b})"
  | .orBool a b => s!"({emitBoolRustWith env a} || {emitBoolRustWith env b})"
  | .xorBool a b => s!"({emitBoolRustWith env a} != {emitBoolRustWith env b})"

/-- Emit a pure Rust boolean expression string without outer parentheses at top level. -/
def emitBoolRustTopWith (env : List (String × String)) : Expr .bool → String
  | .ltF64 a b => s!"{emitExprRustWith env a} < {emitExprRustWith env b}"
  | .gtF64 a b => s!"{emitExprRustWith env a} > {emitExprRustWith env b}"
  | .geF64 a b => s!"{emitExprRustWith env a} >= {emitExprRustWith env b}"
  | .andBool a b => s!"{emitBoolRustWith env a} && {emitBoolRustWith env b}"
  | .orBool a b => s!"{emitBoolRustWith env a} || {emitBoolRustWith env b}"
  | .xorBool a b => s!"{emitBoolRustWith env a} != {emitBoolRustWith env b}"
  | e => emitBoolRustWith env e
end

/-- Emit a pure Rust expression string from `Expr .f64` (identity renaming). -/
abbrev emitExprRust := emitExprRustWith []
/-- Emit a pure Rust expression string without outer parentheses (identity renaming). -/
abbrev emitExprRustTop := emitExprRustTopWith []
/-- Emit a pure Rust boolean expression string (identity renaming). -/
abbrev emitBoolRust := emitBoolRustWith []
/-- Emit a pure Rust boolean expression string without outer parentheses (identity renaming). -/
abbrev emitBoolRustTop := emitBoolRustTopWith []

mutual
/-- Check whether an expression references any polynomial coefficient. -/
def usesCoeff : Expr .f64 → Bool
  | .var _ .f64 => false
  | .litF64 _ => false
  | .coeff _ => true
  | .addF64 a b => usesCoeff a || usesCoeff b
  | .subF64 a b => usesCoeff a || usesCoeff b
  | .mulF64 a b => usesCoeff a || usesCoeff b
  | .fmaF64 a b c => usesCoeff a || usesCoeff b || usesCoeff c
  | .absF64 a => usesCoeff a
  | .ifF64 cond t e => usesCoeffBool cond || usesCoeff t || usesCoeff e
  | .foldSliceF64 _ _ _ init step => usesCoeff init || usesCoeff step

def usesCoeffBool : Expr .bool → Bool
  | .var _ .bool => false
  | .ltF64 a b => usesCoeff a || usesCoeff b
  | .gtF64 a b => usesCoeff a || usesCoeff b
  | .geF64 a b => usesCoeff a || usesCoeff b
  | .isSignNeg a => usesCoeff a
  | .andBool a b => usesCoeffBool a || usesCoeffBool b
  | .orBool a b => usesCoeffBool a || usesCoeffBool b
  | .xorBool a b => usesCoeffBool a || usesCoeffBool b
end

mutual
/-- Check whether an expression references variable `target`. -/
def usesVar (target : String) : Expr .f64 → Bool
  | .var name .f64 => name == target
  | .litF64 _ => false
  | .coeff _ => false
  | .addF64 a b => usesVar target a || usesVar target b
  | .subF64 a b => usesVar target a || usesVar target b
  | .mulF64 a b => usesVar target a || usesVar target b
  | .fmaF64 a b c => usesVar target a || usesVar target b || usesVar target c
  | .absF64 a => usesVar target a
  | .ifF64 cond t e => usesVarBool target cond || usesVar target t || usesVar target e
  | .foldSliceF64 _ _ _ init step => usesVar target init || usesVar target step

def usesVarBool (target : String) : Expr .bool → Bool
  | .var name .bool => name == target
  | .ltF64 a b => usesVar target a || usesVar target b
  | .gtF64 a b => usesVar target a || usesVar target b
  | .geF64 a b => usesVar target a || usesVar target b
  | .isSignNeg a => usesVar target a
  | .andBool a b => usesVarBool target a || usesVarBool target b
  | .orBool a b => usesVarBool target a || usesVarBool target b
  | .xorBool a b => usesVarBool target a || usesVarBool target b
end

/-- Emit a standalone pure Rust function taking a fixed-size coefficient array. -/
def emitPolyFn (fnName : String) (numCoeffs : Nat) (expr : Expr .f64) : String :=
  let body := emitExprRustTop expr
  let coeffParam := if usesCoeff expr then "coeffs" else "_coeffs"
  let xParam := if usesVar "x" expr then "x" else "_x"
  s!"#[inline]\npub fn {fnName}({coeffParam}: &[f64; {numCoeffs}], {xParam}: f64) -> f64 \{\n    {body}\n}\n"

/-- Emit a standalone pure Rust function taking an arbitrary-length coefficient slice `&[f64]`. -/
def emitPolySliceFn (fnName : String) (expr : Expr .f64) : String :=
  match expr with
  | .foldSliceF64 dir accName elemName init step =>
    let iterExpr := match dir with
      | .rev => "coeffs.iter().rev()"
      | .fwd => "coeffs.iter()"
    let xParam := if usesVar "x" init || usesVar "x" step then "x" else "_x"
    let initStr := emitExprRustTop init
    let stepStr := emitExprRustTop step
    s!"#[inline]\npub fn {fnName}(coeffs: &[f64], {xParam}: f64) -> f64 \{\n" ++
    s!"    let mut {accName} = {initStr};\n" ++
    s!"    for &{elemName} in {iterExpr} \{\n" ++
    s!"        {accName} = {stepStr};\n" ++
    s!"    }\n" ++
    s!"    {accName}\n" ++
    s!"}\n"
  | e =>
    let body := emitExprRustTop e
    let coeffParam := if usesCoeff e then "coeffs" else "_coeffs"
    let xParam := if usesVar "x" e then "x" else "_x"
    s!"#[inline]\npub fn {fnName}({coeffParam}: &[f64], {xParam}: f64) -> f64 \{\n    {body}\n}\n"

/-- Emit a standalone pure Rust predicate `(u: f64, v: f64) -> bool`. -/
def emitSignFn (fnName : String) (expr : Expr .bool) : String :=
  let body := emitBoolRustTop expr
  s!"#[inline]\npub fn {fnName}(u: f64, v: f64) -> bool \{\n    {body}\n}\n"

/-- Emit a standalone pure Rust reduction kernel `(xs: &[f64]) -> f64`. -/
def emitSumFn (fnName : String) (ir : SumIR) : String :=
  match ir with
  | .fold accName elemName init step =>
    let initStr := emitExprRustTop init
    let stepStr := emitExprRustTop step
    s!"#[inline]\npub fn {fnName}(xs: &[f64]) -> f64 \{\n" ++
    s!"    let mut {accName} = {initStr};\n" ++
    s!"    for &{elemName} in xs \{\n" ++
    s!"        {accName} = {stepStr};\n" ++
    s!"    }\n" ++
    s!"    {accName}\n" ++
    s!"}\n"
  | .lanes4 init step =>
    let z := emitExprRustTop init
    let s0 := emitExprRustTopWith [("acc", "a0"), ("x", "c[0]")] step
    let s1 := emitExprRustTopWith [("acc", "a1"), ("x", "c[1]")] step
    let s2 := emitExprRustTopWith [("acc", "a2"), ("x", "c[2]")] step
    let s3 := emitExprRustTopWith [("acc", "a3"), ("x", "c[3]")] step
    let st := emitExprRustTopWith [("acc", "tail"), ("x", "x")] step
    s!"#[inline]\npub fn {fnName}(xs: &[f64]) -> f64 \{\n" ++
    s!"    let mut a0 = {z};\n" ++
    s!"    let mut a1 = {z};\n" ++
    s!"    let mut a2 = {z};\n" ++
    s!"    let mut a3 = {z};\n" ++
    s!"    let chunks = xs.chunks_exact(4);\n" ++
    s!"    let rem = chunks.remainder();\n" ++
    s!"    for c in chunks \{\n" ++
    s!"        a0 = {s0};\n" ++
    s!"        a1 = {s1};\n" ++
    s!"        a2 = {s2};\n" ++
    s!"        a3 = {s3};\n" ++
    s!"    }\n" ++
    s!"    let mut tail = {z};\n" ++
    s!"    for &x in rem \{\n" ++
    s!"        tail = {st};\n" ++
    s!"    }\n" ++
    s!"    (a0 + a1) + (a2 + a3) + tail\n" ++
    s!"}\n"
  | .neumaier 4 tExpr cDelta =>
    let tLane := emitExprRustTopWith [("s", "sv[lane]"), ("x", "ch[lane]")] tExpr
    let cLane := emitExprRustTopWith [("s", "sv[lane]"), ("x", "ch[lane]"), ("t", "t")] cDelta
    let tScalar := emitExprRustTopWith [("s", "s"), ("x", "x")] tExpr
    let cScalar := emitExprRustTopWith [("s", "s"), ("x", "x"), ("t", "t")] cDelta
    let z := emitExprRustTop (.litF64 0)
    s!"#[inline]\npub fn {fnName}(xs: &[f64]) -> f64 \{\n" ++
    s!"    let mut sv = [{z}; 4];\n" ++
    s!"    let mut cv = [{z}; 4];\n" ++
    s!"    let chunks = xs.chunks_exact(4);\n" ++
    s!"    let rem = chunks.remainder();\n" ++
    s!"    for ch in chunks \{\n" ++
    s!"        for lane in 0..4 \{\n" ++
    s!"            let t = {tLane};\n" ++
    s!"            cv[lane] += {cLane};\n" ++
    s!"            sv[lane] = t;\n" ++
    s!"        }\n" ++
    s!"    }\n" ++
    s!"    let mut s = {z};\n" ++
    s!"    let mut c = {z};\n" ++
    s!"    for lane in 0..4 \{\n" ++
    s!"        for x in [sv[lane], cv[lane]] \{\n" ++
    s!"            let t = {tScalar};\n" ++
    s!"            c += {cScalar};\n" ++
    s!"            s = t;\n" ++
    s!"        }\n" ++
    s!"    }\n" ++
    s!"    for &x in rem \{\n" ++
    s!"        let t = {tScalar};\n" ++
    s!"        c += {cScalar};\n" ++
    s!"        s = t;\n" ++
    s!"    }\n" ++
    s!"    s + c\n" ++
    s!"}\n"
  | .neumaier _ tExpr cDelta =>
    let tScalar := emitExprRustTopWith [("s", "s"), ("x", "x")] tExpr
    let cScalar := emitExprRustTopWith [("s", "s"), ("x", "x"), ("t", "t")] cDelta
    let z := emitExprRustTop (.litF64 0)
    s!"#[inline]\npub fn {fnName}(xs: &[f64]) -> f64 \{\n" ++
    s!"    let mut s = {z};\n" ++
    s!"    let mut c = {z};\n" ++
    s!"    for &x in xs \{\n" ++
    s!"        let t = {tScalar};\n" ++
    s!"        c += {cScalar};\n" ++
    s!"        s = t;\n" ++
    s!"    }\n" ++
    s!"    s + c\n" ++
    s!"}\n"

/-- Generate the full `generated/kernels.rs` file (Phase 1 fixed-degree + Phase 2 loops & `sign_change` + Phase 3 `sum_dot`). -/
def generateRustKernels : String :=
  let header :=
    "//! AUTO-GENERATED by `06-mini-fiat-ir/lean` (MiniFiat.CodegenRust).\n" ++
    "//! Do not edit by hand. Zero external dependencies, zero `unsafe`.\n\n"
  let fns : List String := [
    -- Phase 1: Fixed-degree unrolled Horner kernels
    emitPolyFn "poly_horner_deg0" 1 (polyHornerIR 0 false),
    emitPolyFn "poly_horner_fma_deg0" 1 (polyHornerIR 0 true),
    emitPolyFn "poly_horner_deg3" 4 (polyHornerIR 3 false),
    emitPolyFn "poly_horner_fma_deg3" 4 (polyHornerIR 3 true),
    emitPolyFn "poly_horner_deg5" 6 (polyHornerIR 5 false),
    emitPolyFn "poly_horner_fma_deg5" 6 (polyHornerIR 5 true),
    emitPolyFn "poly_horner_deg8" 9 (polyHornerIR 8 false),
    emitPolyFn "poly_horner_fma_deg8" 9 (polyHornerIR 8 true),
    emitPolyFn "poly_horner_deg15" 16 (polyHornerIR 15 false),
    emitPolyFn "poly_horner_fma_deg15" 16 (polyHornerIR 15 true),
    emitPolyFn "poly_reversed_coeffs_bug_deg3" 4 (polyReversedBugIR 3),
    emitPolyFn "poly_dropped_constant_term_bug_deg0" 1 polyDroppedConstBugIR,
    -- Phase 2: Arbitrary-degree slice loop Horner kernels (handles empty slice)
    emitPolySliceFn "poly_horner" (polyHornerLoopIR false),
    emitPolySliceFn "poly_horner_fma" (polyHornerLoopIR true),
    emitPolySliceFn "poly_reversed_coeffs_bug" polyReversedLoopBugIR,
    emitPolySliceFn "poly_dropped_constant_term_bug" polyDroppedConstBugIR,
    -- Phase 2: `sign_change` predicate and negative-test variants
    emitSignFn "sign_change" signChangeIR,
    emitSignFn "sign_change_naive_product_bug" signChangeNaiveProductBugIR,
    emitSignFn "sign_change_sign_bit_only_bug" signChangeSignBitOnlyBugIR,
    -- Phase 3: `sum_dot` reduction kernels (naive, 4-lane, Neumaier, 4-lane Neumaier)
    emitSumFn "sum_naive" sumNaiveIR,
    emitSumFn "sum_lanes4" sumLanes4IR,
    emitSumFn "sum_neumaier" sumNeumaierIR,
    emitSumFn "sum_neumaier_lanes4" sumNeumaierLanes4IR
  ]
  header ++ String.intercalate "\n" fns

end MiniFiat
