/-!
Pure Lean 4 specs, exact dyadic arithmetic (for zero-loss `f64` oracle checks),
and algebraic correctness theorems (no `sorry`, no external dependencies).
-/

namespace Oracle

/-- Exact dyadic rational `m * 2^e`. -/
structure Dyadic where
  mant : Int
  exp : Int
  deriving Repr, DecidableEq

namespace Dyadic

def zero : Dyadic := ⟨0, 0⟩

def add (a b : Dyadic) : Dyadic :=
  if a.exp <= b.exp then
    let shift := (b.exp - a.exp).toNat
    ⟨a.mant + b.mant * (2 ^ shift : Int), a.exp⟩
  else
    let shift := (a.exp - b.exp).toNat
    ⟨a.mant * (2 ^ shift : Int) + b.mant, b.exp⟩

def sub (a b : Dyadic) : Dyadic :=
  add a ⟨-b.mant, b.exp⟩

def mul (a b : Dyadic) : Dyadic :=
  ⟨a.mant * b.mant, a.exp + b.exp⟩

def abs (a : Dyadic) : Dyadic :=
  ⟨a.mant.natAbs, a.exp⟩

/-- Exact comparison `a <= b`. -/
def le (a b : Dyadic) : Bool :=
  if a.exp <= b.exp then
    let shift := (b.exp - a.exp).toNat
    decide (a.mant <= b.mant * (2 ^ shift : Int))
  else
    let shift := (a.exp - b.exp).toNat
    decide (a.mant * (2 ^ shift : Int) <= b.mant)

/-- Exact comparison `a < b`. -/
def lt (a b : Dyadic) : Bool :=
  if a.exp <= b.exp then
    let shift := (b.exp - a.exp).toNat
    decide (a.mant < b.mant * (2 ^ shift : Int))
  else
    let shift := (a.exp - b.exp).toNat
    decide (a.mant * (2 ^ shift : Int) < b.mant)

/-- Exact value of an IEEE 754 `binary64` bit pattern, or `none` for NaN/Inf. -/
def ofF64Bits (bits : UInt64) : Option Dyadic :=
  let sign := (bits >>> 63) != 0
  let expBits := ((bits >>> 52) &&& 0x7ff).toNat
  let frac := bits &&& 0x000fffffffffffff
  if expBits == 0x7ff then
    none
  else if expBits == 0 then
    if frac == 0 then
      some zero
    else
      let m : Int := frac.toNat
      let signed := if sign then -m else m
      some ⟨signed, -1074⟩
  else
    let m : Int := ((1 : UInt64) <<< 52 ||| frac).toNat
    let signed := if sign then -m else m
    let e : Int := (expBits : Int) - 1023 - 52
    some ⟨signed, e⟩

def sumList (xs : List Dyadic) : Dyadic :=
  xs.foldl add zero

def dotList (xs ys : List Dyadic) : Dyadic :=
  (xs.zip ys).foldl (fun acc (x, y) => add acc (mul x y)) zero

/-- Exact Horner evaluation over dyadic rationals. -/
def polyHorner (coeffs : List Dyadic) (x : Dyadic) : Dyadic :=
  coeffs.reverse.foldl (fun acc c => add (mul acc x) c) zero

end Dyadic

-- ---------------------------------------------------------------------------
-- 1. sign_change spec & proofs
-- ---------------------------------------------------------------------------

/-- Exact IEEE 754 `sign_change` predicate directly on `Float` (handles `-0.0`, `±Inf`, `NaN`). -/
def signChangeFloat (u v : Float) : Bool :=
  (u < 0.0 && v > 0.0) || (u > 0.0 && v < 0.0)

/-- Exact integer-level sign change model used for kernel-checked algebraic proofs. -/
def signChangeInt (u v : Int) : Bool :=
  decide ((u < 0 ∧ v > 0) ∨ (u > 0 ∧ v < 0))

theorem signChangeInt_symm (u v : Int) :
    signChangeInt u v = signChangeInt v u := by
  simp only [signChangeInt]
  apply decide_eq_decide.mpr
  omega

theorem signChangeInt_irrefl (u : Int) :
    signChangeInt u u = false := by
  simp only [signChangeInt]
  apply decide_eq_false
  omega

theorem signChangeInt_zero_left (v : Int) :
    signChangeInt 0 v = false := by
  simp only [signChangeInt]
  apply decide_eq_false
  omega

theorem signChangeInt_zero_right (u : Int) :
    signChangeInt u 0 = false := by
  simp only [signChangeInt]
  apply decide_eq_false
  omega

theorem signChangeInt_neg_both (u v : Int) :
    signChangeInt (-u) (-v) = signChangeInt u v := by
  simp only [signChangeInt]
  apply decide_eq_decide.mpr
  omega

theorem signChangeInt_iff_mul_neg (u v : Int) :
    signChangeInt u v = true ↔ u * v < 0 := by
  simp only [signChangeInt, decide_eq_true_eq]
  constructor
  · intro h
    rcases h with ⟨hu, hv⟩ | ⟨hu, hv⟩
    · exact Int.mul_neg_of_neg_of_pos hu hv
    · exact Int.mul_neg_of_pos_of_neg hu hv
  · intro h
    rcases (by omega : u < 0 ∨ 0 ≤ u) with hu | hu
    · left
      refine ⟨hu, ?_⟩
      rcases (by omega : 0 < v ∨ v ≤ 0) with hv | hv
      · exact hv
      · have : 0 ≤ u * v := Int.mul_nonneg_of_nonpos_of_nonpos (Int.le_of_lt hu) hv
        omega
    · right
      rcases (by omega : 0 < u ∨ u = 0) with hu_pos | hu0
      · refine ⟨hu_pos, ?_⟩
        rcases (by omega : v < 0 ∨ 0 ≤ v) with hv | hv
        · exact hv
        · have : 0 ≤ u * v := Int.mul_nonneg hu hv
          omega
      · subst hu0
        simp at h

-- ---------------------------------------------------------------------------
-- 2. bisect bracket invariant proof (over Int/exact model)
-- ---------------------------------------------------------------------------

/-- Bracket invariant: endpoints have opposite strict signs. -/
def isBracket (fa fb : Int) : Prop :=
  signChangeInt fa fb = true

/-- If `fa` and `fb` form a bracket and `fm ≠ 0`, then either `(fa, fm)` or `(fm, fb)` forms a bracket. -/
theorem bisect_step_preserves_bracket (fa fb fm : Int)
    (hb : isBracket fa fb) (hfm : fm ≠ 0) :
    isBracket fa fm ∨ isBracket fm fb := by
  simp only [isBracket, signChangeInt, decide_eq_true_eq] at hb ⊢
  omega

/-- Exact width halving identity on integers (scaled by 2): `2 * (m - a) = b - a` when `2 * m = a + b`. -/
theorem midpoint_halves_width (a b m : Int) (hm : 2 * m = a + b) :
    (m - a) * 2 = b - a ∧ (b - m) * 2 = b - a := by
  omega

-- ---------------------------------------------------------------------------
-- 3. poly_eval algebraic equivalence (Horner vs direct sum over Int)
-- ---------------------------------------------------------------------------

/-- Direct polynomial evaluation: `c0 + c1*x + c2*x^2 + ...`. -/
def polyDirect (coeffs : List Int) (x : Int) : Int :=
  match coeffs with
  | [] => 0
  | c :: cs => c + x * polyDirect cs x

/-- Recursive Horner evaluation matching `polyDirect`. -/
def polyHornerRec (coeffs : List Int) (x : Int) : Int :=
  match coeffs with
  | [] => 0
  | c :: cs => c + x * polyHornerRec cs x

/-- Pairwise Estrin step over a coefficient list. -/
def estrinPair (coeffs : List Int) (x : Int) : List Int :=
  match coeffs with
  | [] => []
  | [a] => [a]
  | a :: b :: rest => (a + x * b) :: estrinPair rest x

theorem polyDirect_estrinPair (coeffs : List Int) (x : Int) :
    polyDirect (estrinPair coeffs x) (x * x) = polyDirect coeffs x := by
  fun_induction estrinPair coeffs x with
  | case1 => simp [polyDirect]
  | case2 a => simp [polyDirect]
  | case3 a b rest ih =>
    simp only [polyDirect, ih]
    rw [Int.mul_add, Int.mul_assoc]
    omega

/-- Iterative Horner fold (`reverse.foldl`) equals `polyDirect`. -/
def polyHornerFold (coeffs : List Int) (x : Int) : Int :=
  coeffs.reverse.foldl (fun acc c => acc * x + c) 0

private theorem foldl_horner_append (xs : List Int) (x acc : Int) :
    xs.foldl (fun a c => a * x + c) acc =
      acc * (x ^ xs.length) + xs.foldl (fun a c => a * x + c) 0 := by
  induction xs generalizing acc with
  | nil => simp
  | cons c cs ih =>
    simp only [List.foldl_cons, List.length_cons]
    rw [ih (acc * x + c), ih (0 * x + c)]
    rw [Int.zero_mul, Int.zero_add, Int.add_mul, Int.mul_assoc, ← Int.pow_succ']
    omega

theorem polyHornerFold_eq_polyDirect (coeffs : List Int) (x : Int) :
    polyHornerFold coeffs x = polyDirect coeffs x := by
  unfold polyHornerFold
  induction coeffs with
  | nil => simp [polyDirect]
  | cons c cs ih =>
    simp only [List.reverse_cons, List.foldl_append, List.foldl_cons, List.foldl_nil, polyDirect]
    rw [ih, Int.mul_comm]
    omega

-- ---------------------------------------------------------------------------
-- 4. sum_dot reordering equivalence (over Int)
-- ---------------------------------------------------------------------------

def sumInt (xs : List Int) : Int :=
  xs.foldl (· + ·) 0

private theorem sumInt_foldl_shift (xs : List Int) (acc : Int) :
    xs.foldl (· + ·) acc = acc + xs.foldl (· + ·) 0 := by
  induction xs generalizing acc with
  | nil => simp
  | cons x xs ih =>
    simp only [List.foldl_cons, Int.zero_add]
    rw [ih (acc + x), ih x]
    omega

theorem sumInt_cons (x : Int) (xs : List Int) :
    sumInt (x :: xs) = x + sumInt xs := by
  unfold sumInt
  simp only [List.foldl_cons, Int.zero_add]
  exact sumInt_foldl_shift xs x

theorem sumInt_append (xs ys : List Int) :
    sumInt (xs ++ ys) = sumInt xs + sumInt ys := by
  induction xs with
  | nil => simp [sumInt]
  | cons x xs ih =>
    rw [List.cons_append, sumInt_cons, ih, sumInt_cons]
    omega

/-- 4-lane accumulator sum equals naive left-to-right sum (reordering invariance). -/
def sumLanes4Int (xs : List Int) : Int :=
  let rec go (a0 a1 a2 a3 : Int) : List Int → Int
    | x0 :: x1 :: x2 :: x3 :: rest => go (a0 + x0) (a1 + x1) (a2 + x2) (a3 + x3) rest
    | rest => (a0 + a1) + (a2 + a3) + sumInt rest
  go 0 0 0 0 xs

private theorem sumLanes4Int_go_eq (a0 a1 a2 a3 : Int) (xs : List Int) :
    sumLanes4Int.go a0 a1 a2 a3 xs = (a0 + a1) + (a2 + a3) + sumInt xs := by
  fun_induction sumLanes4Int.go a0 a1 a2 a3 xs with
  | case1 a0 a1 a2 a3 x0 x1 x2 x3 rest ih =>
    simp only [ih, sumInt_cons]
    omega
  | case2 a0 a1 a2 a3 rest =>
    simp only []

theorem sumLanes4Int_eq_sumInt (xs : List Int) :
    sumLanes4Int xs = sumInt xs := by
  unfold sumLanes4Int
  rw [sumLanes4Int_go_eq]
  omega

end Oracle
