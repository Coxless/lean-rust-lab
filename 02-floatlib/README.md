# 02-floatlib

`01-oracle` をベースに、[lean-dojo/FloatLib](https://github.com/lean-dojo/FloatLib) を組み込んで検証します。

- 自前の `f64` 算術モデルや仮定していた丸め誤差境界を、`FloatLib` の IEEE 754 `binary64` バックエンドへ置き換える
- `float_decide` / `interval` / `roundoff` タクティクを `sign_change`, `bisect`, `poly_eval`, `sum_dot` に適用
- **Assumed / Tested** に置いていた項目がどれだけ **Proved** に移せるかを測定する
- 共通テスト：`../common/vectors/` を相対パスで参照

## 測定観点

- 性能枠 A（`poly_eval`）と B（`sum_dot`）で、演算順序変更や FMA の丸め誤差境界が実用時間で証明できるか
- Rust 側の自由度（`mul_add` / 複数アキュムレータ / SIMD）と実行性能
- 負例テスト：丸め誤差境界や符号判定をわざと壊した場合に確実に失敗するか

## 測定結果

- **環境・ツールチェーン**: 未測定
- **実行性能・最適化の自由度**: 未測定
- **Rust コードへの制約**: 未測定
- **ビルド／証明時間**: 未測定
- **Proved / Tested / Assumed / Out of scope**: 未測定
- **詰まった点・失敗例**: 未測定
