"""Rule drift stays in range and keeps moving."""
import ctypes as C, numpy as np, os, sys
L = C.CDLL(os.environ.get("SIM_LIB") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "build", "sim.dll"))
a = lambda k, t, m: np.ctypeslib.as_array((t * m).in_dll(L, k))
W, H = 1920, 1080; f = C.c_float; bad = 0
L.sim_init(W, H); n = C.c_int.in_dll(L, "npart").value
px, py, vx, vy, ty, rules, target = a("px", f, n), a("py", f, n), a("vx", f, n), a("vy", f, n), a("ty", C.c_int, n), a("rules", f, 64), a("target", f, 64)

start = target.copy(); seen = []
for i in range(30 * 60 * 60):                       # an hour of drift
    L.sim_walk()
    if i == 1800: minute = np.sqrt(np.mean((target - start) ** 2)) / 50
    if i % 300 == 0: seen.append(target.copy())
seen = np.array(seen) / 50; ok = abs(seen).max() <= 1.0001 and 0.5 < seen.std() < 0.65; bad += not ok
print(f"drift: {minute:.2f} typical change after 1 min; over 1 h range {seen.min():.2f}..{seen.max():.2f}, spread {seen.std():.2f} (uniform = 0.58)  {'ok' if ok else 'FAIL'}")

sys.exit(bad)
