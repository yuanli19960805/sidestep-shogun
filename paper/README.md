# 研究論文 · Research papers

## v10.1.3 · GPU-Accelerated Combat Strategy Optimization in Stochastic Turn-Based Games

**基於 GPU 加速的隨機回合制遊戲戰鬥策略最佳化**

從條件規劃到多目標平行搜尋的數學架構

*A Mathematical Framework for Conditional Planning and Multi-Objective Parallel Search*

[李育安（Yu-An Li）](https://github.com/yuanli19960805) · [yuanli19960805@gmail.com](mailto:yuanli19960805@gmail.com) · 2026-12-29

[繁體中文 PDF（27 頁）](https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-gpu-combat-optimization-v10.1.3-zh-TW.pdf) · [English PDF (28 pages)](https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-gpu-combat-optimization-v10.1.3-en.pdf)

[直接下載繁中 PDF](https://raw.githubusercontent.com/yuanli19960805/sidestep-shogun/main/paper/sidestep-shogun-gpu-combat-optimization-v10.1.3-zh-TW.pdf) · [Download English PDF](https://raw.githubusercontent.com/yuanli19960805/sidestep-shogun/main/paper/sidestep-shogun-gpu-combat-optimization-v10.1.3-en.pdf) · [求解器原始碼 · Solver source](https://github.com/yuanli19960805/sidestep-shogun/tree/5cda133cb621d0c0181651c87e31bc4d50aaae69)

當無法保證無傷獲勝時，玩家能把最壞情況下的受擊次數降到多少？本文從弓手的落點出發，推導觀測時機如何改變最佳起手，並分析路線修正、道具分配與 GPU 平行搜尋。文中以 729 張決策表與 443,556 張有限圖驗算理論結果，未量測遊戲效能。

When a damage-free victory cannot be guaranteed, how few hits can a player guarantee in the worst case? An archer example shows how observation timing changes the optimal opening. The paper analyzes route repair, item allocation and parallel GPU search. It checks the theory on 729 decision tables and 443,556 finite graphs without benchmarking gameplay.

### 引用 · Citation

```bibtex
@unpublished{Li2026CombatOptimization,
  author = {Li, Yu-An},
  title  = {{GPU}-Accelerated Combat Strategy Optimization in Stochastic Turn-Based Games},
  year   = {2026},
  note   = {Research manuscript on Sidestep, Shogun! v10.1.3, December 29},
  url    = {https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-gpu-combat-optimization-v10.1.3-en.pdf}
}
```

---

## v10.0.1 · GPU-Accelerated Conditional Planning for Damage-Free Combat in Stochastic Turn-Based Games

*From CPU Search to CUDA Parallelism Through Mathematical Reformulation*

**基於 GPU 加速的隨機回合制遊戲無傷戰鬥條件規劃**

從 CPU 搜尋到 CUDA 平行求解的數學重構

[李育安（Yu-An Li）](https://github.com/yuanli19960805) · [yuanli19960805@gmail.com](mailto:yuanli19960805@gmail.com) · 2026-12-25

| 語言 · Language | 主文 · Paper | 數學附錄 · Mathematical supplement |
| --- | --- | --- |
| 繁體中文 | [閱讀主文（7 頁）](sidestep-shogun-paper-zh-TW.pdf) | [數學推導與證明（16 頁）](sidestep-shogun-math-supplement-zh-TW.pdf) |
| English | [Read the paper (9 pages)](sidestep-shogun-paper-en.pdf) | [Derivations and proofs (17 pages)](sidestep-shogun-math-supplement-en.pdf) |

[下載完整研究資料包 · Download the research archive](https://github.com/yuanli19960805/sidestep-shogun/releases/download/v10.0.1/sidestep-shogun-research-v10.0.1.zip) · [研究所用的求解器版本 · Solver source](https://github.com/yuanli19960805/sidestep-shogun/tree/d00b2ed9723526d62c833989be9945d7659616e8)

### 哪些決定可以平行計算？

弓手即將射擊，你的武器還差一回合才能用，而且只能打到正好兩格外的敵人。現在擲骰可以改變弓手的意圖。若弓手前進，你要後退。若弓手後退，你就得跟上。**擲骰前可以同時計算兩種應對，擲骰後才能決定走哪一步。**

本文以《將軍對決》為例，說明如何把 CPU 搜尋重新表達為 CUDA 可以平行處理的工作。第 III、IV 節推導如何分配工作並保留指令先後與觀測限制。第 VII 節比較預先固定的指令序列和能依觀測調整的策略。第 VIII 節讓 CPU 與 GPU 執行相同的圖回推，量測不同批次大小下的時間。

每批 4,096 張小圖時，配對加速比的中位數為 **13.54 倍**。單張小圖由 CPU 更快完成。這組數據只衡量固定回推工作的耗時。戰鬥案例來自模擬，無傷保證受限於模型、觀測條件與搜尋範圍。

### Which decisions can run in parallel?

An archer is about to shoot. Your weapon needs one more turn to charge and hits only at a distance of exactly two cells. Rerolling the archer's intent gives you a chance to keep the right distance. You can compute several replies in parallel, but you must wait for the observation before choosing one.

Sections III and IV show how a CPU search can be reformulated for CUDA while preserving action order and the information available to the player. Section VII compares fixed command sequences with policies that react to newly observed outcomes. Section VIII compares the same graph update on the two processors.

The median paired speedup reached **13.54×** for batches of 4,096 small graphs. A single graph favored the CPU. This benchmark measures the fixed update only. All combat inputs were simulated. The guarantees apply within the specified model, observations and horizon.

### 重算結果 · Check the results

解壓縮研究資料包，在含有 `verify.py` 的資料夾使用 Python 3.10 以上執行下列指令。驗證只用標準函式庫，無須安裝遊戲或 CUDA。

Extract the archive and run the following command from the directory containing `verify.py` with Python 3.10 or later. The checks use only the standard library.

```sh
python -B verify.py
```

程式核對檔案雜湊、重算主表、獨立枚舉兩狀態策略，並重新檢查 358,656 個狀態的分類。資料包內的 `DATA.md` 說明各組實驗及限制，`manuscript/BUILD.md` 說明如何編譯兩種語言的論文。

The script checks file hashes, recomputes the main tables, independently enumerates two-state policies and checks 358,656 state classifications. It uses archived measurements and does not rerun hardware timing trials. See `DATA.md` for the experimental design and `manuscript/BUILD.md` for typesetting instructions.

**SHA-256** · `e2334b9e8c1e56ec709a93e68793be836f9ab871c252545d45f4ffa6d8b59e0a`

### 引用 · Citation

本稿尚未投稿或經同儕審查。兩種語言的致謝均載明 OpenAI Codex 的協助範圍。

This independent manuscript has not been submitted or peer reviewed. Both editions disclose the role of OpenAI Codex in the acknowledgments.

```bibtex
@unpublished{Li2026Sidestep,
  author = {Li, Yu-An},
  title  = {{GPU}-Accelerated Conditional Planning for Damage-Free Combat in Stochastic Turn-Based Games},
  year   = {2026},
  note   = {Research manuscript on Sidestep, Shogun! v10.0.1},
  url    = {https://github.com/yuanli19960805/sidestep-shogun/tree/main/paper}
}
```
