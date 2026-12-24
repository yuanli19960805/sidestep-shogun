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

The default horizon is ten combat turns and the main route budget is 3,600 per decision. A separate rescue search can run on risky positions. Surviving, limiting damage, keeping shields, item cost and finishing efficiently all affect the choice. The planner reads visible drops, cooldowns, current enemy actions and some modded mechanics. Future random spawns and unrecognized mechanics can still produce injuries or defeat.

The runtime recognizes enabled BepInEx and Unity Mod Manager entries. It distinguishes vanilla, modded and uncertain environments. Recognition does not imply complete rules coverage. Unsupported tile data can pause the solver. The optional Frame Guard plug-in caches narrowly matched reflection lookups in Heroes Expanded and Mechanical Fixes.

## Manage

Close the game before updating or running `Uninstall.cmd`. A compatible BepInEx 5 installation is reused. Existing conflicting files cause a stop. If you have verified the two older solver plug-ins and want to replace them with local backups, run this in the extracted folder.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Setup.ps1 -Mode Install -ReplaceLegacy
```

The installer and combat logs are local. Please remove user paths and private game data from bug reports. This repository's original additions use the [MIT License](../LICENSE). [Upstream files and dependencies](../THIRD_PARTY.md) are obtained separately from their original publishers. You must own the game.
