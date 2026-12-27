# Sidestep, Shogun!

**Author and maintainer**　Yu-An Li (李育安) · [@yuanli19960805](https://github.com/yuanli19960805) · [yuanli19960805@gmail.com](mailto:yuanli19960805@gmail.com)

**Pick the route, shop and upgrades yourself. Press F9 to let your GPU handle combat.**

This community project targets the Windows x64 Steam release of *Shogun Showdown*. It needs an NVIDIA GPU and driver compatible with CUDA 12, Windows PowerShell 5.1 and the 64-bit .NET Framework C# compiler. The installer downloads its own embedded Python and NVRTC compiler. No training weights, Python setup, global CUDA Toolkit installation or cloud solver are required.

**[Research paper](https://github.com/yuanli19960805/sidestep-shogun/tree/main/paper)** · *GPU-Accelerated Conditional Planning for Damage-Free Combat in Stochastic Turn-Based Games*

[Paper (PDF)](https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-paper-en.pdf) · [Mathematical supplement (PDF)](https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-math-supplement-en.pdf) · [Data and verification](https://github.com/yuanli19960805/sidestep-shogun/tree/main/paper) · [繁體中文](https://github.com/yuanli19960805/sidestep-shogun/blob/main/paper/sidestep-shogun-paper-zh-TW.pdf)

## Play

1. Launch the game once through Steam, then close it.
2. Download **[sidestep-shogun-v10.1.1.zip](https://github.com/yuanli19960805/sidestep-shogun/releases/download/v10.1.1/sidestep-shogun-v10.1.1.zip)** and extract it to a writable folder.
3. Run `Check.cmd` for a read-only game check, then `Install.cmd` for a local build, a real GPU smoke test and installation. The first run needs internet access. Drag the game folder onto the CMD file if detection fails or finds multiple copies.
4. Open the game through Steam or `Start.cmd`. Press **F9** to start automatic combat and press it again to stop. To enable combat on launch, create a desktop shortcut to `Start.cmd` and append a space and `/auto` to its target.

You control every route choice, shop visit, reward and upgrade. The worker runs locally and closes with the game.

## Search and limits

**v10.1.1 · Meikyō** checks the board after every command. When the result matches the prediction and the remaining plan is still safe and competitive, the solver favors that plan. It tracks turns without progress to avoid repeatedly postponing an attack. Waiting for a cooldown or dodging a hit can still be the right move.

On the last wave, the solver first checks for a short win. It skips the main search only after verifying a finish with no hits, consumables or shield breaks across all modeled outcomes.

The solver prioritizes survival and a damage-free win. Among verified damage-free wins it minimizes consumables used, shields broken, commands, tile loads and turns, in that order. If an item-free win is available, it will keep the item even when spending it would save a shield or finish sooner. When it cannot find a damage-free win, it prioritizes fewer hits, then less health lost.

The solver first looks ahead up to 12 turns. It compares up to four different opening moves and can follow them through turn 16 when the available information supports a longer comparison. Free actions count toward the number of commands without advancing the turn.

The GPU sets one main search limit for all positions. The limit depends on the number of streaming multiprocessors, occupancy and available VRAM. On the tested **NVIDIA GeForce GTX 1060 Mobile** with 3 GB of VRAM, each decision allows up to **2,560 routes**, including random outcomes, reviews and longer continuations. Press F9 to cancel at any time.

Updates and gameplay have been confirmed on the **NVIDIA GeForce GTX 1060 Mobile** and **NVIDIA GeForce RTX 4060 Laptop GPU**.

The solver plans for different enemy actions, reinforcements and drops using information available during combat. It submits one command and reads the board again. A limited search can miss a safe route. Unseen outcomes and unsupported rules can still lead to damage or defeat.

Opening the Unity Mod Manager panel discards pending answers. Closing it refreshes the detected mod set. The installer and solver keep gameplay records on your computer.

The runtime recognizes enabled BepInEx and Unity Mod Manager entries. It distinguishes vanilla, modded and uncertain environments. Recognition does not imply complete rules coverage. Unsupported tile data can pause the solver. The optional Frame Guard plug-in caches narrowly matched reflection lookups in Heroes Expanded and Mechanical Fixes.

## Manage

To update any supported installation, including the earlier v10.1.1 build, close the game, download and extract the latest ZIP and run `Install.cmd`. Close the game before running `Uninstall.cmd`. A compatible BepInEx 5 installation is reused. Existing conflicting files cause a stop. If you have verified the two older solver plug-ins and want to replace them with local backups, run this in the extracted folder.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Setup.ps1 -Mode Install -ReplaceLegacy
```

The installer and combat logs are local. Please remove user paths and private game data from bug reports. This repository's original additions use the [MIT License](../LICENSE). [Upstream files and dependencies](../THIRD_PARTY.md) are obtained separately from their original publishers. You must own the game.
