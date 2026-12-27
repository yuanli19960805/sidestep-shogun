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

**v10.1.1 · Meikyō** uses one search unit in normal positions and up to three in total when the position is dangerous. Each unit scales with the GPU’s streaming multiprocessors (SMs), occupancy and available memory.

The solver prioritizes survival and a damage-free win. Among verified damage-free wins it minimizes consumables used, shields broken, turns, commands and tile loads, in that order. If an item-free win is available, it will keep the item even when spending it would save a shield or finish sooner. When it cannot find a damage-free win, it prioritizes fewer hits, then less health lost.

The main search normally looks ahead 12 paid turns. In danger it can look ahead up to 24 paid turns. For example, a GPU with a baseline of 2,560 routes can try up to 7,680 routes in danger, including the initial 2,560. Press F9 to cancel at any time.

The solver plans for different enemy actions, reinforcements and drops using information available during combat. It submits one command and reads the board again. A limited search can miss a safe route. Unseen outcomes and unsupported rules can still lead to damage or defeat.

Opening the Unity Mod Manager panel discards pending answers. Closing it refreshes the detected mod set. Press F9 to cancel even during the danger search. The installer and the solver do not upload gameplay records.

The runtime recognizes enabled BepInEx and Unity Mod Manager entries. It distinguishes vanilla, modded and uncertain environments. Recognition does not imply complete rules coverage. Unsupported tile data can pause the solver. The optional Frame Guard plug-in caches narrowly matched reflection lookups in Heroes Expanded and Mechanical Fixes.

## Manage

To update any supported installation, including the earlier v10.1.1 build, close the game, download and extract the latest ZIP and run `Install.cmd`. Close the game before running `Uninstall.cmd`. A compatible BepInEx 5 installation is reused. Existing conflicting files cause a stop. If you have verified the two older solver plug-ins and want to replace them with local backups, run this in the extracted folder.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Setup.ps1 -Mode Install -ReplaceLegacy
```

The installer and combat logs are local. Please remove user paths and private game data from bug reports. This repository's original additions use the [MIT License](../LICENSE). [Upstream files and dependencies](../THIRD_PARTY.md) are obtained separately from their original publishers. You must own the game.
