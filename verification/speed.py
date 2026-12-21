"""Measure identical release executables on both sides of the optimization."""
import gzip
import math
import shutil
import statistics
import subprocess as sp
import tempfile
import time
from pathlib import Path

root = Path(__file__).resolve().parents[1]
flags = ["--release", "--frozen", "--deny-warn"]


def build(folder, target):
    sp.run(["moon", "build", "verification/speed", "--target", target, *flags],
           cwd=folder, check=True, stdout=sp.DEVNULL)
    runner, ext = {"native": ([], "exe"), "wasm-gc": (["moonrun"], "wasm"),
                   "js": (["node"], "js")}[target]
    path = folder / "_build" / target / "release/build/verification/speed"
    return runner + [str(path / ("speed." + ext))]


def time_once(command):
    start = time.perf_counter()
    value = float(sp.check_output(command, cwd=root))
    elapsed = time.perf_counter() - start
    if not math.isfinite(value):
        raise RuntimeError("nonfinite probe")
    return elapsed, value


with tempfile.TemporaryDirectory() as temp:
    old = Path(temp)
    archive = sp.check_output(["git", "archive", "33232d1"], cwd=root)
    sp.run(["tar", "xf", "-"], input=archive, cwd=old, check=True)
    shutil.copytree(root / "verification/speed", old / "verification/speed")
    for target in ["native", "wasm-gc", "js"]:
        commands = [build(folder, target) for folder in (old, root)]
        samples = [[], []]
        for trial in range(4):
            values = []
            for idx in ([0, 1] if trial % 2 else [1, 0]):
                duration, value = time_once(commands[idx])
                if trial:
                    samples[idx].append(duration)
                values.append(value)
            if abs(values[0] - values[1]) > 1e-10:
                raise RuntimeError("probe mismatch")
        rates = [256*192*1200/1e6/statistics.median(t) for t in samples]
        print(f"{target} {rates[0]:.2f} {rates[1]:.2f} {rates[1]/rates[0]:.2f}x", flush=True)
    for folder in (old, root):
        sp.run(["moon", "build", "web/engine", "--target", "wasm-gc", *flags],
               cwd=folder, check=True, stdout=sp.DEVNULL)
        binary = (folder / "_build/wasm-gc/release/build/web/engine/engine.wasm").read_bytes()
        print("wasm bytes", len(binary), len(gzip.compress(binary, 9, mtime=0)))
