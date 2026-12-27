# 06-mini-fiat-ir（`poly_eval`・`sign_change`・`sum_dot`・`FloatLib`・`Kani`）

**汎用言語を変換せず、対象領域に特化した極小 IR から証明と依存ゼロの低レベルコードを直接生成する**アプローチを `f64` 数値計算に適用した実験。

[`PLAN.md`](PLAN.md) の **Phase 1（固定次数 `poly_eval`）・Phase 2（任意次数ループ `poly_eval` と `sign_change`）・Phase 3（`sum_dot` 4 変種）・Phase 4（`FloatLib` `Binary64` 意味論統合）・Phase 5（`Kani` ハーネス＋レポート更新）** をすべて実装・検証した。

- 共通テスト：[`../common/vectors/poly_eval.json`](../common/vectors/poly_eval.json)、[`../common/vectors/sign_change.json`](../common/vectors/sign_change.json)、[`../common/vectors/sum_dot.json`](../common/vectors/sum_dot.json) を相対パスで参照（コピーなし）
- ツールチェーン：`02-floatlib` と同じ `leanprover/lean4:v4.37.0` に固定
- 比較対象：[`../01-oracle/`](../01-oracle/)（手書き pure Rust）

## ファイル構成

- `PLAN.md` — 実験計画書（Phase 1〜5）
- `lean/lean-toolchain` / `lean/lakefile.toml` — **依存ゼロ**の Lean `4.37.0` コアプロジェクト（ビルド **0.84s**）
  - `lean/MiniFiat/IR.lean` — 型付き GADT `Expr : Ty → Type`（`Ty` は `f64`, `bool`, `usize`）＋ `SumIR`
    - Phase 1: `var`, `litF64`, `coeff`, `addF64`, `mulF64`, `fmaF64`
    - Phase 2: `IterDir` (`rev`/`fwd`), `foldSliceF64`, `ltF64`, `gtF64`, `isSignNeg`, `andBool`, `orBool`, `xorBool`
    - Phase 3: `subF64`, `absF64`, `geF64`, `ifF64`, `SumIR`（`fold`, `lanes4`, `neumaier`）
  - `lean/MiniFiat/Semantics.lean` — `Int` モデル意味論（`evalInt`, `evalIntSlice`, `evalBool`, `evalSumInt`）と仕様
  - `lean/MiniFiat/Proofs.lean` — 全次数 `n`・任意スライス長の代数等価性証明、`sign_change` 仕様一致、`sum_naive` / `sum_lanes4` / `sum_neumaier` / `sum_neumaier_lanes4` 等価性証明、負例定理（**`sorry` ゼロ・警告 0**）
  - `lean/MiniFiat/CodegenRust.lean` — 依存ゼロ・`unsafe` ゼロ・警告ゼロの pure Rust 出力器
  - `lean/Main.lean` — `generated/kernels.rs` 生成 CLI
- `lean-floatlib/` — Phase 4 用 `FloatLib`（`Binary64`）検証プロジェクト（コア `lean/` と分離してビルド高速性を維持）
  - `lean-floatlib/MiniFiatFloat.lean` — 同一の `MiniFiat.Expr` / `MiniFiat.SumIR` AST に対する `Binary64` 意味論と `float_decide` 証明（**`sorry` ゼロ・警告 0**）
- `generated/kernels.rs` — 生成された pure Rust（**181 行、6,048 bytes**、外部依存 0、コード上の `unsafe` 0、警告 0）
- `Cargo.toml` / `src/lib.rs` — 外部 crate 依存 0 の Rust パッケージ（再エクスポート＋単体テスト 5 件＋`#[cfg(kani)]` ハーネス 4 件）
- `src/bin/eval_cli.rs` — 16 桁 hex `f64` / `bool` 評価 CLI
- `src/bin/bench.rs` — `01-oracle` と同条件の Perf A / Perf B ベンチマーク
- `verify.py` — `../common/vectors/*.json` を読む差分検証スクリプト

## 実行コマンド

```bash
# Lean 4 コアビルド & Rust カーネル生成（依存ゼロ）
cd lean && lake build && ./.lake/build/bin/mini_fiat ../generated/kernels.rs && cd ..

# Phase 4: FloatLib (Binary64) 意味論検証（02-floatlib のビルド済みパッケージを再利用）
# クリーン環境では初回 Mathlib ビルド（約 6 分半）を回避するため、先に 02-floatlib をビルドしてから以下でリンク可能:
#   mkdir -p lean-floatlib/.lake && ln -s ../../../02-floatlib/lean/.lake/packages lean-floatlib/.lake/packages
cd lean-floatlib && lake build && cd ..

# Rust 単体テスト & リリースビルド
cargo test && cargo build --release

# 共通テストベクター差分検証（poly_eval + sign_change + sum_dot、正例 + 負例）
python3 verify.py

# ベンチマーク（デフォルト target と target-cpu=native）
./target/release/bench
RUSTFLAGS="-C target-cpu=native" cargo build --release --bin bench --target-dir target/native
./target/native/release/bench

# Phase 5: Kani ハーネス（生成 Rust 上で直接検証）
cargo kani --harness check_sign_change_matches_spec_all_f64 --harness negative_sign_change_naive_product_underflows
cargo kani --no-overflow-checks --harness check_poly_horner_no_panic --harness check_sum_neumaier_no_panic
```

## 測定結果

- **環境・ツールチェーン**:
  - Rust: `rustc 1.100.1 (20ddd0171 2026-11-25)`（外部 crate 依存 0）
  - Lean: `Lean 4.37.0`（コア外部依存 0、`lean-floatlib` は `02-floatlib` と同じ `FloatLib` を再利用）
  - Kani: `kani-verifier 0.69.0`（`CBMC 6.11.0`, `CaDiCaL 3.0.0`）
- **ビルド・生成・検証**:
  - Lean 4 コア `lake build`: **0.84s**（19 ジョブ、`sorry` 0、警告 0）
  - コード生成（`mini_fiat` 実行）: **0.00s** → `generated/kernels.rs`（6,048 bytes / 181 行、コード上の `unsafe` 0、警告 0）
  - Lean 4 `lean-floatlib` `lake build`: **7.34s**（10,167 ジョブ、`02-floatlib` のビルド済み `.olean` を `.lake/packages` シンボリックリンクで再利用、`sorry` 0、警告 0）
  - Rust `cargo test`: **0.10s**（5/5 passed、警告 0）
  - Rust `cargo build --release`: **0.24s**（警告 0）
  - `python3 verify.py`:
    - `poly_eval`: **正例 22/22 通過、負例 4/4 検出、失敗 0**
    - `sign_change`: **正例 16/16 通過、負例 6/6 検出、失敗 0**
    - `sum`: **正例 12/12 通過、負例 2/2 検出、失敗 0**
    - 合計: **正例 50/50 通過、負例 12/12 検出、失敗 0**

### 実行性能（Perf A: `poly_eval`, deg 8, ns/iter）

> 測定方法注記：`std::time::Instant` の単発計測（ウォームアップあり、中央値・標準偏差なし）。
> ループ版（`poly_horner` / `poly_horner_fma`）は `01-oracle` と同条件の可変長スライス `&[f64]` イテレーション。

| 実装 | target | `01-oracle` (`&[f64]` loop) | `06` ループ版 (`&[f64]` loop) | `06` アンロール版 (`&[f64; 9]`) |
|---|---|---:|---:|---:|
| `poly_horner` | デフォルト | 4.99 | **4.26** (0.85x) | **3.61** (0.72x) |
| `poly_horner_fma` | デフォルト | 17.44 | **18.33** (1.05x) | **15.79** (0.91x) |
| `poly_horner` | `target-cpu=native` (FMA) | 4.57 | **4.23** (0.93x) | **3.08** (0.67x) |
| `poly_horner_fma` | `target-cpu=native` (FMA) | 2.56 | **2.35** (0.92x) | **2.10** (0.82x) |

### 実行性能（Perf B: `sum_dot`, ns/iter）

| 要素数 | 実装 | `01-oracle` (native) | `06` (default) | `06` (native) | 対 `01-oracle` (native) |
|---:|---|---:|---:|---:|---:|
| 64 | `sum_naive` | 30.09 | 30.89 | 30.67 | 1.02x |
| 64 | `sum_lanes4` | 6.58 | 8.38 | **6.44** | **0.98x** |
| 64 | `sum_neumaier` | 77.29 | 80.74 | 79.39 | 1.03x |
| 64 | `sum_neumaier_lanes4` | 51.35 | 60.89 | **48.14** | **0.94x** |
| 1024 | `sum_naive` | 837.51 | 852.29 | 852.34 | 1.02x |
| 1024 | `sum_lanes4` | 185.13 | 207.62 | 188.90 | 1.02x |
| 1024 | `sum_neumaier` | 1245.81 | 1282.55 | 1282.24 | 1.03x |
| 1024 | `sum_neumaier_lanes4` | 645.90 | 693.42 | **550.48** | **0.85x** |
| 16384 | `sum_naive` | 13975.20 | 14238.66 | 14248.63 | 1.02x |
| 16384 | `sum_lanes4` | 3406.21 | 3618.06 | 3561.19 | 1.05x |
| 16384 | `sum_neumaier` | 19904.92 | 20404.48 | 20482.75 | 1.03x |
| 16384 | `sum_neumaier_lanes4` | 10487.93 | 11330.95 | **9054.84** | **0.86x** |
| 65536 | `sum_naive` | 55693.54 | 57036.60 | 57108.80 | 1.03x |
| 65536 | `sum_lanes4` | 13958.91 | 14323.35 | 14264.95 | 1.02x |
| 65536 | `sum_neumaier` | 80703.88 | 83422.27 | 82667.67 | 1.02x |
| 65536 | `sum_neumaier_lanes4` | 43438.19 | 46452.81 | **40415.54** | **0.93x** |

**`sum_neumaier_lanes4` は生成 Rust 側が全サイズで `01-oracle` より 6〜15% 高速（0.85x〜0.94x）** であり、手書きと同等以上の性能を依存ゼロ・`unsafe` ゼロで達成した。

### Phase 5: Kani ハーネス結果（生成 Rust 上）

| ハーネス | 結果 | 検証時間 | 備考 |
|---|---|---:|---|
| `check_sign_change_matches_spec_all_f64` | **SUCCESS** | **0.043s** | 全 $2^{128}$ ペア `(f64, f64)` で仕様一致・対称性・非反射性 |
| `negative_sign_change_naive_product_underflows` | **SUCCESS** | **0.154s** | `#[kani::should_panic]` でアンダーフロー反例を自動検出 |
| `check_poly_horner_no_panic` | **SUCCESS** (`--no-overflow-checks`) | **0.326s** | 長さ `<= 4`、103 チェック通過（2 unreachable） |
| `check_sum_neumaier_no_panic` | **SUCCESS** (`--no-overflow-checks`) | **0.316s** | 長さ `<= 4`、パニック不在・境界安全性 |

## 保証範囲（4 区分）

- **Proved（証明済み、`sorry` ゼロ）**:
  - `MiniFiat/Proofs.lean`（`Int` モデル、全入力・全次数 `n`・任意スライス長）:
    - Phase 1: `evalInt_hornerStep`, `evalInt_buildHornerFold_eq_foldl`, `evalInt_polyHornerFmaIR_eq_polyHornerIR`, `evalInt_polyHornerIR_eq_spec`, `evalInt_polyHornerIR_eq_direct`、負例 `neg_reversed_coeffs_bug`, `neg_dropped_const_bug`
    - Phase 2: `evalIntSlice_polyHornerLoopFma_eq_plain`, `evalIntSlice_polyHornerLoop_eq_spec`, `evalIntSlice_polyHornerLoop_eq_direct`, `evalIntSlice_polyHornerLoop_empty`、負例 `neg_reversed_loop_bug`、`evalBool_signChangeIR_eq_spec`、`evalBool_naiveProduct_eq_spec_on_int`
    - Phase 3: `evalSumInt_sumNaive_eq_spec`, `evalSumInt_sumLanes4_eq_spec`, `evalSumInt_sumNeumaier_eq_spec`, `evalSumInt_sumNeumaierLanes4_eq_spec`, `evalSumInt_all_variants_eq`（`Int` 上では全 4 変種が等価であることの明示）
  - `lean-floatlib/MiniFiatFloat.lean`（`FloatLib` `Binary64`、`float_decide`）:
    - `signChangeIR` 正例 10 件（`-0.0`, `±1e-200`, `±1e-300`, `±5e-324`, `+Inf`/`-Inf`, `qNaN`）
    - `signChangeNaiveProductBugIR` アンダーフロー負例 3 件、`signChangeSignBitOnlyBugIR` 負例 2 件
    - `polyHornerIR` / `polyHornerLoopIR`（FMA 有無）正例 4 件・負例 3 件
    - `sumNaiveIR` 桁落ち負例 2 件（`[1.0, 1e100, 1.0, -1e100] -> 0.0`, `[1e16, 1, 1, 1, 1, -1e16] -> 0.0`）
    - `sumNeumaierIR` / `sumNeumaierLanes4IR` 正確復旧正例 4 件（`-> 2.0`, `-> 4.0`）
    - 汎用仕様定理 `evalFloat64_add_eq_spec`（`ExecFloat.Proof.add_eq_spec`）
  - `src/lib.rs` `#[cfg(kani)]`（CBMC 6.11.0）:
    - `sign_change` の全 $2^{128}$ ビットパターン仕様一致・対称性・非反射性、負例反例検出、有界長 `poly_horner` / `sum_neumaier` のパニック不在
- **Tested（テスト済み）**:
  - `verify.py` で [`../common/vectors/`](../common/vectors/) の **正例 50/50 通過、負例 12/12 検出**
  - `cargo test` で単体テスト 5/5 通過
- **Assumed（仮定 / 残る TCB）**:
  - `CodegenRust.lean`（IR → pure Rust 文字列出力器）の健全性
  - `rustc` / LLVM と CPU 命令（`vfmadd` 等）の実装
  - `FloatLib` と CBMC 6.11.0 の IEEE 754 モデル
  - 任意長配列に対する `f64` 丸め誤差境界の全称定理（現状は具体値 `float_decide`＋`verify.py` で検証）
- **Out of scope（対象外）**:
  - `Estrin`、`dot_*`（内積）の IR 化
  - `bisect` の高階クロージャ、SIMD intrinsics、`unsafe` ポインタ演算

## 実装中に遭遇した摩擦・注意点

### Phase 1〜2
1. **Lean 4 の `import` 配置**: doc コメント（`/-! ... -/`）より前に `import` を置く必要がある。
2. **`simp` の再帰上限**: `foldr_horner_append_singleton` と `List.foldr_append` を同時に `simp` に渡すとループするため `rw` で段階的に書いた。
3. **未使用引数判定の誤検出**: 文字列 `"x"` 検索が `0x...` に誤反応したため、AST 走査の `usesVar` / `usesCoeff` に修正。
4. **`unused_parens` 警告**: 最外周だけ括弧を外す `emitExprRustTop` を追加して警告 0 を達成。
5. **doc コメント内の `+/-Inf`**: `/-` がネストしたコメント開始と解釈されたため `+Inf`/`-Inf` に変更。
6. **`Int` モデルでは `sign_change` の負例を区別できない**: `evalBool_naiveProduct_eq_spec_on_int` で明示し、Phase 4（`FloatLib`）と `verify.py` / `Kani` で補完した。

### Phase 3〜5
7. **相互再帰 `mutual` と doc コメント**: Lean 4 では `mutual` ブロックの手前ではなく、ブロック内の各 `def` の直前に doc コメントを置く必要がある。
8. **`let rec` の名前衝突**: `evalSumInt` の 2 つの分岐でどちらも `let rec go` と書くと重複宣言エラーになるため、`goLanes4` / `goNeumaier4` に分けた。
9. **`FloatLib` の `isNeg` 名と `mutual` 簡約**: `ExecFloat.Binary.isNeg` は存在せず `((ExecFloat.Binary.toBits64 ...) >>> 63) == 1` を使用。`evalFloat64` は `where evalBool64` による相互再帰のため `show` ではなく `rw [evalFloat64]` が必要だった。
10. **`lean-floatlib` のビルド時間**: コア `lean/` と分離し、`02-floatlib/lean/.lake/packages` をシンボリックリンクで再利用することで、10,167 ジョブのビルドを **7.34s**（初回 Mathlib ビルド 6m31s を回避）で完了した。
