# lean-rust-lab

このドキュメントは [README.md](README.md) の日本語ミラーです。

**pure Rust の数値計算（`f64`）** と **Lean 4 の形式検証** の複数のアプローチを、同じ題材で横並びに比較する実験リポジトリです。

[`thole`](../thole) で実装済みの小さな関数を題材に、次の観点を実測・比較します：

- Rust コードがどれくらい自然・イディオマティックに書けるか
- 高速化・改善（FMA、SIMD、演算順序変更、アルゴリズム改良）の自由度がどれくらい残るか
- 開発体験（環境構築の重さ、ビルド／証明時間、1 行修正したときの追従コスト、AI エージェントの扱いやすさ）
- **Proved / Tested / Assumed / Out of scope** の内訳
- 共通ベンチマークでの実行性能

## 題材（`thole` より）

まずは `thole-roots` から 2 つに絞って全方式を一周させます：

1. **小（純粋ヘルパー）**: `sign_change(u: f64, v: f64) -> bool`
   - 元コード：`thole/crates/thole-roots/src/bracket.rs`
   - クロージャなし・ループなし。`-0.0`、`±1e-200`（積のアンダーフロー回避）、`Inf` などの `f64` 特有の境界を確認しやすい。
2. **中（実アルゴリズム）**: `bisect(f: impl FnMut(f64) -> f64, a: f64, b: f64, options: &Options) -> Result<Root, Error>`
   - 元コード：`thole/crates/thole-roots/src/bisection.rs`
   - 本体約 45 行。クロージャ、`f64::midpoint`、ループ停止性、`Result` エラー処理で各アプローチの差が出やすい。

余裕ができたら `brent`（除算が入る）やケプラー方程式（$E - e\sin E - M = 0$、超越関数）を拡張題材に追加します。

## 比較するアプローチ

| ディレクトリ | 方式 | 概要 |
|---|---|---|
| [`01-oracle/`](01-oracle/) | **Baseline（`thole` 現行方式）** | 手書き Lean 4 仕様・証明 ＋ pure Rust ＋ 別プロセス `thole-oracle`（`bound` / 不変量を主ゲート、必要に応じて `spec`） |
| [`02-floatlib/`](02-floatlib/) | **Lean 4 ＋ `FloatLib`** | `01-oracle` をベースに、自前の `f64` モデルや仮定の丸め誤差境界を `FloatLib`（`float_decide` / `interval` / `roundoff`）に置き換える |
| [`03-hax-aeneas/`](03-hax-aeneas/) | **Rust → Lean 抽出** | `cargo hax into lean` / `Charon` + `Aeneas`（必要に応じて `Keal`）で Rust から Lean 4 へ直接抽出 |
| [`04-lean-to-rust/`](04-lean-to-rust/) | **Lean 4 → pure Rust 生成** | Lean 4（＋ `FloatLib`）で書いて証明し、依存ゼロの pure Rust（`f64`）を生成 |
| [`05-kani/`](05-kani/) | **任意：`Kani`** | `NaN` / `Inf` / アンダーフロー / パニック不在の有界モデル検査ハーネス |

共通の参照値・負例テスト・ベンチマークは [`common/`](common/) に置きます。

## 比較表（随時更新）

| 方式 | Rust コードの自然さ | 最適化の自由度 | 環境構築 / DX | 保証の強さ | メモ |
|---|---|---|---|---|---|
| `01-oracle` | 未測定 | 未測定 | 未測定 | 未測定 | `thole` からの基準コピー |
| `02-floatlib` | 未測定 | 未測定 | 未測定 | 未測定 | |
| `03-hax-aeneas` | 未測定 | 未測定 | 未測定 | 未測定 | |
| `04-lean-to-rust` | 未測定 | 未測定 | 未測定 | 未測定 | |
| `05-kani` | 未測定 | 未測定 | 未測定 | 未測定 | 境界ケース補完 |

## 保証範囲テンプレート

各アプローチの README に、以下 4 区分を必ず書きます：

- **Proved（証明済み）**: Lean カーネルで検証済み（`sorry` なし）
- **Tested（テスト済み）**: オラクル・`proptest`・参照値テストで確認（証明ではない）
- **Assumed（仮定）**: 文献やツールチェーンに依存して仮定した性質
- **Out of scope（対象外）**: 例：`NaN`、`Inf`、オーバーフロー、超越関数

## 進め方の方針

- 各アプローチのディレクトリを**独立**させ、ツールチェーンの衝突を避ける。
- **詰まった点・失敗例を正直に記録する**（抽出できなかった Rust 構文、丸めで落ちたチェック、証明に掛かった時間など）ことがこのリポジトリの一番の価値。
- 各方式に最低 1 つ、**わざと壊した結果が落ちる負例テスト**を入れる。
