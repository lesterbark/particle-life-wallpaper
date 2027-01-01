// The look, for Metal. The same as src/shaders.hlsl, minus the redrawing of tiles: that explains the numbers.
// Distances are in points (half of a Retina pixel); scale = pixels per point.
#include <metal_stdlib>
using namespace metal;
#ifndef REAL
#define REAL half         // 16-bit numbers where they're precise enough: less work, less battery
#endif
typedef REAL real; typedef vec<REAL, 2> real2; typedef vec<REAL, 3> real3; typedef vec<REAL, 4> real4;
constant float BLOB = 18, SMALL = 5, RIM_PX = 1.3, ONE_R = 2.1;
constant float BEAD_R[4] = {1.9, 2.05, 2.25, 2.6};
struct Particle { packed_float2 pos; float crowd; uint kind; };     // kind: species | size << 8
struct Screen {                                                     // filled by Renderer.uniforms
    float2 size, inv;
    float scale, bead, edge, fill, rim, dust, mixed, lag;         // lag: seconds before the last step's end to draw
    float4 bg, color[8];
};
struct V { float4 pos [[position]]; real2 at; real4 c [[flat]]; real b [[flat]]; };

static float grouped(float crowd) { return smoothstep(0.8, 1.8, crowd); }
static float2 corner(uint i) { return float2((i << 1) & 2, i & 2); }
static float2 around(uint i) { return i == 0 ? float2(0, -2) : i == 1 ? float2(1.7320508, 1) : float2(-1.7320508, 1); }
static float4 to_screen(float2 p, constant Screen &s) { return float4((p * s.inv * 2 - 1) * float2(1, -1), 0, 1); }

vertex float4 vs_full(uint id [[vertex_id]], constant Screen &s [[buffer(1)]]) { return to_screen(corner(id) * s.size, s); }
vertex V vs_blob(uint id [[vertex_id]], const device Particle *particles [[buffer(0)]], constant Screen &s [[buffer(1)]], const device packed_float2 *speed [[buffer(2)]]) {
    Particle p = particles[id / 3]; p.pos = float2(p.pos) - float2(speed[id / 3]) * s.lag;
    V o; o.b = 1; float2 at = around(id % 3); o.at = real2(at);
    o.pos = to_screen(float2(p.pos) + at * BLOB, s);
    o.c = real4(float4(s.color[p.kind & 7].rgb, 1) * (1 + SMALL * grouped(p.crowd) * (1 - smoothstep(6.0, 20.0, p.crowd))));
    return o;
}
vertex V vs_bead(uint id [[vertex_id]], const device Particle *particles [[buffer(0)]], constant Screen &s [[buffer(1)]], const device packed_float2 *speed [[buffer(2)]]) {
    Particle p = particles[id / 3]; p.pos = float2(p.pos) - float2(speed[id / 3]) * s.lag;
    float in_body = grouped(p.crowd);
    float r = (s.mixed > 0 ? BEAD_R[(p.kind >> 8) & 3] * mix(0.75, 1.0, in_body) : ONE_R) * s.bead;
    V o; float2 at = around(id % 3) * (r + 0.5 / s.scale); o.at = real2(at);
    o.pos = to_screen(float2(p.pos) + at, s);
    o.c = real4(float4(s.color[p.kind & 7].rgb, r)); o.b = real(mix(s.dust, 1.0, in_body));
    return o;
}

fragment float4 ps_blob(V v [[stage_in]]) { float q = max(0.0, 1 - dot(float2(v.at), float2(v.at))); return float4(v.c) * (q * q); }
fragment float4 ps_copy(float4 p [[position]], texture2d<float> light [[texture(0)]]) { return light.read(uint2(p.xy)); }
fragment real4 ps_bead(V v [[stage_in]], constant Screen &s [[buffer(1)]]) {
    real r = v.c.a, d = length(v.at), one = 1, zero = 0;
    real cover = saturate((r - d) * real(s.scale) + real(0.5));
    real shine = real(0.8) * max(zero, one - length(v.at + real(0.3) * r) / r);
    real3 c = v.c.rgb * (real(0.62) + real(0.45) * max(zero, one - d / r)) + shine;
    return real4(min(c, real3(1)) * v.b * cover, cover);
}

static real3 background(float2 pixel, constant Screen &s) {
    real2 e = real2(pixel / s.scale * s.inv * 2 - 1); e *= e;
    float noise = fract(52.9829189 * fract(dot(pixel, float2(0.06711056, 0.00583715))));
    return real3(s.bg.rgb) * (real3(1) - real3(0.436, 0.566, 0.515) * e.x - real3(0.436, 0.400, 0.394) * e.y) + (real(noise) - real(0.5)) / real(255);
}
fragment real4 ps_plain(float4 p [[position]], constant Screen &s [[buffer(1)]]) { return real4(background(p.xy, s), 1); }
static float3 tint(float3 c) {
    float3 hue = c / max(max(max(c.r, c.g), c.b), 1e-6);
    return saturate(mix(float3(dot(hue, float3(0.333))), hue, 1.35));
}
fragment float4 ps_scene(float4 p [[position]], constant Screen &s [[buffer(1)]], texture2d<float> light [[texture(0)]]) {
    constexpr sampler smp(filter::linear, address::clamp_to_edge);
    float3 col = float3(background(p.xy, s));
    float2 dim = float2(light.get_width(), light.get_height()), t = p.xy / s.scale / 8 - 0.5;
    float4 v = light.sample(smp, (t + 0.5) / dim, level(0));
    if (v.a < 0.15) return float4(col, 1);
    if (v.a < s.edge * 0.3 || v.a > s.edge * 1.85) {
        float n = saturate((v.a - 0.15) / s.edge);
        return float4(col + tint(v.rgb) * (s.fill * step(s.edge, v.a) + 0.06 * n * n), 1);
    }
    float2 f = fract(t), at = floor(t), g = 1 - f;
    float2 w0 = g * g * g / 6, w1 = (4 - 6 * f * f + 3 * f * f * f) / 6, w3 = f * f * f / 6, w2 = 1 - w0 - w1 - w3;
    float2 d0 = -g * g / 2, d1 = (3 * f - 4) * f / 2, d3 = f * f / 2, d2 = -d0 - d1 - d3;
    float4 q00 = light.gather(smp, at / dim, int2(0), component::w), q10 = light.gather(smp, (at + float2(2, 0)) / dim, int2(0), component::w);
    float4 q01 = light.gather(smp, (at + float2(0, 2)) / dim, int2(0), component::w), q11 = light.gather(smp, (at + 2) / dim, int2(0), component::w);
    float4 r0(q00.wz, q10.wz), r1(q00.xy, q10.xy), r2(q01.wz, q11.wz), r3(q01.xy, q11.xy);
    float4 wx(w0.x, w1.x, w2.x, w3.x), wy(w0.y, w1.y, w2.y, w3.y), dx(d0.x, d1.x, d2.x, d3.x), dy(d0.y, d1.y, d2.y, d3.y);
    float4 across(dot(r0, wx), dot(r1, wx), dot(r2, wx), dot(r3, wx)), slopes(dot(r0, dx), dot(r1, dx), dot(r2, dx), dot(r3, dx));
    float c = dot(across, wy), slope = length(float2(dot(slopes, wy), dot(across, dy)) / 8);
    float away = (c - s.edge) / max(slope, 0.01);
    float body = smoothstep(s.edge - 0.5, s.edge + 0.5, c);
    float rim = exp(-away * away / (2 * RIM_PX * RIM_PX)) * saturate(slope / 0.07);
    float near = saturate((c - 0.15) / s.edge);
    return float4(col + tint(v.rgb) * (s.fill * body + s.rim * rim + 0.06 * near * near), 1);
}

// ---- physics: the same as sim_step in sim.c, for all particles at once ----
struct Sim {                        // SimStep in sim.h
    float w, h, cellsx, cellsy, cellh;
    uint ncx, ncy, n;
    float reach, rep, dt, damp, lim, soft, vmax;
    uint mouse;
    float mx, my, mu, mv, par[4], rules[64];
};
// 1. which grid cell is each one in, and how many are in each
kernel void k_count(uint i [[thread_position_in_grid]], constant Sim &s [[buffer(0)]], const device Particle *p [[buffer(1)]],
                    device uint *cell [[buffer(5)]], device atomic_uint *count [[buffer(6)]]) {
    uint x = min(uint(p[i].pos.x * s.cellsx), s.ncx - 1), y = min(uint(p[i].pos.y * s.cellsy), s.ncy - 1);
    cell[i] = y * s.ncx + x;
    atomic_fetch_add_explicit(&count[cell[i]], 1, memory_order_relaxed);
}
// 2. where each cell starts in the sorted list. One thread: there are only a few thousand cells
kernel void k_starts(constant Sim &s [[buffer(0)]], device uint *count [[buffer(6)]], device uint *start [[buffer(7)]], device uint *cursor [[buffer(8)]]) {
    uint sum = 0, cells = s.ncx * s.ncy;
    for (uint c = 0; c < cells; c++) { start[c] = sum; cursor[c] = sum; sum += count[c]; count[c] = 0; }
    start[cells] = sum;
}
// 3. sort by cell
kernel void k_sort(uint i [[thread_position_in_grid]], const device Particle *p [[buffer(1)]], const device packed_float2 *v [[buffer(2)]],
                   device Particle *sp [[buffer(3)]], device packed_float2 *sv [[buffer(4)]], const device uint *cell [[buffer(5)]], device atomic_uint *cursor [[buffer(8)]]) {
    uint to = atomic_fetch_add_explicit(&cursor[cell[i]], 1, memory_order_relaxed);
    sp[to] = p[i]; sv[to] = v[i];
}
// 4. forces and movement
kernel void k_force(uint i [[thread_position_in_grid]], constant Sim &s [[buffer(0)]], device Particle *p [[buffer(9)]], device packed_float2 *v [[buffer(10)]],
                    const device Particle *sp [[buffer(3)]], const device packed_float2 *sv [[buffer(4)]], const device uint *start [[buffer(7)]]) {
    Particle me = sp[i];
    float2 at = me.pos, size(s.w, s.h), force = 0, pull = 0;
    uint kind = me.kind & 7;
    int row = min(uint(at.y * s.cellsy), s.ncy - 1), ncx = s.ncx, ncy = s.ncy;
    float crowd = -1, invR = 1 / s.reach, invrep = 1 / s.rep;               // -1: it counts itself
    for (int k = -2; k <= 2; k++) {
        float top = (row + k) * s.cellh, d = max(max(top - at.y, at.y - (top + s.cellh)), 0.0), w2 = s.reach * s.reach - d * d;
        if (w2 <= 0) continue;
        float across = sqrt(w2); int y = row + k; float2 shift = 0;
        if (y < 0) { y += ncy; shift.y = s.h; } else if (y >= ncy) { y -= ncy; shift.y = -s.h; }
        int a = int(floor((at.x - across) * s.cellsx)), b = int(floor((at.x + across) * s.cellsx));
        const device uint *c = start + y * ncx;
        for (int part = 0; part < 2; part++) {                              // the second part is what wraps around the side
            int l = max(a, 0), r = min(b, ncx - 1); float2 me_at = at + shift;
            if (part) {
                if (a < 0) { l = a + ncx; r = ncx - 1; me_at.x += s.w; } else if (b >= ncx) { l = 0; r = b - ncx; me_at.x -= s.w; } else break;
            }
            for (uint j = c[l], e = c[r + 1]; j < e; j++) {
                float2 to = me_at - float2(sp[j].pos); uint other = sp[j].kind & 7;
                float r2 = dot(to, to) + 1e-12, ir = rsqrt(r2), dist = r2 * ir;
                float f = s.rules[kind * 8 + other] * max(min(dist - s.rep, s.reach - dist), 0.0) * ir;
                crowd += max(1 - dist * invR, 0.0) * (kind == other ? 1.0 : 0.5);
                force += to * (f + 100 * max(ir - invrep, 0.0));
                pull += to * min(f, 0.0);
            }
        }
    }
    force -= pull * clamp((crowd - s.lim) * s.soft, 0.0, 1.005);            // attraction fades in a crowd
    float f2 = dot(force, force);
    if (f2 > 10000) force *= 100 * rsqrt(f2);
    if (s.mouse) {
        float2 to = at - float2(s.mx, s.my); float r = sqrt(dot(to, to) + 1);
        if (r < s.par[0]) {
            float t = 1 - r / s.par[0], push = s.par[1];
            if (push < 0) push *= clamp((85 - crowd) * 0.033, 0.0, 1.0);    // gravity lets go of packed particles
            force += to * (t / r * push) + float2(-to.y, to.x) * (t / r * s.par[2]) + float2(s.mu, s.mv) * (t * s.par[3]);
        }
    }
    float2 speed = clamp((float2(sv[i]) + force * s.dt) * s.damp, -s.vmax, s.vmax);
    at += speed * s.dt;
    at += select(float2(0), size, at < 0);
    at -= select(float2(0), size, at >= size);
    me.pos = at; me.crowd = crowd; p[i] = me; v[i] = speed;
}
