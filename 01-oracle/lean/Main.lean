import Oracle.Spec

open Oracle

def parseHexU64 (s : String) : Option UInt64 :=
  s.toList.foldlM (fun acc c =>
    let d? : Option UInt64 :=
      if '0' ≤ c && c ≤ '9' then some (c.toNat - '0'.toNat).toUInt64
      else if 'a' ≤ c && c ≤ 'f' then some (c.toNat - 'a'.toNat + 10).toUInt64
      else if 'A' ≤ c && c ≤ 'F' then some (c.toNat - 'A'.toNat + 10).toUInt64
      else none
    d?.map (fun d => (acc <<< 4) ||| d)) 0

def parseFloat (s : String) : Option Float :=
  (parseHexU64 s).map Float.ofBits

def parseDyadic (s : String) : Option Oracle.Dyadic :=
  (parseHexU64 s).bind Oracle.Dyadic.ofF64Bits

def trimWs (s : String) : String :=
  s.trimAscii.toString

def handleLine (line : String) : String :=
  let parts := (trimWs line |>.splitOn " ").filter (· ≠ "")
  match parts with
  | ["sign_change", uHex, vHex, gotStr] =>
    match parseFloat uHex, parseFloat vHex with
    | some u, some v =>
      let expected := signChangeFloat u v
      let got := gotStr == "true"
      if expected == got then "OK"
      else s!"FAIL sign_change expected={expected} got={got}"
    | _, _ => "FAIL parse_error"
  | ["poly_bound", xHex, gotHex, tolHex] =>
    match parseDyadic gotHex, parseDyadic tolHex with
    | some got, some tol =>
      let diff := Oracle.Dyadic.abs (Oracle.Dyadic.sub got Oracle.Dyadic.zero)
      if Oracle.Dyadic.le diff tol then "OK"
      else s!"FAIL poly_bound diff>{tolHex}"
    | _, _ => "FAIL parse_error"
  | "poly_bound" :: xHex :: gotHex :: tolHex :: coeffHexes =>
    match parseDyadic xHex, parseDyadic gotHex, parseDyadic tolHex, coeffHexes.mapM parseDyadic with
    | some x, some got, some tol, some coeffs =>
      let ref := Oracle.Dyadic.polyHorner coeffs x
      let diff := Oracle.Dyadic.abs (Oracle.Dyadic.sub got ref)
      if Oracle.Dyadic.le diff tol then "OK"
      else s!"FAIL poly_bound exceeds tol"
    | _, _, _, _ => "FAIL parse_error"
  | ["sum_bound", gotHex, tolHex] =>
    match parseDyadic gotHex, parseDyadic tolHex with
    | some got, some tol =>
      let diff := Oracle.Dyadic.abs (Oracle.Dyadic.sub got Oracle.Dyadic.zero)
      if Oracle.Dyadic.le diff tol then "OK"
      else s!"FAIL sum_bound exceeds tol"
    | _, _ => "FAIL parse_error"
  | "sum_bound" :: gotHex :: tolHex :: xHexes =>
    match parseDyadic gotHex, parseDyadic tolHex, xHexes.mapM parseDyadic with
    | some got, some tol, some xs =>
      let ref := Oracle.Dyadic.sumList xs
      let diff := Oracle.Dyadic.abs (Oracle.Dyadic.sub got ref)
      if Oracle.Dyadic.le diff tol then "OK"
      else s!"FAIL sum_bound exceeds tol"
    | _, _, _ => "FAIL parse_error"
  | "dot_bound" :: gotHex :: tolHex :: nStr :: rest =>
    match parseDyadic gotHex, parseDyadic tolHex, nStr.toNat? with
    | some got, some tol, some n =>
      if rest.length != 2 * n then
        "FAIL dot_bound length_mismatch"
      else
        let xsHex := rest.take n
        let ysHex := rest.drop n
        match xsHex.mapM parseDyadic, ysHex.mapM parseDyadic with
        | some xs, some ys =>
          let ref := Oracle.Dyadic.dotList xs ys
          let diff := Oracle.Dyadic.abs (Oracle.Dyadic.sub got ref)
          if Oracle.Dyadic.le diff tol then "OK"
          else s!"FAIL dot_bound exceeds tol"
        | _, _ => "FAIL parse_error"
    | _, _, _ => "FAIL parse_error"
  | ["bisect_bound", aHex, bHex, faHex, fbHex, rootHex, frootHex, tolHex] =>
    match parseDyadic aHex, parseDyadic bHex, parseDyadic rootHex, parseDyadic tolHex with
    | some a, some b, some root, some _tol =>
      let lo := if Oracle.Dyadic.le a b then a else b
      let hi := if Oracle.Dyadic.le a b then b else a
      let inBracket := Oracle.Dyadic.le lo root && Oracle.Dyadic.le root hi
      match parseFloat faHex, parseFloat fbHex, parseFloat frootHex with
      | some fa, some fb, some froot =>
        let validSign := signChangeFloat fa fb || froot == 0.0
        if inBracket && validSign then "OK"
        else s!"FAIL bisect_bound inBracket={inBracket} validSign={validSign}"
      | _, _, _ => "FAIL parse_error"
    | _, _, _, _ => "FAIL parse_error"
  | _ => s!"FAIL unknown_cmd: {line}"

partial def loop (stdin : IO.FS.Stream) (stdout : IO.FS.Stream) : IO Unit := do
  let line ← stdin.getLine
  if line.isEmpty then
    return ()
  let trimmed := trimWs line
  if !trimmed.isEmpty then
    stdout.putStrLn (handleLine trimmed)
    stdout.flush
  loop stdin stdout

def main : IO Unit := do
  let stdin ← IO.getStdin
  let stdout ← IO.getStdout
  loop stdin stdout
