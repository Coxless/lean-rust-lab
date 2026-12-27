# lean-rust-lab

このドキュメントは [README.md](README.md) の日本語ミラーです。

**pure Rust の数値計算（`f64`）** と **Lean 4 の形式検証** の複数のアプローチを、同じ題材で横並びに比較した実験リポジトリです。

主な評価軸は **実行性能** と、厳密性を保ちながら細かい最適化（FMA、SIMD、演算順序変更、アキュムレータ分割、アルゴリズム改良など）を行える **最適化の自由度** です。

## 題材

以下の 4 つの数値計算関数を各方式で比較します。

1. **`sign_change(u: f64, v: f64) -> bool`** — 2 値の異符号判定（`-0.0`・極小値・`±Inf` などの境界値テスト）
2. **`bisect(f: impl FnMut(f64) -> f64, a: f64, b: f64, options: &Options) -> Result<Root, Error>`** — 二分法（クロージャ・`f64::midpoint`・ループ停止性・エラー処理）
3. **`poly_eval`** — 多項式評価（Horner 法 / Estrin 法、FMA あり・なしの速度差と丸め誤差）
4. **`sum_dot`** — 総和・内積（単純和 / Neumaier 補正和・複数アキュムレータの速度差と精度）

## 比較するアプローチ

| ディレクトリ | 方式 | 概要 |
|---|---|---|
| [`01-oracle/`](01-oracle/) | **Baseline（オラクル方式）** | 手書き Lean 4 仕様・証明 ＋ pure Rust ＋ 別プロセスオラクル（`bound` / 不変量を主ゲート、必要に応じて `spec`） |
| [`02-floatlib/`](02-floatlib/) | **Lean 4 ＋ `FloatLib`** | `01-oracle` をベースに、自前の `f64` モデルや丸め誤差の仮定を `FloatLib`（`float_decide` / `interval` / `roundoff`）に置き換えた方式 |
| [`03-hax-aeneas/`](03-hax-aeneas/) | **Rust → Lean 抽出** | `cargo hax into lean` と `Charon` + `Aeneas` の両方で抽出を検証 |
| [`04-lean-to-rust/`](04-lean-to-rust/) | **Lean 4 → pure Rust 生成** | 既存ツール（`leanfran v0.29.0`）を使い、Lean 4 から Rust（`f64`）コードを生成 |
| [`05-kani/`](05-kani/) | **`Kani`（補完）** | `NaN` / `Inf` / アンダーフロー / パニック不在の有界モデル検査ハーネス |
| [`06-mini-fiat-ir/`](06-mini-fiat-ir/) | **極小 IR → pure Rust 生成** | Lean 4 の型付き極小 IR から証明（`Int` + `FloatLib`）と依存ゼロ・`unsafe` ゼロの pure Rust を直接生成 |

共通の参照値・負例テスト・ベンチマーク入力は [`common/`](common/) にまとめています。

## 比較表（実測結果）

技術記事ドラフトは [`ARTICLE.ja.md`](ARTICLE.ja.md) を参照してください。

### 4 題材 × 6 方式の対応マトリクス

| 題材 | `01-oracle` | `02-floatlib` | `03-hax-aeneas` | `04-lean-to-rust` | `05-kani` | `06-mini-fiat-ir` |
|---|---|---|---|---|---|---|
| `sign_change` | ○（`Int` 証明＋`Dyadic` / `Float` 照合） | ○（具体値 `float_decide`） | ×（`f64` 定数で失敗。対照 `i64` は ○） | ○（生成・実行可。低速） | ○（全 $2^{128}$ ペア網羅、0.11s） | ○（`Int`＋`FloatLib`＋Kani 全 $2^{128}$ ペア 0.043s） |
| `bisect` | ○（`Int` 不変量証明＋オラクル） | ×（未実装） | ×（ループ早期 `return` 未対応） | ×（高階クロージャ未検証） | △（`\|x\| x`, `max_iter <= 4` のみ） | ×（対象外） |
| `poly_eval` | ○（Horner/Estrin, FMA 有無＋`Int` 証明） | △（Horner/FMA の具体値 `float_decide`） | ×（`f64` 定数で失敗） | △（Horner のみ。9〜63x 低速） | △（有界長・パニック不在のみ） | ○（Horner/FMA 固定 & ループ＋`Int`＋`FloatLib`＋Kani） |
| `sum_dot` | ○（naive/Neumaier/lanes4＋`Int` 証明） | △（sum 具体値 `float_decide`＋`add_eq_spec`） | ×（`f64` 定数で失敗） | △（sum のみ。14〜142x 低速） | △（有界長・長さ検査のみ） | △（sum 4 変種＋`Int`＋`FloatLib`＋Kani。`dot` 未実装） |

### 総合比較

| 方式 | 実行性能・最適化の自由度 | Rust コードの自然さ | 環境構築 / DX | 保証の強さ | メモ |
|---|---|---|---|---|---|
| [`01-oracle`](01-oracle/) | **最高（制約ゼロ）**：native FMA で `poly_horner_fma` 2.56ns（deg 8）、`sum_lanes4` 6.58ns（len 64） | **最高**：依存ゼロの自然な pure Rust（`impl FnMut`, `midpoint`, `mul_add`, `chunks_exact`） | **良好**：Lean `4.37.1` ビルド **0.96s**、外部依存 0 | **中**：`Int` モデル代数・不変量証明（`sorry` 0）＋厳密 `Dyadic` 別プロセス検証（58 件・負例 8/8）。Rust↔Lean 対応・`f64` 誤差境界は未証明 | **実行性能・最適化自由度を優先するホットパス向け** |
| [`02-floatlib`](02-floatlib/) | **最高（制約ゼロ）**：Rust 実装は `01-oracle` と完全分離 | **最高**：同上 | **重め**：初回 `lake update` **1m31s** + `lake build` **6m31s**（10,163 ジョブ）。増分 **4.48s** | **強（IEEE 754 具体値＋加算仕様）**：`Binary64` + `float_decide` で `-0.0`/`±1e-200`/`±5e-324`/桁落ち/負例を Lean カーネル検証（`sorry` 0）。独自全称定理は未導出 | カーネル検証リグレッションテスト＋`ExecFloat.Proof.add_eq_spec` |
| [`03-hax-aeneas`](03-hax-aeneas/) | **不可（`f64` 未対応）**：抽出が `sorry` スタブで失敗 | **極小**：`f64` 定数・乗算・ループ内早期 `return`・`#[derive(Debug)]` が不可 | **難**：nightly 固定（`rustc 1.102.0-nightly`）、`--preset=aeneas` 必須 | **整数のみ可**：対照群 `sign_change_i64` は 0.32s で正常抽出。全 `f64` 関数は失敗 | `hax 0.5.1` は内部で `Charon`+`Aeneas` を呼ぶ。整数中心のロジック向き |
| [`04-lean-to-rust`](04-lean-to-rust/) | **低（9〜142x 低速）**：`poly_horner` deg 8 = 160ns、`sum_naive` len 64 = 932ns（うち `Vec::clone()` は 0.2%〜4.0%） | **低**：32 行 Lean → **5,623 行** `unsafe` 生成（`Vec<f64>` 必須、警告 1,424 件） | **中**：`leanfran v0.29.0`（Lean `4.35.0`）、生成 **0.24s**。66 crate 依存 | **中**（構造上 Lean 側証明を保持可能。本実験では未実施） | 依存ゼロ出力は不可。`rt::Obj` ボクシングが支配的（96%〜99.8%）。速度非重視・Lean 定義の流用向き |
| [`05-kani`](05-kani/) | **高（実行時ゼロ負荷）**：本番コード無改修（`#[cfg(kani)]` 分離） | **高**：`impl FnMut`, `midpoint`, スライスもそのまま検査可能 | **良好**：導入 **36s**。`sign_change` **0.11s**、有界ループ **1〜25s** | **強（境界・網羅）**：全 $2^{128}$ 通りの `(f64, f64)` ペアで `sign_change` 完全検証＋負例反例検出 | **境界値・パニック不在の網羅検査に向く** |
| [`06-mini-fiat-ir`](06-mini-fiat-ir/) | **最高（0.67x〜1.05x）**：native で `poly_horner_fma` deg 8 = **2.35ns**（アンロール 2.10ns）、`sum_neumaier_lanes4` は全サイズで `01-oracle` 比 **0.85x〜0.94x** | **高**：依存ゼロ・コード上 `unsafe` ゼロ・警告ゼロの pure Rust（**181 行**）を直接出力 | **良好**：コア Lean `4.37.0` ビルド **0.84s**（生成 **0.00s**）、`lean-floatlib` **7.34s** | **強（同一 AST で多層検証）**：`Int` 証明＋`FloatLib` `Binary64` `float_decide`（`sorry` 0）＋Kani（`sign_change` **0.043s**）＋`verify.py` 50 正例 / 12 負例 | `CodegenRust.lean` と任意長丸め誤差境界のみ未証明 |

## 各方式の使い分け（特徴と向いているケース）

要件に応じて、以下の使い分け（または組み合わせ）が現実的です。

| 方式 | 向いているケース | 特徴・注意点 |
|---|---|---|
| **[`01-oracle/`](01-oracle/)** | 実行性能と最適化の自由度を最優先したいとき（新しい最適化の試行錯誤・`bisect` など制御フロー込みの関数） | 依存ゼロの pure Rust に手を加えず、軽量な別プロセス `Dyadic` オラクルで検証できる。Rust↔Lean の対応と `f64` 誤差境界は未証明。 |
| **[`02-floatlib/`](02-floatlib/)** | Rust コードを変えずに、IEEE 754（`-0.0`・極小値・桁落ち等）の仕様を Lean カーネルで強く裏付けたいとき | `Binary64` + `float_decide` で具体値・負例をカーネル検証できる。初回ビルドが重い（約 8 分）。 |
| **[`03-hax-aeneas/`](03-hax-aeneas/)** | 浮動小数点を含まない、**整数中心の Rust コード**を Lean に抽出して検証したいとき | 対照群 `sign_change_i64` は 0.32s で抽出成功。今回の `f64` 題材・ループ早期 `return` は失敗した。 |
| **[`04-lean-to-rust/`](04-lean-to-rust/)** | 実行速度がボトルネックにならない非ホットパスで、Lean 側の定義・証明済みロジックをそのまま Rust から呼びたいとき | 66 crate 依存と `rt::Obj` ボクシングにより 9〜142x 低速で `unsafe` 出力になるため、数値計算のホットパスには不向き。 |
| **[`05-kani/`](05-kani/)** | `NaN` / `-0.0` / アンダーフロー / パニック不在など、`f64` の境界条件を機械的に網羅検査したいとき | `#[cfg(kani)]` に閉じ込めるため実行時ゼロ負荷。`sign_change` は全 $2^{128}$ ペアを 0.11s で検証。Lean 証明と補完関係。 |
| **[`06-mini-fiat-ir/`](06-mini-fiat-ir/)** | 繰り返し使う純粋な数値ホットカーネル（多項式・縮約等）で、**実行性能・依存ゼロ・検証の結びつき**を両立したいとき | 型付き極小 IR から証明（`Int`＋`FloatLib`）と `unsafe` ゼロの pure Rust（181 行）を直接生成し、`01-oracle` と同等以上の速度を達成。`CodegenRust.lean` の健全性と任意長誤差境界は未証明で、`bisect` のような高階クロージャ・複雑な制御フローには不向き。 |

## 保証範囲の区分

各アプローチの README では、保証範囲を以下の 4 区分で整理しています。

- **Proved（証明済み）**: Lean カーネルで検証済み（`sorry` なし）
- **Tested（テスト済み）**: オラクル・`proptest`・参照値テストで確認（証明ではない）
- **Assumed（仮定）**: 文献やツールチェーンに依存して仮定した性質
- **Out of scope（対象外）**: 例：`NaN`、`Inf`、オーバーフロー、超越関数

## リポジトリ構成の特徴

- 各アプローチのディレクトリはツールチェーンの衝突を避けるため**独立した環境**になっています。
- 各サブディレクトリの README（日本語）には、手順・バージョン・失敗した箇所・ブロックされた最適化・負例テストの結果まで含めて記録しています。
