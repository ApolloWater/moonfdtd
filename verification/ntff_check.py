"""Independent Python verification of 13-element full-wave closed-contour NTFF."""
import cmath
import itertools
import math
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
EXPECTED = {
    "empty0_out": 72,
    "empty0_in": 72,
    "empty90_out": 72,
    "empty90_in": 72,
    "emptyn90_out": 72,
    "emptyn90_in": 72,
    "baffle_early": 72,
    "baffle_out80": 72,
    "baffle_out160": 72,
    "baffle_in80": 72,
    "erased_out": 72,
    "cross_out": 72,
    "cross_in": 72,
}


def run(target):
    cmd = [
        "moon", "run", "verification/ntff", "--release",
        "--target", target, "--frozen", "--deny-warn",
    ]
    out = subprocess.check_output(cmd, cwd=ROOT, text=True)
    data = {}
    for line in out.splitlines():
        tag, deg, val = line.split()
        d = int(deg)
        v = float(val)
        if not math.isfinite(v):
            raise ValueError(f"non-finite value in {line}")
        data.setdefault(tag, {})[d] = v
    counts = {k: len(v) for k, v in data.items()}
    if counts != EXPECTED:
        raise ValueError(f"incomplete NTFF output: {counts}")
    return data


def ideal_af(deg, phase_deg, pitch=12.0, wavelength=24.0):
    k = 2.0 * math.pi / wavelength
    delta = k * pitch * math.sin(math.radians(deg)) - math.radians(phase_deg)
    return abs(sum(cmath.exp(1j * (j - 6) * delta) for j in range(13))) / 13.0


def max_norm_diff(a, b, norm_a=None, norm_b=None):
    na = max(a.values()) if norm_a is None else norm_a
    nb = max(b.values()) if norm_b is None else norm_b
    return max(abs(a[d] / na - b[d] / nb) for d in a)


def af_error(obs, phase_deg):
    peak = max(obs.values())
    return max(abs(obs[d] / peak - ideal_af(d, phase_deg)) for d in obs)


def limit(label, value, bound):
    if not 0.0 <= value <= bound:
        raise ValueError(f"{label}: {value:.9e} exceeds {bound:.9e}")
    return value


def reject(label, fn):
    try:
        fn()
    except ValueError as exc:
        print(f"blocked {label} | {exc}")
        return
    raise RuntimeError(f"mutation survived: {label}")


def check_target(data):
    ref_peak = max(data["empty90_out"].values())
    m = {}
    m["af_0"] = af_error(data["empty0_out"], 0.0)
    m["af_p90"] = af_error(data["empty90_out"], 90.0)
    m["af_n90"] = af_error(data["emptyn90_out"], -90.0)

    p0 = max(data["empty0_out"].values())
    m["sym_0"] = max(
        abs(data["empty0_out"][d] - data["empty0_out"][-d]) / p0
        for d in range(5, 180, 5)
    )
    pn90 = max(data["emptyn90_out"].values())
    m["sym_90"] = max(
        abs(data["empty90_out"][d] / ref_peak - data["emptyn90_out"][-d] / pn90)
        for d in range(-175, 180, 5)
    )
    m["cnt_empty"] = max_norm_diff(data["empty90_out"], data["empty90_in"])
    m["cnt_baffle"] = max_norm_diff(
        data["baffle_out80"], data["baffle_in80"], norm_a=ref_peak, norm_b=ref_peak
    )
    m["win_baffle"] = max_norm_diff(
        data["baffle_out80"], data["baffle_out160"], norm_a=ref_peak, norm_b=ref_peak
    )
    m["drop_30_dB"] = 20.0 * math.log10(data["baffle_out80"][30] / ref_peak)
    m["erase_err"] = max_norm_diff(
        data["erased_out"], data["empty90_out"], norm_a=ref_peak, norm_b=ref_peak
    )
    m["erase_30_dB"] = 20.0 * math.log10(
        data["erased_out"][30] / data["empty90_out"][30]
    )
    m["early_diff"] = max_norm_diff(
        data["baffle_early"], data["baffle_out80"], norm_a=ref_peak, norm_b=ref_peak
    )
    m["cross_diff"] = max_norm_diff(
        data["cross_out"], data["cross_in"], norm_a=ref_peak, norm_b=ref_peak
    )
    return m


def compare(results):
    absolute = relative = 0.0
    for left, right in itertools.combinations(results, 2):
        for tag in EXPECTED:
            for deg in left[tag]:
                x, y = left[tag][deg], right[tag][deg]
                d = abs(x - y)
                absolute = max(absolute, d)
                relative = max(relative, d / max(abs(x), abs(y), 1e-12))
    return absolute, relative


if __name__ == "__main__":
    results = []
    worst = {}
    for target in ("native", "wasm-gc", "js"):
        print(target, flush=True)
        res = run(target)
        results.append(res)
        metrics = check_target(res)
        for k, v in metrics.items():
            if k == "drop_30_dB":
                worst[k] = max(worst.get(k, -1e9), v)
            else:
                worst[k] = max(worst.get(k, 0.0), abs(v))
        reject("early transient window", lambda: limit("early_diff", metrics["early_diff"], 0.02))
        reject("contour crossing PEC", lambda: limit("cross_diff", metrics["cross_diff"], 0.02))

    # Enforce strict scientific checks (tightened after inspecting exact measurements).
    limit("af_0", worst["af_0"], 0.01)
    limit("af_p90", worst["af_p90"], 0.02)
    limit("af_n90", worst["af_n90"], 0.02)
    limit("sym_0", worst["sym_0"], 1e-4)
    limit("sym_90", worst["sym_90"], 1e-4)
    limit("cnt_empty", worst["cnt_empty"], 0.01)
    limit("cnt_baffle", worst["cnt_baffle"], 0.01)
    limit("win_baffle", worst["win_baffle"], 1e-3)
    if worst["drop_30_dB"] > -3.0:
        raise ValueError(f"expected >3 dB baffle drop at +30 deg, got {worst['drop_30_dB']:.3f} dB")
    limit("erase_err", worst["erase_err"], 0.01)
    limit("erase_30_dB", worst["erase_30_dB"], 0.05)
    abs_d, rel_d = compare(results)
    limit("absolute", abs_d, 1e-9)
    limit("relative", rel_d, 1e-7)

    print("--- worst across native / wasm-gc / js ---")
    for k, v in worst.items():
        print(f"{k:12} {v:.9e}")
    print(f"{'absolute':12} {abs_d:.9e}")
    print(f"{'relative':12} {rel_d:.9e}")
