# MiniBin

**A 7 KB Recycle Bin tray icon written in pure x86-64 assembly.**

MiniBin puts the Windows Recycle Bin into the notification area as a single
native Win64 executable: **7,168 bytes**, no CRT, no linker, no runtime — the
only imports are 26 functions from `kernel32.dll`, `user32.dll` and
`shell32.dll`. One source file, written for the
[flat assembler (FASM)](https://flatassembler.net/).

## Features

- Tray icon uses the stock Windows Recycle Bin icons (empty / full) via
  `SHGetStockIconInfo(SIID_RECYCLER / SIID_RECYCLERFULL)` — no embedded resources.
- Live tooltip, refreshed every 1.5 s: `Корзина пуста` or
  `Корзина: 3 объекта, 5.7 МБ` — proper Russian plural forms
  (объект / объекта / объектов), KB below 1 MB, MB with one decimal above.
  No `wsprintf`: number formatting is a hand-written u64 → decimal routine.
- **Left click** opens the Recycle Bin (`explorer.exe shell:RecycleBinFolder`).
- **Right click** opens the menu: `Открыть корзину` (default, bold),
  `Очистить корзину` (stock `SHEmptyRecycleBinW` confirmation + progress UI),
  `Выход`.
- Single instance (named mutex `Local\MiniBinTray_SingleInstance`).
- Re-adds its icon after Explorer restarts (`TaskbarCreated`), and retries
  `NIM_ADD` on the next timer tick if the shell wasn't ready at logon.
- Windows 10 / 11, x64.

## Usage

Grab `minibin.exe` from [Releases](https://github.com/mishka-k/minibin/releases) and run it.

- On Windows 11 new tray icons land in the `^` overflow first — drag the icon
  onto the taskbar to pin it (its state is stored by the shell in
  `HKCU\Control Panel\NotifyIconSettings`, `IsPromoted=1`).
- Exit: right click → `Выход`.

### Autostart (optional)

```bat
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Run" /v MiniBin /t REG_SZ /d "\"C:\path\to\minibin.exe\"" /f
```

### Hide the desktop Recycle Bin icon (optional)

```bat
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel" /v "{645FF040-5081-101B-9F08-00AA002F954E}" /t REG_DWORD /d 1 /f
```

Then refresh the desktop (F5) or send `SHChangeNotify(SHCNE_ASSOCCHANGED, …)`.
Set the value back to `0` to restore the icon.

## Size

| | |
|---|---|
| `minibin.exe` | 7,168 bytes |
| sections (virtual size) | `.text` 2,216 · `.data` 2,266 · `.idata` 1,062 |
| imports | 26 functions: kernel32 4, user32 17, shell32 5 |
| image base | `0x400000`, entry `0x1000`, no relocations, no ASLR flag |

## Build

`build.bat` — Windows 10+ only, uses nothing but System32 `curl.exe` / `tar.exe`:

1. downloads flat assembler 1.73.32 into `.toolchain/` (once);
2. flattens `INCLUDE\*` into `.toolchain/` because FASM resolves include files
   against the current directory, not relative to the source;
3. runs `FASM.EXE ..\minibin.asm ..\minibin.exe`.

Manually: `FASM.EXE minibin.asm minibin.exe` with the contents of FASM's
`INCLUDE` directory sitting next to `minibin.asm`.

The source carries compile-time layout assertions for every Win32 struct it
touches (`NOTIFYICONDATAW` 976, `SHSTOCKICONINFO` 544, `SHQUERYRBINFO` 24,
`WNDCLASSEXW` 80 and the field offsets) — a wrong offset fails the build with
`layout error: ...`.

## Implementation notes

Things that bit me while writing this — useful if you do Win32 asm with FASM:

- **`invoke` and `[mem]` operands**: FASM's `invoke` sizes a `[symbol]` argument
  as 32 bits (`inc [hInst]` encodes a dword), so passing `[hInst]` — a 64-bit
  HINSTANCE — silently truncates it. Handles and pointers are loaded into a
  register first.
- **`WM_NCCREATE` and `DefWindowProcW`**: the window procedure must pass the
  `hwnd` from its own `rcx` (saved per message), not a global that is filled
  after `CreateWindowExW` returns — during creation the global is still 0,
  `DefWindowProcW(0, WM_NCCREATE, …)` fails and `CreateWindowExW` returns NULL
  with error 1400.
- **Legacy tray callbacks**: no `NIM_SETVERSION`, so the callback message's
  `lParam` is the mouse message (`WM_LBUTTONUP`, `WM_RBUTTONUP`, …) and `wParam`
  is the icon id. Hover also delivers `WM_MOUSEMOVE`, which the handler ignores.
- **`TrackPopupMenu` from a hidden window**: `SetForegroundWindow(hwnd)` before
  and `PostMessage(hwnd, WM_NULL)` after; otherwise the menu doesn't dismiss
  properly.
- **`RegisterWindowMessageW` lives in `user32.dll`**, not kernel32 — importing
  it from the wrong DLL gives `STATUS_ENTRYPOINT_NOT_FOUND` at load time.
- **UTF-8 source → UTF-16 strings at assembly time** with FASM's
  `encoding/utf8.inc` (`du 'Корзина'` emits UTF-16LE code units).
- **`SHQueryRecycleBinW(NULL, &info)`** returns `S_OK` for an empty bin too;
  the icon/tooltip are only pushed to the shell when count or size changes.

## Tests / diagnostics

`tests/` holds the probes used to verify the running binary (Windows, Python 3 +
PowerShell):

| file | what it checks |
|---|---|
| `check.py` | finds the tray window, reads `NOTIFYICONDATAW.szTip` out of the process via `ReadProcessMemory`, compares with `SHQueryRecycleBinW` |
| `uia_tray.ps1` | dumps the taskbar UIA tree — the tray button's name is the tooltip text |
| `menu_probe.py` | real right-click on the icon, dumps the `#32768` popup menu via `GetMenu*` |
| `desktop_listview.py` | lists desktop icons of `explorer.exe` via `LVM_GETITEMTEXTW` + remote memory |
| `click.ps1` | DPI-aware physical-pixel mouse helper |

## License

MIT — see [LICENSE](LICENSE).

---

**По-русски.** MiniBin — корзина в системном трее вместо иконки на рабочем столе:
один PE64-файл на 7 КБ, написан на ассемблере x86-64 под flat assembler, без CRT
и линкера. Тултип показывает количество и размер («Корзина: 3 объекта, 5.7 МБ»),
левый клик открывает корзину, правый — меню «Открыть / Очистить / Выход».
Сборка — `build.bat` (сам скачает FASM). Раздел Implementation notes — про
грабли Win32-ассемблера, на которые я наступил.
