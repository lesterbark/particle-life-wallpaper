"""Hover, pull and burst, over several universes and spots."""
import ctypes as C, numpy as np, os, sys
L = C.CDLL(os.environ.get("SIM_LIB") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "build", "sim.dll"))
W, H = 1920, 1080
a = lambda k, t, m: np.ctypeslib.as_array((t * m).in_dll(L, k))
f = C.c_float; on = C.c_int.in_dll(L, "mouse_on")
pos, par = a("mouse_pos", f, 2), a("mouse_par", f, 4)
L.sim_init(W, H); n = C.c_int.in_dll(L, "npart").value
px, py = a("px", f, n), a("py", f, n)
def near(R): return int((np.hypot(px - pos[0], py - pos[1]) < R).sum())
def go(p, steps):
    on.value = 1; par[:] = p
    for _ in range(steps): L.sim_step()
    on.value = 0
    assert np.isfinite(px).all() and np.isfinite(py).all() and px.min() >= 0 and px.max() <= W and py.min() >= 0 and py.max() <= H
bad = 0
tot = np.zeros(5, int)
for seed in range(1, 6):
    C.c_uint64.in_dll(L, "rng_state").value = seed * 104729
    L.sim_new_rules(); L.sim_init(W, H); L.sim_snap_rules()
    for _ in range(200): L.sim_step()
    pos[:] = 960, 540
    b = near(100); go((170, 170, 0, 14), 120); h = near(100)
    b2 = near(200); go((420, -230, 150, 6), 120); p = near(200)
    go((420, 900, 0, 0), 9)
    for _ in range(10): L.sim_step()
    tot += b, h, b2, p, near(200)
ok = tot[1] < tot[0] / 2 and tot[3] > 2 * tot[2] and tot[4] < tot[3] / 10; bad += not ok
print(f"hover {tot[0]} -> {tot[1]}   pull {tot[2]} -> {tot[3]}   burst -> {tot[4]}  {'ok' if ok else 'FAIL'}")
sys.exit(bad)
