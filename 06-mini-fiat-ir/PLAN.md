# 06-mini-fiat-ir 実験計画書

## 1. 背景と目的

これまでの `01`〜`05` の実験で、以下が明らかになった。

- **`01-oracle` / `02-floatlib`**: 実行性能と最適化の自由度は最高（例: `target-cpu=native` で `poly_horner_fma` deg 8 = **2.56 ns**、`sum_lanes4` len 64 = **6.58 ns**）だが、Rust 実装と Lean モデルの対応が自動的には結ばれていない。
- **`03-hax-aeneas`**: Rust → Lean 抽出は、現バージョンでは `f64` 定数・演算・ループ内早期 `return` などで失敗する。
- **`04-lean-to-rust`（`leanfran v0.29.0`）**: Lean 4 の汎用 IR から Rust を生成すると、ランタイム（`rt::Obj` ボクシング・参照カウント・パニック検査）と 66 crate 依存が必須になり、**9〜142x 低速**かつ 5,623 行の `unsafe` コードが出力される。

本実験 **`06-mini-fiat-ir`** では、Fiat-Crypto の発想（**汎用言語全体を変換せず、対象領域に特化した極小 IR から依存ゼロの低レベルコードを直接生成する**）を `f64` 数値計算に適用し、次を検証する。

> **仮説**: 数値カーネル専用の極小 IR を Lean 4 上に定義し、証明と pure Rust 文字列出力を同じ IR から行えば、**ランタイム依存ゼロ・`unsafe` ゼロで `01-oracle` と同等（≒ 1.0x）の実行性能**を保ちながら、仕様・最適化変換を Lean カーネルで検証できる。

---

## 2. アーキテクチャ（4 層構成）

```
[層 1] 仕様・数学的証明（Lean 4 / 段階的に FloatLib Binary64 へ接続）
         │  最適化変換（Horner ↔ Estrin, 単純和 ↔ 4レーン/Neumaier, FMA化）の証明
         ▼
[層 2] 数値カーネル専用の極小 IR（Lean 4 の inductive 型）
         ├── eval    : IR の意味論（Int/Dyadic → FloatLib Binary64）
         └── toRust  : 依存ゼロ pure Rust への文字列出力
         ▼
[層 3] 生成された pure Rust（generated/*.rs）
         │  外部 crate 依存 0 / unsafe 0 / &[f64], mul_add, chunks_exact(4)
         ▼
[層 4] 最終防衛ライン（../common/vectors/ 差分テスト + 負例 + 任意で Kani）
```

### 設計原則

- **リポジトリ内での独立性**: `01`〜`05` とは独立した Lean / Rust プロジェクトにする。
- **共通テストの相対参照**: テストベクターは [`../common/vectors/`](../common/vectors/) を直接参照し、コピーしない。
- **`sorry` ゼロ**: 完成した証明に `sorry` を残さない。未証明の事項は **Assumed** / **Out of scope** に明記する。
- **既存ツール尊重**: `04-lean-to-rust` とは別枠の「極小 IR 実験」として位置づけ、`04` の制約・結論を上書きしない。
- **拡張しやすい型付き IR（GADT）**: 最初から `Ty`（`f64`, `bool`, `usize` など）でインデックスされた `Expr : Ty → Type` として設計し、Phase 2・3 の比較・分岐・ループや将来の `u64` / `i64` / `f64x4`（SIMD）を既存構造を壊さず追加できるようにする。ただし Fiat-Crypto 本体の多倍長整数・キャリー・剰余演算は当面入れない。

### IR 型の初期イメージ

```lean
inductive Ty where
  | f64
  | bool
  | usize   -- 将来 u64 / i64 / f64x4 を追加可能

inductive Expr : Ty → Type where
  | var    (name : String) (t : Ty) : Expr t
  | litF64 (bits : UInt64) : Expr .f64
  | addF64 (a b : Expr .f64) : Expr .f64
  | mulF64 (a b : Expr .f64) : Expr .f64
  | fmaF64 (a b c : Expr .f64) : Expr .f64
  -- Phase 2/3 で比較 (Expr .f64 → Expr .f64 → Expr .bool)・添字参照・縮約ループを追加
```

---

## 3. 段階的スコープ（マイルストーン）

### Phase 1（MVP）: 固定次数 `poly_eval` の一気通貫

- **対象**: `poly_horner` と `poly_horner_fma`（固定次数 `deg = 8`）
- **IR 部品**: 型付き `Ty`（`f64` を先行利用、将来枠として拡張しやすい構造）＋ `var`, `litF64 (bits : UInt64)`, `addF64`, `mulF64`, `fmaF64`（および固定インデックスのスライス参照 `coeff i`）
- **証明**: 生成対象 IR の `eval` が仕様の Horner 定義と一致すること（まずは `Int` / `Rat` モデル＋必要に応じて `FloatLib`）
- **出力**: 外部依存ゼロ・`unsafe` ゼロの pure Rust（`mul_add` を使用）
- **検証**:
  - [`../common/vectors/poly_eval.json`](../common/vectors/poly_eval.json) の正例通過
  - 負例（係数逆順・定数項欠落などの壊れた IR）の検出
  - `01-oracle` の `poly_horner` / `poly_horner_fma` (deg 8) と同条件ベンチマーク比較

### Phase 2: 任意次数ループと `sign_change`

- **対象**: `poly_eval` の任意次数ループ版、`sign_change`（必要なら `lt` / `eq` / `and` / `or` 程度の最小分岐部品を追加）
- **確認点**: ループ表現と分岐を足したときの IR の複雑さ・生成コードの可読性・速度差

### Phase 3: `sum_dot`（複数アキュムレータ・縮約ループ）

- **対象**: `sum_naive`, `sum_lanes4`, `sum_neumaier`, `sum_neumaier_lanes4`
- **IR 拡張**: 縮約ループ（`chunks_exact(4)` に落とせる 4 レーン構造）、複数アキュムレータ、条件分岐（Neumaier の `|s| >= |x|` 判定）
- **証明**: 4 レーン分割と逐次和の数学的等価性（抽象モデル上）
- **検証**: [`../common/vectors/sum_dot.json`](../common/vectors/sum_dot.json) 正例・負例（桁落ち）＋ `01-oracle` 同条件ベンチマーク（`len = 64, 1024, 16384, 65536`）

### Phase 4: `FloatLib`（`Binary64`）意味論への統合

- **対象**: Phase 1〜3 の IR 意味論を `FloatLib`（`ExecFloat.Binary64`）に置き換え／並列定義
- **ツールチェーン**: `02-floatlib` と同じ `leanprover/lean4:v4.37.0` に揃える（キャッシュ・ビルド時間を計測）
- **証明**: `float_decide` / `ExecFloat.Proof.*` を用いた具体値・負例（または可能な範囲の全称定理）のカーネル検証（`sorry` ゼロ）

### Phase 5（任意）: 検証強化とレポート更新

- 生成 Rust に対する `Kani` ハーネス（境界値・パニック不在・`sign_change` 網羅）の試行
- `06-mini-fiat-ir/README.md`（日本語）に実測値・ビルド時間・4 区分・詰まった点を記録
- 必要に応じてトップレベルの [`README.md`](../README.md) / [`README.ja.md`](../README.ja.md) 比較表を更新

---

## 4. ディレクトリ構成案

```
06-mini-fiat-ir/
├── PLAN.md          # 本計画書
├── README.md        # 実験結果・4 区分・摩擦の記録（日本語、実装後に作成）
├── lean/
│   ├── lean-toolchain
│   ├── lakefile.*
│   ├── MiniFiat/
│   │   ├── IR.lean          # 極小 IR 定義
│   │   ├── Semantics.lean   # eval（仕様・証明用意味論）
│   │   ├── Proofs.lean      # 等価性・負例証明（sorry ゼロ）
│   │   └── CodegenRust.lean # pure Rust 文字列出力
│   └── Main.lean            # generated/kernels.rs を生成する CLI
├── generated/
│   └── kernels.rs           # 生成された依存ゼロ pure Rust
├── Cargo.toml               # 外部 crate 依存ゼロ
└── src/
    ├── lib.rs               # generated/kernels.rs の再エクスポート
    └── bin/
        └── bench.rs         # 01-oracle と同条件のベンチマーク
```

---

## 5. 評価指標と成功基準

| 評価軸 | 目標・確認すること |
|---|---|
| **実行性能** | `target-cpu=native` で `01-oracle` 手書き pure Rust と **≒ 1.0x（誤差数%以内）**（例: `poly_horner_fma` deg 8 ≈ 2.56 ns、`sum_lanes4` len 64 ≈ 6.58 ns） |
| **依存性** | 生成 Rust の外部 crate 依存 **0** |
| **コード品質** | `unsafe` **0**、コンパイル警告 **0**、人間が読んで確認できる簡潔さ |
| **証明の健全性** | `sorry` **0**、負例（壊れた IR / バグ実装）を確実に検出 |
| **ビルド・DX** | Lean ビルド時間・生成時間・IR 拡張と証明修正のコストを実測して記録 |
| **最適化の自由度** | 新しい最適化（例: Estrin、4 レーン、FMA）を入れる際に IR をどれだけ拡張する必要があるかを記録 |

---

## 6. 保証範囲の見通し（4 区分）

実験完了後に `06-mini-fiat-ir/README.md` で確定させる前提の初期見通し。

- **Proved（証明済み）**: IR 上の最適化変換・代数等価性（および Phase 4 以降は `FloatLib` `Binary64` 上での具体値・負例／演算仕様一致）。`sorry` ゼロ。
- **Tested（テスト済み）**: [`../common/vectors/`](../common/vectors/) の正例・負例に対する生成 Rust の実行照合。
- **Assumed（仮定 / 残る TCB）**:
  - IR → Rust 文字列出力器（`CodegenRust.lean`）の健全性
  - `rustc` / LLVM と CPU 命令（`vfmadd` 等）の実装
  - （Phase 4 使用時）`FloatLib` 自体の信頼基盤
- **Out of scope（対象外）**:
  - 任意の Rust プログラムの自動抽出・任意の Lean プログラムの汎用コンパイル
  - Fiat-Crypto 本体の多倍長整数・キャリー・剰余・暗号プリミティブ（当面対象外。将来必要になれば `Ty` を拡張して別モジュールで対応）
  - AVX-512 / NEON 専用 SIMD intrinsics、`unsafe` ポインタ演算、アセンブリ直書き
  - `bisect` の高階クロージャ（今回の検証スコープ外）や超越関数

---

## 7. リスクと注意点

1. **初回ビルド時間**: `FloatLib` を入れると初回 `lake build` が重くなる（`02-floatlib` 実測で `lake update` 1m31s + `lake build` 6m31s）。Phase 1〜3 は軽量な Lean 4 のみで先に回し、Phase 4 で `FloatLib` を統合する。
2. **IR の肥大化**: ループ・分岐・一時バッファ（Estrin）などを入れすぎると「極小 IR」の単純さが失われる。最小限の部品から始め、追加コストを都度記録する。
3. **ベンチマークの比較条件**: `01-oracle` と同じくデフォルト target と `RUSTFLAGS="-C target-cpu=native"` の両方を測り、`std::time::Instant` の単発計測であることの限界も明記する。
4. **プリンタ（`CodegenRust.lean`）のバグ**: 演算子優先順位や型注釈、`f64` リテラル変換のミスを避けるため、出力は括弧付けを明確にし、ビット列（`f64::from_bits(0x...)`）と差分テスト・負例テストで必ず検証する。
