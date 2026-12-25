"""Sidestep, Shogun! Windows installer entry point."""
import argparse
from contextlib import contextmanager
import ctypes as C
from hashlib import sha256
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parent))
import deploy
from detect import (CSC, CORE, DATA, GAME, REFERENCES, check_driver, check_platform, describe_mods,
                    game_dir, loader_needed, require_closed)
from sources import Cache, PLUGINS, REPO, compose, unpack


def build_plugins(game, source, staging, core):
    plugins = staging / "BepInEx/plugins"
    plugins.mkdir(exist_ok=True, parents=True)
    refs = [game / DATA / (dll + ".dll") for dll in REFERENCES]
    refs += [core / "BepInEx.dll", core / "0Harmony.dll"]
    compiler = [str(CSC), "/nologo", "/noconfig", "/nostdlib+", "/target:library", "/optimize+", "/warn:3",
                "/utf8output", "/codepage:65001", *("/reference:" + str(ref) for ref in refs)]
    batches = [sorted((source / "mod").glob("*.cs")), [REPO / "compat/FrameGuard.cs"]]
    for filename, files in zip(PLUGINS, batches):
        result = subprocess.run([*compiler, "/out:" + str(plugins / filename), *map(str, files)],
                                capture_output=True, timeout=120, check=False)
        if result.returncode or not (plugins / filename).is_file():
            info = (result.stdout + result.stderr).decode("utf-8", errors="replace")
            raise RuntimeError("遊戲組件或編譯器與此版不相容。未寫入遊戲。\n" + info[:1800])


def build(game, cache, work, fresh):
    source, stage = work / "source", work / "payload"
    compose(cache, source)
    runtime = unpack(cache, stage, fresh)
    print("依遊戲的實際組件編譯外掛。", flush=True)
    build_plugins(game, source, stage, (stage if fresh else game) / CORE)
    shutil.copytree(source / "solver", runtime / "solver")
    python = runtime / "python/python.exe"
    probe = REPO / "install/probe.py"
    result = subprocess.run([str(python), "-I", "-B", "-X", "utf8", str(probe), str(runtime)],
                            cwd=work, timeout=1200)
    if result.returncode:
        raise RuntimeError("未通過 GPU 測試。請檢查驅動、顯示記憶體及顯卡相容性，遊戲未變更。")
    return stage


@contextmanager
def exclusive(game, *, writing=False):
    # Serialize setup while building. Only deny launch during commit and rollback.
    api = C.WinDLL("kernel32", use_last_error=True)
    if writing:
        api.CreateFileW.restype = C.c_void_p
        handle = api.CreateFileW(str(game / GAME), 0x80000000, 0, None, 3, 0, None)
        if handle == C.c_void_p(-1).value:
            raise RuntimeError("無法獨占遊戲執行檔，請先關閉遊戲或其他安裝程式。")
    else:
        api.CreateMutexW.restype = C.c_void_p
        key = sha256(str(game.resolve()).casefold().encode()).hexdigest()
        C.set_last_error(0)
        handle = api.CreateMutexW(None, 0, "Local\\SidestepSetup-" + key)
        if not handle:
            raise C.WinError(C.get_last_error())
    try:
        if not writing and C.get_last_error() == 183:  # ERROR_ALREADY_EXISTS
            raise RuntimeError("同一遊戲已有安裝或移除作業進行中。")
        require_closed(game)
        yield
    finally:
        api.CloseHandle(C.c_void_p(handle))


def main(args=None):
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", type=str.capitalize, choices=("Check", "Build", "Install", "Remove"))
    parser.add_argument("--game", type=Path)
    parser.add_argument("--cache", type=Path, required=True)
    parser.add_argument("--offline", action="store_true")
    parser.add_argument("--replace-legacy", action="store_true")
    options = parser.parse_args(args)
    game = game_dir(options.game)
    print(f"《將軍，借過！》  Sidestep, Shogun!  {deploy.RELEASE} Meikyō（明鏡）", flush=True)
    print(f"已辨識遊戲位置  {game}", flush=True)
    if options.mode in ("Install", "Remove"):
        with exclusive(game):
            return run(options, game)
    return run(options, game)


def run(options, game):
    if options.mode == "Remove":
        with exclusive(game, writing=True):
            deploy.remove(game)
        return
    check_platform(game)
    describe_mods(game)
    fresh = loader_needed(game)
    print("需要安裝 BepInEx 5。" if fresh else "現有的 BepInEx 5 和 Doorstop 設定將保留。")
    check_driver()
    previous = deploy.receipt(game)
    for name in sorted(deploy.PLUGIN_FILES):
        if deploy.confined(game, name).exists() and name not in previous:
            print(f"偵測到既有同名外掛 {Path(name).name}。")
            if not options.replace_legacy and options.mode == "Install":
                raise RuntimeError("請先閱讀 README 的替換說明。尚未修改任何遊戲檔案。")
    if options.mode == "Check":
        print("基本檢查通過，尚未進行 GPU 試算，也沒有寫入遊戲目錄。")
        return
    if options.mode == "Build":
        print("此測試會短暫使用 GPU，記憶體不足時請先關閉大型程式。")
    cache = Cache(options.cache, options.offline)
    with tempfile.TemporaryDirectory(prefix="sidestep-build-") as tmp:
        stage = build(game, cache, Path(tmp), fresh)
        if options.mode == "Build":
            print("完整試裝及 GPU 試算通過，未寫入遊戲目錄。")
            return
        with exclusive(game, writing=True):
            if loader_needed(game) != fresh or deploy.receipt(game) != previous:
                raise RuntimeError("載入器或安裝記錄已變更，請重新執行。")
            deploy.install(game, stage, options.replace_legacy)


if __name__ == "__main__":
    try:
        main()
    except PermissionError:
        sys.exit("無法寫入。請確認目錄可寫入、檔案未被鎖定，並將套件完整解壓。")
    except (Exception, KeyboardInterrupt) as exc:
        sys.exit("未完成。" + (str(exc) or type(exc).__name__))
