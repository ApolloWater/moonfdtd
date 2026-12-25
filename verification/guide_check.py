"""Independent Python verification of discrete Yee modal S-parameters and Poynting flux."""
import cmath
import itertools
import math
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
DT = 0.6
TAGS = ("straight", "bend", "post")


def run(target):
    cmd = [
        "moon", "run", "verification/guide", "--release",
        "--target", target, "--frozen", "--deny-warn",
    ]
    out = subprocess.check_output(cmd, cwd=ROOT, text=True)
    dft = {t: {} for t in TAGS}
    flux = {}
    for line in out.splitlines():
        p = line.split()
        if p[0] == "flux":
            fin, fout = float(p[2]), float(p[3])
            if not (math.isfinite(fin) and math.isfinite(fout)):
                raise ValueError(f"non-finite flux: {line}")
            flux[p[1]] = (fin, fout)
        elif p[0] == "dft":
            tag, m, ch = p[1], int(p[2]), int(p[3])
            z = complex(float(p[4]), float(p[5]))
            if not (math.isfinite(z.real) and math.isfinite(z.imag)):
                raise ValueError(f"non-finite dft: {line}")
            dft[tag][(m, ch)] = z
    for t in TAGS:
        if len(dft[t]) != 48 or t not in flux:
            raise ValueError(f"incomplete output for {t}")
    return dft, flux


def mode_disp(m, p):
    omega = 2.0 * math.pi * m / 360.0
    st = math.sin(omega * DT * 0.5)
    kt = st / DT
    ky = math.sin(p * math.pi / 56.0)
    rhs = kt * kt - ky * ky
    if rhs <= 1e-12:
        return False, 0.0, 0.0
    sx = math.sqrt(rhs)
    return True, 2.0 * math.asin(sx), DT * sx / st


def split(v0, v1, beta):
    denom = 2j * math.sin(beta)
    a = (cmath.exp(1j * beta) * v0 - v1) / denom
    b = (v1 - cmath.exp(-1j * beta) * v0) / denom
    return a, b


def analyze(dft, flux):
    res = {}
    for tag in TAGS:
        d = dft[tag]
        max_err = 0.0
        max_err_no_m2 = 0.0
        s_rows = {}
        pin_tot = pout_tot = 0.0
        for m in range(8, 14):
            ok1, b1, y1 = mode_disp(m, 1)
            assert ok1
            a1_in, b1_in = split(d[(m, 0)], d[(m, 1)], b1)
            a1_out, _ = split(d[(m, 2)], d[(m, 3)], b1)
            r1 = abs(b1_in) / abs(a1_in)
            t1 = abs(a1_out) / abs(a1_in)
            r2 = t2 = 0.0
            ok2, b2, y2 = mode_disp(m, 2)
            if ok2:
                sc = math.sqrt(y2 / y1)
                _, b2_in = split(d[(m, 4)], d[(m, 5)], b2)
                a2_out, _ = split(d[(m, 6)], d[(m, 7)], b2)
                r2 = sc * abs(b2_in) / abs(a1_in)
                t2 = sc * abs(a2_out) / abs(a1_in)
            psum = r1 * r1 + t1 * t1 + r2 * r2 + t2 * t2
            psum_no_m2 = r1 * r1 + t1 * t1
            max_err = max(max_err, abs(psum - 1.0))
            max_err_no_m2 = max(max_err_no_m2, abs(psum_no_m2 - 1.0))
            s_rows[m] = (r1, t1, r2, t2, psum)
            pin_tot += y1 * (abs(a1_in) ** 2) * (1.0 - r1 * r1 - r2 * r2)
            pout_tot += y1 * (abs(a1_in) ** 2) * (t1 * t1 + t2 * t2)
        fin, fout = flux[tag]
        flux_ratio = fout / fin
        modal_ratio = pout_tot / pin_tot
        res[tag] = {
            "max_err": max_err,
            "max_err_no_m2": max_err_no_m2,
            "flux_err": abs(flux_ratio - modal_ratio),
            "modal_err": abs(modal_ratio - 1.0),
            "flux_ratio": flux_ratio,
            "modal_ratio": modal_ratio,
            "m13_m2": math.hypot(s_rows[13][2], s_rows[13][3]),
            "straight_s21_err": max(abs(s_rows[m][1] - 1.0) for m in range(8, 14)),
            "straight_s11_max": max(s_rows[m][0] for m in range(8, 14)),
            "s_rows": s_rows,
        }
    return res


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


def compare(results):
    absolute = relative = 0.0
    for (dl, fl), (dr, fr) in itertools.combinations(results, 2):
        for t in TAGS:
            for k in dl[t]:
                for x, y in ((dl[t][k].real, dr[t][k].real), (dl[t][k].imag, dr[t][k].imag)):
                    d = abs(x - y)
                    absolute = max(absolute, d)
                    relative = max(relative, d / max(abs(x), abs(y), 1e-9))
            for x, y in zip(fl[t], fr[t]):
                d = abs(x - y)
                absolute = max(absolute, d)
                relative = max(relative, d / max(abs(x), abs(y), 1e-9))
    return absolute, relative


if __name__ == "__main__":
    results = []
    worst = {}
    for target in ("native", "wasm-gc", "js"):
        print(target, flush=True)
        res = run(target)
        results.append(res)
        a = analyze(*res)
        for t in TAGS:
            for k in ("max_err", "flux_err", "modal_err", "straight_s21_err", "straight_s11_max", "m13_m2", "max_err_no_m2"):
                key = f"{t}_{k}"
                worst[key] = max(worst.get(key, 0.0), a[t][k])
        reject(
            "ignoring mode 2 on double bend m13",
            lambda: limit("bend_no_m2", a["bend"]["max_err_no_m2"], 0.025),
        )
    abs_d, rel_d = compare(results)
    print("--- worst across native / wasm-gc / js ---")
    for k in (
        "straight_straight_s21_err", "straight_straight_s11_max", "straight_max_err",
        "straight_flux_err", "bend_max_err", "bend_flux_err", "bend_m13_m2", "bend_max_err_no_m2",
        "post_max_err", "post_modal_err", "post_flux_err", "post_m13_m2",
    ):
        print(f"{k:26} {worst[k]:.9e}")
    print(f"{'absolute':26} {abs_d:.9e}")
    print(f"{'relative':26} {rel_d:.9e}")

    limit("straight_s21_err", worst["straight_straight_s21_err"], 0.015)
    limit("straight_s11_max", worst["straight_straight_s11_max"], 0.010)
    limit("straight_max_err", worst["straight_max_err"], 0.025)
    limit("bend_max_err", worst["bend_max_err"], 0.015)
    limit("post_max_err", worst["post_max_err"], 0.055)
    limit("post_modal_err", worst.get("post_modal_err", 0.0), 0.045)
    limit("straight_flux_err", worst.get("straight_flux_err", 0.0), 0.005)
    limit("bend_flux_err", worst["bend_flux_err"], 0.015)
    limit("absolute", abs_d, 1e-9)
    limit("relative", rel_d, 1e-7)
