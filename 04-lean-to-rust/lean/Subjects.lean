/-!
Subjects written in Lean 4 for testing existing Lean 4 -> Rust codegen (`leanfran v0.29.0`).
-/

namespace Subjects

/-- Integer control subject: verifies that `leanfran` works cleanly on integer logic. -/
def signChangeInt64 (u v : Int64) : Bool :=
  (u < 0 && v > 0) || (u > 0 && v < 0)

/-- `f64` subject: strict sign change on IEEE 754 `Float`. -/
def signChange (u v : Float) : Bool :=
  (u < 0.0 && v > 0.0) || (u > 0.0 && v < 0.0)

/-- `poly_eval` (Horner) on `Array Float`. -/
def polyHorner (coeffs : Array Float) (x : Float) : Float :=
  coeffs.foldr (fun c acc => acc * x + c) 0.0

/-- `sum_dot` (naive sum) on `Array Float`. -/
def sumNaive (xs : Array Float) : Float :=
  xs.foldl (fun acc x => acc + x) 0.0

/-- `sum_dot` (Neumaier compensated sum) on `Array Float`. -/
def sumNeumaier (xs : Array Float) : Float :=
  let (sum, c) := xs.foldl (fun (s, c) x =>
    let t := s + x
    let c' := if s.abs >= x.abs then c + ((s - t) + x) else c + ((x - t) + s)
    (t, c')
  ) (0.0, 0.0)
  sum + c

end Subjects
