; Drawing: Direct3D 11 through raw COM calls. The CPU only uploads the particle
; list (16 bytes each); shaders.hlsl does the rest. All of it runs on the render
; thread. gfx_init may be called again at any time: it starts from scratch.

extern D3D11CreateDeviceAndSwapChain, CreateDXGIFactory1

; COM object, method index, args...   Same rules for args as INVOKE.
%macro COM 2-*
    %define %%idx %2
    %push
    %xdefine %$obj %1
    %rotate 2
    %if %0 == 2
        ARGS %$obj
    %else
        ARGS %$obj, %{1:-3}
    %endif
    %pop
    mov rax, [rcx]
    call [rax+%%idx*8]
%endmacro
; ID3D11Device
%define CreateBuffer              3
%define CreateTexture2D           5
%define CreateShaderResourceView  7
%define CreateRenderTargetView    9
%define CreateVertexShader        12
%define CreatePixelShader         15
%define CreateBlendState          20
; ID3D11DeviceContext
%define VSSetConstantBuffers      7
%define PSSetShaderResources      8
%define PSSetShader               9
%define VSSetShader               11
%define CtxDraw                   13
%define CtxMap                    14
%define CtxUnmap                  15
%define PSSetConstantBuffers      16
%define IASetPrimitiveTopology    24
%define VSSetShaderResources      25
%define OMSetRenderTargets        33
%define OMSetBlendState           35
%define UpdateSubresource         48
%define RSSetViewports            44
%define ClearRenderTargetView     50
; IDXGIFactory6, IDXGISwapChain
%define EnumAdapterByGpuPreference 29
%define SwapPresent               8
%define SwapGetBuffer             9

section .data
%macro SHADER 1
align 16
%1:     incbin %strcat("build/", %str(%1), ".cso")
%1_len: equ $ - %1
%endmacro
SHADER vs_full
SHADER vs_tile
SHADER vs_blob
SHADER vs_bead
SHADER vs_same
SHADER ps_copy
SHADER ps_blob
SHADER ps_scene
SHADER ps_plain
SHADER ps_bead
align 8
iid_tex2d: dd 0x6f15aaf2
           dw 0xd208, 0x4e89
           db 0x9a,0xb4,0x48,0x95,0x35,0xd3,0x4f,0x9c
iid_factory6: dd 0xc1b6694f
           dw 0xff09, 0x44a9
           db 0xb0,0x3c,0x77,0x90,0x0a,0x0a,0x1d,0x17
iid_adapter: dd 0x2411e7e1
           dw 0x12ac, 0x4ccf
           db 0xbd,0x14,0x97,0x98,0xe8,0x53,0x4d,0xc0
swapdesc:  dd 0,0, 0,0, 87,0,0          ; size, rate, BGRA8
           dd 1,0, 0x20, 2, 0           ; no MSAA, render target, 2 buffers
swapwnd:   dq 0
           dd 1, 3, 0, 0                ; windowed, FLIP_SEQUENTIAL: buffers keep their contents
texdesc:   dd 0,0, 1,1, 10, 1,0, 0, 0x28, 0, 0      ; RGBA16F, render target + texture
bufdesc:   dd 0, 2, 8, 0x10000, 0x40, 16            ; dynamic structured buffer
cbdesc:    dd screencb_end-screencb, 0, 4, 0, 0, 0
%macro BLEND 3                          ; result = src*%2 + dst*%3
%1:        dd 0, 0
    times 8 dd 1, %2,%3,1, %2,%3,1, 15
%endmacro
BLEND bd_add, 2, 2                      ; 1, 1
BLEND bd_over, 2, 6                     ; 1, 1 - source alpha
BLEND bd_mix, 14, 15                    ; f, 1 - f, with f given when drawing
follow:    times 4 dd FOLLOW
follow30:  times 4 dd FOLLOW_30
black:     dd 0.0, 0.0, 0.0, 0.0
one:       times 4 dd 1.0
perstep:   dd 0.0                       ; 1 / STEP_EVERY, set in gfx_init

section .bss
alignb 16
cbinit:    resq 3
mapped:    resq 2
view_lo:   resd 6                       ; viewports: light field, screen
view_hi:   resd 6
alignb 8
coms:                                   ; every COM pointer we hold
factory:   resq 1
adapter:   resq 1
swap:      resq 1
dev:       resq 1
ctx:       resq 1
backbuf:   resq 1
rtv_back:  resq 1
tex:       resq 2                       ; light field: 0 = this step, 1 = shown, follows 0
rtv:       resq 2
srv:       resq 2
partbuf:   resq 1
partsrv:   resq 1
cb:        resq 1
b_add:     resq 1
b_over:    resq 1
b_mix:     resq 1
s_vfull:   resq 1
s_vtile:   resq 1
s_vblob:   resq 1
s_vbead:   resq 1
s_vsame:   resq 1
s_pcopy:   resq 1
s_pblob:   resq 1
s_pscene:  resq 1
s_pplain:  resq 1
s_pbead:   resq 1
coms_end:
fieldok:   resd 1                       ; the shown field is recent enough to blend from
fullleft:  resd 1                       ; frames that still need the whole screen drawn
tilecount: resd 1

section .text
gfx_free:
    push rbx
    push rsi
    sub rsp, 40
    lea rbx, [coms_end]
    lea rsi, [coms]
.l: sub rbx, 8                          ; newest first, swap chain last
    mov rcx, [rbx]
    test rcx, rcx
    jz .none
    mov rax, [rcx]
    call [rax+16]                       ; Release
    mov qword [rbx], 0
.none:
    cmp rbx, rsi
    ja .l
    add rsp, 40
    pop rsi
    pop rbx
    ret

%macro TRY 0
    test eax, eax
    js .fail
%endmacro

; Build everything for window hwall, gw x gh. -> eax = 1 if it worked
gfx_init:
    push rbx
    push rsi
    push rdi
    sub rsp, 96
    call gfx_free
    mov dword [fieldok], 0
    mov eax, [gw]
    mov ecx, [gh]
    mov dword [look_changed], 1
    mov [swapdesc], eax
    mov [swapdesc+4], ecx
    vcvtsi2ss xmm0, xmm0, eax
    vcvtsi2ss xmm1, xmm1, ecx
    vmovss [screencb], xmm0
    vmovss [screencb+4], xmm1
    vmovss [view_hi+8], xmm0
    vmovss [view_hi+12], xmm1
    vmovss xmm2, [one]
    vmovss [view_hi+20], xmm2
    vmovss [view_lo+20], xmm2
    mov edx, STEP_EVERY
    vcvtsi2ss xmm3, xmm3, edx
    vdivss xmm3, xmm2, xmm3
    vmovss [perstep], xmm3
    vdivss xmm3, xmm2, xmm0
    vmovss [screencb+8], xmm3
    vdivss xmm3, xmm2, xmm1
    vmovss [screencb+12], xmm3
    add eax, 7                          ; the light field is 1/8 size
    add ecx, 7
    shr eax, 3
    shr ecx, 3
    mov [texdesc], eax
    mov [texdesc+4], ecx
    vcvtsi2ss xmm0, xmm0, eax
    vcvtsi2ss xmm1, xmm1, ecx
    vmovss [view_lo+8], xmm0
    vmovss [view_lo+12], xmm1
    mov rax, [hwall]
    mov [swapwnd], rax
    ; Ask for the low-power GPU. On a laptop that is the one driving the screen;
    ; the default can be the other one, which then copies every frame across.
    INVOKE CreateDXGIFactory1, iid_factory6, factory
    test eax, eax
    js .anygpu
    COM [factory], EnumAdapterByGpuPreference, 0, 1, iid_adapter, adapter
.anygpu:
    xor ebx, ebx                        ; driver type: 0 with an adapter, else 1
    cmp qword [adapter], 0
    sete bl
    ; flags: single-threaded, no extra driver threads
    INVOKE D3D11CreateDeviceAndSwapChain, [adapter], rbx, 0, 9, 0, 0, 7, swapdesc, swap, dev, 0, ctx
    TRY
    COM [swap], SwapGetBuffer, 0, iid_tex2d, backbuf
    TRY
    COM [dev], CreateRenderTargetView, [backbuf], 0, rtv_back
    TRY
    xor ebx, ebx
.tex:
    lea rsi, [tex]
    lea rsi, [rsi+rbx*8]
    COM [dev], CreateTexture2D, texdesc, 0, rsi
    TRY
    lea rdi, [rsi+rtv-tex]
    COM [dev], CreateRenderTargetView, [rsi], 0, rdi
    TRY
    lea rdi, [rsi+srv-tex]
    COM [dev], CreateShaderResourceView, [rsi], 0, rdi
    TRY
    inc ebx
    cmp ebx, 2
    jb .tex
    mov eax, [npart]
    add eax, 7                          ; the upload writes 8 at a time
    and eax, -8
    mov [screencb+16], eax              ; then come the tiles
    mov ecx, [tilew]
    shr ecx, 1
    inc ecx
    imul ecx, [tileh]
    add eax, ecx
    shl eax, 4
    mov [bufdesc], eax
    COM [dev], CreateBuffer, bufdesc, 0, partbuf
    TRY
    COM [dev], CreateShaderResourceView, [partbuf], 0, partsrv
    TRY
    lea rax, [screencb]
    mov [cbinit], rax
    COM [dev], CreateBuffer, cbdesc, cbinit, cb
    TRY
    COM [dev], CreateBlendState, bd_add, b_add
    TRY
    COM [dev], CreateBlendState, bd_over, b_over
    TRY
    COM [dev], CreateBlendState, bd_mix, b_mix
    TRY
%macro MAKE 3
    COM [dev], %1, %2, %2_len, 0, %3
    TRY
%endmacro
    MAKE CreateVertexShader, vs_full, s_vfull
    MAKE CreateVertexShader, vs_tile, s_vtile
    MAKE CreateVertexShader, vs_blob, s_vblob
    MAKE CreateVertexShader, vs_bead, s_vbead
    MAKE CreateVertexShader, vs_same, s_vsame
    MAKE CreatePixelShader, ps_copy, s_pcopy
    MAKE CreatePixelShader, ps_blob, s_pblob
    MAKE CreatePixelShader, ps_scene, s_pscene
    MAKE CreatePixelShader, ps_plain, s_pplain
    MAKE CreatePixelShader, ps_bead, s_pbead
    ; state that never changes
    COM [ctx], VSSetConstantBuffers, 0, 1, cb
    COM [ctx], PSSetConstantBuffers, 0, 1, cb
    COM [ctx], VSSetShaderResources, 0, 1, partsrv
    COM [ctx], IASetPrimitiveTopology, 4
    mov eax, 1
    jmp .ret
.fail:
    call gfx_free
    xor eax, eax
.ret:
    add rsp, 96
    pop rdi
    pop rsi
    pop rbx
    ret

; Draw and show one frame. -> eax < 0 if the device was lost
gfx_draw:
    push rbx
    push rsi
    push rdi
    push r12
    sub rsp, 72
    cmp dword [look_changed], 0
    je .look
    mov dword [look_changed], 0
    mov dword [fullleft], 2             ; one per swap chain buffer
    mov eax, [look_loner]
    cmp dword [dimlone], 0
    cmove eax, [one]
    mov [look_dust], eax
    COM [ctx], UpdateSubresource, [cb], 0, 0, screencb, 0, 0
.look:
    COM [ctx], CtxMap, [partbuf], 0, 4, 0, mapped      ; WRITE_DISCARD
    test eax, eax
    js .ret
    mov rcx, [mapped]
    vcvtsi2ss xmm1, xmm1, [tillstep]
    vmulss xmm1, xmm1, [perstep]
    call sim_export
    cmp dword [fullleft], 0
    jne .mark
    cmp dword [moved], 0            ; only when the physics has moved
    je .marked
.mark:
    call sim_mark_tiles
.marked:
    mov ecx, [screencb+16]
    shl rcx, 4
    add rcx, [mapped]
    call sim_list_tiles
    mov [tilecount], eax
    COM [ctx], CtxUnmap, [partbuf], 0
    mov ebx, [npart]
    lea ebx, [rbx+rbx*2]                ; one triangle each
    cmp qword [membranes], 0
    jne .field
    mov dword [fieldok], 0
    lea r12, [s_pplain]
    jmp .scene
.field:
    COM [ctx], RSSetViewports, 1, view_lo
    ; 1. particles into the field, only when the physics has moved
    cmp dword [fieldok], 0
    je .splat
    cmp dword [moved], 0
    je .follow
.splat:
    COM [ctx], ClearRenderTargetView, [rtv], black
    COM [ctx], OMSetRenderTargets, 1, rtv, 0
    COM [ctx], OMSetBlendState, [b_add], 0, -1
    COM [ctx], VSSetShader, [s_vblob], 0, 0
    COM [ctx], PSSetShader, [s_pblob], 0, 0
    COM [ctx], CtxDraw, rbx, 0
.follow:
    ; 2. the shown field follows it smoothly
    lea r10, [follow]
    lea rax, [follow30]
    cmp dword [smooth], 0
    cmove r10, rax
    cmp dword [fieldok], 0
    jne .recent
    lea r10, [one]
.recent:
    mov dword [fieldok], 1
    COM [ctx], OMSetBlendState, [b_mix], r10, -1
    COM [ctx], OMSetRenderTargets, 1, rtv+8, 0
    COM [ctx], PSSetShaderResources, 0, 1, srv
    COM [ctx], VSSetShader, [s_vfull], 0, 0
    COM [ctx], PSSetShader, [s_pcopy], 0, 0
    COM [ctx], CtxDraw, 3, 0
    lea r12, [s_pscene]
.scene:
    ; 3. background and bodies
    lea rdi, [s_vtile]
    mov esi, [tilecount]
    lea esi, [rsi+rsi*2]
    add esi, esi
    cmp dword [fullleft], 0
    je .tiles
    dec dword [fullleft]
    lea rdi, [s_vfull]
    mov esi, 3
.tiles:
    COM [ctx], RSSetViewports, 1, view_hi
    COM [ctx], OMSetRenderTargets, 1, rtv_back, 0
    COM [ctx], PSSetShaderResources, 0, 1, srv+8
    COM [ctx], OMSetBlendState, 0, 0, -1
    COM [ctx], VSSetShader, [rdi], 0, 0
    COM [ctx], PSSetShader, [r12], 0, 0
    COM [ctx], CtxDraw, rsi, 0
    ; 4. beads
    COM [ctx], OMSetBlendState, [b_over], 0, -1
    lea rdi, [s_vbead]
    lea rax, [s_vsame]
    cmp dword [mixed], 0
    cmove rdi, rax
    COM [ctx], VSSetShader, [rdi], 0, 0
    COM [ctx], PSSetShader, [s_pbead], 0, 0
    COM [ctx], CtxDraw, rbx, 0
    mov dword [moved], 0
    COM [swap], SwapPresent, 0, 0
.ret:
    add rsp, 72
    pop r12
    pop rdi
    pop rsi
    pop rbx
    ret
