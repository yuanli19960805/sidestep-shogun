# Sidestep, Shogun!

**Author and maintainer**　Yu-An Li (李育安) · [@yuanli19960805](https://github.com/yuanli19960805) · [yuanli19960805@gmail.com](mailto:yuanli19960805@gmail.com)

**Pick the route, shop and upgrades yourself. Press F9 to let your GPU handle combat.**

This community project targets the Windows x64 Steam release of *Shogun Showdown*. It needs an NVIDIA GPU and driver compatible with CUDA 12, Windows PowerShell 5.1 and the 64-bit .NET Framework C# compiler. The installer downloads its own embedded Python and NVRTC compiler. No training weights, Python setup, global CUDA Toolkit installation or cloud solver are required.

**[Research paper](../paper/)** · *GPU-Accelerated Conditional Planning for Damage-Free Combat in Stochastic Turn-Based Games*

[Paper (PDF)](../paper/sidestep-shogun-paper-en.pdf) · [Mathematical supplement (PDF)](../paper/sidestep-shogun-math-supplement-en.pdf) · [Data and verification](../paper/) · [繁體中文](../paper/sidestep-shogun-paper-zh-TW.pdf)

## Play

1. Launch the game once through Steam, then close it.
2. Download **sidestep-shogun-v10.0.1.zip** from **Releases** on the project page and extract it to a writable folder.
3. Run `Check.cmd` for a read-only game check, then `Install.cmd` for a local build, a real GPU smoke test and installation. The first run needs internet access. Drag the game folder onto the CMD file if detection fails or finds multiple copies.
4. Open the game through Steam or `Start.cmd`. Press **F9** once for automatic combat, again to pause. **F1–F4** request a single action at the corresponding depth. **F8** writes an analysis without acting.

The solver waits for you at every route choice, even a single exit. Shops, rewards, weapon choices and upgrades are yours. The game owns the solver process and Windows ends it with the game. There is no second automation hotkey.

## Search and limits

Version 10.0.1, **Meikyō**, prioritizes survival and a damage-free fight. It will use the last consumable if that secures a clean finish. When damage appears unavoidable, it compares hit count, gross health loss, shield breaks, consumable cost and time. Healing does not erase a hit.

In the Baru fight, the solver skips swaps that would trade places with an enemy barricade toward the boss. This includes character swaps, the swap tile and Smoke Bomb. It still allows outward swaps and attacks against the barricade.

For otherwise equal finishes on the same turn, the solver prefers fewer commands, then fewer weapon loads. Drinking a potion, flipping for free and loading a free tile each count as a command. This tie-break cannot override survival or damage prevention.

The usual budget is **5,000 route attempts over 12 paid turns**. Predicted hits, broken shields or a stalled fight can raise that to **50,000 attempts in total** and extend the horizon to 24 turns. Retries and random outcomes count toward the budget. A terminal board may need fewer attempts. Danger searches can take longer than five seconds. Press **F9** again to cancel. Deliberate stalling is tracked across decisions. Free actions do not advance the turn counter.

The GPU expands legal actions in layers, checks state equality before merging and looks for a reply to each observable outcome. Check `forecasts.mirror` for the last fully explored turn, unexpanded choices and the result. A policy can establish a win within the modeled rules, rule out a damage-free win within a stated horizon or leave the question open. Reaching the next wave safely leaves the incoming enemies unresolved.

The solver considers all five base characters’ special moves, Monk's kicks, Oni's jumps and the current technique of a supported custom character. It can wait for Blade of Patience to charge, rearrange a queue, remove an attack and distinguish temporary guards from shields. The timing of modded counterattacks can differ in the game.

Outcomes share the decisions made before a reveal. Known uniform combo draws and Sato's weighted copies can use different replies once the outcome becomes visible. Missing copy history, new enemies and incomplete models limit the estimate. Check `forecasts.hybrid` and `outcomeScope` in the local analysis. Zero predicted damage for a prefix is no guarantee of a clean victory. The game is read again before the next command.

The search can plan several consumables before the same attack. It commits one item at a time and checks the resulting board. Expanded bags use selected orders. With the Monk and Two-Faced Dancer, consecutive free turns can set up a kick. The solver accounts for the curse and keeps useful sequences.

Opening the Unity Mod Manager panel discards pending answers. Closing it refreshes the detected mod set. Press F9 to cancel even during the danger search. The installer and the solver do not upload gameplay records.

The runtime recognizes enabled BepInEx and Unity Mod Manager entries. It distinguishes vanilla, modded and uncertain environments. Recognition does not imply complete rules coverage. Unsupported tile data can pause the solver. The optional Frame Guard plug-in caches narrowly matched reflection lookups in Heroes Expanded and Mechanical Fixes.

## Manage

To upgrade from v10.0.0, close the game and run the new `Install.cmd`. Close the game before running `Uninstall.cmd`. A compatible BepInEx 5 installation is reused. Existing conflicting files cause a stop. If you have verified the two older solver plug-ins and want to replace them with local backups, run this in the extracted folder.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Setup.ps1 -Mode Install -ReplaceLegacy
```

The installer and combat logs are local. Please remove user paths and private game data from bug reports. This repository's original additions use the [MIT License](../LICENSE). [Upstream files and dependencies](../THIRD_PARTY.md) are obtained separately from their original publishers. You must own the game.
