# Sidestep, Shogun!

**Author and maintainer**　Yu-An Li (李育安) · [@yuanli19960805](https://github.com/yuanli19960805) · [yuanli19960805@gmail.com](mailto:yuanli19960805@gmail.com)

**F9 handles combat. F11 plays one run, including routes, rewards, upgrades and shops.**

This community project targets the Windows x64 Steam release of *Shogun Showdown*. It needs an NVIDIA GPU and driver compatible with CUDA 12, Windows PowerShell 5.1 and the 64-bit .NET Framework C# compiler. The installer downloads its own embedded Python and NVRTC compiler. No training weights, Python setup, global CUDA Toolkit installation or cloud solver are required.

**[Research papers](https://github.com/yuanli19960805/sidestep-shogun/tree/main/paper)**

**v10.1.3 · 2026-12-29** · *GPU-Accelerated Combat Strategy Optimization in Stochastic Turn-Based Games*

[English PDF (28 pages)](https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-gpu-combat-optimization-v10.1.3-en.pdf) · [繁體中文 PDF（27 頁）](https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-gpu-combat-optimization-v10.1.3-zh-TW.pdf)

**v10.0.1 · 2026-12-25** · *GPU-Accelerated Conditional Planning for Damage-Free Combat in Stochastic Turn-Based Games*

[Paper (PDF)](https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-paper-en.pdf) · [Mathematical supplement (PDF)](https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-math-supplement-en.pdf) · [Data and verification](https://github.com/yuanli19960805/sidestep-shogun/tree/main/paper) · [繁體中文](https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-paper-zh-TW.pdf)

## Play

1. Launch the game once through Steam, then close it.
2. [Download v10.1.3](https://github.com/yuanli19960805/sidestep-shogun/releases/download/v10.1.3/sidestep-shogun-v10.1.3.zip) and extract the ZIP to a writable folder.
3. Run `Check.cmd` for a read-only game check, then `Install.cmd` for a local build, a real GPU smoke test and installation. The first run needs internet access. Drag the game folder onto the CMD file if detection fails or finds multiple copies.
4. Open the game through Steam or `Start.cmd`. Press **F9** to start automatic combat and press it again to stop. To enable combat on launch, create a desktop shortcut to `Start.cmd` and append a space and `/auto` to its target.

Press **F11** in the foreground to take over the current run. At the title screen it continues a saved run if one exists, or starts a new one using your hero, deck and day. F11 also switches from combat automation to a full run. Press **F11** again or **F9** to stop. The indicator at the top of the screen shows the current phase. If you already placed a tile in an upgrade slot, finish or cancel the upgrade yourself.

F11 can spend in-run coins on skills, upgrades and consumables, up to four purchases per shop. It leaves camp unlock currency alone. Routes and purchases use simple priorities based on available choices, coins and deck size. The game runs at its normal speed with the regular save file. A victory, defeat or exit ends the session. The worker runs locally and closes with the game. The `/auto` launcher option starts combat automation only.

You can use a consumable yourself when the game allows it. In the base game, selling during combat requires Rogue Retail (`RogueRetail`). Autoplay never sells items. A sale or use invalidates a pending decision even within the same turn. The plugin waits for the slot to clear, then reads the new board. Pause with F9 first if you want time to act.

The 0.1-second background check watches for changes. With an idle, unchanged board it rebuilds the full log snapshot about once a second. Starting a search and checking its reply both force fresh reads independently of that timer.

## Search and limits

**v10.1.3** plans up to 12 paid turns ahead. It starts with item-free openings. If the best line takes damage, it revisits the positions leading to the hit and tries changing one or two decisions. Only a line that still predicts injury opens the consumable search.

An item changes the board and the remaining inventory. The solver plans the remaining turns under the same priorities and can consider another item at a later injury, including one on the same turn. Surviving lines are ranked by revivals, hits, gross HP lost and items used, in that order. Healing never cancels earlier damage. Finish, immediate risk, uncertainty, shield loss, progress and command costs further distinguish tied routes.

Nobunaga can attack from an unlit cell. The solver skips direct strikes that would only hit him there with no other effect. Poison can still take effect and deal damage once he moves into the light. A shockwave can still reach an adjacent enemy.

The solver submits one command at a time. It can continue a safe sequence across turns when the actual board agrees with its prediction. A new draw, a changed inventory or an unexpected result invalidates the relevant part of the plan. Free commands and item use do not advance the paid-turn count.

The GPU budget is shared by ordinary openings, one- and two-decision changes, consumable branches and distinct random outcomes. There is no separate review or extension allocation. Following an existing sequence uses zero new route attempts.

The optional headless test in `tests/headless` runs a private copy with isolated saves and achievement reporting disabled. The private copy shares the F11 controller. Only the test driver changes the clock and quits at game over. Its optional `--sprint` switch removes the test frame cap throughout the run. The search budget stays the same. Set `--day 7` to select the seventh day on a fresh run or to verify the day of a resumed save. The driver checks all six difficulty effects when the first combat room starts. Use `--hero Ronin`, `--hero Shadow`, `--hero Jujitsuka` or `--hero ChainMaster` to test a different class from the default `Wanderer`. Resuming verifies the active hero without changing the save. Normal F11 play keeps the selected hero, deck and day.

D6 is an emergency option for the first paid turn. The solver checks alternatives that keep D6, then looks for a surviving reply for each modeled reroll. A lethal outcome, incomplete coverage or an insufficient budget rules out the reroll. No probability distribution is assumed. Only the reroll is sent, and the next decision uses the new board.

The 12-turn limit is a planning horizon. Unknown spawns, draws and wave boundaries can shorten the known part of a route. Sampled continuations are estimates. The solver may miss a safer or cheaper strategy. See the [technical guide](DEVELOPMENT.md) for the counters and conditions used to continue a plan.

Opening the Unity Mod Manager panel discards pending answers. Closing it refreshes the detected mod set. The installer and solver keep gameplay records on your computer.

The runtime recognizes enabled BepInEx and Unity Mod Manager entries. It distinguishes vanilla, modded and uncertain environments. Recognition does not imply complete rules coverage. Unsupported tile data can pause the solver. The optional Frame Guard plug-in caches narrowly matched reflection lookups in Heroes Expanded and Mechanical Fixes.

## Manage

To update any supported installation, including the earlier v10.1.1 build, close the game, extract the new release and run `Install.cmd`. Close the game before running `Uninstall.cmd`. A compatible BepInEx 5 installation is reused. Existing conflicting files cause a stop. If you have verified the two older solver plug-ins and want to replace them with local backups, run this in the extracted folder.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Setup.ps1 -Mode Install -ReplaceLegacy
```

The installer and combat logs are local. Please remove user paths and private game data from bug reports. This repository's original additions use the [MIT License](../LICENSE). [Upstream files and dependencies](../THIRD_PARTY.md) are obtained separately from their original publishers. You must own the game.
