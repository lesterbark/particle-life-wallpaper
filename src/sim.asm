; Particle Life: the simulation. x86-64, AVX2 + FMA.
;
; Physics is the original compute.glsl, rearranged to be cheap on a CPU:
;  * Particles are sorted into small cells, and each particle scans only the
;    stretch of each cell row that its interaction circle actually covers.
;  * The density factor only scales attraction, so attraction and repulsion are
;    summed separately in one pass and the factor is applied afterwards.
;  * With s = 1 - rep/d and f = R/d - 1, the force curve divided by distance is
;    just min/max of s and f. One vrsqrtps gives 1/d; no division, no branches,
;    and everything outside the radius clamps to zero by itself.
%include "src/config.inc"
default rel

%define MAXN     65536
%define MAXCELLS 131072

section .data align=32
%macro V8 2
%1: times 8 dd %2
%endmacro
V8 c_one,     1.0
V8 c_half,    0.5
V8 c_zero,    0.0
V8 c_eps,     1.0e-12               ; keeps 1/d finite for a particle against itself
V8 c_far,     1.0e12
V8 c_radius,  RADIUS
V8 c_rep,     REPULSE
V8 c_r2,      0.0                   ; derived from RADIUS/REPULSE in sim_init
V8 c_invr,    0.0
V8 c_attr,    0.0
V8 c_morph,   MORPH
c_ramp8:  dd 0.0,1.0,2.0,3.0,4.0,5.0,6.0,7.0
tailtab:  times 8 dd -1
          times 8 dd 0
c_dt:     times 4 dd DT
c_damp:   times 4 dd DAMPING
align 16
c_vmax:   times 4 dd 0.0           ; MAXSTEP px per step
c_vmin:   times 4 dd 0.0
c_outward: dd -1.0, -1.0, 1.0, 1.0
c_kind:   dd 0x3ff
; the values behind settings.ini. sim_apply turns them into the constants above
s_count:  dd 0                      ; 0 = one per PX_PER_PARTICLE
s_types:  dd TYPES
s_radius: dd RADIUS
s_rep:    dd REPULSE
s_attr:   dd 1.0
s_damp:   dd DAMPING
s_dt:     dd DT
use_custom: dd 0                    ; take the rules from custom instead of target
c_lim:    dd DENSITY_LIM
c_soft:   dd DENSITY_SOFT
c_1005:   dd 1.005
c_fmax2:  dd 10000.0
c_fmax:   dd 100.0
c_100:    dd 100.0
c_2m24:   dd 5.9604644775390625e-8
c_m50:    dd -50.0
c_50:     dd 50.0
c_walk:   dd WALK
c_mutual: dd MUTUAL
c_chase:  dd CHASE
c_self0:  dd SELF_BASE
c_self1:  dd SELF_VARY
c_pack:   dd PACK_MAX
c_packr:  dd PACK_RAMP
c_nscale: dd 0.0
c_two:    dd 2.0
c_gap:    dd 5.0                    ; px between the end of the core and the reach
c_maxstep: dd MAXSTEP
c_alone:  dd 0.8                    ; below this crowding a particle counts as alone
align 32
global custom
custom:   dd RULES                 ; [custom rules], same scale as rules
align 16
c_reach:  dd -REACH, -REACH, REACH, REACH
c_reach1: dd -REACH_ALONE, -REACH_ALONE, REACH_ALONE, REACH_ALONE
c_tile:   times 4 dd TILE
c_one4:   times 4 dd 1.0
global s_count, s_types, s_radius, s_rep, s_attr, s_damp, s_dt, use_custom, c_lim, c_soft, rng_state, mouse_on, mouse_pos, mouse_vel, mouse_par
align 8
rng_state: dq 0x9E3779B97F4A7C15
mouse_on:  dd 0
mouse_pos: dd 0.0, 0.0
mouse_vel: dd 0.0, 0.0
mouse_par: dd M_HOVER

section .bss align=32
global tilew, tileh, px, py, vx, vy, ty, cr, npart, rules, target, scr_w, scr_h
%macro ARR 1
alignb 32
%1: resd MAXN+16
%endmacro
ARR px
ARR py
ARR vx
ARR vy
ARR ty                              ; species | size << 8
ARR cr                              ; crowding at the last step
ARR sx                              ; the s* copies are sorted by grid cell
ARR sy
ARR su
ARR sv
ARR st
ARR cellof
alignb 32
rules:    resd 64                   ; [type_a][type_b], scaled by -50
target:   resd 64                   ; where the random walk is, each in -50..50
goal:     resd 64                   ; target after shaping: what rules blend toward
pairtab:  resd 8*24                 ; per type: repelling rules, attracting rules, density weights
ylo:      resd 8                    ; per neighbour row: y range, first cell, wrap shift
yhi:      resd 8
rowcell:  resd 8
yshift:   resd 8
xlo:      resd 8                    ; per neighbour row: cell range for this particle
xhi:      resd 8
runs:     resd 4*16                 ; start, end, shift x, shift y
owny:     resd 8
ncxm1:    resd 8
ncym1:    resd 8
ncx8:     resd 8
cellsx:   resd 8
cellsy:   resd 8
size2:    resd 4                    ; w, h, 0, 0
crowding: resd 1
cellh:    resd 1                    ; (scalars go after the aligned vectors)
npart:    resd 1
scr_w:    resd 1
scr_h:    resd 1
ncx:      resd 1
ncy:      resd 1
ncells:   resd 1
cx_:      resd 1
cy_:      resd 1
have_rules: resd 1
tilew:    resd 1                    ; tiles across and down, without the border
tileh:    resd 1
alignb 32
cstart:   resd MAXCELLS+16
cursor:   resd MAXCELLS+16
%define MAXTILES 262144
tiles:    resb MAXTILES             ; steps left to redraw each tile; one tile of border all around

section .text
%macro ENTER_ALL 0                  ; save every nonvolatile register
    push rbx
    push rbp
    push rsi
    push rdi
    push r12
    push r13
    push r14
    push r15
    sub rsp, 168
%assign %%i 0
%rep 10
%assign %%r 6+%%i
    vmovups [rsp+%%i*16], xmm %+ %%r
%assign %%i %%i+1
%endrep
%endmacro
%macro LEAVE_ALL 0
    vzeroupper
%assign %%i 0
%rep 10
%assign %%r 6+%%i
    vmovups xmm %+ %%r, [rsp+%%i*16]
%assign %%i %%i+1
%endrep
    add rsp, 168
    pop r15
    pop r14
    pop r13
    pop r12
    pop rdi
    pop rsi
    pop rbp
    pop rbx
    ret
%endmacro

; xorshift64 -> eax. Clobbers rdx.
rng:
    mov rax, [rng_state]
    mov rdx, rax
    shl rdx, 13
    xor rax, rdx
    mov rdx, rax
    shr rdx, 7
    xor rax, rdx
    mov rdx, rax
    shl rdx, 17
    xor rax, rdx
    mov [rng_state], rax
    shr rax, 32
    ret
; -> xmm0 in [0,1). Clobbers rax, rdx.
rngf:
    call rng
    shr eax, 8
    vxorps xmm0, xmm0, xmm0
    vcvtsi2ss xmm0, xmm0, eax
    vmulss xmm0, xmm0, [c_2m24]
    ret

; void sim_new_rules(void): pick a new target matrix, each entry in [-1,1) * -50
global sim_new_rules
sim_new_rules:
    lea r8, [target]
    xor ecx, ecx
.l: call rngf
    vmulss xmm0, xmm0, [c_two]
    vsubss xmm0, xmm0, [c_one]
    vmulss xmm0, xmm0, [c_m50]
    vmovss [r8+rcx*4], xmm0
    inc ecx
    cmp ecx, 64
    jb .l
    ret

; void sim_walk(void): nudge every target rule by a small random step. Reflecting
; at the limits keeps the long-run spread uniform over [-1,1), like fresh rules.
global sim_walk
sim_walk:
    lea r8, [target]
    vmovss xmm3, [c_50]
    vxorps xmm4, xmm4, xmm4
    vsubss xmm4, xmm4, xmm3
    xor ecx, ecx
.l: call rngf
    vsubss xmm0, xmm0, [c_half]
    vaddss xmm0, xmm0, xmm0
    vmulss xmm0, xmm0, [c_walk]
    vaddss xmm0, xmm0, [r8+rcx*4]
    vaddss xmm1, xmm3, xmm3
    vsubss xmm1, xmm1, xmm0         ; 100 - t
    vminss xmm0, xmm0, xmm1
    vaddss xmm1, xmm4, xmm4
    vsubss xmm1, xmm1, xmm0         ; -100 - t
    vmaxss xmm0, xmm0, xmm1
    vmovss [r8+rcx*4], xmm0
    inc ecx
    cmp ecx, 64
    jb .l
    ret

; Turn the raw random rules into ones that build things. Fully random pairs mean
; half the species chase something that runs away from them, and nothing settles.
; So: keep what each pair agrees on, tone down the chasing, and make every
; species like its own kind. Clobbers rax, rcx, rdx, r8, r9, r10, xmm0-5.
shape_rules:
    cmp dword [use_custom], 0
    je .shape
    lea r8, [custom]
    lea r9, [goal]
    xor ecx, ecx
.c: vmovups ymm0, [r8+rcx]
    vmovups [r9+rcx], ymm0
    add ecx, 32
    cmp ecx, 256
    jb .c
    ret
.shape:
    lea r8, [target]
    lea r9, [goal]
    vmovss xmm4, [c_50]
    vxorps xmm5, xmm5, xmm5
    vsubss xmm5, xmm5, xmm4
    xor ecx, ecx                    ; type a
.a: xor edx, edx                    ; type b
.b: lea eax, [rdx+rcx*8]
    lea r10d, [rcx+rdx*8]
    vmovss xmm0, [r8+rax*4]
    cmp ecx, edx
    je .own
    vmovss xmm1, [r8+r10*4]
    vaddss xmm2, xmm0, xmm1
    vsubss xmm3, xmm0, xmm1
    vmulss xmm2, xmm2, [c_mutual]
    vfmadd231ss xmm2, xmm3, [c_chase]
    vmulss xmm2, xmm2, [c_half]
    jmp .put
.own:
    vmovss xmm2, [c_self0]
    vfmadd231ss xmm2, xmm0, [c_self1]
.put:
    vminss xmm2, xmm2, xmm4
    vmaxss xmm2, xmm2, xmm5
    vmovss [r9+rax*4], xmm2
    inc edx
    cmp edx, 8
    jb .b
    inc ecx
    cmp ecx, 8
    jb .a
    ret

; void sim_snap_rules(void): apply the current target at once, without blending
global sim_snap_rules
sim_snap_rules:
    sub rsp, 8
    call shape_rules
    lea r8, [goal]
    lea r9, [rules]
    xor ecx, ecx
.l: mov eax, [r8+rcx*4]
    mov [r9+rcx*4], eax
    inc ecx
    cmp ecx, 64
    jb .l
    add rsp, 8
    ret

%macro SPLAT 2                      ; store scalar xmm%2 as 8 floats
    vbroadcastss ymm%2, xmm%2
    vmovaps [%1], ymm%2
%endmacro

; void sim_apply(void): after changing any s_* value, between steps
global sim_apply
sim_apply:
    ENTER_ALL
    mov r12d, [scr_w]
    mov r13d, [scr_h]
    vcvtsi2ss xmm6, xmm6, r12d
    vcvtsi2ss xmm7, xmm7, r13d
    ; force-curve constants
    vmovss xmm0, [s_dt]
    vbroadcastss xmm0, xmm0
    vmovaps [c_dt], xmm0
    vmovss xmm1, [c_maxstep]
    vdivss xmm1, xmm1, xmm0
    vbroadcastss xmm1, xmm1
    vmovaps [c_vmax], xmm1
    vxorps xmm0, xmm0, xmm0
    vsubps xmm0, xmm0, xmm1
    vmovaps [c_vmin], xmm0
    vmovss xmm0, [s_damp]
    vbroadcastss xmm0, xmm0
    vmovaps [c_damp], xmm0
    vmovss xmm8, [s_radius]         ; read once: the panel may be changing it
    vsubss xmm0, xmm8, [c_gap]
    vminss xmm9, xmm0, [s_rep]      ; the core has to end before the reach does
    vmovaps xmm0, xmm9
    SPLAT c_rep, 0
    vmovaps xmm0, xmm8
    SPLAT c_radius, 0
    vmovaps xmm1, xmm8
    vmovaps xmm2, xmm9
    vmulss xmm0, xmm1, xmm1
    SPLAT c_r2, 0
    vmovss xmm5, [c_one]
    vdivss xmm0, xmm5, xmm1
    SPLAT c_invr, 0
    vsubss xmm0, xmm1, xmm2
    vmovss xmm3, [c_two]
    vdivss xmm0, xmm3, xmm0         ; slope of the attraction triangle
    vmulss xmm0, xmm0, [s_attr]
    SPLAT c_attr, 0
    vmovss xmm3, [c_100]
    vdivss xmm3, xmm3, xmm2
    vxorps xmm0, xmm0, xmm0
    vsubss xmm3, xmm0, xmm3
    vmovss [c_nscale], xmm3         ; -100/rep: applied to the core sum
    ; grid
    mov ebx, CELL_W
    mov eax, r12d
    xor edx, edx
    div ebx
    mov esi, eax
    mov [ncx], eax
    vmovaps xmm0, xmm8
    vroundss xmm0, xmm0, xmm0, 2    ; up
    vcvttss2si eax, xmm0
    lea eax, [rax+ROWS-1]
    xor edx, edx
    mov ebx, ROWS
    div ebx
    mov ebx, CELL_H                 ; taller cells if the radius needs them
    cmp eax, ebx
    cmova ebx, eax
    mov eax, r13d
    xor edx, edx
    div ebx
    mov edi, eax
    mov [ncy], eax
    imul eax, esi
    mov [ncells], eax
    vcvtsi2ss xmm0, xmm0, esi
    vdivss xmm0, xmm0, xmm6
    SPLAT cellsx, 0
    vcvtsi2ss xmm0, xmm0, edi
    vdivss xmm1, xmm7, xmm0
    vmovss [cellh], xmm1
    vdivss xmm0, xmm0, xmm7
    SPLAT cellsy, 0
    vmovd xmm0, esi
    vpbroadcastd ymm0, xmm0
    vmovdqa [ncx8], ymm0
    vpcmpeqd ymm1, ymm1, ymm1
    vpaddd ymm0, ymm0, ymm1
    vmovdqa [ncxm1], ymm0
    vmovd xmm0, edi
    vpbroadcastd ymm0, xmm0
    vpaddd ymm0, ymm0, ymm1
    vmovdqa [ncym1], ymm0
    LEAVE_ALL

; void sim_scatter(void): every particle to a random place, standing still. Keeps the rules.
global sim_scatter
sim_scatter:
    ENTER_ALL
    vmovss xmm6, [size2]
    vmovss xmm7, [size2+4]
    mov ebp, [npart]
    lea r8, [px]
    lea r9, [py]
    lea r10, [vx]
    lea r11, [vy]
    lea rsi, [ty]
    xor ecx, ecx
.p: call rngf
    vmulss xmm0, xmm0, xmm6
    vmovss [r8+rcx*4], xmm0
    call rngf
    vmulss xmm0, xmm0, xmm7
    vmovss [r9+rcx*4], xmm0
    call rng
    mov ebx, [s_types]
    imul rbx, rax
    shr rbx, 32
    call rng                        ; size: smaller of two rolls, so big dots are rare
    mov edx, eax
    shr eax, 30
    shr edx, 28
    and edx, 3
    cmp eax, edx
    cmova eax, edx
    shl eax, 8
    or eax, ebx
    mov [rsi+rcx*4], eax
    xor eax, eax
    mov [r10+rcx*4], eax
    mov [r11+rcx*4], eax
    inc ecx
    cmp ecx, ebp
    jb .p
    LEAVE_ALL

; void sim_init(int w, int h): place particles; rules are made on the first call only
global sim_init
sim_init:
    ENTER_ALL
    mov [scr_w], ecx
    mov [scr_h], edx
    mov r12d, ecx
    mov r13d, edx
    vcvtsi2ss xmm6, xmm6, ecx       ; w
    vcvtsi2ss xmm7, xmm7, edx       ; h
    vmovss [size2], xmm6
    vmovss [size2+4], xmm7
    call sim_apply
    ; drawing tiles
    lea eax, [r12+TILE-1]
    xor edx, edx
    mov ebx, TILE
    div ebx
    mov [tilew], eax
    lea eax, [r13+TILE-1]
    xor edx, edx
    div ebx
    mov [tileh], eax
    lea rdi, [tiles]
    mov ecx, MAXTILES/8
    xor eax, eax
    rep stosq
    ; particle count
    mov eax, r12d
    imul eax, r13d
    xor edx, edx
    mov ebx, PX_PER_PARTICLE
    div ebx
    mov ebx, [s_count]
    test ebx, ebx
    cmovnz eax, ebx
    mov ebx, 16
    cmp eax, ebx
    cmovb eax, ebx
    mov ebx, MAXN
    cmp eax, ebx
    cmova eax, ebx
    mov [npart], eax
    call sim_scatter

    cmp dword [have_rules], 0
    jne .done
    mov dword [have_rules], 1
    call sim_new_rules
    call sim_snap_rules
.done:
    LEAVE_ALL

; One particle against 8 others. rax = first index, r8/r9/r10 =
; sorted x/y/type, r11 = this type's pairtab rows, ymm9/[owny] = own position.
; Sums: ymm8/10 repulsive core x/y, ymm11/12 repelling rules x/y, ymm13/14 attracting rules
; x/y, ymm15 density.
%macro D2 1                         ; ymm0/1 = offset, ymm2 = d^2
    vsubps ymm0, ymm9, [r8+rax*4]
    vmovaps ymm1, [owny]
    vsubps ymm1, ymm1, [r9+rax*4]
    vmovaps ymm2, ymm0
    vfmadd213ps ymm2, ymm0, [c_eps]
    vfmadd231ps ymm2, ymm1, ymm1
%if %1
    vmovups ymm7, [r14+rdx*4]       ; past the end of the run: pretend it's far away
    vmovaps ymm6, [c_far]
    vblendvps ymm2, ymm6, ymm2, ymm7
%endif
    vrsqrtps ymm3, ymm2             ; 1/d
    vmovaps ymm4, [c_one]
    vfnmadd231ps ymm4, ymm3, [c_rep]    ; s = 1 - rep/d
%endmacro
%macro PAIRS 1
    D2 %1
    vmulps ymm2, ymm2, ymm3         ; d
    vmovaps ymm6, [c_radius]
    vfmsub213ps ymm3, ymm6, [c_one] ; f = R/d - 1
    vminps ymm5, ymm3, ymm4
    vmaxps ymm5, ymm5, [c_zero]     ; attraction triangle / d
    vminps ymm4, ymm4, [c_zero]     ; repulsive core / d
    vfmadd231ps ymm8, ymm0, ymm4
    vfmadd231ps ymm10, ymm1, ymm4
    vsubps ymm2, ymm6, ymm2
    vmaxps ymm2, ymm2, [c_zero]
    vmovdqu ymm6, [r10+rax*4]       ; vpermps only looks at the low 3 bits: the species
    vpermps ymm7, ymm6, [r11+64]
    vfmadd231ps ymm15, ymm2, ymm7
    vpermps ymm7, ymm6, [r11]
    vmulps ymm7, ymm7, ymm5
    vpermps ymm6, ymm6, [r11+32]
    vmulps ymm6, ymm6, ymm5
    vfmadd231ps ymm11, ymm0, ymm7
    vfmadd231ps ymm12, ymm1, ymm7
    vfmadd231ps ymm13, ymm0, ymm6
    vfmadd231ps ymm14, ymm1, ymm6
%endmacro
; Apply PAIRS to every run in runs..rdi.
%macro SCAN 0
    lea rsi, [runs]
%%run:
    vbroadcastss ymm9, [r8+rbx*4]
    vbroadcastss ymm0, [rsi+8]
    vaddps ymm9, ymm9, ymm0
    vbroadcastss ymm1, [r9+rbx*4]
    vbroadcastss ymm0, [rsi+12]
    vaddps ymm1, ymm1, ymm0
    vmovaps [owny], ymm1
    mov eax, [rsi]
    mov ecx, [rsi+4]
    sub ecx, 8
    cmp eax, ecx
    jg %%tail
align 16
%%full:
    PAIRS 0
    add eax, 8
    cmp eax, ecx
    jle %%full
%%tail:
    mov edx, eax
    sub edx, ecx                    ; 8 - remaining
    cmp edx, 8
    je %%next
    PAIRS 1
%%next:
    add rsi, 16
    cmp rsi, rdi
    jb %%run
%endmacro

; void sim_step(void)
global sim_step
sim_step:
    ENTER_ALL
    ; blend the rules toward their goal
    call shape_rules
    lea rsi, [rules]
    vmovaps ymm1, [c_morph]
    xor ecx, ecx
.morph:
    vmovaps ymm0, [rsi+rcx+goal-rules]
    vsubps ymm0, ymm0, [rsi+rcx]
    vfmadd213ps ymm0, ymm1, [rsi+rcx]
    vmovaps [rsi+rcx], ymm0
    add ecx, 32
    cmp ecx, 256
    jb .morph
    ; split them into the repelling and attracting halves the kernel wants
    lea rdi, [pairtab]
    vxorps ymm2, ymm2, ymm2
    vmovaps ymm3, [c_invr]
    vmulps ymm3, ymm3, [c_half]
    xor ecx, ecx
.tab:
    vmovaps ymm0, [rsi]
    vmaxps ymm1, ymm0, ymm2
    vmulps ymm1, ymm1, [c_attr]
    vmovaps [rdi], ymm1
    vminps ymm1, ymm0, ymm2
    vmulps ymm1, ymm1, [c_attr]
    vmovaps [rdi+32], ymm1
    vmovaps [rdi+64], ymm3          ; density weight 1/2, or 1 for the same species
    vmovss xmm1, [c_invr]
    vmovss [rdi+rcx*4+64], xmm1
    add rsi, 32
    add rdi, 96
    inc ecx
    cmp ecx, 8
    jb .tab

    ; ---- counting sort by cell ----
    lea rdi, [cstart]
    mov ecx, [ncells]
    add ecx, 2
    xor eax, eax
    rep stosd
    mov ebp, [npart]
    lea r8, [px]
    lea r9, [py]
    lea r10, [cellof]
    xor ecx, ecx
.cell:
    vmovaps ymm0, [r8+rcx*4]
    vmulps ymm0, ymm0, [cellsx]
    vcvttps2dq ymm0, ymm0
    vpminud ymm0, ymm0, [ncxm1]
    vmovaps ymm1, [r9+rcx*4]
    vmulps ymm1, ymm1, [cellsy]
    vcvttps2dq ymm1, ymm1
    vpminud ymm1, ymm1, [ncym1]
    vpmulld ymm1, ymm1, [ncx8]
    vpaddd ymm0, ymm0, ymm1
    vmovdqa [r10+rcx*4], ymm0
    add ecx, 8
    cmp ecx, ebp
    jb .cell
    lea rdi, [cstart]
    xor ecx, ecx
.count:
    mov eax, [r10+rcx*4]
    inc dword [rdi+rax*4+4]
    inc ecx
    cmp ecx, ebp
    jb .count
    lea rsi, [cursor]
    xor ecx, ecx
    xor eax, eax
.prefix:                            ; cstart[c] = first sorted index of cell c
    add eax, [rdi+rcx*4]
    mov [rdi+rcx*4], eax
    mov [rsi+rcx*4], eax
    inc ecx
    cmp ecx, [ncells]
    jbe .prefix
    lea r11, [vx]
    lea r12, [vy]
    lea r13, [ty]
    lea rdi, [sx]
    lea rbx, [sy]
    lea r14, [su]
    lea r15, [sv]
    xor ecx, ecx
.scatter:
    mov eax, [r10+rcx*4]
    mov edx, [rsi+rax*4]
    inc dword [rsi+rax*4]
    mov eax, [r8+rcx*4]
    mov [rdi+rdx*4], eax
    mov eax, [r9+rcx*4]
    mov [rbx+rdx*4], eax
    mov eax, [r11+rcx*4]
    mov [r14+rdx*4], eax
    mov eax, [r12+rcx*4]
    mov [r15+rdx*4], eax
    mov eax, [r13+rcx*4]
    mov [rdi+rdx*4+st-sx], eax
    inc ecx
    cmp ecx, ebp
    jb .scatter

    ; ---- forces, one row of cells at a time ----
    lea r8, [sx]
    lea r9, [sy]
    lea r10, [st]
    lea r14, [tailtab]
    lea r15, [cstart]
    xor ebx, ebx                    ; sorted particle index
    mov [cy_], ebx
.cellrow:
    mov eax, [cy_]
    inc eax
    imul eax, [ncx]
    mov r12d, [r15+rax*4]           ; end of this row's particles
    cmp ebx, r12d
    jae .rowdone
    ; neighbour rows cy-ROWS .. cy+ROWS
    mov eax, [cy_]
    sub eax, ROWS
    vcvtsi2ss xmm0, xmm0, eax
    vbroadcastss ymm0, xmm0
    vaddps ymm0, ymm0, [c_ramp8]
    vbroadcastss ymm1, [cellh]
    vmulps ymm0, ymm0, ymm1
    vmovaps [ylo], ymm0
    vaddps ymm0, ymm0, ymm1
    vmovaps [yhi], ymm0
    lea rsi, [rowcell]
    xor ecx, ecx
.nrow:
    mov edx, eax
    vxorps xmm1, xmm1, xmm1
    test edx, edx
    jns .notneg
    add edx, [ncy]
    vmovss xmm1, [size2+4]
    jmp .rowok
.notneg:
    cmp edx, [ncy]
    jb .rowok
    sub edx, [ncy]
    vsubss xmm1, xmm1, [size2+4]
.rowok:
    imul edx, [ncx]
    mov [rsi+rcx*4], edx
    vmovss [rsi+rcx*4+yshift-rowcell], xmm1
    inc eax
    inc ecx
    cmp ecx, 2*ROWS+1
    jb .nrow

.particle:
    vxorps ymm8, ymm8, ymm8
    vxorps ymm10, ymm10, ymm10
    vmovaps ymm1, [c_r2]
    xor ecx, ecx
    call .build
    mov eax, [r10+rbx*4]
    and eax, 7
    lea eax, [rax+rax*2]
    shl eax, 5
    lea r11, [pairtab]
    add r11, rax
    vxorps ymm11, ymm11, ymm11
    vxorps ymm12, ymm12, ymm12
    vxorps ymm13, ymm13, ymm13
    vxorps ymm14, ymm14, ymm14
    vxorps ymm15, ymm15, ymm15
    SCAN
    vhaddps ymm0, ymm11, ymm12
    vhaddps ymm1, ymm13, ymm14
    vhaddps ymm0, ymm0, ymm1
    vextractf128 xmm1, ymm0, 1
    vaddps xmm0, xmm0, xmm1         ; repelling x, y, attracting x, y
    vhaddps ymm2, ymm15, ymm15
    vhaddps ymm2, ymm2, ymm2
    vextractf128 xmm1, ymm2, 1
    vaddss xmm2, xmm2, xmm1
    vsubss xmm2, xmm2, [c_one]      ; it counted itself
    vmovss [crowding], xmm2
    vsubss xmm2, xmm2, [c_lim]
    vmulss xmm2, xmm2, [c_soft]
    vmaxss xmm2, xmm2, [c_zero]
    vminss xmm2, xmm2, [c_1005]
    vmovss xmm1, [c_one]
    vsubss xmm1, xmm1, xmm2
    vbroadcastss xmm1, xmm1
    vmovhlps xmm2, xmm0, xmm0
    vfmadd231ps xmm0, xmm2, xmm1
    ; ---- add the core, clamp, mouse, integrate ----
    vhaddps ymm1, ymm8, ymm10
    vextractf128 xmm2, ymm1, 1
    vaddps xmm1, xmm1, xmm2
    vhaddps xmm1, xmm1, xmm1
    vbroadcastss xmm2, [c_nscale]
    vfmadd231ps xmm0, xmm1, xmm2    ; force x, y
    vmovq xmm0, xmm0
    vdpps xmm1, xmm0, xmm0, 0x31
    vcomiss xmm1, [c_fmax2]
    jbe .noclamp
    vsqrtss xmm1, xmm1, xmm1
    vmovss xmm2, [c_fmax]
    vdivss xmm2, xmm2, xmm1
    vbroadcastss xmm2, xmm2
    vmulps xmm0, xmm0, xmm2
.noclamp:
    vmovss xmm3, [r8+rbx*4]
    vinsertps xmm3, xmm3, [r9+rbx*4], 0x10      ; position
    cmp dword [mouse_on], 0
    je .nomouse
    vmovq xmm4, [mouse_pos]
    vsubps xmm4, xmm3, xmm4         ; away from cursor
    vdpps xmm5, xmm4, xmm4, 0x31
    vaddss xmm5, xmm5, [c_one]
    vsqrtss xmm5, xmm5, xmm5        ; r
    vmovss xmm6, [mouse_par]
    vcomiss xmm5, xmm6
    jae .nomouse
    vdivss xmm7, xmm5, xmm6
    vmovss xmm6, [c_one]
    vsubss xmm6, xmm6, xmm7         ; 1 - r/R
    vdivss xmm7, xmm6, xmm5
    vmovss xmm1, [mouse_par+4]
    vxorps xmm2, xmm2, xmm2
    vcomiss xmm1, xmm2
    jae .pushing
    ; Gravity lets go of particles that are already packed tight. Otherwise it
    ; crushes thousands into one spot and every one of them is a neighbour.
    vmovss xmm3, [c_pack]
    vsubss xmm3, xmm3, [crowding]
    vmulss xmm3, xmm3, [c_packr]
    vmaxss xmm3, xmm3, xmm2
    vminss xmm3, xmm3, [c_one]
    vmulss xmm1, xmm1, xmm3
    vmovss xmm3, [r8+rbx*4]
    vinsertps xmm3, xmm3, [r9+rbx*4], 0x10      ; position again
.pushing:
    vmulss xmm1, xmm7, xmm1
    vbroadcastss xmm1, xmm1
    vfmadd231ps xmm0, xmm4, xmm1    ; push / pull
    vmulss xmm1, xmm7, [mouse_par+8]
    vshufps xmm4, xmm4, xmm4, 0xE1  ; y, x
    vmulss xmm2, xmm1, xmm4
    vsubss xmm2, xmm0, xmm2
    vbroadcastss xmm1, xmm1
    vfmadd231ps xmm0, xmm4, xmm1
    vmovss xmm0, xmm0, xmm2         ; swirl: += (-y, x)
    vmulss xmm1, xmm6, [mouse_par+12]
    vbroadcastss xmm1, xmm1
    vmovq xmm2, [mouse_vel]
    vfmadd231ps xmm0, xmm2, xmm1    ; drag along
.nomouse:
    lea rdx, [su]
    lea rcx, [sv]
    vmovss xmm4, [rdx+rbx*4]
    vinsertps xmm4, xmm4, [rcx+rbx*4], 0x10
    vfmadd231ps xmm4, xmm0, [c_dt]
    vmulps xmm4, xmm4, [c_damp]
    vminps xmm4, xmm4, [c_vmax]
    vmaxps xmm4, xmm4, [c_vmin]
    vfmadd231ps xmm3, xmm4, [c_dt]
    vmovaps xmm5, [size2]
    vxorps xmm1, xmm1, xmm1
    vcmpltps xmm2, xmm3, xmm1
    vandps xmm2, xmm2, xmm5
    vaddps xmm3, xmm3, xmm2
    vcmpgeps xmm2, xmm3, xmm5
    vandps xmm2, xmm2, xmm5
    vsubps xmm3, xmm3, xmm2
    lea rdx, [px]
    vmovss [rdx+rbx*4], xmm3
    vextractps [rdx+rbx*4+py-px], xmm3, 1
    vmovss [rdx+rbx*4+vx-px], xmm4
    vextractps [rdx+rbx*4+vy-px], xmm4, 1
    mov eax, [r10+rbx*4]
    mov [rdx+rbx*4+ty-px], eax
    mov eax, [crowding]
    mov [rdx+rbx*4+cr-px], eax
    inc ebx
    cmp ebx, r12d
    jb .particle
.rowdone:
    mov eax, [cy_]
    inc eax
    mov [cy_], eax
    cmp eax, [ncy]
    jb .cellrow
    LEAVE_ALL

; List the runs of neighbours that a circle of squared radius ymm1 can reach, in
; neighbour rows ecx..2*ROWS. Returns rdi = end of the list.
.build:
    vbroadcastss ymm0, [r9+rbx*4]
    vmovaps ymm2, [ylo]
    vsubps ymm2, ymm2, ymm0
    vsubps ymm0, ymm0, [yhi]
    vmaxps ymm0, ymm0, ymm2
    vmaxps ymm0, ymm0, [c_zero]     ; vertical distance to each row
    vfnmadd231ps ymm1, ymm0, ymm0
    vmaxps ymm2, ymm1, [c_zero]
    vsqrtps ymm2, ymm2              ; half-width of the circle there
    vmovaps ymm1, ymm2
    vbroadcastss ymm0, [r8+rbx*4]
    vsubps ymm2, ymm0, ymm1
    vaddps ymm0, ymm0, ymm1
    vmulps ymm2, ymm2, [cellsx]
    vmulps ymm0, ymm0, [cellsx]
    vroundps ymm2, ymm2, 1
    vcvttps2dq ymm2, ymm2
    vcvttps2dq ymm0, ymm0
    vmovdqa [xlo], ymm2
    vmovdqa [xhi], ymm0
    lea rsi, [rowcell]
    lea rdi, [runs]
    cmp dword [xlo+ROWS*4], 0       ; the middle row is the widest
    jl .wrapx
    mov eax, [xhi+ROWS*4]
    cmp eax, [ncx]
    jge .wrapx
.fast:
    mov edx, [rsi+rcx*4]
    mov eax, edx
    add edx, [rsi+rcx*4+xlo-rowcell]
    add eax, [rsi+rcx*4+xhi-rowcell]
    mov edx, [r15+rdx*4]
    mov eax, [r15+rax*4+4]
    mov [rdi], edx
    mov [rdi+4], eax
    mov dword [rdi+8], 0
    mov r11d, [rsi+rcx*4+yshift-rowcell]
    mov [rdi+12], r11d
    lea r11, [rdi+16]
    cmp edx, eax
    cmovb rdi, r11                  ; drop empty runs
    inc ecx
    cmp ecx, 2*ROWS+1
    jb .fast
    ret
.wrapx:                             ; near the left/right edge: split where it wraps
    vmovss xmm1, [rsi+rcx*4+yshift-rowcell]
    mov r11d, [rsi+rcx*4+xlo-rowcell]
    mov r13d, [rsi+rcx*4+xhi-rowcell]
    mov edx, [ncx]
    vxorps xmm2, xmm2, xmm2
    test r11d, r11d
    js .wl
    cmp r13d, edx
    jge .wr
    call .addrun
    jmp .wnext
.wl:
    push r13
    lea r13d, [rdx-1]
    add r11d, edx
    vmovss xmm2, [size2]
    call .addrun
    pop r13
    xor r11d, r11d
    vxorps xmm2, xmm2, xmm2
    call .addrun
    jmp .wnext
.wr:
    push r13
    lea r13d, [rdx-1]
    call .addrun
    pop r13
    sub r13d, edx
    xor r11d, r11d
    vsubss xmm2, xmm2, [size2]
    call .addrun
.wnext:
    inc ecx
    cmp ecx, 2*ROWS+1
    jb .wrapx
    ret
.addrun:                            ; columns r11d..r13d of neighbour row ecx, shift xmm2, xmm1
    mov eax, [rsi+rcx*4]
    add r11d, eax
    add eax, r13d
    mov r11d, [r15+r11*4]
    mov eax, [r15+rax*4+4]
    cmp r11d, eax
    jae .norun
    mov [rdi], r11d
    mov [rdi+4], eax
    vmovss [rdi+8], xmm2
    vmovss [rdi+12], xmm1
    add rdi, 16
.norun:
    ret


; void sim_export(void* out, float back): x, y, crowding, kind for every particle, 8 at
; a time. back = how much of the last step is still to come, 1..0: positions slide
; smoothly from one step to the next.
global sim_export
sim_export:
    lea r8, [px]
    mov edx, [npart]
    xor eax, eax
    vmovss xmm0, [c_dt]
    vmulss xmm1, xmm0, xmm1
    vxorps xmm0, xmm0, xmm0
    vsubss xmm1, xmm0, xmm1
    vmovups [rsp+8], xmm6           ; in our shadow space
    vbroadcastss ymm6, xmm1
    vpbroadcastd ymm5, [c_kind]
.l: vmovaps ymm0, [r8+rax*4]
    vmovaps ymm1, [r8+rax*4+py-px]
    vmovaps ymm2, [r8+rax*4+vx-px]
    vmovaps ymm3, [r8+rax*4+vy-px]
    vfmadd231ps ymm0, ymm2, ymm6
    vfmadd231ps ymm1, ymm3, ymm6
    vmovaps ymm2, [r8+rax*4+cr-px]
    vpand ymm3, ymm5, [r8+rax*4+ty-px]
    vunpcklps ymm4, ymm0, ymm1      ; transpose to x y s k
    vunpckhps ymm0, ymm0, ymm1
    vunpcklps ymm1, ymm2, ymm3
    vunpckhps ymm2, ymm2, ymm3
    vmovlhps xmm3, xmm4, xmm1
    vmovups [rcx], xmm3
    vunpckhpd xmm3, xmm4, xmm1
    vmovups [rcx+16], xmm3
    vmovlhps xmm3, xmm0, xmm2
    vmovups [rcx+32], xmm3
    vunpckhpd xmm3, xmm0, xmm2
    vmovups [rcx+48], xmm3
    vunpcklpd ymm3, ymm4, ymm1
    vextractf128 [rcx+64], ymm3, 1
    vunpckhpd ymm3, ymm4, ymm1
    vextractf128 [rcx+80], ymm3, 1
    vunpcklpd ymm3, ymm0, ymm2
    vextractf128 [rcx+96], ymm3, 1
    vunpckhpd ymm3, ymm0, ymm2
    vextractf128 [rcx+112], ymm3, 1
    sub rcx, -128
    add eax, 8
    cmp eax, edx
    jb .l
    vzeroupper
    vmovups xmm6, [rsp+8]
    ret

; void sim_mark_tiles(void): call once per step. Every tile a particle can touch is
; good for TILE_TTL more steps, all others get one step older.
global sim_mark_tiles
sim_mark_tiles:
    push rbx
    push rsi
    push rdi
    lea rdi, [tiles]
    mov esi, [tilew]
    add esi, 2                      ; bytes per tile row
    mov ecx, [tileh]
    add ecx, 2
    imul ecx, esi
    vpcmpeqd ymm0, ymm0, ymm0
    vpabsb ymm0, ymm0               ; 1 in every byte
    xor eax, eax
.age:
    vmovdqu ymm1, [rdi+rax]
    vpsubusb ymm1, ymm1, ymm0
    vmovdqu [rdi+rax], ymm1
    add eax, 32
    cmp eax, ecx
    jb .age
    vcvtdq2ps xmm5, [c_tile]
    vmovaps xmm4, [c_one4]
    vdivps xmm5, xmm4, xmm5
    lea r8, [px]
    mov r9d, [npart]
    mov bl, TILE_TTL
    xor eax, eax
.p: vmovss xmm0, [r8+rax*4]
    vinsertps xmm0, xmm0, [r8+rax*4+py-px], 0x10
    vmovlhps xmm0, xmm0, xmm0       ; x y x y
    vmovss xmm1, [r8+rax*4+cr-px]
    vcmpltss xmm1, xmm1, [c_alone]
    vbroadcastss xmm1, xmm1
    vmovss xmm2, [r8+rax*4+vx-px]   ; a fast bead is drawn up to half a step behind
    vmovss xmm3, [r8+rax*4+vy-px]
    vmulss xmm2, xmm2, xmm2
    vfmadd231ss xmm2, xmm3, xmm3
    vsqrtss xmm2, xmm2, xmm2
    vmulss xmm2, xmm2, [c_dt]
    vmulss xmm2, xmm2, [c_half]
    vbroadcastss xmm3, xmm2
    vmovaps xmm2, [c_reach1]
    vfmadd231ps xmm2, xmm3, [c_outward]
    vmovaps xmm3, [c_reach]
    vblendvps xmm2, xmm3, xmm2, xmm1
    vaddps xmm2, xmm2, xmm0
    vfmadd213ps xmm2, xmm5, xmm4    ; +1 for the border, which also keeps it positive
    vfmadd213ps xmm0, xmm5, xmm4
    vcvttps2dq xmm2, xmm2
    vcvttps2dq xmm0, xmm0
    vmovq rcx, xmm2                 ; left, top
    vpextrq rdx, xmm2, 1            ; right, bottom
    vmovq r11, xmm0                 ; its own tile
    mov r10, rcx
    shr r10, 32
    mov ecx, ecx
    imul r10d, esi
    add r10, rdi
    mov [r10+rcx], bl
    push rdx
    mov edx, edx
    mov [r10+rdx], bl
    push r11
    mov r11d, r11d
    mov [r10+r11], bl
    mov r10d, [rsp+4]               ; middle row
    imul r10d, esi
    add r10, rdi
    mov [r10+rcx], bl
    mov [r10+r11], bl
    mov [r10+rdx], bl
    mov r10d, [rsp+12]              ; bottom row
    imul r10d, esi
    add r10, rdi
    mov [r10+rcx], bl
    mov [r10+r11], bl
    mov [r10+rdx], bl
    add rsp, 16
    inc eax
    cmp eax, r9d
    jb .p
    pop rdi
    pop rsi
    pop rbx
    vzeroupper
    ret

; int sim_list_tiles(void* out): the tiles to redraw, joined into horizontal strips:
; left, top, right, bottom as floats. -> eax = how many, at most (tilew/2+1)*tileh
global sim_list_tiles
sim_list_tiles:
    push rbx
    push rsi
    lea r8, [tiles]
    mov esi, [tilew]
    add r8, rsi
    add r8, 2                       ; first real row
    xor eax, eax                    ; strips so far
    xor r9d, r9d                    ; row
.row:
    mov edx, 1
.find:
    cmp edx, esi
    ja .next
    inc edx
    cmp byte [r8+rdx-1], 0
    je .find
    lea r10d, [rdx-2]               ; first tile of the strip
.run:
    cmp edx, esi
    ja .end
    inc edx
    cmp byte [r8+rdx-1], 0
    jne .run
    dec edx
.end:
    lea r11d, [rdx-1]               ; one past its last tile
    vmovd xmm0, r10d
    vpinsrd xmm0, xmm0, r9d, 1
    vpinsrd xmm0, xmm0, r11d, 2
    lea ebx, [r9+1]
    vpinsrd xmm0, xmm0, ebx, 3
    vpmulld xmm0, xmm0, [c_tile]
    vcvtdq2ps xmm0, xmm0
    vmovups [rcx], xmm0
    add rcx, 16
    inc eax
    jmp .find
.next:
    lea r8, [r8+rsi+2]
    inc r9d
    cmp r9d, [tileh]
    jb .row
    pop rsi
    pop rbx
    ret
