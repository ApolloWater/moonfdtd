"""Independent Python proof of discrete Maxwell Lorentz reciprocity and adjoint optimality."""
import cmath
import itertools
import math
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def run(target):
    cmd = [
        "moon", "run", "verification/adjoint", "--release",
        "--target", target, "--frozen", "--deny-warn",
    ]
    out = subprocess.check_output(cmd, cwd=ROOT, text=True)
    fwd = {}
    adj = {}
    scalars = {}
    for line in out.splitlines():
        parts = line.split()
        tag = parts[0]
        if tag in ("fwd_elem", "adj_elem"):
            j = int(parts[1])
            z = complex(float(parts[2]), float(parts[3]))
            if not (math.isfinite(z.real) and math.isfinite(z.imag)):
                raise ValueError(f"non-finite in {line}")
            (fwd if tag == "fwd_elem" else adj)[j] = z
        else:
            v = float(parts[1])
            if not math.isfinite(v):
                raise ValueError(f"non-finite in {line}")
            scalars[tag] = v
    if len(fwd) != 13 or len(adj) != 13 or set(scalars) != {
        "empty_ref", "uni_30", "opt_30", "bad_30"
    }:
        raise ValueError(f"incomplete adjoint output: {len(fwd)} {len(adj)} {scalars}")
    return fwd, adj, scalars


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


def check_target(fwd, adj, sc):
    # 1. Discrete Lorentz reciprocity via optimal complex scalar projection.
    fv = [fwd[j] for j in range(13)]
    av = [adj[j] for j in range(13)]
    alpha = sum(f * a.conjugate() for f, a in zip(fv, av)) / sum(abs(a) ** 2 for a in av)
    rec_err = math.sqrt(
        sum(abs(f - alpha * a) ** 2 for f, a in zip(fv, av))
        / sum(abs(f) ** 2 for f in fv)
    )

    # 2. Optimal phases from adjoint solve vs independent forward superposition.
    base = cmath.phase(adj[6])
    opt_phi = [cmath.phase(adj[j]) - base for j in range(13)]
    uni_phi = [(j - 6) * math.pi / 2.0 for j in range(13)]

    upper_bound = sum(abs(fwd[j]) for j in range(13))
    sup_opt = abs(sum(cmath.exp(-1j * opt_phi[j]) * fwd[j] for j in range(13)))
    sup_uni = abs(sum(cmath.exp(-1j * uni_phi[j]) * fwd[j] for j in range(13)))

    opt_ratio = sup_opt / upper_bound
    fwd_vs_sup = abs(sc["opt_30"] - sup_opt) / upper_bound
    pred_gain_db = 20.0 * math.log10(
        sum(abs(adj[j]) for j in range(13))
        / abs(sum(cmath.exp(-1j * uni_phi[j]) * adj[j] for j in range(13)))
    )
    actual_gain_db = 20.0 * math.log10(sc["opt_30"] / sc["uni_30"])
    gain_err_db = abs(actual_gain_db - pred_gain_db)
    bad_drop_db = 20.0 * math.log10(sc["bad_30"] / sc["opt_30"])
    return {
        "rec_err": rec_err,
        "opt_ratio_gap": 1.0 - opt_ratio,
        "fwd_vs_sup": fwd_vs_sup,
        "pred_gain_dB": pred_gain_db,
        "actual_gain_dB": actual_gain_db,
        "gain_err_dB": gain_err_db,
        "bad_drop_dB": bad_drop_db,
        "empty_to_uni_dB": 20.0 * math.log10(sc["uni_30"] / sc["empty_ref"]),
        "empty_to_opt_dB": 20.0 * math.log10(sc["opt_30"] / sc["empty_ref"]),
    }


def compare(results):
    absolute = relative = 0.0
    for (fl, al, sl), (fr, ar, sr) in itertools.combinations(results, 2):
        for j in range(13):
            for x, y in (
                (fl[j].real, fr[j].real),
                (fl[j].imag, fr[j].imag),
                (al[j].real, ar[j].real),
                (al[j].imag, ar[j].imag),
            ):
                d = abs(x - y)
                absolute = max(absolute, d)
                relative = max(relative, d / max(abs(x), abs(y), 1e-12))
        for k in sl:
            x, y = sl[k], sr[k]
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
        m = check_target(*res)
        for k, v in m.items():
            if k in ("pred_gain_dB", "actual_gain_dB", "empty_to_uni_dB", "empty_to_opt_dB"):
                worst[k] = v
            elif k == "bad_drop_dB":
                worst[k] = max(worst.get(k, -1e9), v)
            else:
                worst[k] = max(worst.get(k, 0.0), v)
        reject(
            "anti-conjugated phase mutation",
            lambda: limit("bad_drop", -m["bad_drop_dB"], 1.0),
        )

    print("--- worst across native / wasm-gc / js ---")
    for k, v in worst.items():
        print(f"{k:16} {v:.9e}")
    abs_d, rel_d = compare(results)
    print(f"{'absolute':16} {abs_d:.9e}")
    print(f"{'relative':16} {rel_d:.9e}")

    limit("rec_err", worst["rec_err"], 0.005)
    limit("opt_ratio_gap", worst["opt_ratio_gap"], 1e-4)
    limit("fwd_vs_sup", worst["fwd_vs_sup"], 1e-3)
    if worst["actual_gain_dB"] < 2.0:
        raise ValueError(f"expected >2 dB recovery, got {worst['actual_gain_dB']:.3f} dB")
    limit("gain_err_dB", worst["gain_err_dB"], 0.05)
    limit("absolute", abs_d, 1e-9)
    limit("relative", rel_d, 1e-7)
