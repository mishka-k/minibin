; ============================================================================
;  MiniBin x64  --  Recycle Bin in the notification area (tray)
;
;  Pure x86-64 assembly, flat assembler (FASM), no CRT, no linker, no imports
;  beyond kernel32/user32/shell32. Output is a single tiny native PE64 .exe.
;
;  What it does:
;    * sits in the tray with the stock Windows "Recycle Bin" icon
;      (empty / full variant, pulled from SHGetStockIconInfo)
;    * tooltip shows live item count and size: "Корзина: 3 объекта, 1.4 МБ"
;    * left click            -> opens the Recycle Bin (shell:RecycleBinFolder)
;    * right click           -> menu: Открыть / Очистить / Выход
;    * re-adds itself after Explorer restarts (TaskbarCreated)
;    * one instance only (named mutex)
;
;  Build:  FASM.EXE minibin.asm minibin.exe
; ============================================================================

format PE64 GUI 5.0
entry start

include 'win64w.inc'            ; Unicode (W) APIs, wide TCHAR
include 'encoding/utf8.inc'     ; du '...' assembles UTF-8 source -> UTF-16LE

; ---- our own constants (ones not already in FASM's equates) ----------------
WM_TRAYMSG        = 8001h       ; WM_APP + 1 : tray callback message
SIID_RECYCLER     = 31          ; SHSTOCKICONID: empty bin
SIID_RECYCLERFULL = 32          ; SHSTOCKICONID: full bin
SHGSI_ICON        = 100h
SHGSI_SMALLICON   = 1
IDM_OPEN          = 1
IDM_EMPTY         = 2
IDM_EXIT          = 3
ERROR_ALREADY_EXISTS = 183
TIMER_ID          = 1
TIMER_MS          = 1500        ; how often the bin is re-queried (ms)

section '.text' code readable executable

; ============================================================================
;  start / WinMain
; ============================================================================
start:
        sub     rsp, 8                  ; rsp was 8 mod 16 at entry -> align

        ; ---- single instance --------------------------------------------
        invoke  CreateMutexW, 0, 0, sMutex
        mov     [hMutex], rax
        invoke  GetLastError
        cmp     eax, ERROR_ALREADY_EXISTS
        je      .e1

        ; ---- register the (hidden) window class ---------------------------
        invoke  GetModuleHandleW, 0
        mov     [hInst], rax
        mov     [wc.hInstance], rax
        invoke  RegisterClassExW, wc
        test    eax, eax
        jz      .e2

        ; hidden top-level window: exists only to receive tray callbacks
        mov     rax, [hInst]
        invoke  CreateWindowExW, 0, clsname, sTitle, 0, 0, 0, 0, 0, 0, 0, rax, 0
        mov     [hwndMain], rax
        test    rax, rax
        jz      .e3

        ; ---- stock recycle-bin icons (16x16 small variants) ---------------
        mov     dword [sii.cbSize], 544         ; sizeof(SHSTOCKICONINFO)
        invoke  SHGetStockIconInfo, SIID_RECYCLER, SHGSI_ICON or SHGSI_SMALLICON, sii
        mov     rax, [sii.hIcon]
        mov     [hIconEmpty], rax
        invoke  SHGetStockIconInfo, SIID_RECYCLERFULL, SHGSI_ICON or SHGSI_SMALLICON, sii
        mov     rax, [sii.hIcon]
        mov     [hIconFull], rax

        ; ---- fill NOTIFYICONDATAW -----------------------------------------
        mov     rax, [hwndMain]
        mov     [nid.hWnd], rax
        mov     dword [nid.uID], 1
        mov     dword [nid.uMsg], WM_TRAYMSG
        mov     dword [nid.uFlags], NIF_MESSAGE or NIF_ICON or NIF_TIP
        mov     rax, [hIconEmpty]
        mov     [nid.hIcon], rax
        lea     rsi, [sTitle]                   ; tooltip before first query
        lea     rdi, [nid.szTip]
        call    copy_w
        mov     word [rdi], 0
        invoke  Shell_NotifyIconW, NIM_ADD, nid
        mov     [nidAdded], eax

        ; ---- tray context menu --------------------------------------------
        invoke  CreatePopupMenu
        mov     [hMenu], rax
        invoke  AppendMenuW, rax, MF_STRING or MF_DEFAULT, IDM_OPEN, sMenuOpen
        invoke  AppendMenuW, [hMenu], MF_STRING, IDM_EMPTY, sMenuEmpty
        invoke  AppendMenuW, [hMenu], MF_SEPARATOR, 0, 0
        invoke  AppendMenuW, [hMenu], MF_STRING, IDM_EXIT, sMenuExit

        ; ---- explorer-restart notification + refresh timer ----------------
        invoke  RegisterWindowMessageW, sTaskbar
        mov     [uTaskbarCreated], eax
        invoke  SetTimer, [hwndMain], TIMER_ID, TIMER_MS, 0

        ; ---- first query ---------------------------------------------------
        call    query_and_update

        ; ---- message loop --------------------------------------------------
.msgloop:
        invoke  GetMessageW, msg, 0, 0, 0
        test    eax, eax
        jle     .e4
        invoke  TranslateMessage, msg
        invoke  DispatchMessageW, msg
        jmp     .msgloop

.e4:
        mov     dword [exitcode], 4
        jmp     .exit
.e1:
        mov     dword [exitcode], 1
        jmp     .exit
.e2:
        mov     dword [exitcode], 2
        jmp     .exit
.e3:
        invoke  GetLastError
        mov     [exitcode], eax
        jmp     .exit
.exit:
        invoke  ExitProcess, [exitcode]

; ============================================================================
;  query_and_update
;     SHQueryRecycleBinW -> if count/size changed: refresh icon + tooltip
; ============================================================================
query_and_update:
        sub     rsp, 8

        cmp     dword [nidAdded], 0             ; icon missing (explorer down)?
        jne     .query
        mov     dword [nid.uFlags], NIF_MESSAGE or NIF_ICON or NIF_TIP
        invoke  Shell_NotifyIconW, NIM_ADD, nid
        mov     [nidAdded], eax

.query:
        invoke  SHQueryRecycleBinW, 0, rbInfo
        test    eax, eax
        jnz     .done

        mov     rax, [rbInfo.size]
        cmp     rax, [lastSize]
        jne     .changed
        mov     rax, [rbInfo.items]
        cmp     rax, [lastCount]
        je      .done

.changed:
        mov     rax, [rbInfo.size]
        mov     [lastSize], rax
        mov     rax, [rbInfo.items]
        mov     [lastCount], rax

        call    format_tip

        mov     rax, [hIconEmpty]
        cmp     qword [rbInfo.items], 0
        je      .set
        mov     rax, [hIconFull]
.set:
        mov     [nid.hIcon], rax
        mov     dword [nid.uFlags], NIF_ICON or NIF_TIP
        invoke  Shell_NotifyIconW, NIM_MODIFY, nid

.done:
        add     rsp, 8
        ret

; ============================================================================
;  format_tip
;     "Корзина пуста"  or  "Корзина: <N> <объект|объекта|объектов>, <size>"
;     result written as UTF-16 into nid.szTip (zero-terminated)
; ============================================================================
format_tip:
        lea     rdi, [nid.szTip]

        mov     rax, [rbInfo.items]
        test    rax, rax
        jnz     .notempty
        lea     rsi, [sEmpty]
        call    copy_w
        mov     word [rdi], 0
        ret

.notempty:
        lea     rsi, [sPrefix]
        call    copy_w

        mov     rax, [rbInfo.items]
        call    utoa_w

        mov     word [rdi], ' '
        add     rdi, 2

        mov     rax, [rbInfo.items]
        call    pick_obj                        ; rsi -> plural word
        call    copy_w

        mov     word [rdi], ','
        mov     word [rdi+2], ' '
        add     rdi, 4

        mov     rax, [rbInfo.size]
        cmp     rax, 1048576
        jae     .mb

        ; ---- less than 1 MB: show kilobytes, rounded up ----------------
        add     rax, 1023
        shr     rax, 10
        test    rax, rax
        jnz     .kbok
        inc     rax
.kbok:
        call    utoa_w
        lea     rsi, [sKB]
        call    copy_w
        jmp     .end

        ; ---- >= 1 MB: show megabytes with one decimal place ------------
.mb:
        mov     rcx, rax
        shr     rcx, 20                         ; whole MB
        and     rax, 1048575                    ; remainder in bytes
        imul    rax, 10
        add     rax, 524288                     ; round to nearest tenth
        shr     rax, 20                         ; tenths 0..10
        mov     rdx, rcx
        cmp     eax, 10
        jb      .t10ok
        xor     eax, eax
        inc     rdx
.t10ok:
        mov     r8d, eax                        ; keep tenths digit in r8d
        mov     rax, rdx
        call    utoa_w
        mov     word [rdi], '.'
        add     rdi, 2
        add     r8w, '0'
        mov     [rdi], r8w
        add     rdi, 2
        lea     rsi, [sMB]
        call    copy_w

.end:
        mov     word [rdi], 0
        ret

; ============================================================================
;  utoa_w:  rax = unsigned value, rdi = wide dst (advanced past the digits)
;           clobbers rax, rdx, r9, r10, r11 only
; ============================================================================
utoa_w:
        lea     r9, [numbuf+64]
        mov     word [r9], 0                    ; terminator just past the digits
        mov     r10, 10
.digits:
        xor     edx, edx
        div     r10                             ; rax = q, rdx = digit
        add     dl, '0'
        movzx   edx, dl
        sub     r9, 2
        mov     [r9], dx
        test    rax, rax
        jnz     .digits
.copy:
        mov     r11w, [r9]
        test    r11w, r11w
        jz      .done
        mov     [rdi], r11w
        add     r9, 2
        add     rdi, 2
        jmp     .copy
.done:
        ret

; ============================================================================
;  pick_obj: rax = item count -> rsi = "объект" / "объекта" / "объектов"
;            clobbers rax, rdx, rcx
; ============================================================================
pick_obj:
        mov     rcx, 100
        xor     edx, edx
        div     rcx                             ; rdx = count % 100
        cmp     edx, 11
        jb      .low
        cmp     edx, 14
        jbe     .many
.low:
        mov     rax, rdx
        xor     edx, edx
        mov     rcx, 10
        div     rcx                             ; rdx = (count % 100) % 10
        cmp     edx, 1
        je      .one
        cmp     edx, 2
        jb      .many                           ; ends with 0
        cmp     edx, 4
        jbe     .two
.many:
        lea     rsi, [sObj5]
        ret
.one:
        lea     rsi, [sObj1]
        ret
.two:
        lea     rsi, [sObj2]
        ret

; ============================================================================
;  copy_w: rsi = wide src (zero-terminated), rdi = dst; advances rdi
;          clobbers r11
; ============================================================================
copy_w:
        mov     r11w, [rsi]
        test    r11w, r11w
        jz      .done
        mov     [rdi], r11w
        add     rsi, 2
        add     rdi, 2
        jmp     copy_w
.done:
        ret

; ============================================================================
;  wndproc: rcx=hwnd, rdx=msg, r8=wparam, r9=lparam
; ============================================================================
wndproc:
        push    rbx
        push    rsi
        push    rdi                             ; rsp now 16-byte aligned
        mov     [curHwnd], rcx                  ; hwnd of this message
        mov     ebx, edx                        ; msg
        mov     rsi, r8                         ; wparam
        mov     rdi, r9                         ; lparam

        cmp     ebx, WM_TRAYMSG
        je      .tray
        cmp     ebx, WM_TIMER
        je      .timer
        cmp     ebx, WM_DESTROY
        je      .destroy
        cmp     ebx, WM_CLOSE
        je      .close
        mov     eax, [uTaskbarCreated]
        test    eax, eax
        jz      .defwnd
        cmp     ebx, eax
        je      .taskbar

.defwnd:
        invoke  DefWindowProcW, [curHwnd], ebx, rsi, rdi
        jmp     .ret

.timer:
        call    query_and_update
        xor     eax, eax
        jmp     .ret

.close:
        invoke  DestroyWindow, [hwndMain]
        xor     eax, eax
        jmp     .ret

.taskbar:
        ; explorer restarted: bring the icon back
        mov     dword [nid.uFlags], NIF_MESSAGE or NIF_ICON or NIF_TIP
        invoke  Shell_NotifyIconW, NIM_ADD, nid
        mov     [nidAdded], eax
        mov     qword [lastCount], -1
        call    query_and_update
        xor     eax, eax
        jmp     .ret

.tray:
        mov     eax, edi                        ; legacy callback: lparam = mouse msg
        cmp     eax, WM_LBUTTONUP
        je      .open
        cmp     eax, WM_USER                    ; NIN_SELECT
        je      .open
        cmp     eax, WM_USER+1                  ; NIN_KEYSELECT
        je      .open
        cmp     eax, WM_RBUTTONUP
        je      .menu
        cmp     eax, WM_CONTEXTMENU
        je      .menu
        xor     eax, eax
        jmp     .ret

.open:
        invoke  ShellExecuteW, 0, sVerbOpen, sExplorer, sBinFolder, 0, SW_SHOWNORMAL
        xor     eax, eax
        jmp     .ret

.empty:
        invoke  SHEmptyRecycleBinW, [hwndMain], 0, 0
        mov     qword [lastCount], -1
        call    query_and_update
        xor     eax, eax
        jmp     .ret

.menu:
        invoke  GetCursorPos, pt
        invoke  SetForegroundWindow, [hwndMain]
        invoke  TrackPopupMenu, [hMenu], TPM_RIGHTBUTTON or TPM_RETURNCMD, [pt.x], [pt.y], 0, [hwndMain], 0
        mov     ebx, eax
        invoke  PostMessageW, [hwndMain], WM_NULL, 0, 0
        cmp     ebx, IDM_OPEN
        je      .open
        cmp     ebx, IDM_EMPTY
        je      .empty
        cmp     ebx, IDM_EXIT
        je      .destroy
        xor     eax, eax
        jmp     .ret

.destroy:
        invoke  KillTimer, [hwndMain], TIMER_ID
        invoke  Shell_NotifyIconW, NIM_DELETE, nid
        invoke  PostQuitMessage, 0
        xor     eax, eax

.ret:
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; ============================================================================
;  data
; ============================================================================
section '.data' data readable writeable

  hInst           dq 0
  hwndMain        dq 0
  curHwnd         dq 0
  hMutex          dq 0
  hIconEmpty      dq 0
  hIconFull       dq 0
  hMenu           dq 0
  lastSize        dq -1
  lastCount       dq -1
  nidAdded        dd 0
  exitcode        dd 0
  uTaskbarCreated dd 0

align 8
  wc:                               ; WNDCLASSEXW (80 bytes on x64)
    .cbSize         dd 80
    .style          dd 0
    .lpfnWndProc    dq wndproc
    .cbClsExtra     dd 0
    .cbWndExtra     dd 0
    .hInstance      dq 0
    .hIcon          dq 0
    .hCursor        dq 0
    .hbrBackground  dq 0
    .lpszMenuName   dq 0
    .lpszClassName  dq clsname
    .hIconSm        dq 0

align 8
  rbInfo:                           ; SHQUERYRBINFO (24 bytes on x64)
    .cbSize         dd 24
    .pad            dd 0
    .size           dq 0            ; +8  bytes in the bin
    .items          dq 0            ; +16 items in the bin

align 8
  sii:                              ; SHSTOCKICONINFO (544 bytes on x64)
    .cbSize         dd 544
    .pad            dd 0
    .hIcon          dq 0            ; +8
    .iSysImageIndex dd 0            ; +16
    .iIcon          dd 0            ; +20
    .szPath         rw 260          ; +24
  .end:

align 8
  nid:                              ; NOTIFYICONDATAW (976 bytes on x64)
    .cbSize         dd 976
    .pad            dd 0
    .hWnd           dq 0            ; +8
    .uID            dd 1            ; +16
    .uFlags         dd 0            ; +20
    .uMsg           dd WM_TRAYMSG   ; +24
    .pad2           dd 0            ; +28
    .hIcon          dq 0            ; +32
    .szTip          rw 128          ; +40
    .dwState        dd 0            ; +296
    .dwStateMask    dd 0            ; +300
    .szInfo         rw 256          ; +304
    .uTimeout       dd 0            ; +816
    .szInfoTitle    rw 64           ; +820
    .dwInfoFlags    dd 0            ; +948
    .guidItem       rq 2            ; +952
    .hBalloonIcon   dq 0            ; +968
  .end:

align 8
  msg             rb 64             ; MSG (48 bytes on x64)
  pt:
    .x            dd 0
    .y            dd 0
  numbuf          rw 34             ; scratch for utoa_w

; ---- compile-time layout assertions (fail the build if anything is off) ----
if (nid.hWnd - nid) <> 8
  display 'layout error: nid.hWnd', 13, 10
  err
end if
if (nid.uID - nid) <> 16
  display 'layout error: nid.uID', 13, 10
  err
end if
if (nid.uFlags - nid) <> 20
  display 'layout error: nid.uFlags', 13, 10
  err
end if
if (nid.uMsg - nid) <> 24
  display 'layout error: nid.uMsg', 13, 10
  err
end if
if (nid.hIcon - nid) <> 32
  display 'layout error: nid.hIcon', 13, 10
  err
end if
if (nid.szTip - nid) <> 40
  display 'layout error: nid.szTip', 13, 10
  err
end if
if (nid.dwState - nid) <> 296
  display 'layout error: nid.dwState', 13, 10
  err
end if
if (nid.szInfo - nid) <> 304
  display 'layout error: nid.szInfo', 13, 10
  err
end if
if (nid.uTimeout - nid) <> 816
  display 'layout error: nid.uTimeout', 13, 10
  err
end if
if (nid.szInfoTitle - nid) <> 820
  display 'layout error: nid.szInfoTitle', 13, 10
  err
end if
if (nid.dwInfoFlags - nid) <> 948
  display 'layout error: nid.dwInfoFlags', 13, 10
  err
end if
if (nid.guidItem - nid) <> 952
  display 'layout error: nid.guidItem', 13, 10
  err
end if
if (nid.hBalloonIcon - nid) <> 968
  display 'layout error: nid.hBalloonIcon', 13, 10
  err
end if
if (nid.end - nid) <> 976
  display 'layout error: sizeof(NOTIFYICONDATAW)', 13, 10
  err
end if

if (sii.hIcon - sii) <> 8
  display 'layout error: sii.hIcon', 13, 10
  err
end if
if (sii.end - sii) <> 544
  display 'layout error: sizeof(SHSTOCKICONINFO)', 13, 10
  err
end if

if (rbInfo.size - rbInfo) <> 8
  display 'layout error: rbInfo.size', 13, 10
  err
end if
if (rbInfo.items - rbInfo) <> 16
  display 'layout error: rbInfo.items', 13, 10
  err
end if

if (wc.lpfnWndProc - wc) <> 8
  display 'layout error: wc.lpfnWndProc', 13, 10
  err
end if
if (wc.hInstance - wc) <> 24
  display 'layout error: wc.hInstance', 13, 10
  err
end if
if (wc.lpszClassName - wc) <> 64
  display 'layout error: wc.lpszClassName', 13, 10
  err
end if
if (wc.hIconSm - wc) <> 72
  display 'layout error: wc.hIconSm', 13, 10
  err
end if

; ---- UTF-16 strings (source is UTF-8, translated at assembly time) --------
  clsname du 'MiniBinTrayWnd'
  dw 0
  sMutex du 'Local\MiniBinTray_SingleInstance'
  dw 0
  sTitle du 'Корзина'
  dw 0
  sPrefix du 'Корзина: '
  dw 0
  sEmpty du 'Корзина пуста'
  dw 0
  sObj1 du 'объект'
  dw 0
  sObj2 du 'объекта'
  dw 0
  sObj5 du 'объектов'
  dw 0
  sKB du ' КБ'
  dw 0
  sMB du ' МБ'
  dw 0
  sMenuOpen du 'Открыть корзину'
  dw 0
  sMenuEmpty du 'Очистить корзину'
  dw 0
  sMenuExit du 'Выход'
  dw 0
  sVerbOpen du 'open'
  dw 0
  sExplorer du 'explorer.exe'
  dw 0
  sBinFolder du 'shell:RecycleBinFolder'
  dw 0
  sTaskbar du 'TaskbarCreated'
  dw 0

; ============================================================================
;  imports
; ============================================================================
section '.idata' import data readable writeable

  library kernel32,'KERNEL32.DLL',\
          user32,'USER32.DLL',\
          shell32,'SHELL32.DLL'

  import  kernel32, \
          ExitProcess,'ExitProcess',\
          GetModuleHandleW,'GetModuleHandleW',\
          CreateMutexW,'CreateMutexW',\
          GetLastError,'GetLastError'

  import  user32, \
          RegisterClassExW,'RegisterClassExW',\
          CreateWindowExW,'CreateWindowExW',\
          DefWindowProcW,'DefWindowProcW',\
          GetMessageW,'GetMessageW',\
          TranslateMessage,'TranslateMessage',\
          DispatchMessageW,'DispatchMessageW',\
          PostQuitMessage,'PostQuitMessage',\
          PostMessageW,'PostMessageW',\
          DestroyWindow,'DestroyWindow',\
          SetTimer,'SetTimer',\
          KillTimer,'KillTimer',\
          CreatePopupMenu,'CreatePopupMenu',\
          AppendMenuW,'AppendMenuW',\
          TrackPopupMenu,'TrackPopupMenu',\
          GetCursorPos,'GetCursorPos',\
          SetForegroundWindow,'SetForegroundWindow',\
\
          RegisterWindowMessageW,'RegisterWindowMessageW'

  import  shell32, \
          Shell_NotifyIconW,'Shell_NotifyIconW',\
          SHQueryRecycleBinW,'SHQueryRecycleBinW',\
          SHEmptyRecycleBinW,'SHEmptyRecycleBinW',\
          SHGetStockIconInfo,'SHGetStockIconInfo',\
          ShellExecuteW,'ShellExecuteW'
