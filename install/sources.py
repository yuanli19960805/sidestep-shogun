"""Pinned dependencies and deterministic local edits. No checkout or global Python required."""
from hashlib import sha256
from pathlib import Path, PurePosixPath
import json
import os
import shutil
import tempfile
from urllib.request import Request, urlopen
from zipfile import ZipFile

REPO = Path(__file__).resolve().parents[1]
PYTHON = ("python-3.14.11-embed-amd64.zip",
          "https://www.python.org/ftp/python/3.14.11/python-3.14.11-embed-amd64.zip",
          "52b9775fe08eb7344068fb2ea161482cd78fdccbbe921603271cd60aaaec5964")
BEP = ("bepinex-5.4.23.6.zip",
       "https://github.com/BepInEx/BepInEx/releases/download/v5.4.23.6/BepInEx_win_x64_5.4.23.6.zip",
       "6c57a714a892efb4e9e1fef63d608a3391f30ec984031c465404e4ee381a0755")
NVRTC = ("nvrtc-12.9.86.zip",
         "https://files.pythonhosted.org/packages/52/de/823919be3b9d0ccbf1f784035423c5f18f4267fb0123558d58b813c6ec86/"
         "nvidia_cuda_nvrtc_cu12-12.9.86-py3-none-win_amd64.whl",
         "72972ebdcf504d69462d3bcd67e7b81edd25d0fb85a2c46d3ea3517666636349")
NV_DLLS = ("nvrtc64_120_0.dll", "nvrtc-builtins64_129.dll")
BRIDGE = {"mod/Decisions.cs", "mod/SolverBridge.cs", "mod/StateLogger.cs",
          "solver/rules.py", "solver/enemy_ai.py", "solver/evaluator.py"}
LOCAL_SOURCES = {
    "mod/ContinuousPlay.cs", "mod/CudaWorker.cs", "mod/EncounterReadout.cs", "mod/EnemyDrawSnapshot.cs",
    "mod/PendingHazards.cs", "mod/RuntimeEnvironment.cs", "mod/SolverProcessJob.cs",
    "solver/cuda_backend.py", "solver/cuda_search.cu", "solver/sidestep_worker.py",
    "solver/draw_model.py", "solver/draw_oracle.py", "solver/encounter_inputs.py",
    "solver/encounter_model.py", "solver/phase_model.py",
}
PLUGINS = ("ShogunStateLogger.dll", "Sidestep.FrameGuard.dll")
RUNTIME = "BepInEx/sidestep/runtime"
CORE = "BepInEx/core"
LOADER_FILES = {".doorstop_version", "winhttp.dll", "doorstop_config.ini"}
CORE_FILES = {"0Harmony", "0Harmony20", "BepInEx", "BepInEx.Harmony", "BepInEx.Preloader", "HarmonyXInterop",
              "Mono.Cecil", "Mono.Cecil.Mdb", "Mono.Cecil.Pdb", "Mono.Cecil.Rocks",
              "MonoMod.RuntimeDetour", "MonoMod.Utils"}
LOADER_FILES.update(f"{CORE}/{name}.dll" for name in CORE_FILES)


def file_hash(path):
    h = sha256()
    with path.open("rb") as stream:
        for part in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(part)
    return h.hexdigest()


class Cache:
    def __init__(self, root, offline):
        self.root, self.offline = root, offline

    def get(self, package):
        name, url, expected = package
        path = self.root / name
        if path.is_file() and file_hash(path) == expected:
            return path
        if self.offline:
            raise RuntimeError(f"離線快取缺少已驗證的 {name}")
        print(f"下載並驗證 {name}", flush=True)
        path.parent.mkdir(exist_ok=True, parents=True)
        req = Request(url, headers={"User-Agent": "Sidestep-Shogun-Setup"})
        with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
            candidate = Path(tmp.name)
        try:
            with urlopen(req, timeout=150) as response, candidate.open("wb") as out:
                if not response.geturl().startswith("https://"):
                    raise RuntimeError("拒絕非 HTTPS 重新導向")
                shutil.copyfileobj(response, out, length=256 * 1024)
            if file_hash(candidate) != expected:
                raise RuntimeError(f"{name} 的 SHA-256 不符，已中止安裝")
            os.replace(candidate, path)
            return path
        finally:
            candidate.unlink(missing_ok=True)


def render(raw, recipe):
    if sha256(raw).hexdigest() != recipe["sha256"]:
        raise ValueError("上游檔案版本不同")
    lines = raw.decode("utf-8-sig").splitlines()

    def fragment(item):
        if isinstance(item, str):
            return item
        line, start, length = item
        if not (1 <= line <= len(lines) and 0 <= start <= start + length <= len(lines[line - 1])):
            raise ValueError("Invalid source range")
        return lines[line - 1][start:start + length]

    def addition(entry):
        if isinstance(entry, str) or (entry and isinstance(entry[0], int)):
            return fragment(entry)
        return "".join(map(fragment, entry))

    result, pos = [], 0
    for line, remove, insert in recipe["edits"]:
        begin = line - 1
        if not pos <= begin <= begin + remove <= len(lines):
            raise ValueError("Invalid edit range")
        result.extend(lines[pos:begin])
        result.extend(map(addition, insert))
        pos = begin + remove
    result.extend(lines[pos:])
    encoded = ("\n".join(result) + "\n").encode("utf-8")
    if sha256(encoded).hexdigest() != recipe["result"]:
        raise ValueError("上游轉接程式組合後驗證失敗")
    return encoded


def compose(cache, workspace):
    lock = json.loads((REPO / "bridge/upstream.json").read_bytes())
    if set(lock["files"]) != BRIDGE:
        raise ValueError("Unexpected upstream inputs")
    rev = lock["revision"]
    for name, recipe in lock["files"].items():
        url = f"https://raw.githubusercontent.com/spaceloner90/shogun-showdown-autoplay/{rev}/{name}"
        raw = cache.get(("raw/" + name, url, recipe["sha256"])).read_bytes()
        target = workspace / name
        target.parent.mkdir(exist_ok=True, parents=True)
        target.write_bytes(render(raw, recipe))
    for name in sorted(LOCAL_SOURCES):
        shutil.copyfile(REPO / name, workspace / name)


def unpack(cache, stage, loader):
    runtime = stage / RUNTIME
    runtime.mkdir(parents=True, exist_ok=True)
    with ZipFile(cache.get(PYTHON)) as bundle:
        for name in bundle.namelist():
            if PurePosixPath(name).name != name or ":" in name or "\\" in name:
                raise ValueError("Unexpected embedded Python layout")
            bundle.extract(name, runtime / "python")
    with ZipFile(cache.get(NVRTC)) as bundle:
        target = runtime / "nvrtc/bin"
        target.mkdir(parents=True, exist_ok=True)
        for name in NV_DLLS:
            (target / name).write_bytes(bundle.read("nvidia/cuda_nvrtc/bin/" + name))
    if loader:
        with ZipFile(cache.get(BEP)) as bundle:
            for name in sorted(LOADER_FILES):
                bundle.extract(name, stage)
    return runtime
