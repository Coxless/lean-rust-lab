# 06-mini-fiat-ir（Phase 1 & 2: 固定次数 / 任意次数ループ `poly_eval` と `sign_change`）

Fiat-Crypto の発想（**汎用言語を変換せず、対象領域に特化した極小 IR から証明と依存ゼロの低レベルコードを直接生成する**）を `f64` 数値計算に適用した実験。

本ディレクトリは **Phase 1（固定次数 `poly_eval`）＋ Phase 2（任意次数ループ `poly_eval` と `sign_change`）** を実装・検証した段階であり、[`PLAN.md`](PLAN.md) の Phase 3〜4（`sum_dot`、`FloatLib` 統合）は未着手。

- 共通テスト：[`../common/vectors/poly_eval.json`](../common/vectors/poly_eval.json)、[`../common/vectors/sign_change.json`](../common/vectors/sign_change.json) を相対パスで参照（コピーなし）
- ツールチェーン：`02-floatlib` と同じ `leanprover/lean4:v4.37.0` に固定（Phase 4 でそのまま `FloatLib` 接続可能）
- 比較対象：[`../01-oracle/`](../01-oracle/)（手書き pure Rust）

## ファイル構成

- `PLAN.md` — 実験計画書（Phase 1〜5）
- `lean/lean-toolchain` / `lean/lakefile.toml` — Lean `4.37.0` プロジェクト（外部依存 0）
- `lean/MiniFiat/IR.lean` — 型付き GADT `Expr : Ty → Type`（`Ty` は `f64`, `bool`, `usize`）
  - Phase 1: `var`, `litF64`, `coeff`, `addF64`, `mulF64`, `fmaF64`
  - Phase 2 追加: `IterDir` (`rev`/`fwd`), `foldSliceF64`, `ltF64`, `gtF64`, `isSignNeg`, `andBool`, `orBool`, `xorBool`
- `lean/MiniFiat/Semantics.lean` — `Int` モデル意味論（`evalInt`, `evalIntSlice`, `evalBool`）と仕様（`polyHornerSpec`, `polyHornerList`, `polyDirectList`, `signChangeSpec`）
- `lean/MiniFiat/Proofs.lean` — 全次数 `n`・任意スライス長に対する代数等価性証明、`sign_change` 仕様一致証明、負例定理（**`sorry` ゼロ**）
- `lean/MiniFiat/CodegenRust.lean` — 依存ゼロ・`unsafe` ゼロ・警告ゼロの pure Rust 出力器（固定配列関数・スライスループ関数・`bool` 述語関数）
- `lean/Main.lean` — `generated/kernels.rs` 生成 CLI
- `generated/kernels.rs` — 生成された pure Rust（109 行、3,961 bytes、外部依存 0、コード上の `unsafe` 0）
- `Cargo.toml` / `src/lib.rs` — 外部 crate 依存 0 の Rust パッケージ（`kernels.rs` 再エクスポート＋単体テスト 4 件）
- `src/bin/eval_cli.rs` — 16 桁 hex `f64` / `bool` 評価 CLI
- `src/bin/bench.rs` — `01-oracle` と同条件のベンチマーク（固定次数アンロール版 & スライスループ版）
- `verify.py` — `../common/vectors/poly_eval.json` および `sign_change.json` を読む差分検証スクリプト

## 実行コマンド

```bash
# Lean 4 ビルド & Rust カーネル生成
cd lean && lake build && ./.lake/build/bin/mini_fiat ../generated/kernels.rs && cd ..

# Rust 単体テスト & リリースビルド
cargo test && cargo build --release

# 共通テストベクター差分検証（poly_eval + sign_change、正例 + 負例）
python3 verify.py

# ベンチマーク（デフォルト target と target-cpu=native）
./target/release/bench
RUSTFLAGS="-C target-cpu=native" cargo build --release --bin bench --target-dir target/native
./target/native/release/bench
```

## 測定結果

- **環境・ツールチェーン**:
  - Rust: `rustc 1.100.1 (20ddd0171 2026-11-25)`（外部 crate 依存 0）
  - Lean: `Lean 4.37.0`（外部依存 0）
- **ビルド・生成・検証（Phase 2 増分）**:
  - Lean 4 `lake build`: **0.645s**（19 ジョブ、`sorry` 0、警告 0）
  - コード生成（`mini_fiat` 実行）: **0.003s** → `generated/kernels.rs`（3,961 bytes / 109 行、コード上の `unsafe` 0、警告 0）
  - Rust `cargo test`: **0.12s**（4/4 passed、警告 0）
  - Rust `cargo build --release`: **0.25s**（警告 0）
  - `python3 verify.py`:
    - `poly_eval`: **正例 22/22 通過、負例 4/4 検出、失敗 0**（`empty_poly` もループ版で通過）
    - `sign_change`: **正例 16/16 通過、負例 6/6 検出、失敗 0**

### 実行性能（Perf A: `poly_eval`, deg 8, ns/iter）

> 測定方法注記：`std::time::Instant` の単発計測（`iters = 5,000,000`、ウォームアップあり、中央値・標準偏差なし）。
> ループ版（`poly_horner` / `poly_horner_fma`）は `01-oracle` と同条件の可変長スライス `&[f64]` イテレーション。
> 固定次数版（`*_deg8`）は `&[f64; 9]` の完全アンロール＋初期値 `coeffs[8]`。

| 実装 | target | `01-oracle` (`&[f64]` loop) | `06` ループ版 (`&[f64]` loop) | `06` アンロール版 (`&[f64; 9]`) |
|---|---|---:|---:|---:|
| `poly_horner` | デフォルト | 4.99 | **4.04** (0.81x) | **3.73** (0.75x) |
| `poly_horner_fma` | デフォルト | 17.44 | **17.09** (0.98x) | **15.38** (0.88x) |
| `poly_horner` | `target-cpu=native` (FMA) | 4.57 | **4.14** (0.91x) | **3.05** (0.67x) |
| `poly_horner_fma` | `target-cpu=native` (FMA) | 2.56 | **2.32** (0.91x) | **1.85** (0.72x) |

ループ表現を IR に追加しても、**同条件の `&[f64]` スライスループで `01-oracle` と同等〜やや高速（0.81x〜0.98x）**を維持し、生成コードの可読性も手書き pure Rust とほぼ同一（`for &c in coeffs.iter().rev() { acc = (acc * x) + c; }`）だった。

## 保証範囲（4 区分）

- **Proved（証明済み）**:
  - `MiniFiat/Proofs.lean` にて Lean `4.37.0` カーネルで以下を証明済み（`sorry` ゼロ）：
    - Phase 1（固定次数 `poly_eval`）：
      - `evalInt_hornerStep` / `evalInt_buildHornerFold_eq_foldl`（FMA の有無に依存しない `Int` 意味論一致）
      - `evalInt_polyHornerFmaIR_eq_polyHornerIR`（全次数 `n` で FMA 版と通常版の等価性）
      - `evalInt_polyHornerIR_eq_spec`（全次数 `n` で `polyHornerSpec` と一致）
      - `evalInt_polyHornerIR_eq_direct`（直接べき級数仕様 `polyDirectList` と一致）
      - 負例定理：`neg_reversed_coeffs_bug`（`26 ≠ 49`）、`neg_dropped_const_bug`（`0 ≠ 42`）
    - Phase 2（任意次数ループ `poly_eval` & `sign_change`）：
      - `evalIntSlice_polyHornerLoopFma_eq_plain`（FMA ループ版と通常ループ版の `Int` 等価性）
      - `evalIntSlice_polyHornerLoop_eq_spec` / `evalIntSlice_polyHornerLoop_eq_direct`（**空スライス `[]` を含む任意長リスト**で仕様一致）
      - `evalIntSlice_polyHornerLoop_empty`（`[]` で `0` を返すこと）
      - 負例定理：`neg_reversed_loop_bug`（正順ループが `26 ≠ 49`）
      - `evalBool_signChangeIR_eq_spec`（全整数 `u, v` で `signChangeSpec` と一致）
      - `evalBool_naiveProduct_eq_spec_on_int`（`Int` モデル上ではアンダーフローがないため `u * v < 0` が仕様と一致することの確認＝`Int` モデルの限界の明示）
- **Tested（テスト済み）**:
  - `verify.py` で [`../common/vectors/poly_eval.json`](../common/vectors/poly_eval.json) 全 6 ケース（`empty_poly` 含む）× ループ 2 変種＋非空 5 ケース × 固定次数 2 変種（計 22 件）と負例 4 件を検証
  - `verify.py` で [`../common/vectors/sign_change.json`](../common/vectors/sign_change.json) 全 16 ケースと負例 6 件（`naive_product_underflow` のアンダーフロー 3 件、`sign_bit_only_neg_zero` の `-0.0`/`NaN` 3 件）を検証
  - `cargo test` で単体テスト 4 件を通過
- **Assumed（仮定 / 残る TCB）**:
  - `CodegenRust.lean`（IR → pure Rust 文字列出力器）の健全性
  - `rustc` / LLVM と CPU 命令（`vfmadd` 等）の実装
  - Phase 1〜2 では `Int` モデル上の等価性のみであり、IEEE 754 `f64` の丸め誤差・アンダーフロー・`-0.0`・`NaN` は未証明（`verify.py` でテスト確認。Phase 4 の `FloatLib` / `05-kani` で補完予定）
- **Out of scope（対象外）**:
  - `Estrin`、`sum_dot`（Phase 3 で対応予定）
  - `FloatLib` (`Binary64`) 意味論への接続（Phase 4 で対応予定）
  - `bisect` の高階クロージャ、SIMD intrinsics、`unsafe` ポインタ演算

## 実装中に遭遇した摩擦・注意点

### Phase 1
1. **Lean 4 の `import` 配置**: モジュール doc コメント（`/-! ... -/`）より前に `import` を置かないと構文エラーになる。
2. **`simp` の再帰上限**: `foldr_horner_append_singleton` と `List.foldr_append` を同時に `simp` に渡すとループして `maximum recursion depth` になる。`rw` で段階的に書き換えて回避した。
3. **未使用引数判定の誤検出**: 最初は生成文字列に `"x"` が含まれるかで判定していたが、`f64::from_bits(0x0000..._u64)` の `0x` に誤反応して `_x` にならなかった。AST を走査する `usesVar` / `usesCoeff` に修正した。
4. **`unused_parens` 警告**: 全式を無条件に括弧で囲むと最外周で Rust の `unused_parens` 警告が 5 件出た。最外周だけ外す `emitExprRustTop` を追加して警告 0 を達成した。
5. **負例 ID の不一致**: `verify.py` が `poly_eval.json` の ID（`reversed_coeffs_bug`, `dropped_constant_term`）をそのまま送信していたため、`eval_cli.rs` のマッチパターンを一致させた。

### Phase 2
6. **doc コメント内の `+/-Inf`**: Lean 4 の doc コメント内に `+/-Inf` と書いたところ、`/-` がネストしたブロックコメント開始と解釈され `unterminated comment` エラーになった。`+Inf`/`-Inf` に書き換えて解消。
7. **GADT パターンマッチの網羅性**: `Expr .bool` を扱う `evalBool` / `emitBoolRust` で `.var _ .bool` ケースが抜けてエラーになった。型付け GADT が正しく機能して取りこぼしを検出してくれた。
8. **`Int` モデルでは `sign_change` の負例を区別できない**: `evalBool_naiveProduct_eq_spec_on_int` が示す通り、アンダーフローや `-0.0` / `NaN` のない `Int` モデル上では `(u * v) < 0` も仕様と一致してしまう。実機の `f64` 挙動を捉えるには `verify.py`（および Phase 4 `FloatLib` / `05-kani`）が必須であることが形式的に確認できた。
9. **Lean core に `by_contra` がない**: `Mathlib` 依存ゼロのため `by_contra` が使えず、`Int.lt_trichotomy` による明示的ケース分割で証明した。

## 次のステップ

- **Phase 3**: `sum_dot`（縮約ループ・4 レーン・Neumaier 条件分岐）
- **Phase 4**: `FloatLib`（`Binary64`）意味論との統合（`float_decide` / `ExecFloat.Proof.*`）
- **Phase 5**: `Kani` ハーネス確認およびトップレベル [`README.md`](../README.md) / [`README.ja.md`](../README.ja.md) 比較表への追記
