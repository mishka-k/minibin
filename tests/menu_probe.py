"""Open the tray context menu with a real right-click at the tray icon, dump the
popup menu structure via Win32 (class #32768), and save a crop screenshot."""
import ctypes, sys, time, subprocess
from ctypes import wintypes

u = ctypes.WinDLL('user32', use_last_error=True)
u.SetProcessDPIAware()

u.FindWindowW.restype = wintypes.HWND
u.FindWindowW.argtypes = [wintypes.LPCWSTR, wintypes.LPCWSTR]
u.GetMenu.restype = wintypes.HMENU
u.GetMenu.argtypes = [wintypes.HWND]
u.GetMenuItemCount.argtypes = [wintypes.HMENU]
u.GetMenuStringW.argtypes = [wintypes.HMENU, wintypes.UINT, wintypes.LPWSTR, ctypes.c_int, wintypes.UINT]
u.GetMenuState.argtypes = [wintypes.HMENU, wintypes.UINT, wintypes.UINT]
u.GetWindowRect.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.RECT)]
u.GetWindowThreadProcessId.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.DWORD)]
MF_BYPOSITION = 0x400

# tray icon rect from UIA: 3514,2488 48x72 -> centre
ICON = (3538, 2524)


def find_menu():
    res = []

    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def cb(hw, lp):
        buf = ctypes.create_unicode_buffer(64)
        u.GetClassNameW(hw, buf, 64)
        if buf.value == '#32768':
            pid = wintypes.DWORD()
            u.GetWindowThreadProcessId(hw, ctypes.byref(pid))
            if pid.value == target_pid[0]:
                res.append(hw)
        return True

    u.EnumWindows(cb, 0)
    return res[0] if res else None


target_pid = [0]
hwnd = u.FindWindowW('MiniBinTrayWnd', None)
if not hwnd:
    print('minibin window not found'); sys.exit(1)
pid = wintypes.DWORD()
u.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
target_pid[0] = pid.value

# move to icon, right-click
u.SetCursorPos(ICON[0] - 20, ICON[1] - 12); time.sleep(0.1)
u.SetCursorPos(*ICON); time.sleep(0.25)
u.mouse_event(0x0008, 0, 0, 0, None); time.sleep(0.06)
u.mouse_event(0x0010, 0, 0, 0, None); time.sleep(0.7)

menu_wnd = find_menu()
print('popup window:', menu_wnd)
if not menu_wnd:
    print('NO POPUP FOUND'); sys.exit(2)
rc = wintypes.RECT()
u.GetWindowRect(menu_wnd, ctypes.byref(rc))
print('popup rect (physical):', rc.left, rc.top, rc.right, rc.bottom)
hm = u.GetMenu(menu_wnd)
n = u.GetMenuItemCount(hm)
print('items:', n)
for i in range(n):
    buf = ctypes.create_unicode_buffer(256)
    u.GetMenuStringW(hm, i, buf, 256, MF_BYPOSITION)
    state = u.GetMenuState(hm, i, MF_BYPOSITION) & 0xffffffff
    print('  item %d: %r state=%#x' % (i, buf.value, state))

try:
    from PIL import ImageGrab
    shot = ImageGrab.grab()
    print('screen bbox:', shot.size)
    crop = shot.crop((max(0, rc.left - 40), max(0, rc.top - 40), min(shot.width, rc.right + 40), min(shot.height, rc.bottom + 40)))
    crop = crop.resize((crop.width * 2, crop.height * 2))
    out = sys.argv[1] if len(sys.argv) > 1 else 'menu_crop.png'
    crop.save(out)
    print('saved', out, crop.size)
except Exception as e:
    print('screenshot failed:', e)
