import FloatLib

open FloatLib.Floats

namespace FloatLibLab

-- ---------------------------------------------------------------------------
-- 1. sign_change on IEEE 754 Binary64 (kernel-checked via `float_decide`)
-- ---------------------------------------------------------------------------

/-- IEEE 754 Binary64 strict sign change (matches Rust `sign_change`). -/
def signChange64 (u v : Binary64) : Bool :=
  (u < 0.0 && v > 0.0) || (u > 0.0 && v < 0.0)

/-- Broken naive product implementation (underflows to +0.0 or -0.0). -/
def signChangeNaive64 (u v : Binary64) : Bool :=
  (u * v) < 0.0

-- Exact IEEE 754 bit encodings from common/vectors/sign_change.json
def negOne : Binary64 := -1.0
def posOne : Binary64 := 1.0
def posTwo : Binary64 := 2.0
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

-- Positive proofs (checked directly inside Lean's kernel, NO sorry)
theorem sc_neg_pos : signChange64 negOne posTwo = true := by float_decide
theorem sc_pos_pos : signChange64 posOne posTwo = false := by float_decide
theorem sc_neg_zero_pos : signChange64 negZero posOne = false := by float_decide
theorem sc_neg_zero_neg : signChange64 negZero negOne = false := by float_decide
theorem sc_neg_zero_pos_zero : signChange64 negZero posZero = false := by float_decide
theorem sc_underflow_1e200 : signChange64 neg1e200 pos1e200 = true := by float_decide
theorem sc_underflow_1e300 : signChange64 pos1e300 neg1e300 = true := by float_decide
theorem sc_subnormal : signChange64 negSubnormalMin posSubnormalMin = true := by float_decide
theorem sc_pos_inf_neg : signChange64 posInf negOne = true := by float_decide
theorem sc_neg_inf_pos_inf : signChange64 negInf posInf = true := by float_decide
theorem sc_neg_inf_neg : signChange64 negInf negOne = false := by float_decide
theorem sc_nan_left : signChange64 qNaN posOne = false := by float_decide
theorem sc_nan_right : signChange64 negOne qNaN = false := by float_decide

-- Negative proof: naive product genuinely underflows to +/-0.0 and returns `false`!
theorem sc_naive_underflow_1e200_bug :
    signChangeNaive64 neg1e200 pos1e200 = false := by float_decide
theorem sc_naive_underflow_1e300_bug :
    signChangeNaive64 pos1e300 neg1e300 = false := by float_decide
theorem sc_naive_subnormal_bug :
    signChangeNaive64 negSubnormalMin posSubnormalMin = false := by float_decide

-- ---------------------------------------------------------------------------
-- 2. poly_eval on Binary64 (Horner vs Estrin, kernel-checked)
-- ---------------------------------------------------------------------------

def polyHorner64 (coeffs : List Binary64) (x : Binary64) : Binary64 :=
  coeffs.reverse.foldl (fun acc c => acc * x + c) 0.0

def polyHornerFma64 (coeffs : List Binary64) (x : Binary64) : Binary64 :=
  coeffs.reverse.foldl (fun acc c => ExecFloat.Binary.fma acc x c) 0.0

theorem poly_cubic_horner :
    polyHorner64 [1.0, 2.0, 3.0, 4.0] 2.0 = 49.0 := by float_decide

theorem poly_cubic_horner_fma :
    polyHornerFma64 [1.0, 2.0, 3.0, 4.0] 2.0 = 49.0 := by float_decide

-- Negative test: reversed coefficients yield 26.0, not 49.0
theorem poly_cubic_reversed_bug :
    polyHorner64 [4.0, 3.0, 2.0, 1.0] 2.0 = 26.0 := by float_decide

-- ---------------------------------------------------------------------------
-- 3. sum_dot on Binary64 (naive cancellation vs Neumaier compensation)
-- ---------------------------------------------------------------------------

def sumNaive64 (xs : List Binary64) : Binary64 :=
  xs.foldl (fun acc x => acc + x) 0.0

def neumaierStep (state : Binary64 × Binary64) (x : Binary64) : Binary64 × Binary64 :=
  let (sum, c) := state
  let t := sum + x
  let c' :=
    if ExecFloat.Binary.abs sum >= ExecFloat.Binary.abs x then
      c + ((sum - t) + x)
    else
      c + ((x - t) + sum)
  (t, c')

def sumNeumaier64 (xs : List Binary64) : Binary64 :=
  let (sum, c) := xs.foldl neumaierStep (0.0, 0.0)
  sum + c

def big1e100 : Binary64 := 1.0e100
def negBig1e100 : Binary64 := -1.0e100

-- Negative proof: naive summation loses both 1.0 terms and returns 0.0!
theorem sum_naive_cancellation_bug :
    sumNaive64 [1.0, big1e100, 1.0, negBig1e100] = 0.0 := by float_decide

-- Positive proof: Neumaier compensated summation recovers exact 2.0 in Lean's kernel!
theorem sum_neumaier_cancellation_exact :
    sumNeumaier64 [1.0, big1e100, 1.0, negBig1e100] = 2.0 := by float_decide

-- General specification theorem from FloatLib (holds for ALL Binary64 values!)
theorem add64_eq_ieee_spec (a b : Binary64) :
    a + b = ExecFloat.Spec.add a b :=
  ExecFloat.Proof.add_eq_spec a b

end FloatLibLab
