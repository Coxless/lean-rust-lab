# 01-oracle（ベースライン）

手書きの Lean 4 仕様・証明 ＋ pure Rust 実装（依存ゼロ）＋ 別プロセスオラクル（`stdin`/`stdout` で 16 桁 hex の IEEE 754 `f64` ビット列をやり取りする構成）をベースラインとして検証した。

- 題材：`sign_change` / `bisect` / `poly_eval`（Horner vs Estrin、FMA あり／なし）/ `sum_dot`（単純和 vs Neumaier 補正和 / 4 レーン・アキュムレータ）
- 共通テスト：[`../common/vectors/`](../common/vectors/) を相対パスで参照（コピーなし）
- 主契約：Lean 4 側の厳密 dyadic 有理数（`Oracle.Dyadic`: `mant * 2^exp`、丸め誤差ゼロ）で誤差上限（`bound`）と不変量を検査し、`sign_change` は `Float` 上の厳密仕様で照合

## ファイル構成

- `Cargo.toml` / `src/lib.rs` — 依存ゼロの pure Rust 実装（負例用バグ実装を含む）
- `src/bin/eval_cli.rs` — 16 桁 hex `f64` 行プロトコルの評価 CLI
- `src/bin/bench.rs` — 性能枠 A（`poly_eval`）・B（`sum_dot`）ベンチマーク
- `lean/lean-toolchain` / `lean/lakefile.toml` — Lean 4.37.1 プロジェクト（外部依存ゼロ）
- `lean/Oracle/Spec.lean` — `Oracle.Dyadic`、代数・不変量定理（**`sorry` ゼロ**）
- `lean/Main.lean` — 別プロセスオラクル実行バイナリ
- `oracle_runner.py` — `../common/vectors/*.json` を読み、Rust `eval_cli` と Lean `oracle` を突き合わせるハーネス

## 実行コマンド

```bash
# Rust 単体テスト & リリースビルド
cargo test && cargo build --release

# Lean 4 オラクルビルド（初回・再ビルドとも約 1 秒）
cd lean && lake build && cd ..

# 別プロセスオラクル検証（正例 + 負例）
python3 oracle_runner.py

# ベンチマーク（デフォルト target と target-cpu=native）
./target/release/bench
RUSTFLAGS="-C target-cpu=native" cargo build --release --bin bench --target-dir target/native
./target/native/release/bench
```

## 測定結果

- **環境・ツールチェーン**:
  - OS: Ubuntu Linux (`x86_64`)
  - CPU: Intel(R) Core(TM) i7-10700F @ 2.90GHz (`fma`, `avx2` 対応)
  - Rust: `rustc 1.100.1 (20ddd0171 2026-11-25)` / `cargo 1.100.1`（外部 crate 依存 0）
  - Lean: `Lean 4.37.1` / `Lake 5.0.0`（Mathlib 等外部依存 0）
- **実行時間・ビルド時間**:
  - Rust `cargo test`: **0.12s**（5/5 passed）
  - Rust `cargo build --release`: **2.07s**
  - Lean 4 `lake build`: **0.96s**（`sorry` ゼロ、警告は `Main.lean:34` の未使用変数 `xHex` のみ）
  - `oracle_runner.py`: **58 チェック通過、負例 8/8 検出、失敗 0**

### 実行性能（Perf A / Perf B）

> 測定方法注記：[`src/bin/bench.rs`](src/bin/bench.rs) による `std::time::Instant` の単発計測値（ウォームアップあり・中央値/標準偏差なし・環境依存の参考値）。
> `poly_estrin` / `poly_estrin_fma` は `STACK_CAP = 64` を超える `deg = 256`（係数長 257）で毎回 `Vec::with_capacity` によるヒープ確保を行っている（そのオーバーヘッド込みでも非 FMA 環境では Horner 比 1.90x 高速）。
> なお `dot_neumaier_lanes4` は本ベースラインでは未実装（`dot_naive`, `dot_lanes4_fma`, `dot_neumaier` のみ比較）。

#### Perf A: `poly_eval`（ns/iter）

| 次数 | 実装 | デフォルト target | `target-cpu=native` (FMA) | 備考 |
|---|---|---|---|---|
| 8 | `poly_horner` | 4.99 | 4.57 | |
| 8 | `poly_horner_fma` | 17.44 | **2.56** | native で **1.79x 高速**（デフォルトでは libm `fma` 呼び出しで 3.5x 低速） |
| 8 | `poly_estrin` | 12.35 | 11.12 | 小次数では buf 初期化コストが勝る |
| 8 | `poly_estrin_fma` | 26.12 | 10.28 | |
| 16 | `poly_horner` | 9.23 | 10.91 | |
| 16 | `poly_horner_fma` | 31.23 | **8.55** | |
| 16 | `poly_estrin` | 16.62 | 15.55 | |
| 16 | `poly_estrin_fma` | 43.60 | 14.31 | |
| 64 | `poly_horner` | 67.38 | 70.01 | |
| 64 | `poly_horner_fma` | 124.48 | **32.98** | native で **2.12x 高速** |
| 64 | `poly_estrin` | **58.51** | 60.34 | 非 FMA 環境でも ILP で Horner を逆転 |
| 64 | `poly_estrin_fma` | 170.20 | 55.02 | |
| 256 | `poly_horner` | 390.73 | 393.30 | |
| 256 | `poly_horner_fma` | 476.31 | **180.01** | native で **2.18x 高速** |
| 256 | `poly_estrin` | **205.17** | 215.64 | 非 FMA で Horner 比 **1.90x 高速** |
| 256 | `poly_estrin_fma` | 653.26 | 207.21 | |

#### Perf B: `sum` & `dot`（ns/iter）

| 要素数 | 実装 | デフォルト target | `target-cpu=native` (FMA/AVX2) | 備考 |
|---|---|---|---|---|
| 64 | `sum_naive` | 30.12 | 30.09 | 桁落ちあり |
| 64 | `sum_lanes4` | **8.23** | **6.58** | naive 比 **4.6x 高速** |
| 64 | `sum_neumaier` | 79.78 | 77.29 | 桁落ちなし |
| 64 | `sum_neumaier_lanes4` | 63.74 | 51.35 | スカラー Neumaier 比 **1.5x 高速** |
| 64 | `dot_naive` | 34.74 | 36.29 | |
| 64 | `dot_lanes4_fma` | 139.01 | **22.02** | native で naive 比 **1.65x 高速** |
| 64 | `dot_neumaier` | 88.47 | 79.14 | |
| 1024 | `sum_naive` | 839.26 | 837.51 | |
| 1024 | `sum_lanes4` | **198.65** | **185.13** | naive 比 **4.5x 高速** |
| 1024 | `sum_neumaier` | 1294.83 | 1245.81 | |
| 1024 | `sum_neumaier_lanes4` | 754.22 | 645.90 | スカラー Neumaier 比 **1.93x 高速** |
| 1024 | `dot_naive` | 845.46 | 855.42 | |
| 1024 | `dot_lanes4_fma` | 2084.90 | **329.86** | native で naive 比 **2.6x 高速** |
| 1024 | `dot_neumaier` | 1326.39 | 1259.87 | |
| 16384 | `sum_naive` | 13809.48 | 13975.20 | |
| 16384 | `sum_lanes4` | **3500.38** | **3406.21** | naive 比 **4.1x 高速** |
| 16384 | `sum_neumaier` | 20399.62 | 19904.92 | |
| 16384 | `sum_neumaier_lanes4` | 11821.58 | 10487.93 | |
| 16384 | `dot_naive` | 14007.32 | 13984.63 | |
| 16384 | `dot_lanes4_fma` | 33182.33 | **5428.73** | native で naive 比 **2.6x 高速** |
| 16384 | `dot_neumaier` | 21382.28 | 20318.19 | |
| 65536 | `sum_naive` | 56824.19 | 55693.54 | |
| 65536 | `sum_lanes4` | **14265.20** | **13958.91** | naive 比 **4.0x 高速** |
| 65536 | `sum_neumaier` | 82433.75 | 80703.88 | |
| 65536 | `sum_neumaier_lanes4` | 48432.44 | 43438.19 | スカラー Neumaier 比 **1.86x 高速** |
| 65536 | `dot_naive` | 55733.38 | 56021.40 | |
| 65536 | `dot_lanes4_fma` | 135116.38 | **23662.73** | native で naive 比 **2.4x 高速** |
| 65536 | `dot_neumaier` | 86612.12 | 81592.14 | |

- **実行性能・最適化の自由度**: **最高（制約ゼロ）**。FMA / Estrin / 4 レーン分割 / Neumaier 補正を自由に入れ替えても、Lean 側オラクルや契約を書き換える必要がなかった。
- **Rust コードへの制約**: **なし**。`impl FnMut`, `f64::midpoint`, `loop`, `Result`, `chunks_exact`, `mul_add` など自然な pure Rust をそのまま書ける。

## 保証範囲（4 区分）

- **Proved（証明済み）**:
  - `Oracle/Spec.lean` にて以下を Lean 4.37.1 カーネルで証明済み（`sorry` ゼロ）：
    - `signChangeInt` の対称性（`signChangeInt_symm`）・非反射性（`signChangeInt_irrefl`）・零入力での `false`・両辺反転不変性・`u * v < 0` との同値性（`signChangeInt_iff_mul_neg`）
    - `bisect_step_preserves_bracket`（厳密整数モデルでの区間符号変化不変量）と `midpoint_halves_width`（幅の半減）
    - `polyHornerFold_eq_polyDirect`、`polyDirect_estrinPair`（Horner / Estrin の数学的等価性）
    - `sumInt_append`、`sumLanes4Int_eq_sumInt`（4 レーン分割総和と逐次総和の数学的等価性）
- **Tested（テスト済み）**:
  - `../common/vectors/*.json` 全ケース（58 チェック）を別プロセス Lean 4 オラクル（厳密 dyadic 有理数 `Oracle.Dyadic`）で照合し全件通過
  - 負例テスト 8/8 を確実に検出（`naive_product_underflow`、`sign_bit_only_neg_zero`、`wrong_root_value`、`ignore_missing_bracket`、`reversed_coeffs_bug`、`dropped_constant_term`、`naive_sum_cancellation_failure`、`dot_length_mismatch`）
- **Assumed（仮定）**:
  - **Rust 実装と Lean モデルの対応**: `src/lib.rs` のコードが `Oracle/Spec.lean` の抽象モデルに従っていること自体は機械証明されていない
  - **有限 `f64` の丸め誤差境界**: `Oracle.Dyadic` は参照値を厳密に計算できるが、`poly_eval` や `sum_dot` の任意の入力に対する丸め誤差上限そのものは証明していない（個別テストケースで `abs_tol` 以下を確認するのみ）
  - **Lean `Float` 演算と Rust `f64` 演算の IEEE 754 一致**: `signChangeFloat` の比較動作が両言語で一致すること
- **Out of scope（対象外）**:
  - 全入力空間に対する `f64` 丸め誤差境界の証明（→ `02-floatlib` で検証）
  - `bisect` における `f64::midpoint` の丸め挙動・停止性の全入力証明
  - `NaN` / `Inf` の伝播やオーバーフロー（`bisect` の非有限入力は `Err(InvalidInput)` として弾くが `poly_eval` / `sum_dot` では未証明）
  - 超越関数（ケプラー方程式等）

## 詰まった点・失敗例（正直な記録）

1. **`bisect` の終了条件バグをテストで発見**: 初版で `half_width = (b - a).abs() * 0.5 <= options.tol` のとき、更新**前**の中点 `m` を返していたため誤差が最大 `b - a`（許容誤差の 2 倍）になり `sqrt2_standard` で落ちた。更新後の `a.midpoint(b)` を返すように修正して解消。
2. **負例 `sign_bit_only_neg_zero` の `nan_left` 問題**: x86_64 の正の quiet `NaN` は符号ビットが `0` であるため、`u.is_sign_negative() != v.is_sign_negative()` に `(NaN, 1.0)` を渡すと偶然 `false`（正解）を返してしまう。負数と組む `nan_right` `(−1.0, NaN)` であれば確実に `true`（誤り）を返すことを確認し、`common/vectors/sign_change.json` を修正した。
3. **デフォルト target での `mul_add` 逆効果**: `RUSTFLAGS="-C target-cpu=native"` なしでは `f64::mul_add` が libm のソフトウェア `fma()` を呼ぶため、`poly_horner_fma` が 3.5x、`dot_lanes4_fma` が 2.5x **低速化**した。一方 native 指定時は hardware `vfmadd` により **1.8x〜2.6x 高速化**した。
4. **Lean 4.37.1 の標準ライブラリ変更**:
   - `_root_.Dyadic` が Lean 4.37.1 コアに追加されたため、自作の `Dyadic` を `Oracle.Dyadic` と完全修飾する必要があった。
   - `String.trim` が削除されており `String.trimAscii.toString` への置き換えが必要だった。
   - `Int.lt_or_ge` がコアに無いため `omega` による場合分けで書いた。
   - `estrinPair.induct` / `sumLanes4Int.go.induct` は `fun_induction` を使うと素直に通った。
