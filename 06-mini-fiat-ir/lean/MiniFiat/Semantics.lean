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
  | .mulF64 a b => evalInt env cs a * evalInt env cs b
  | .fmaF64 a b c => evalInt env cs a * evalInt env cs b + evalInt env cs c
  | .foldSliceF64 _ _ _ init _ => evalInt env cs init

/--
Interpret an `Expr .f64` with an explicit slice environment (Phase 2).
Supports `foldSliceF64` reductions over arbitrary-length coefficient lists.
-/
def evalIntSlice (env : IntEnv) (cs : CoeffEnv) (slice : List Int) : Expr .f64 → Int
  | .var name .f64 => env name
  | .litF64 bits => if bits == 0 then 0 else Int.ofNat bits.toNat
  | .coeff i => cs i
  | .addF64 a b => evalIntSlice env cs slice a + evalIntSlice env cs slice b
  | .mulF64 a b => evalIntSlice env cs slice a * evalIntSlice env cs slice b
  | .fmaF64 a b c =>
    evalIntSlice env cs slice a * evalIntSlice env cs slice b + evalIntSlice env cs slice c
  | .foldSliceF64 dir accName elemName init step =>
    let elems := match dir with | .rev => slice.reverse | .fwd => slice
    elems.foldl
      (fun acc c =>
        let env' : IntEnv := fun k =>
          if k == accName then acc else if k == elemName then c else env k
        evalIntSlice env' cs slice step)
      (evalIntSlice env cs slice init)

/-- Interpret an `Expr .bool` in the exact integer model (Phase 2). -/
def evalBool (env : IntEnv) (cs : CoeffEnv := fun _ => 0) (slice : List Int := []) :
    Expr .bool → Bool
  | .var _ .bool => false
  | .ltF64 a b => decide (evalIntSlice env cs slice a < evalIntSlice env cs slice b)
  | .gtF64 a b => decide (evalIntSlice env cs slice a > evalIntSlice env cs slice b)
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

end MiniFiat
