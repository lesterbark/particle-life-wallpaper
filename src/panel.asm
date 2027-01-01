; The settings panel: sliders, switches and the color-against-color grid. It changes the
; values of settings.asm directly, so the desktop follows while you drag, and writes them
; to settings.ini when you let go.
;
; panel_ui walks over every control on the page. Drawing and finding what's under the mouse
; are the same walk, so they can't disagree. Coordinates are for 100% display scaling.
extern BeginPaint, EndPaint, InvalidateRect, SetCapture, ReleaseCapture, SetTimer, ShowWindow
extern GetDpiForSystem, AdjustWindowRectExForDpi, SystemParametersInfoW, LoadCursorW, DrawTextW
extern CreateCompatibleDC, DeleteDC, CreateDIBSection, SelectObject, DeleteObject, CreateFontW
extern SetBkMode, SetTextColor, BitBlt, GdiFlush, DwmSetWindowAttribute, LoadLibraryW, GetProcAddress

%define NSLOTS    5
%define PANEL_W   440
%define PANEL_H   698
%define ROW_H     53
%define TRACK_X   31
%define TRACK_W   378
; what a control is: below 32 a tray menu command, else
%define ID_TAB    0x40
%define ID_RESET  0x50
%define ID_SLOT   0x60                ; 0-4
%define ID_LOAD   0x70
%define ID_SAVE   0x71
%define ID_ROW    0x100
%define ID_CELL   0x200
%define ID_COLOR  0x300
%define C_BACK    0x0F1322
%define C_CARD    0x1C2440
%define C_HOT     0x2B3660
%define C_ACCENT  0x1689B8
%define C_WARN    0xB8354C
%define C_LINE    0x36406A
%define C_TEXT    0xE8EDFF
%define C_MUTED   0x9AA4C8
%define LEFT_     0
%define CENTER    1
%define RIGHT     2
%define SMALLF    0x10000
%define BOLDF     0x20000

%macro PROC 0
    push rbx
    push rbp
    push rsi
    push rdi
    push r12
    push r13
    push r14
    push r15
    sub rsp, 136
%endmacro
%macro ENDP 0
    add rsp, 136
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
; RRECT x, y, w, h, radius, color
%macro RRECT 6
    mov ecx, %1
    mov edx, %2
    mov r8d, %3
    mov r9d, %4
    mov r10d, %5
    mov r11d, %6
    call rrect
%endmacro
; TEXT x, y, w, h, string register or label, color, alignment | font
%macro TEXT 7
    mov r10, %5
    mov ecx, %1
    mov edx, %2
    mov r8d, %3
    mov r9d, %4
    mov r11d, %6
    mov eax, %7
    call text
%endmacro
; BUTTON x, y, w, h, label, id, register that's nonzero when it's the chosen one
%macro BUTTON 7
    mov r11d, %7
    mov ecx, %1
    mov edx, %2
    mov r8d, %3
    mov r9d, %4
    mov r10, %5
    mov eax, %6
    call button
%endmacro

; ROW page, name, low end, high end, min, max, step, decimals, curve, flags
; In the order of settable. curve: the slider is squared this many times, for finer low values.
%define F_AUTO 1                    ; 0 shows as "auto"
%macro ROW 10
    section .rdata
  %%a: WSTRING %2
  %%b: WSTRING %3
  %%c: WSTRING %4
    section .data
    dq %%a, %%b, %%c
    dd %5, %6, %7, %1, %9, %8, %10, 0
%endmacro
%define ROWSIZE 56

section .data
align 8
rowtab:
    ROW 0, 'Particle count', 'fewer', 'more (higher CPU use)', 0.0, 25000.0, 100.0, 0, 0, F_AUTO
    ROW 0, 'Number of colors', '1', '8', 1.0, 8.0, 1.0, 0, 0, 0
    ROW 0, 'Particle size', 'small', 'large', 0.3, 2.5, 0.05, 2, 0, 0
    ROW 0, 'Simulation speed', 'slow', 'fast', 0.1, 3.0, 0.05, 2, 0, 0
    ROW 0, 'Momentum', 'stops quickly', 'keeps moving', 0.0, 0.99, 0.01, 2, 0, 0
    ROW 0, 'Interaction range', 'short', 'long (higher CPU use)', 20.0, 100.0, 1.0, 0, 0, 0
    ROW 0, 'Minimum spacing', 'tight', 'wide', 5.0, 60.0, 1.0, 0, 0, 0
    ROW 0, 'Interaction strength', 'none', 'strong', 0.0, 5.0, 0.05, 2, 1, 0
    ROW 0, 'Crowding limit', 'loose groups', 'dense groups', 5.0, 300.0, 1.0, 0, 1, 0
    ROW 0, 'Crowding falloff', 'gradual', 'sudden', 0.005, 1.0, 0.005, 3, 2, 0
    ROW 2, 'Mutual agreement', 'low', 'high', 0.0, 3.0, 0.05, 2, 0, 0
    ROW 2, 'Chasing', 'calm', 'chaotic', 0.0, 3.0, 0.05, 2, 0, 0
    ROW 2, 'Same-color attraction', 'repel', 'attract', -1.0, 1.0, 0.02, 2, 0, 0
    ROW 2, 'Same-color variation', 'uniform', 'varied', 0.0, 1.0, 0.05, 2, 0, 0
    ROW 2, 'Drift speed', 'none', 'fast', 0.0, 20.0, 0.1, 1, 1, 0
    ROW 2, 'Minutes between new rules', 'short', 'long', 0.25, 60.0, 0.25, 2, 1, 0
    ROW 3, 'Hover radius', 'small', 'large', 20.0, 800.0, 5.0, 0, 0, 0
    ROW 3, 'Hover force', 'attract', 'repel', -1000.0, 1000.0, 10.0, 0, 0, 0
    ROW 3, 'Hover drag', 'none', 'strong', 0.0, 100.0, 1.0, 0, 0, 0
    ROW 3, 'Gravity radius (hold left button)', 'small', 'large', 50.0, 1500.0, 10.0, 0, 0, 0
    ROW 3, 'Gravity strength', 'none', 'strong', 0.0, 1500.0, 10.0, 0, 0, 0
    ROW 3, 'Gravity rotation', 'counterclockwise', 'clockwise', -800.0, 800.0, 10.0, 0, 0, 0
    ROW 3, 'Burst radius (release button)', 'small', 'large', 50.0, 1500.0, 10.0, 0, 0, 0
    ROW 3, 'Burst strength', 'none', 'strong', 0.0, 3000.0, 20.0, 0, 0, 0
    ROW 4, 'Membrane threshold', 'small groups', 'large groups only', 1.5, 12.0, 0.1, 1, 0, 0
    ROW 4, 'Membrane brightness', 'off', 'bright', 0.0, 2.0, 0.05, 2, 0, 0
    ROW 4, 'Body brightness', 'off', 'bright', 0.0, 1.0, 0.01, 2, 0, 0
    ROW 4, 'Lone particle brightness', 'hidden', 'full', 0.0, 1.0, 0.05, 2, 0, 0
rowtab_end:
%define NROWS ((rowtab_end-rowtab)/ROWSIZE)
%if NROWS != (settable_end-settable)/SETSIZE
  %error "rowtab and settable don't match"
%endif
tabnames:  dq t_sim, t_rules, t_random, t_mouse, t_look
modenames: dq t_drift, t_evolve, t_random2, t_own      ; modes 0-3
switches:  dq s_memb, membranes, s_smooth, smooth, s_mixed, mixed, t_dim, dimlone     ; commands 6-9
pow10:     dd 1.0, 10.0, 100.0, 1000.0
f_abs:     dd 0x7fffffff
f_96:      dd 96.0
f_trackx:  dd 31.0
f_trackw:  dd 378.0
f_100th:   dd 0.01
f_inv50:   dd -0.02
f_mone:    dd -1.0
f_005:     dd 0.05
dark:      dd 1
; where the slot number goes in the texts above
slotnums:  dq t_load+10*2, t_save+13*2, t_over+13*2, t_saved+14*2, t_loaded+5*2
align 8
bmi:       dd 40, 0, 0
           dw 1, 32
           dd 0, 0, 0, 0, 0, 0
custcolors: times 16 dd 0x00FFFFFF
WSTR t_load,    'Load slot 1'
WSTR t_save,    'Save to slot 1'
WSTR t_over,    'Replace slot 1?'
WSTR t_locked,  'Slot 1 is locked'
WSTR t_saved,   'Saved to slot 1: rules, sliders, colors and switches'
WSTR t_loaded,  'Slot 1 loaded'

section .rdata
WSTR p_class,   'ParticleWallpaperPanel'
WSTR p_title,   'Particle wallpaper'
WSTR p_font,    'Segoe UI'
WSTR p_comdlg,  'comdlg32.dll'
p_choose: db 'ChooseColorW', 0
WSTR t_sim,     'Particles'
WSTR t_rules,   'Rules'
WSTR t_random,  'Random'
WSTR t_mouse,   'Mouse'
WSTR t_look,    'Look'
WSTR t_drift,   'Drift slowly'
WSTR t_evolve,  'New rules every few minutes'
WSTR t_random2, 'Random rules'
WSTR t_own, 'Custom'
WSTR t_reset, 'Reset this page'
WSTR t_file,    'Open settings file'
WSTR t_auto,    'auto'
WSTR t_dbl, 'Double-click a slider to reset it'
WSTR t_nosave,  "Can't save: this folder is read-only"
WSTR t_grid, 'Drag a square up to attract, down to repel. Double-click for 0'
WSTR t_legend, 'Each row: how that color reacts to the others'
WSTR t_to, 'is attracted to'
WSTR t_from, 'is repelled by'
WSTR t_meh,     'ignores'
WSTR t_colors, 'Colors (the last one is the background)'
WSTR r_own, 'Inactive while custom rules are in use'
WSTR r_drift, 'Requires "Drift slowly"'
WSTR r_evolve,  'Requires "New rules every few minutes"'
WSTR r_memb, 'Requires Membranes'
WSTR r_dim, 'Requires Dim lone particles'

section .bss
alignb 16
ps:        resb 80
pwc:       resb 72
alignb 16
rc:        resd 4
numbuf:    resw 40
cc:        resb 72
alignb 8
hpanel:    resq 1
memdc:     resq 1
dib:       resq 1
olddib:    resq 1
pixels:    resq 1
fonts:     resq 3
ppos:      resq 1
psize:     resq 2
dpi:       resd 1
bmw:       resd 1
bmh:       resd 1
ui_k:      resd 1                   ; real pixels per coordinate
tab:       resd 1
drawing:   resd 1
mx:        resd 1
my:        resd 1
hot:       resd 1                   ; the control under the mouse
drag:      resd 1                   ; the one being dragged
drag_y:    resd 1
drag_v:    resd 1
nosave:    resd 1
slot:      resd 1                   ; the chosen save slot, 0-4
armed:     resd 1                   ; the next click on Save replaces what is in it
said:      resd 1                   ; show notice for this many more timer ticks
alignb 8
notice:    resq 1

section .text
; ---- drawing ----
; Rounded rectangle with smooth edges; radius = half the size makes a circle.
; ecx, edx, r8d, r9d = x, y, w, h; r10d = radius; r11d = 0xRRGGBB
rrect:
    cmp dword [drawing], 0
    jne .draw
    ret
.draw:
    PROC
    mov ebx, r11d
    lea eax, [rcx+r8]
    vcvtsi2ss xmm6, xmm6, ecx
    vcvtsi2ss xmm8, xmm8, eax
    lea eax, [rdx+r9]
    vcvtsi2ss xmm7, xmm7, edx
    vcvtsi2ss xmm9, xmm9, eax
    vcvtsi2ss xmm10, xmm10, r10d
    vmovss xmm0, [ui_k]
    vmulss xmm6, xmm6, xmm0
    vroundss xmm6, xmm6, xmm6, 0
    vmulss xmm7, xmm7, xmm0
    vroundss xmm7, xmm7, xmm7, 0
    vmulss xmm8, xmm8, xmm0
    vroundss xmm8, xmm8, xmm8, 0
    vmulss xmm9, xmm9, xmm0
    vroundss xmm9, xmm9, xmm9, 0
    vmulss xmm10, xmm10, xmm0
    vcvttss2si r12d, xmm6
    vcvttss2si r13d, xmm7
    vcvttss2si r14d, xmm8
    vcvttss2si r15d, xmm9
    vmovss xmm0, [c_half]
    vaddss xmm11, xmm6, xmm8
    vmulss xmm11, xmm11, xmm0       ; center
    vaddss xmm12, xmm7, xmm9
    vmulss xmm12, xmm12, xmm0
    vsubss xmm8, xmm8, xmm6
    vmulss xmm8, xmm8, xmm0
    vsubss xmm8, xmm8, xmm10        ; half size, without the rounding
    vsubss xmm9, xmm9, xmm7
    vmulss xmm9, xmm9, xmm0
    vsubss xmm9, xmm9, xmm10
    xor eax, eax
    test r12d, r12d
    cmovs r12d, eax
    test r13d, r13d
    cmovs r13d, eax
    cmp r14d, [bmw]
    cmovg r14d, [bmw]
    cmp r15d, [bmh]
    cmovg r15d, [bmh]
    call GdiFlush                   ; text drawn before us has to be there
    vmovd xmm13, ebx
    vpmovzxbd xmm13, xmm13
    vcvtdq2ps xmm13, xmm13
    vmovss xmm14, [f_abs]
    vxorps xmm15, xmm15, xmm15
.y: cmp r13d, r15d
    jge .done
    mov eax, r13d
    imul eax, [bmw]
    mov rdi, [pixels]
    lea rdi, [rdi+rax*4]
    vcvtsi2ss xmm5, xmm15, r13d
    vaddss xmm5, xmm5, [c_half]
    vsubss xmm5, xmm5, xmm12
    vandps xmm5, xmm5, xmm14
    vsubss xmm5, xmm5, xmm9
    mov esi, r12d
.x: cmp esi, r14d
    jge .next
    vcvtsi2ss xmm4, xmm15, esi
    vaddss xmm4, xmm4, [c_half]
    vsubss xmm4, xmm4, xmm11
    vandps xmm4, xmm4, xmm14
    vsubss xmm4, xmm4, xmm8
    vmaxss xmm0, xmm4, xmm15
    vmaxss xmm1, xmm5, xmm15
    vmulss xmm0, xmm0, xmm0
    vfmadd231ss xmm0, xmm1, xmm1
    vsqrtss xmm0, xmm0, xmm0
    vmaxss xmm1, xmm4, xmm5
    vminss xmm1, xmm1, xmm15
    vaddss xmm0, xmm0, xmm1
    vsubss xmm0, xmm0, xmm10        ; distance to the edge, negative inside
    vmovss xmm1, [c_half]
    vsubss xmm0, xmm1, xmm0
    vmaxss xmm0, xmm0, xmm15
    vminss xmm0, xmm0, [c_one]
    vbroadcastss xmm0, xmm0
    vpmovzxbd xmm1, [rdi+rsi*4]
    vcvtdq2ps xmm1, xmm1
    vsubps xmm2, xmm13, xmm1
    vfmadd231ps xmm1, xmm2, xmm0
    vcvtps2dq xmm1, xmm1
    vpackusdw xmm1, xmm1, xmm1
    vpackuswb xmm1, xmm1, xmm1
    vmovd [rdi+rsi*4], xmm1
    inc esi
    jmp .x
.next:
    inc r13d
    jmp .y
.done:
    ENDP

; ecx, edx, r8d, r9d = x, y, w, h; r10 = string; r11d = color; eax = alignment | font
text:
    cmp dword [drawing], 0
    jne .draw
    ret
.draw:
    PROC
    mov ebx, eax
    mov rdi, r10
    bswap r11d                      ; GDI wants blue first
    shr r11d, 8
    mov r12d, r11d
    add r8d, ecx
    add r9d, edx
    mov [rc], ecx
    mov [rc+4], edx
    mov [rc+8], r8d
    mov [rc+12], r9d
    vcvtdq2ps xmm0, [rc]
    vbroadcastss xmm1, [ui_k]
    vmulps xmm0, xmm0, xmm1
    vcvtps2dq xmm0, xmm0
    vmovdqa [rc], xmm0
    mov eax, ebx
    shr eax, 16
    lea rcx, [fonts]
    mov rsi, [rcx+rax*8]
    INVOKE SelectObject, [memdc], rsi
    INVOKE SetTextColor, [memdc], r12
    and ebx, 0xffff
    or ebx, 0x824                   ; one line, centered vertically, & is just &
    INVOKE DrawTextW, [memdc], rdi, -1, rc, rbx
    ENDP

; xmm0 = number, ecx = decimals -> rax = its text
number:
    lea r8, [pow10]
    vmulss xmm0, xmm0, [r8+rcx*4]
    vcvtss2si eax, xmm0
    mov r9d, eax
    neg eax
    cmovs eax, r9d                  ; absolute value
    lea r8, [numbuf+78]
    mov word [r8], 0
    mov r10d, 10
    xor r11d, r11d
.l: xor edx, edx
    div r10d
    add edx, '0'
    sub r8, 2
    mov [r8], dx
    inc r11d
    cmp r11d, ecx
    jne .more
    sub r8, 2
    mov word [r8], '.'
.more:
    cmp r11d, ecx
    jle .l                          ; at least one digit before the point
    test eax, eax
    jnz .l
    test r9d, r9d
    jns .pos
    sub r8, 2
    mov word [r8], '-'
.pos:
    mov rax, r8
    ret

; ---- controls ----
; Is the mouse in this rectangle? Same arguments as rrect, eax = id. Keeps all but r10.
; ZF clear if the control should light up.
hit:
    mov r10d, [mx]
    sub r10d, ecx
    cmp r10d, r8d
    jae .no
    mov r10d, [my]
    sub r10d, edx
    cmp r10d, r9d
    jae .no
    mov [hot], eax
    cmp dword [drag], 0
    jne .no
    or r10d, 1
    ret
.no:
    cmp [drag], eax
    sete r10b
    test r10b, r10b
    ret

; ecx, edx, r8d, r9d = x, y, w, h; r10 = label; eax = id; r11d = chosen
button:
    PROC
    mov r12d, ecx
    mov r13d, edx
    mov r14d, r8d
    mov r15d, r9d
    mov rdi, r10
    mov ebx, C_CARD
    call hit
    mov eax, C_HOT
    cmovnz ebx, eax
    test r11d, r11d
    mov eax, C_ACCENT
    cmovnz ebx, eax
    RRECT r12d, r13d, r14d, r15d, 8, ebx
    TEXT r12d, r13d, r14d, r15d, rdi, C_TEXT, CENTER
    ENDP

; ecx = row -> xmm0 = its value as shown, r8 = its settable entry, r9 = its rowtab entry
row_get:
    imul eax, ecx, SETSIZE
    lea r8, [settable]
    add r8, rax
    imul eax, ecx, ROWSIZE
    lea r9, [rowtab]
    add r9, rax
    mov rax, [r8+16]
    vmovss xmm0, [rax]
    cmp dword [r8+36], 0
    je .float
    vcvtsi2ss xmm0, xmm0, dword [rax]
.float:
    vdivss xmm0, xmm0, [r8+32]
    ret

; ecx = row, xmm0 = value as shown
row_set:
    imul eax, ecx, SETSIZE
    lea r8, [settable]
    add r8, rax
    vmulss xmm0, xmm0, [r8+32]
    vmovd eax, xmm0
    cmp dword [r8+36], 0
    je .put
    vcvtss2si eax, xmm0
.put:
    mov r8, [r8+16]
    mov [r8], eax
    lock or dword [dirty], 1
    ret

; ecx = row -> rax = why it does nothing right now, or 0
row_off:
    xor eax, eax
    mov rdx, [mode]
    cmp ecx, 10
    jb .ret
    cmp ecx, 13
    ja .drift
    lea r8, [r_own]
    cmp edx, 3
    cmove rax, r8
    ret
.drift:
    cmp ecx, 14
    jne .evolve
    lea r8, [r_drift]
    test edx, edx
    cmovnz rax, r8
    ret
.evolve:
    cmp ecx, 15
    jne .look
    lea r8, [r_evolve]
    cmp edx, 1
    cmovne rax, r8
    ret
.look:
    cmp ecx, 24
    jb .ret
    cmp ecx, 27
    je .dim
    lea r8, [r_memb]
    cmp dword [membranes], 0
    cmove rax, r8
    ret
.dim:
    lea r8, [r_dim]
    cmp dword [dimlone], 0
    cmove rax, r8
.ret:
    ret

; ecx = row, edx = y
slider:
    PROC
    mov ebx, ecx
    mov r13d, edx
    call row_get
    mov rsi, r9
    vmovss xmm1, [rsi+24]
    vmovss xmm2, [rsi+28]
    vmovss xmm3, xmm0, xmm0
    vsubss xmm3, xmm3, xmm1
    vsubss xmm2, xmm2, xmm1
    vdivss xmm3, xmm3, xmm2
    vxorps xmm2, xmm2, xmm2
    vmaxss xmm3, xmm3, xmm2
    vminss xmm3, xmm3, [c_one]
    mov ecx, [rsi+40]
.root:
    dec ecx
    js .knob
    vsqrtss xmm3, xmm3, xmm3
    jmp .root
.knob:
    vmulss xmm3, xmm3, [f_trackw]
    vcvtss2si r14d, xmm3
    add r14d, TRACK_X               ; middle of the knob
    mov ecx, [rsi+44]
    call number
    mov rdi, rax
    test dword [rsi+48], F_AUTO
    jz .shown
    mov ecx, ebx
    call row_get
    vxorps xmm1, xmm1, xmm1
    vucomiss xmm0, xmm1
    lea rax, [t_auto]
    cmove rdi, rax
.shown:
    mov ecx, ebx
    call row_off
    mov r12, rax
    TEXT 24, r13d, 270, 20, [rsi], C_TEXT, LEFT_
    TEXT 296, r13d, 120, 20, rdi, C_TEXT, RIGHT | BOLDF
    lea edx, [r13+25]
    RRECT 24, edx, 392, 4, 2, C_LINE
    mov ebp, C_ACCENT
    mov eax, C_LINE
    test r12, r12
    cmovnz ebp, eax
    lea edx, [r13+25]
    lea r8d, [r14-24]
    RRECT 24, edx, r8d, 4, 2, ebp
    mov ecx, 16
    mov edx, r13d
    mov r8d, 408
    mov r9d, ROW_H-2
    lea eax, [rbx+ID_ROW]
    call hit
    mov r15d, 7
    mov eax, 8
    cmovnz r15d, eax                ; the knob grows under the mouse
    mov ebp, C_TEXT
    mov eax, C_MUTED
    test r12, r12
    cmovnz ebp, eax
    mov ecx, r14d
    sub ecx, r15d
    lea edx, [r13+27]
    sub edx, r15d
    lea r8d, [r15*2]
    RRECT ecx, edx, r8d, r8d, r15d, ebp
    lea r15d, [r13+30]
    test r12, r12
    jnz .off
    TEXT 24, r15d, 190, 18, [rsi+8], C_MUTED, LEFT_ | SMALLF
    TEXT 226, r15d, 190, 18, [rsi+16], C_MUTED, RIGHT | SMALLF
    jmp .done
.off:
    TEXT 24, r15d, 392, 18, r12, C_MUTED, LEFT_ | SMALLF
.done:
    ENDP

; ecx = row, column -> xmm0 = the rule as shown: 1 attracts, -1 repels. Clobbers rax.
cell_get:
    lea rax, [goal]
    cmp qword [mode], 3
    jne .live
    lea rax, [custom]               ; edited just now
.live:
    vmovss xmm0, [rax+rcx*4]
    vmulss xmm0, xmm0, [f_inv50]
    ret

; ecx = x, edx = y of the middle, r8d = color number: a dot
dot:
    lea rax, [colors]
    mov r11d, [rax+r8*4]
    sub ecx, 7
    sub edx, 7
    mov r8d, 14
    mov r9d, 14
    mov r10d, 7
    jmp rrect

; Everything on the page. Fills in hot.
panel_ui:
    PROC
    mov dword [hot], 0
    xor ebx, ebx
.tabs:
    imul r12d, ebx, 82
    add r12d, 16
    lea rax, [tabnames]
    mov rsi, [rax+rbx*8]
    xor edi, edi
    cmp ebx, [tab]
    sete dil
    lea ebp, [rbx+ID_TAB]
    BUTTON r12d, 12, 78, 32, rsi, ebp, edi
    inc ebx
    cmp ebx, 5
    jb .tabs

    mov r13d, 60                    ; where the sliders start
    cmp dword [tab], 1
    je .rules
    cmp dword [tab], 4
    jne .sliders
    ; switches
    xor ebx, ebx
.switch:
    mov r12d, ebx
    and r12d, 1
    imul r12d, r12d, 206
    add r12d, 16
    mov r14d, ebx
    shr r14d, 1
    imul r14d, r14d, 42
    add r14d, 58
    lea rdi, [switches]
    mov eax, ebx
    shl eax, 4
    add rdi, rax
    mov ecx, r12d
    mov edx, r14d
    mov r8d, 202
    mov r9d, 38
    lea eax, [rbx+6]
    call hit
    mov ebp, C_CARD
    mov eax, C_HOT
    cmovnz ebp, eax
    RRECT r12d, r14d, 202, 38, 8, ebp
    lea ecx, [r12+12]
    TEXT ecx, r14d, 140, 38, [rdi], C_TEXT, LEFT_
    mov rax, [rdi+8]
    mov esi, [rax]
    mov ebp, C_ACCENT
    mov eax, C_LINE
    test esi, esi
    cmovz ebp, eax
    lea ecx, [r12+154]
    lea edx, [r14+10]
    RRECT ecx, edx, 36, 18, 9, ebp
    lea ecx, [r12+156]
    lea eax, [rcx+18]
    test esi, esi
    cmovnz ecx, eax
    lea edx, [r14+12]
    RRECT ecx, edx, 14, 14, 7, C_TEXT
    inc ebx
    cmp ebx, 4
    jb .switch
    ; colors
    TEXT 24, 374, 392, 20, t_colors, C_MUTED, LEFT_ | SMALLF
    xor ebx, ebx
.color:
    imul r12d, ebx, 44
    add r12d, 24
    lea rax, [colors]
    mov esi, [rax+rbx*4]
    mov ecx, r12d
    mov edx, 400
    mov r8d, 38
    mov r9d, 38
    lea eax, [rbx+ID_COLOR]
    call hit
    mov ebp, C_LINE
    mov eax, C_TEXT
    cmovnz ebp, eax
    RRECT r12d, 400, 38, 38, 9, ebp
    lea ecx, [r12+2]
    RRECT ecx, 402, 34, 34, 7, esi
    inc ebx
    cmp ebx, 9
    jb .color
    mov r13d, 152
.sliders:
    xor ebx, ebx
.row:
    imul eax, ebx, ROWSIZE
    lea rcx, [rowtab]
    mov eax, [rcx+rax+36]
    cmp eax, [tab]
    jne .skip
    mov ecx, ebx
    mov edx, r13d
    call slider
    add r13d, ROW_H
.skip:
    inc ebx
    cmp ebx, NROWS
    jb .row
    TEXT 24, 590, 392, 18, t_dbl, C_MUTED, CENTER | SMALLF
    xor edi, edi
    BUTTON 16, 612, 202, 32, t_reset, ID_RESET, edi
    BUTTON 222, 612, 202, 32, t_file, 21, edi
    jmp .done

.rules:
    xor ebx, ebx
.mode:
    mov r12d, ebx
    and r12d, 1
    imul r12d, r12d, 206
    add r12d, 16
    mov r14d, ebx
    shr r14d, 1
    imul r14d, r14d, 38
    add r14d, 58
    lea rax, [modenames]
    mov rsi, [rax+rbx*8]
    xor edi, edi
    cmp rbx, [mode]
    sete dil
    lea ebp, [rbx+10]
    BUTTON r12d, r14d, 202, 34, rsi, ebp, edi
    inc ebx
    cmp ebx, 4
    jb .mode
    TEXT 24, 138, 392, 20, t_legend, C_MUTED, LEFT_ | SMALLF
    ; the grid: 8 x 8 at most
    xor ebx, ebx
.gridrow:
    imul r13d, ebx, 42
    add r13d, 186                   ; y of this row
    imul ecx, ebx, 46
    add ecx, 78
    mov edx, 172
    mov r8d, ebx
    call dot
    lea edx, [r13+19]
    mov ecx, 36
    mov r8d, ebx
    call dot
    xor esi, esi
.cell:
    imul r12d, esi, 46
    add r12d, 57
    lea ebp, [rsi+rbx*8]
    mov ecx, ebp
    call cell_get
    vmovss [rsp+96], xmm0
    ; tint by the rule: green toward, red away
    mov eax, 0x1F9E5A
    mov ecx, 0xC93550
    vxorps xmm1, xmm1, xmm1
    vucomiss xmm0, xmm1
    cmovb eax, ecx
    vmovd xmm1, eax
    vpmovzxbd xmm1, xmm1
    vcvtdq2ps xmm1, xmm1
    mov eax, C_CARD
    vmovd xmm2, eax
    vpmovzxbd xmm2, xmm2
    vcvtdq2ps xmm2, xmm2
    vandps xmm0, xmm0, [f_abs]
    vminss xmm0, xmm0, [c_one]
    vbroadcastss xmm0, xmm0
    vsubps xmm1, xmm1, xmm2
    vfmadd231ps xmm2, xmm1, xmm0
    vcvtps2dq xmm2, xmm2
    vpackusdw xmm2, xmm2, xmm2
    vpackuswb xmm2, xmm2, xmm2
    vmovd r15d, xmm2
    mov ecx, r12d
    mov edx, r13d
    mov r8d, 42
    mov r9d, 38
    lea eax, [rbp+ID_CELL]
    call hit
    jz .plain
    lea ecx, [r12-2]
    lea edx, [r13-2]
    RRECT ecx, edx, 46, 42, 8, C_TEXT
.plain:
    RRECT r12d, r13d, 42, 38, 6, r15d
    vmovss xmm0, [rsp+96]
    mov ecx, 2
    call number
    mov rdi, rax
    TEXT r12d, r13d, 42, 38, rdi, C_TEXT, CENTER | SMALLF
    inc esi
    cmp esi, [s_types]
    jb .cell
    inc ebx
    cmp ebx, [s_types]
    jb .gridrow
    ; in words
    mov ebx, [drag]
    test ebx, ebx
    cmovz ebx, [hot]
    sub ebx, ID_CELL
    cmp ebx, 64
    jae .help
    mov ecx, 40
    mov edx, 562
    mov r8d, ebx
    shr r8d, 3
    call dot
    mov ecx, ebx
    call cell_get
    lea rdi, [t_to]
    vucomiss xmm0, [f_005]
    jae .said
    lea rdi, [t_from]
    vxorps xmm1, xmm1, xmm1
    vsubss xmm1, xmm1, [f_005]
    vucomiss xmm0, xmm1
    jbe .said
    lea rdi, [t_meh]
.said:
    TEXT 54, 550, 110, 24, rdi, C_TEXT, CENTER
    mov ecx, 178
    mov edx, 562
    mov r8d, ebx
    and r8d, 7
    call dot
    jmp .ruleend
.help:
    TEXT 24, 550, 392, 24, t_grid, C_MUTED, CENTER | SMALLF
.ruleend:
    xor edi, edi
    BUTTON 16, 612, 202, 32, s_restart, 1, edi
    BUTTON 222, 612, 202, 32, t_file, 21, edi
.done:
    ; save slots, on every page
    xor ebx, ebx
.slot:
    imul r12d, ebx, 38
    add r12d, 16
    lea ebp, [rbx+ID_SLOT]
    mov ecx, r12d
    mov edx, 654
    mov r8d, 34
    mov r9d, 32
    mov eax, ebp
    call hit
    mov esi, C_CARD
    mov eax, C_HOT
    cmovnz esi, eax
    mov eax, C_ACCENT
    cmp ebx, [slot]
    cmove esi, eax
    RRECT r12d, 654, 34, 32, 8, esi
    lea eax, [rbx+'1']
    mov [rsp+96], eax
    lea rdi, [rsp+96]
    mov esi, C_MUTED
    mov eax, C_TEXT
    bt [slots], ebx
    cmovc esi, eax
    TEXT r12d, 654, 34, 28, rdi, esi, CENTER
    bt [slots], ebx
    jnc .empty                      ; a dot marks the ones in use
    lea ecx, [r12+15]
    RRECT ecx, 678, 4, 4, 2, C_TEXT
.empty:
    inc ebx
    cmp ebx, NSLOTS
    jb .slot
    mov eax, [slot]
    bt [slots], eax
    jnc .noload
    xor edi, edi
    BUTTON 210, 654, 96, 32, t_load, ID_LOAD, edi
    jmp .savebutton
.noload:
    TEXT 210, 654, 96, 32, t_load, C_LINE, CENTER
.savebutton:
    cmp dword [slot], 0
    jne .cansave
    TEXT 310, 654, 114, 32, t_locked, C_LINE, CENTER
    jmp .notice
.cansave:
    cmp dword [armed], 0
    jne .replace
    xor edi, edi
    BUTTON 310, 654, 114, 32, t_save, ID_SAVE, edi
    jmp .notice
.replace:
    mov ecx, 310
    mov edx, 654
    mov r8d, 114
    mov r9d, 32
    mov eax, ID_SAVE
    call hit
    RRECT 310, 654, 114, 32, 8, C_WARN
    TEXT 310, 654, 114, 32, t_over, C_TEXT, CENTER
.notice:
    cmp dword [said], 0
    je .problem
    RRECT 0, 588, PANEL_W, 22, 0, C_ACCENT
    TEXT 0, 588, PANEL_W, 22, [notice], C_TEXT, CENTER | SMALLF
.problem:
    cmp dword [nosave], 0
    je .ret
    RRECT 0, 588, PANEL_W, 22, 0, 0x8A2438
    TEXT 0, 588, PANEL_W, 22, t_nosave, C_TEXT, CENTER | SMALLF
.ret:
    ENDP

; ---- changing things ----
; ecx = row: write it to settings.ini
row_save:
    PROC
    call row_get
    mov rsi, r8
    mov ecx, [r9+44]
    call number
    mov rdi, rax
    lea rcx, [inipath]
    call settings_create
    INVOKE WritePrivateProfileStringW, [rsi], [rsi+8], rdi, inipath
    call saved
    lock or dword [dirty], 3
    ENDP
; After a write, eax = whether it worked: our own change is no reason to reload the file
saved:
    sub rsp, 40
    xor ecx, ecx
    test eax, eax
    setz cl
    mov [nosave], ecx
    lea rcx, [inipath]
    call settings_seen
    add rsp, 40
    ret

; ecx = row: back to the built-in value
row_reset:
    PROC
    mov ebx, ecx
    call row_get
    mov rax, [r8+16]
    lea rcx, [boot]
    mov ecx, [rcx+rbx*4]
    mov [rax], ecx
    mov ecx, ebx
    call row_save
    ENDP

; the dragged slider follows the mouse
row_drag:
    PROC
    mov ebx, [drag]
    sub ebx, ID_ROW
    mov ecx, ebx
    call row_get
    vcvtsi2ss xmm0, xmm0, dword [mx]
    vsubss xmm0, xmm0, [f_trackx]
    vdivss xmm0, xmm0, [f_trackw]
    vxorps xmm1, xmm1, xmm1
    vmaxss xmm0, xmm0, xmm1
    vminss xmm0, xmm0, [c_one]
    mov ecx, [r9+40]
.square:
    dec ecx
    js .value
    vmulss xmm0, xmm0, xmm0
    jmp .square
.value:
    vmovss xmm1, [r9+28]
    vsubss xmm1, xmm1, [r9+24]
    vmulss xmm0, xmm0, xmm1
    vaddss xmm0, xmm0, [r9+24]
    vdivss xmm0, xmm0, [r9+32]
    vroundss xmm0, xmm0, xmm0, 0
    vmulss xmm0, xmm0, [r9+32]
    vmaxss xmm0, xmm0, [r9+24]
    vminss xmm0, xmm0, [r9+28]
    mov ecx, ebx
    call row_set
    ENDP

; Editing the grid: start from the rules on screen, and switch to "my own"
own_rules:
    PROC
    cmp qword [mode], 3
    je .ret
    call custom_start
    mov ecx, 13
    call command
.ret:
    ENDP

; ecx = color number: ask for a new one
pick_color:
    PROC
    mov ebx, ecx
    INVOKE LoadLibraryW, p_comdlg   ; only here, so the wallpaper doesn't carry it around
    mov rsi, rax
    test rax, rax
    jz .ret
    INVOKE GetProcAddress, rsi, p_choose
    mov rsi, rax
    test rax, rax
    jz .ret
    lea rdi, [cc]
    mov dword [rdi], 72
    mov rax, [hpanel]
    mov [rdi+8], rax
    lea rax, [colors]
    mov eax, [rax+rbx*4]
    bswap eax
    shr eax, 8
    mov [rdi+24], eax
    lea rax, [custcolors]
    mov [rdi+32], rax
    mov dword [rdi+40], 3           ; start from that color, show the full picker
    mov rcx, rdi
    call rsi
    test eax, eax
    jz .ret
    mov eax, [rdi+24]
    bswap eax
    shr eax, 8
    mov ecx, ebx
    call color_save
.ret:
    ENDP

; ecx = color number, eax = 0xRRGGBB: use it and write it to settings.ini
color_save:
    PROC
    mov ebx, ecx
    mov esi, eax
    call set_color
    lea rdi, [numbuf]
    mov ecx, 6
.hex:
    mov eax, esi
    shr eax, 20
    and eax, 15
    shl esi, 4
    lea edx, [rax+'0']
    add eax, 'A'-10
    cmp edx, '9'
    cmova edx, eax
    mov [rdi], edx                  ; and the end of the string
    add rdi, 2
    dec ecx
    jnz .hex
    lea eax, [rbx+'1']
    mov [rsp+96], eax
    lea rsi, [rsp+96]
    lea rax, [i_bg]
    cmp ebx, 8
    cmove rsi, rax
    lea rcx, [inipath]
    call settings_create
    INVOKE WritePrivateProfileStringW, i_color, rsi, numbuf, inipath
    call saved
    lock or dword [dirty], 1
    ENDP

reset_page:
    PROC
    xor ebx, ebx
.row:
    imul eax, ebx, ROWSIZE
    lea rcx, [rowtab]
    mov eax, [rcx+rax+36]
    cmp eax, [tab]
    jne .skip
    mov ecx, ebx
    call row_reset
.skip:
    inc ebx
    cmp ebx, NROWS
    jb .row
    cmp dword [tab], 4
    jne .ret
    xor ebx, ebx
.color:
    lea rcx, [bootrgb]
    mov eax, [rcx+rbx*4]
    mov ecx, ebx
    call color_save
    inc ebx
    cmp ebx, 9
    jb .color
.ret:
    ENDP

; ecx = 0-4: choose a slot
slot_pick:
    mov [slot], ecx
    mov dword [armed], 0
    lea r9d, [rcx+'1']
    lea r8, [slotnums]
    xor edx, edx
.l: mov rax, [r8+rdx*8]
    mov [rax], r9w
    inc edx
    cmp edx, 5
    jb .l
    ret

; The Save button. A slot that's in use takes a second click.
slot_press:
    PROC
    mov ecx, [slot]
    bt [slots], ecx
    jnc .save
    xor dword [armed], 1
    jnz .ret
.save:
    mov dword [armed], 0
    call slot_save
    xor ecx, ecx
    test eax, eax
    setz cl
    mov [nosave], ecx
    lea rax, [t_saved]
    jz .ret
    mov [notice], rax
    mov dword [said], 35
.ret:
    ENDP

; ---- the window ----
; void panel_open(void)
panel_open:
    PROC
    cmp qword [hpanel], 0
    je .make
    INVOKE ShowWindow, [hpanel], 9
    INVOKE SetForegroundWindow, [hpanel]
    jmp .ret
.make:
    call slots_find
    mov ecx, [slot]
    call slot_pick
    mov dword [said], 0
    lea rax, [panelproc]
    mov [pwc+8], rax
    mov dword [pwc], 8              ; double clicks
    mov rax, [hinst]
    mov [pwc+24], rax
    mov rax, [nid+32]
    mov [pwc+32], rax
    INVOKE LoadCursorW, 0, 32512
    mov [pwc+40], rax
    lea rax, [p_class]
    mov [pwc+64], rax
    INVOKE RegisterClassW, pwc      ; fails the second time, which is fine
    ; as big as the display scaling says, if that fits on the screen
    call GetDpiForSystem
    mov ebx, eax
    INVOKE SystemParametersInfoW, 0x30, 0, rc, 0
    mov r12d, [rc+8]                ; right edge of the free area
    mov r13d, [rc+4]
    mov r14d, [rc+12]
    sub r14d, r13d                  ; its height
    imul eax, r14d, 96
    xor edx, edx
    mov ecx, PANEL_H+48
    div ecx
    cmp eax, ebx
    cmovb ebx, eax
    mov [dpi], ebx
    vcvtsi2ss xmm0, xmm0, ebx
    vdivss xmm0, xmm0, [f_96]
    vmovss [ui_k], xmm0
    call panel_surface
    test eax, eax
    jz .ret
    mov dword [rc], 0
    mov dword [rc+4], 0
    mov eax, [bmw]
    mov [rc+8], eax
    mov eax, [bmh]
    mov [rc+12], eax
    call GetDpiForSystem
    mov ebx, eax
    INVOKE AdjustWindowRectExForDpi, rc, 0x00CA0000, 0, 0, rbx
    mov esi, [rc+8]
    sub esi, [rc]
    mov edi, [rc+12]
    sub edi, [rc+4]
    sub r12d, esi
    sub r12d, 24                    ; near the right edge, so most of the desktop stays visible
    sub r14d, edi
    sar r14d, 1
    add r13d, r14d
    mov dword [mx], -1
    INVOKE CreateWindowExW, 0, p_class, p_title, 0x00CA0000, r12, r13, rsi, rdi, 0, 0, [hinst], 0
    mov [hpanel], rax
    test rax, rax
    jz .ret
    INVOKE DwmSetWindowAttribute, [hpanel], 20, dark, 4
    INVOKE SetTimer, [hpanel], 1, 100, 0    ; the rules keep drifting, and the file can change
    INVOKE ShowWindow, [hpanel], 5
    INVOKE SetForegroundWindow, [hpanel]
.ret:
    ENDP

; The picture to draw on and the fonts -> eax = 0 if that failed
panel_surface:
    PROC
    imul eax, [dpi], PANEL_W
    xor edx, edx
    mov ecx, 96
    div ecx
    mov [bmw], eax
    mov [bmi+4], eax
    imul eax, [dpi], PANEL_H
    xor edx, edx
    div ecx
    mov [bmh], eax
    neg eax                         ; top row first
    mov [bmi+8], eax
    INVOKE CreateCompatibleDC, 0
    mov [memdc], rax
    INVOKE CreateDIBSection, [memdc], bmi, 0, pixels, 0, 0
    mov [dib], rax
    test rax, rax
    jz .ret
    INVOKE SelectObject, [memdc], [dib]
    mov [olddib], rax
    INVOKE SetBkMode, [memdc], 1
    xor ebx, ebx
.font:
    mov eax, 15
    mov ecx, 13
    mov edi, 400
    cmp ebx, 1
    cmove eax, ecx
    mov ecx, 600
    cmp ebx, 2
    cmove edi, ecx
    imul eax, [dpi]
    xor edx, edx
    mov ecx, 96
    div ecx
    neg eax                         ; height of the letters, without the spacing
    movsxd rsi, eax
    INVOKE CreateFontW, rsi, 0, 0, 0, rdi, 0, 0, 0, 1, 0, 0, 5, 0, p_font
    lea rcx, [fonts]
    mov [rcx+rbx*8], rax
    inc ebx
    cmp ebx, 3
    jb .font
    mov eax, 1
.ret:
    ENDP

; LRESULT panelproc(HWND, UINT, WPARAM, LPARAM)
panelproc:
    ENTER_ALL
    sub rsp, 128
    mov rbx, rcx
    mov esi, edx
    mov rdi, r8
    mov r12, r9
    cmp esi, 0x0F                   ; WM_PAINT
    je .paint
    cmp esi, 0x14                   ; WM_ERASEBKGND
    je .one
    cmp esi, 0x113                  ; WM_TIMER
    je .timer
    cmp esi, 0x200                  ; WM_MOUSEMOVE
    je .move
    cmp esi, 0x201                  ; WM_LBUTTONDOWN
    je .down
    cmp esi, 0x202                  ; WM_LBUTTONUP
    je .up
    cmp esi, 0x203                  ; WM_LBUTTONDBLCLK
    je .double
    cmp esi, 0x215                  ; WM_CAPTURECHANGED
    je .letgo
    cmp esi, 0x100                  ; WM_KEYDOWN
    je .key
    cmp esi, 0x02                   ; WM_DESTROY
    je .destroy
.default:
    INVOKE DefWindowProcW, rbx, rsi, rdi, r12
    jmp .ret
.one:
    mov eax, 1
    jmp .ret
.redraw:
    INVOKE InvalidateRect, rbx, 0, 0
.zero:
    xor eax, eax
.ret:
    add rsp, 128
    LEAVE_ALL

.paint:
    INVOKE BeginPaint, rbx, ps
    call GdiFlush
    mov rdi, [pixels]
    mov ecx, [bmw]
    imul ecx, [bmh]
    mov eax, C_BACK
    rep stosd
    mov dword [drawing], 1
    call panel_ui
    mov dword [drawing], 0
    mov r12d, [bmw]
    mov r13d, [bmh]
    mov r14, [ps]
    INVOKE BitBlt, r14, 0, 0, r12, r13, [memdc], 0, 0, 0xCC0020
    INVOKE EndPaint, rbx, ps
    jmp .zero
.timer:
    cmp dword [said], 0
    je .quiet
    dec dword [said]
.quiet:
    call slots_find
    cmp dword [drag], 0
    jne .redraw
    INVOKE GetCursorPos, ppos       ; nothing lights up once the mouse has left
    mov rcx, [ppos]
    call WindowFromPoint
    cmp rax, rbx
    je .redraw
    mov dword [mx], -1
    mov dword [armed], 0
    jmp .redraw
.key:
    cmp edi, 0x1B                   ; Esc
    jne .default
    INVOKE DestroyWindow, rbx
    jmp .zero

.move:
    call .point
    mov eax, [drag]
    test eax, eax
    jz .redraw
    cmp eax, ID_CELL
    jae .cell
    call row_drag
    jmp .redraw
.cell:
    vcvtsi2ss xmm0, xmm0, dword [drag_y]
    vcvtsi2ss xmm1, xmm1, dword [my]
    vsubss xmm0, xmm0, xmm1
    vmulss xmm0, xmm0, [f_100th]    ; 100 up = one whole unit
    vaddss xmm0, xmm0, [drag_v]
.setcell:
    vminss xmm0, xmm0, [c_one]
    vmaxss xmm0, xmm0, [f_mone]
    vmulss xmm0, xmm0, [c_m50]
    mov eax, [drag]
    lea rcx, [custom]
    vmovss [rcx+rax*4-ID_CELL*4], xmm0
    jmp .redraw

.double:
    call .point
    call panel_ui
    mov eax, [hot]
    lea ecx, [rax-ID_ROW]
    cmp ecx, NROWS
    jb .default_row
    lea ecx, [rax-ID_CELL]
    cmp ecx, 64
    jae .pressed                    ; two fast clicks on a button are two clicks
    mov [drag], eax
    INVOKE SetCapture, rbx
    call own_rules
    mov eax, [my]
    mov [drag_y], eax
    mov dword [drag_v], 0
    vxorps xmm0, xmm0, xmm0
    jmp .setcell
.default_row:
    call row_reset
    jmp .redraw
.down:
    call .point
    call panel_ui                   ; not drawing: only what's under the mouse
.pressed:
    mov eax, [hot]
    test eax, eax
    jz .nothing
    cmp eax, ID_COLOR
    jae .color
    cmp eax, ID_ROW
    jae .grab
    cmp eax, ID_SAVE
    je .save
    mov dword [armed], 0            ; clicked something else: no longer about to replace
    cmp eax, ID_LOAD
    je .load
    cmp eax, ID_SLOT
    jae .slot
    cmp eax, ID_RESET
    je .reset
    cmp eax, ID_TAB
    jae .tab
    mov ecx, eax
    call command
    jmp .redraw
.nothing:
    mov dword [armed], 0
    jmp .redraw
.tab:
    sub eax, ID_TAB
    mov [tab], eax
    jmp .redraw
.slot:
    lea ecx, [rax-ID_SLOT]
    call slot_pick
    jmp .redraw
.save:
    call slot_press
    jmp .redraw
.load:
    mov ecx, [slot]
    call slot_load
    lea rax, [t_loaded]
    mov [notice], rax
    mov dword [said], 35
    jmp .redraw
.reset:
    call reset_page
    jmp .redraw
.color:
    mov dword [armed], 0
    lea ecx, [rax-ID_COLOR]
    call pick_color
    jmp .redraw
.grab:
    mov dword [armed], 0
    mov [drag], eax
    INVOKE SetCapture, rbx
    cmp dword [drag], ID_CELL
    jae .grabcell
    call row_drag
    jmp .redraw
.grabcell:
    call own_rules
    mov eax, [my]
    mov [drag_y], eax
    mov ecx, [drag]
    sub ecx, ID_CELL
    call cell_get
    vmovss [drag_v], xmm0
    jmp .redraw
.up:
    call ReleaseCapture             ; sends WM_CAPTURECHANGED
    jmp .zero
.letgo:
    mov eax, [drag]
    test eax, eax
    jz .zero
    mov dword [drag], 0
    cmp eax, ID_CELL
    jae .saverules
    lea ecx, [rax-ID_ROW]
    call row_save
    jmp .redraw
.saverules:
    lea rcx, [inipath]
    lea rdx, [custom]
    call settings_write_rules
    call saved
    jmp .redraw

.destroy:
    mov qword [hpanel], 0
    mov dword [drag], 0
    INVOKE SelectObject, [memdc], [olddib]
    INVOKE DeleteObject, [dib]
    INVOKE DeleteDC, [memdc]
    INVOKE DeleteObject, [fonts]
    INVOKE DeleteObject, [fonts+8]
    INVOKE DeleteObject, [fonts+16]
    jmp .zero

.point:                             ; mouse position from r12 = LPARAM
    mov ecx, 96
    movsx eax, r12w
    imul eax, ecx
    cdq
    idiv dword [dpi]
    mov [mx], eax
    mov eax, r12d
    sar eax, 16
    imul eax, ecx
    cdq
    idiv dword [dpi]
    mov [my], eax
    ret
