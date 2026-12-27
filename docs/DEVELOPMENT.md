# 建置、測試與排錯

## 安裝器怎麼判斷這台電腦

1. `Setup.ps1` 核對經固定雜湊的 Windows x64 Python 壓縮檔，解到一次性工作目錄。每次都重新驗證快取。
2. `install/detect.py` 查詢 Steam 登錄資訊、新舊格式的 `libraryfolders.vdf` 和 App ID 2084000 的 manifest。再檢查 x64 執行檔及 Managed 組件。可以用 `-GameDir` 手動指定位置。
3. 已安裝的 BepInEx 必須是第 5 版，Doorstop 要啟用並指向對應的 Preloader。現有載入器設定不會被重寫。對未辨識的同名檔案預設停止安裝。
4. `install/sources.py` 核對依賴，將[轉接清單](../bridge/upstream.json)套用到六個指定上游檔案。每筆編輯為「起始行、移除行數、新行」。行號由 1 起算。新行可以是文字、原檔片段，或由數個片段組合。原檔片段為「行號、由 0 起算的字元位置、長度」。前後雜湊都要通過。
5. C# 編譯器引用玩家電腦上的遊戲和 BepInEx 組件。CUDA 驅動列出可見裝置，NVRTC 提供支援的架構。預設從相容裝置中優先選顯示記憶體較大者，其次比較運算能力。若需要，可在啟動安裝器與遊戲前設定同一個 `SIDESTEP_DEVICE` 裝置序號。不要隨意指定另一張卡的架構。
6. 在暫存區編譯，用合成棋盤實際試算。安裝器會檢查明鏡能否驗證一回合無傷解、版本與核心雜湊是否相符，以及未知武器是否暫停。顯示記憶體連最小搜尋表都放不下時，安裝會停止。更新時只替換雜湊仍符合記錄的檔案。一般寫入失敗時會嘗試還原本次修改。斷電與強制終止不保證能自動還原。
7. 每次開始遊戲，外掛檢查啟用的模組。F9 會先檢查戰鬥是否可操作，送出盤面，回傳後重新比對狀態和操作權。切換模組、房間或波次時會更新判斷局面是否重複的依據。

安裝與移除會先阻止同一個工作階段內的第二份安裝器同時修改相同遊戲。寫入及復原時會短暫獨占遊戲執行檔，確認遊戲程序和該目錄下的求解器都已結束。若其他程式同時變更某個檔案，復原作業會保留外部變更，並列出原始備份的位置。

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
& (Join-Path $runtime 'python\python.exe') -I -B -X utf8 .\tests\test_gpu.py $runtime
```

## 用相同盤面比較兩個版本

更新前先把舊版的整個 `runtime` 目錄備份到遊戲以外的位置。備份和新版都需要可在同一張顯卡上執行。只使用信任的版本。關閉遊戲後，將下列變數改成兩份目錄與本機戰鬥紀錄的位置。

```powershell
& (Join-Path $newRuntime 'python\python.exe') -I -B -X utf8 .\tests\replay.py $oldRuntime $newRuntime $logFile --limit 64
```

工具對盤面內容去重，按雜湊值取樣。兩個版本依序使用各自的 F9 預設設定，每題重設戰鬥歷史。舊版模擬器重算雙方第一個實際動作的後果，按死亡、復活、受擊次數、損血與破盾比較。舊版沒有受擊次數時略過這一項。工具不會啟動遊戲或上傳紀錄。

| 結果 | 解讀 |
| --- | --- |
| `same` | 兩者承諾相同的第一個動作。後續重新決策可能不同。 |
| `better`、`tie`、`worse` | 同一套規則下，候選版的第一步較好、成本相等、或較差。 |
| `reviewPotion` | 兩者對道具的決策不同。喝下後會讀取新盤面，需另外驗證。 |
| `unresolved`、`unavailable` | 免費操作、隨機效果、未知規則或無法求解。 |

若發現首步退步、缺少結果或未覆蓋全部有效起手，程式回傳 1。仍有待複查的道具或無法判斷的後果時回傳 2。其餘回傳 0。主搜尋嘗試數 `routes`、去重後的候選數 `distinct` 和補救搜尋的動作展開數 `extra` 分開列出。這是首步回歸檢查，無法衡量整場勝率，也無法發現兩版共有的模擬錯誤。更新規則時請另用實際事件及獨立測試驗證。

## 一回合內如何搜尋

1. 主搜尋每次使用相同的路線上限。上限為 SM 數量乘上主要核心中每個 SM 可同時駐留的最少區塊數，再乘上每個區塊的 64 條執行緒，並受暫存容量限制。容量取決於顯卡的總記憶體和可用記憶體。無法查詢駐留數時以每個 SM 4 個區塊估算。隨機分支、複查、重擲和延伸共用這個上限。提前證明勝法或用盡候選時，實際試算次數可能更少。
2. 另一組搜尋從合法動作逐層展開。哈希值只用來找可能相同的局面，合併前會核對狀態和已付代價。若無法判定支配關係就保留兩者。隱藏結果、未處理的亂數和無法證明等價的狀態會限制合併。佇列超過容量時，會保留不同戰術的候選，並從未選中的候選分散補足空位。這會漏掉部分合法路線。
3. 同一個隨機事件揭示前，所有分支必須執行相同的動作和用藥。揭示之後，再分別選擇對應盤面的最佳後續。若涵蓋所有結果且知道權重，對每個結果 $i$ 取權重 $w_i$，令 $z_i$ 代表這條後續在評估範圍內是否無傷。比較 $\sum_i w_i z_i / \sum_i w_i$，相同時再比較加權受擊次數和總損血。程式以整數交叉相乘，保留佐藤抽第二張牌的條件權重。缺乏權重時採用已檢查結果中最差的情形。分支缺漏時不會宣稱已確認無傷通關。
4. 背包中可直接使用的藥，開場會考慮兩瓶、三瓶的不同順序。更大的組合會變換第一瓶，後續採固定順序。遇到眼前威脅或低血量，戰鬥中途也會考慮多瓶組合。這些都受容量和可見資訊限制。重擲與其他無法直接推導結果的情形需要重新觀察。每次只執行第一個指令。
5. 主搜尋先看 12 個耗用回合，最多保留 4 個不同的首招。一般會先分配約八成路線給開局與分支，再用剩餘路線複查。若仍有能完整推演的候選抵達第 12 回合，會預留部分路線比較到第 16 回合。只有整組首招都有結果才更新延伸排名。已驗證的無傷勝法獨立保留。免費操作計入操作數。F9 可取消運算。
6. 明鏡另建 AND-OR 搜尋圖。玩家可以選一手，這手之後每個可觀察到的結果都必須有對策。揭示前不可依隱藏分支分別出招。一般搜尋先嘗試完整展開前 4 個耗用回合，再按證明數分配工作。每張圖最多容納 24,576 個狀態、147,456 個行動與 1,572,864 個結果分支。若無法容納一個行動的整組結果，該行動維持未解。免費循環本身不能當成勝法。
7. 若已排除搜尋範圍內的無傷解，再試以受擊次數為限制的方案，最多測到 4 次。看到未確定的結果就停止提高限制。保留原搜尋的候選並比較風險，下一手前重新讀盤。這個上限和未知資訊都可能影響減傷效果。

上述估計只適用於模擬到的範圍。未揭示的增援、未知行動或未支援的效果仍可能使風險被低估。估計值不能直接解讀為整局遊戲的無傷率。

### 路線延續與收尾

- 每次出手前都會讀取新盤面。預測吻合時，會重新評估先前路線的剩餘動作。只有通過當前盤面的安全和成本比較，才會優先接續。若出現新的隨機結果，就依實際資訊重新決定。
- 明鏡只在盤面和相關設定吻合時重用確定性的狀態轉移。新盤面的勝負、代價和策略仍會重新計算。顯存不足時先停用跨回合重用，若仍不足才縮小狀態表。
- 以耗用回合追蹤進度，避免每次重算都延後同一次攻擊。免費操作仍計入操作次數。更安全的走法和已確認的勝法可以優先採用。
- 最後一波先用 AND-OR 搜尋檢查短路線。盤面單位總數不超過 3 時最多檢查 4 個操作，其餘最多 3 個。只有所有已建模的分支都能無傷、不用消耗品且不破盾，並通過重播驗證，才會跳過主搜尋。未證明時照常搜尋。
- 攻擊範圍只用來排除當下位置打不到的直接攻擊。位移、連擊、地形和狀態效果仍逐步結算。

### 無傷解與選招

- 搜尋保留已確認的無傷勝法，送出指令前再次以 `guard_decision` 比對。依序最小化實際消耗品使用次數、破盾次數、操作次數、裝填次數及耗用回合數。撿起新物品不會抵銷已用掉的物品。未確認無傷時會先比較生存、受傷次數和損血。
- `command_count` 會把消耗品指令加回計畫長度，`equip_count` 逐次計算 `LOAD`。條件策略的每條邊已對應一個指令，分支回推取各結果的最大操作數與最大裝備次數。相同主要條件下優先減少操作，再減少裝備。未展開的分支仍可能存在更短的走法。
- `tests/Mirror.cpp` 等合成案例涵蓋路障換位、向外脫身、較慢的零消耗品解、保盾與騰出背包空位等情形。

## 如何讀取結果

以 `basedOnStateSeq` 對應盤面序號。比較 `hpLost`、`shieldBreaks`、`firstHpLost` 和 `firstShieldBreaks` 時，注意前兩項是整條預測路線，後兩項是第一回合。若出現 `waveBoundary`，預測已抵達未知增援。不可將這個邊界解讀為整場無傷。

`forecasts` 會記錄路線預算、實際比較數、不同階段與補救搜尋資訊。輸入局面相同時，候選路線仍可能受重複局面偵測、顯示記憶體、搜尋容量和先前計畫影響。回報錯誤時請使用最小合成棋盤，避免上傳私人遊戲紀錄。

`forecasts.hybrid.hardware` 列出 `smCount`、`blocksPerSM`、`blockThreads`、`scratchSlots`、`routeUnit` 和 `maxUnits`。每次決策的 `maxUnits` 固定為 1。`forecasts.comparisonDepth` 表示完成比較的深度。驗證與補救搜尋各自計數。

首選計畫的 `zeroUseUnhurtWin` 為 `found` 時，已確認零消耗品的無傷勝法。`notFound` 僅表示本次未找到。

先看 `forecasts.mirror`。以下結果只適用於目前已編碼的規則與可觀察的戰鬥狀態。

| 欄位 | 解讀 |
| --- | --- |
| `status` | `proven` 找到模型內無傷勝法，`disprovenInScope` 已排除指定範圍內的無傷解，`unknown` 尚未確定 |
| `mode = shortFinish` | 已驗證收尾策略。`untilCommands` 表示操作數上限，`routeAttempts = 1` 代表一套已驗證的策略。展開的分支另見 `layers` |
| `untilPaid`、`fullPaid` | 搜尋的回合界限、從起點連續完成的回合數。達到過的最深回合可能更大 |
| `throughObservation` | 找到可安全抵達下一個觀測點的策略。下一波仍未知 |
| `layers` | 每個耗用回合的狀態、已展開數、合併數、受傷分支、未完成動作與完整性 |
| `nodeBudget`、`edgeBudget`、`arcBudget` | 本次搜尋允許的狀態數、行動數與結果分支數 |
| `reusedProbes` | 從前一次搜尋重用的確定性轉移次數 |
| `proofNumber`、`disproofNumber` | 用來安排後續搜尋的估計量，不能當成勝率 |
| `verifiedExemplar`、`policyFirstApplied` | 示範路線有沒有重播通過、是否採用新策略取代原候選。原候選也可能有相同首手 |
| `stop` | 結束原因。例如 `resourceBudget` 或 `unverifiedModProfile` 不代表無解 |
| `boundedLoss` | 模型排除無傷後另搜的減傷方案。每項結果只針對其 `hitBound` |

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
foreach ($name in @('Chance', 'Frontier', 'ThreePotions', 'Monk', 'Mirror', 'Guard')) {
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

`Monk.cpp` 驗證免費轉身能造成踢擊時保留必要的連續轉身。當完整連踢超過主搜尋能記錄的 32 個動作時，程式會在確定性模擬中另驗證最多 48 次踢擊。能驗證無傷收尾才採用這個例外。只保存前綴，標記 `freeKickLimit`，後續仍會讀盤重算。

`Mirror.cpp` 測試七種特殊動作的左右方向、禁用動作、揭示順序、免費循環和資源不足時的判定。`Guard.cpp` 檢查格擋、反擊、擋住碰撞和跨回合防禦。
