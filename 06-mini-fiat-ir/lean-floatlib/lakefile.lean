import Lake
open Lake DSL

package «mini_fiat_float» where
  leanOptions := #[
    ⟨`autoImplicit, false⟩
  ]

require mini_fiat from "../lean"

require FloatLib from git
  "https://github.com/lean-dojo/FloatLib.git" @ "main"

@[default_target]
lean_lib «MiniFiatFloat» where
  roots := #[`MiniFiatFloat]
