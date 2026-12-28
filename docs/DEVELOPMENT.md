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

`hardware_unit` 計算 `U = min(slots, max(1, SM 數) × 每 SM 常駐區塊數 × 64)`。常駐數取主要 rollout 核心的最低值，沒有資料時用 4。可用顯存會限制 `slots`。分配常數集中在 `cuda_search.cu` 的 `PROBE_SHARE`、`INJURY_SHARE` 與 `OPENING_SHARE`。有物品可考慮時，先用約三成做零消耗探查，之後按下表補足。以下比例包含第一批。實際值依區塊取整、候選數和分支大小調整。

| 探查結果 | 零消耗 | 允許用藥 | 複查與延伸 |
| --- | ---: | ---: | ---: |
| 零消耗無傷勝，或沒有道具 | 80% | 0% | 20% |
| 存活，尚未找到無傷勝法 | 50% | 30% | 20% |
| 死亡、復活或範圍不完整 | 30% | 50% | 20% |

允許用藥的路線也可以一瓶都不用。主搜尋看 12 個消耗回合，最多複查 4 組起手，有完整對照才將比較延伸到第 16 回合。確定性的一手無傷收尾仍經過實際轉移和一般排名。沒有其他值得嘗試的路線時可提早結束。

`_enqueue` 的 CUDA Graph 和直接啟動共用同一套核心。`_fill_unit` 只補剩餘路線。每次回覆必須滿足 `0 < routeAttempts = primary + siblings + review + extension + dice_trials ≤ U`。逐層搜尋展開的動作、揭露前的檢查與重播步數另計。因此相同的路線預算仍可能花不同時間。舊版明鏡的線上 AND–OR 圖、圖配額和第二輪減傷搜尋已移除。前緣寬度、動作、庫存與分支緩衝區仍有界限。

主搜尋的 `v8_reserve` 和 `v8_reduce` 以 128 個執行緒協作。前者平行準備每一列和雜湊值，按固定順序分配同組的隨機結果。後者平行複製候選、選出各類路線，用相鄰區間合併結果。分數相同時保留較早的候選，避免因執行順序改變出手。一次決策的搜尋上限仍由 `hardware_unit` 決定。測試可用同一份已編譯的程式，在停用 CUDA Graph 的情況下改變這兩個核心的啟動寬度，比對完整輸出。

### 風險與選招

1. `visible_responses` 和 `reduce_outcomes` 先核對揭示前的共同動作與用藥。同一可見結果不能暗中依賴隱藏資訊決定下一手。先看最壞情形，分支和權重齊全時再比較已知的無傷、失血和受擊權重，保留佐藤的條件權重。禁止用未涵蓋的分支宣稱無傷勝。揭示後在同一可見狀態挑選應對時，保留已確認的存活勝法。比較各結果的最壞損失仍採用原有順序。
2. 先保留不用道具的無傷勝法。已確認不需復活的勝法也優先於未完成的預測。主搜尋保留長對照和實際可走的進攻、閃避。未解路線的已知長度用於選擇對照。已有可用的免道具進攻或閃避時，`select_policy` 先使用它。否則依 `permission` 取得道具資格，完整比較先於局部保護。
3. `compare_plan` 先處理無傷勝、確定能活著過關的勝法、無傷清波。無傷勝依序比用量、破盾數、命令數、裝填數、回合數。無傷清波將回合數放在命令數之前。其餘先比較最壞分支的死亡、復活、累計失血、受擊次數。兩邊都死時優先選晚死。整體傷害相同再比第一個消耗回合的復活、失血及受擊，接著看分支完整度、機率、完成、用量、破盾、進度與操作。平手時依道具、指令與實體槽位固定排序。
4. 可在同一消耗回合前使用多瓶。每次使用都更新庫存，撿到新道具不會抵銷用量。`focus_line` 與 `recheck_dose` 嘗試拿掉或延後用藥，再模擬後續。預算有限，結果是已找到的選擇，不能推得全域最省或最晚。
5. 上一手計畫須在新盤面重驗，符合條件的進攻段落可獨立保留。`legal_commitment` 檢查首令，`guard_decision` 再核對本輪物件、完整盤面、序號、回合、戰鬥世代、庫存、候選及准用理由。C# 拒收同時包含 `BEST` 和 `POTION` 或兩者都沒有的回覆。`ORDER` 與 `REPLACE` 只描述當次動作使用的槽位。每次送出後重新讀盤。F9 和 F11 都能在計算途中取消。

擁有 ComboDeal 時，已知本回合用量為零的第一瓶可正常結算。計數未知或這瓶將觸發另一件道具時，`uncertainty` 會標示 `comboDealDraw`。預測中的獎勵不會當成庫存。若已知眼前致命，單靠原有道具就能活過這一回合，仍可標為局部急救並重讀盤面。

### 有限回合的用藥判定

- `opening_rank` 直接使用既有起手展開的結果。免費指令會連同原本展開的下一步看待。仍未耗回合、隨機結果不明等情形保留可逃脫的可能。若最佳起手仍會失血，`forcedHit` 才會成立。這個分類不增加模擬輪次。
- `seed_line` 在混合搜尋中利用同首招的盾牌起手，沿用無道具、無分岔的受傷勝法。每一步仍以用盾後的狀態結算。若原本的動作已經不合法，從該步恢復一般展開。這個起手使用既有的路線額度。
- `preventDamage` 也涵蓋起手必傷且沒有已知無傷起手的完整勝局。此時一件持有道具若能避免第一個消耗回合的受傷、降低總失血，且仍能確認不靠復活取勝，便可以使用。單靠縮短預測或延後相同傷害不符合這項條件。
- `protectWindow` 限一件持有道具。若不用藥也能在預期受傷前保持無傷，就留著道具。確定起手失血時，保護期需達到 `min(2, 對照已知回合)`。破盾後的保護期取 `min(intact, covered)`，盾的耗損另外計價。其餘未解對照保留原先的同一首令擋盾或覆蓋完整已知期間與後一手的條件。若可延後到第二回合且仍能保護同一危險，優先延後。完整解先於局部解。
- 一般換波保留當波計時和人數門檻。送往搜尋的請求不再抽樣後續波的配置。各分支都到達一般換波才標記 `wave_ready`。清空、無傷、無待處理威脅且結果完整才是 `clean_wave`。一般召喚、頭目轉階段、視野截止、仍有舊敵人都不算清空。換波也不算勝利。
- `verify_urgent` 處理起手全部致命、已有完整的第一回合死亡對照、一般救援仍未找到可用解的情形。對同一條合法指令分別檢查省略和使用一件持有道具的結果。前者必須確定死亡，後者必須活下來且不靠復活或撿物。揭示後逐一檢查可見局面，每個局面都必須有一條指令能安全應付該指令的所有結果。只記錄用藥後第一個消耗回合，保留失血和受擊數。第二步只用來檢查是否有退路。這項檢查最多花掉剩餘複查額度的一半，另設 384 次上限，已扣除保留給 D6 的份額。
- 若第一個消耗回合有抽招，快速判斷可能無法確認致命。`all_openings_fatal` 會檢查可處理的免費移出佇列、轉身與消耗回合。當免費裝填、轉身傷害、未解效果或額度不足使它無法確認時，就放棄這項急救證明。完整列出的當次抽招可以結算。若同一個池子的下次抽招仍有隱藏條件，`draw_index` 才將該次標為未解。
- `verify_urgent` 直接走訪 `Openings`，不要求該起手先贏得長路線的比較。使用後的第一步由 `rescue_step` 檢查，`safe_replies` 只允許依照已經看得見的差異改變下一手，分支不全或觀察無法區分就放棄。`survivalReview.noItemChecks` 和 `survivalReview.checks` 分別記錄不用道具的致命檢查與用藥比較，兩者都會扣除額度。
- `localSurvival` 可以代表上述局部急救或一般搜尋已找到的存活方案。新檢查成立時，`survivalReview.selected` 為真。主機另核對死亡對照、實際道具、消耗回合、結果數及複查額度。遊戲只收到一條用藥指令，接著重讀盤面。

### F11 全場模式

`FullRun.cs` 共用原本的求解器和停止檢查。F9 只控制戰鬥，F11 會在主選單優先續局，沒有進度時才開新局。進入營地後沿用目前的英雄、天數及牌組。途中啟用會從當前房間開始。F11 模式下再按 F11 或按 F9 都會停。結算、返回主選單或取消後，正式版不會自動開下一局。

全場控制器負責地圖、獎勵、商店和升級，用啟發式評估當前選擇。商店使用當局金幣，每次進店最多四筆花費。控制器不自動出售物品或消耗營地解鎖貨幣。玩家已放入升級槽的武器會讓控制器等待。正式版沒有測試副本的存檔轉向、幀率設定、測試時鐘或關閉遊戲功能。

### 連續執行和中斷

`forecasts.selection.execution` 說明當次如何出招。

| 值 | 意義 |
| --- | --- |
| `search` | 正常搜尋。仍可在一手確定收尾等情形提前結束 |
| `shortCleanWin` | 第一批已覆蓋起手，且確認三條指令內能無傷、零消耗、不破盾收尾 |
| `immediateSafeKill` | 第一批已有當下擊殺並安全到達波次觀察點的解，保留下一波的不確定性 |
| `verifiedSequence` | 按原計畫繼續。新增候選為零，只計一次重播 |
| `scheduledDose` | 用藥、同前綴的獨立零消耗對照、省略該道具的反證各重播一次 |
| `bossPressure` | 已比較第一批起手，能安全削血並接招。略過剩餘批次 |
| `verifiedBossSequence` | 重新驗證削血及一次防守。每個可能的首次揭示各計一次重播，無揭示時計一次 |
| `verifiedRescueStep` | 急救用藥後精確符合預測，重驗唯一的第一手和每個可能的結果，允許已計入的非致命失血。揭示後重新決策 |

1. Python 的 `continuation_context` 比對同一個戰鬥世代、房間、波次、技能、牌組順序、背包順序、地上物與金幣。新出現的敵人身分會讓接續失效。重啟代打或從 F9 切換到 F11 會改變世代。
2. `journal_begin` 檢查實際經過的回合、上一條指令和上一手預測的完整模擬狀態。免費翻面、裝填及卸下均有各自的判定。一般路線只接續首次揭示之前已確認的指令，或沒有隨機分支的完整勝法。頭目和預定用藥的檢查另列於下方。
3. `v8_follow` 在起手評分之前，用最新盤面逐條核對既有順序的合法性與效果。一般接續只要會受傷、耗盾、用藥、撿東西、遇到未解的觀察或無法如期打到目標，即回到正常規劃。已做的重播會扣掉本輪額度，後續複查不會覆蓋這筆計數。`verifiedSequence` 不展開起手評分、道具、風險前緣、額外路線或 D6。執行完一段便依新盤面決策。
4. `useful_batch` 在零消耗第一批完成排序後才判定是否提前停止，結果不依 GPU 執行緒誰先完成而定。提前停止可能錯過成本更低的其他路線。完整的舊路線不會排進遊戲輸入列，每次仍由遊戲接受一條經檢查的命令。

### 預約持有的道具

要預約未來的道具，`publish_line` 只保留已獲授權、同一條確定路線中只用一瓶持有道具、無傷且不破盾收尾的情況。另選同一起手的獨立零消耗對照，必須可確認其結果。`follow_dose` 會重播對照、用藥路線和省略這瓶的版本，用當前盤面重新核准。缺少對照、用藥已無必要、背包順序有變化、手動使用或賣出都會讓快速接續失效。預定時機到來才送 `POTION`。使用之後，背包必須恰好少了該瓶，效果也要符合預測，才能接續剩下的收尾指令。若用藥後仍有已確認安全且有實際進展的共同段落，`after_dose` 也能提名它供重驗。遇到揭示、已知受傷、撿物或下一瓶就停止接續。

`consumablePlan` 每筆標有 `afterPaidTurns`、`plannedTurn`、`commitNow` 和 `conditionalOnReveal`。免費轉向、免費裝填、卸下與使用道具不耗回合。多瓶或未來才取得的道具仍可參與一般搜尋，每次送出前都需按最新盤面決定。

### 頭目削血與短期避險

`record_window` 記錄連續安全的消耗回合。拿實際頭目原始編號、種類、階段和生命上限核對，雙王以共享血量的主體計算。消失的敵人、新階段、打在小兵身上的傷害和溢傷都不會虛增削血。以出手前 HP 為基準，在第 `t` 回合命中，計入該回合與第 `t + 1` 回合結束時淨減血量的較小值 `d`。同一段有多個機會時，以整數交叉相乘比較 `d / (t + 1)`。同效率先選較早打到、較少指令及安全回合較長者。

證明只到這段攻防結束。中途有未解狀態、受擊、破盾、復活、撿物、用藥或只抽樣的結果，就不能延長這段安全時間。第一個揭示若有多條分支，必須列完、揭示前的指令一致，且各分支都確認同一擊。傷害與安全回合取最小值。`prefer_pressure` 不取代已確認的零消耗無傷勝局，也保留任何已確認存活且不靠復活的勝法。完整搜尋仍可選擇會受傷的勝法。

`useful_batch` 提前停止另要求已涵蓋起手，三個消耗回合內至少削掉頭目目前一成血量，確認安全接一回合。接招後仍有明顯威脅時還要再驗一回合。低於一成只會失去這項提前停止的資格。`follow_boss` 在新盤面重播到防守結束，若這一擊會揭示出招，同一後續必須對每個結果都合法、安全且達到原削血量。漏了分支、傷害降低或回應無效就重新搜尋。遊戲一旦揭示新狀態，就從實際結果重新決策。

`localEscape` 可捨棄即將致死的對照，改走已驗證能活過該回合的路。更遠處的未解抽招不會抹掉眼前能確認的安全回合。一般未解路線若第一回合就會受傷，也可改採能確認至少兩回合安全的候選。這些局部結果不核准用藥，也不宣稱整場勝利。

`better_escape` 先區分存活和失敗，再看連續安全回合。當零消耗對照仍有未解部分，`prefer_escape` 取共同可見範圍 `h = min(a.covered, b.covered)`。若 `h ≥ 2`，對照在範圍內已失血而另一條存活路線全程安全，就能優先避開。保留兩類候選，一類依連續安全回合排名，另一類限於安全回合已涵蓋自身已知範圍的路線。各自選出代表後，才與固定對照比較。若把 `min` 放進每兩條路線的排序，三組對手的比較範圍可能不同，無法保證排序具有遞移性。

若零消耗對照和削血路線都只在未解的遠端模擬中死亡，`pressure_candidate` 可以提名在首次揭示前已經削血並完成接招的候選。`verify_pressure` 從原盤面逐步重播，不允許隱藏分支、用藥、撿物、扣血或破盾。只能採用已重現的淨削血。後續複查若找到可靠存活對照，撤回這項優先權。

若未解對照馬上會受傷，而另一條路線僅在較後的未解段落死亡，`prepare_escape` 可在至多 12 個可見結果上驗證新的迴避方案。揭示之前只能選同一串指令。揭示之後，每個不同的可見結果可以選不同的等待、左移、右移組合，最多再驗三個消耗回合。未列完、出現相同觀察而無法區分、耗用道具、失血、破盾或回合不足都會取消採用。只提交揭示之前的確定段落。每次試走包括失敗在內都記入 `review`。

若未解對照仍存活但首回合會失血，且沒有可直接採用的安全方案，`review_escape` 可複查攻擊或撤退。第一步及各可見結果的下一步都要安全，只送出第一步。這項複查不會把兩回合的存活當成勝利，也不會預先承諾揭示後的動作。

### 重算後的攻擊時機

`control_better` 保留較長的零消耗對照，`advance_better` 另存已驗證且無傷的進攻候選。進攻必須完整結算到達目標的回合。只有實際傷害、破敵盾、擊殺或清場能觸發首次進展。已確認的零消耗無傷勝局仍然優先。

`find_slot` 在完整路線表比對整份 `Plan`。同一條代表動作若另有分支較早命中、失血或消耗不同，就必須保留兩筆。只統計起手搭配的表才以頭兩條指令去重。`compare_plan` 只區分整體策略、單一分支和保留平手。`publish_choice` 統一一般搜尋與補足預算後的核對。

`arrival` 計入消耗回合和所有指令，依序比較。免費操作也會消耗一條指令。`first_kill` 在同距離時區分首次擊殺。隨機結果依共同前綴及已揭示資訊分組。每一個結果都要有可行的後續，取其中最慢者。若某一分支未完成、欠缺可見資訊或只做過抽樣，就不授予整組無傷進展的上界。檢查的只是搜尋實際產生的分支和策略。

`journal_begin` 辨識盤面、背包、操作與實際經過的回合。上一個安全目標若在首次隨機事件前就能達成，僅保留事件前的共同指令。`replay_progress` 用新盤面另行逐步重算，從既有複查額度扣一條路線。未通過檢查就放棄該承諾。通過時，優先保留不晚於剩餘距離的可行攻勢。完整無傷勝法、較低風險與較少護盾損失仍可取代它。

若只驗到先前的確定段落，輸出 `verifiedPrefix` 及實際覆蓋回合。沿用的舊計畫不會取得用藥授權，也不能作為通關證明。另有獨立的眼前急救會使用相同的範圍標記，須同時核對本輪的 `localSurvival` 和 `survivalReview`。在相同戰鬥中，主機保存最近 48 次決策的輸入和首令。第三次遇到同一輸入、同一動作且兩次舊距離都不比這次長時，停止自動出手並記錄原因。重複查詢同一個快照不累計次數。判斷重複時，已到期的波次倒數統一視為零，保留原輸入供模擬用。

### D6 的一回合檢查

`dice_baseline` 先比較不用 D6 的短期走法，包含直接行動或先用一瓶其他可用物品。若已找到存活走法就保留 D6。沒有已知存活選項時，未能確認的對照也會擋下重擲。短期檢查允許一次免費翻面接動作，以及攻擊時直接使用就緒的免費武器。它沒有窮舉所有免費動作串或重擲後再用藥的策略。

`reroll_options` 依敵人的位置、朝向、武器及可行動能力列出建模中的新意圖，取各敵人選項的組合。組合數可多可少。`reserve_dice` 要求能一次容納整組、至多 1,024 組且不超過當下剩餘開局預算的一半。`assess_dice` 為每組找一手能存活的應對，`choose_dice` 看各組中最差的結果。任何一組致命或未解就保留 D6。成功時只送出 `POTION D6`，等實際盤面揭示後重算。現在只看一個消耗回合，沒有第二回合的局部 AND–OR 搜尋。

## 如何讀取結果

用 `basedOnStateSeq` 對應盤面。`depths["12"][0]` 是本輪首選的預測。`zeroUseUnhurtWin = found` 代表已找到模型內零消耗無傷勝法，`notFound` 只代表本輪未找到。`hpLost` 與 `shieldBreaks` 是整條預測，`firstHpLost` 與 `firstShieldBreaks` 僅限首個消耗回合。D6 尚未揭示，請另看 `dice`。

| 欄位 | 解讀 |
| --- | --- |
| `outcomeScope` | `resolved` 為模型內終局，`death` 為死亡，`observationBoundary` 為觀測邊界，`horizon` 為目前深度，`unresolved` 為資訊或分支不完整，`observeAgain` 為重擲待觀察，`verifiedPrefix` 為已重驗的有限段落 |
| `forecasts.selection.reason` | `save` 保留，`preventDamage` 避免全部傷害或在勝局中擋下必傷起手並減少總失血，`preventDeath` 免死，`preventRevival` 免復活，`localSurvival` 局部存活，`rerollSurvival` 重擲急救，`protectWindow` 近兩回合的防傷 |
| `forecasts.selection.progress` | `arrival`、`firstKill`、`zeroControl`、`priorBound` 都以 `paid` 和 `commands` 表示。`replay` 記錄重驗，`keptBound` 表示是否守住可重驗的距離，`prefixOnly` 標出只驗到確定段落的走法 |
| `forecasts.selection.progress.boss` | `hpReduction` 是接招後仍保留的削血，`hit` 是打到的回合和指令，`replyByCommand` 是該預測的接招指令，`threatAfterReply` 是接招後的威脅 |
| `forecasts.selection.progress` 的其他欄位 | `targetsBoss` 表示依削血選擇，`localEscape` 表示優先避難，`safePaidTurns` 是連續確認安全的消耗回合數 |
| `escapeReview`、`survivalReview`、`bossPrefixChecks` | `progress` 下的避險、眼前急救和削血複查記錄。次數已列入 `review` |
| `forecasts.selection.zero`、`coveredTurns` | 零消耗對照、已涵蓋的回合。局部存活不等於無傷通關 |
| `forecasts.selection.truncated`、`partialGroups` | 動作、單步用量、分支、開局或前緣的截斷，以及不完整的結果組 |
| `forecasts.stages`、`routes` | 各階段目標和實際分配、五類嘗試帳目。可回收空位，兩表從不同角度描述同一批工作 |
| `forecasts.stepCounts`、`readbacks` | 各種轉移與檢查的計數、搜尋結果回讀次數，部分計數重疊 |
| `forecasts.hybrid.hardware` | `smCount`、`blocksPerSM`、`blockThreads`、`scratchSlots`、`routeUnit` 及固定為 1 的 `maxUnits` |
| `forecasts.hybrid.initialStreamMs` | 初次提交的 CUDA events 間隔。Graph 包含擷取的傳輸，直接啟動在回讀前結束。事件不可用時為空 |
| `forecasts.hybrid.mainMs`、`forecasts.extraSearch.breadthSeconds` | 主機端主批次含適用的路線延續檢查，以毫秒計。補搜另以秒計。整份回覆的處理時間見 `seconds` |
| `dice` | 手持 D6 時回報 `outcomes`、`reserved`、`checked`、`paidHorizon`、`used`、`reason`。`probabilities = unknown` 表示沒有假設等機率 |

在 `forecasts.hybrid` 可以分辨搜尋做了多少工作和哪裡開始不完整。

| 欄位 | 意義 |
| --- | --- |
| `mainTurns`、`deepestPaidTurn` | 主搜尋選用的深度、逐層搜尋實際到達過的最深回合 |
| `frontierEdges`、`dangerEdges` | 前者為逐層搜尋嘗試的動作數。後者保留供舊版紀錄相容，現為 0 |
| `exactMerges`、`dominated`、`costBounds` | 等價合併、被更好前綴支配、因成本界限而略過的數量 |
| `untriedEdges`、`beamDrops` | 容量限制下未展開的動作和未保留的候選 |
| `firstCapacityCut`、`firstModelGap` | 基礎逐層搜尋首次因容量或模型與策略限制而不完整的動作層 |
| `predictionMatched`、`suffixSeeds` | 實際盤面有沒有符合上次預測、用於重搜的舊計畫數 |
| `idleTurns`、`delayRemaining` | 已經過的停滯回合與剩餘等待額度 |

不要把展開數、主搜尋路線數、保存的狀態數相加。它們計量不同，而且可能重疊。`modeledUnhurtWin` 需要已解決戰鬥且通過模型內的檢查。只有 `hpLost = 0` 時，還要看 `outcomeScope` 和 `uncertainty`。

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

`Window.cpp` 測試路線延續、攻擊範圍、進度追蹤與安全限制。

`Chance.cpp` 測佐藤權重、揭示前的共同前綴、漏掉結果時的判斷及排序。`Frontier.cpp` 以 16 組合成盤面比較完整展開與合併後的結果，也涵蓋 12 至 16 回合的延伸條件、固定路線上限、等待回充、免費轉身和 24 回合的停滯上限。

`ThreePotions.cpp` 列舉兩面夾擊時的可用道具及出招順序，驗證少了任何一瓶都活不過第一回合的例子，也會檢查擴充背包與中途用藥。

`Monk.cpp` 驗證免費轉身能造成踢擊時保留必要的連續轉身。當完整連踢超過逐層搜尋的 32 層時，程式會在確定性模擬中另驗證最多 48 次踢擊。能驗證無傷收尾才採用這個例外。只保存前綴，標記 `freeKickLimit`，後續仍會讀盤重算。

`Mirror.cpp` 沿用舊檔名方便既有腳本呼叫，檢查特殊動作、Baru 牆前換位、信長在明暗格的攻擊與附加效果、可見結果、D6 不完整時保留、用藥資格及排序。`Guard.cpp` 檢查格擋、反擊、擋住碰撞和跨回合防禦。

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
