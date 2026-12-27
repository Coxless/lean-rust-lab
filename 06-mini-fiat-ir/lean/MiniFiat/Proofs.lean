import MiniFiat.Semantics

/-!
# MiniFiat.Proofs

Kernel-checked, `sorry`-free algebraic equivalence proofs for Phase 1 IRs,
plus negative theorems confirming broken IRs fail the specification.
-/

namespace MiniFiat

/-- Horner fold step has the same `Int` semantics with or without FMA. -/
theorem evalInt_hornerStep (env : IntEnv) (cs : CoeffEnv) (useFma : Bool)
    (acc x : Expr .f64) (i : Nat) :
    evalInt env cs (hornerStep useFma acc x i) =
      evalInt env cs acc * evalInt env cs x + cs i := by
  cases useFma <;> simp [hornerStep, evalInt]

/-- Evaluating `buildHornerFold` is independent of the `useFma` flag in `Int`. -/
theorem evalInt_buildHornerFold_eq_foldl (env : IntEnv) (cs : CoeffEnv)
    (useFma : Bool) (x acc : Expr .f64) (idxs : List Nat) :
    evalInt env cs (buildHornerFold useFma x acc idxs) =
      idxs.foldl (fun a i => a * evalInt env cs x + cs i) (evalInt env cs acc) := by
  induction idxs generalizing acc with
  | nil => rfl
  | cons i is ih =>
    simp [buildHornerFold, ih, evalInt_hornerStep]

/-- FMA Horner IR and plain Horner IR are semantically equal for all degrees `n`. -/
theorem evalInt_polyHornerFmaIR_eq_polyHornerIR (env : IntEnv) (cs : CoeffEnv) (n : Nat) :
    evalInt env cs (polyHornerIR n true) = evalInt env cs (polyHornerIR n false) := by
  simp [polyHornerIR, evalInt_buildHornerFold_eq_foldl]

/-- Helper connecting `foldl` on a reversed list to `foldr` on the original list. -/
private theorem foldl_reverse_horner (cs : CoeffEnv) (x acc : Int) (idxs : List Nat) :
    idxs.reverse.foldl (fun a i => a * x + cs i) acc =
      idxs.foldr (fun i a => cs i + x * a) acc := by
  induction idxs generalizing acc with
  | nil => rfl
  | cons i is ih =>
    simp [List.reverse_cons, List.foldl_append, Int.mul_comm, Int.add_comm]

/-- Helper: `foldr` with initial accumulator `cs n` matches `foldr` on `idxs ++ [n]` with `0`. -/
private theorem foldr_horner_append_singleton (cs : CoeffEnv) (x : Int)
    (idxs : List Nat) (n : Nat) :
    idxs.foldr (fun i a => cs i + x * a) (cs n) =
      (idxs ++ [n]).foldr (fun i a => cs i + x * a) 0 := by
  rw [List.foldr_append]
  simp

/--
Main Phase 1 correctness theorem:
For every degree `n`, every variable environment `env`, and every coefficient function `cs`,
evaluating `polyHornerIR n useFma` equals the abstract Horner specification `polyHornerSpec`.
-/
theorem evalInt_polyHornerIR_eq_spec (env : IntEnv) (cs : CoeffEnv)
    (n : Nat) (useFma : Bool) :
    evalInt env cs (polyHornerIR n useFma) = polyHornerSpec n cs (env "x") := by
  unfold polyHornerIR polyHornerSpec polyHornerList
  rw [evalInt_buildHornerFold_eq_foldl]
  simp only [evalInt]
  rw [foldl_reverse_horner]
  rw [foldr_horner_append_singleton]
  rw [List.range_succ, List.foldr_map]

/-- Horner list specification agrees with the direct power-sum specification. -/
theorem polyHornerList_eq_polyDirectList (coeffs : List Int) (x : Int) :
    polyHornerList coeffs x = polyDirectList coeffs x := by
  induction coeffs with
  | nil => rfl
  | cons c cs ih =>
    simp [polyHornerList, polyDirectList, ← ih]

/-- Corollary: `polyHornerIR` equals the direct power-sum specification for all `n`. -/
theorem evalInt_polyHornerIR_eq_direct (env : IntEnv) (cs : CoeffEnv)
    (n : Nat) (useFma : Bool) :
    evalInt env cs (polyHornerIR n useFma) =
      polyDirectList ((List.range (n + 1)).map cs) (env "x") := by
  rw [evalInt_polyHornerIR_eq_spec, polyHornerSpec, polyHornerList_eq_polyDirectList]

-- ---------------------------------------------------------------------------
-- Negative tests (confirming broken IRs violate the specification)
-- ---------------------------------------------------------------------------

private def cubicCoeffs : CoeffEnv
  | 0 => 1
  | 1 => 2
  | 2 => 3
  | 3 => 4
  | _ => 0

private def cubicEnv : IntEnv := fun _ => 2

/-- Reversed-coefficient bug yields 26 instead of 49 on `[1, 2, 3, 4]` at `x = 2`. -/
theorem neg_reversed_coeffs_bug :
    evalInt cubicEnv cubicCoeffs (polyReversedBugIR 3) ≠
      evalInt cubicEnv cubicCoeffs (polyHornerIR 3 false) := by
  have hbug : evalInt cubicEnv cubicCoeffs (polyReversedBugIR 3) = 26 := by
    simp [polyReversedBugIR, buildHornerFold, hornerStep, evalInt, cubicEnv, cubicCoeffs,
      List.range, List.range.loop]
  have hok : evalInt cubicEnv cubicCoeffs (polyHornerIR 3 false) = 49 := by
    simp [polyHornerIR, buildHornerFold, hornerStep, evalInt, cubicEnv, cubicCoeffs,
      List.range, List.range.loop]
  rw [hbug, hok]
  decide

/-- Constant-term drop bug yields 0 instead of 42 on `[42]` at `x = 123`. -/
theorem neg_dropped_const_bug :
    evalInt (fun _ => 123) (fun _ => 42) polyDroppedConstBugIR ≠
      evalInt (fun _ => 123) (fun _ => 42) (polyHornerIR 0 false) := by
  have hbug : evalInt (fun _ => 123) (fun _ => 42) polyDroppedConstBugIR = 0 := by
    simp [polyDroppedConstBugIR, evalInt]
  have hok : evalInt (fun _ => 123) (fun _ => 42) (polyHornerIR 0 false) = 42 := by
    simp [polyHornerIR, buildHornerFold, evalInt, List.range, List.range.loop]
  rw [hbug, hok]
  decide

-- ---------------------------------------------------------------------------
-- Phase 2 proofs: arbitrary-degree loop `poly_eval` and `sign_change`
-- ---------------------------------------------------------------------------

/-- Arbitrary-degree FMA loop Horner equals plain loop Horner in `Int`. -/
theorem evalIntSlice_polyHornerLoopFma_eq_plain (env : IntEnv) (cs : CoeffEnv)
    (coeffs : List Int) :
    evalIntSlice env cs coeffs (polyHornerLoopIR true) =
      evalIntSlice env cs coeffs (polyHornerLoopIR false) := by
  simp [polyHornerLoopIR, evalIntSlice]

/-- Arbitrary-degree loop Horner equals `polyHornerList` for all coefficient lists (including `[]`). -/
theorem evalIntSlice_polyHornerLoop_eq_spec (env : IntEnv) (cs : CoeffEnv)
    (coeffs : List Int) (useFma : Bool) :
    evalIntSlice env cs coeffs (polyHornerLoopIR useFma) =
      polyHornerList coeffs (env "x") := by
  cases useFma <;>
    simp [polyHornerLoopIR, polyHornerList, evalIntSlice, Int.mul_comm, Int.add_comm]

/-- Arbitrary-degree loop Horner equals direct power-sum specification for all lists. -/
theorem evalIntSlice_polyHornerLoop_eq_direct (env : IntEnv) (cs : CoeffEnv)
    (coeffs : List Int) (useFma : Bool) :
    evalIntSlice env cs coeffs (polyHornerLoopIR useFma) =
      polyDirectList coeffs (env "x") := by
  rw [evalIntSlice_polyHornerLoop_eq_spec, polyHornerList_eq_polyDirectList]

/-- Loop Horner handles the empty polynomial (`[]`) cleanly as `0`. -/
theorem evalIntSlice_polyHornerLoop_empty (env : IntEnv) (cs : CoeffEnv) (useFma : Bool) :
    evalIntSlice env cs [] (polyHornerLoopIR useFma) = 0 := by
  rw [evalIntSlice_polyHornerLoop_eq_spec]
  rfl

/-- Loop negative test: forward iteration yields 26 instead of 49 on `[1, 2, 3, 4]` at `x = 2`. -/
theorem neg_reversed_loop_bug :
    evalIntSlice (fun _ => 2) (fun _ => 0) [1, 2, 3, 4] polyReversedLoopBugIR ≠
      evalIntSlice (fun _ => 2) (fun _ => 0) [1, 2, 3, 4] (polyHornerLoopIR false) := by
  have hbug :
      evalIntSlice (fun _ => 2) (fun _ => 0) [1, 2, 3, 4] polyReversedLoopBugIR = 26 := by
    simp [polyReversedLoopBugIR, evalIntSlice]
  have hok :
      evalIntSlice (fun _ => 2) (fun _ => 0) [1, 2, 3, 4] (polyHornerLoopIR false) = 49 := by
    simp [polyHornerLoopIR, evalIntSlice]
  rw [hbug, hok]
  decide

/-- `signChangeIR` agrees with `signChangeSpec` for all integers `u`, `v`. -/
theorem evalBool_signChangeIR_eq_spec (env : IntEnv) :
    evalBool env (fun _ => 0) [] signChangeIR = signChangeSpec (env "u") (env "v") := by
  simp [signChangeIR, signChangeSpec, evalBool, evalIntSlice]

/--
Note on `Int` vs IEEE 754 `f64` model limitation:
In exact `Int` arithmetic (no underflow), naive product `(u * v) < 0` agrees with `signChangeSpec`.
Real `f64` underflows (e.g. `±1e-200`, `±1e-300`, `±5e-324`) break this equivalence,
which is caught by `verify.py` (and in Phase 4 / `05-kani` on `Binary64` / `f64`).
-/
theorem evalBool_naiveProduct_eq_spec_on_int (env : IntEnv) :
    evalBool env (fun _ => 0) [] signChangeNaiveProductBugIR =
      signChangeSpec (env "u") (env "v") := by
  have hz : (if (0 : UInt64) == 0 then (0 : Int) else Int.ofNat (0 : UInt64).toNat) = 0 := rfl
  simp only [signChangeNaiveProductBugIR, signChangeSpec, evalBool, evalIntSlice, hz]
  rcases Int.lt_trichotomy (env "u") 0 with hu | hu | hu <;>
    rcases Int.lt_trichotomy (env "v") 0 with hv | hv | hv
  · have : ¬(env "u" * env "v" < 0) := Int.not_lt.mpr (Int.mul_nonneg_of_nonpos_of_nonpos (Int.le_of_lt hu) (Int.le_of_lt hv))
    simp [hu, hv, this]; omega
  · simp [hu, hv]
  · have : env "u" * env "v" < 0 := Int.mul_neg_of_neg_of_pos hu hv
    simp [hu, hv, this]
  · simp [hu, hv]
  · simp [hu, hv]
  · simp [hu, hv]
  · have : env "u" * env "v" < 0 := Int.mul_neg_of_pos_of_neg hu hv
    simp [hu, hv, this]
  · simp [hu, hv]
  · have : ¬(env "u" * env "v" < 0) := Int.not_lt.mpr (Int.mul_nonneg (Int.le_of_lt hu) (Int.le_of_lt hv))
    simp [hu, hv, this]; omega

-- ---------------------------------------------------------------------------
-- Phase 3 proofs: `sum_dot` (naive, 4-lane ILP, Neumaier compensated)
-- ---------------------------------------------------------------------------

/-- `sumNaiveIR` equals `sumSpec` for all integer lists. -/
theorem evalSumInt_sumNaive_eq_spec (xs : List Int) :
    evalSumInt xs sumNaiveIR = sumSpec xs := by
  simp [evalSumInt, sumNaiveIR, sumSpec, evalIntSlice]

/-- `foldl (· + ·)` with arbitrary initial accumulator shifts by that accumulator. -/
private theorem foldl_add_init (xs : List Int) (init : Int) :
    xs.foldl (· + ·) init = init + xs.foldl (· + ·) 0 := by
  induction xs generalizing init with
  | nil => simp
  | cons x xs ih =>
    simp only [List.foldl_cons]
    rw [ih (init + x), ih (0 + x)]
    omega

/-- Helper for 4-lane accumulator reduction over `Int`. -/
private theorem evalSumInt_lanes4_go_eq (rest : List Int) (a0 a1 a2 a3 : Int) :
    evalSumInt.goLanes4 (.litF64 0) (· + ·) rest a0 a1 a2 a3 =
      (a0 + a1) + (a2 + a3) + rest.foldl (· + ·) 0 := by
  unfold evalSumInt.goLanes4
  match rest with
  | x0 :: x1 :: x2 :: x3 :: tail =>
    dsimp only
    rw [evalSumInt_lanes4_go_eq tail (a0 + x0) (a1 + x1) (a2 + x2) (a3 + x3)]
    simp only [List.foldl_cons]
    rw [foldl_add_init tail ((((0 + x0) + x1) + x2) + x3)]
    omega
  | [] => simp [evalIntSlice]
  | [x0] => simp [evalIntSlice]
  | [x0, x1] => simp [evalIntSlice]
  | [x0, x1, x2] => simp [evalIntSlice]
termination_by rest.length

/-- 4-lane accumulator sum equals `sumSpec` for ALL list lengths (including remainder 0..3). -/
theorem evalSumInt_sumLanes4_eq_spec (xs : List Int) :
    evalSumInt xs sumLanes4IR = sumSpec xs := by
  simp only [evalSumInt, sumLanes4IR, sumSpec, evalIntSlice]
  have hfun : (fun acc x : Int =>
      (if ("acc" == "acc") = true then acc else if ("acc" == "x") = true then x else 0) +
      (if ("x" == "acc") = true then acc else if ("x" == "x") = true then x else 0)) =
      (· + ·) := by
    funext acc x; simp
  have hz : (if ((0 : UInt64) == 0) = true then (0 : Int) else Int.ofNat (UInt64.toNat 0)) = 0 := rfl
  rw [hfun, hz, evalSumInt_lanes4_go_eq]
  omega

/--
In exact `Int` arithmetic (no rounding error), the Neumaier compensation delta
always evaluates to `0`, so `neumaierStepInt` simplifies to `(s + x, c)`.
-/
private theorem neumaierStepInt_eq_exact (s c x : Int) :
    neumaierStepInt neumaierTExpr neumaierCDelta (s, c) x = (s + x, c) := by
  unfold neumaierStepInt neumaierTExpr neumaierCDelta
  simp only [evalIntSlice, evalIntSlice.evalBoolSlice]
  by_cases h : Int.ofNat s.natAbs ≥ Int.ofNat x.natAbs
  · simp; omega
  · simp; omega

/-- Folding `neumaierStepInt` over `xs` yields `(init + sum xs, c)` on `Int`. -/
private theorem foldl_neumaierStepInt_eq (xs : List Int) (s c : Int) :
    xs.foldl (neumaierStepInt neumaierTExpr neumaierCDelta) (s, c) =
      (xs.foldl (· + ·) s, c) := by
  induction xs generalizing s c with
  | nil => rfl
  | cons x xs ih =>
    simp only [List.foldl_cons, neumaierStepInt_eq_exact]
    exact ih (s + x) c

/-- Single-accumulator Neumaier sum equals `sumSpec` for all integer lists. -/
theorem evalSumInt_sumNeumaier_eq_spec (xs : List Int) :
    evalSumInt xs sumNeumaierIR = sumSpec xs := by
  simp only [evalSumInt, sumNeumaierIR, sumSpec]
  rw [foldl_neumaierStepInt_eq]
  omega

/-- Helper for 4-lane Neumaier reduction over `Int`. -/
private theorem evalSumInt_neumaierLanes4_go_eq (rest : List Int)
    (st0 st1 st2 st3 : Int × Int) :
    evalSumInt.goNeumaier4 neumaierTExpr neumaierCDelta rest st0 st1 st2 st3 =
      (st0.1 + st0.2) + (st1.1 + st1.2) + (st2.1 + st2.2) + (st3.1 + st3.2) +
        rest.foldl (· + ·) 0 := by
  unfold evalSumInt.goNeumaier4
  match rest with
  | x0 :: x1 :: x2 :: x3 :: tail =>
    dsimp only
    rcases st0 with ⟨s0, c0⟩
    rcases st1 with ⟨s1, c1⟩
    rcases st2 with ⟨s2, c2⟩
    rcases st3 with ⟨s3, c3⟩
    rw [neumaierStepInt_eq_exact, neumaierStepInt_eq_exact,
        neumaierStepInt_eq_exact, neumaierStepInt_eq_exact]
    rw [evalSumInt_neumaierLanes4_go_eq tail]
    simp only [List.foldl_cons]
    rw [foldl_add_init tail ((((0 + x0) + x1) + x2) + x3)]
    omega
  | [] | [_] | [_, _] | [_, _, _] =>
    simp only [List.foldl_cons, List.foldl_nil, neumaierStepInt_eq_exact]
    omega
termination_by rest.length

/-- 4-lane Neumaier sum equals `sumSpec` for ALL list lengths (including remainder 0..3). -/
theorem evalSumInt_sumNeumaierLanes4_eq_spec (xs : List Int) :
    evalSumInt xs sumNeumaierLanes4IR = sumSpec xs := by
  simp only [evalSumInt, sumNeumaierLanes4IR, sumSpec]
  rw [evalSumInt_neumaierLanes4_go_eq]
  omega

/--
Note on `Int` vs IEEE 754 `f64` model limitation:
In exact `Int` arithmetic, `sumNaiveIR`, `sumLanes4IR`, `sumNeumaierIR`, and
`sumNeumaierLanes4IR` are all extensionally equal. Catastrophic cancellation
(e.g. `[1.0, 1e100, 1.0, -1e100]`) only appears under finite-precision `Binary64` / `f64`,
which is verified in Phase 4 (`MiniFiat/FloatLibCheck.lean`) and `verify.py`.
-/
theorem evalSumInt_all_variants_eq (xs : List Int) :
    evalSumInt xs sumNaiveIR = evalSumInt xs sumLanes4IR ∧
    evalSumInt xs sumLanes4IR = evalSumInt xs sumNeumaierIR ∧
    evalSumInt xs sumNeumaierIR = evalSumInt xs sumNeumaierLanes4IR := by
  rw [evalSumInt_sumNaive_eq_spec, evalSumInt_sumLanes4_eq_spec,
      evalSumInt_sumNeumaier_eq_spec, evalSumInt_sumNeumaierLanes4_eq_spec]
  exact ⟨rfl, rfl, rfl⟩

end MiniFiat
