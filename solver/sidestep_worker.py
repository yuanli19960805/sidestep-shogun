"""One private length-prefixed stdio channel per game. No listening sockets."""
import json
import struct
import sys
from pathlib import Path

LIMIT = 4 * 1024 * 1024
BASE = Path(__file__).resolve().parent
sys.path.insert(0, str(BASE))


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
            text = compute(row)
        except Exception as exc:
            reason = " ".join(str(exc).splitlines())[:500]
            text = f"ERROR Local CUDA worker: {reason}\nREPORT\nPaused."
        data = text.encode("utf-8")
        if not 0 < len(data) <= LIMIT:
            raise ValueError("Unexpected reply size")
        writer.write(struct.pack("<I", len(data)) + data)
        writer.flush()


def main():
    # Load the GPU libraries lazily, after the parent assigns our Windows job.
    def solve(row):
        from cuda_backend import answer
        return answer(row)
    if sys.argv[1:] == ["--stdio"]:
        exchange(sys.stdin.buffer, sys.stdout.buffer, solve)
    elif sys.argv[1:] == ["--one"]:
        print(solve(json.load(sys.stdin)))
    else:
        raise SystemExit("Use --stdio or --one")


if __name__ == "__main__":
    main()
