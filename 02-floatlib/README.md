# 02-floatlib

`01-oracle` をベースに、[lean-dojo/FloatLib](https://github.com/lean-dojo/FloatLib) を組み込み、自前の `f64` 算術モデルや仮定していた IEEE 754 個別挙動を **`FloatLib` の `Binary64` + `float_decide` タクティク**へ置き換えて検証した。

- 題材：`sign_change` / `poly_eval`（Horner、FMA）/ `sum_dot`（単純和 vs Neumaier 補正和）
- 共通テストとの対応：[`../common/vectors/`](../common/vectors/) の IEEE 754 `f64` ビット列をそのまま `ExecFloat.Binary.ofBits64` で読み込み、Lean カーネル内で直接証明
- `01-oracle` で **Assumed / Tested** に置いていた IEEE 754 演算の厳密性（`-0.0`、`±1e-200`、`±1e-300`、最小非正規化数 `±5e-324`、`±Inf`、`NaN`、桁落ち、FMA 演算結果）が **Proved（カーネル検証済み）** へ昇格した

## ファイル構成

- `lean/lean-toolchain` — `leanprover/lean4:v4.37.0`（FloatLib `main` 固定）
- `lean/lakefile.lean` — `require FloatLib from git "https://github.com/lean-dojo/FloatLib.git" @ "main"`
- `lean/FloatLibLab.lean` — `Binary64` 証明（**`sorry` ゼロ・警告ゼロ**）

## 実行コマンド

```bash
cd lean
lake update      # FloatLib + mathlib4 + キャッシュ 9,211 ファイル取得
lake build       # 初回フルビルド 6m31s / 増分ビルド 4.48s
```

## 測定結果

- **環境・ツールチェーン**:
  - Lean: `leanprover/lean4:v4.37.0`
  - `FloatLib`: commit `fdbbf09499c5693bbbdb49c3d3e32ec414521a89`（依存する `mathlib4` commit `b19a33db3379b26e9dd8e640ee93c4f0548fca0a`）
- **ビルド／証明時間**:
  - `lake update`（Mathlib キャッシュ 9,211 ファイル取得含む）: **1m31s**
  - 初回 `lake build`（FloatLib 含む 10,163 ジョブ、16 コア）: **6m31.66s**
  - 増分 `lake build`（`FloatLibLab.lean` の再検証のみ）: **4.48s**
- **実行性能・最適化の自由度**: **最高（制約ゼロ）**。`01-oracle` と同じく Rust 実装は完全に分離されているため、`mul_add`（FMA）/ Estrin / 4 レーン分割 / SIMD の自由度は 100% 維持される（実行性能は [`01-oracle/README.md`](../01-oracle/README.md) と同一）。
- **Rust コードへの制約**: **なし**。

### `FloatLibLab.lean` でカーネル検証された定理一覧（`sorry` ゼロ）

| 題材 | 定理 | 内容 |
|---|---|---|
| `sign_change` | `sc_neg_pos` 他 12 定理 | `-0.0`, `±1e-200`, `±1e-300`, `±5e-324`, `±Inf`, `NaN` の全境界を `float_decide` で証明 |
| `sign_change`（負例） | `sc_naive_underflow_1e200_bug` 他 2 定理 | `(u * v) < 0.0` が `±1e-200` / `±1e-300` / `±5e-324` で実際にアンダーフローして `false` を返すことを**カーネルで証明** |
| `poly_eval` | `poly_cubic_horner`, `poly_cubic_horner_fma` | `Binary64` での Horner / FMA 評価が `49.0` になることを証明 |
| `poly_eval`（負例） | `poly_cubic_reversed_bug` | 係数逆順バグが `26.0` を返すことを証明 |
| `sum_dot` | `sum_neumaier_cancellation_exact` | `[1.0, 1e100, 1.0, -1e100]` の Neumaier 補正和が厳密に `2.0` になることを証明 |
| `sum_dot`（負例） | `sum_naive_cancellation_bug` | 単純和が桁落ちして `0.0` を返すことを証明 |
| 汎用仕様 | `add64_eq_ieee_spec` | 任意の `a b : Binary64` で `+` が `ExecFloat.Spec.add`（丸め・符号付き零・NaN 規則含む）と一致 |

## 保証範囲（4 区分）

- **Proved（証明済み）**:
  - 上記の IEEE 754 `Binary64` **具体値・負例定理**（Lean カーネルで `float_decide` 検証、`native_decide` 不使用、`sorry` ゼロ）。位置づけとしては「**カーネル検証されたリグレッションテスト**」であり、任意入力に対する全称命題ではない点に注意。
  - `ExecFloat.Proof.add_eq_spec` を経由した全 `Binary64` 入力に対する加算仕様一致（全称定理）。
- **Tested（テスト済み）**:
  - Rust 実装と `FloatLib` 仕様の突合せ（`01-oracle` のテスト・オラクルと共通）
- **Assumed（仮定）**:
  - **Rust 実装と Lean `Binary64` 定義の対応**: Rust の `f64` コードが `FloatLibLab.lean` の定義と一致すること自体は機械証明されていない（別プロセス検証または `05-kani` で補完）
  - `FloatLib` が前提とする信頼基盤（`FloatLib/TRUST.md`）
- **Out of scope（対象外）**:
  - `signChange64` の対称性・非反射性等の独自全称定理、および `poly_eval` / `sum_dot` の任意長・任意入力に対する `roundoff mixed theorem` 形式の記号的丸め誤差境界の完全導出（ライブラリ側には `ExecFloat.Proof.*` や `FloatLib.Tactic.Roundoff` が存在する）
  - `bisect`（`f64::midpoint` の全入力停止性証明を含む）と `poly_estrin` / `sum_lanes4`
  - 超越関数（ケプラー方程式等）

## 詰まった点・失敗例（正直な記録）

1. **初回ビルドが重い**: `01-oracle` の Lean ビルドが **0.96s** だったのに対し、`02-floatlib` は `mathlib4` を引き込むため `lake update` **1m31s** + 初回 `lake build` **6m31s**（10,163 ジョブ）を要した。ただし一度ビルドすれば増分ビルドは **4.48s** に収まる。
2. **Lean バージョン差**: `01-oracle` が `leanprover/lean4:v4.37.1` であるのに対し、`FloatLib` は `leanprover/lean4:v4.37.0` にピン留めされていた（ディレクトリ分離のおかげで衝突回避）。
3. **API 名の調査コスト**: `ExecFloat.Binary.ofBits` ではなく `ExecFloat.Binary.ofBits64` が正しかった。
4. **doc comment 内の `+/-` トラップ**: `/-- ... +/-0.0 ... -/` と書くと Lean 4 のネストコメント規則により `/-` がコメント開始と解釈され `unterminated comment` エラーになった。
