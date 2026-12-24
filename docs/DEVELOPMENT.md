# 建置、測試與排錯

## 安裝器怎麼判斷這台電腦

1. `Setup.ps1` 核對經固定雜湊的 Windows x64 Python 壓縮檔，解到一次性工作目錄。每次都重新驗證快取。
2. `install/detect.py` 查詢 Steam 登錄資訊、新舊格式的 `libraryfolders.vdf` 和 App ID 2084000 的 manifest。再檢查 x64 執行檔及 Managed 組件。可以用 `-GameDir` 手動指定位置。
3. 已安裝的 BepInEx 必須是第 5 版，Doorstop 要啟用並指向對應的 Preloader。現有載入器設定不會被重寫。對未辨識的同名檔案預設停止安裝。
4. `install/sources.py` 核對依賴，將[轉接清單](../bridge/upstream.json)套用到五個指定上游檔案。每筆編輯為「起始行、移除行數、新行」。行號由 1 起算。新行可以是文字、原檔片段，或由數個片段組合。原檔片段為「行號、由 0 起算的字元位置、長度」。前後雜湊都要通過。
5. C# 編譯器引用玩家電腦上的遊戲和 BepInEx 組件。CUDA 驅動列出可見裝置，NVRTC 提供支援的架構。預設從相容裝置中優先選顯示記憶體較大者，其次比較運算能力。若需要，可在啟動安裝器與遊戲前設定同一個 `SIDESTEP_DEVICE` 裝置序號。不要隨意指定另一張卡的架構。
6. 在暫存區編譯，執行合成棋盤上的實際攻擊及未知武器暫停測試。通過後才安裝。更新時只替換雜湊仍符合記錄的檔案。一般寫入失敗時會嘗試還原本次修改。斷電與強制終止不保證能自動還原。
7. 每次開始遊戲，外掛檢查啟用的模組。F9 會先檢查戰鬥是否可操作，送出盤面，回傳後重新比對狀態和操作權。切換模組、房間或波次時會更新判斷局面是否重複的依據。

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

工具對盤面內容去重，按雜湊值取樣。兩個版本依序各執行一次，每個盤面重設歷史，固定 10 回合和 3,600 條主搜尋預算。舊版模擬器負責重算雙方第一個實際動作的後果，按死亡、復活、損血、破盾依序比較。工具不會啟動遊戲或上傳紀錄。

| 結果 | 解讀 |
| --- | --- |
| `same` | 兩者承諾相同的第一個動作。後續重新決策可能不同。 |
| `better`、`tie`、`worse` | 同一套規則下，候選版的第一步較好、成本相等、或較差。 |
| `reviewPotion` | 兩者對道具的決策不同。喝下後會讀取新盤面，需另外驗證。 |
| `unresolved`、`unavailable` | 免費操作、隨機效果、未知規則或無法求解。 |

若發現首步退步、缺少結果或未覆蓋全部有效起手，程式回傳 1。仍有待複查的道具或無法判斷的後果時回傳 2。其餘回傳 0。主搜尋嘗試數 `routes`、去重後的候選數 `distinct` 和補救搜尋的動作展開數 `extra` 分開列出。這是首步回歸檢查，無法衡量整場勝率，也無法發現兩版共有的模擬錯誤。更新規則時請另用實際事件及獨立測試驗證。

## 如何讀取結果

以 `basedOnStateSeq` 對應盤面序號。比較 `hpLost`、`shieldBreaks`、`firstHpLost` 和 `firstShieldBreaks` 時，注意前兩項是整條預測路線，後兩項是第一回合。若出現 `waveBoundary`，預測已抵達未知增援。不可將這個邊界解讀為整場無傷。

`forecasts` 會記錄路線預算、實際比較數、不同階段與補救搜尋資訊。輸入局面相同時，候選路線仍可能受重複局面偵測與先前計畫影響。回報錯誤時請使用能重現的最小合成棋盤，避免上傳私人遊戲紀錄。
