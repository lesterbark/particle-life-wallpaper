; ---- built-in values. Most can be changed without rebuilding: see settings.ini ----
; physics
%define PX_PER_PARTICLE 164         ; screen pixels per particle (original: 2560*1440/22500)
%define TYPES       6               ; species, max 8
%define RADIUS      60.0            ; interaction radius, px
%define REPULSE     20.0            ; hard-core repulsion radius, px
%define DENSITY_LIM 50.0            ; attraction starts to fade at this crowding...
%define DENSITY_SOFT 0.05           ; ...at this rate. Original: 60 and 1.0, an on/off switch that makes
                                    ; packed bodies buzz
%define DAMPING     0.85
%define DT          0.0833333333    ; the original's delta*5 at 60 fps
%define MAXSTEP     24.0            ; px, the fastest anything moves in one step
; grid: affects speed only, not behaviour. rows get taller by themselves for a larger radius
%define CELL_W      10
%define CELL_H      30
%define ROWS        2               ; neighbour rows each side, max 3
; rules. MUTUAL 1, CHASE 1, SELF_BASE 0, SELF_VARY 1 = fully random, like the original
%define MUTUAL      1.25            ; strength of what both species in a pair agree on
%define CHASE       1.0             ; strength of one-sided chasing: higher = more chaos
%define SELF_BASE   -28.0           ; every species attracts its own kind (-50 = most)...
%define SELF_VARY   0.4             ; ...give or take this much of the random rule
%define MORPH       0.03            ; how fast new rules blend in, per step
%define WALK        0.74            ; drift mode: random-walk size per step (range is +-50)
%define EVOLVE_FRAMES 10800         ; "new rules every few minutes": every 3 min at 60 fps
; what "Custom" starts as: row = who reacts, column = to whom, -50 = strongly attracted, 50 = repelled
%define RULES \
    -31.0, 49.5, 20.0, 26.0, -5.0, -8.5, -50.0, -14.0, \
    44.5, -42.5, 50.0, 25.5, -40.0, 20.5, 38.5, -48.5, \
    22.5, -19.0, -19.0, -17.5, -23.0, -44.0, 14.5, 30.5, \
    48.5, -41.5, 28.5, -36.0, 46.5, -31.0, -50.0, 49.0, \
    -4.0, 43.0, -13.5, -9.0, -26.5, 38.0, 33.5, -21.0, \
    -6.5, -5.0, -16.0, -33.0, 19.5, -18.0, -33.0, -8.0, \
    -6.5, 50.0, 9.0, -50.0, 50.0, -48.5, -29.5, 0.5, \
    -13.5, -29.5, 38.0, -18.5, -34.0, 17.0, -17.5, -19.5
; the look: the rest of it is in shaders.hlsl
%define COLORS      0x21D6FF, 0xFF456B, 0x61FF73, 0xB85CFF, 0xFFB333, 0x3D70FF, 0xFF73BF, 0xE6F2FF, 0x090C1A    ; 8 species, background
%define EDGE        3.4             ; field strength where the membrane sits (1 = a lone particle)
%define FILL        0.17            ; body brightness
%define RIM         0.55            ; membrane brightness
%define LONER       0.35            ; brightness of beads that are on their own
%define FOLLOW      0.40            ; how fast bodies follow their particles, per frame (lower = smoother, lags)
%define FOLLOW_30   0.64            ; the same with "Smooth motion" off: 1-(1-FOLLOW)^2
; timing: physics runs every STEP_EVERY frames, and drawing slides between steps
%define STEP_EVERY  2
%define FRAME_100NS 166667          ; 60 fps
; mouse:             radius  push   swirl  stir
%define M_HOVER      170.0, 230.0,   0.0,  24.0
%define M_PULL       420.0,-300.0, 200.0,  10.0
%define M_BURST      420.0, 900.0,   0.0,   0.0
%define BURST_FRAMES 14
%define PACK_MAX     85.0           ; gravity stops pulling at this crowding...
%define PACK_RAMP    0.033          ; ...fading out over 1/this
; drawing: only tiles with something in them are redrawn, for TILE_TTL steps after it left
%define TILE        32              ; px, at least REACH
%define REACH       26.0            ; how far a grouped particle's body and membrane can extend
%define REACH_ALONE 8.0             ; same for a lone bead
%define TILE_TTL    (10/STEP_EVERY+4)                   ; the field's tail fades for 5-8 frames, then 2 buffers to clean
; tray switches and rules mode on the first start. build.ps1 -Bench always uses these; -Def can change them
%ifndef MEMBRANES
%define MEMBRANES 0
%endif
%ifndef SMOOTH
%define SMOOTH 1
%endif
%ifndef MIXED
%define MIXED 0
%endif
%ifndef DIM
%define DIM 0
%endif
%ifndef MODE
%define MODE 3                     ; 0 drift, 1 new rules every few min, 2 random, 3 custom
%endif
%ifndef MINBUILD
%define MINBUILD 26100             ; Windows 11 24H2: where the desktop is built the way main.asm expects
%endif
