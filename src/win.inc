; Calling Windows functions.
; INVOKE fn, args...   Args: immediates, labels (address), [qword globals], or
; registers other than rax/rcx/rdx/r8/r9. Callers reserve 32 + 8*(n-4) bytes.
%macro ARGS 1-*
%assign %%i 0
%rep %0
  %if %%i >= 4
    mov rax, %1
    mov [rsp+%%i*8], rax
  %elif %%i == 0
    %define %%a0 %1
  %elif %%i == 1
    %define %%a1 %1
  %elif %%i == 2
    %define %%a2 %1
  %elif %%i == 3
    %define %%a3 %1
  %endif
  %assign %%i %%i+1
  %rotate 1
%endrep
    mov rcx, %%a0
%if %0 > 1
    mov rdx, %%a1
%endif
%if %0 > 2
    mov r8, %%a2
%endif
%if %0 > 3
    mov r9, %%a3
%endif
%endmacro
%macro INVOKE 2-*
    ARGS %{2:-1}
    call %1
%endmacro
%macro WSTRING 1
    dw __?utf16?__(%1), 0
%endmacro
%macro WSTR 2
%1: WSTRING %2
%endmacro
