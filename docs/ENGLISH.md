# Sidestep, Shogun!

**Pick the route, shop and upgrades yourself. Press F9 to let your GPU handle combat.**

This community project targets the Windows x64 Steam release of *Shogun Showdown*. It needs an NVIDIA GPU and driver compatible with CUDA 12, Windows PowerShell 5.1 and the 64-bit .NET Framework C# compiler. The installer downloads its own embedded Python and NVRTC compiler. No training weights, Python setup, global CUDA Toolkit installation or cloud solver are required.

## Play

1. Launch the game once through Steam, then close it.
2. Choose **Code → Download ZIP** and extract the whole archive to a writable folder.
3. Run `Check.cmd` for a read-only game check, then `Install.cmd` for a local build, a real GPU smoke test and installation. The first run needs internet access. Drag the game folder onto the CMD file if detection fails or finds multiple copies.
4. Open the game through Steam or `Start.cmd`. Press **F9** once for automatic combat, again to pause. **F1–F4** request a single action at the corresponding depth. **F8** writes an analysis without acting.

The solver waits for you at every route choice, even a single exit. Shops, rewards, weapon choices and upgrades are yours. The game owns the solver process and Windows ends it with the game. There is no second automation hotkey.

## Search and limits

Version 9.0.0, **Hyōshi**, prioritizes survival and a damage-free fight. It will use the last consumable if that secures a clean finish. When damage appears unavoidable, it compares hit count, gross health loss, shield breaks, consumable cost and time. Healing does not erase a hit.

The GPU allocates up to **5,000 main route attempts** after probing legal openings. Ordinary horizons cover 8, 10 or 12 paid turns, with selective extensions to 16. A separate search expands individual moves, merges equivalent states and keeps distinct tactical options. In danger it can spend up to about five extra seconds checking lines as far as 24 paid turns. Extra time is checked between GPU batches. Free turns and potions do not advance the clock. The delay limit belongs to the current fight and does not limit its duration.

Outcomes share the decisions made before a reveal. Known uniform combo draws and Sato's weighted copies can use different replies once the outcome becomes visible. Missing copy history, new enemies and incomplete models limit the estimate. Check `forecasts.hybrid` and `outcomeScope` in the local analysis. Zero predicted damage for a prefix is no guarantee of a clean victory. The game is read again before the next command.

The search can plan several consumables before the same attack. It commits one item at a time and checks the resulting board. Expanded bags use selected orders. With the Monk and Two-Faced Dancer, consecutive free turns can set up a kick. The solver accounts for the curse and keeps useful sequences.

Opening the Unity Mod Manager panel discards pending answers. Closing it refreshes the detected mod set. Press F9 to cancel even during the danger search. The installer and the solver do not upload gameplay records.

The runtime recognizes enabled BepInEx and Unity Mod Manager entries. It distinguishes vanilla, modded and uncertain environments. Recognition does not imply complete rules coverage. Unsupported tile data can pause the solver. The optional Frame Guard plug-in caches narrowly matched reflection lookups in Heroes Expanded and Mechanical Fixes.

## Manage

Close the game before updating or running `Uninstall.cmd`. A compatible BepInEx 5 installation is reused. Existing conflicting files cause a stop. If you have verified the two older solver plug-ins and want to replace them with local backups, run this in the extracted folder.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Setup.ps1 -Mode Install -ReplaceLegacy
```

The installer and combat logs are local. Please remove user paths and private game data from bug reports. This repository's original additions use the [MIT License](../LICENSE). [Upstream files and dependencies](../THIRD_PARTY.md) are obtained separately from their original publishers. You must own the game.
