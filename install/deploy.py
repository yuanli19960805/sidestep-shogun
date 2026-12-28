"""Transactional changes limited to the loader, two plug-ins and our private runtime."""
from hashlib import sha256
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import stat
import tempfile

from sources import BRIDGE, LOADER_FILES, LOCAL_SOURCES, NV_DLLS, PLUGINS, RUNTIME, file_hash

META = "BepInEx/sidestep"
RECEIPT = META + "/install.json"
PLUGIN_FILES = {"BepInEx/plugins/" + f for f in PLUGINS}
SOLVER_FILES = {name.split("/", 1)[1] for name in BRIDGE | LOCAL_SOURCES if name.startswith("solver/")}
# Accept retired files only in a prior receipt. Upgrades still verify each hash.
RETIRED = {RUNTIME + "/solver/" + f for f in ("evaluator.py", "draw_oracle.py")}
ID = "sidestep-shogun/1"  # Receipt schema, kept stable for upgrades from 1.0.0.
RELEASE = "10.1.2"
KERNEL_CACHE = re.compile(re.escape(RUNTIME) + r"/solver/cuda_search_sm[0-9]+-[0-9a-f]{12}\.cubin")


def allowed(name):
    if name in PLUGIN_FILES or name in LOADER_FILES:
        return True
    if not name.startswith(RUNTIME + "/"):
        return False
    part = name[len(RUNTIME) + 1:]
    if part.startswith("solver/"):
        leaf = part[len("solver/"):]
        return leaf in SOLVER_FILES or bool(KERNEL_CACHE.fullmatch(name))
    if part in {"nvrtc/bin/" + n for n in NV_DLLS}:
        return True
    return bool(re.fullmatch(r"python/[a-zA-Z0-9_-]+\.(?:cat|dll|exe|txt|pyd|zip|_pth)", part))


def confined(game, name):
    parts = PurePosixPath(name).parts
    if (not parts or name != "/".join(parts) or any(part in ("", ".", "..", "/") or
            not re.fullmatch(r"[a-zA-Z0-9_.-]+", part) or part.endswith(".") for part in parts)):
        raise ValueError("不接受異常的安裝路徑")
    point = game
    for part in parts:
        point = point / part
        try:
            data = point.lstat()
        except FileNotFoundError:
            continue
        if stat.S_ISLNK(data.st_mode) or getattr(data, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT:
            raise RuntimeError("目標含有連結或接合點，請確認位置後手動處理。" + name)
    if not point.resolve().is_relative_to(game.resolve()):
        raise ValueError("安裝路徑超出遊戲目錄")
    if point.exists() and not point.is_file():
        raise ValueError("檔案位置被資料夾佔用。" + name)
    return point


def digest(path):
    return file_hash(path) if path.is_file() else None


def backup_name(key):
    if not re.fullmatch("[0-9a-f]{64}", key):
        raise ValueError("備份識別碼錯誤")
    return META + "/backup/" + key + ".bak"


def receipt(game):
    path = confined(game, RECEIPT)
    if not path.is_file():
        return {}
    data = json.loads(path.read_bytes())
    if data.get("id") != ID or not isinstance(data.get("files"), dict):
        raise RuntimeError("無法辨識安裝記錄。保留現有檔案。")
    files = data["files"]
    names = set()
    for name, record in files.items():
        if (not allowed(name) and name not in RETIRED) or name.lower() in names:
            raise ValueError("安裝記錄包含不支援的檔案")
        names.add(name.lower())
        if not re.fullmatch("[0-9a-f]{64}", record["hash"]):
            raise ValueError("安裝記錄雜湊錯誤")
        confined(game, name)
        if record["before"] is not None:
            if name not in PLUGIN_FILES or digest(confined(game, backup_name(record["before"]))) != record["before"]:
                raise RuntimeError("原始檔案的備份遺失或受損。保留現況。")
    return files


def replace(path, source):
    if source is None:
        path.unlink(missing_ok=True)
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, prefix=".sidestep-", suffix=".tmp", delete=False) as f:
        temp = Path(f.name)
    try:
        if isinstance(source, bytes):
            temp.write_bytes(source)
        else:
            shutil.copyfile(source, temp)
        os.replace(temp, path)
    finally:
        temp.unlink(missing_ok=True)


def commit(game, actions):
    # Validate all paths before writing. Save the pre-transaction contents for
    # rollback and publish the receipt last. Only remove empty folders we made.
    targets = [(confined(game, name), prev, src, after) for name, prev, src, after in actions]
    created = set()
    with tempfile.TemporaryDirectory(prefix="sidestep-undo-") as scratch:
        journal = []
        try:
            for idx, (path, prev, source, after) in enumerate(targets):
                if digest(path) != prev:
                    raise RuntimeError("安裝期間檔案發生變動，請確認遊戲已關閉。" + path.name)
                saved = None
                if prev is not None:
                    saved = Path(scratch) / str(idx)
                    shutil.copy2(path, saved)
                    if file_hash(saved) != prev:
                        raise RuntimeError("備份驗證失敗。" + path.name)
                for parent in path.parents:
                    if parent == game or parent.exists():
                        break
                    created.add(parent)
                journal.append((path, saved, prev, after))
                replace(path, source)
                if digest(path) != after:
                    raise RuntimeError("安裝後檔案驗證失敗。" + path.name)
        except BaseException as exc:
            errors = []
            for path, saved, prev, after in reversed(journal):
                try:
                    current = digest(path)
                    if current == prev:
                        continue
                    if current != after:
                        errors.append(path.name)
                        continue
                    replace(path, saved)
                    if digest(path) != prev:
                        errors.append(path.name)
                except OSError:
                    errors.append(path.name)
            for folder in sorted(created, key=lambda x: len(x.parts), reverse=True):
                try:
                    folder.rmdir()
                except OSError:
                    pass
            if errors:
                # A locked game file can also prevent rollback. Preserve the
                # rollback copies outside the game for manual recovery.
                saved = Path(tempfile.mkdtemp(prefix="sidestep-recovery-"))
                for path, copy, _, _ in journal:
                    if copy is not None:
                        dest = saved / path.relative_to(game)
                        dest.parent.mkdir(parents=True, exist_ok=True)
                        shutil.copy2(copy, dest)
                raise RuntimeError(f"部分檔案被鎖定或另有變更，請保留還原資料夾 {saved}") from exc
            raise


def install(game, stage, replace_legacy=False):
    prior = receipt(game)
    files = {k: v for k, v in prior.items() if k in LOADER_FILES}
    actions = []
    seen_backups = set()
    staged = {p.relative_to(stage).as_posix(): p for p in stage.rglob("*") if p.is_file()}
    if not PLUGIN_FILES.issubset(staged) or not all(f"{RUNTIME}/solver/{name}" in staged for name in SOLVER_FILES):
        raise RuntimeError("缺少必要組件。")
    for name, source in sorted(staged.items()):
        if not allowed(name) or source.is_symlink():
            raise ValueError("意外的安裝檔案。" + name)
        target = confined(game, name)
        old, new = digest(target), file_hash(source)
        before = None
        if name in prior:
            if old is not None and old != prior[name]["hash"]:
                raise RuntimeError("安裝後有檔案被修改，未覆寫。" + name)
            before = prior[name]["before"]
        elif old is not None:
            # A different memory layout can produce an extra cache after installation.
            # Reuse an identical image without taking ownership of it.
            if old == new and KERNEL_CACHE.fullmatch(name) and RUNTIME + "/solver/cuda_search.cu" in prior:
                continue
            if name not in PLUGIN_FILES or not replace_legacy:
                raise RuntimeError("保留已有的檔案。" + name + "。若為舊版同名求解器，請閱讀 README 的替換說明。")
            before = old
            backup = backup_name(old)
            on_disk = digest(confined(game, backup))
            if on_disk not in (None, old):
                raise RuntimeError("同名備份內容不同。")
            if not on_disk and backup not in seen_backups:
                actions.append((backup, None, target, old))
                seen_backups.add(backup)
        files[name] = {"hash": new, "before": before}
        if new != old:
            actions.append((name, old, source, new))
    for name in sorted(set(prior) - set(files)):
        old = digest(confined(game, name))
        if old is None:
            continue
        if old != prior[name]["hash"] or prior[name]["before"] is not None:
            raise RuntimeError("保留既有檔案。" + name)
        actions.append((name, old, None, None))
    record = json.dumps({"id": ID, "release": RELEASE, "files": files}, indent=2, sort_keys=True).encode()
    actions.append((RECEIPT, digest(confined(game, RECEIPT)), record, sha256(record).hexdigest()))
    commit(game, actions)
    print("已完成檔案驗證。F9 戰鬥代打，F11 全場代打。再按一次可停止。")


def remove(game):
    old = receipt(game)
    if not old:
        print("沒有本安裝器的記錄，未變更任何檔案。")
        return
    shared = any(p.relative_to(game).as_posix() not in PLUGIN_FILES
                 for d in ("BepInEx/plugins", "BepInEx/patchers") for p in (game / d).rglob("*.dll"))
    changed = any(digest(confined(game, k)) != rec["hash"] for k, rec in old.items() if k in LOADER_FILES)
    keep = shared or changed
    actions, backups = [], set()
    for name, rec in old.items():
        if keep and name in LOADER_FILES:
            continue
        current = digest(confined(game, name))
        if current not in (None, rec["hash"]):
            raise RuntimeError("下列檔案已被修改，未移除。" + name)
        previous = rec["before"]
        source = None
        if previous:
            backup = backup_name(previous)
            backups.add((backup, previous))
            source = confined(game, backup)
        actions.append((name, current, source, previous))
    for backup, key in sorted(backups):
        actions.append((backup, key, None, None))
    actions.append((RECEIPT, file_hash(confined(game, RECEIPT)), None, None))
    commit(game, actions)
    if keep and LOADER_FILES.intersection(old):
        print("其他模組可能仍使用載入器，或檔案已有變更。已保留 BepInEx。")
    print("已移除受管理的求解器檔案，保留存檔、設定與本機遊戲記錄。")
