#include "sim.h"
#include <math.h>
#include <string.h>
#define MAXN 65536
#define MAXCELLS 131072
#define ROWS 2                  // neighbour rows each side
#define CELL_W 10
#define CELL_H 30
#define PX_PER_PARTICLE 164
#define MORPH 0.03f
#define MAXSTEP 24.0f           // px, the fastest anything moves in one step

API int s_count = 0, s_types = 6, use_custom = 0, npart = 0, mouse_on = 0;
API float s_radius = 60, s_rep = 20, s_attr = 1, s_damp = 0.85f, s_dt = 0.0833333333f;
API float c_lim = 50, c_soft = 0.05f, c_mutual = 1.25f, c_chase = 1, c_self0 = -28, c_self1 = 0.4f, c_walk = 0.74f;
API uint64_t rng_state = 0x9E3779B97F4A7C15ull;
API float mouse_pos[2], mouse_vel[2], mouse_par[4] = {170, 230, 0, 24};
API float px[MAXN + 16], py[MAXN + 16], vx[MAXN + 16], vy[MAXN + 16], cr[MAXN + 16];
API int ty[MAXN + 16];
API float rules[64], target[64];
static float goal[64], custom[64];
static float sx[MAXN + 16], sy[MAXN + 16], su[MAXN], sv[MAXN];
static int st[MAXN], cellof[MAXN], cstart[MAXCELLS + 2], cursor[MAXCELLS + 2];
static float pull[8][MAXN + 16], weight[8][MAXN + 16];    // for each species: what it feels about sorted particle j, and how much j crowds it
static int ncx, ncy, have_rules;
static float W, H, rep, cellsx, cellsy, cellh;

API float *sim_goal(void) { return goal; }
API float *sim_custom(void) { return custom; }
static float minf(float a, float b) { return a < b ? a : b; }
static float maxf(float a, float b) { return a > b ? a : b; }
static uint32_t rng(void) {
    uint64_t x = rng_state; x ^= x << 13; x ^= x >> 7; x ^= x << 17; rng_state = x; return (uint32_t)(x >> 32);
}
static float rngf(void) { return (float)(rng() >> 8) * 5.9604644775390625e-8f; }

API void sim_new_rules(void) { for (int i = 0; i < 64; i++) target[i] = (rngf() * 2 - 1) * -50; }
API void sim_walk(void) {
    for (int i = 0; i < 64; i++) {
        float t = target[i] + (rngf() * 2 - 1) * c_walk;
        t = minf(t, 100 - t); target[i] = maxf(t, -100 - t);      // bounce off the limits
    }
}
API void sim_shape_rules(void) {
    if (use_custom) { memcpy(goal, custom, sizeof goal); return; }
    for (int a = 0; a < 8; a++) for (int b = 0; b < 8; b++) {
        float t = target[a * 8 + b], u = target[b * 8 + a];
        float g = a == b ? c_self0 + t * c_self1 : ((t + u) * c_mutual + (t - u) * c_chase) * 0.5f;
        goal[a * 8 + b] = maxf(minf(g, 50), -50);
    }
}
API void sim_snap_rules(void) { sim_shape_rules(); memcpy(rules, goal, sizeof rules); }

API void sim_apply(void) {
    if (W < 1) return;
    rep = minf(s_rep, s_radius - 5);                              // the core has to end before the reach does
    ncx = (int)W / CELL_W;
    int h = ((int)ceilf(s_radius) + ROWS - 1) / ROWS; if (h < CELL_H) h = CELL_H;
    ncy = (int)H / h;
    cellsx = (float)ncx / W; cellsy = (float)ncy / H; cellh = H / (float)ncy;
}
API void sim_scatter(void) {
    for (int i = 0; i < npart; i++) {
        px[i] = minf(rngf() * W, W - 0.01f); py[i] = minf(rngf() * H, H - 0.01f); vx[i] = vy[i] = 0;
        int kind = (int)(((uint64_t)rng() * (uint32_t)s_types) >> 32);
        uint32_t r = rng(), a = r >> 30, b = (r >> 28) & 3;       // size: smaller of two rolls, so big dots are rare
        ty[i] = kind | (int)(a < b ? a : b) << 8;
    }
}
API void sim_init(int w, int h) {
    W = (float)w; H = (float)h; sim_apply();
    int n = s_count ? s_count : w * h / PX_PER_PARTICLE;
    npart = n < 16 ? 16 : n > MAXN ? MAXN : n;
    sim_scatter();
    if (!have_rules) { have_rules = 1; sim_new_rules(); sim_snap_rules(); }
}
API void sim_mouse(int on, float x, float y, float u, float v, const float *par) {
    mouse_on = on; mouse_pos[0] = x; mouse_pos[1] = y; mouse_vel[0] = u; mouse_vel[1] = v; memcpy(mouse_par, par, sizeof mouse_par);
}

// Several floats at once: 4 on Apple chips, 8 on PCs (only used to test this file there).
#if defined(__ARM_NEON)
#include <arm_neon.h>
#define N 4
typedef float32x4_t V;
#define LOAD vld1q_f32
#define ALL vdupq_n_f32
#define ADD vaddq_f32
#define SUB vsubq_f32
#define MUL vmulq_f32
#define MAX vmaxq_f32
#define MIN vminq_f32
#define SUM vaddvq_f32
static inline V MADD(V a, V b, V c) { return vfmaq_f32(c, a, b); }      // c + a * b
static inline V MSUB(V a, V b, V c) { return vfmsq_f32(c, a, b); }      // c - a * b
static inline V MASK(V a, const int *m) { return vreinterpretq_f32_u32(vandq_u32(vreinterpretq_u32_f32(a), vld1q_u32((const uint32_t *)m))); }
static inline V RSQRT(V a) { V e = vrsqrteq_f32(a); return vmulq_f32(e, vrsqrtsq_f32(vmulq_f32(a, e), e)); }
#else
#include <immintrin.h>
#define N 8
typedef __m256 V;
#define LOAD _mm256_loadu_ps
#define ALL _mm256_set1_ps
#define ADD _mm256_add_ps
#define SUB _mm256_sub_ps
#define MUL _mm256_mul_ps
#define MAX _mm256_max_ps
#define MIN _mm256_min_ps
static inline float SUM(V a) { float f[8]; _mm256_storeu_ps(f, a); return f[0] + f[1] + f[2] + f[3] + f[4] + f[5] + f[6] + f[7]; }
static inline V MADD(V a, V b, V c) { return _mm256_fmadd_ps(a, b, c); }
static inline V MSUB(V a, V b, V c) { return _mm256_fnmadd_ps(a, b, c); }
static inline V MASK(V a, const int *m) { return _mm256_and_ps(a, _mm256_loadu_ps((const float *)m)); }
static inline V RSQRT(V a) { V e = _mm256_rsqrt_ps(a); return MUL(e, SUB(ALL(1.5f), MUL(MUL(a, ALL(0.5f)), MUL(e, e)))); }
#endif
static const int tail[16] = {-1, -1, -1, -1, -1, -1, -1, -1};      // from tail + 8 - k: k ones, then zeros

typedef struct { V fx, fy, ax, ay, crowd; } Sum;     // the whole force, the attracting part of it, and the crowding
// What a particle at x, y gets from N sorted particles at j. The same as the force curve of the original:
// a repelling core of 100 * (1/r - 1/rep), then a triangle between the core and the reach, scaled by the rule.
#define PAIRS(dx, dy, near_) { \
        V r2 = MADD(dx, dx, MADD(dy, dy, c->tiny)), ir = RSQRT(r2), r = MUL(r2, ir), near = MAX(MSUB(r, c->invR, c->one), zero); \
        V f = MUL(LOAD(A + j), MUL(MAX(MIN(SUB(r, c->rep), SUB(c->R, r)), zero), ir)), toward = MIN(f, zero); \
        f = MADD(MAX(SUB(ir, c->invrep), zero), c->hundred, f); \
        crowd = MADD(near_, LOAD(Wt + j), crowd); \
        fx = MADD(dx, f, fx); fy = MADD(dy, f, fy); \
        ax = MADD(dx, toward, ax); ay = MADD(dy, toward, ay); }
typedef struct { V tiny, one, hundred, R, rep, invR, invrep; } Const;
static inline Sum scan(Sum o, const Const *c, float x, float y, int j, int e, const float *A, const float *Wt) {
    const V zero = ALL(0), X = ALL(x), Y = ALL(y);
    V fx = o.fx, fy = o.fy, ax = o.ax, ay = o.ay, crowd = o.crowd;
    for (; j + N <= e; j += N) { V dx = SUB(X, LOAD(sx + j)), dy = SUB(Y, LOAD(sy + j)); PAIRS(dx, dy, near) }
    if (j < e) {
        const int *m = tail + 8 - (e - j);
        V dx = MASK(SUB(X, LOAD(sx + j)), m), dy = MASK(SUB(Y, LOAD(sy + j)), m); PAIRS(dx, dy, MASK(near, m))
    }
    return (Sum){fx, fy, ax, ay, crowd};
}

static void blend(void) {
    sim_shape_rules();
    for (int i = 0; i < 64; i++) rules[i] += (goal[i] - rules[i]) * MORPH;
}
API void sim_next(SimStep *o) {
    blend();
    uint32_t cols = (uint32_t)W / 40; if (cols < 1) cols = 1;
    *o = (SimStep){W, H, (float)cols / W, cellsy, cellh, cols, (uint32_t)ncy, (uint32_t)npart, s_radius, rep, s_dt, s_damp, c_lim, c_soft,
                   MAXSTEP / s_dt, (uint32_t)mouse_on, mouse_pos[0], mouse_pos[1], mouse_vel[0], mouse_vel[1], {0}, {0}};
    memcpy(o->par, mouse_par, sizeof o->par);
    for (int i = 0; i < 64; i++) o->rules[i] = rules[i] * (2 / (s_radius - rep) * s_attr);
}
API void sim_state(void *pos, float *vel) {
    SimParticle *o = pos;
    for (int i = 0; i < npart; i++) { o[i] = (SimParticle){px[i], py[i], cr[i], (uint32_t)ty[i]}; vel[2 * i] = vx[i]; vel[2 * i + 1] = vy[i]; }
}
API void sim_step(void) {
    int n = npart, cells = ncx * ncy;
    blend();

    // sort by grid cell
    memset(cstart, 0, sizeof(int) * (size_t)(cells + 2));
    for (int i = 0; i < n; i++) {
        int x = (int)(px[i] * cellsx), y = (int)(py[i] * cellsy);
        x = x < 0 ? 0 : x >= ncx ? ncx - 1 : x; y = y < 0 ? 0 : y >= ncy ? ncy - 1 : y;
        cellof[i] = y * ncx + x; cstart[cellof[i] + 1]++;
    }
    for (int c = 0; c < cells; c++) cstart[c + 1] += cstart[c];
    memcpy(cursor, cstart, sizeof(int) * (size_t)(cells + 1));
    for (int i = 0; i < n; i++) { int k = cursor[cellof[i]]++; sx[k] = px[i]; sy[k] = py[i]; su[k] = vx[i]; sv[k] = vy[i]; st[k] = ty[i]; }
    const float slope = 2 / (s_radius - rep) * s_attr;
    for (int a = 0; a < s_types; a++) for (int j = 0; j < n; j++) { int b = st[j] & 7; pull[a][j] = rules[a * 8 + b] * slope; weight[a][j] = a == b ? 1.0f : 0.5f; }

    const Const k_ = {ALL(1e-12f), ALL(1), ALL(100), ALL(s_radius), ALL(rep), ALL(1 / s_radius), ALL(1 / rep)};
    const float dt = s_dt, vmax = MAXSTEP / dt, R2 = s_radius * s_radius;
    for (int row = 0; row < ncy; row++) for (int i = cstart[row * ncx]; i < cstart[(row + 1) * ncx]; i++) {
        float x = sx[i], y = sy[i]; int kind = st[i] & 7; const V zero = ALL(0); Sum s = {zero, zero, zero, zero, zero};
        for (int k = -ROWS; k <= ROWS; k++) {
            // the stretch of this row that the interaction circle covers
            float top = (float)(row + k) * cellh, d = maxf(maxf(top - y, y - (top + cellh)), 0), w2 = R2 - d * d;
            if (w2 <= 0) continue;
            float half = sqrtf(w2), shy = 0; int ry = row + k;
            if (ry < 0) { ry += ncy; shy = H; } else if (ry >= ncy) { ry -= ncy; shy = -H; }
            int a = (int)floorf((x - half) * cellsx), b = (int)floorf((x + half) * cellsx); const int *c = cstart + ry * ncx;
            if (a < 0) { s = scan(s, &k_, x + W, y + shy, c[a + ncx], c[ncx], pull[kind], weight[kind]); a = 0; }
            if (b >= ncx) { s = scan(s, &k_, x - W, y + shy, c[0], c[b - ncx + 1], pull[kind], weight[kind]); b = ncx - 1; }
            s = scan(s, &k_, x, y + shy, c[a], c[b + 1], pull[kind], weight[kind]);
        }
        float crowd = SUM(s.crowd) - 1;                                // it counted itself
        float less = minf(maxf((crowd - c_lim) * c_soft, 0), 1.005f);      // attraction fades in a crowd
        float fx = SUM(s.fx) - SUM(s.ax) * less, fy = SUM(s.fy) - SUM(s.ay) * less, f2 = fx * fx + fy * fy;
        if (f2 > 10000) { float k = 100 / sqrtf(f2); fx *= k; fy *= k; }
        if (mouse_on) {
            float dx = x - mouse_pos[0], dy = y - mouse_pos[1], r = sqrtf(dx * dx + dy * dy + 1);
            if (r < mouse_par[0]) {
                float t = 1 - r / mouse_par[0], k = t / r, push = mouse_par[1];
                if (push < 0) push *= minf(maxf((85 - crowd) * 0.033f, 0), 1);      // gravity lets go of packed particles
                float p = k * push, q = k * mouse_par[2];
                fx += dx * p - dy * q + mouse_vel[0] * t * mouse_par[3];
                fy += dy * p + dx * q + mouse_vel[1] * t * mouse_par[3];
            }
        }
        float u = maxf(minf((su[i] + fx * dt) * s_damp, vmax), -vmax), v = maxf(minf((sv[i] + fy * dt) * s_damp, vmax), -vmax);
        x += u * dt; y += v * dt;
        if (x < 0) x += W;
        if (x >= W) x -= W;
        if (y < 0) y += H;
        if (y >= H) y -= H;
        px[i] = x; py[i] = y; vx[i] = u; vy[i] = v; ty[i] = st[i]; cr[i] = crowd;
    }
}

API void sim_export(void *out, float back) {
    SimParticle *o = out; float t = s_dt * back;
    for (int i = 0; i < npart; i++) o[i] = (SimParticle){px[i] - vx[i] * t, py[i] - vy[i] * t, cr[i], (uint32_t)ty[i] & 0x3ff};
}
