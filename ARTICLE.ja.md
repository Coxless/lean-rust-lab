# pure Rust (`f64`) × Lean 4 の 6 方式を横並びで実測比較した — 実行性能と最適化の自由度を中心に

数値計算のホットパスを **pure Rust（`f64`）** で書きたい。同時に、Lean 4 などの形式検証を使って正しさを高めたい。しかし実際の現場で問題になるのは「**FMA、Estrin 法、4 レーン・アキュムレータ分割、SIMD などの細かい最適化の自由度がどれだけ残るか？**」です。

本記事は、同じ 4 つの数値計算題材に対して **6 つのアプローチをすべて独立ディレクトリで実機検証した** [`lean-rust-lab`](README.ja.md) の技術レポートです。成功した点だけでなく、**抽出エラー・警告爆発・100 倍超の速度低下・計測上の罠**まで正直にまとめました。

---

## 1. 実験設計

### 題材（4 つ）

1. **`sign_change(u, v)`**（小・境界）：`-0.0`, `±1e-200`, `±1e-300`, `±5e-324`, `±Inf`, `NaN` の境界と、積 `u * v < 0.0` のアンダーフロー回避。
2. **`bisect(f, a, b, options)`**（中・制御フロー）：クロージャ（`impl FnMut`）、`f64::midpoint`、ループ停止性、`Result` エラー処理。
3. **`poly_eval`**（性能 A）：Horner 法 vs Estrin 法（FMA あり／なし）。数学的には等価だが、ILP・FMA・演算順序で速度と丸め誤差が変わる。
4. **`sum_dot`**（性能 B）：単純和 vs Neumaier 補正和 ／ 4 レーン・アキュムレータ分割。配列ループと自動ベクトル化、桁落ち防止のトレードオフ。

### なぜ各アプローチでコードが独立しているのか

`leanfran`（Lean `4.35.0`）、`FloatLib`（Lean `4.37.0`）、`01-oracle`（Lean `4.37.1`）、`hax`/`Charon`（`rustc 1.102.0-nightly`）、`Kani`（内包 beta toolchain）は**要求ツールチェーンが完全にバラバラ**です。そこで 5 つのディレクトリを独立させ、**参照テストベクターと負例（`common/vectors/*.json`）だけを相対パスで共有**する構成にしました。

### 測定環境

- CPU: Intel(R) Core(TM) i7-10700F @ 2.90GHz（`fma`, `avx2` 対応）
- OS: Ubuntu Linux (`x86_64`)
- Rust: `rustc 1.100.1`（`03-hax-aeneas` と `05-kani` は各ツールの固定 toolchain）
- 注：性能値は `std::time::Instant` による単発計測（ウォームアップあり・中央値/標準偏差なしの参考値）。

---

## 2. 結論サマリー（4 題材 × 6 方式）

| 題材 | `01-oracle` | `02-floatlib` | `03-hax-aeneas` | `04-lean-to-rust` | `05-kani` | `06-mini-fiat-ir` |
|---|---|---|---|---|---|---|
| `sign_change` | ○（`Int` 証明＋`Dyadic`/`Float` 照合） | ○（具体値 `float_decide`） | ×（`f64` 定数で失敗。対照 `i64` は ○） | ○（生成・実行可。低速） | ○（全 $2^{128}$ ペア網羅、0.11s） | ○（`Int`＋`FloatLib`＋Kani 全 $2^{128}$ ペア 0.043s） |
| `bisect` | ○（`Int` 不変量証明＋オラクル） | ×（未実装） | ×（ループ早期 `return` 未対応） | ×（高階クロージャ未検証） | △（`\|x\| x`, `max_iter <= 4` のみ） | ×（対象外） |
| `poly_eval` | ○（Horner/Estrin, FMA 有無＋`Int` 証明） | △（Horner/FMA の具体値 `float_decide`） | ×（`f64` 定数で失敗） | △（Horner のみ。9〜63x 低速） | △（有界長・パニック不在のみ） | ○（Horner/FMA 固定 & ループ＋`Int`＋`FloatLib`＋Kani） |
| `sum_dot` | ○（naive/Neumaier/lanes4＋`Int` 証明） | △（sum 具体値 `float_decide`＋`add_eq_spec`） | ×（`f64` 定数で失敗） | △（sum のみ。14〜142x 低速） | △（有界長・長さ検査のみ） | △（sum 4 変種＋`Int`＋`FloatLib`＋Kani。`dot` 未実装） |

現時点で **pure Rust `f64` の最適化自由度を失わずに厳密性を確保する最適解は、単一方式ではなく以下のハイブリッド構成** です。

1. **`01-oracle/`**：依存ゼロの pure Rust に FMA / Estrin / 4 レーン分割を自由に書き、厳密有理数（`Oracle.Dyadic`）の別プロセスオラクルで検証。
2. **`02-floatlib/`**：IEEE 754 `Binary64` の具体値・負例を `float_decide` で Lean カーネル検証へ昇格。
3. **`05-kani/`**：`sign_change` のような無ループ関数を全ビットパターン網羅（0.11s）し、有界配列ループのメモリ安全性を確認。

---

## 3. 信頼境界（Trust Boundary）：何が証明され、何が仮定か

ここを曖昧にすると技術記事として誤解を生みます。推奨ハイブリッド構成での**守備範囲と信頼境界**を整理すると次の通りです。

```mermaid
flowchart LR
  subgraph Rust["pure Rust (f64) — 依存ゼロ・最適化自由"]
    R1["sign_change / bisect"]
    R2["poly_eval (FMA / Estrin)"]
    R3["sum_dot (Neumaier / lanes4)"]
  end

  subgraph Verify["検証レイヤー"]
    V1["01-oracle: Int モデル証明<br/>+ Dyadic 別プロセス照合 (58件)"]
    V2["02-floatlib: Binary64<br/>具体値 float_decide + add_eq_spec"]
    V3["05-kani: CBMC 有界モデル検査<br/>(sign_change 全 2^128 ペア)"]
  end

  Rust -->|"Tested (JSON 突合せ)"| V1
  Rust -.->|"Rust↔Lean 対応は未証明 (Assumed)"| V2
  Rust -->|"直接 GOTO 変換 (Proved/有界)"| V3
```

重要な区別が 2 つあります。

- **`01-oracle` の定理は `Int` モデル上**：`Oracle/Spec.lean` の Horner/Estrin 等価性や 4 レーン総和等価性は整数上の代数・不変量であり、**浮動小数点の丸め誤差境界の証明ではありません**。
- **`02-floatlib` の `float_decide` は具体値チェック**：`FloatLibLab.lean` の定理の大半は特定ビット列（`±1e-200`, `[1.0, 1e100, 1.0, -1e100]` など）に対する決定手続きです。位置づけとしては「**カーネル検証されたリグレッションテスト**」であり、任意入力に対する全称証明（`FloatLib.Tactic.Roundoff` 等）とは区別して考える必要があります（`ExecFloat.Proof.add_eq_spec` のみ全 `Binary64` 入力に対する全称定理）。

---

## 4. 実行性能の実測比較

### `poly_horner` / `sum_naive`（ns/iter、値が小さいほど高速）

| 題材・サイズ | `01-oracle` 通常 | `01-oracle` 最適化版 (`native`) | `Vec::clone()` 単体 | `04-lean-to-rust` (`leanfran`) |
|---|---:|---:|---:|---:|
| `poly_horner` deg 8 | 4.99 | **2.56** (`horner_fma`) | 6.42 | 160.41 |
| `poly_horner` deg 16 | 9.23 | **8.55** (`horner_fma`) | 7.66 | 266.70 |
| `poly_horner` deg 64 | 67.38 | **32.98** (`horner_fma`) | 12.37 | 945.26 |
| `poly_horner` deg 256 | 390.73 | **180.01** (`horner_fma`) | 34.83 | 3,599.76 |
| `sum_naive` len 64 | 30.12 | **6.58** (`sum_lanes4`) | 12.18 | 931.53 |
| `sum_naive` len 1024 | 839.26 | **185.13** (`sum_lanes4`) | 73.87 | 12,365.86 |
| `sum_naive` len 16384 | 13,809.48 | **3,406.21** (`sum_lanes4`) | 2,518.03 | 203,500.21 |

```mermaid
xychart-beta
  title "sum_naive len=64 (ns/iter, lower is better)"
  x-axis ["01-oracle lanes4", "01-oracle naive", "leanfran (Rust gen)"]
  y-axis "ns/iter" 0 --> 1000
  bar [6.58, 30.12, 931.53]
```

### 見つけた 3 つの実践的な知見

1. **`target-cpu=native` なしの `f64::mul_add` は逆効果**：デフォルト target では libm のソフトウェア `fma()` を呼ぶため、`poly_horner_fma` deg 8 は `4.99ns -> 17.44ns`（**3.5x 低速化**）、`dot_lanes4_fma` len 64 は `34.74ns -> 139.01ns`（**4.0x 低速化**）しました。一方 `RUSTFLAGS="-C target-cpu=native"` では hardware FMA により **1.8x〜2.6x 高速化**します。
2. **Estrin 法はヒープ確保込みでも非 FMA 環境で強い**：`poly_estrin` は `deg = 256` で `STACK_CAP = 64` を超えて毎回 `Vec::with_capacity` を呼んでいますが、それでも非 FMA 環境では `205.17ns` と Horner（`390.73ns`）より **1.90x 高速**でした。
3. **`leanfran` が遅い原因の 96%〜99.8% は `clone()` ではなくランタイム**：`leanfran` の公開 API が `Vec<f64>` 値渡しのため「`clone()` が高いだけでは？」と疑い単体計測したところ、`clone()` は全体の **0.2%〜4.0%** に過ぎませんでした。

---

## 5. 各アプローチの「詰まりどころ」実ログ抜粋

### `03-hax-aeneas`：`f64` 定数で即座に失敗

`cargo-hax 0.5.1` は内部で `charon nightly-2026.12.03` + `aeneas build-cfd79c8` を呼びます。整数対照群 `sign_change_i64` は 0.32s で綺麗に抽出できましたが、`f64` を含む関数は全滅しました（`aeneas-error.log` より抜粋）：

```text
[Error] Early returns inside of loops are not supported yet
Source: 'src/lib.rs', lines 39:0-86:1
[Error] Ignoring the body of 'hax_aeneas_subjects::bisect' because of previous error
[Error] Improperly typed constant value
Source: 'src/lib.rs', lines 108:18-108:25
Compiler source: interp/Interp.ml, line 686
[Error] Invalid inputs for binop
Source: 'src/lib.rs', lines 16:4-16:11
[Error] Unreachable
Source: 'src/lib.rs', lines 32:9-32:14
```

### `04-lean-to-rust`：32 行 Lean → 5,623 行の `unsafe` 状態機械

`leanfran v0.29.0`（Lean `4.35.0`）は 0.242s で Rust を生成しますが、66 個の Cargo 依存（`leanfran-runtime` 必須）と **1,424 件の `E0133` 警告**を伴いました。`generated/subjects.rs` の冒頭はこんな感じです。

```rust
pub(crate) unsafe fn l_Subjects_sumNeumaier(mut x_1: Obj) -> f64 {
    let mut __frame = rt::PanicFrame::new();
    ...
    'body: loop { match __blk {
    0 => {
        x_9 = rt::lean_unsigned_to_nat(0u32);
        __frame.own(x_9, 1);
        x_10 = l_Subjects_sumNeumaier___closed__0();
        rt::check_pending_panic();
        x_11 = rt::lean_array_get_size(x_1);
        __frame.own(x_11, 1);
        rt::check_pending_panic();
```

### `05-kani`：デフォルトの `NaN` チェックで落ちる

Kani `0.69.0`（CBMC `6.11.0`）は `sign_change` の全 $2^{128}$ ペアを **0.11s** で検証できる強力な補完ツールですが、無制約の `kani::any::<f64>()` を算術演算に渡すとデフォルトの `NaN` 生成チェックで即座に失敗します。パニック不在・メモリ安全性を見るには `--no-overflow-checks` が必要でした（副産物として探索が 4〜15 倍高速化）。

---

## 6. まとめ

- **速さと最適化自由度を最優先するなら `01-oracle` を軸にし、`02-floatlib` と `05-kani` を重ねるのが現時点の最適解。**
- `03-hax-aeneas` は将来の `f64` サポート次第で化ける可能性があるため、定点観測の価値あり。
- `04-lean-to-rust`（`leanfran v0.29.0`）は数値計算ホットパスではなく、制御ロジックや非ホットパス向けの選択肢。

### 将来の見通し：`06-mini-fiat-ir` の方向になるかもしれない

その後の追加実験 [`06-mini-fiat-ir/`](06-mini-fiat-ir/README.md) では、数値カーネル専用の極小 GADT IR から証明（`Int`＋`FloatLib` `Binary64`）と依存ゼロ・`unsafe` ゼロの pure Rust（**181 行**）を直接生成し、`01-oracle` 比 **`poly_eval` 0.67x〜1.05x、`sum_neumaier_lanes4` 0.85x〜0.94x** の速度を確認できました（`CodegenRust.lean` の健全性と任意長の丸め誤差境界は未証明）。

「厳密保証」と「実行速度」のトレードオフは専用 IR によってほぼ回避でき、残る課題は主に **IR 拡張・証明・試行錯誤のコスト** です。今後、AI エージェントや検証ツール（`FloatLib`・`Kani`・書き換え探索など）の進歩によってそのコストが下がれば、業界全体で定着している「特化 IR からのコード生成」と合流する形で、**外側の制御・API 層は通常の pure Rust（＋ `Kani` / テスト）のまま、内側のホットカーネルは `06-mini-fiat-ir` のような専用 IR から検証済み pure Rust を生成する**、という方向になっていくかもしれません。

各アプローチの実行コマンド・全測定表・失敗例はそれぞれのディレクトリの README を参照してください：
[`01-oracle/`](01-oracle/README.md) / [`02-floatlib/`](02-floatlib/README.md) / [`03-hax-aeneas/`](03-hax-aeneas/README.md) / [`04-lean-to-rust/`](04-lean-to-rust/README.md) / [`05-kani/`](05-kani/README.md) / [`06-mini-fiat-ir/`](06-mini-fiat-ir/README.md)
