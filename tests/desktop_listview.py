"""List the desktop's SysListView32 items (explorer.exe) via LVM_GETITEMTEXTW
with remote memory in explorer.exe. Used to verify HideDesktopIcons changes."""
import ctypes, sys
from ctypes import wintypes

u = ctypes.WinDLL('user32', use_last_error=True)
k = ctypes.WinDLL('kernel32', use_last_error=True)
u.FindWindowW.restype = wintypes.HWND
u.FindWindowExW.restype = wintypes.HWND
u.FindWindowExW.argtypes = [wintypes.HWND, wintypes.HWND, wintypes.LPCWSTR, wintypes.LPCWSTR]
u.SendMessageW.restype = ctypes.c_ssize_t
u.SendMessageW.argtypes = [wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM]
k.OpenProcess.restype = wintypes.HANDLE
k.VirtualAllocEx.restype = ctypes.c_void_p
k.VirtualAllocEx.argtypes = [wintypes.HANDLE, ctypes.c_void_p, ctypes.c_size_t, wintypes.DWORD, wintypes.DWORD]
k.VirtualFreeEx.argtypes = [wintypes.HANDLE, ctypes.c_void_p, ctypes.c_size_t, wintypes.DWORD]
k.WriteProcessMemory.argtypes = [wintypes.HANDLE, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_size_t, ctypes.POINTER(ctypes.c_size_t)]
k.ReadProcessMemory.argtypes = [wintypes.HANDLE, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_size_t, ctypes.POINTER(ctypes.c_size_t)]
k.CloseHandle.argtypes = [wintypes.HANDLE]

LVM_GETITEMCOUNT = 0x1004
LVM_GETITEMTEXTW = 0x1073
MEM_COMMIT_RESERVE = 0x3000
PAGE_READWRITE = 0x04


class LVITEMW(ctypes.Structure):
    _fields_ = [('mask', wintypes.UINT), ('iItem', ctypes.c_int), ('iSubItem', ctypes.c_int),
                ('state', wintypes.UINT), ('stateMask', wintypes.UINT), ('_pad', wintypes.UINT),
                ('pszText', ctypes.c_void_p), ('cchTextMax', ctypes.c_int), ('iImage', ctypes.c_int),
                ('lParam', ctypes.c_ssize_t), ('iIndent', ctypes.c_int), ('iGroupId', ctypes.c_int),
                ('cColumns', wintypes.UINT), ('puColumns', ctypes.c_void_p),
                ('piColFmt', ctypes.c_void_p), ('iGroup', ctypes.c_int), ('_pad2', ctypes.c_int)]


def find_desktop_listview():
    prog = u.FindWindowW('Progman', None)
    cands = []
    if prog:
        dv = u.FindWindowExW(prog, None, 'SHELLDLL_DefView', None)
        if dv:
            cands.append((prog, dv))
    # WorkerW hosts when wallpaper slideshow / custom desktop is active
    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def cb(hw, lp):
        buf = ctypes.create_unicode_buffer(64)
        u.GetClassNameW(hw, buf, 64)
        if buf.value == 'WorkerW':
            dv = u.FindWindowExW(hw, None, 'SHELLDLL_DefView', None)
            if dv:
                cands.append((hw, dv))
        return True
    u.EnumWindows(cb, 0)
    for parent, dv in cands:
        lv = u.FindWindowExW(dv, None, 'SysListView32', 'FolderView')
        if lv:
            return lv
    return None


def list_items():
    lv = find_desktop_listview()
    if not lv:
        print('desktop listview not found')
        return None, []
    pid = wintypes.DWORD()
    u.GetWindowThreadProcessId(lv, ctypes.byref(pid))
    h = k.OpenProcess(0x001F0FFF, False, pid.value)  # all access
    count = u.SendMessageW(lv, LVM_GETITEMCOUNT, 0, 0)
    total = 4096
    remote = k.VirtualAllocEx(h, None, total, MEM_COMMIT_RESERVE, PAGE_READWRITE)
    lvitem_addr = remote
    text_addr = remote + 256
    names = []
    for i in range(count):
        item = LVITEMW()
        item.iSubItem = 0
        item.pszText = text_addr
        item.cchTextMax = (total - 256) // 2
        got = ctypes.c_size_t()
        k.WriteProcessMemory(h, ctypes.c_void_p(lvitem_addr), ctypes.byref(item), ctypes.sizeof(item), ctypes.byref(got))
        u.SendMessageW(lv, LVM_GETITEMTEXTW, i, lvitem_addr)
        buf = ctypes.create_string_buffer(512)
        k.ReadProcessMemory(h, ctypes.c_void_p(text_addr), buf, 512, ctypes.byref(got))
        names.append(buf.raw.decode('utf-16le', 'replace').split('\0')[0])
    k.VirtualFreeEx(h, remote, 0, 0x8000)
    k.CloseHandle(h)
    return count, names


if __name__ == '__main__':
    n, names = list_items()
    print('desktop listview items:', n)
    for nm in names:
        print('  -', nm)
    print('RECYCLE_BIN_PRESENT=', any('Корзина' in x or 'Recycle Bin' in x for x in names))
