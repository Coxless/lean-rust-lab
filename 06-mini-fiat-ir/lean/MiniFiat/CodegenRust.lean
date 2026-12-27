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

/-- Emit a pure Rust expression string from `Expr .f64`. -/
def emitExprRust : Expr .f64 → String
  | .var name .f64 => name
  | .litF64 bits => s!"f64::from_bits(0x{toHex16 bits}_u64)"
  | .coeff i => s!"coeffs[{i}]"
  | .addF64 a b => s!"({emitExprRust a} + {emitExprRust b})"
  | .mulF64 a b => s!"({emitExprRust a} * {emitExprRust b})"
  | .fmaF64 a b c => s!"({emitExprRust a}).mul_add({emitExprRust b}, {emitExprRust c})"
  | .foldSliceF64 _ _ _ _ _ => panic! "foldSliceF64 must be emitted as a function body"

/-- Emit a pure Rust expression string from `Expr .f64` without outer parentheses at top level. -/
def emitExprRustTop : Expr .f64 → String
  | .addF64 a b => s!"{emitExprRust a} + {emitExprRust b}"
  | .mulF64 a b => s!"{emitExprRust a} * {emitExprRust b}"
  | e => emitExprRust e

/-- Emit a pure Rust boolean expression string from `Expr .bool`. -/
def emitBoolRust : Expr .bool → String
  | .var name .bool => name
  | .ltF64 a b => s!"({emitExprRust a} < {emitExprRust b})"
  | .gtF64 a b => s!"({emitExprRust a} > {emitExprRust b})"
  | .isSignNeg a => s!"({emitExprRust a}).is_sign_negative()"
  | .andBool a b => s!"({emitBoolRust a} && {emitBoolRust b})"
  | .orBool a b => s!"({emitBoolRust a} || {emitBoolRust b})"
  | .xorBool a b => s!"({emitBoolRust a} != {emitBoolRust b})"

/-- Emit a pure Rust boolean expression string without outer parentheses at top level. -/
def emitBoolRustTop : Expr .bool → String
  | .ltF64 a b => s!"{emitExprRust a} < {emitExprRust b}"
  | .gtF64 a b => s!"{emitExprRust a} > {emitExprRust b}"
  | .andBool a b => s!"{emitBoolRust a} && {emitBoolRust b}"
  | .orBool a b => s!"{emitBoolRust a} || {emitBoolRust b}"
  | .xorBool a b => s!"{emitBoolRust a} != {emitBoolRust b}"
  | e => emitBoolRust e

/-- Check whether an expression references any polynomial coefficient. -/
def usesCoeff : Expr .f64 → Bool
  | .var _ .f64 => false
  | .litF64 _ => false
  | .coeff _ => true
  | .addF64 a b => usesCoeff a || usesCoeff b
  | .mulF64 a b => usesCoeff a || usesCoeff b
  | .fmaF64 a b c => usesCoeff a || usesCoeff b || usesCoeff c
  | .foldSliceF64 _ _ _ init step => usesCoeff init || usesCoeff step

/-- Check whether an expression references variable `target`. -/
def usesVar (target : String) : Expr .f64 → Bool
  | .var name .f64 => name == target
  | .litF64 _ => false
  | .coeff _ => false
  | .addF64 a b => usesVar target a || usesVar target b
  | .mulF64 a b => usesVar target a || usesVar target b
  | .fmaF64 a b c => usesVar target a || usesVar target b || usesVar target c
  | .foldSliceF64 _ _ _ init step => usesVar target init || usesVar target step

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

/-- Generate the full `generated/kernels.rs` file (Phase 1 fixed-degree + Phase 2 loops & `sign_change`). -/
def generatePhase1Rust : String :=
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
    emitSignFn "sign_change_sign_bit_only_bug" signChangeSignBitOnlyBugIR
  ]
  header ++ String.intercalate "\n" fns

end MiniFiat
