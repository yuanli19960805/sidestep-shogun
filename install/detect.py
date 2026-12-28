"""Read-only checks for the Windows Steam/Mono release."""
import configparser
import ctypes as C
import os
from pathlib import Path
import re
import struct
import subprocess
import xml.etree.ElementTree as ET

from sources import CORE, PLUGINS

GAME = "ShogunShowdown.exe"
DATA = "ShogunShowdown_Data/Managed"
REFERENCES = ("mscorlib", "netstandard", "System", "System.Core", "UnityEngine",
              "UnityEngine.CoreModule", "UnityEngine.IMGUIModule", "UnityEngine.UI", "Unity.InputSystem", "Assembly-CSharp")
STEAM_ID = "2084000"
PS = Path(os.environ.get("SystemRoot", "")) / "System32/WindowsPowerShell/v1.0/powershell.exe"
CSC = Path(os.environ.get("SystemRoot", "")) / "Microsoft.NET/Framework64/v4.0.30319/csc.exe"


def steam_roots():
    import winreg
    locations = (
        (winreg.HKEY_CURRENT_USER, r"Software\Valve\Steam", "SteamPath"),
        (winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\WOW6432Node\Valve\Steam", "InstallPath"),
        (winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\Valve\Steam", "InstallPath"),
    )
    for hive, key, name in locations:
        try:
            with winreg.OpenKey(hive, key) as handle:
                path, _ = winreg.QueryValueEx(handle, name)
            if path:
                yield Path(path)
        except OSError:
            continue
    for key in ("ProgramFiles(x86)", "ProgramFiles"):
        if os.environ.get(key):
            yield Path(os.environ[key]) / "Steam"


def libraries(roots):
    seen = set()
    for root in roots:
        paths = [root]
        for layout in ("steamapps/libraryfolders.vdf", "config/libraryfolders.vdf"):
            vdf = root / layout
            if not vdf.is_file():
                continue
            for match in re.finditer(r'(?im)^\s*"(?:path|\d+)"\s+"([^"]+)"',
                                     vdf.read_text(encoding="utf-8-sig", errors="replace")):
                entry = Path(match.group(1).replace("\\\\", "\\"))
                if entry.is_absolute():
                    paths.append(entry)
        for path in paths:
            if not path.is_dir():
                continue
            canonical = path.resolve()
            if canonical not in seen:
                seen.add(canonical)
                yield canonical


def game_candidates(roots):
    for lib in libraries(roots):
        apps = lib / "steamapps"
        manifest = apps / f"appmanifest_{STEAM_ID}.acf"
        leaf = "Shogun Showdown"
        if manifest.is_file():
            text = manifest.read_text(encoding="utf-8-sig", errors="replace")
            found = re.search(r'(?i)"installdir"\s+"([^"]+)"', text)
            if found:
                leaf = found.group(1)
        if not leaf or leaf in (".", "..") or any(c in leaf for c in ":\\/"):
            continue
        path = apps / "common" / leaf
        if (path / GAME).is_file() and (path / DATA / "Assembly-CSharp.dll").is_file():
            yield path.resolve()


def game_dir(explicit=None, roots=None):
    if explicit:
        game = Path(explicit).resolve()
        if game.is_file() and game.name.casefold() == GAME.casefold():
            game = game.parent
    else:
        paths = list(dict.fromkeys(game_candidates(steam_roots() if roots is None else roots)))
        if not paths:
            raise RuntimeError("找不到 Steam 版將軍對決。請把遊戲資料夾拖到對應的 CMD 檔。")
        if len(paths) > 1:
            raise RuntimeError("找到多份遊戲，請直接把要使用的那個遊戲資料夾拖到 CMD 檔。")
        game = paths[0]
    if not (game / GAME).is_file() or not (game / DATA / "Assembly-CSharp.dll").is_file():
        raise RuntimeError("這裡找不到 ShogunShowdown.exe 或遊戲的 Managed 組件。")
    return game


def require_closed(game):
    check = ("$ErrorActionPreference='Stop'; "
             "foreach ($p in (Get-Process -Name ShogunShowdown,python,pythonw -ErrorAction SilentlyContinue)) { "
             "if ($p.ProcessName -eq 'ShogunShowdown') { exit 4 }; "
             "if ($p.Path -and $p.Path.StartsWith($env:SIDESTEP_ROOT, [StringComparison]::OrdinalIgnoreCase)) "
             "{ exit 5 } }; exit 0")
    env = dict(os.environ, SIDESTEP_ROOT=str(game / "BepInEx") + os.sep)
    proc = subprocess.run([str(PS), "-NoProfile", "-NonInteractive", "-Command", check], env=env, timeout=25)
    if proc.returncode:
        raise RuntimeError("請先關閉將軍對決並等候求解器結束，再安裝或移除。")


def check_platform(game):
    if os.name != "nt" or struct.calcsize("P") != 8:
        raise RuntimeError("需要 Windows x64。")
    with (game / GAME).open("rb") as exe:
        if exe.read(2) != b"MZ":
            raise RuntimeError("遊戲執行檔格式不符。")
        exe.seek(60)
        exe.seek(struct.unpack("<I", exe.read(4))[0])
        if exe.read(6) != b"PE\0\0\x64\x86":
            raise RuntimeError("僅支援 Windows x64 版遊戲。")
    if not CSC.is_file():
        raise RuntimeError("缺少 .NET Framework 4.x 的 64 位元 C# 編譯器。")
    for name in REFERENCES:
        if not (game / DATA / (name + ".dll")).is_file():
            raise RuntimeError("缺少遊戲組件 " + name + ".dll。請先驗證遊戲檔案。")


def loader_needed(game):
    core = game / CORE
    dll = game / "winhttp.dll"
    config = game / "doorstop_config.ini"
    # Removal restores tracked files but may leave empty parent directories.
    # A nonempty or redirected core still needs a full loader inspection.
    core_present = core.exists() and (not core.is_dir() or core.is_symlink() or
                                      getattr(core, "is_junction", lambda: False)() or
                                      any(core.iterdir()))
    if not core_present and not any(p.exists() for p in (dll, config, game / ".doorstop_version")):
        if any((game / name).exists() for name in ("version.dll", "dinput8.dll", "dxgi.dll")):
            raise RuntimeError("偵測到其他原生載入器，請先確認能與 BepInEx 5 共用。未修改遊戲。")
        if any((game / "BepInEx" / sub).is_dir() and any((game / "BepInEx" / sub).rglob("*.dll"))
               for sub in ("plugins", "patchers")):
            raise RuntimeError("遊戲內已有外掛但載入器不完整，請先檢查 BepInEx。")
        return True
    needed = [dll, config, core / "0Harmony.dll", core / "BepInEx.dll", core / "BepInEx.Preloader.dll"]
    if not all(p.is_file() for p in needed):
        raise RuntimeError("有其他載入器或 BepInEx 檔案不完整，已保留原檔。請先確認載入器。")
    ini = configparser.ConfigParser(interpolation=None, inline_comment_prefixes=("#", ";"))
    ini.read(config, encoding="utf-8-sig")
    key = next((s for s in ini.sections() if s.lower() == "general"), None)
    target = ini.get(key, "target_assembly", fallback="").strip('"').replace("\\", "/").lower() if key else ""
    if not key or not ini.getboolean(key, "enabled", fallback=False) or target.removeprefix("./") != "bepinex/core/bepinex.preloader.dll":
        raise RuntimeError("Doorstop 未啟用或指向其他程式。保留現有設定，請先確認 BepInEx 已啟用。")
    env = dict(os.environ, SIDESTEP_BEPCORE=str(core / "BepInEx.dll"))
    proc = subprocess.run([str(PS), "-NoProfile", "-NonInteractive", "-Command",
                           "[Reflection.AssemblyName]::GetAssemblyName($env:SIDESTEP_BEPCORE).Version.Major"],
                          env=env, capture_output=True, timeout=25)
    if proc.returncode != 0 or proc.stdout.strip() != b"5":
        raise RuntimeError("只支援 BepInEx 5，已保留原有載入器。")
    return False


def describe_mods(game):
    params = game / DATA / "UnityModManager/Params.xml"
    active = None
    if params.is_file():
        try:
            active = sum(1 for m in ET.parse(params).iter("Mod") if m.get("Enabled", "").lower() == "true")
        except (ET.ParseError, OSError):
            pass
    plugins = game / "BepInEx/plugins"
    others = sum(p.name not in PLUGINS for p in plugins.rglob("*.dll")) if plugins.is_dir() else 0
    if active is not None or others or (game / "Mods").is_dir():
        print(f"偵測到模組環境。UMM 設定啟用 {active if active is not None else '未知'} 個，其他外掛目錄 DLL {others} 個。")
    else:
        print("未發現常見的額外模組。")
    print("實際啟用狀態以進入遊戲後的 Sidestep runtime 紀錄為準。")


def check_driver():
    try:
        dll = C.WinDLL("nvcuda.dll", winmode=0x800)
        count, version = C.c_int(), C.c_int()
        if dll.cuInit(0) or dll.cuDeviceGetCount(C.byref(count)) or count.value < 1:
            raise RuntimeError("無法使用 NVIDIA CUDA 顯卡。")
        if dll.cuDriverGetVersion(C.byref(version)) or version.value < 12000:
            raise RuntimeError("驅動程式無法使用 CUDA 12，請更新 NVIDIA 驅動。")
    except OSError as exc:
        raise RuntimeError("找不到 NVIDIA CUDA 驅動程式。此版本需要 NVIDIA 顯卡。") from exc
    print(f"CUDA 裝置 {count.value} 張，驅動支援 {version.value // 1000}.{version.value % 1000 // 10}。")
    return count.value
