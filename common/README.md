# common

全アプローチで共有するテストベクター・負例テスト・ベンチマーク入力を置きます。各アプローチからはコピーせず、**相対パス**（例：`../common/vectors/...`）で参照します。

## ファイル構成

- [`vectors/sign_change.json`](vectors/sign_change.json) — `sign_change(u, v)` の境界ケース（`-0.0`, `+0.0`, `±1e-200`, `±1e-300`, `±2.0`, `±Inf`, `NaN`）と負例
- [`vectors/bisect.json`](vectors/bisect.json) — `bisect` の参照ケース（`x^2 - 2 = 0`, 端点一致, `max_iter` 到達, 符号変化なしエラー）と負例
- [`vectors/poly_eval.json`](vectors/poly_eval.json) — 性能枠 A：`poly_eval`（Horner 法 vs Estrin 法 / FMA）の参照係数・評価点・負例
- [`vectors/sum_dot.json`](vectors/sum_dot.json) — 性能枠 B：`sum_dot`（単純和 vs Neumaier 補正和 / 複数レーン和・内積）の桁落ちケース・参照値・負例

## 浮動小数点の比較方針

- 厳密比較が必要なテストケースでは、必要に応じて IEEE 754 `f64` の 16 桁 hex ビットパターン（`f64::to_bits()`）を併用する。
- `NaN` や `±Inf` は JSON で表現できないため、文字列（`"NaN"`, `"Infinity"`, `"-Infinity"`, `"-0.0"`）で格納する。
- 任意拡張（`brent` やケプラー方程式 $E - e\sin E - M = 0$）は 4 題材を一周した後に追加する。
