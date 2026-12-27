# 第三方依賴與來源

[MIT 授權](LICENSE)適用於本倉庫新增的程式與文件。下列項目由使用者的遊戲安裝或原發布者提供，各自適用其原有條件。本倉庫不收錄這些項目的原始檔案、已編譯外掛或遊戲資產。

| 項目 | 來源與用途 |
| --- | --- |
| Shogun Showdown | [Steam 商店](https://store.steampowered.com/app/2084000/)的 Windows 版。玩家需自行擁有並安裝。編譯時只讀取本機的 Managed 組件 |
| shogun-showdown-autoplay | [spaceloner90 的指定版本](https://github.com/spaceloner90/shogun-showdown-autoplay/tree/13b9e4d5de1bb2778bcee07f3b3ee5fcb85e3eb3)。只下載下表所列六個檔案。該版本未附可供本專案重新授權的開源授權檔 |
| BepInEx | [5.4.23.6 Windows x64 發布頁](https://github.com/BepInEx/BepInEx/releases/tag/v5.4.23.6)。只在缺少相容載入器時取得 |
| CPython | [3.14.11 Windows embeddable package x64](https://www.python.org/downloads/release/python-31411/)。用於安裝與本機程序。保留套件內的 LICENSE.txt |
| NVIDIA NVRTC | [nvidia-cuda-nvrtc-cu12 12.9.86 的 Windows x64 發布檔](https://pypi.org/project/nvidia-cuda-nvrtc-cu12/12.9.86/)。用於本機編譯 CUDA 核心。請參閱 [NVIDIA CUDA 授權條款](https://docs.nvidia.com/cuda/eula/index.html) |

## 本機組合的轉接程式

| 來源檔案 | 用途 |
| --- | --- |
| `mod/Decisions.cs` | 沿用遊戲動作介面 |
| `mod/StateLogger.cs` | 加上戰鬥控制、實際環境資訊與安全檢查 |
| `mod/SolverBridge.cs` | 將本機呼叫轉接至單一 CUDA 子程序 |
| `solver/rules.py` | 整理當前棋盤、裝備、技能與可見物件 |
| `solver/enemy_ai.py` | 讀取攻擊定義與敵人資料 |
| `solver/evaluator.py` | 提供戰鬥規則共用的狀態效果評估函式 |

[轉接清單](bridge/upstream.json)記錄原檔雜湊、座標、局部修改及完成後的雜湊。原檔只在使用者的電腦上組合。請勿將組合結果或遊戲目錄重新打包發布。未附授權的公開倉庫和開源授權的差異可見 [GitHub 的授權說明](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/licensing-a-repository)。

Unity Mod Manager、Heroes Expanded、Mechanical Fixes、Undo & Redo 等第三方模組皆為選用。本專案只檢查執行中可觀察到的類型和狀態，不代為安裝或散布這些模組。此專案為社群工具，與遊戲開發者及各模組作者沒有隸屬關係。
