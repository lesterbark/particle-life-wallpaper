; settings.ini: every knob a user can turn, read at start and again whenever the file
; is saved. Missing or unreadable values fall back to the built-in ones (config.inc).
%include "src/sim.asm"
%include "src/win.inc"
extern GetPrivateProfileStringW, WritePrivateProfileStringW, GetFileAttributesExW
extern CreateFileW, WriteFile, CloseHandle

; SET section, key, destination, min, max, scale, 1 = whole number
%macro SET 7
    section .rdata
  %%k: WSTRING %2
    section .data
    dq %1, %%k, %3
    dd %4, %5, %6, %7
%endmacro

section .rdata
WSTR i_sim,    'particles'
WSTR i_phys,   'physics'
WSTR i_rand,   'random rules'
WSTR i_own,    'custom rules'
WSTR i_mouse,  'mouse'
WSTR i_look,   'look'
WSTR i_color,  'colors'
WSTR i_bg,     'background'
WSTR i_none,   ''

section .data
align 8
global settable, settable_end
settable:
    SET i_sim,   'count',               s_count,      0.0, 65536.0, 1.0, 1
    SET i_sim,   'species',             s_types,      1.0, 8.0,     1.0, 1
    SET i_sim,   'size',                look_bead,    0.3, 2.5,     1.0, 0
    SET i_phys,  'speed',               s_dt,         0.1, 3.0,     DT, 0
    SET i_phys,  'glide',               s_damp,       0.0, 0.99,    1.0, 0
    SET i_phys,  'reach',               s_radius,     20.0, 150.0,  1.0, 0
    SET i_phys,  'personal space',      s_rep,        5.0, 100.0,   1.0, 0
    SET i_phys,  'force',               s_attr,       0.0, 5.0,     1.0, 0
    SET i_phys,  'crowd limit',         c_lim,        1.0, 1000.0,  1.0, 0
    SET i_phys,  'crowd softness',      c_soft,       0.001, 1.0,   1.0, 0
    SET i_rand,  'agree',               c_mutual,     0.0, 5.0,     1.0, 0
    SET i_rand,  'chase',               c_chase,      0.0, 5.0,     1.0, 0
    SET i_rand,  'like own kind',       c_self0,     -1.0, 1.0,     -50.0, 0
    SET i_rand,  'own kind variety',    c_self1,      0.0, 1.0,     1.0, 0
    SET i_rand,  'drift speed',         c_walk,       0.0, 20.0,    WALK, 0
    SET i_rand,  'new universe minutes', evolve,      0.05, 1440.0, 3600.0, 1
    SET i_mouse, 'hover size',          par_hover,    1.0, 2000.0,  1.0, 0
    SET i_mouse, 'hover push',          par_hover+4, -2000.0, 2000.0, 1.0, 0
    SET i_mouse, 'hover drag',          par_hover+12, 0.0, 200.0,   1.0, 0
    SET i_mouse, 'gravity size',        par_pull,     1.0, 3000.0,  1.0, 0
    SET i_mouse, 'gravity pull',        par_pull+4,   0.0, 2000.0,  -1.0, 0
    SET i_mouse, 'gravity swirl',       par_pull+8,  -2000.0, 2000.0, 1.0, 0
    SET i_mouse, 'burst size',          par_burst,    1.0, 3000.0,  1.0, 0
    SET i_mouse, 'burst push',          par_burst+4,  0.0, 5000.0,  1.0, 0
    SET i_look,  'membrane crowding',   look_edge,    1.5, 15.0,    1.0, 0
    SET i_look,  'membrane brightness', look_rim,     0.0, 3.0,     1.0, 0
    SET i_look,  'body brightness',     look_fill,    0.0, 2.0,     1.0, 0
    SET i_look,  'loner brightness',    look_loner,   0.0, 1.0,     1.0, 0
settable_end:
%define SETSIZE 40

align 16
par_hover: dd M_HOVER
par_pull:  dd M_PULL
par_burst: dd M_BURST
evolve:    dd EVOLVE_FRAMES
look_loner: dd LONER
dimlone:   dq DIM                   ; tray switch "Dim lone particles"
look_changed: dd 1                  ; the shaders' copy of screencb is out of date
colors:    dd COLORS                ; 0xRRGGBB, species 1-8, then the background
align 16
global screencb, sim_apply
screencb:                           ; everything the shaders know. Same order as cbuffer Screen
    dd 0.0, 0.0, 0.0, 0.0           ; size, 1/size
    dd 0                            ; where the tile list starts in the particle buffer
look_bead: dd 1.0
look_edge: dd EDGE
look_fill: dd FILL
look_rim:  dd RIM
look_dust: dd LONER                 ; look_loner, or 1 with "Dim loners" off
    dd 0.0, 0.0
look_bg:   times 4 dd 0.0
look_rgb:  times 32 dd 0.0
screencb_end:
c_255:     times 4 dd 0.00392156863
c_sign:    dd 0x80000000
c_ten:     dq 10.0
c_m50s:    dd -50.0
c_two_:    dd 2.0
c_mtwo:    dd -2.0
c_same:    dd 0.0004                ; numbers closer than this are the same
c_inv50:   dd -0.02
have_boot: dd 0
ini_text:  incbin "src/settings.ini"
ini_len:   equ $ - ini_text

section .bss
alignb 16
inibuf:    resw 512
fattr:     resb 48
fattr2:    resb 48
boot:      resd 64                  ; the built-in values, for keys that are missing
bootrgb:   resd 9
bootrules: resd 64
keybuf:    resw 4
savebuf:   resw 64                  ; the same for writing, which another thread does
savekey:   resw 4
cmpbuf:    resw 512
cmpkey:    resw 4
alignb 16
nums_a:    resd 8                   ; the same line from two files
nums_b:    resd 8
alignb 8
written:   resq 1
initime:   resq 1                   ; when the file was last saved
pending:   resd 1

section .text
; Text at rsi -> xmm0 and CF clear, or CF set if there's no number. Moves rsi past it.
; Clobbers rax, rcx, rdx, r8-r11, xmm1.
parse_num:
    xor ecx, ecx                    ; digits so far, as one whole number
    xor edx, edx                    ; how many
    xor r8d, r8d                    ; negative
    xor r9d, r9d                    ; digits after the point
    xor r10d, r10d                  ; seen the point
.skip:
    movzx eax, word [rsi]
    add rsi, 2
    cmp eax, ' '
    je .skip
    cmp eax, 9
    je .skip
    cmp eax, ','
    je .skip
    cmp eax, '+'
    je .next
    cmp eax, '-'
    jne .char
    inc r8d
.next:
    movzx eax, word [rsi]
    add rsi, 2
.char:
    cmp eax, '.'
    jne .digit
    test r10d, r10d
    jnz .end
    inc r10d
    jmp .next
.digit:
    sub eax, '0'
    cmp eax, 9
    ja .end
    inc edx
    cmp edx, 15                     ; more digits than that don't matter
    ja .long
    lea rcx, [rcx+rcx*4]
    lea rcx, [rax+rcx*2]
    add r9d, r10d
    jmp .next
.long:
    test r10d, r10d
    jnz .next
    mov rcx, 1000000000000000
    jmp .next
.end:
    sub rsi, 2
    cmp edx, 1
    jb .ret                         ; CF set: no digits
    vcvtsi2sd xmm0, xmm0, rcx
.shift:
    dec r9d
    js .done
    vdivsd xmm0, xmm0, [c_ten]
    jmp .shift
.done:
    vcvtsd2ss xmm0, xmm0, xmm0
    test r8d, r8d
    jz .pos
    vmovss xmm1, [c_sign]
    vxorps xmm0, xmm0, xmm1
.pos:
    clc
.ret:
    ret

; Text at rsi, like 21D6FF or #21D6FF -> eax, or CF set
parse_hex:
    xor eax, eax
    xor edx, edx
.l: movzx ecx, word [rsi]
    add rsi, 2
    cmp ecx, ' '
    je .l
    cmp ecx, '#'
    je .l
    sub ecx, '0'
    cmp ecx, 9
    jbe .add
    or ecx, 32
    sub ecx, ('a'-'0') | 32
    cmp ecx, 5
    ja .end
    add ecx, 10
.add:
    shl eax, 4
    or eax, ecx
    inc edx
    cmp edx, 6
    jb .l
.end:
    cmp edx, 6                      ; CF set if fewer
    ret

; ecx = color number, 8 is the background; eax = 0xRRGGBB. Clobbers rax, rcx, rdx, xmm0.
set_color:
    lea rdx, [colors]
    mov [rdx+rcx*4], eax
    bswap eax                       ; 0xRRGGBB -> bytes R G B 0 -> floats
    shr eax, 8
    vmovd xmm0, eax
    vpmovzxbd xmm0, xmm0
    vcvtdq2ps xmm0, xmm0
    vmulps xmm0, xmm0, [c_255]
    lea rdx, [look_bg]
    cmp ecx, 8
    je .put
    shl ecx, 4
    lea rdx, [look_rgb]
    add rdx, rcx
.put:
    vmovups [rdx], xmm0
    ret

; void settings_load(const wchar_t* path)
global settings_load
settings_load:
    push rbx
    push rsi
    push rdi
    push r12
    push r13
    sub rsp, 64
    mov r12, rcx
    lea rbx, [settable]
    lea rdi, [boot]
    cmp dword [have_boot], 0
    jne .set
    mov dword [have_boot], 1        ; first time: remember what was built in
.b: mov rax, [rbx+16]
    mov eax, [rax]
    mov [rdi], eax
    add rdi, 4
    add rbx, SETSIZE
    lea rax, [settable_end]
    cmp rbx, rax
    jb .b
    lea rsi, [colors]
    lea rdi, [bootrgb]
    mov ecx, 9
    rep movsd
    lea rsi, [custom]
    lea rdi, [bootrules]
    mov ecx, 64
    rep movsd
    lea rbx, [settable]
    lea rdi, [boot]
.set:
    INVOKE GetPrivateProfileStringW, [rbx], [rbx+8], i_none, inibuf, 500, r12
    lea rsi, [inibuf]
    call parse_num
    mov eax, [rdi]
    jc .put
    vmaxss xmm0, xmm0, [rbx+24]
    vminss xmm0, xmm0, [rbx+28]
    vmulss xmm0, xmm0, [rbx+32]
    vmovd eax, xmm0
    cmp dword [rbx+36], 0
    je .put
    vcvtss2si eax, xmm0
.put:
    mov rcx, [rbx+16]
    mov [rcx], eax
    add rdi, 4
    add rbx, SETSIZE
    lea rax, [settable_end]
    cmp rbx, rax
    jb .set
    ; colours and the rule table: keys 1 to 8
    xor ebx, ebx
.row:
    lea eax, [rbx+'1']
    mov [keybuf], eax
    lea r13, [keybuf]
    cmp ebx, 8
    jb .key
    lea r13, [i_bg]
.key:
    INVOKE GetPrivateProfileStringW, i_color, r13, i_none, inibuf, 500, r12
    lea rsi, [inibuf]
    call parse_hex
    lea rcx, [bootrgb]
    cmovc eax, [rcx+rbx*4]
    mov ecx, ebx
    call set_color
    cmp ebx, 8
    je .rowsdone
    INVOKE GetPrivateProfileStringW, i_own, r13, i_none, inibuf, 500, r12
    lea rsi, [inibuf]
    mov r13d, ebx
    shl r13d, 3
    lea rdi, [custom]
    lea rdi, [rdi+r13*4]
    xor r13d, r13d
    call parse_num
    jnc .num
    lea rsi, [bootrules]            ; no such line: the built-in one
    mov eax, ebx
    shl eax, 5
    add rsi, rax
    mov ecx, 8
    rep movsd
    jmp .rowdone
.col:
    call parse_num
    jnc .num
    vxorps xmm0, xmm0, xmm0
.num:
    vmaxss xmm0, xmm0, [c_mtwo]
    vminss xmm0, xmm0, [c_two_]
    vmulss xmm0, xmm0, [c_m50s]
    vmovss [rdi+r13*4], xmm0
    inc r13d
    cmp r13d, 8
    jb .col
.rowdone:
    inc ebx
    jmp .row
.rowsdone:
    mov dword [look_changed], 1
    add rsp, 64
    pop r13
    pop r12
    pop rdi
    pop rsi
    pop rbx
    ret

; int settings_create(const wchar_t* path): the default file, unless there is one -> eax = 1 if it was made
global settings_create
settings_create:
    push rbx
    sub rsp, 64
    mov rbx, rcx
    INVOKE CreateFileW, rbx, 0x40000000, 0, 0, 1, 0x80, 0
    inc rax
    jz .ret                         ; it was -1. Now eax = 0
    dec rax
    mov rbx, rax
    INVOKE WriteFile, rbx, ini_text, ini_len, written, 0
    INVOKE CloseHandle, rbx
    mov eax, 1
.ret:
    add rsp, 64
    pop rbx
    ret

; int settings_write_rules(const wchar_t* path, const float* table): a rule table, scaled like
; rules, -> [custom rules] -> eax = 0 if that failed
global settings_write_rules
settings_write_rules:
    push rbx
    push rsi
    push rdi
    push r12
    push r13
    push r14
    sub rsp, 56
    mov r12, rcx
    mov r14, rdx
    call settings_create
    xor ebx, ebx
.row:
    lea eax, [rbx+'1']
    mov [savekey], eax
    lea rdi, [savebuf]
    mov rsi, r14
    mov eax, ebx
    shl eax, 5
    add rsi, rax
    xor r13d, r13d
.col:
    vmovss xmm0, [rsi+r13*4]
    vmulss xmm0, xmm0, [c_mtwo]     ; -50 .. 50 -> hundredths
    vcvtss2si eax, xmm0
    mov ecx, ' '
    test eax, eax
    jns .plus
    neg eax
    mov ecx, '-'
.plus:
    mov word [rdi], ' '
    mov [rdi+2], cx
    xor edx, edx
    mov ecx, 100
    div ecx
    add eax, '0'
    mov [rdi+4], ax
    mov word [rdi+6], '.'
    mov eax, edx
    xor edx, edx
    mov ecx, 10
    div ecx
    add eax, '0'
    add edx, '0'
    mov [rdi+8], ax
    mov [rdi+10], dx
    add rdi, 12
    inc r13d
    cmp r13d, 8
    jb .col
    mov word [rdi], 0
    INVOKE WritePrivateProfileStringW, i_own, savekey, savebuf, r12
    inc ebx
    cmp ebx, 8
    jb .row
    add rsp, 56
    pop r14
    pop r13
    pop r12
    pop rdi
    pop rsi
    pop rbx
    ret

; The numbers on one line of a settings file, as written there. rcx = section, rdx = key,
; r8 = path, r9 = where to put them, r10d = how many -> CF set if there are none
read_nums:
    push rbx
    push rsi
    push rdi
    sub rsp, 48
    mov rdi, r9
    mov ebx, r10d
    mov rsi, r8
    mov r11, rcx
    mov r10, rdx
    INVOKE GetPrivateProfileStringW, r11, r10, i_none, cmpbuf, 500, rsi
    lea rsi, [cmpbuf]
    call parse_num
    jc .ret
.l: vmovss [rdi], xmm0
    add rdi, 4
    dec ebx
    jz .ret                         ; (dec keeps CF, which is clear)
    call parse_num
    jnc .l
    vxorps xmm0, xmm0, xmm0
    clc
    jmp .l
.ret:
    lea rsp, [rsp+48]
    pop rdi
    pop rsi
    pop rbx
    ret

; int settings_same(const wchar_t* a, const wchar_t* b): do both files mean the same rules,
; sliders and colors? Missing lines count as the built-in values. Call settings_load first.
global settings_same
settings_same:
    push rbx
    push rbp
    push rsi
    push rdi
    push r12
    push r13
    push r14
    sub rsp, 48
    mov r12, rcx
    mov r13, rdx
    ; the rules first: they're what usually differs
    xor ebx, ebx
.rule:
    lea eax, [rbx+'1']
    mov [cmpkey], eax
    mov eax, ebx
    shl eax, 5
    lea rsi, [bootrules]
    add rsi, rax
    vbroadcastss ymm0, [c_inv50]
    vmulps ymm0, ymm0, [rsi]
    vmovups [nums_a], ymm0
    vmovups [nums_b], ymm0
    vzeroupper
    lea rdi, [i_own]
    lea rsi, [cmpkey]
    mov ebp, 8
    call .line
    jnz .differ
    inc ebx
    cmp ebx, 8
    jb .rule
    lea rbx, [settable]
    lea r14, [boot]
.value:
    vmovss xmm0, [r14]
    cmp dword [rbx+36], 0
    je .float
    vcvtsi2ss xmm0, xmm0, dword [r14]
.float:
    vdivss xmm0, xmm0, [rbx+32]
    vmovss [nums_a], xmm0
    vmovss [nums_b], xmm0
    mov rdi, [rbx]
    mov rsi, [rbx+8]
    mov ebp, 1
    call .line
    jnz .differ
    add r14, 4
    add rbx, SETSIZE
    lea rax, [settable_end]
    cmp rbx, rax
    jb .value
    xor ebx, ebx
.color:
    lea eax, [rbx+'1']
    mov [cmpkey], eax
    lea rsi, [cmpkey]
    lea rax, [i_bg]
    cmp ebx, 8
    cmove rsi, rax
    mov rdi, r12
    call .hex
    mov ebp, eax
    mov rdi, r13
    call .hex
    cmp eax, ebp
    jne .differ
    inc ebx
    cmp ebx, 9
    jb .color
    mov eax, 1
    jmp .ret
.differ:
    xor eax, eax
.ret:
    add rsp, 48
    pop r14
    pop r13
    pop r12
    pop rdi
    pop rsi
    pop rbp
    pop rbx
    ret
.line:                              ; rdi = section, rsi = key, ebp = count -> ZF set if the same
    sub rsp, 40
    mov rcx, rdi
    mov rdx, rsi
    mov r8, r12
    lea r9, [nums_a]
    mov r10d, ebp
    call read_nums
    mov rcx, rdi
    mov rdx, rsi
    mov r8, r13
    lea r9, [nums_b]
    mov r10d, ebp
    call read_nums
    lea r8, [nums_a]
    lea r9, [nums_b]
    xor eax, eax
    vbroadcastss xmm2, [c_sign]
.n: vmovss xmm0, [r8+rbp*4-4]
    vsubss xmm0, xmm0, [r9+rbp*4-4]
    vandnps xmm0, xmm2, xmm0        ; absolute
    vucomiss xmm0, [c_same]
    ja .no
    dec ebp
    jnz .n
    jmp .out
.no:
    inc eax
.out:
    add rsp, 40
    test eax, eax
    ret
.hex:                               ; rdi = path, rsi = key, ebx = color number -> eax
    sub rsp, 56
    INVOKE GetPrivateProfileStringW, i_color, rsi, i_none, cmpbuf, 500, rdi
    push rsi
    lea rsi, [cmpbuf]
    call parse_hex
    pop rsi
    lea rcx, [bootrgb]
    cmovc eax, [rcx+rbx*4]
    lea rsp, [rsp+56]
    ret

; void settings_seen(const wchar_t* path): we wrote the file ourselves, so don't reload it
settings_seen:
    push rbx
    sub rsp, 32
    mov rbx, rcx
    mov qword [fattr2+20], 0
    INVOKE GetFileAttributesExW, rbx, 0, fattr2
    mov rax, [fattr2+20]
    mov [initime], rax
    add rsp, 32
    pop rbx
    ret

; int settings_poll(const wchar_t* path): reload if the file was saved -> eax = 1 if it did.
; Waits one more call before reading, so the editor is done writing.
global settings_poll
settings_poll:
    push rbx
    sub rsp, 32
    mov rbx, rcx
    mov qword [fattr+20], 0
    INVOKE GetFileAttributesExW, rbx, 0, fattr
    mov rax, [fattr+20]
    cmp rax, [initime]
    je .same
    mov [initime], rax
    mov dword [pending], 1
.no:
    xor eax, eax
    jmp .ret
.same:
    cmp dword [pending], 0
    je .no
    mov dword [pending], 0
    mov rcx, rbx
    call settings_load
    mov eax, 1
.ret:
    add rsp, 32
    pop rbx
    ret
