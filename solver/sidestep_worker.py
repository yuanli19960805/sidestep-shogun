"""Length-prefixed worker protocol over standard input and output."""
import json
import struct
import sys
import threading
import time
from pathlib import Path

LIMIT = 4 * 1024 * 1024
_PROGRESS = struct.pack("<i", -1)
_PROGRESS_INTERVAL = 5.0
_request = threading.local()
BASE = Path(__file__).resolve().parent
sys.path.insert(0, str(BASE))


def report_progress():
    """Report completed work to the current request."""
    writer = getattr(_request, "writer", None)
    if writer is None:
        return
    now = time.monotonic()
    if now >= _request.next_update:
        writer.write(_PROGRESS)
        writer.flush()
        _request.next_update = now + _PROGRESS_INTERVAL


def read_all(reader, size):
    buf = bytearray()
    while len(buf) < size:
        block = reader.read(size - len(buf))
        if not block:
            break
        buf.extend(block)
    return bytes(buf)


def exchange(reader, writer, compute):
    while True:
        header = read_all(reader, 4)
        if not header:
            return
        if len(header) != 4:
            raise ValueError("Incomplete header")
        size, = struct.unpack("<I", header)
        if size == 0 or size > LIMIT:
            raise ValueError("Unexpected board size")
        raw = read_all(reader, size)
        if len(raw) != size:
            raise ValueError("Incomplete board")
        try:
            row = json.loads(raw)
            protocol = row.pop("sidestepHeartbeat", None) if isinstance(row, dict) else None
            if (type(protocol) is int and protocol == 1 and row.get("autoDepth") == 12
                    and row.get("autoMode", "standard") == "standard"):
                _request.writer = writer
                _request.next_update = time.monotonic() + _PROGRESS_INTERVAL
            try:
                text = compute(row)
            finally:
                _request.writer = None
        except Exception as exc:
            reason = " ".join(str(exc).splitlines())[:500]
            text = f"ERROR Local CUDA worker: {reason}\nREPORT\nPaused."
        data = text.encode("utf-8")
        if not 0 < len(data) <= LIMIT:
            raise ValueError("Unexpected reply size")
        writer.write(struct.pack("<I", len(data)) + data)
        writer.flush()


def main():
    # Defer CUDA initialization until the parent assigns the worker to its job.
    def solve(row):
        from cuda_backend import answer
        return answer(row)
    if sys.argv[1:] != ["--stdio"]:
        raise SystemExit("Start the worker through the game.")
    exchange(sys.stdin.buffer, sys.stdout.buffer, solve)


if __name__ == "__main__":
    # Share the same progress writer across imports.
    sys.modules["sidestep_worker"] = sys.modules[__name__]
    main()
