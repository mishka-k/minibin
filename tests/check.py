"""Diagnostics for the running minibin.exe: window, process memory tooltip, imports."""
import ctypes, struct, sys, subprocess
from ctypes import wintypes

k32 = ctypes.WinDLL('kernel32', use_last_error=True)
u32 = ctypes.WinDLL('user32', use_last_error=True)
sh32 = ctypes.WinDLL('shell32', use_last_error=True)

u32.FindWindowW.restype = wintypes.HWND
u32.FindWindowW.argtypes = [wintypes.LPCWSTR, wintypes.LPCWSTR]
k32.OpenProcess.restype = wintypes.HANDLE
k32.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
k32.ReadProcessMemory.argtypes = [wintypes.HANDLE, ctypes.c_void_p, ctypes.c_void_p,
                                  ctypes.c_size_t, ctypes.POINTER(ctypes.c_size_t)]
k32.CloseHandle.argtypes = [wintypes.HANDLE]
psapi = ctypes.WinDLL('psapi')
psapi.EnumProcessModules.argtypes = [wintypes.HANDLE, ctypes.POINTER(wintypes.HMODULE),
                                     wintypes.DWORD, ctypes.POINTER(wintypes.DWORD)]


class RBINFO(ctypes.Structure):
    _fields_ = [('cbSize', wintypes.DWORD), ('_pad', wintypes.DWORD),
                ('i64Size', ctypes.c_longlong), ('i64NumItems', ctypes.c_longlong)]


def bin_state():
    rb = RBINFO(); rb.cbSize = 24
    hr = sh32.SHQueryRecycleBinW(None, ctypes.byref(rb))
    return hex(hr & 0xffffffff), rb.i64Size, rb.i64NumItems


def find_window():
    return u32.FindWindowW('MiniBinTrayWnd', None)


def process_info(hwnd):
    pid = wintypes.DWORD()
    u32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
    h = k32.OpenProcess(0x0410, False, pid.value)  # VM_READ | QUERY_INFORMATION
    mods = (wintypes.HMODULE * 64)()
    need = wintypes.DWORD()
    psapi.EnumProcessModules(h, mods, ctypes.sizeof(mods), ctypes.byref(need))
    base = mods[0]
    return pid.value, h, base


def read_mem(h, addr, size):
    buf = ctypes.create_string_buffer(size)
    got = ctypes.c_size_t()
    if not k32.ReadProcessMemory(h, ctypes.c_void_p(addr), buf, size, ctypes.byref(got)):
        raise OSError(ctypes.get_last_error())
    return buf.raw[:got.value]


def wide_strings(blob, min_chars=4):
    """Yield (offset, text) for UTF-16LE runs of printable chars terminated by NUL."""
    out = []
    i = 0
    n = len(blob)
    cur = []
    start = 0
    while i + 1 < n:
        cp = blob[i] | (blob[i + 1] << 8)
        i += 2
        if cp == 0:
            if len(cur) >= min_chars:
                out.append((start, ''.join(cur)))
            cur = []
            continue
        if cp >= 32:
            if not cur:
                start = i - 2
            cur.append(chr(cp))
        else:
            cur = []
    return out


def main():
    print('bin state (hr, bytes, items):', bin_state())
    hwnd = find_window()
    print('tray window hwnd:', hwnd)
    if not hwnd:
        return 1
    pid, h, base = process_info(hwnd)
    print('pid:', pid, 'module base:', hex(base))
    if base == 0:
        print('unexpected module base')
        return 1
    data = read_mem(h, base + 0x2000, 0x1000)  # .data section of minibin.exe
    for off, s in wide_strings(data):
        if any('А' <= c <= 'я' or c in 'КЗ' for c in s):
            print('  str @rva %#x: %r' % (0x2000 + off, s))
    # quick structural check of NOTIFYICONDATAW inside .data:
    # find hwnd value stored as qword twice (nid.hWnd)
    needle = struct.pack('<Q', hwnd)
    idx = 0
    hits = []
    while True:
        idx = data.find(needle, idx)
        if idx < 0:
            break
        hits.append(idx)
        idx += 1
    print('hwnd occurrences in .data at offsets:', [hex(x) for x in hits])
    for off in hits:
        if off >= 8 and off + 40 < len(data):
            cbsize = struct.unpack_from('<I', data, off - 8)[0]
            uflags = struct.unpack_from('<I', data, off + 12)[0]
            umsg, uicon = struct.unpack_from('<I', data, off + 16)[0], struct.unpack_from('<Q', data, off + 24)[0]
            tip_off = off + 32
            tip = data[tip_off:tip_off + 256].decode('utf-16le', 'replace').split('\0')[0]
            print('  candidate nid @+%#x: cbSize=%d uFlags=%#x uMsg=%#x hIcon=%#x tip=%r'
                  % (off - 8, cbsize, uflags, umsg, uicon, tip))
    k32.CloseHandle(h)
    return 0


if __name__ == '__main__':
    sys.exit(main())
