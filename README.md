# 將軍，借過！ · Sidestep, Shogun!

**作者與維護者**　李育安（Yu-An Li） · [@yuanli19960805](https://github.com/yuanli19960805) · [yuanli19960805@gmail.com](mailto:yuanli19960805@gmail.com)

**F9 自動戰鬥。F11 接手一整局，包含選路、領獎、升級與商店。**

**v10.1.3 · Meikyō（明鏡）**　先找不用道具的無傷路線。預計會挨打時，退回傷害發生前換走法，再考慮消耗品。盤面符合預測就沿著安全路線接著走。

《將軍對決》Windows 版的回合制戰鬥求解器。兩種模式都要在遊戲位於前景時按鍵啟動。再按原鍵即可停止。每次出手都會重新讀取棋盤、敵人的意圖、武器冷卻、換位、護盾與可見道具。

[快速安裝](#快速安裝) · [操作](#操作) · [搜尋方式](#搜尋方式) · [技術與測試](docs/DEVELOPMENT.md) · [English](docs/ENGLISH.md)

**[研究論文 · Research papers](https://github.com/yuanli19960805/sidestep-shogun/tree/main/paper)**

**v10.1.3 · 2026-12-29**　基於 GPU 加速的隨機回合制遊戲戰鬥策略最佳化

*GPU-Accelerated Combat Strategy Optimization in Stochastic Turn-Based Games*

[繁體中文 PDF（27 頁）](https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-gpu-combat-optimization-v10.1.3-zh-TW.pdf) · [English PDF (28 pages)](https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-gpu-combat-optimization-v10.1.3-en.pdf)

**v10.0.1 · 2026-12-25**　基於 GPU 加速的隨機回合制遊戲無傷戰鬥條件規劃

*GPU-Accelerated Conditional Planning for Damage-Free Combat in Stochastic Turn-Based Games*

[繁中主文](https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-paper-zh-TW.pdf) · [English paper](https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-paper-en.pdf) · [繁中數學附錄](https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-math-supplement-zh-TW.pdf) · [Mathematical supplement](https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-math-supplement-en.pdf) · [實驗資料與重算方式](https://github.com/yuanli19960805/sidestep-shogun/tree/main/paper)

## 快速安裝

需要 Steam 的 Windows x64 版《將軍對決》、可使用 CUDA 12 的 NVIDIA 顯卡及驅動程式、Windows PowerShell 5.1 和 .NET Framework 4.x 的 C# 編譯器。首次安裝需要網路。安裝器會取得獨立的 Python 與 NVIDIA NVRTC，不必自行設定 Python、CUDA Toolkit 或環境變數。沒有 CPU 戰鬥求解器。

1. 先從 Steam 開啟一次遊戲，再關閉遊戲。
2. [下載 v10.1.3 安裝包](https://github.com/yuanli19960805/sidestep-shogun/releases/download/v10.1.3/sidestep-shogun-v10.1.3.zip)，完整解壓縮到可寫入的資料夾。
3. 雙擊 **`Check.cmd`** 確認遊戲位置、現有載入器及顯卡。若想直接安裝，可跳過這步。
4. 雙擊 **`Install.cmd`**。等到畫面顯示 GPU 試算及檔案驗證通過，再從 Steam 或 **`Start.cmd`** 開啟遊戲。
5. 從主選單或途中按 **F11** 接手當局。想保留地圖與購物的決定權，進入戰鬥後按 **F9**。開關與錯誤訊息記在 `BepInEx/LogOutput.log`，盤面與決策記在 `BepInEx/sidestep/runtime/state.jsonl`。

找不到遊戲或裝了兩份時，把要使用的遊戲資料夾拖到 `Check.cmd` 或 `Install.cmd`。選擇內含 `ShogunShowdown.exe` 的資料夾。中文路徑、空格和其他磁碟的 Steam 遊戲庫都能辨識。

## 操作

| 按鍵或場景 | 行為 |
| --- | --- |
| **F9** | 只接手戰鬥。地圖、獎勵、升級、購物都等你處理，下一戰自動繼續 |
| **F11** | 接手當局。從主選單啟動，有進度就續玩，沒有才新開。沿用角色、牌組與天數。在途中按下就從當前房間接手 |
| 切換與停止 | F9 代打時按 F11 可切成全場。全場模式再按 F11 或按 F9 都會停，求解中也能取消。已經送出的指令無法撤回 |
| 全場模式的選擇 | 走已開放的路、領武器、選升級，可花當局金幣買技能、強化與消耗品。最多每次商店四筆。保留營地解鎖貨幣，從不自動賣出道具 |
| 玩家接手 | 拖曳武器、遊戲暫停、開啟可辨識的 Unity Mod Manager 面板時等待。升級槽裡有玩家先放的武器時，等玩家自己處理 |
| 結算 | F11 到勝利、死亡或退出本局即停止。正式版保留正常畫面、速度與存檔，結算後不自動重開或關閉遊戲 |

全場執行中，畫面上方會顯示 `F11` 與目前階段。`WAIT FOR TILE` 表示有武器留在升級槽。選路與商店採用固定優先順序，會依金幣、牌組與可選內容調整，沒有預測整張地圖的最佳配裝。要自己決定消費或升級時，請先停止全場代打。

**手動使用或賣出消耗品。** 遊戲允許時可自行操作，求解器不會替你賣東西。原版持有「流動商販」技能（`RogueRetail`）才可在戰鬥房賣出，使用消耗品不需要這個技能。同回合內背包或金幣改變，外掛就會捨棄過期的建議，等欄位清空再依現況重算。若想保留操作時間，先按 F9 暫停代打。

想用桌面捷徑直接開啟自動戰鬥，可建立 `Start.cmd` 的捷徑，在「目標」的路徑後面加上空格和 `/auto`。從 Steam 或直接雙擊 `Start.cmd` 開啟時，仍由你按 F9 或 F11 開始。`/auto` 僅開啟戰鬥代打。

## 搜尋方式

每次重新規劃最多看 **12 個消耗回合**。免費轉身、卸牌、免費裝牌與使用消耗品都算操作，但不推進回合。每次只送出一條指令，等遊戲回報實際盤面後才決定下一手。

1. **先不用道具。** 從不同的合法起手往後算。如果選出的路線會受傷，就回到受傷前的盤面，嘗試換一手、再換兩手，繼續往後算。
2. **仍會受傷才考慮用藥。** 在預計挨打的地方嘗試用盾或其他可用的道具，從變化後的盤面把剩餘回合算完。下一次仍有危險時可以再用藥。同回合也可以連用，但每次都要等效果與背包更新。D6 另按當回合的存活條件決定。
3. **用同一套順序選路。** 優先存活、少復活，再比受擊次數、累計失血、道具用量。補血不會抹掉已經受到的傷害。這些相同時才比較無傷收尾、眼前風險、出招結果是否明確、破盾、推進與操作成本等條件。
4. **算好就接著走。** 若實際盤面符合預測，後面還有符合條件的安全動作，就不再花新一輪搜尋額度。敵人重新抽招、增援出現、背包改變或接下來要重新判斷風險時，再從最新盤面搜尋。

例如現在有盾，兩回合後可能被長槍刺中。求解器會先找能提前離開攻擊範圍的路。如果仍會挨打，才把用盾後的後續局面拿來比較。若無傷路線同樣可行，會優先省下消耗品。

搜尋額度依顯卡決定。不同隨機結果共用同一份額度，沒有另留複查或延伸預算。12 回合是搜尋上限，遇到未知召喚、敵人抽招或換波，能確定的範圍可能更短。有限搜尋可能漏掉更省道具或更安全的走法。

[無視窗整局測試](docs/DEVELOPMENT.md#無視窗整局測試)使用獨立遊戲副本。它共用 F11 的操作邏輯，另有測試專用的存檔隔離、加速和結束後自動退出。用 `--day 7` 直接測第 7 天，驅動程式會核對遊戲實際天數和六項難度效果。正式版沿用玩家選擇的天數。

開發者可使用[本機回放檢查](docs/DEVELOPMENT.md#用相同盤面比較兩個版本)比較兩版在相同盤面上的第一步，追查多掉血或多破盾的局面。

## 原版遊戲與模組

沒有載入器時會安裝指定版本的 BepInEx 5。已有相容的 BepInEx 5 時會沿用。遇到其他載入器、停用的 Doorstop 或未完成的安裝，會停止並說明原因。

遊戲啟動後，外掛會查看 BepInEx 與 Unity Mod Manager 實際啟用的項目。紀錄中的 `vanilla` 代表未觀察到額外啟用的模組，`modded` 代表偵測到其他模組，`unknown` 代表資料不足。外掛本身及隨附的效能修正不列入計數。

已針對精英敵人、擴充武器與部分擴充角色做相容處理。辨識出模組名稱不代表支援它的每一條規則。遇到未辨識的啟用中模組、資訊不全的環境、無法辨識的武器或效果時，求解器會回報原因並暫停。修改了原有規則但沿用相同名稱的模組，仍可能造成預測誤差。

獨立的 Frame Guard 外掛只會在找到相符的模組與程式結構時快取 Heroes Expanded 與 Mechanical Fixes 的反射查詢。它不安裝這些模組，也不修改它們的 DLL。

## 移除、更新及舊版

- **更新現有安裝**時，關閉遊戲，解壓新版安裝包，執行 `Install.cmd`。安裝器會核對並更新先前安裝的檔案，保留本機紀錄。
- **移除**時關閉遊戲，執行 `Uninstall.cmd`。會核對安裝記錄，保留玩家存檔、設定與本機紀錄。其他外掛仍使用的載入器會保留。
- **已有同名舊版外掛**時預設停下。確認要替換的是舊版求解器後，可在解壓縮的資料夾開啟 PowerShell 執行下列指令。會備份同名外掛，移除時還原。請勿同時載入兩個 State Logger。

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Setup.ps1 -Mode Install -ReplaceLegacy
```

## 隱私與授權

遊戲狀態、硬體資訊和決策只記錄在本機。安裝器會向 Python、NVIDIA 在 PyPI 的發布站及 GitHub 下載指定依賴。求解器以父子程序的標準輸入與輸出交換資料，不建立網路服務。請勿將遊戲存檔、記錄、個人路徑、驅動程式或編譯產物提交到 GitHub。

本倉庫的新增程式採 [MIT 授權](LICENSE)。安裝時另行取得 [spaceloner90 的 shogun-showdown-autoplay](https://github.com/spaceloner90/shogun-showdown-autoplay) 的固定版本檔案，並在本機套用調整。遊戲、上游程式、模組與其他依賴不在本倉庫的 MIT 授權範圍內。完整清單見 [第三方說明](THIRD_PARTY.md)。
