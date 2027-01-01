// The look. Compiled by build.ps1 and embedded in the exe.
//
// Every particle adds a soft blob to a small "light field": its colour, and a count
// in alpha. Where the count is high enough there is a body: it gets a translucent
// fill and a thin membrane along the edge. Beads in groups are bright, strays are dust.
// vs_blob/ps_blob: particles into the field. ps_copy: the shown field follows it (FOLLOW
// in config.inc). ps_scene: background and bodies. ps_plain: background only, for
// "Membranes" off. vs_bead/ps_bead: one shaded bead per particle.

static const float BLOB = 18.0;         // blob radius, px: how far apart particles still count as one body
static const float SMALL = 5.0;         // extra weight in small groups, or they never reach EDGE. 0 = big bodies only
static const float RIM_PX = 1.3;        // membrane half-width, px
static const float4 BEAD_R = float4(1.9, 2.05, 2.25, 2.6);  // the four bead sizes, px
static const float ONE_R = 2.1;         // the one size with "Mixed sizes" off
struct Particle { float2 pos; float crowd; uint kind; };        // kind: species | size << 8
cbuffer Screen : register(b0) {         // filled from screencb in settings.asm
    float2 size; float2 inv;
    uint tiles_at; float BEAD; float EDGE; float FILL;      // EDGE: field strength where the membrane sits
    float RIM; float DUST; float2 unused;                   // brightness of membranes and of beads on their own
    float4 BG; float4 COLOR[8];
};
StructuredBuffer<Particle> particles : register(t0);
Texture2D<float4> light : register(t0);
SamplerState smp : register(s0);        // unset = bilinear, clamped

// crowd: 0 = alone, about 1 = a pair, 2.5 = a group of five, 50+ = inside a big body
float grouped(float crowd) { return smoothstep(0.8, 1.8, crowd); }

float2 corner(uint i) { return float2((i << 1) & 2, i & 2); }   // one big triangle over the unit square
float2 around(uint i) {         // smallest triangle around the unit circle
    return i == 0 ? float2(0, -2) : i == 1 ? float2(1.7320508, 1) : float2(-1.7320508, 1);
}
float4 to_screen(float2 px) { return float4((px * inv * 2 - 1) * float2(1, -1), 0, 1); }

float4 vs_full(uint id : SV_VertexID) : SV_Position { return to_screen(corner(id) * size); }

// Only the strips of tiles that have something in them are redrawn (sim_list_tiles). The rest
// of the screen still holds the background from earlier frames.
float4 vs_tile(uint id : SV_VertexID) : SV_Position {
    Particle p = particles[tiles_at + id / 6];      // really left, top, right, bottom
    uint v = id % 6;
    return to_screen(float2(v == 1 || v == 2 || v == 4 ? p.crowd : p.pos.x, v == 2 || v == 4 || v == 5 ? asfloat(p.kind) : p.pos.y));
}

struct V { float4 pos : SV_Position; float2 at : AT; nointerpolation float4 c : C; nointerpolation float b : B; };
V vs_blob(uint id : SV_VertexID) {
    Particle p = particles[id / 3];
    V o; o.b = 1; o.at = around(id % 3);
    o.pos = to_screen(p.pos + o.at * BLOB);
    o.c = float4(COLOR[p.kind & 7].rgb, 1) * (1 + SMALL * grouped(p.crowd) * (1 - smoothstep(6, 20, p.crowd)));
    return o;
}
V bead(Particle p, uint id, bool mixed) {
    float in_body = grouped(p.crowd);
    float r = mixed ? BEAD_R[(p.kind >> 8) & 3] * lerp(0.75, 1, in_body) : ONE_R;
    r *= BEAD;
    V o; o.at = around(id % 3) * (r + 0.5);
    o.pos = to_screen(p.pos + o.at);
    o.c = float4(COLOR[p.kind & 7].rgb, r); o.b = lerp(DUST, 1, in_body);
    return o;
}

float4 ps_copy(float4 p : SV_Position) : SV_Target { return light.Load(int3(p.xy, 0)); }
V vs_bead(uint id : SV_VertexID) { return bead(particles[id / 3], id, true); }
V vs_same(uint id : SV_VertexID) { return bead(particles[id / 3], id, false); }

float4 ps_blob(V v) : SV_Target {
    float q = max(0, 1 - dot(v.at, v.at));
    return v.c * (q * q);
}
min16float3 background(float2 p) {
    min16float2 e = (min16float2)(p * inv * 2 - 1); e *= e;
    min16float noise = (min16float)frac(52.9829189 * frac(dot(p, float2(0.06711056, 0.00583715))));     // hides banding
    min16float3 left = 1 - min16float3(0.436, 0.566, 0.515) * e.x - min16float3(0.436, 0.400, 0.394) * e.y;     // darker to the sides
    return (min16float3)BG.rgb * left + (noise - (min16float)0.5) * (min16float)(1.0 / 255);
}
float4 ps_plain(float4 p : SV_Position) : SV_Target { return float4(background(p.xy), 1); }
min16float3 tint(min16float3 c) {
    min16float3 hue = c / max(max(c.r, c.g), c.b);
    return saturate(lerp(dot(hue, 0.333), hue, 1.35));              // mixed species turn grey: push back
}
float4 ps_scene(float4 p : SV_Position) : SV_Target {
    float3 col = background(p.xy);
    float2 dim = ceil(size / 8), t = p.xy / 8 - 0.5;
    min16float4 s = (min16float4)light.SampleLevel(smp, (t + 0.5) / dim, 0);
    [branch] if (s.a < 0.15) return float4(col, 1);                                 // empty space: done
    [branch] if (s.a < EDGE * 0.3 || s.a > EDGE * 1.85) {                           // too far from the edge to see it
        min16float n = saturate((s.a - (min16float)0.15) / (min16float)EDGE);
        return float4(col + tint(s.rgb) * (FILL * step(EDGE, s.a) + 0.06 * n * n), 1);
    }

    // Smooth (cubic B-spline) upscale of the strength, and its exact slope, from the 4x4 texels
    // around: no blocky edges from the small field.
    float2 f = frac(t), at = floor(t), g = 1 - f;
    float2 w0 = g * g * g / 6, w1 = (4 - 6 * f * f + 3 * f * f * f) / 6, w3 = f * f * f / 6, w2 = 1 - w0 - w1 - w3;
    float2 d0 = -g * g / 2, d1 = (3 * f - 4) * f / 2, d3 = f * f / 2, d2 = -d0 - d1 - d3;
    float4 q00 = light.GatherAlpha(smp, at / dim), q10 = light.GatherAlpha(smp, (at + float2(2, 0)) / dim);
    float4 q01 = light.GatherAlpha(smp, (at + float2(0, 2)) / dim), q11 = light.GatherAlpha(smp, (at + 2) / dim);
    float4x4 rows = { q00.wz, q10.wz, q00.xy, q10.xy, q01.wz, q11.wz, q01.xy, q11.xy };
    float4 wy = float4(w0.y, w1.y, w2.y, w3.y), across = mul(rows, float4(w0.x, w1.x, w2.x, w3.x));
    float c = dot(across, wy);
    float2 grad = float2(dot(mul(rows, float4(d0.x, d1.x, d2.x, d3.x)), wy), dot(across, float4(d0.y, d1.y, d2.y, d3.y))) / 8;

    float slope = length(grad);
    float away = (c - EDGE) / max(slope, 0.01);                       // px inside (+) or outside (-) the edge
    float body = smoothstep(EDGE - 0.5, EDGE + 0.5, c);
    float rim = exp(-away * away / (2 * RIM_PX * RIM_PX)) * saturate(slope / 0.07);
    float near = saturate((c - 0.15) / EDGE);
    return float4(col + tint(s.rgb) * (FILL * body + RIM * rim + 0.06 * near * near), 1);
}
float4 ps_bead(V v) : SV_Target {
    float r = v.c.a, d = length(v.at);
    float cover = saturate(r + 0.5 - d);
    float shine = 0.8 * max(0, 1 - length(v.at + 0.3 * r) / r);     // highlight, up and to the left
    float3 c = v.c.rgb * (0.62 + 0.45 * max(0, 1 - d / r)) + shine;
    return float4(min(c, 1) * v.b * cover, cover);
}
