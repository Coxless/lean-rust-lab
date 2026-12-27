/-!
# MiniFiat.IR

Minimal typed GADT intermediate representation for numerical `f64` kernels.
Inspired by Fiat-Crypto: keep the IR small and domain-specific so that
proofs and zero-dependency pure Rust code generation share the exact same AST.

`Ty` includes `bool` and `usize` as placeholders for Phases 2 and 3
(`sign_change`, loops, reductions). Future types (`u64`, `i64`, `f64x4`)
can be added without breaking existing `Expr .f64` constructors.
-/

namespace MiniFiat

inductive Ty where
  | f64
  | bool
  | usize
  deriving Repr, DecidableEq

/-- Direction for iterating over a slice in a reduction loop. -/
inductive IterDir where
  | rev
  | fwd
  deriving Repr, DecidableEq

/-- Typed expression IR for pure numerical kernels (Phase 1: `f64` core, Phase 2: loops & bool, Phase 3: Neumaier). -/
inductive Expr : Ty → Type where
  | var          (name : String) (t : Ty) : Expr t
  | litF64       (bits : UInt64) : Expr .f64
  | coeff        (idx : Nat) : Expr .f64
  | addF64       (a b : Expr .f64) : Expr .f64
  | subF64       (a b : Expr .f64) : Expr .f64
  | mulF64       (a b : Expr .f64) : Expr .f64
  | fmaF64       (a b c : Expr .f64) : Expr .f64
  | absF64       (a : Expr .f64) : Expr .f64
  | ifF64        (cond : Expr .bool) (t e : Expr .f64) : Expr .f64
  /-- Phase 2: slice fold/reduction loop over `coeffs : &[f64]`. -/
  | foldSliceF64 (dir : IterDir) (accName elemName : String)
                 (init step : Expr .f64) : Expr .f64
  /-- Phase 2/3: minimal comparison and boolean operators for `sign_change` and Neumaier. -/
  | ltF64        (a b : Expr .f64) : Expr .bool
  | gtF64        (a b : Expr .f64) : Expr .bool
  | geF64        (a b : Expr .f64) : Expr .bool
  | isSignNeg    (a : Expr .f64) : Expr .bool
  | andBool      (a b : Expr .bool) : Expr .bool
  | orBool       (a b : Expr .bool) : Expr .bool
  | xorBool      (a b : Expr .bool) : Expr .bool

/-- Build a Horner fold step: `acc * x + coeff i` (or `fma(acc, x, coeff i)`). -/
def hornerStep (useFma : Bool) (acc x : Expr .f64) (idx : Nat) : Expr .f64 :=
  if useFma then
    .fmaF64 acc x (.coeff idx)
  else
    .addF64 (.mulF64 acc x) (.coeff idx)

/-- Horner fold over an explicit list of coefficient indices (in evaluation order). -/
def buildHornerFold (useFma : Bool) (x : Expr .f64) (acc : Expr .f64) : List Nat → Expr .f64
  | [] => acc
  | i :: is => buildHornerFold useFma x (hornerStep useFma acc x i) is

/--
Unrolled Horner IR for a degree-`n` polynomial (`n + 1` coefficients, ascending order):
`c[0] + x * (c[1] + ... + x * c[n])`.
Initializes accumulator with `c[n]` to avoid a redundant `0 * x + c[n]`.
-/
def polyHornerIR (n : Nat) (useFma : Bool := false) : Expr .f64 :=
  let idxs := (List.range n).reverse
  buildHornerFold useFma (.var "x" .f64) (.coeff n) idxs

/--
Intentionally broken IR (negative test): evaluates coefficients in ascending order
(reversed relative to the ascending polynomial specification).
-/
def polyReversedBugIR (n : Nat) : Expr .f64 :=
  let idxs := (List.range n).map (· + 1)
  buildHornerFold false (.var "x" .f64) (.coeff 0) idxs

/--
Intentionally broken IR (negative test): drops the constant term and always returns `0.0`.
-/
def polyDroppedConstBugIR : Expr .f64 :=
  .litF64 0

-- ---------------------------------------------------------------------------
-- Phase 2 IR builders: arbitrary-degree loop `poly_eval` and `sign_change`
-- ---------------------------------------------------------------------------

/-- Arbitrary-degree Horner loop over `coeffs : &[f64]` (handles empty slice as `0.0`). -/
def polyHornerLoopIR (useFma : Bool := false) : Expr .f64 :=
  .foldSliceF64 .rev "acc" "c" (.litF64 0)
    (if useFma then
      .fmaF64 (.var "acc" .f64) (.var "x" .f64) (.var "c" .f64)
    else
      .addF64 (.mulF64 (.var "acc" .f64) (.var "x" .f64)) (.var "c" .f64))

/-- Intentionally broken loop IR: iterates forward instead of reverse (reversed coeffs bug). -/
def polyReversedLoopBugIR : Expr .f64 :=
  .foldSliceF64 .fwd "acc" "c" (.litF64 0)
    (.addF64 (.mulF64 (.var "acc" .f64) (.var "x" .f64)) (.var "c" .f64))

/--
Strict sign change: `(u < 0.0 && v > 0.0) || (u > 0.0 && v < 0.0)`.
Returns `false` for `0.0`, `-0.0`, and `NaN`; compares `+Inf`/`-Inf` by sign; avoids product underflow.
-/
def signChangeIR : Expr .bool :=
  .orBool
    (.andBool (.ltF64 (.var "u" .f64) (.litF64 0))
              (.gtF64 (.var "v" .f64) (.litF64 0)))
    (.andBool (.gtF64 (.var "u" .f64) (.litF64 0))
              (.ltF64 (.var "v" .f64) (.litF64 0)))

/-- Intentionally broken `sign_change`: naive product `(u * v) < 0.0` (underflows to `0.0`). -/
def signChangeNaiveProductBugIR : Expr .bool :=
  .ltF64 (.mulF64 (.var "u" .f64) (.var "v" .f64)) (.litF64 0)

/-- Intentionally broken `sign_change`: sign-bit XOR without zero/NaN guards. -/
def signChangeSignBitOnlyBugIR : Expr .bool :=
  .xorBool (.isSignNeg (.var "u" .f64)) (.isSignNeg (.var "v" .f64))

-- ---------------------------------------------------------------------------
-- Phase 3 IR builders: `sum_dot` (naive, 4-lane ILP, Neumaier compensated)
-- ---------------------------------------------------------------------------

/--
Phase 3: reduction kernel IR over `xs : &[f64]`.
Each variant reuses `Expr .f64` / `Expr .bool` for its inner step expressions so
that proofs and pure Rust code generation share the exact same AST.
-/
inductive SumIR where
  /-- Single-accumulator left-to-right fold over `xs`. -/
  | fold (accName elemName : String) (init step : Expr .f64)
  /-- 4-lane accumulator reduction using `chunks_exact(4)` + remainder. -/
  | lanes4 (init step : Expr .f64)
  /-- Neumaier compensated summation (`lanes = 1` or `lanes = 4` via `chunks_exact(4)`). -/
  | neumaier (lanes : Nat) (tExpr cDelta : Expr .f64)

/-- Naive left-to-right sum: `acc = acc + x`. -/
def sumNaiveIR : SumIR :=
  .fold "acc" "x" (.litF64 0) (.addF64 (.var "acc" .f64) (.var "x" .f64))

/-- 4-lane accumulator sum: `a0..a3` updated in parallel via `chunks_exact(4)`. -/
def sumLanes4IR : SumIR :=
  .lanes4 (.litF64 0) (.addF64 (.var "acc" .f64) (.var "x" .f64))

/-- Neumaier running sum expression: `t = s + x`. -/
def neumaierTExpr : Expr .f64 :=
  .addF64 (.var "s" .f64) (.var "x" .f64)

/-- Neumaier compensation delta: `if |s| >= |x| then (s - t) + x else (x - t) + s`. -/
def neumaierCDelta : Expr .f64 :=
  .ifF64
    (.geF64 (.absF64 (.var "s" .f64)) (.absF64 (.var "x" .f64)))
    (.addF64 (.subF64 (.var "s" .f64) (.var "t" .f64)) (.var "x" .f64))
    (.addF64 (.subF64 (.var "x" .f64) (.var "t" .f64)) (.var "s" .f64))

/-- Single-accumulator Neumaier compensated sum. -/
def sumNeumaierIR : SumIR :=
  .neumaier 1 neumaierTExpr neumaierCDelta

/-- 4-lane Neumaier compensated sum (`chunks_exact(4)` + Neumaier merge + remainder). -/
def sumNeumaierLanes4IR : SumIR :=
  .neumaier 4 neumaierTExpr neumaierCDelta

end MiniFiat
