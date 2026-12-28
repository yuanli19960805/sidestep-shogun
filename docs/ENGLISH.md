# Sidestep, Shogun!

**Author and maintainer**　Yu-An Li (李育安) · [@yuanli19960805](https://github.com/yuanli19960805) · [yuanli19960805@gmail.com](mailto:yuanli19960805@gmail.com)

**F9 handles combat. F11 plays one run, including routes, rewards, upgrades and shops.**

This community project targets the Windows x64 Steam release of *Shogun Showdown*. It needs an NVIDIA GPU and driver compatible with CUDA 12, Windows PowerShell 5.1 and the 64-bit .NET Framework C# compiler. The installer downloads its own embedded Python and NVRTC compiler. No training weights, Python setup, global CUDA Toolkit installation or cloud solver are required.

**[Research paper](https://github.com/yuanli19960805/sidestep-shogun/tree/main/paper)** · *GPU-Accelerated Conditional Planning for Damage-Free Combat in Stochastic Turn-Based Games*

[Paper (PDF)](https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-paper-en.pdf) · [Mathematical supplement (PDF)](https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-math-supplement-en.pdf) · [Data and verification](https://github.com/yuanli19960805/sidestep-shogun/tree/main/paper) · [繁體中文](https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-paper-zh-TW.pdf)

## Play

1. Launch the game once through Steam, then close it.
2. [Download v10.1.2](https://github.com/yuanli19960805/sidestep-shogun/releases/download/v10.1.2/sidestep-shogun-v10.1.2.zip) and extract the ZIP to a writable folder.
3. Run `Check.cmd` for a read-only game check, then `Install.cmd` for a local build, a real GPU smoke test and installation. The first run needs internet access. Drag the game folder onto the CMD file if detection fails or finds multiple copies.
4. Open the game through Steam or `Start.cmd`. Press **F9** to start automatic combat and press it again to stop. To enable combat on launch, create a desktop shortcut to `Start.cmd` and append a space and `/auto` to its target.

Press **F11** in the foreground to take over the current run. At the title screen it continues a saved run if one exists, or starts a new one using your hero, deck and day. F11 also switches from combat automation to a full run. Press **F11** again or **F9** to stop. The indicator at the top of the screen shows the current phase. If you already placed a tile in an upgrade slot, finish or cancel the upgrade yourself.

F11 can spend in-run coins on skills, upgrades and consumables, up to four purchases per shop. It leaves camp unlock currency alone. Routes and purchases use simple priorities based on available choices, coins and deck size. The game runs at its normal speed with the regular save file. A victory, defeat or exit ends the session. The worker runs locally and closes with the game. The `/auto` launcher option starts combat automation only.

You can use a consumable yourself when the game allows it. In the base game, selling during combat requires Rogue Retail (`RogueRetail`). Autoplay never sells items. A sale or use invalidates a pending decision even within the same turn. The plugin waits for the slot to clear, then reads the new board. Pause with F9 first if you want time to act.

The 0.1-second background check watches for changes. With an idle, unchanged board it rebuilds the full log snapshot about once a second. Starting a search and checking its reply both force fresh reads independently of that timer.

## Search and limits

**v10.1.2** starts each fresh decision with item-free routes. A verified item-free win without injury takes priority. A verified finish that avoids revival can justify losing HP. Healing does not erase a hit. With equal total harm, the solver prefers less harm on the first paid turn.

If every modeled opening costs HP, the search can play a known winning sequence with a shield on the same opening. A single held item can prevent the first hit and reduce total HP loss in a verified win without revival, even if the hero takes damage later.

Nobunaga can attack from an unlit cell. The solver skips direct strikes that would only hit him there with no other effect. Poison can still take effect and deal damage once he moves into the light. A shockwave can still reach an adjacent enemy.

A boss can be worth attacking well before a finishing line is known. The solver compares sustained HP loss per paid turn, including one safe reply. It takes the smallest verified gain across the first revealed outcomes. A hit that moves a boss from 45 to 38 HP can therefore justify acting now. A verified finish that keeps the hero alive without revival takes priority. The solver can accept damage to win. For comparable injury risks it compares HP lost before the number of hits.

A possible death after an uncertain summon may hide a useful attack. If the reference also fails beyond that uncertainty, the solver can simulate the attack and its safe reply again before the first reveal. The damage must hold up in the shorter replay. Only the checked prefix is retained. For a defensive move that reveals several intents, the local review can check a different sequence of moves or waits for each visible result. A missing reply invalidates that escape.

The first item-free batch can stop on `bossPressure` when every opening was considered, a hit within three paid turns removes at least 10% of current boss HP and a safe reply has been checked. A visible threat at that point requires another safe turn for an early stop. Smaller hits still compete in normal search. For `verifiedBossSequence` the device checks the remaining attack and one defensive reply against every relevant first draw using the new board. If the reply fails for any outcome, it searches again. A new observation always ends the old sequence.

The solver can use CoolUp before damage becomes unavoidable. It checks whether a dose can be removed or delayed. A forecast may contain several items, but the game receives just one command before a fresh observation. For a verified deterministic sequence with no damage, shield loss or consumable use, the solver checks the existing commands and skips generating new candidates. The sequence ends at the next useful impact or a verified finish. It replans on an unexpected state, a reveal, a pickup, unplanned inventory changes or a new automation session. The log identifies this path as `verifiedSequence`.

The solver compares prevention of death, revival or all injury before local protection. The existing opening pass records when every modeled item-free opening loses HP or worse. A single held item can then protect the hit and the following reply, up to the known horizon. A broken shield costs a resource and preserves HP. The next decision reads the actual inventory and board.

If every item-free opening is immediately lethal, a distant losing branch can obscure a life-saving move. The separate emergency review checks the same paid action with and without one held item, then verifies a safe reply for every modeled outcome of the next command. It reports the actual HP lost and claims survival only through the checked step. After an observable split, each distinguishable outcome can have its own reply. Every possible result of that reply must be safe. A separate two-turn check also considers item-free attacks and retreats when the unresolved reference survives but loses HP immediately. Only the first move is sent. All review attempts, including failed ones, share the same hardware allowance.

The emergency review reads legal openings directly. It checks the item-free responses and the one-dose alternatives within half the remaining review budget, capped at 384 trials. After an exact inventory and board match, `verifiedRescueStep` replays the first paid action and verifies its actual HP loss on all possible outcomes. The next observation ends that commitment.

A long reference and the command to play are selected separately. Outcomes share their shortest verified safe prefix. A later unknown draw does not invalidate the preceding turns. The search resolves the current turn before a reinforcement wave and replans on the actual placement. A clean wave requires an empty board with no unresolved danger. Ties prefer fewer items, fewer broken shields, then fewer paid turns and commands. The existing loop guard still pauses repeated board and command pairs without progress.

A verified victory that needs no revival keeps priority over unfinished attacks at every depth. For two unfinished lines the final escape check compares only their common visible turns. The GPU keeps entire policy records separate when branches differ in timing or risk, even when their representative commands match.

The optional headless test in `tests/headless` runs a private copy with isolated saves and achievement reporting disabled. The private copy shares the F11 controller. Only the test driver changes the clock and quits at game over. Its optional `--sprint` switch removes the test frame cap throughout the run. The search budget stays the same. Set `--day 7` to select the seventh day on a fresh run or to verify the day of a resumed save. The driver checks all six difficulty effects when the first combat room starts. Use `--hero Ronin`, `--hero Shadow`, `--hero Jujitsuka` or `--hero ChainMaster` to test a different class from the default `Wanderer`. Resuming verifies the active hero without changing the save. Normal F11 play keeps the selected hero, deck and day.

D6 is an emergency option for the first paid turn. The solver checks alternatives that keep D6, then looks for a surviving reply for each modeled reroll. A lethal outcome, incomplete coverage or an insufficient budget rules out the reroll. No probability distribution is assumed. Only the reroll is sent, and the next decision uses the new board.

The main search covers up to 12 paid turns and may follow up to four openings through turn 16. Free actions count as commands. The hardware allowance includes the item-free search, rescue routes, chance outcomes, reviews, extensions and reroll outcomes. A 3 GB GTX 1060 with 10 SMs and 4 resident blocks per SM allows 2,560 attempts. Other devices can have different limits. In addition to the boss condition, the first completed batch can stop on a verified short finish or an immediate safe kill leading to a wave boundary. An early stop can miss a cheaper line. The separate Meikyō search graph has been retired.

The search can miss safe lines. Survival through the first turn, the next observation or a depth limit leaves the rest of the fight open. Unknown mod profiles, effects or ambiguous queue slots can pause automatic play.

Opening the Unity Mod Manager panel discards pending answers. Closing it refreshes the detected mod set. The installer and solver keep gameplay records on your computer.

The runtime recognizes enabled BepInEx and Unity Mod Manager entries. It distinguishes vanilla, modded and uncertain environments. Recognition does not imply complete rules coverage. Unsupported tile data can pause the solver. The optional Frame Guard plug-in caches narrowly matched reflection lookups in Heroes Expanded and Mechanical Fixes.

## Manage

To update any supported installation, including the earlier v10.1.1 build, close the game, extract the new release and run `Install.cmd`. Close the game before running `Uninstall.cmd`. A compatible BepInEx 5 installation is reused. Existing conflicting files cause a stop. If you have verified the two older solver plug-ins and want to replace them with local backups, run this in the extracted folder.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Setup.ps1 -Mode Install -ReplaceLegacy
```

The installer and combat logs are local. Please remove user paths and private game data from bug reports. This repository's original additions use the [MIT License](../LICENSE). [Upstream files and dependencies](../THIRD_PARTY.md) are obtained separately from their original publishers. You must own the game.
