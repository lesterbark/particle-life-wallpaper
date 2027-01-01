; Windows shell around the simulation: puts a window between the wallpaper and
; the desktop icons, feeds it the mouse, and owns the tray menu. No C runtime.
;
; Two threads. The UI thread only pumps messages: our window is a child of
; Explorer's desktop, so a slow message loop here would make the desktop lag.
; The render thread does all the work at below-normal priority.
%include "src/settings.asm"

extern GetModuleHandleW, GetModuleFileNameW, CreateMutexW, GetLastError, ExitProcess
extern CreateThread, SetThreadPriority, Sleep, CreateWaitableTimerExW, SetWaitableTimer
extern WaitForSingleObject, GetSystemTimePreciseAsFileTime, lstrlenW
extern RegisterClassW, CreateWindowExW, DefWindowProcW, GetMessageW, DispatchMessageW
extern SendMessageW, SendMessageTimeoutW, FindWindowW, FindWindowExW, IsWindow, DestroyWindow
extern GetWindow, SetWinEventHook, UnhookWinEvent, GetWindowThreadProcessId, SetWindowPos, SetLayeredWindowAttributes, GetSystemMetrics
extern WindowFromPoint, GetAncestor, GetCursorPos, GetAsyncKeyState, RegisterWindowMessageW
extern CreatePopupMenu, AppendMenuW, TrackPopupMenu, DestroyMenu, SetForegroundWindow
extern ValidateRect, LoadImageW, CheckMenuRadioItem
extern MessageBoxW, WritePrivateProfileSectionW, Shell_NotifyIconW, ShellExecuteW, CopyFileW, GetFileAttributesW, GetPrivateProfileIntW
extern RegSetKeyValueW, RegDeleteKeyValueW, RegGetValueW

%define WM_TRAY    0x8001
%define WM_REBUILD 0x8002
%define HKCU       0xFFFFFFFF80000001

section .data
align 8
WSTR s_class,   'ParticleWallpaper'
%ifdef BENCH                       ; draws even when covered, then exits after BENCH frames
WSTR s_mutex,   'Local\ParticleWallpaperBench'
%else
WSTR s_mutex,   'Local\ParticleWallpaperAsm'
%endif
WSTR s_progman, 'Progman'
WSTR s_defview, 'SHELLDLL_DefView'
WSTR s_taskbar, 'TaskbarCreated'
WSTR s_run,     'Software\Microsoft\Windows\CurrentVersion\Run'
WSTR s_name,    'ParticleWallpaper'
WSTR s_restart, 'Restart particles'
WSTR s_drift,   'Rules: drift slowly'
WSTR s_evolve,  'Rules: new rules every few minutes'
WSTR s_random,  'Rules: random (click again for others)'
WSTR s_own,     'Rules: custom'
WSTR s_load,    'Load slot'
WSTR s_save,    'Save to slot'
WSTR s_panel,   'Settings...'
WSTR s_ini,     'settings.ini'
WSTR s_dim,     'Dim loners'         ; registry value
WSTR t_dim,     'Dim lone particles'
WSTR s_slotfile, 'save slot 1.ini'
WSTR s_switches, 'switches'
%defstr D1 MEMBRANES
%defstr D2 SMOOTH
%defstr D3 MIXED
%defstr D4 DIM
%strcat DS1 'Membranes=', D1
%strcat DS2 'Smooth motion=', D2
%strcat DS3 'Mixed sizes=', D3
%strcat DS4 'Dim lone particles=', D4
s_defaults: WSTRING DS1
    WSTRING DS2
    WSTRING DS3
    WSTRING DS4
    dw 0
WSTR m_used,    'Slot 1'            ; these get the slot's number written in
WSTR m_empty,   'Slot 1 (empty)'
WSTR m_replace, 'Slot 1 (replace)'
WSTR m_locked,  'Slot 1 (locked)'   ; always the original, to get back to
WSTR s_readonly, "Can't save here: this folder is read-only. Move the program somewhere like Documents."
WSTR s_nocpu,   'This needs a processor with AVX2 (most since 2015).'
WSTR s_nowin,   'This needs Windows 11 version 24H2 or newer.'
WSTR s_title,   'Particle wallpaper'
WSTR s_key,     'Software\ParticleWallpaper'
WSTR s_mode,    'RuleMode'
WSTR s_memb,    'Membranes'          ; menu text and registry value
WSTR s_smooth,  'Smooth motion'      ; same
WSTR s_mixed,   'Mixed sizes'        ; same
WSTR s_pause,   'Pause'
WSTR s_boot,    'Start with Windows'
WSTR s_exit,    'Exit'
WSTR s_tip,     'Particle Life (left-click: restart particles)'
s_tip_end:
align 16
c_vmix:    times 4 dd 0.35
dirty:     dd 0                     ; from the panel: 1 = values changed, 2 = and it let go of them
align 8
mode:      dq MODE                  ; 0 drift, 1 new rules every few min, 2 random, 3 custom
modesize:  dq 4
membsize:  dq 4
userpause: dq 0
smoosize:  dq 4
mixsize:   dq 4
dimsize:   dq 4
mixed:     dq MIXED                 ; 0: every bead the same size
smooth:    dq SMOOTH                ; 0: no in-between frames, draw only when the physics has moved
membranes: dq MEMBRANES
%ifdef BENCH
benchleft: dd BENCH
%endif

section .bss
alignb 32
nid:       resb 976
wc:        resb 72
msg:       resb 48
exepath:   resw 600
inipath:   resw 600
slotpath:  resw 600
slotname:  resq 1                   ; where its file name starts
lastslot:  resd 1                   ; the one loaded or saved last
slots:     resd 1                   ; a bit for each save slot in use
alignb 8
hinst:     resq 1
hctl:      resq 1
hwall:     resq 1
hook:      resq 1
progman:   resq 1
defview:   resq 1
timer:     resq 1
due:       resq 1
now:       resq 1
next:      resq 1
res:       resq 1
pt:        resq 1
gw:        resq 1                   ; geometry the window was built for
gh:        resq 1
gx:        resq 1
gy:        resq 1
covered:   resq 1
ready:     resq 1                   ; window and graphics both exist
wantrules: resq 1
wantrestart: resq 1
repaint:   resq 1
msg_tb:    resq 1
lastpt:    resd 2
havept:    resd 1
pulling:   resd 1
burst:     resd 1
pollctr:   resd 1
age:       resd 1
tillstep:  resd 1                   ; frames until the next physics step
built_n:   resd 1                   ; count and species the particles were made with
built_t:   resd 1
moved:     resd 1                   ; there was one since the last drawing

%include "src/gfx.asm"
%include "src/panel.asm"

section .text
global start
start:
    sub rsp, 120
    ; can this PC run it? Say so instead of crashing
    lea rsi, [s_nocpu]
    mov eax, 1
    xor ecx, ecx
    cpuid
    and ecx, 1<<12 | 1<<27 | 1<<28  ; FMA, OSXSAVE, AVX
    cmp ecx, 1<<12 | 1<<27 | 1<<28
    jne .cant
    mov eax, 7
    xor ecx, ecx
    cpuid
    bt ebx, 5                       ; AVX2
    jnc .cant
    xor ecx, ecx
    xgetbv
    and eax, 6                      ; Windows saves the wide registers
    cmp eax, 6
    jne .cant
%ifdef NOCPU                        ; to see the message
    jmp .cant
%endif
    lea rsi, [s_nowin]
    mov eax, 0x7FFE0260             ; KUSER_SHARED_DATA.NtBuildNumber
    mov eax, [rax]
    and eax, 0xffff
    cmp eax, MINBUILD
    jb .cant
    INVOKE CreateMutexW, 0, 0, s_mutex
    call GetLastError
    cmp eax, 183                    ; already running
    je .quit
    INVOKE GetModuleHandleW, 0
    mov [hinst], rax
    rdtsc
    shl rdx, 32
    or rax, rdx
%ifdef SEED
    mov rax, SEED * 0x9E3779B97F4A7C15
    mov [rng_state], rax
%endif
%ifndef BENCH                      ; benchmarks always run the same universe
    xor [rng_state], rax
%endif

    lea rax, [wndproc]
    mov [wc+8], rax
    mov rax, [hinst]
    mov [wc+24], rax
    lea rax, [s_class]
    mov [wc+64], rax
    INVOKE RegisterClassW, wc
    INVOKE RegisterWindowMessageW, s_taskbar
    mov [msg_tb], rax
    INVOKE CreateWindowExW, 0, s_class, 0, 0x80000000, 0, 0, 0, 0, 0, 0, [hinst], 0
    mov [hctl], rax
%ifndef BENCH
    INVOKE RegGetValueW, HKCU, s_key, s_mode, 0x10, 0, mode, modesize
    cmp qword [mode], 3
    ja .custom
    jmp .modeok
.custom:
    mov qword [mode], 3
.modeok:
    INVOKE RegGetValueW, HKCU, s_key, s_memb, 0x10, 0, membranes, membsize
    INVOKE RegGetValueW, HKCU, s_key, s_smooth, 0x10, 0, smooth, smoosize
    INVOKE RegGetValueW, HKCU, s_key, s_mixed, 0x10, 0, mixed, mixsize
    INVOKE RegGetValueW, HKCU, s_key, s_dim, 0x10, 0, dimlone, dimsize
%endif
    INVOKE GetModuleFileNameW, 0, inipath, 580
    lea rcx, [inipath]
.dir:                                   ; settings.ini sits next to the exe
    dec eax
    js .name
    cmp word [rcx+rax*2], '\'
    jne .dir
.name:
    lea rdi, [slotpath]
    lea rdi, [rdi+rax*2+2]
    mov [slotname], rdi
    lea rdi, [rcx+rax*2+2]
    lea rsi, [s_ini]
    mov ecx, 13
    rep movsw
    lea rsi, [inipath]
    lea rdi, [slotpath]
    mov ecx, 600
    rep movsw
    lea rcx, [inipath]
    call settings_load
    xor ecx, ecx                    ; slot 1 comes with the defaults in it
    call slot_file
    lea rcx, [slotpath]
    call settings_create
    test eax, eax
    jz .begin
    INVOKE WritePrivateProfileSectionW, s_switches, s_defaults, slotpath
.begin:
    INVOKE CreateThread, 0, 0, render_thread, 0, 0, 0
    INVOKE SetThreadPriority, rax, -1
.loop:
    INVOKE GetMessageW, msg, 0, 0, 0
    test eax, eax
    jle .quit
    INVOKE DispatchMessageW, msg
    jmp .loop
.quit:
    INVOKE ExitProcess, 0
.cant:
    INVOKE MessageBoxW, 0, rsi, s_title, 0x30
    jmp .quit

; rcx = NIM_ADD(0) / NIM_DELETE(2)
tray:
    push rbx
    sub rsp, 32
    mov ebx, ecx
    lea rdx, [nid]
    mov dword [rdx], 976
    mov rax, [hctl]
    mov [rdx+8], rax
    mov dword [rdx+16], 1
    mov dword [rdx+20], 7           ; message | icon | tip
    mov dword [rdx+24], WM_TRAY
    push rsi
    push rdi
    lea rsi, [s_tip]
    lea rdi, [nid+40]
    mov ecx, s_tip_end-s_tip
    rep movsb
    pop rdi
    pop rsi
    INVOKE Shell_NotifyIconW, rbx, nid
    add rsp, 32
    pop rbx
    ret

wndproc:
    cmp edx, WM_TRAY
    je .tray
    cmp edx, WM_REBUILD
    je build_window
    cmp edx, 0x0F                   ; WM_PAINT
    je .paint
    cmp edx, 0x14                   ; WM_ERASEBKGND
    je .one
    cmp edx, 0x84                   ; WM_NCHITTEST -> transparent
    je .through
    cmp edx, [msg_tb]
    je .taskbar
    jmp DefWindowProcW
.one:
    mov eax, 1
    ret
.through:
    mov rax, -1
    ret
.paint:
    sub rsp, 40
    mov qword [repaint], 1
    xor edx, edx
    call ValidateRect
    xor eax, eax
    add rsp, 40
    ret
.taskbar:                           ; Explorer restarted: our icon is gone
    cmp rcx, [hctl]
    jne .zero
    sub rsp, 40
    xor ecx, ecx
    call tray
    add rsp, 40
.zero:
    xor eax, eax
    ret
.tray:
    cmp r9d, 0x202                  ; left button up
    je .restart
    cmp r9d, 0x205                  ; right button up
    je menu
    xor eax, eax
    ret
.restart:
    mov qword [wantrestart], 1
    xor eax, eax
    ret

boot_enabled:                       ; -> eax = 0 when the Run entry exists
    sub rsp, 72
    INVOKE RegGetValueW, HKCU, s_run, s_name, 2, 0, 0, 0
    add rsp, 72
    ret

menu:
    push rbx
    push rsi
    sub rsp, 72
    call CreatePopupMenu
    mov rbx, rax
    INVOKE AppendMenuW, rbx, 0, 1, s_restart
    INVOKE AppendMenuW, rbx, 0x800, 0, 0
    INVOKE AppendMenuW, rbx, 0, 10, s_drift
    INVOKE AppendMenuW, rbx, 0, 11, s_evolve
    INVOKE AppendMenuW, rbx, 0, 12, s_random
    INVOKE AppendMenuW, rbx, 0, 13, s_own
    mov rsi, [mode]
    add rsi, 10
    INVOKE CheckMenuRadioItem, rbx, 10, 13, rsi, 0
    INVOKE AppendMenuW, rbx, 0x800, 0, 0
    call slots_find
    mov ecx, 24
    call slot_menu
    mov rsi, rax
    INVOKE AppendMenuW, rbx, 0x10, rsi, s_load      ; destroyed along with the menu
    mov ecx, 34
    call slot_menu
    mov rsi, rax
    INVOKE AppendMenuW, rbx, 0x10, rsi, s_save
    INVOKE AppendMenuW, rbx, 0x800, 0, 0
    xor esi, esi
    cmp dword [membranes], 0
    setne sil
    shl esi, 3                      ; MF_CHECKED
    INVOKE AppendMenuW, rbx, rsi, 6, s_memb
    xor esi, esi
    cmp dword [smooth], 0
    setne sil
    shl esi, 3
    INVOKE AppendMenuW, rbx, rsi, 7, s_smooth
    xor esi, esi
    cmp dword [mixed], 0
    setne sil
    shl esi, 3
    INVOKE AppendMenuW, rbx, rsi, 8, s_mixed
    xor esi, esi
    cmp dword [dimlone], 0
    setne sil
    shl esi, 3
    INVOKE AppendMenuW, rbx, rsi, 9, t_dim
    INVOKE AppendMenuW, rbx, 0x800, 0, 0
    INVOKE AppendMenuW, rbx, 0, 22, s_panel
    mov rsi, [userpause]
    shl esi, 3
    INVOKE AppendMenuW, rbx, rsi, 3, s_pause
    call boot_enabled
    xor esi, esi
    test eax, eax
    setz sil
    shl esi, 3
    INVOKE AppendMenuW, rbx, rsi, 4, s_boot
    INVOKE AppendMenuW, rbx, 0x800, 0, 0
    INVOKE AppendMenuW, rbx, 0, 5, s_exit
    INVOKE GetCursorPos, pt
    INVOKE SetForegroundWindow, [hctl]
    movsxd rsi, dword [pt]
    movsxd r10, dword [pt+4]
    INVOKE TrackPopupMenu, rbx, 0x102, rsi, r10, 0, [hctl], 0
    mov esi, eax
    INVOKE DestroyMenu, rbx
    mov ecx, esi
    call command
    xor eax, eax
    add rsp, 72
    pop rsi
    pop rbx
    ret

; ecx = 24 to load, 34 to save: a menu of the slots -> rax
slot_menu:
    push rbx
    push rsi
    push rdi
    push r12
    push rbp
    sub rsp, 32
    mov edi, ecx
    mov ebp, -1
    cmp edi, 24
    jne .build
    call slot_current
    mov ebp, eax
.build:
    call CreatePopupMenu
    mov rbx, rax
    xor esi, esi
.l: xor r12d, r12d
    lea r10, [m_used]
    lea rax, [m_replace]
    cmp edi, 34
    cmove r10, rax
    bt [slots], esi
    jc .add
    lea r10, [m_empty]
    cmp edi, 24
    sete r12b                       ; nothing to load: gray
.add:
    cmp edi, 34
    jne .number
    test esi, esi
    jnz .number
    lea r10, [m_locked]
    mov r12d, 1
.number:
    lea eax, [rsi+'1']
    mov [r10+5*2], ax
    cmp esi, ebp
    jne .plain
    or r12d, 8                      ; check mark
.plain:
    lea r11d, [rdi+rsi]
    INVOKE AppendMenuW, rbx, r12, r11, r10
    inc esi
    cmp esi, NSLOTS
    jb .l
    mov rax, rbx
    add rsp, 32
    pop rbp
    pop r12
    pop rdi
    pop rsi
    pop rbx
    ret

; ecx = a tray menu item (the panel's buttons use the same numbers)
command:
    push rbx
    push rsi
    sub rsp, 72
    mov esi, ecx
    cmp esi, 1
    je .new
    cmp esi, 34
    jae .save
    cmp esi, 24
    jae .load
    cmp esi, 21
    je .edit
    cmp esi, 22
    je .panel
    cmp esi, 10
    jae .mode
    cmp esi, 3
    je .pause
    cmp esi, 4
    je .boot
    cmp esi, 5
    je .exit
    cmp esi, 6
    je .membranes
    cmp esi, 7
    je .smooth
    cmp esi, 8
    je .mixed
    cmp esi, 9
    je .dim
.done:
    xor eax, eax
    add rsp, 72
    pop rsi
    pop rbx
    ret
.new:
    mov qword [wantrestart], 1
    jmp .done
.save:
    lea ecx, [rsi-34]
    call slot_save
    test eax, eax
    jnz .done
    INVOKE MessageBoxW, [hctl], s_readonly, s_title, 0x30
    jmp .done
.load:
    lea ecx, [rsi-24]
    call slot_load
    jmp .done
.mode:
    sub esi, 10
    cmp esi, 2
    jne .setmode
    mov qword [wantrules], 1        ; every click shuffles them
.setmode:
    mov [mode], rsi
    INVOKE RegSetKeyValueW, HKCU, s_key, s_mode, 4, mode, 4
    jmp .done
.membranes:
    xor dword [membranes], 1
    mov qword [repaint], 1          ; shows even while paused
    INVOKE RegSetKeyValueW, HKCU, s_key, s_memb, 4, membranes, 4
    jmp .done
.panel:
    call panel_open
    jmp .done
.edit:
    lea rcx, [inipath]
    call settings_create
    INVOKE ShellExecuteW, 0, 0, inipath, 0, 0, 1
    jmp .done
.dim:
    xor dword [dimlone], 1
    mov dword [look_changed], 1
    mov qword [repaint], 1
    INVOKE RegSetKeyValueW, HKCU, s_key, s_dim, 4, dimlone, 4
    jmp .done
.mixed:
    xor dword [mixed], 1
    mov qword [repaint], 1
    INVOKE RegSetKeyValueW, HKCU, s_key, s_mixed, 4, mixed, 4
    jmp .done
.smooth:
    xor dword [smooth], 1
    INVOKE RegSetKeyValueW, HKCU, s_key, s_smooth, 4, smooth, 4
    jmp .done
.pause:
    xor qword [userpause], 1
    jmp .done
.boot:
    call boot_enabled
    test eax, eax
    jz .unboot
    mov word [exepath], '"'
    INVOKE GetModuleFileNameW, 0, exepath+2, 590
    lea rcx, [exepath]
    mov dword [rcx+rax*2+2], '"'    ; closing quote + terminator
    lea rsi, [rax*2+6]
    INVOKE RegSetKeyValueW, HKCU, s_run, s_name, 1, exepath, rsi
    jmp .done
.unboot:
    INVOKE RegDeleteKeyValueW, HKCU, s_run, s_name
    jmp .done
.exit:
    mov ecx, 2
    call tray
    INVOKE DestroyWindow, [hwall]
    INVOKE ExitProcess, 0

custom_start:                       ; the rules on screen become the custom ones
    push rsi
    push rdi
    lea rsi, [goal]
    lea rdi, [custom]
    mov ecx, 64
    rep movsd
    pop rdi
    pop rsi
    ret

; ---- save slots: "save slot N.ini" next to the exe. A copy of settings.ini, with the
; rules on screen as the custom ones, and the tray switches ----
slots_find:                         ; fill in slots
    push rbx
    push rsi
    sub rsp, 40
    xor ebx, ebx
    xor esi, esi
.l: mov ecx, ebx
    call slot_file
    INVOKE GetFileAttributesW, slotpath
    cmp eax, -1
    je .no
    bts esi, ebx
.no:
    inc ebx
    cmp ebx, NSLOTS
    jb .l
    mov [slots], esi
    add rsp, 40
    pop rsi
    pop rbx
    ret

slot_file:                          ; ecx = 0-4: point slotpath at it
    push rsi
    push rdi
    mov edx, ecx
    lea rsi, [s_slotfile]
    mov rdi, [slotname]
    mov ecx, 16
    rep movsw
    add edx, '1'
    mov [rdi-16*2+10*2], dx
    pop rdi
    pop rsi
    ret

; -> eax = the slot that is on screen, or -1: custom rules, and everything as it was saved.
; Compares instead of remembering, so it's right after a restart, an edit or an undo too.
slot_current:
    push rbx
    push rsi
    push rdi
    push r12
    sub rsp, 40
    cmp qword [mode], 3
    jne .none
    mov ebx, [lastslot]             ; if two slots are the same, prefer this one
    mov r12d, NSLOTS
.slot:
    bt [slots], ebx
    jnc .next
    mov ecx, ebx
    call slot_file
    lea rcx, [inipath]
    lea rdx, [slotpath]
    call settings_same
    test eax, eax
    jz .next
    lea rsi, [switches]
    lea rdi, [rsi+4*16]
.switch:
    mov rax, [rsi+8]
    mov r10d, [rax]
    INVOKE GetPrivateProfileIntW, s_switches, [rsi], r10, slotpath
    mov rcx, [rsi+8]
    cmp eax, [rcx]
    jne .next
    add rsi, 16
    cmp rsi, rdi
    jb .switch
    mov eax, ebx
    jmp .ret
.next:
    inc ebx
    cmp ebx, NSLOTS
    jb .same
    xor ebx, ebx
.same:
    dec r12d
    jnz .slot
.none:
    mov eax, -1
.ret:
    add rsp, 40
    pop r12
    pop rdi
    pop rsi
    pop rbx
    ret

; ecx = 0-4: save everything there -> eax = 0 if that failed
slot_save:
    push rbx
    push rsi
    push rdi
    sub rsp, 64
    mov eax, 1
    test ecx, ecx
    jz .ret                         ; slot 1 is locked
    mov [lastslot], ecx
    call slot_file
    lea rcx, [inipath]
    call settings_create
    INVOKE CopyFileW, inipath, slotpath, 0
    test eax, eax
    jz .ret
    lea rcx, [slotpath]
    lea rdx, [goal]                 ; what the screen is blending toward
    lea rax, [custom]
    cmp qword [mode], 3
    cmove rdx, rax
    call settings_write_rules
    lea rsi, [switches]
    xor ebx, ebx
.l: mov rax, [rsi+8]
    mov eax, [rax]
    add eax, '0'
    mov [rsp+48], eax
    lea rdi, [rsp+48]
    INVOKE WritePrivateProfileStringW, s_switches, [rsi], rdi, slotpath
    mov edi, eax
    add rsi, 16
    inc ebx
    cmp ebx, 4
    jb .l
    call slots_find
    mov eax, edi
.ret:
    add rsp, 64
    pop rdi
    pop rsi
    pop rbx
    ret

; ecx = 0-4: use what was saved there
slot_load:
    push rbx
    push rsi
    push rdi
    sub rsp, 64
    mov [lastslot], ecx
    call slot_file
    INVOKE CopyFileW, slotpath, inipath, 0
    test eax, eax
    jz .ret
    INVOKE WritePrivateProfileStringW, s_switches, 0, 0, inipath    ; those live in the registry
    lea rsi, [switches]
    mov ebx, 6
.l: mov rdi, [rsi+8]
    mov edi, [rdi]
    INVOKE GetPrivateProfileIntW, s_switches, [rsi], rdi, slotpath
    cmp eax, edi
    je .same
    mov ecx, ebx
    call command
.same:
    add rsi, 16
    inc ebx
    cmp ebx, 10
    jb .l
    mov ecx, 13                     ; custom rules. poll sees the new file and reads it
    call command
.ret:
    add rsp, 64
    pop rdi
    pop rsi
    pop rbx
    ret

; WM_REBUILD, sent by the render thread while it waits: make the desktop window.
; Windows 11 24H2+ layout: Progman holds the icon view, then us, then the
; WorkerW that paints the normal wallpaper.
build_window:
    push rbx
    sub rsp, 96
    cmp qword [hwall], 0
    je .fresh
    INVOKE DestroyWindow, [hwall]
    mov qword [hwall], 0
.fresh:
    cmp qword [hook], 0
    je .nohook
    INVOKE UnhookWinEvent, [hook]
    mov qword [hook], 0
.nohook:
    INVOKE FindWindowW, s_progman, 0
    mov [progman], rax
    test rax, rax
    jz .fail
    INVOKE SendMessageTimeoutW, [progman], 0x52C, 0xD, 1, 0, 1000, res
    INVOKE FindWindowExW, [progman], 0, s_defview, 0
    mov [defview], rax
    test rax, rax
    jz .fail
    mov rbx, [gx]
    neg rbx
    mov r10, [gy]
    neg r10
    INVOKE CreateWindowExW, 0x08080000, s_class, 0, 0x50000000, rbx, r10, [gw], [gh], [progman], 0, [hinst], 0
    mov [hwall], rax
    test rax, rax
    jz .fail
    INVOKE SetLayeredWindowAttributes, [hwall], 0, 255, 2
    INVOKE SetWindowPos, [hwall], [defview], 0, 0, 0, 0, 0x13
    ; be told when windows are created, destroyed, shown, hidden or reordered there
    INVOKE GetWindowThreadProcessId, [progman], res
    mov eax, [res]
    mov [res], rax
    INVOKE SetWinEventHook, 0x8000, 0x8004, 0, stay_on_top, [res], 0, 0
    mov [hook], rax
.fail:
    mov rax, [hwall]
    add rsp, 96
    pop rbx
    ret

; ---- render thread ----
%macro METRIC 2
    INVOKE GetSystemMetrics, %1
    movsxd rax, eax
    cmp rax, [%2]
    je %%same
    mov [%2], rax
    or ebx, 1
%%same:
%endmacro

; ecx = what dirty says: put changed settings to use
apply_settings:
    push rbx
    sub rsp, 32
    mov ebx, ecx
    mov dword [look_changed], 1
    mov qword [repaint], 1
    call sim_apply
    test ebx, 2
    jz .ret
    mov eax, [s_count]
    cmp eax, [built_n]
    jne .restart
    mov eax, [s_types]
    cmp eax, [built_t]
    je .ret
.restart:
    mov qword [gw], 0               ; other particles: start over, as if the screen had changed
    mov dword [pollctr], 100
.ret:
    add rsp, 32
    pop rbx
    ret

; Rebuild if the screen or Explorer changed; work out whether we're visible.
poll:
    push rbx
    push rsi
    push rdi
    push r12
    sub rsp, 88
    mov dword [pollctr], 0
    lea rcx, [inipath]
    call settings_poll
    test eax, eax
    jz .geometry
    mov ecx, 3
    call apply_settings
.geometry:
    xor ebx, ebx
    METRIC 76, gx
    METRIC 77, gy
    mov esi, ebx                    ; moved, size unchanged
    xor ebx, ebx
    METRIC 0, gw
    METRIC 1, gh
    test ebx, ebx
    jz .window
    mov ecx, [gw]
    mov edx, [gh]
    mov eax, [s_count]
    mov [built_n], eax
    mov eax, [s_types]
    mov [built_t], eax
    call sim_init
    mov esi, 1
.window:
    test esi, esi
    jnz .rebuild
    cmp qword [ready], 0
    je .rebuild
    INVOKE IsWindow, [hwall]
    test eax, eax
    jz .rebuild
    call stay_on_top                ; backup for the event below
    jmp .cover
.rebuild:
    call gfx_free                   ; before its window goes away
    INVOKE SendMessageW, [hctl], WM_REBUILD, 0, 0
    mov [ready], rax
    test rax, rax
    jz .cover
    call gfx_init
    mov [ready], rax
    mov qword [repaint], 1
.cover:
    ; Sample an 8x6 grid of screen points. If none of them shows the desktop,
    ; windows cover everything and there is nothing to draw for.
    xor edi, edi
    xor r12d, r12d
.pt:
    mov eax, edi
    and eax, 7
    lea eax, [rax*2+1]
    imul eax, [gw]
    shr eax, 4
    mov ecx, eax
    mov eax, edi
    shr eax, 3
    lea eax, [rax*2+1]
    imul eax, [gh]
    xor edx, edx
    mov r8d, 12
    div r8d
    shl rax, 32
    or rcx, rax
    call on_desktop
    or r12d, eax
    inc edi
    cmp edi, 48
    jb .pt
    xor r12d, 1
%ifdef BENCH
    xor r12d, r12d
%endif
    mov [covered], r12
    add rsp, 88
    pop r12
    pop rdi
    pop rsi
    pop rbx
    ret

on_desktop:                         ; rcx = packed POINT -> eax 1/0
    sub rsp, 40
    call WindowFromPoint
    test rax, rax
    jz .no
    mov rcx, rax
    mov edx, 2
    call GetAncestor
    cmp rax, [progman]
    jne .no
    mov eax, 1
    add rsp, 40
    ret
.no:
    xor eax, eax
    add rsp, 40
    ret

; Switching virtual desktops (or changing the wallpaper) makes Explorer put a new
; wallpaper layer above us. Get back to just below the icons. Windows calls this
; (on the UI thread) whenever Explorer creates, shows or reorders a window.
stay_on_top:
    sub rsp, 72
    INVOKE GetWindow, [defview], 2
    cmp rax, [hwall]
    je .ok
    INVOKE SetWindowPos, [hwall], [defview], 0, 0, 0, 0, 0x4013     ; async, don't activate
    test eax, eax
    jnz .ok
    INVOKE FindWindowExW, [progman], 0, s_defview, 0
    mov [defview], rax
.ok:
    add rsp, 72
    ret

; Draw a frame; if the graphics device is gone, have poll rebuild it.
present:
    sub rsp, 40
    mov qword [repaint], 0
    call gfx_draw
    test eax, eax
    jns .ok
    mov qword [ready], 0
.ok:
    add rsp, 40
    ret

; Cursor -> mouse_* globals. Only acts where the bare desktop is under it.
mouse:
    push rbx
    sub rsp, 32
    mov dword [mouse_on], 0
    INVOKE GetCursorPos, pt
    test eax, eax
    jz .off
    vmovq xmm0, [pt]
    vcvtdq2ps xmm0, xmm0
    vmovq [mouse_pos], xmm0
    vxorps xmm1, xmm1, xmm1
    cmp dword [havept], 0
    je .novel
    vmovq xmm1, [lastpt]
    vsubps xmm1, xmm0, xmm1
.novel:
    vmovq [lastpt], xmm0
    mov dword [havept], 1
    vmovq xmm2, [mouse_vel]         ; smoothed px/frame
    vsubps xmm1, xmm1, xmm2
    vfmadd231ps xmm2, xmm1, [c_vmix]
    vmovq [mouse_vel], xmm2
    mov rcx, [pt]
    call on_desktop
    test eax, eax
    jz .off
    mov dword [mouse_on], 1
    INVOKE GetAsyncKeyState, 1
    test ax, ax
    js .pull
    cmp dword [pulling], 0
    je .hover
    mov dword [pulling], 0
    mov dword [burst], BURST_FRAMES
.hover:
    lea rax, [par_hover]
    cmp dword [burst], 0
    je .set
    dec dword [burst]
    lea rax, [par_burst]
    jmp .set
.pull:
    mov dword [pulling], 1
    lea rax, [par_pull]
.set:
    vmovups xmm0, [rax]
    vmovups [mouse_par], xmm0
    jmp .ret
.off:
    mov dword [pulling], 0
.ret:
    add rsp, 32
    pop rbx
    ret

render_thread:
    push rbx
    sub rsp, 64
    INVOKE CreateWaitableTimerExW, 0, 0, 2, 0x1F0003    ; high resolution
    mov [timer], rax
    xor eax, eax
    cmp qword [mode], 3
    sete al
    mov [use_custom], eax           ; from the first step
    call poll
    INVOKE LoadImageW, [hinst], 1, 1, 0, 0, 0x40    ; our icon, default size
    mov [nid+32], rax
%ifdef WARM                         ; skip ahead before showing anything
    mov ebx, WARM
.warm:
    call sim_step
    dec ebx
    jnz .warm
%endif
%ifndef BENCH
    xor ecx, ecx
    call tray
%endif
.frame:
    xor ecx, ecx
    xchg ecx, [dirty]
    test ecx, ecx
    jz .clean
    call apply_settings
.clean:
    inc dword [pollctr]
    cmp dword [pollctr], 15
    jb .nopoll
    call poll
.nopoll:
    cmp qword [ready], 0
    je .idle
    cmp qword [wantrestart], 0
    je .norestart
    mov qword [wantrestart], 0
    call sim_scatter
    mov dword [tillstep], 0
    mov dword [moved], 1
    mov qword [repaint], 1          ; shows even while paused
.norestart:
    cmp qword [wantrules], 0
    jne .rules
    cmp qword [mode], 1
    jne .norules
    inc dword [age]
    mov eax, [evolve]
    cmp [age], eax
    jb .norules
.rules:
    mov qword [wantrules], 0
    mov dword [age], 0
    call sim_new_rules
    mov dword [use_custom], 0
    call shape_rules                ; so the settings window shows them even while paused
.norules:
    mov rax, [covered]
    or rax, [userpause]
    jnz .paused
    call mouse
    dec dword [tillstep]
    jns .drawit
    mov dword [tillstep], STEP_EVERY-1
    xor eax, eax
    cmp qword [mode], 3
    sete al
    mov [use_custom], eax
    cmp qword [mode], 0
    jne .nodrift
    call sim_walk
.nodrift:
    call sim_step
    mov dword [moved], 1
.drawit:
    cmp dword [smooth], 0
    jne .draw
    cmp dword [tillstep], 0             ; only the last frame before the next step: no slide left
    jne .drawn
.draw:
    call present
.drawn:
%ifdef BENCH
    dec dword [benchleft]
    jnz .notdone
    INVOKE ExitProcess, 0
.notdone:
%endif
    ; sleep until the next 1/60 s mark
    INVOKE GetSystemTimePreciseAsFileTime, now
    mov rax, [next]
    add rax, FRAME_100NS
    mov rcx, rax
    sub rcx, [now]
    jle .late
    cmp rcx, 2*FRAME_100NS
    ja .late
    mov [next], rax
    neg rcx
    mov [due], rcx
    INVOKE SetWaitableTimer, [timer], due, 0, 0, 0, 0
    INVOKE WaitForSingleObject, [timer], 100
    jmp .frame
.late:
    cmp rcx, -3*FRAME_100NS         ; a little late: skip the sleep and catch up
    jl .resync
    cmp rcx, 0
    jg .resync
    mov [next], rax
    jmp .frame
.resync:
    mov rax, [now]
    mov [next], rax
    jmp .frame
.paused:
    cmp qword [repaint], 0
    je .idle
    call present
.idle:
    mov dword [havept], 0
    INVOKE Sleep, 200
    mov dword [pollctr], 100
    jmp .frame
