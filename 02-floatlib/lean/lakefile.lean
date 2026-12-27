import Lake
open Lake DSL

package «floatlib_lab» where
  leanOptions := #[
    ⟨`autoImplicit, false⟩
  ]

require FloatLib from git
  "https://github.com/lean-dojo/FloatLib.git" @ "main"

@[default_target]
lean_lib «FloatLibLab» where
  roots := #[`FloatLibLab]
