"""Checks the assembly against a direct all-pairs port of the original compute.glsl, then times it."""
import ctypes as C, numpy as np, os, sys, time
root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
L = C.CDLL(os.environ.get("SIM_LIB") or os.path.join(root, "build", "sim.dll"))
MAXN = 65536
g = lambda n, t, k: np.ctypeslib.as_array((t * k).in_dll(L, n))
W, H = 1920, 1080
C.c_uint64.in_dll(L, "rng_state").value = int(sys.argv[1]) if len(sys.argv) > 1 else 12345
for name, original in (("c_lim", 60), ("c_soft", 1)):       # the original's on/off density limit
    C.c_float.in_dll(L, name).value = original
L.sim_init(W, H)
n = C.c_int.in_dll(L, "npart").value
px, py, vx, vy = (g(k, C.c_float, MAXN)[:n] for k in ("px", "py", "vx", "vy"))
ty = g("ty", C.c_int, MAXN)[:n]; cr = g("cr", C.c_float, MAXN)[:n]
ty[:] = (ty & 0xffff) | np.arange(n) << 16      # the sim ignores the top bits: use them to track particles
rules = g("rules", C.c_float, 64)

def reference(x, y, u, v, t, A):
    R, rep, lim, dt = 60., 20., 60., 0.0833333333
    S = np.array([W, H], float); P = np.stack([x, y], 1).astype(float); V = np.stack([u, v], 1).astype(float)
    F = np.zeros_like(P); D = np.zeros(n); att = A.reshape(8, 8) / -50.0
    xf, yf = x.astype(np.float32), y.astype(np.float32)
    for i in range(0, n, 128):
        # every pair is distance-checked; only those in range (plus slack) get the full float64 math
        dx = xf[i:i+128, None] - xf; dx -= np.rint(dx / W) * W
        dy = yf[i:i+128, None] - yf; dy -= np.rint(dy / H) * H
        I, J = np.nonzero(dx * dx + dy * dy <= 3610); k = len(xf[i:i+128])
        d = P[i + I] - P[J]; d -= np.round(d / S) * S
        r = np.sqrt((d ** 2).sum(1)); m = (r <= R) & (r > 0); I, J, d, r = I[m], J[m], d[m], r[m]
        ti, tj = t[i + I], t[J]
        dens = np.bincount(I, (1 - r / R) * np.where(ti == tj, 1, .5), k)
        D[i:i+128] = dens
        a = att[ti, tj]; fac = 1 - np.minimum(np.maximum(0, dens - lim), 1.005)
        a = np.where(a > 0, a * fac[I], a)
        f = np.where(r < rep, (r / rep - 1) * 2, a * (1 - np.abs(r - 40) / 20)) * -50 / r
        F[i:i+128] = np.stack([np.bincount(I, d[:, 0] * f, k), np.bincount(I, d[:, 1] * f, k)], 1)
    L2 = np.sqrt((F ** 2).sum(1)); F *= np.where(L2 > 100, 100 / np.maximum(L2, 1e-9), 1)[:, None]
    V = (V + F * dt) * .85; P = np.mod(P + V * dt + S, S)
    return P, V, D

bad = 0
for warm in (0, 1, 60, 600):
    for _ in range(warm): L.sim_step()
    x, y, u, v, t = (a.copy() for a in (px, py, vx, vy, ty))
    P, V, D = reference(x, y, u, v, t & 7, rules.copy())
    L.sim_step()
    idx = lambda a: (a >> 16) & 0xffff          # each step re-sorts the arrays
    back = np.empty(n, int); back[idx(t)] = np.arange(n); o = back[idx(ty)]
    assert (np.sort(o) == np.arange(n)).all()
    e = np.abs(np.stack([px, py], 1) - P[o]); e = np.minimum(e, [W, H] - e).max(1)
    # 1/d comes from vrsqrtps (error 3e-4). Particles right at the density limit amplify that the most.
    ok = np.median(e) < 1e-3 and e.max() < 0.1 and np.abs(cr - D[o]).max() < 0.05; bad += not ok
    print(f"after {warm:4d} more steps: {n} particles, error median {np.median(e):.1e} px, worst {e.max():.1e} px  {'ok' if ok else 'FAIL'}")

buf = np.zeros((n + 8, 4), np.float32)
L.sim_export.argtypes = [C.c_void_p, C.c_float]
ts = []; tr = []
for _ in range(150):
    a = time.perf_counter(); L.sim_step(); b = time.perf_counter(); L.sim_export(buf.ctypes.data, 0); c = time.perf_counter()
    ts.append(b - a); tr.append(c - b)
print(f"sim {np.median(ts)*1e3:.2f} ms, export {np.median(tr)*1e3:.2f} ms per frame")
assert np.isfinite(px).all() and px.min() >= 0 and px.max() <= W
assert (buf[:n, 0] == px).all() and (buf[:n, 1] == py).all() and (buf[:n, 2] == cr).all()
assert (buf[:n, 3].view(np.int32) == (ty & 0x3ff)).all()
L.sim_export(buf.ctypes.data, 0.5)          # halfway between two steps
assert np.allclose(buf[:n, 0], px - vx * 0.0833333333 / 2, atol=1e-3) and np.allclose(buf[:n, 1], py - vy * 0.0833333333 / 2, atol=1e-3)
sys.exit(bad)
