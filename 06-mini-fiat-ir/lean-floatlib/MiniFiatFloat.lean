import FloatLib
import MiniFiat.IR

/-!
# MiniFiatFloat

Phase 4: IEEE 754 `Binary64` semantics for the **exact same** `MiniFiat.Expr` and
`MiniFiat.SumIR` ASTs used by `MiniFiat.Proofs` (`Int` model) and `MiniFiat.CodegenRust`.

Unlike the `Int` model (where `signChangeNaiveProductBugIR` and `sumNaiveIR` appear
equal to the specifications because there is no underflow, `-0.0`, `NaN`, or rounding),
`FloatLib`'s `Binary64` semantics distinguishes every negative case directly inside
Lean's kernel via `float_decide` (zero `sorry`).
-/

open FloatLib.Floats
open MiniFiat

namespace MiniFiatFloat

abbrev FloatEnv := String → Binary64
abbrev FloatCoeffEnv := Nat → Binary64

/-- Interpret `Expr .f64` in IEEE 754 `Binary64` using `FloatLib`. -/
def evalFloat64 (env : FloatEnv) (cs : FloatCoeffEnv) (slice : List Binary64) :
    Expr .f64 → Binary64
  | .var name .f64 => env name
  | .litF64 bits => ExecFloat.Binary.ofBits64 bits
  | .coeff i => cs i
  | .addF64 a b => evalFloat64 env cs slice a + evalFloat64 env cs slice b
  | .subF64 a b => evalFloat64 env cs slice a - evalFloat64 env cs slice b
  | .mulF64 a b => evalFloat64 env cs slice a * evalFloat64 env cs slice b
  | .fmaF64 a b c =>
    ExecFloat.Binary.fma (evalFloat64 env cs slice a)
      (evalFloat64 env cs slice b) (evalFloat64 env cs slice c)
  | .absF64 a => ExecFloat.Binary.abs (evalFloat64 env cs slice a)
  | .ifF64 cond t e =>
    if evalBool64 env cs slice cond then evalFloat64 env cs slice t
    else evalFloat64 env cs slice e
  | .foldSliceF64 dir accName elemName init step =>
    let elems := match dir with | .rev => slice.reverse | .fwd => slice
    elems.foldl
      (fun acc c =>
        let env' : FloatEnv := fun k =>
          if k == accName then acc else if k == elemName then c else env k
        evalFloat64 env' cs slice step)
      (evalFloat64 env cs slice init)
where
  evalBool64 (env : FloatEnv) (cs : FloatCoeffEnv) (slice : List Binary64) :
      Expr .bool → Bool
    | .var _ .bool => false
    | .ltF64 a b => decide (evalFloat64 env cs slice a < evalFloat64 env cs slice b)
    | .gtF64 a b => decide (evalFloat64 env cs slice a > evalFloat64 env cs slice b)
    | .geF64 a b => decide (evalFloat64 env cs slice a ≥ evalFloat64 env cs slice b)
    | .isSignNeg a => ((ExecFloat.Binary.toBits64 (evalFloat64 env cs slice a)) >>> 63) == 1
    | .andBool a b => evalBool64 env cs slice a && evalBool64 env cs slice b
    | .orBool a b => evalBool64 env cs slice a || evalBool64 env cs slice b
    | .xorBool a b => evalBool64 env cs slice a != evalBool64 env cs slice b

/-- Interpret `Expr .bool` in IEEE 754 `Binary64` using `FloatLib`. -/
def evalFloatBool (env : FloatEnv) (expr : Expr .bool) : Bool :=
  evalFloat64.evalBool64 env (fun _ => 0.0) [] expr

/-- Single Neumaier step over `(sum, comp)` in IEEE 754 `Binary64`. -/
def neumaierStep64 (tExpr cDelta : Expr .f64) (state : Binary64 × Binary64) (x : Binary64) :
    Binary64 × Binary64 :=
  let (s, c) := state
  let envT : FloatEnv := fun k => if k == "s" then s else if k == "x" then x else 0.0
  let t := evalFloat64 envT (fun _ => 0.0) [] tExpr
  let envC : FloatEnv := fun k =>
    if k == "s" then s else if k == "x" then x else if k == "t" then t else 0.0
  let dc := evalFloat64 envC (fun _ => 0.0) [] cDelta
  (t, c + dc)

/-- Evaluate `SumIR` in IEEE 754 `Binary64`, matching the Rust chunking structure. -/
def evalSumFloat64 (xs : List Binary64) : SumIR → Binary64
  | .fold accName elemName init step =>
    let initVal := evalFloat64 (fun _ => 0.0) (fun _ => 0.0) [] init
    xs.foldl
      (fun acc x =>
        let env : FloatEnv := fun k => if k == accName then acc else if k == elemName then x else 0.0
        evalFloat64 env (fun _ => 0.0) [] step)
      initVal
  | .lanes4 init step =>
    let stepFn (acc x : Binary64) : Binary64 :=
      let env : FloatEnv := fun k => if k == "acc" then acc else if k == "x" then x else 0.0
      evalFloat64 env (fun _ => 0.0) [] step
    let rec goLanes4 (rest : List Binary64) (a0 a1 a2 a3 : Binary64) : Binary64 :=
      match rest with
      | x0 :: x1 :: x2 :: x3 :: tail =>
        goLanes4 tail (stepFn a0 x0) (stepFn a1 x1) (stepFn a2 x2) (stepFn a3 x3)
      | rem =>
        let tailSum := rem.foldl stepFn (evalFloat64 (fun _ => 0.0) (fun _ => 0.0) [] init)
        (a0 + a1) + (a2 + a3) + tailSum
    let z := evalFloat64 (fun _ => 0.0) (fun _ => 0.0) [] init
    goLanes4 xs z z z z
  | .neumaier 4 tExpr cDelta =>
    let rec goNeumaier4 (rest : List Binary64)
        (st0 st1 st2 st3 : Binary64 × Binary64) : Binary64 :=
      match rest with
      | x0 :: x1 :: x2 :: x3 :: tail =>
        goNeumaier4 tail
          (neumaierStep64 tExpr cDelta st0 x0)
          (neumaierStep64 tExpr cDelta st1 x1)
          (neumaierStep64 tExpr cDelta st2 x2)
          (neumaierStep64 tExpr cDelta st3 x3)
      | rem =>
        let merged :=
          [st0.1, st0.2, st1.1, st1.2, st2.1, st2.2, st3.1, st3.2].foldl
            (neumaierStep64 tExpr cDelta) (0.0, 0.0)
        let (s, c) := rem.foldl (neumaierStep64 tExpr cDelta) merged
        s + c
    goNeumaier4 xs (0.0, 0.0) (0.0, 0.0) (0.0, 0.0) (0.0, 0.0)
  | .neumaier _ tExpr cDelta =>
    let (s, c) := xs.foldl (neumaierStep64 tExpr cDelta) (0.0, 0.0)
    s + c

-- ---------------------------------------------------------------------------
-- 1. `sign_change` IR checked on IEEE 754 `Binary64`
-- ---------------------------------------------------------------------------

private def mkUV (u v : Binary64) : FloatEnv :=
  fun k => if k == "u" then u else if k == "v" then v else 0.0

def posZero : Binary64 := 0.0
def negZero : Binary64 := ExecFloat.Binary.ofBits64 0x8000000000000000
def neg1e200 : Binary64 := ExecFloat.Binary.ofBits64 0x9664970f6f0d88f7
def pos1e200 : Binary64 := ExecFloat.Binary.ofBits64 0x1664970f6f0d88f7
def pos1e300 : Binary64 := ExecFloat.Binary.ofBits64 0x01b7e766b02a2e8c
def neg1e300 : Binary64 := ExecFloat.Binary.ofBits64 0x81b7e766b02a2e8c
def posSubnormalMin : Binary64 := ExecFloat.Binary.ofBits64 0x0000000000000001
def negSubnormalMin : Binary64 := ExecFloat.Binary.ofBits64 0x8000000000000001
def posInf : Binary64 := ExecFloat.Binary.ofBits64 0x7ff0000000000000
def negInf : Binary64 := ExecFloat.Binary.ofBits64 0xfff0000000000000
def qNaN : Binary64 := ExecFloat.Binary.ofBits64 0x7ff8000000000000

theorem sc_ir_neg_pos : evalFloatBool (mkUV (-1.0) 2.0) signChangeIR = true := by float_decide
theorem sc_ir_neg_zero_pos : evalFloatBool (mkUV negZero 1.0) signChangeIR = false := by float_decide
theorem sc_ir_neg_zero_zero : evalFloatBool (mkUV negZero posZero) signChangeIR = false := by float_decide
theorem sc_ir_underflow_1e200 : evalFloatBool (mkUV neg1e200 pos1e200) signChangeIR = true := by float_decide
theorem sc_ir_underflow_1e300 : evalFloatBool (mkUV pos1e300 neg1e300) signChangeIR = true := by float_decide
theorem sc_ir_subnormal : evalFloatBool (mkUV negSubnormalMin posSubnormalMin) signChangeIR = true := by float_decide
theorem sc_ir_pos_inf_neg : evalFloatBool (mkUV posInf (-1.0)) signChangeIR = true := by float_decide
theorem sc_ir_neg_inf_pos_inf : evalFloatBool (mkUV negInf posInf) signChangeIR = true := by float_decide
theorem sc_ir_nan_left : evalFloatBool (mkUV qNaN 1.0) signChangeIR = false := by float_decide
theorem sc_ir_nan_right : evalFloatBool (mkUV (-1.0) qNaN) signChangeIR = false := by float_decide

-- Negative proofs (distinguished on Binary64, unlike exact `Int`!)
theorem sc_naive_ir_underflow_1e200_bug :
    evalFloatBool (mkUV neg1e200 pos1e200) signChangeNaiveProductBugIR = false := by float_decide
theorem sc_naive_ir_underflow_1e300_bug :
    evalFloatBool (mkUV pos1e300 neg1e300) signChangeNaiveProductBugIR = false := by float_decide
theorem sc_naive_ir_subnormal_bug :
    evalFloatBool (mkUV negSubnormalMin posSubnormalMin) signChangeNaiveProductBugIR = false := by float_decide
theorem sc_signbit_ir_neg_zero_bug :
    evalFloatBool (mkUV negZero 1.0) signChangeSignBitOnlyBugIR = true := by float_decide
theorem sc_signbit_ir_nan_right_bug :
    evalFloatBool (mkUV (-1.0) qNaN) signChangeSignBitOnlyBugIR = true := by float_decide

-- ---------------------------------------------------------------------------
-- 2. `poly_eval` IR checked on IEEE 754 `Binary64`
-- ---------------------------------------------------------------------------

private def cubicCs : FloatCoeffEnv
  | 0 => 1.0 | 1 => 2.0 | 2 => 3.0 | 3 => 4.0 | _ => 0.0

theorem poly_ir_cubic_horner :
    evalFloat64 (fun _ => 2.0) cubicCs [] (polyHornerIR 3 false) = 49.0 := by float_decide
theorem poly_ir_cubic_horner_fma :
    evalFloat64 (fun _ => 2.0) cubicCs [] (polyHornerIR 3 true) = 49.0 := by float_decide
theorem poly_ir_cubic_loop :
    evalFloat64 (fun _ => 2.0) cubicCs [1.0, 2.0, 3.0, 4.0] (polyHornerLoopIR false) = 49.0 := by float_decide
theorem poly_ir_cubic_loop_fma :
    evalFloat64 (fun _ => 2.0) cubicCs [1.0, 2.0, 3.0, 4.0] (polyHornerLoopIR true) = 49.0 := by float_decide

-- Negative proofs
theorem poly_ir_cubic_reversed_bug :
    evalFloat64 (fun _ => 2.0) cubicCs [] (polyReversedBugIR 3) = 26.0 := by float_decide
theorem poly_ir_cubic_reversed_loop_bug :
    evalFloat64 (fun _ => 2.0) cubicCs [1.0, 2.0, 3.0, 4.0] polyReversedLoopBugIR = 26.0 := by float_decide
theorem poly_ir_dropped_const_bug :
    evalFloat64 (fun _ => 123.0) (fun _ => 42.0) [] polyDroppedConstBugIR = 0.0 := by float_decide

-- ---------------------------------------------------------------------------
-- 3. `sum_dot` IR checked on IEEE 754 `Binary64` (catastrophic cancellation!)
-- ---------------------------------------------------------------------------

def big1e100 : Binary64 := 1.0e100
def negBig1e100 : Binary64 := -1.0e100
def big1e16 : Binary64 := 1.0e16
def negBig1e16 : Binary64 := -1.0e16

-- Negative proof: naive summation loses both 1.0 terms and returns 0.0!
theorem sum_naive_ir_cancellation_bug :
    evalSumFloat64 [1.0, big1e100, 1.0, negBig1e100] sumNaiveIR = 0.0 := by float_decide
theorem sum_naive_ir_mixed_bug :
    evalSumFloat64 [big1e16, 1.0, 1.0, 1.0, 1.0, negBig1e16] sumNaiveIR = 0.0 := by float_decide

-- Positive proofs: Neumaier recovers exact 2.0 and 4.0 in Lean's kernel!
theorem sum_neumaier_ir_cancellation_exact :
    evalSumFloat64 [1.0, big1e100, 1.0, negBig1e100] sumNeumaierIR = 2.0 := by float_decide
theorem sum_neumaier_lanes4_ir_cancellation_exact :
    evalSumFloat64 [1.0, big1e100, 1.0, negBig1e100] sumNeumaierLanes4IR = 2.0 := by float_decide
theorem sum_neumaier_ir_mixed_exact :
    evalSumFloat64 [big1e16, 1.0, 1.0, 1.0, 1.0, negBig1e16] sumNeumaierIR = 4.0 := by float_decide
theorem sum_neumaier_lanes4_ir_mixed_exact :
    evalSumFloat64 [big1e16, 1.0, 1.0, 1.0, 1.0, negBig1e16] sumNeumaierLanes4IR = 4.0 := by float_decide

-- Universal IEEE 754 specification theorem from FloatLib (all Binary64 values)
theorem evalFloat64_add_eq_spec (env : FloatEnv) (cs : FloatCoeffEnv)
    (slice : List Binary64) (a b : Expr .f64) :
    evalFloat64 env cs slice (.addF64 a b) =
      ExecFloat.Spec.add (evalFloat64 env cs slice a) (evalFloat64 env cs slice b) := by
  rw [evalFloat64]
  exact ExecFloat.Proof.add_eq_spec _ _

end MiniFiatFloat
