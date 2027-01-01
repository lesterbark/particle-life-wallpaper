"""The tiles marked for redrawing must cover every bead and every visible bit of body, now and until its tail is gone."""
import ctypes as C, numpy as np, os, sys
L = C.CDLL(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "build", "sim.dll"))
f = C.c_float; a = lambda k, t, m: np.ctypeslib.as_array((t * m).in_dll(L, k)); bad = 0
smooth = lambda lo, hi, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - lo) / (hi - lo), 0, 1))
for W, H, seed in ((1920, 1080, 3), (1366, 768, 5)):
    C.c_uint64.in_dll(L, "rng_state").value = seed * 7919; L.sim_new_rules(); L.sim_init(W, H); L.sim_snap_rules()
    n = C.c_int.in_dll(L, "npart").value; px, py, vx, vy, cr = (a(k, f, n) for k in ("px", "py", "vx", "vy", "cr"))
    FW, FH = (W + 7) // 8, (H + 7) // 8; tw, th = (C.c_int.in_dll(L, k).value for k in ("tilew", "tileh"))
    out = np.zeros(((tw // 2 + 1) * th + 1, 4), np.float32); area = []; missed = [0, 0]; history = []; field = np.zeros((FH, FW))
    def splat():                # same as vs_blob / ps_blob, without the colours
        F = np.zeros((FH, FW)); w = 1 + 5 * smooth(.8, 1.8, cr) * (1 - smooth(6, 20, cr)); i, j = np.floor(px / 8).astype(int), np.floor(py / 8).astype(int)
        for dy in range(-3, 4):
            for dx in range(-3, 4):
                I, J = i + dx, j + dy; k = (I >= 0) & (I < FW) & (J >= 0) & (J < FH)
                np.add.at(F, (J[k], I[k]), (w * np.maximum(0, 1 - (((I + .5) * 8 - px) ** 2 + ((J + .5) * 8 - py) ** 2) / 324) ** 2)[k])
        return F
    for _ in range(300): L.sim_step()
    C.c_int.in_dll(L, "mouse_on").value = 1; a("mouse_pos", f, 2)[:] = (W / 2, H / 2)
    for step in range(70):      # a burst flings them as fast as they ever go, then the cursor just hovers
        a("mouse_par", f, 4)[:] = (420, 900, 0, 0) if step < 14 else (170, 230, 0, 24)
        L.sim_step(); L.sim_mark_tiles(); k = L.sim_list_tiles(out.ctypes.data_as(C.c_void_p)); assert k < len(out)
        drawn = np.zeros((th, tw), bool)
        for x0, y0, x1, y1 in (out[:k] / 32).astype(int): drawn[y0:y1, x0:x1] = True
        area.append(drawn.mean()); new = splat()
        for back in (.5, 0):
            field = field * .6 + new * .4; need = np.zeros((th, tw), bool)
            x, y = px - vx * .0833333 * back, py - vy * .0833333 * back
            for ox in (-3.1, 3.1):
                for oy in (-3.1, 3.1):
                    k = (x + ox >= 0) & (x + ox < W) & (y + oy >= 0) & (y + oy < H); need[((y + oy)[k] // 32).astype(int), ((x + ox)[k] // 32).astype(int)] = True
            # what ps_scene adds to the background at texel corners, in 1/255: only count what could show
            J, I = np.nonzero(.06 * np.clip((field - .15) / 3.4, 0, 1) ** 2 * 255 > 1); body = np.zeros((th, tw), bool); body[J // 4, I // 4] = True
            if step > 12:
                for q in [need | body] + history[-2:]: missed[0] += int((q & ~drawn).sum())
            history.append(need | body)
    C.c_int.in_dll(L, "mouse_on").value = 0
    bad += missed[0] > 0; print(f"{W}x{H}: redraws {np.mean(area) * 100:.0f}% of the screen, tiles missed {missed[0]}  {'FAIL' if missed[0] else 'ok'}")
sys.exit(bad)
