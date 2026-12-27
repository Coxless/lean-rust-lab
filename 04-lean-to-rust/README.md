# 04-lean-to-rust

逆方向アプローチとして、**既存ツールのみ**を用いて Lean 4 から Rust（`f64`）コードを生成し、可読性・依存性・実行性能・最適化自由度を測定した（独自トランスパイラは作成していない）。

- 検討・実測した既存ツール：[**`conao3/lean-leanfran` (`leanfran v0.29.0`)**](https://github.com/conao3/lean-leanfran)
  - Lean 4 の中間表現（`Lean.IR`）を Rust ソースコードへ変換する既存ツール（crates.io 公開済み、`leanfran` ランタイム依存）
  - 題材：`sign_change`（＋ 対照群 `sign_change_int64`）、`poly_eval`（Horner）、`sum_dot`（単純和・Neumaier 補正和）
  - 注：`bisect` の高階クロージャと `FloatLib` の依存解決は本実験では対象外とし、まず `Float` / `Array Float` の純粋関数で実行性能と依存性を実測した

## ファイル構成

- `lean/lean-toolchain` — `leanprover/lean4:v4.35.0`（`leanfran v0.29.0` 要求バージョン）
- `lean/lakefile.toml` / `lean/Subjects.lean` — 32 行の Lean 4 題材定義
- `generated/subjects.rs` — `leanfran` が生成した Rust モジュール（**5,623 行**）
- `Cargo.toml` / `src/lib.rs` / `src/main.rs` — 機能確認・負例テスト・性能ベンチマーク（`leanfran = "0.29.0"` 依存）

## 実行コマンド

```bash
# Lean 4.35.0 でビルドし、leanfran で Rust モジュールを生成
cd lean
lake build
mkdir -p ../generated
leanfran --lang rust module generate \
  --module-name Subjects \
  --search-path .lake/build/lib/lean \
  --output-file ../generated/subjects.rs \
  --output text

# 生成された Rust をビルド・実行（ベンチマーク含む）
cd ..
cargo run --release
```

## 測定結果

- **環境・ツールチェーン**:
  - `leanfran v0.29.0`（Lean `4.35.0` 固定）
  - `rustc 1.100.1` / `cargo 1.100.1`
- **生成／ビルド時間**:
  - `leanfran --lang rust module generate`: **0.242s**（117 関数、43 extern、0 skipped、**5,623 行**の Rust を出力）
  - `cargo run --release`（依存 crate 66 個取得・コンパイル込み）: **13.17s**（うちコンパイル **9.37s**、**警告 1,424 件**）
- **生成 Rust の品質／制約**:
  - **依存ゼロではない**: `use ::leanfran::runtime as rt;` が必須（`rt::Obj`, `rt::PanicFrame`, `rt::lean_box`, `rt::lean_unbox_float`, `rt::check_pending_panic()` を大量に使用）。
  - **可読性・保守性が低い**: 32 行の Lean から **5,623 行**の `unsafe` な状態機械コード（`'body: loop { match __blk { ... } }`）が生成され、Rust 2024 edition では `E0133`（`unsafe_op_in_unsafe_fn`）警告が **1,424 件**出た。
  - **API 制約**: 公開関数は `&[f64]` ではなく所有権付きの `Vec<f64>` を要求する（`pub fn sum_neumaier(xs: Vec<f64>) -> f64`）。
  - **細かい最適化の自由度**: **ほぼ皆無**。FMA / SIMD / 4 レーン分割 / ループアンローリングを手動で入れる余地はなく、生成コードを直接編集すると Lean との対応が失われる。

### 実行性能比較（手書き pure Rust `01-oracle` vs `leanfran` 生成 Rust）

| 題材・サイズ | `01-oracle`（通常） | `01-oracle`（最適化版） | `leanfran` 生成 Rust | 速度比（vs 通常 / vs 最適化版） |
|---|---|---|---|---|
| `poly_horner` deg 8 | 4.99 ns | 2.56 ns (`horner_fma` native) | **162.00 ns** | **32.5x 低速** / **63.3x 低速** |
| `poly_horner` deg 16 | 9.23 ns | 8.55 ns (`horner_fma` native) | **263.90 ns** | **28.6x 低速** / **30.9x 低速** |
| `poly_horner` deg 64 | 67.38 ns | 32.98 ns (`horner_fma` native) | **970.33 ns** | **14.4x 低速** / **29.4x 低速** |
| `poly_horner` deg 256 | 390.73 ns | 180.01 ns (`horner_fma` native) | **3,648.88 ns** | **9.3x 低速** / **20.3x 低速** |
| `sum_naive` len 64 | 30.12 ns | 6.58 ns (`sum_lanes4` native) | **896.09 ns** | **29.7x 低速** / **136.2x 低速** |
| `sum_neumaier` len 64 | 79.78 ns | 51.35 ns (`neumaier_lanes4` native) | **2,272.59 ns** | **28.5x 低速** / **44.3x 低速** |
| `sum_naive` len 1024 | 839.26 ns | 185.13 ns (`sum_lanes4` native) | **12,453.63 ns** | **14.8x 低速** / **67.3x 低速** |
| `sum_neumaier` len 1024 | 1,294.83 ns | 645.90 ns (`neumaier_lanes4` native) | **32,835.95 ns** | **25.4x 低速** / **50.8x 低速** |
| `sum_naive` len 16384 | 13,809.48 ns | 3,406.21 ns (`sum_lanes4` native) | **231,329.34 ns** | **16.8x 低速** / **67.9x 低速** |
| `sum_neumaier` len 16384 | 20,399.62 ns | 10,487.93 ns (`neumaier_lanes4` native) | **559,082.84 ns** | **27.4x 低速** / **53.3x 低速** |

> 注：`leanfran` の公開 API は `Vec<f64>` を値渡しで受け取るため、ベンチマーク呼び出し側で `clone()` のコストが含まれている。ただしそれを差し引いても、ループ内部の `rt::Obj` ボクシング／アンボクシング・参照カウント操作・毎ステップの `rt::check_pending_panic()` により桁違いのオーバーヘッドが生じる。

## 保証範囲（4 区分）

- **Proved（証明済み）**: なし（`04-lean-to-rust` では生成・実行性能・API 制約の実測を優先し、Lean 側の定理証明は `01-oracle` / `02-floatlib` で実施）
- **Tested（テスト済み）**:
  - `sign_change`（`-0.0`, `±1e-200`, `±1e-300`, `NaN`, `Inf`）、`poly_horner`（`[1,2,3,4], x=2 -> 49.0`）、`sum_neumaier`（桁落ちケース `-> 2.0`）が生成 Rust で正しく動作することを確認
  - 負例：`sum_naive` が桁落ちケース `[1.0, 1e100, 1.0, -1e100]` で `0.0` を返すことを確認
- **Assumed（仮定）**:
  - `leanfran` による `Lean.IR` → Rust 変換の健全性
  - `leanfran-runtime` の `rt::lean_float_*` と IEEE 754 `f64` の一致
- **Out of scope（対象外）**:
  - 依存ゼロ（`std` のみ）の pure Rust 出力（`leanfran v0.29.0` では不可）
  - `FloatLib` の `Binary64` 証明付きコードからの高速 Rust 直接生成
  - `bisect` の高階クロージャ

## 詰まった点・失敗例（正直な記録）

1. **「依存ゼロ」は未達**: `leanfran v0.29.0` の生成コードは `leanfran-runtime` クレート必須（Cargo 解決で 66 パッケージがロックされた）。
2. **Lean バージョン固定**: `leanfran v0.29.0` は `Lean 4.35.0` 専用で、`01-oracle` (`4.37.1`) や `02-floatlib` (`4.37.0`) と異なるツールチェーンが必要だった。
3. **`--search-path` 必須**: `lake build` 後に `--search-path .lake/build/lib/lean` を明示しないと `leanfran: no .olean for Subjects in the search path`（終了コード 254）で失敗した。
4. **Rust 2024 警告爆発**: 生成コードに対して `unsafe_op_in_unsafe_fn` 警告が **1,424 件**発生した。
5. **性能差が最大 136 倍**: 数値計算ホットパス（特に SIMD / FMA / アキュムレータ分割が効く題材）にはそのまま採用できない。
