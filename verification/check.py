"""Recompute continuum references from scalar observations, using only Python."""
import cmath
import itertools
import math
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def run(target):
    cmd = ["moon", "run", "verification/bench", "--release", "--target",
           target, "--frozen", "--deny-warn"]
    out = subprocess.check_output(cmd, cwd=ROOT, text=True)
    records = {}
    for line in out.splitlines():
        kind, *values = line.split()
        row = tuple(map(float, values))
        if not all(map(math.isfinite, row)):
            raise ValueError(line)
        records.setdefault(kind, []).append(row)
    if {k: len(v) for k, v in records.items()} != dict(
            slab=10, guide=3, array=72, echo=2, cfl=1, tm=4, te=4):
        raise ValueError("incomplete measurements")
    return records


def limit(label, value, bound):
    if not 0 <= value <= bound:
        raise ValueError(f"{label}: {value} exceeds {bound}")
    return value


def reject(label, check):
    try:
        check()
    except ValueError as exc:
        print(f"blocked {label} | {exc}")
        return
    raise RuntimeError(f"mutation survived: {label}")


def slab(rows):
    # Air / dielectric / air, sum the internal round trips.
    rho = (1 - 1.5) / (1 + 1.5)
    err = []
    for _, w, r, t in rows:
        p = cmath.exp(-1j * w * 1.5 * 20)
        den = 1 - rho**2 * p**2
        ref_r = abs(rho * (1 - p**2) / den)
        ref_t = abs((1 - rho**2) * p / den)
        err.append((abs(r-ref_r), abs(t-ref_t), abs(r*r+t*t-1)))
    return {k: limit(k, max(col), tol) for k, col, tol in zip(
        ["S11", "S21", "power"], zip(*err), [0.006, 0.002, 0.0005])}


def guide(rows):
    (lo, a), (w, b), (hi, c) = rows
    cutoff = math.pi / 32
    group = math.sqrt(1 - (cutoff/w)**2)
    return {k: limit(k, abs(obs/ref - 1), threshold)
            for k, obs, ref, threshold in [
                ("cutoff", math.sqrt(w*w-b*b), cutoff, 0.003),
                ("phase", w/b, 1/group, 0.003),
                ("group", (hi-lo)/(c-a), group, 0.008)]}


def array_error(rows):
    # Five coherent line sources, delay 6, separation 12.
    peak = max(v for _, v in rows)
    errors = []
    for angle, value in rows:
        phi = 0.18 * (12 * math.sin(angle) - 6)
        af = sum(cmath.exp(1j*j*phi) for j in range(5))
        errors.append(abs(value/peak - abs(af)/5))
    return limit("NTFF", max(errors), 0.012)


def dispersion(rows):
    # Continuous Drude and Lorentz susceptibilities, positive time convention.
    errors = []
    for w, re, im in rows:
        eps = 1.4 + 0.055**2/(-w*w + 0.04j*w)
        eps += 0.105**2/(0.24**2 - w*w + 0.048j*w)
        errors.append(abs(complex(re, im) - eps))
    return limit("permittivity", max(errors), 0.002)


def check(data):
    result = slab(data["slab"][:5])
    for key in ("tm", "te"):
        result[key] = dispersion(data[key][:3])
        reject(key + " pole strength", lambda: dispersion(data[key][3:]))
    result.update(guide(data["guide"]))
    result["NTFF"] = array_error(data["array"])
    echo = dict(data["echo"])
    result["echo"] = limit("echo", echo[24], 0.001)
    reject("CPML off", lambda: limit("echo", echo[0], 0.001))
    reject("index 1.7", lambda: slab(data["slab"][5:]))
    if data["cfl"] != [(1.0,)]:
        raise RuntimeError("Courant violation accepted")
    print("blocked dt 0.72 | Courant")
    return result


def compare(results):
    absolute = relative = 0.0
    for left, right in itertools.combinations(results, 2):
        for key in left:
            for a, b in zip(left[key], right[key], strict=True):
                for x, y in zip(a, b, strict=True):
                    delta = abs(x-y)
                    absolute = max(absolute, delta)
                    relative = max(relative, delta/max(abs(x), abs(y), 1e-12))
    return {"absolute": limit("absolute", absolute, 1e-9),
            "relative": limit("relative", relative, 1e-7)}


if __name__ == "__main__":
    results = []
    metrics = {}
    for backend in ("native", "wasm-gc", "js"):
        print(backend, flush=True)
        results.append(run(backend))
        for name, error in check(results[-1]).items():
            metrics[name] = max(metrics.get(name, 0), error)
    metrics.update(compare(results))
    for name, error in metrics.items():
        print(f"{name:10} {error:.9e}")
