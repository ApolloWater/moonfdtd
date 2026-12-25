"""Independent 3-target check for oblique dispersion-matched TFSF and 2D Mie RCS."""
import math
import subprocess as sp
from pathlib import Path

root = Path(__file__).resolve().parents[1]
flags = ["--release", "--frozen", "--deny-warn"]


def bessel_jy(max_m, x):
    """Exact Bessel J_m(x) and Neumann Y_m(x) via Miller downward + Neumann series."""
    M = max_m + max(40, int(2.0 * x) + 30)
    j = [0.0] * (M + 2)
    j[M] = 1.0
    for m in range(M, 0, -1):
        j[m - 1] = (2.0 * m / x) * j[m] - j[m + 1]
    norm = j[0] + 2.0 * sum(j[2 * k] for k in range(1, M // 2 + 1))
    J = [v / norm for v in j[:max_m + 1]]
    gamma = 0.577215664901532860606512090082402431
    c = math.log(0.5 * x) + gamma
    s_y0 = sum(((-1.0) ** k) * (j[2 * k] / norm) / k for k in range(1, M // 2 + 1))
    Y0 = (2.0 / math.pi) * (c * J[0] - 2.0 * s_y0)
    s_y1 = sum(
        ((-1.0) ** k) * (2.0 * k + 1.0) / (k * (k + 1.0)) * (j[2 * k + 1] / norm)
        for k in range(1, (M - 1) // 2)
    )
    Y1 = (2.0 / math.pi) * ((c - 1.0) * J[1] - J[0] / x - s_y1)
    Y = [0.0] * (max_m + 1)
    Y[0] = Y0
    if max_m >= 1:
        Y[1] = Y1
    for m in range(1, max_m):
        Y[m + 1] = (2.0 * m / x) * Y[m] - Y[m - 1]
    # Wronskian self-check: J_{m+1} Y_m - J_m Y_{m+1} = 2 / (pi * x)
    w_err = max(
        abs((J[m + 1] * Y[m] - J[m] * Y[m + 1]) - 2.0 / (math.pi * x))
        for m in range(min(max_m, 16))
    )
    assert w_err < 1e-12, f"Bessel Wronskian error {w_err:.3e} at x={x}"
    return J, Y


def mie_sqrt_rcs(lam, radius, n_index, theta_inc_deg, mode, pec):
    """Exact sqrt(sigma_2D(phi) / lambda) at 72 angles (0, 5, ..., 355 deg)."""
    k0 = 2.0 * math.pi / lam
    x = k0 * radius
    M = int(x) + 18
    J0, Y0 = bessel_jy(M + 1, x)
    H0 = [complex(J0[m], Y0[m]) for m in range(M + 2)]

    def dZ(Z, m):
        return -Z[1] if m == 0 else 0.5 * (Z[m - 1] - Z[m + 1])

    if not pec:
        J1, _ = bessel_jy(M + 1, k0 * n_index * radius)
    coeffs = []
    for m in range(M + 1):
        if pec:
            am = (-J0[m] / H0[m]) if mode == "tmz" else (-dZ(J0, m) / dZ(H0, m))
        else:
            eta = n_index if mode == "tmz" else (1.0 / n_index)
            num = eta * J0[m] * dZ(J1, m) - dZ(J0, m) * J1[m]
            den = eta * H0[m] * dZ(J1, m) - dZ(H0, m) * J1[m]
            am = -num / den
        coeffs.append(am)
    theta_inc = math.radians(theta_inc_deg)
    scale = math.sqrt(2.0 / math.pi)
    out = []
    for i in range(72):
        dphi = math.radians(i * 5) - theta_inc
        s = coeffs[0]
        for m in range(1, M + 1):
            s += 2.0 * coeffs[m] * math.cos(m * dphi)
        out.append(scale * abs(s))
    return out


def rel_l2_and_max(got, ref):
    num = sum((a - b) ** 2 for a, b in zip(got, ref))
    den = sum(b ** 2 for b in ref)
    peak = max(ref)
    return math.sqrt(num / den), max(abs(a - b) for a, b in zip(got, ref)) / peak


def run_target(target):
    sp.run(["moon", "build", "verification/oblique", "--target", target, *flags],
           cwd=root, check=True, stdout=sp.DEVNULL)
    runner, ext = {
        "native": ([], "exe"),
        "wasm-gc": (["moonrun"], "wasm"),
        "js": (["node"], "js"),
    }[target]
    exe = root / "_build" / target / "release/build/verification/oblique" / ("oblique." + ext)
    text = sp.check_output(runner + [str(exe)], cwd=root, text=True)
    iso = {}
    bad_iso = None
    mie = {}
    nums = []
    for line in text.strip().splitlines():
        parts = line.split()
        if parts[0] == "iso":
            key = (parts[1], float(parts[2]))
            iso[key] = float(parts[5])
            nums.extend(float(v) for v in parts[3:])
        elif parts[0] == "bad_iso":
            bad_iso = float(parts[5])
            nums.append(bad_iso)
        elif parts[0] == "mie":
            vals = [float(v) for v in parts[2:]]
            assert len(vals) == 72
            mie[parts[1]] = vals
            nums.extend(vals)
    return iso, bad_iso, mie, nums


# Case specs matching verification/oblique/main.mbt
CASES = {
    "diel_tmz": (24.0, 14.0, 1.6, 30.0, "tmz", False, 0.045),
    "diel_tez": (24.0, 14.0, 1.6, 30.0, "tez", False, 0.025),
    "pec_tmz":  (24.0, 12.0, 1.0, -37.0, "tmz", True, 0.040),
    "pec_tez":  (24.0, 12.0, 1.0, -37.0, "tez", True, 0.075),
}

results = {}
for target in ["native", "wasm-gc", "js"]:
    print(target, flush=True)
    iso, bad_iso, mie, nums = run_target(target)
    results[target] = (iso, bad_iso, mie, nums)
    for (mode, deg), rat in iso.items():
        lim = 1e-12 if abs(deg - 45.0) < 1e-9 else 1e-3
        assert rat < lim, f"{target} iso {mode} {deg}: {rat:.3e} >= {lim:.1e}"
    # Negative mutation 1: obstacle crossing TFSF boundary must break isolation
    assert bad_iso > 0.05, f"expected bad_iso > 0.05, got {bad_iso:.3e}"
    print(f"blocked obstacle crossing TFSF | bad_iso: {bad_iso:.6e} exceeds 1.000e-03")
    # Compare all 4 Mie cases
    for name, (lam, rad, n, deg, mode, pec, tol) in CASES.items():
        ref = mie_sqrt_rcs(lam, rad, n, deg, mode, pec)
        l2, mx = rel_l2_and_max(mie[name], ref)
        assert l2 < tol, f"{target} {name}: L2={l2:.6e} >= {tol}"
    # Negative mutation 2: wrong polarization (TMz FDTD vs TEz Mie)
    wrong_pol, _ = rel_l2_and_max(mie["diel_tmz"], mie_sqrt_rcs(24.0, 14.0, 1.6, 30.0, "tez", False))
    assert wrong_pol > 0.2, f"expected wrong polarization > 0.2, got {wrong_pol:.3e}"
    print(f"blocked TMz vs TEz Mie mismatch | l2: {wrong_pol:.6e} exceeds 4.500e-02")
    # Negative mutation 3: wrong incident angle (+15 deg)
    wrong_ang, _ = rel_l2_and_max(mie["pec_tmz"], mie_sqrt_rcs(24.0, 12.0, 1.0, -22.0, "tmz", True))
    assert wrong_ang > 0.2, f"expected wrong angle > 0.2, got {wrong_ang:.3e}"
    print(f"blocked +15 deg angle mismatch | l2: {wrong_ang:.6e} exceeds 4.000e-02")

print("--- worst across native / wasm-gc / js ---")
iso_45 = max(results[t][0][("tmz", 45.0)] for t in results)
iso_45_te = max(results[t][0][("tez", 45.0)] for t in results)
iso_non45 = max(
    v for t in results for (m, d), v in results[t][0].items() if abs(d - 45.0) > 1e-9
)
print(f"{'iso_45_tmz':18s} {iso_45:.9e}")
print(f"{'iso_45_tez':18s} {iso_45_te:.9e}")
print(f"{'iso_max_other':18s} {iso_non45:.9e}")
print(f"{'bad_iso':18s} {max(results[t][1] for t in results):.9e}")

for name, (lam, rad, n, deg, mode, pec, tol) in CASES.items():
    ref = mie_sqrt_rcs(lam, rad, n, deg, mode, pec)
    wl2 = max(rel_l2_and_max(results[t][2][name], ref)[0] for t in results)
    wmx = max(rel_l2_and_max(results[t][2][name], ref)[1] for t in results)
    print(f"{name + '_l2':18s} {wl2:.9e}")
    print(f"{name + '_max':18s} {wmx:.9e}")

targets = list(results.keys())
max_abs = 0.0
max_rel = 0.0
for i in range(len(targets)):
    for j in range(i + 1, len(targets)):
        a = results[targets[i]][3]
        b = results[targets[j]][3]
        for x, y in zip(a, b):
            d = abs(x - y)
            max_abs = max(max_abs, d)
            max_rel = max(max_rel, d / max(abs(x), abs(y), 1e-9))
print(f"{'absolute':18s} {max_abs:.9e}")
print(f"{'relative':18s} {max_rel:.9e}")
assert max_abs <= 1e-9, f"3-target abs drift {max_abs:.3e}"
assert max_rel <= 1e-7, f"3-target rel drift {max_rel:.3e}"
