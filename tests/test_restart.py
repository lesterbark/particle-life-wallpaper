"""Restart particles: everyone somewhere random and standing still, same rules, same number."""
import ctypes as C, numpy as np, os
L = C.CDLL(os.environ.get("SIM_LIB") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "build", "sim.dll")); f = C.c_float
L.sim_new_rules(); L.sim_init(1920, 1080); a = lambda k, n: np.ctypeslib.as_array((f * n).in_dll(L, k)); n = C.c_int.in_dll(L, "npart").value
for _ in range(300): L.sim_step()
px, py, vx, vy, rules, target = a("px", n), a("py", n), a("vx", n), a("vy", n), a("rules", 64), a("target", 64)
spread = lambda: np.histogram2d(px, py, 16, [[0, 1920], [0, 1080]])[0].std() / (n / 256)
before, r, t, old = spread(), rules.copy(), target.copy(), px.copy()
L.sim_scatter(); after = spread()
assert C.c_int.in_dll(L, "npart").value == n and np.array_equal(rules, r) and np.array_equal(target, t)
assert not vx.any() and not vy.any() and (px != old).mean() > .99 and px.min() >= 0 and px.max() < 1920 and py.min() >= 0 and py.max() < 1080
assert after < .25 < before, (before, after)
for _ in range(300): L.sim_step()
assert np.array_equal(rules, r) and spread() > .25
print(f"restart: unevenness {before:.2f} -> {after:.2f} -> {spread():.2f} after 300 steps, rules unchanged  ok")
