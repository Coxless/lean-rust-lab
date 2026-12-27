import MiniFiat.Proofs
import MiniFiat.CodegenRust

def main (args : List String) : IO Unit := do
  let outPath := args.head?.getD "../generated/kernels.rs"
  let content := MiniFiat.generateRustKernels
  IO.FS.writeFile outPath content
  IO.println s!"Generated {outPath} ({content.length} bytes)"
