"""settings.ini: the shipped file matches the built-in values, nonsense is harmless, kept rules come back, extremes run."""
import ctypes as C, numpy as np, os, struct, sys, tempfile
root = os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."); L = C.CDLL(os.path.join(root, "build", "sim.dll"))
f = C.c_float; a = lambda k, t, m: np.ctypeslib.as_array((t * m).in_dll(L, k)); path = lambda p: C.c_wchar_p(os.path.abspath(p))
start, end = (C.addressof(C.c_char.in_dll(L, k)) for k in ("settable", "settable_end"))
table = []
for p in range(start, end, 40):
    sec, key, dst, lo, hi, scale, whole = struct.unpack("<QQQfffi", C.string_at(p, 40)); table.append((C.wstring_at(sec), C.wstring_at(key), dst, lo, hi, scale, whole))
value = lambda e: (C.c_int if e[6] else f).from_address(e[2]).value
tmp = os.path.join(tempfile.mkdtemp(), "settings.ini")
def load(text): open(tmp, "w").write(text); L.settings_load(path(tmp))
built_in = [value(e) for e in table]; rgb = a("screencb", f, 48)
L.settings_load(path(tmp)); assert [value(e) for e in table] == built_in; rules0 = a("custom", f, 64).copy(); assert np.abs(rules0).min() > 0; colors = rgb[12:].copy(); assert colors.any()     # no file at all
L.settings_load(path(os.path.join(root, "src", "settings.ini")))
for e, b in zip(table, built_in): assert abs(value(e) - b) <= abs(b) * 1e-6, (e[1], value(e), b)
assert np.array_equal(rgb[12:], colors); shipped = open(os.path.join(root, "src", "settings.ini")).read()
for e in table: assert f"\n{e[1]} = " in shipped, e[1]
keys = []; sec = ""                                                                    # every line is a comment or a known, unique key
for line in filter(None, shipped.split("\n")):
    if line[0] == "[": sec = line[1:-1]
    elif line[0] != ";": keys.append((sec, line.split("=")[0].strip()))
assert len(set(keys)) == len(keys) == len(table) + 8 + 9, keys
assert np.allclose(a("custom", f, 64), rules0, atol=1e-4)
print(f"{len(table)} settings: shipped file = built-in values  ok")

for junk in ("abc", "", "-", ".", "1e999", "99999999999999999999999", "-99999999999999999999999.5", "0.00000000000000000000001", "--5", "NaN", "5 ; note"):
    load("\n".join(f"[{s}]\n" + "\n".join(f"{e[1]} = {junk}" for e in table if e[0] == s) for s in dict.fromkeys(e[0] for e in table)) + f"\n[custom rules]\n1 = {junk} {junk}\n9 = 1\n[colors]\n1 = {junk}\nbackground = zzzzzz\n")
    for e in table:
        v = value(e) / e[5]; lo, hi = e[3], e[4]
        assert np.isfinite(v) and (lo - 1e-3 <= v <= hi * 1.001 + 1e-3), (junk, e[1], v)
    if junk == "5 ; note": assert value(table[1]) == 5
print("nonsense values: always within limits  ok")

L.settings_load(path(os.path.join(root, "src", "settings.ini"))); L.sim_init(1920, 1080); rules, custom = a("rules", f, 64), a("custom", f, 64)
for _ in range(50): L.sim_step()
open(tmp, "w").write(shipped); L.settings_write_rules(path(tmp), rules.ctypes.data_as(C.c_void_p)); now = rules.reshape(8, 8)[:6, :6].copy(); custom[:] = 0; L.settings_load(path(tmp))
assert np.abs(custom.reshape(8, 8)[:6, :6] - now).max() <= 0.26 and "web color codes" in open(tmp).read()
C.c_int.in_dll(L, "use_custom").value = 1
for _ in range(400): L.sim_step()
assert np.allclose(rules, custom, atol=1e-2); C.c_int.in_dll(L, "use_custom").value = 0
print("kept rules: written, read back, and used; comments survive  ok")

for name, text in {"fast and icy": "[physics]\nspeed=3\nglide=.99\nforce=5", "long reach": "[physics]\nreach=150\npersonal space=100\n[particles]\ncount=3000\nspecies=8",
                   "odd reach": "[physics]\nreach=97.3", "tiny": "[particles]\ncount=1\nspecies=1\n[physics]\nreach=20\npersonal space=90", "many": "[particles]\ncount=30000"}.items():
    load(text); L.sim_init(1920, 1080); n = C.c_int.in_dll(L, "npart").value; px, py = a("px", f, n), a("py", f, n)
    a("mouse_pos", f, 2)[:] = 960, 540; a("mouse_par", f, 4)[:] = 420, 5000, 2000, 200; C.c_int.in_dll(L, "mouse_on").value = 1
    for _ in range(80):
        L.sim_step(); L.sim_mark_tiles(); assert np.isfinite(px).all() and np.isfinite(py).all() and px.min() >= 0 and px.max() < 1920 and py.min() >= 0 and py.max() < 1080, name
    print(f"{name}: {n} particles stay on screen  ok")

other = tmp + "2"; same = lambda a, b: (open(tmp, "w").write(a), open(other, "w").write(b), L.settings_same(path(tmp), path(other)))[2]
assert same(shipped, shipped) and same(shipped, "") and same("", shipped) and same(shipped, shipped.replace("size = 1\n", "size = 1.00 ; x\n").replace("21D6FF", "#21d6ff"))
for e in table:
    line = next(l for l in shipped.split("\n") if l.startswith(e[1] + " = ")); v = float(line.split("=")[1])
    assert not same(shipped, shipped.replace("\n" + line, f"\n{e[1]} = {v + (.005 if e[5] != 3600 else .25)}")), e[1]
for i in range(1, 9):
    for start, end in (("[custom rules]", "[mouse]"), ("[colors]", None)):
        a0 = shipped.index(start); part = shipped[a0:shipped.index(end) if end else None]; line = next(l for l in part.split("\n") if l.startswith(f"{i} = "))
        new = line[:-4] + ("0.07" if end else "1234"); assert not same(shipped, shipped[:a0] + part.replace(line, new) + shipped[a0 + len(part):]), (start, i)
assert not same(shipped, shipped.replace("090C1A", "090C1B")); print("same or not: spots every single setting, rule and color; spelling doesn't matter  ok")
