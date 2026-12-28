# 建置、測試與排錯

## 安裝器怎麼判斷這台電腦

1. `Setup.ps1` 核對經固定雜湊的 Windows x64 Python 壓縮檔，解到一次性工作目錄。每次都重新驗證快取。
2. `install/detect.py` 查詢 Steam 登錄資訊、新舊格式的 `libraryfolders.vdf` 和 App ID 2084000 的 manifest。再檢查 x64 執行檔及 Managed 組件。可以用 `-GameDir` 手動指定位置。
3. 已安裝的 BepInEx 必須是第 5 版，Doorstop 要啟用並指向對應的 Preloader。現有載入器設定不會被重寫。對未辨識的同名檔案預設停止安裝。
4. `install/sources.py` 核對依賴，將[轉接清單](../bridge/upstream.json)套用到六個指定上游檔案。每筆編輯為「起始行、移除行數、新行」。行號由 1 起算。新行可以是文字、原檔片段，或由數個片段組合。原檔片段為「行號、由 0 起算的字元位置、長度」。前後雜湊都要通過。
5. C# 編譯器引用玩家電腦上的遊戲和 BepInEx 組件。CUDA 驅動列出可見裝置，NVRTC 提供支援的架構。預設從相容裝置中優先選顯示記憶體較大者，其次比較運算能力。若需要，可在啟動安裝器與遊戲前設定同一個 `SIDESTEP_DEVICE` 裝置序號。不要隨意指定另一張卡的架構。
6. 在暫存區編譯，用合成棋盤實際試算。安裝器會檢查一回合零消耗無傷解、單次搜尋的路線總數、版本與核心雜湊，以及未知武器是否暫停。顯示記憶體連最小搜尋表都放不下時，安裝會停止。更新時只替換雜湊仍符合記錄的檔案。一般寫入失敗時會嘗試還原本次修改。斷電與強制終止不保證能自動還原。
7. 每次開始遊戲，外掛檢查啟用的模組。F9 和 F11 共用戰鬥流程。外掛先檢查戰鬥是否可操作，送出盤面，回傳後重新比對狀態和操作權。切換模組、房間或波次時會更新判斷局面是否重複的依據。

安裝與移除會先阻止同一個工作階段內的第二份安裝器同時修改相同遊戲。寫入及復原時會短暫獨占遊戲執行檔，確認遊戲程序和該目錄下的求解器都已結束。若其他程式同時變更某個檔案，復原作業會保留外部變更，並列出原始備份的位置。

## 背包與背景讀盤

`mod/BoardPolling.cs` 只用來安排背景記錄和提早取消。它無權核准動作。`bridge/upstream.json` 在組合 `StateLogger.cs` 時接上這些檢查。

- 戰鬥可操作時，背景每隔約 0.1 秒看一次回合、角色位置與狀態、道具、金幣、牌槽、冷卻及幾項數量。沒有變化時約每秒完整讀取一次，涵蓋敵人意圖與模組可能造成的變化。遊戲時間停止時跳過背景檢查。計時器不會自行啟動 GPU 搜尋。
- 等待結果時，`ReadContinuousPlayControls` 利用目前持有的道具參照、`AlreadyUsed`、欄位容量、數量及金幣檢查背包。物件消失、被用掉或金幣改變便取消過期請求。這條路徑不必每幀呼叫會產生陣列的 `HeldPotions`。新戰鬥及戰鬥結束時清除參照。
- `StartAnalysis` 和 `HandleSolverResult` 各自強制完整讀取。每次 `Poll` 只取一份當下的背包陣列，用於檢查欄位、建立 JSON 及登錄道具。即使數量相同、內容被換掉，回覆也必須通過完整盤面及序號核對。`UsePotion` 送出前再查實際持有及 `CanBeUsed`。
- 原版 `RogueRetail` 允許在戰鬥房賣出並增加售價。遊戲接受的出售和使用都會先標記 `AlreadyUsed`，再移除道具。求解器只觀察出售結果。移除尚未完成時不下指令。已送入遊戲的指令無法撤回。

背景完整讀取的間隔與單次求解延遲、遊戲幀率是不同指標。敵人意圖若單獨改變，背景日誌可能稍晚更新，出手核對不必等下一次定時檢查。

## 常用指令

在已解壓縮的專案根目錄執行。各模式預設只使用本機快取與原發布站。

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Setup.ps1 -Mode Check
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Setup.ps1 -Mode Build
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Setup.ps1 -Mode Install
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Setup.ps1 -Mode Remove
```

`Build` 只在暫存區建置及試算，不改遊戲。建議先關閉遊戲，避免同時占用顯示記憶體。若已完成過首次下載，可加 `-Offline` 使用快取。另可用 `-CacheDir` 指定位置。預設快取位於目前使用者的 LocalAppData 下的 `SidestepShogun/cache`。

## 檔案位置

以下皆相對於遊戲資料夾。

| 路徑 | 用途 |
| --- | --- |
| `BepInEx/plugins/ShogunStateLogger.dll` | 讀取盤面、接收快捷鍵及執行動作 |
| `BepInEx/plugins/Sidestep.FrameGuard.dll` | 選用的相容性與效能修正 |
| `BepInEx/sidestep/runtime/` | 本機 Python、NVRTC、求解器及顯卡編譯快取 |
| `BepInEx/sidestep/install.json` | 受管理檔案的相對路徑及雜湊 |
| `BepInEx/sidestep/backup/` | 經明確要求替換舊外掛後保存的原始檔案 |
| `BepInEx/sidestep/runtime/state.jsonl` | 目前遊戲程序的盤面與決策，重開遊戲後重新建立 |
| `BepInEx/LogOutput.log` | 外掛版本、實際模組概況以及暫停原因 |

## 測試

開發測試可使用 Windows 上已有的 Python 3.11 以上版本。一般玩家不必安裝開發工具。

```powershell
python -B .\tests\test_setup.py
```

`tests/Profiles.cs` 與 `mod/RuntimeEnvironment.cs` 可獨立編譯，使用替身驗證無模組、已停用、未知模組、啟用中、載入失敗與選單狀態。

```powershell
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
foreach ($profile in @('CLEAN','MODDED')) {
    $test = Join-Path $env:TEMP ('sidestep-' + [Guid]::NewGuid().ToString('N') + '.exe')
    & $compiler /nologo /target:exe "/define:$profile" "/out:$test" .\mod\RuntimeEnvironment.cs .\tests\Profiles.cs
    if ($LASTEXITCODE) { throw 'Compilation failed' }
    & $test
    if ($LASTEXITCODE) { throw 'Test failed' }
    Remove-Item -LiteralPath $test
}
```

完成安裝後，可以在遊戲關閉時，使用合成棋盤測試 GPU。將 `$game` 設為遊戲所在資料夾。

```powershell
$runtime = Join-Path $game 'BepInEx\sidestep\runtime'
& (Join-Path $runtime 'python\python.exe') -I -B -X utf8 .\tests\replay.py --trace $runtime Delay
& (Join-Path $runtime 'python\python.exe') -I -B -X utf8 .\tests\test_gpu.py $runtime Device.test_reroll_requires_a_fresh_board
```

第一條指令會逐步模擬 `tests/cases.json` 的 `Delay`，輸出每步的輸入摘要、首令、槽位、血量、護盾、物品、累計受擊和消耗回合。第二條只檢查 D6 的兩種結果及單一指令。需要整套 GPU 測試時才移除最後的案例名稱。

## 用相同盤面比較兩個版本

更新前先把舊版的整個 `runtime` 目錄備份到遊戲以外的位置。備份和新版都需要可在同一張顯卡上執行。只使用信任的版本。關閉遊戲後，將下列變數改成兩份目錄與本機戰鬥紀錄的位置。

```powershell
& (Join-Path $newRuntime 'python\python.exe') -I -B -X utf8 .\tests\replay.py $oldRuntime $newRuntime $logFile --limit 64
```

工具對盤面去重，按雜湊值取樣。兩版各用自己的 F9 設定選出首令。候選版的模擬器用同一套規則檢查兩邊的選擇。全程在本機進行，不啟動遊戲或上傳紀錄。

| 結果 | 解讀 |
| --- | --- |
| `same` | 首令相同，後續仍可能不同 |
| `better`、`tie`、`worse` | 候選版的首令在可比較的範圍內較佳、相等或較差 |
| `unresolved` | 需要新資訊、動作無法比較、發生循環或達到命令上限 |
| `unavailable` | 至少一版沒有可用回覆 |

兩個不同的一般動作比較到第一個消耗回合。無法單步結算的免費操作會標為未解。若不同的首令涉及道具，分別執行兩個首令，再一律用候選版從每次轉移產生的新版盤面重新求解，不沿用舊計畫。兩邊都有確定終局才比較。遇到 D6、未揭露的抽取、波次邊界、重複狀態或 48 條命令上限就停止。因此這個比較隔離了首令的差異，無法量出兩版各自打完整場的勝率。

首步退步、結果缺失或有效起手未覆蓋時回傳 1。其餘仍有未解結果時回傳 2，否則回傳 0。單獨使用 `--trace` 時，沒有確定終局的案例會使指令回傳 1。這些都是模型回放，兩版共有的模擬錯誤仍可能存在。

## 一回合內如何搜尋

### 顯卡預算

`hardware_unit` 取顯存能容納的路線數與「SM 數 × 每個 SM 可常駐的區塊數 × 64」兩者較小值。常駐區塊數取主要核心最低值，無資料時用 4。例如 10 個 SM、每個 SM 4 個區塊、4,096 個儲存位置，上限就是 2,560 次。一次候選延續和每個額外隨機結果都各占一次。展開時對合法動作做的盤面轉移另計。

| 階段 | 動作與額度 |
| --- | --- |
| 起手 | 首批上限約一半。先覆蓋合法首令與兩手組合，試算至多 12 個消耗回合 |
| 不用道具 | 若候選受傷，從首次受傷前的盤面改一手，再試兩手。若有可用道具且仍受傷，通常把總額度的五分之一留到用藥階段 |
| 使用道具 | 只在無道具候選仍受傷、且能到達相應盤面時開分支。若沒有可展開的道具選擇，餘額回到一般搜尋 |
| 沿用路線 | 沿用時不產生新候選，當次預算和嘗試數都是 0 |

`batch_width` 依目前盤面已使用的候選和隨機結果估計下一批容量。`v8_reserve` 只能收下有空間容納完整結果組的候選。可用命令、剩餘額度、剪枝及提前結束會影響實際分配。沒有固定的複查比例或額外延伸回合。

### 搜尋與排序

`prepare_forks` 重用到受傷點之前的共同盤面。有限差異搜尋嘗試修改原路徑的一手或兩手，再從變化後的盤面展開。受擊、累計失血與已用道具不會隨後續治療減少。`cannot_improve` 用已累積的成本剪去無法改善存活解的部分分支。

`compare_plan` 先比較是否存活。都未存活時先比較能多撐幾回合。其餘依序比較復活次數、受擊次數、累計失血與消耗品數。可確認的無傷勝法再比破盾數、指令數、裝填數與回合數。其他平手條件還包括第一個消耗回合的風險、終局、可觀測資訊、進度和攻擊時機。單步評分用來產生候選，最後由完整路線的比較結果決定。

同一隨機事件揭示前，指令及使用的道具必須一致。可區分的結果揭示後才可各自選動作。`reduce_outcomes` 以不利分支比較風險，將各分支的最短安全範圍保留下來。模擬抽樣或無法分辨的結果不能當成確定無傷的證明。

### 用藥與後續回合

`hurt_at` 用指令位置記錄受傷，包含免費指令。`add_children` 從受傷前的盤面分出各種持有道具的選擇。每個節點記錄用藥後的庫存、剩餘時間和目前找到的最佳後續。仍會受傷的節點可以再改動作及展開下一瓶。相同的盤面及路徑成本符合合併條件時共用搜尋結果。`v8_choose` 由最深層往回比較，不需要再模擬一次。

`injury_branch` 要求用藥前的操作符合無道具對照，在受傷點用藥，並且降低預測傷害成本。用掉第一瓶後，後一瓶要跟用掉第一瓶後的對照比較。每次只送出一瓶。有限預算及未揭示的資訊都可能使估計有誤，無法證明選到的瓶數是全局最小值。

### F11 全場模式

`FullRun.cs` 共用原本的求解器和停止檢查。F9 只控制戰鬥，F11 會在主選單優先續局，沒有進度時才開新局。進入營地後沿用目前的英雄、天數及牌組。途中啟用會從當前房間開始。F11 模式下再按 F11 或按 F9 都會停。結算、返回主選單或取消後，正式版不會自動開下一局。

全場控制器負責地圖、獎勵、商店和升級，用啟發式評估當前選擇。商店使用當局金幣，每次進店最多四筆花費。控制器不自動出售物品或消耗營地解鎖貨幣。玩家已放入升級槽的武器會讓控制器等待。正式版沒有測試副本的存檔轉向、幀率設定、測試時鐘或關閉遊戲功能。

### 連續執行和中斷

| `forecasts.selection.execution` | 行為 |
| --- | --- |
| `search` | 依最新盤面重新規劃 |
| `sameTurnContinuation` | 免費操作或用藥後，在同一回合接下一條指令 |
| `plannedSequence` | 消耗一回合後，接著走前次選出的安全路線 |

`continuation_context` 保留戰鬥、房間、敵人身分、武器、技能與實際背包順序。`agrees_with_prediction` 只比對上一手的預測結果與最新盤面。`reuse_route` 還要求回合、指令、庫存與合法性都符合。遇到隨機事件、重複的跨回合局面或預測不符，就回到搜尋。每次只交給遊戲一條指令。

跨回合沿用需要原路線無傷、沒有待用道具，且扣除剛走完的一回合後仍有安全覆蓋。下一個消耗回合的動作可以觸發揭示，揭示之後必須重讀盤面。只有當前指令已消耗的盾能從剩餘路徑扣除。

### D6 的一回合檢查

`dice_baseline` 先比較不用 D6 的短期走法，包含直接行動或先用一瓶其他可用物品。若已找到存活走法就保留 D6。沒有已知存活選項時，未能確認的對照也會擋下重擲。短期檢查允許一次免費翻面接動作，以及攻擊時直接使用就緒的免費武器。它沒有窮舉所有免費動作串或重擲後再用藥的策略。

`reroll_options` 依敵人的位置、朝向、武器及可行動能力列出建模中的新意圖，取各敵人選項的組合。組合數可多可少。`reserve_dice` 要求能一次容納整組、至多 1,024 組且不超過當下剩餘開局預算的一半。`assess_dice` 為每組找一手能存活的應對，`choose_dice` 看各組中最差的結果。任何一組致命或未解就保留 D6。成功時只送出 `POTION D6`，等實際盤面揭示後重算。現在只看一個消耗回合，沒有第二回合的局部 AND–OR 搜尋。

## 如何讀取結果

| 欄位 | 解讀 |
| --- | --- |
| `depths.12[0].turns`、`forecasts.comparisonDepth` | 候選模擬到的回合數及本次比較範圍。接續時沿用剩下的深度 |
| `forecasts.selection.zero` | 無道具對照的存活、受擊、失血、受傷指令與覆蓋範圍 |
| `forecasts.selection.coveredTurns`、`progress.safePaidTurns` | 已覆蓋回合與連續安全回合。判斷不確定性還需參考 `outcomeScope`、`firstChanceAction` 及 `uncertainty` |
| `forecasts.targetTotal`、`routeAttempts`、`budgetUnused` | 本次上限、實際嘗試和餘額 |
| `forecasts.allocation` | 一般搜尋、改一手、改兩手、使用道具和 D6 的實際次數。各項合計等於 `routeAttempts` |
| `forecasts.routes` | 同一批嘗試按主路線、隨機結果和 D6 拆分。`review` 和 `extension` 保留為 0 |
| `forecasts.stepTransitions` | 動作評分與模擬的狀態轉移次數，與路線數分開計量 |
| `forecasts.hybrid` | 硬體、預測是否吻合、可用的既有路徑及主批次時間 |
| `forecasts.extraSearch` | 補入剩餘額度的批次數、時間和停止原因 |
| `depths.12[0].consumablePlan` | 預計用藥的順序、回合與揭示條件。只提交當下可用且獲選的第一條命令 |

## 離線演算法測試

下列 C++14 測試會直接引用裝置程式，以單執行緒運作，不需要遊戲或顯卡。請在倉庫根目錄使用 Clang。這些測試不涵蓋 GPU 的並行時序，仍須執行上面的實卡測試。

```powershell
foreach ($name in @('Chance', 'Frontier', 'ThreePotions', 'Monk', 'Mirror', 'Window', 'Guard')) {
    $exe = Join-Path $env:TEMP ('sidestep-' + [Guid]::NewGuid().ToString('N') + '.exe')
    clang++ -std=c++14 -O2 -I solver "tests/$name.cpp" -o $exe
    if ($LASTEXITCODE) { throw 'Compilation failed' }
    & $exe
    if ($LASTEXITCODE) { throw 'Test failed' }
    Remove-Item -LiteralPath $exe
}
```

`Chance.cpp` 檢查隨機分支、共同指令與風險排序。`Frontier.cpp` 檢查路線配額及受傷前的替代動作。`Window.cpp` 檢查免費操作、跨回合接續及中斷條件。

`ThreePotions.cpp` 涵蓋多瓶用藥、剩餘庫存及用藥後的對照。`Monk.cpp` 檢查免費轉身和踢擊。`Mirror.cpp` 與 `Guard.cpp` 涵蓋武器、換位、明暗格及護衛效果。

## 無視窗整局測試

這是 Windows Steam 版的本機整合測試。需要已安裝並持有的遊戲、運作中的 Steam、安裝器先前核對過的離線快取、可用的 CUDA 和 Python 3.10 以上。遊戲本身、存檔、編譯過的外掛及 Python 都不在原始碼壓縮檔內。測試目錄會含私人存檔與本機遊戲副本，請留在自己的電腦上。測試仍透過 Steam，遊玩時間可能計入 Steam。

在原始碼根目錄執行以下指令。預設快取位於 `%LOCALAPPDATA%\SidestepShogun\cache`。若安裝時用了自訂快取，請在指令末尾加上 `--cache "該快取資料夾"`。第一次指定一個還沒建立的資料夾。

```powershell
python -B tests\headless\lab.py all --dir ".\private-run"
```

- `prepare` 準備獨立遊戲副本。`build` 在副本內編譯。`play` 執行一局。`all` 依序完成三步。若只更新求解器，在同一資料夾先 `build` 再 `play` 即可。`play --resume` 從該副本已保存的進度繼續。`--stop-after-tile` 只驗到新選的武器確實出現在下一戰的手牌就停止。
- 預設從 `Wanderer` 第 1 天開局，複製一般設定與既有解鎖資料。若在準備階段指定 `--copy-run`，另複製目前的進度並開啟續局。測試腳本沿用 F11 的全場控制器、戰鬥求解器與指令檢查。只花當局遊戲金幣。
- 在隔離副本中可用 `--hero Ronin --day 7` 指定開局職業與天數。可選 `Wanderer`、`Ronin`、`Shadow`、`Jujitsuka`、`ChainMaster`。新局沿用第一套起始牌組。營地選角及進入戰鬥後都要核對實際職業，失敗會停止。續局只核對指定值，不替換角色。測試程式不變更職業解鎖記錄。
- 直接測第 7 天可用 `python -B tests\headless\lab.py all --dir ".\private-day7" --day 7 --sprint`。新局在營地選擇指定天數。續局加上 `--resume --day 7` 只核對原存檔難度。第 7 天進入戰鬥後，核對精英敵人、降低掉落、腐化頭目、敵人血量提高、主角血量降低和全面腐化。天數或任一效果不符就停止。可從 `report.json` 核對 `activeDay`、`startingHero`、`startingMaxHP` 和 `corruptionEverywhere`。
- `Isolate.ps1` 只讀取來源遊戲。在新的副本內，將遊戲 6 處存檔路徑指向 `test-profile`，停用該副本的成就寫入流程。重新讀取副本核對後才複製啟動程式。遊戲組件結構不符時停止。啟動前後核對來源組件與正式 `.dat` 檔案。若另開正式遊戲改過存檔，請建立新測試資料夾。
- 背景使用 Unity `-batchmode -nographics`。在本機的 Windows 版仍可能初始化 Direct3D，程式會要求跳過例行繪製，保留 CUDA。遇到非 ASCII 路徑時，啟動器為副本暫時指定一個空閒磁碟代號，結束時核對目標並解除。不要移動整個副本，因為隔離的存檔路徑在建置時就已固定。
- 只載入原先已啟用的 Mechanical Fixes 及必要的測試元件。停用無人操作時不需要的模組選單鍵盤檢查與滑鼠偵測。領獎動畫偶爾在交付之後清掉台座。已在牌組且離開台座的武器不會重複交付或被刪除。若領取武器的動畫沒有交付，僅在遊戲已接受該次選擇、選中的台座仍有同一把武器且尚未入手時，呼叫遊戲原本的交付函式。紀錄會註明何時補做。沒有修改傷害、血量、敵人、掉落、隨機結果或勝負判定。
- 平常以 240 FPS 為目標，戰鬥的每幀以 1/20 秒推進，商店和獎勵則用 1/60 秒。用 `--sprint` 可在整段測試中解除測試程式設定的幀率上限，保留原本的牌組、回合規則及完整的求解預算。實際速度取決於顯卡和盤面。
- `report.json` 中的 `execution` 分列各種執行方式的次數、中位耗時與總耗時，另外統計遊戲回合與實際出手，排除營地移動。`longestStreak` 以同一場的畫面回合編號計算，免費指令不重複計數。`withoutAttack` 最長連續沒有下達攻擊的回合，`withoutEnemyDamageOrShield` 最長連續沒打掉任何敵人血量、護盾或消滅敵人的回合，`withoutHeroHitOrShield` 只看主角直接造成的命中。這些數字也包含合理等待、轉身和裝填。
- `observedHeroes` 和 `kernels` 列出實際讀盤時的職業與求解器核心。每筆決策都會核對預算總和、上限和單位，異常次數見 `budgetErrors`。`itemReasons` 是實際提出用藥命令的理由。`localReviews` 統計有限回合的檢查次數及採用次數。
- 可在測試資料夾內建立空檔 `stop-cuda.request` 請求停止。`engine-run.log` 記錄過程，`outcome.txt` 記錄結果，`report.json` 彙整當次資料。`WIN` 與 `LOSS` 來自遊戲的 GameOver 事件。`STOP` 是中途停止，`TILE` 只代表武器交付檢查成功。接續遊玩前的紀錄會移入 `history`。每次執行最多一小時。
- 完整逐手紀錄保存在測試副本的 `BepInEx\sidestep\runtime\state.jsonl`。執行期間不開正式版。正常 `Install.cmd` 不編譯或載入 `tests/headless`。
