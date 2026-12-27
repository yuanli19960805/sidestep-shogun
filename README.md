# 將軍，借過！ · Sidestep, Shogun!

**作者與維護者**　李育安（Yu-An Li） · [@yuanli19960805](https://github.com/yuanli19960805) · [yuanli19960805@gmail.com](mailto:yuanli19960805@gmail.com)

**你決定去哪裡、買什麼、拿哪把武器。戰鬥交給顯卡。**

**v10.1.1 · Meikyō（明鏡）**　每次出手前先看 12 回合，挑出值得追蹤的走法後，最遠看到第 16 回合。盤面符合預期時，優先接著走已算好的路線。

《將軍對決》Windows 版的回合制戰鬥求解器。按一次 **F9** 開始自動戰鬥，再按一次暫停。每次出手都會重新讀取棋盤、敵人的意圖、武器冷卻、換位、護盾與可見道具。

[快速安裝](#快速安裝) · [操作](#操作) · [搜尋方式](#搜尋方式) · [技術與測試](docs/DEVELOPMENT.md) · [English](docs/ENGLISH.md)

**[研究論文 · Research paper](https://github.com/yuanli19960805/sidestep-shogun/tree/main/paper)**　基於 GPU 加速的隨機回合制遊戲無傷戰鬥條件規劃

*GPU-Accelerated Conditional Planning for Damage-Free Combat in Stochastic Turn-Based Games*

[繁中主文](https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-paper-zh-TW.pdf) · [English paper](https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-paper-en.pdf) · [繁中數學附錄](https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-math-supplement-zh-TW.pdf) · [Mathematical supplement](https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-math-supplement-en.pdf) · [實驗資料與重算方式](https://github.com/yuanli19960805/sidestep-shogun/tree/main/paper)

## 快速安裝

需要 Steam 的 Windows x64 版《將軍對決》、可使用 CUDA 12 的 NVIDIA 顯卡及驅動程式、Windows PowerShell 5.1 和 .NET Framework 4.x 的 C# 編譯器。首次安裝需要網路。安裝器會取得獨立的 Python 與 NVIDIA NVRTC，不必自行設定 Python、CUDA Toolkit 或環境變數。沒有 CPU 戰鬥求解器。

1. 先從 Steam 開啟一次遊戲，再關閉遊戲。
2. 下載 **[sidestep-shogun-v10.1.1.zip](https://github.com/yuanli19960805/sidestep-shogun/releases/download/v10.1.1/sidestep-shogun-v10.1.1.zip)**，完整解壓縮到可寫入的資料夾。
3. 雙擊 **`Check.cmd`** 確認遊戲位置、現有載入器及顯卡。若想直接安裝，可跳過這步。
4. 雙擊 **`Install.cmd`**。等到畫面顯示 GPU 試算及檔案驗證通過，再從 Steam 或 **`Start.cmd`** 開啟遊戲。
5. 進入戰鬥，按 **F9**。開關與錯誤訊息記在 `BepInEx/LogOutput.log`，盤面與決策記在 `BepInEx/sidestep/runtime/state.jsonl`。

找不到遊戲或裝了兩份時，把要使用的遊戲資料夾拖到 `Check.cmd` 或 `Install.cmd`。選擇內含 `ShogunShowdown.exe` 的資料夾。中文路徑、空格和其他磁碟的 Steam 遊戲庫都能辨識。

## 操作

| 按鍵或場景 | 行為 |
| --- | --- |
| **F9** | 遊戲在前景時單按開始。再次按下就停止，計算途中或模組面板開著時也能取消 |
| 地圖、岔路、單一出口 | 由玩家操作，只有一條路也會等待 |
| 武器、技能、獎勵、升級、商店 | 由玩家操作 |
| 暫停、可辨識的 Unity Mod Manager 面板 | 暫停下達戰鬥指令 |
| 下一場戰鬥 | 若 F9 仍在開啟狀態，就繼續戰鬥 |
| 關閉遊戲 | Windows 會一併結束這個遊戲建立的求解器程序 |

想用桌面捷徑直接開啟自動戰鬥，可建立 `Start.cmd` 的捷徑，在「目標」的路徑後面加上空格和 `/auto`。從 Steam 或直接雙擊 `Start.cmd` 開啟時，仍由你按 F9 開始。

## 搜尋方式

**先保命，再爭取整場無傷。** 在已確認的無傷勝法中，依序比較消耗品使用次數、破盾次數、操作次數、裝填次數和戰鬥回合數，越少越好。只要找到不用消耗品的無傷勝法，即使多花幾回合或會破盾，也會保留消耗品。找不到無傷勝法時，優先減少受傷次數，再比較損血。補血不會抵銷已受的傷。

- **接著走已算好的路線。** 每次只執行一個動作。若實際盤面符合預測，且原路線仍安全、條件相當，就優先沿用。敵人的行動改變或有更好的走法時，再調整下一步。
- **減少原地空轉。** 求解器會記住已經等了幾回合，避免反覆把攻擊推到下一回合。為了避開攻擊或等武器冷卻，仍可能選擇等待。
- **先檢查能否收尾。** 最後一波會先試算幾個動作內的勝法。只有確認各種已建模的結果都能無傷、不用消耗品且不破盾，才會提前採用。其餘局面照常搜尋。
- **把算力留給值得追蹤的走法。** 主搜尋先看 12 回合，最多選出 4 種不同的起手動作，必要時再比較到第 16 回合。若必須等遊戲揭曉新資訊，求解器會把剩餘的試算次數留給其他走法。
- **每次出手採用相同的路線上限。** 以測試用的 **NVIDIA GeForce GTX 1060 Mobile**（3 GB）為例，主搜尋每次最多試算 **2,560 條**，包含隨機分支、複查和延伸。運算中可按 F9 停止。
- **為不同結果準備後續。** 根據當前可讀的資訊，評估敵人接續出招、增援與掉落等可能結果。結果揭示前必須採取同一個動作，揭示後再依盤面選擇對策。商店、選路及升級都交給玩家。

主搜尋的路線上限取決於顯卡的運算單元數量、每個單元可同時執行的區塊數及可用顯存。已確認可更新與運作的顯卡包括 **NVIDIA GeForce GTX 1060 Mobile** 和 **NVIDIA GeForce RTX 4060 Laptop GPU**。

搜尋有深度與容量限制。未找到無傷解時，仍可能有尚未搜到的走法。未知效果、隨機結果或模組差異都可能改變戰況。**模型內的無傷勝法無法保證實戰無傷。**

開發者可使用[本機回放檢查](docs/DEVELOPMENT.md#用相同盤面比較兩個版本)比較兩版在相同盤面上的第一步，追查多掉血或多破盾的局面。

## 原版遊戲與模組

沒有載入器時會安裝指定版本的 BepInEx 5。已有相容的 BepInEx 5 時會沿用。遇到其他載入器、停用的 Doorstop 或未完成的安裝，會停止並說明原因。

遊戲啟動後，外掛會查看 BepInEx 與 Unity Mod Manager 實際啟用的項目。紀錄中的 `vanilla` 代表未觀察到額外啟用的模組，`modded` 代表偵測到其他模組，`unknown` 代表資料不足。外掛本身及隨附的效能修正不列入計數。

已針對精英敵人、擴充武器與部分擴充角色做相容處理。辨識出模組名稱不代表支援它的每一條規則。棋盤含無法辨識的武器或效果時，求解器會回報原因並暫停。修改了原有規則但沿用相同名稱的模組，仍可能造成預測誤差。

獨立的 Frame Guard 外掛只會在找到相符的模組與程式結構時快取 Heroes Expanded 與 Mechanical Fixes 的反射查詢。它不安裝這些模組，也不修改它們的 DLL。

## 移除、更新及舊版

- **更新現有安裝**時，關閉遊戲，重新下載並解壓最新安裝包，執行 `Install.cmd`。已安裝較早的 v10.1.1 也適用。安裝器會核對並更新先前安裝的檔案，保留本機紀錄。
- **移除**時關閉遊戲，執行 `Uninstall.cmd`。會核對安裝記錄，保留玩家存檔、設定與本機紀錄。其他外掛仍使用的載入器會保留。
- **已有同名舊版外掛**時預設停下。確認要替換的是舊版求解器後，可在解壓縮的資料夾開啟 PowerShell 執行下列指令。會備份同名外掛，移除時還原。請勿同時載入兩個 State Logger。

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Setup.ps1 -Mode Install -ReplaceLegacy
```

## 隱私與授權

遊戲狀態、硬體資訊和決策只記錄在本機。安裝器會向 Python、NVIDIA 在 PyPI 的發布站及 GitHub 下載指定依賴。求解器以父子程序的標準輸入與輸出交換資料，不建立網路服務。請勿將遊戲存檔、記錄、個人路徑、驅動程式或編譯產物提交到 GitHub。

本倉庫的新增程式採 [MIT 授權](LICENSE)。安裝時另行取得 [spaceloner90 的 shogun-showdown-autoplay](https://github.com/spaceloner90/shogun-showdown-autoplay) 的固定版本檔案，並在本機套用調整。遊戲、上游程式、模組與其他依賴不在本倉庫的 MIT 授權範圍內。完整清單見 [第三方說明](THIRD_PARTY.md)。
