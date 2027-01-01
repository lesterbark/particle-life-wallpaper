"""Particles exactly on edges and corners of the screen and of grid cells must not crash or escape."""
import ctypes as C, numpy as np, os
L = C.CDLL(os.environ.get("SIM_LIB") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "build", "sim.dll"))
f = C.c_float; a = lambda k, t, m: np.ctypeslib.as_array((t * m).in_dll(L, k))
for W, H in ((1920, 1080), (1366, 768), (2560, 1440), (3840, 2160), (1080, 1920)):
    L.sim_init(W, H); n = C.c_int.in_dll(L, "npart").value; px, py = a("px", f, n), a("py", f, n); rng = np.random.default_rng(W)
    below = lambda v: np.nextafter(np.float32(v), np.float32(0))
    X = np.array([0, 1e-30, 1e-6, 10, 20, below(10), 60, W - 60, W - 20, W - 10, below(W)], np.float32)
    Y = np.array([0, 1e-30, 1e-6, 20, 30, below(30), 60, H - 60, H - 30, H - 20, below(H)], np.float32)
    for step in range(200):
        i = rng.choice(n, 600, False); k = i[:300]; px[k] = rng.choice(X, 300); k = i[150:450]; py[k] = rng.choice(Y, 300)
        L.sim_step()
        assert np.isfinite(px).all() and np.isfinite(py).all() and px.min() >= 0 and px.max() < W and py.min() >= 0 and py.max() < H
    print(f"{W}x{H}: ok")
