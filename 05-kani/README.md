# 05-kani（補完）

Kani（Rust 向け有界モデル検査器 / CBMC + CaDiCaL）で、Lean 4 証明の補完として IEEE 754 境界ケース・パニック不在・メモリ安全性を直接 Rust ソースコード上で検証した。

- 題材：`sign_change` / `bisect` / `poly_eval`（Horner / Estrin）/ `sum_dot`（Neumaier）
- 共通テストとの対応：[`../common/vectors/`](../common/vectors/) で定義した境界ケース（`-0.0`, `±1e-200`, `±1e-300`, 非正規化数, `±Inf`, `NaN`）を、`sign_change` については全 $2^{128}$ 通りの `(f64, f64)` ペアに対して網羅検証

## 実行コマンド

```bash
# インストール
cargo install --locked kani-verifier
cargo kani setup

# デフォルトチェック付き全ハーネス実行
cargo kani

# 浮動小数点 NaN/Inf 演算のデフォルト overflow チェックを外してパニック不在・境界安全性を検証
cargo kani --no-overflow-checks \
  --harness check_poly_horner_no_panic \
  --harness check_poly_estrin_no_panic \
  --harness check_sum_neumaier_no_panic \
  --harness check_dot_neumaier_length_check
```

## 測定結果

- **環境・ツールチェーン**:
  - `kani-verifier 0.69.0`（`CBMC 6.11.0`, `CaDiCaL 3.0.0`, 内包 toolchain: `rustc 1.102.0-beta.1 (2026-12-21)`）
  - 実行時間（セットアップ）: `cargo install` **2.28s** + `cargo kani setup` **34s**
- **実行性能・最適化の自由度**: **高い（実行時ゼロオーバーヘッド）**。ハーネスは `#[cfg(kani)]` 配下に閉じているため本番 Rust コードへの制約・性能低下は一切なし。ただし Kani に通すには有界ループ長（`#[kani::unwind(N)]`）と小サイズ固定配列が必要。
- **Rust コードへの制約**: 本番コードの書き換え不要。`impl FnMut`, `f64::midpoint`, `Result`, スライス操作もそのまま検査可能。

### ハーネス別検証時間

| ハーネス | デフォルトチェック | `--no-overflow-checks` | 備考 |
|---|---|---|---|
| `check_sign_change_matches_spec_all_f64` | **SUCCESS (0.11s)** | — | 全 `(f64, f64)` ペアで仕様一致・対称性・非反射性 |
| `check_sign_change_neg_zero_and_nan` | **SUCCESS (0.09s)** | — | `-0.0`, `0.0`, `NaN` 網羅 |
| `negative_sign_change_naive_product_underflows` | **SUCCESS (0.46s)** | — | `#[kani::should_panic]` でアンダーフロー反例を自動検出 |
| `check_bisect_no_panic_bounded` | **SUCCESS (24.66s)** | — | `max_iter <= 4`, `f = \|x\| x` でパニック不在 |
| `check_poly_horner_no_panic` | FAIL (4.79s, NaN チェック) | **SUCCESS (1.13s)** | 103 チェック通過（2 unreachable） |
| `check_poly_estrin_no_panic` | FAIL (5.60s, NaN チェック) | **SUCCESS (1.43s)** | 固定長 16 のバッファで検証 |
| `check_sum_neumaier_no_panic` | FAIL (19.31s, NaN チェック) | **SUCCESS (1.31s)** | |
| `check_dot_neumaier_length_check` | FAIL (16.38s, NaN チェック) | **SUCCESS (2.32s)** | 長さ不一致時の `None` 返却を証明 |

## 保証範囲（4 区分）

- **Proved（有界モデル検査で検証済み）**:
  - `sign_change(u, v)` が**全 `f64` ペア**に対して仕様式と完全一致し、対称かつ非反射であること（0.11s）
  - `-0.0` / `0.0` / `NaN` で常に `false` を返すこと
  - 負例 `sign_change_naive_product` が有限非零 `f64` 入力で仕様に違反すること（反例検出）
  - `bisect(|x| x, ...)`（`max_iter <= 4`）でパニック不在、非有限入力・負の `tol` で `Err(InvalidInput)` を返すこと
  - 有界長（`n <= 4` / `n <= 3`）の `poly_horner` / `poly_estrin_small` / `sum_neumaier` / `dot_neumaier` におけるパニック不在・メモリ安全性・境界安全性（`--no-overflow-checks` 下）
- **Tested（テスト済み）**: なし（`05-kani` は CBMC による記号実行／SAT 解探索のみ実施）
- **Assumed（仮定）**:
  - CBMC 6.11.0 の IEEE 754 `f64` ビットモデルと実機 x86_64 の一致
  - Kani の Rust→GOTO 変換の健全性
- **Out of scope（対象外）**:
  - 任意長（非有界長）の配列に対する `poly_eval` / `sum_dot` の完全性・丸め誤差境界証明
  - 任意のクロージャ `f` に対する `bisect` の収束性・停止性
  - `mul_add`（FMA）や SIMD 命令を含む大規模ベンチマークコードの直接モデル検査（SAT 探索が爆発するため）

## 詰まった点・失敗例（正直な記録）

1. **デフォルトの `NaN on addition/subtraction/multiplication` チェック**: Kani 0.69.0 は無制約の `kani::any::<f64>()` を算術演算に渡すと、IEEE 754 の `NaN` 生成（`NaN + x`, `Inf - Inf`, `0.0 * Inf`）を即座に **FAILURE** として報告する。パニック不在やメモリ安全性を確認するには `--no-overflow-checks` が必要だった（副作用として探索時間が 4〜15 倍高速化）。
2. **`bisect` のループ展開コスト**: `max_iter <= 4` の線形関数 `|x| x` だけでも **24.66s** かかった。現実的な `max_iter = 100` や非線形関数をそのまま投げるのは非現実的であり、`01-oracle` / `02-floatlib` のような Lean 証明との補完関係（役割分担）が明確になった。
3. **Kani の既知警告**: `caller_location` と `rust_begin_unwind`（到達不能パス）に関する未サポート構文の警告が表示された。
