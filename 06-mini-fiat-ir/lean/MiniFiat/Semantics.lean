import MiniFiat.IR

/-!
# MiniFiat.Semantics

Phase 1 abstract mathematical semantics (`Int` model) for `Expr .f64`.
Used to prove algebraic equivalence of IR constructions without `sorry`.
Phase 4 will replace/complement this with `FloatLib`'s `Binary64` semantics.
-/

namespace MiniFiat

/-- Environment mapping scalar variable names to abstract integer values. -/
abbrev IntEnv := String → Int

/-- Environment mapping coefficient index `i` to `coeffs[i]`. -/
abbrev CoeffEnv := Nat → Int

/--
Interpret an `Expr .f64` in the exact integer ring.
Note: `litF64 0` maps to `0`; arbitrary IEEE 754 bit decoding is deferred
to Phase 4 (`FloatLib.Floats.ExecFloat.Binary.ofBits64`).
-/
def evalInt (env : IntEnv) (cs : CoeffEnv) : Expr .f64 → Int
  | .var name .f64 => env name
  | .litF64 bits => if bits == 0 then 0 else Int.ofNat bits.toNat
  | .coeff i => cs i
  | .addF64 a b => evalInt env cs a + evalInt env cs b
  | .subF64 a b => evalInt env cs a - evalInt env cs b
  | .mulF64 a b => evalInt env cs a * evalInt env cs b
  | .fmaF64 a b c => evalInt env cs a * evalInt env cs b + evalInt env cs c
  | .absF64 a => Int.ofNat (evalInt env cs a).natAbs
  | .ifF64 _ t _ => evalInt env cs t
  | .foldSliceF64 _ _ _ init _ => evalInt env cs init

/--
Interpret an `Expr .f64` with an explicit slice environment (Phase 2/3).
Supports `foldSliceF64` reductions over arbitrary-length coefficient lists.
-/
def evalIntSlice (env : IntEnv) (cs : CoeffEnv) (slice : List Int) : Expr .f64 → Int
  | .var name .f64 => env name
  | .litF64 bits => if bits == 0 then 0 else Int.ofNat bits.toNat
  | .coeff i => cs i
  | .addF64 a b => evalIntSlice env cs slice a + evalIntSlice env cs slice b
  | .subF64 a b => evalIntSlice env cs slice a - evalIntSlice env cs slice b
  | .mulF64 a b => evalIntSlice env cs slice a * evalIntSlice env cs slice b
  | .fmaF64 a b c =>
    evalIntSlice env cs slice a * evalIntSlice env cs slice b + evalIntSlice env cs slice c
  | .absF64 a => Int.ofNat (evalIntSlice env cs slice a).natAbs
  | .ifF64 cond t e =>
    if evalBoolSlice env cs slice cond then evalIntSlice env cs slice t
    else evalIntSlice env cs slice e
  | .foldSliceF64 dir accName elemName init step =>
    let elems := match dir with | .rev => slice.reverse | .fwd => slice
    elems.foldl
      (fun acc c =>
        let env' : IntEnv := fun k =>
          if k == accName then acc else if k == elemName then c else env k
        evalIntSlice env' cs slice step)
      (evalIntSlice env cs slice init)
where
  evalBoolSlice (env : IntEnv) (cs : CoeffEnv) (slice : List Int) : Expr .bool → Bool
    | .var _ .bool => false
    | .ltF64 a b => decide (evalIntSlice env cs slice a < evalIntSlice env cs slice b)
    | .gtF64 a b => decide (evalIntSlice env cs slice a > evalIntSlice env cs slice b)
    | .geF64 a b => decide (evalIntSlice env cs slice a ≥ evalIntSlice env cs slice b)
    | .isSignNeg a => decide (evalIntSlice env cs slice a < 0)
    | .andBool a b => evalBoolSlice env cs slice a && evalBoolSlice env cs slice b
    | .orBool a b => evalBoolSlice env cs slice a || evalBoolSlice env cs slice b
    | .xorBool a b => evalBoolSlice env cs slice a != evalBoolSlice env cs slice b

/-- Interpret an `Expr .bool` in the exact integer model (Phase 2/3). -/
def evalBool (env : IntEnv) (cs : CoeffEnv := fun _ => 0) (slice : List Int := []) :
    Expr .bool → Bool
  | .var _ .bool => false
  | .ltF64 a b => decide (evalIntSlice env cs slice a < evalIntSlice env cs slice b)
  | .gtF64 a b => decide (evalIntSlice env cs slice a > evalIntSlice env cs slice b)
  | .geF64 a b => decide (evalIntSlice env cs slice a ≥ evalIntSlice env cs slice b)
  | .isSignNeg a => decide (evalIntSlice env cs slice a < 0)
  | .andBool a b => evalBool env cs slice a && evalBool env cs slice b
  | .orBool a b => evalBool env cs slice a || evalBool env cs slice b
  | .xorBool a b => evalBool env cs slice a != evalBool env cs slice b

/-- Abstract mathematical specification of strict sign change on `Int`. -/
def signChangeSpec (u v : Int) : Bool :=
  (u < 0 && v > 0) || (u > 0 && v < 0)

/-- Standard Horner fold specification over a list of coefficients (ascending order). -/
def polyHornerList (coeffs : List Int) (x : Int) : Int :=
  coeffs.foldr (fun c acc => c + x * acc) 0

/-- Direct power-sum specification: `∑ i, coeffs[i] * x^i`. -/
def polyDirectList (coeffs : List Int) (x : Int) : Int :=
  match coeffs with
  | [] => 0
  | c :: cs => c + x * polyDirectList cs x

/-- Horner specification over indexed coefficient function `cs` for degree `n`. -/
def polyHornerSpec (n : Nat) (cs : CoeffEnv) (x : Int) : Int :=
  polyHornerList ((List.range (n + 1)).map cs) x

-- ---------------------------------------------------------------------------
-- Phase 3 semantics: `sum_dot` (exact `Int` model)
-- ---------------------------------------------------------------------------

/-- Exact integer sum specification over a list. -/
def sumSpec (xs : List Int) : Int :=
  xs.foldl (· + ·) 0

/-- Single Neumaier step over `(sum, comp)` parameterized by the IR ASTs `tExpr`, `cDelta`. -/
def neumaierStepInt (tExpr cDelta : Expr .f64) (state : Int × Int) (x : Int) : Int × Int :=
  let (s, c) := state
  let envT : IntEnv := fun k => if k == "s" then s else if k == "x" then x else 0
  let t := evalIntSlice envT (fun _ => 0) [] tExpr
  let envC : IntEnv := fun k =>
    if k == "s" then s else if k == "x" then x else if k == "t" then t else 0
  let dc := evalIntSlice envC (fun _ => 0) [] cDelta
  (t, c + dc)

/-- Evaluate a `SumIR` kernel over a list of integers, matching the Rust chunking structure. -/
def evalSumInt (xs : List Int) : SumIR → Int
  | .fold accName elemName init step =>
    let initVal := evalIntSlice (fun _ => 0) (fun _ => 0) [] init
    xs.foldl
      (fun acc x =>
        let env : IntEnv := fun k => if k == accName then acc else if k == elemName then x else 0
        evalIntSlice env (fun _ => 0) [] step)
      initVal
  | .lanes4 init step =>
    let stepFn (acc x : Int) : Int :=
      let env : IntEnv := fun k => if k == "acc" then acc else if k == "x" then x else 0
      evalIntSlice env (fun _ => 0) [] step
    let rec goLanes4 (rest : List Int) (a0 a1 a2 a3 : Int) : Int :=
      match rest with
      | x0 :: x1 :: x2 :: x3 :: tail =>
        goLanes4 tail (stepFn a0 x0) (stepFn a1 x1) (stepFn a2 x2) (stepFn a3 x3)
      | rem =>
        let tailSum := rem.foldl stepFn (evalIntSlice (fun _ => 0) (fun _ => 0) [] init)
        (a0 + a1) + (a2 + a3) + tailSum
    let z := evalIntSlice (fun _ => 0) (fun _ => 0) [] init
    goLanes4 xs z z z z
  | .neumaier 4 tExpr cDelta =>
    let rec goNeumaier4 (rest : List Int)
        (st0 st1 st2 st3 : Int × Int) : Int :=
      match rest with
      | x0 :: x1 :: x2 :: x3 :: tail =>
        goNeumaier4 tail
          (neumaierStepInt tExpr cDelta st0 x0)
          (neumaierStepInt tExpr cDelta st1 x1)
          (neumaierStepInt tExpr cDelta st2 x2)
          (neumaierStepInt tExpr cDelta st3 x3)
      | rem =>
        let merged :=
          [st0.1, st0.2, st1.1, st1.2, st2.1, st2.2, st3.1, st3.2].foldl
            (neumaierStepInt tExpr cDelta) (0, 0)
        let (s, c) := rem.foldl (neumaierStepInt tExpr cDelta) merged
        s + c
    goNeumaier4 xs (0, 0) (0, 0) (0, 0) (0, 0)
  | .neumaier _ tExpr cDelta =>
    let (s, c) := xs.foldl (neumaierStepInt tExpr cDelta) (0, 0)
    s + c

end MiniFiat
