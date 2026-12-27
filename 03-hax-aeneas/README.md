# 03-hax-aeneas

Rust → Lean 4 抽出アプローチとして、以下の**両方**を試して比較します。

1. `cargo hax into lean`
2. `Charon` + `Aeneas`（必要に応じて `Keal` を併用）

- 題材：`sign_change` / `bisect` / `poly_eval` / `sum_dot`
- 共通テスト：`../common/vectors/` を相対パスで参照

## 測定観点

- 抽出を通すために Rust コードをどれだけ書き換える必要があるか（`impl FnMut`, `f64::midpoint`, `loop`, `Result`, スライスループ, `mul_add`, 複数レーン和, SIMD）
- 抽出制約による**実行性能への影響**（手書き最適化版と比較してどれだけ落ちるか）
- ツールチェーンのバージョン固定の難しさ（`rustc`, `hax`, `charon`, `aeneas`, `lean`, `mathlib`）
- `f64` 演算がどこまで Lean 側へ翻訳され、何がギャップ（Assumed / Out of scope）に残るか
- 負例テスト：壊した実装の抽出結果で定理が破れる／検査が落ちること

## 測定結果

### A. `cargo hax into lean`
- **環境・ツールチェーン**: 未測定
- **実行性能・最適化の自由度**: 未測定
- **Rust コードへの制約**: 未測定
- **ビルド／証明時間**: 未測定
- **Proved / Tested / Assumed / Out of scope**: 未測定
- **詰まった点・失敗例**: 未測定

### B. `Charon` + `Aeneas`
- **環境・ツールチェーン**: 未測定
- **実行性能・最適化の自由度**: 未測定
- **Rust コードへの制約**: 未測定
- **ビルド／証明時間**: 未測定
- **Proved / Tested / Assumed / Out of scope**: 未測定
- **詰まった点・失敗例**: 未測定
