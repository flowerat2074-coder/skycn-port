/*
 * skyport-ctl —— 在 Wine 内部操作启动器窗口 / 进程的小工具
 *
 *   skyport-ctl.exe list
 *   skyport-ctl.exe info
 *   skyport-ctl.exe cpu
 *   skyport-ctl.exe max
 *   skyport-ctl.exe fit
 *   skyport-ctl.exe resize <w> <h>
 *   skyport-ctl.exe click <x> <y>          (PostMessage)
 *   skyport-ctl.exe sendclick <x> <y>      (SendInput，更接近真实鼠标)
 *   skyport-ctl.exe inject <dll> [进程名子串]
 *
 * 坐标均相对启动器窗口客户区左上角。
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <tlhelp32.h>
#include <psapi.h>
#include <intrin.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>

/* ---------- 进程查找与注入 ---------- */

static DWORD find_pid(const char *needle)
{
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snap == INVALID_HANDLE_VALUE)
        return 0;
    PROCESSENTRY32 pe;
    pe.dwSize = sizeof(pe);
    DWORD found = 0;
    if (Process32First(snap, &pe)) {
        do {
            if (strstr(pe.szExeFile, needle)) {
                found = pe.th32ProcessID;
                break;
            }
        } while (Process32Next(snap, &pe));
    }
    CloseHandle(snap);
    return found;
}

static int inject_dll(const char *dll, const char *procname)
{
    DWORD pid = find_pid(procname);
    if (!pid) {
        fprintf(stderr, "process %s not found\n", procname);
        return 1;
    }

    HANDLE h = OpenProcess(PROCESS_CREATE_THREAD | PROCESS_QUERY_INFORMATION |
                               PROCESS_VM_OPERATION | PROCESS_VM_WRITE |
                               PROCESS_VM_READ,
                           FALSE, pid);
    if (!h) {
        fprintf(stderr, "OpenProcess failed pid=%lu err=%lu\n",
                (unsigned long)pid, (unsigned long)GetLastError());
        return 1;
    }

    SIZE_T len = strlen(dll) + 1;
    LPVOID mem = VirtualAllocEx(h, NULL, len, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
    if (!mem) {
        fprintf(stderr, "VirtualAllocEx failed\n");
        CloseHandle(h);
        return 1;
    }
    if (!WriteProcessMemory(h, mem, dll, len, NULL)) {
        fprintf(stderr, "WriteProcessMemory failed\n");
        CloseHandle(h);
        return 1;
    }

    FARPROC load = GetProcAddress(GetModuleHandleA("kernel32.dll"), "LoadLibraryA");
    HANDLE th = CreateRemoteThread(h, NULL, 0, (LPTHREAD_START_ROUTINE)load, mem, 0, NULL);
    if (!th) {
        fprintf(stderr, "CreateRemoteThread failed err=%lu\n", (unsigned long)GetLastError());
        CloseHandle(h);
        return 1;
    }
    WaitForSingleObject(th, 8000);
    CloseHandle(th);
    CloseHandle(h);
    printf("injected %s into %s (pid=%lu)\n", dll, procname, (unsigned long)pid);
    return 0;
}

/* ---------- 窗口查找 ---------- */

static int process_matches(HWND hwnd)
{
    DWORD pid = 0;
    GetWindowThreadProcessId(hwnd, &pid);
    char exe[MAX_PATH] = {0};
    HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
    if (h) {
        DWORD n = sizeof(exe);
        QueryFullProcessImageNameA(h, 0, exe, &n);
        CloseHandle(h);
    }
    return strstr(exe, "FeverGames") != NULL;
}

static BOOL CALLBACK list_proc(HWND hwnd, LPARAM lparam)
{
    (void)lparam;
    if (!IsWindowVisible(hwnd) || !process_matches(hwnd))
        return TRUE;
    char title[256] = {0};
    GetWindowTextA(hwnd, title, sizeof(title) - 1);
    RECT r;
    GetWindowRect(hwnd, &r);
    printf("%p title=\"%s\" rect=%ld,%ld %ldx%ld\n", (void *)hwnd, title,
           (long)r.left, (long)r.top,
           (long)(r.right - r.left), (long)(r.bottom - r.top));
    return TRUE;
}

static BOOL CALLBACK grab_first(HWND hwnd, LPARAM lparam)
{
    HWND *out = (HWND *)lparam;
    if (!IsWindowVisible(hwnd) || !process_matches(hwnd))
        return TRUE;
    *out = hwnd;
    return FALSE;
}

static HWND target(void)
{
    HWND hwnd = NULL;
    EnumWindows(grab_first, (LPARAM)&hwnd);
    return hwnd;
}

static void center_on_screen(HWND hwnd)
{
    RECT r;
    GetWindowRect(hwnd, &r);
    int w = r.right - r.left, h = r.bottom - r.top;
    int sw = GetSystemMetrics(SM_CXSCREEN), sh = GetSystemMetrics(SM_CYSCREEN);
    SetWindowPos(hwnd, HWND_TOP, (sw - w) / 2, (sh - h) / 2, w, h, SWP_NOACTIVATE);
}

/* ---------- 入口 ---------- */

int main(int argc, char **argv)
{
    if (argc < 2) {
        fprintf(stderr, "usage: skyport-ctl list|info|cpu|max|fit|resize <w> <h>|"
                        "click <x> <y>|sendclick <x> <y>|inject <dll> [proc]\n");
        return 2;
    }

    if (_stricmp(argv[1], "list") == 0) {
        EnumWindows(list_proc, 0);
        return 0;
    }

    if (_stricmp(argv[1], "info") == 0) {
        HDC dc = GetDC(NULL);
        int dpi = GetDeviceCaps(dc, LOGPIXELSX);
        ReleaseDC(NULL, dc);
        printf("screen=%dx%d dpi=%d\n", GetSystemMetrics(SM_CXSCREEN),
               GetSystemMetrics(SM_CYSCREEN), dpi);
        return 0;
    }

    if (_stricmp(argv[1], "cpu") == 0) {
        int r[4] = {0};
        char vendor[13] = {0};
        __cpuid(r, 0);
        memcpy(vendor, &r[1], 4);
        memcpy(vendor + 4, &r[3], 4);
        memcpy(vendor + 8, &r[2], 4);
        printf("vendor=%s\n", vendor);
        __cpuid(r, 1);
        int eax = r[0];
        int family = ((eax >> 8) & 0xF) + ((eax >> 20) & 0xFF);
        int model = ((eax >> 4) & 0xF) | (((eax >> 16) & 0xF) << 4);
        printf("family=%d model=%d stepping=%d\n", family, model, eax & 0xF);
        printf("leaf1.ecx=0x%08x (avx=%d sse41=%d sse42=%d)\n", r[2],
               (r[2] >> 28) & 1, (r[2] >> 19) & 1, (r[2] >> 20) & 1);
        int r7[4] = {0};
        __cpuid(r7, 7);
        printf("leaf7.ebx=0x%08x (avx2=%d avx512f=%d)\n", r7[1],
               (r7[1] >> 5) & 1, (r7[1] >> 16) & 1);
        printf("Pf: sse42=%d avx=%d avx2=%d\n",
               IsProcessorFeaturePresent(38), IsProcessorFeaturePresent(39),
               IsProcessorFeaturePresent(40));
        return 0;
    }

    if (_stricmp(argv[1], "inject") == 0) {
        const char *dll = (argc >= 3) ? argv[2] : "";
        const char *proc = (argc >= 4) ? argv[3] : "FeverGamesInstaller";
        if (!dll[0]) {
            fprintf(stderr, "inject needs dll path\n");
            return 2;
        }
        return inject_dll(dll, proc);
    }

    if (_stricmp(argv[1], "watchfocus") == 0) {
        const char *out = (argc >= 3) ? argv[2] : "C:\\skyport-focus.txt";
        int interval = (argc >= 4) ? atoi(argv[3]) : 250;
        if (interval < 50) interval = 50;
        for (;;) {
            HWND fg = GetForegroundWindow();
            DWORD pid = 0;
            int mode = 0;
            unsigned long long focus = 0;
            if (fg) {
                DWORD tid = GetWindowThreadProcessId(fg, &pid);
                char exe[MAX_PATH] = {0};
                int isSky = 0;
                HANDLE hp = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
                if (hp) {
                    DWORD sz = sizeof exe;
                    if (QueryFullProcessImageNameA(hp, 0, exe, &sz)) {
                        char low[MAX_PATH];
                        lstrcpynA(low, exe, MAX_PATH);
                        CharLowerA(low);
                        if (strstr(low, "\\sky.exe") || strstr(low, "sky.exe")) isSky = 1;
                    }
                    CloseHandle(hp);
                }
                if (isSky) {
                    GUITHREADINFO gti;
                    ZeroMemory(&gti, sizeof gti);
                    gti.cbSize = sizeof gti;
                    HWND focused = NULL;
                    if (GetGUIThreadInfo(tid, &gti)) focused = gti.hwndFocus;
                    if (focused && focused != fg) { mode = 2; focus = (unsigned long long)(ULONG_PTR)focused; }
                    else { mode = 1; focus = (unsigned long long)(ULONG_PTR)fg; }
                }
            }
            char tmp[MAX_PATH];
            lstrcpynA(tmp, out, MAX_PATH);
            lstrcatA(tmp, ".tmp");
            FILE *f = fopen(tmp, "w");
            if (f) {
                fprintf(f, "%d %lu %llu 0\n", mode, (unsigned long)pid, focus);
                fclose(f);
                MoveFileExA(tmp, out, MOVEFILE_REPLACE_EXISTING);
            }
            Sleep(interval);
        }
    }

    HWND hwnd = target();
    if (!hwnd) {
        fprintf(stderr, "window not found\n");
        return 1;
    }

    if (_stricmp(argv[1], "max") == 0) {
        ShowWindow(hwnd, SW_MAXIMIZE);
        SetForegroundWindow(hwnd);
        printf("maximized %p\n", (void *)hwnd);
        return 0;
    }

    if (_stricmp(argv[1], "fit") == 0) {
        HDC dc = GetDC(NULL);
        int dpi = GetDeviceCaps(dc, LOGPIXELSX);
        ReleaseDC(NULL, dc);
        int scale = dpi / 96;
        if (scale < 1)
            scale = 1;
        int w = 1280 * scale, h = 720 * scale;
        SetWindowPos(hwnd, HWND_TOP, 0, 0, w, h, SWP_NOMOVE | SWP_NOACTIVATE);
        center_on_screen(hwnd);
        printf("fit %dx%d (dpi=%d)\n", w, h, dpi);
        return 0;
    }

    if (_stricmp(argv[1], "resize") == 0 && argc >= 4) {
        int w = atoi(argv[2]), h = atoi(argv[3]);
        SetWindowPos(hwnd, HWND_TOP, 0, 0, w, h, SWP_NOMOVE | SWP_NOACTIVATE);
        center_on_screen(hwnd);
        printf("resized %p to %dx%d\n", (void *)hwnd, w, h);
        return 0;
    }

    if (_stricmp(argv[1], "click") == 0 && argc >= 4) {
        POINT pt = { atoi(argv[2]), atoi(argv[3]) };
        ClientToScreen(hwnd, &pt);
        HWND hit = WindowFromPoint(pt);
        POINT cp = pt;
        if (hit)
            ScreenToClient(hit, &cp);
        LPARAM lp = MAKELPARAM(cp.x, cp.y);
        PostMessageA(hit ? hit : hwnd, WM_MOUSEMOVE, 0, lp);
        PostMessageA(hit ? hit : hwnd, WM_LBUTTONDOWN, MK_LBUTTON, lp);
        Sleep(80);
        PostMessageA(hit ? hit : hwnd, WM_LBUTTONUP, 0, lp);
        printf("clicked client(%d,%d) screen(%ld,%ld) hwnd=%p\n",
               atoi(argv[2]), atoi(argv[3]), (long)pt.x, (long)pt.y, (void *)hit);
        return 0;
    }

    if (_stricmp(argv[1], "sendclick") == 0 && argc >= 4) {
        POINT p = { atoi(argv[2]), atoi(argv[3]) };
        ClientToScreen(hwnd, &p);
        SetForegroundWindow(hwnd);
        SetActiveWindow(hwnd);
        Sleep(150);
        SetCursorPos(p.x, p.y);
        Sleep(120);
        INPUT in;
        ZeroMemory(&in, sizeof(in));
        in.type = INPUT_MOUSE;
        in.mi.dwFlags = MOUSEEVENTF_LEFTDOWN;
        SendInput(1, &in, sizeof(in));
        Sleep(70);
        ZeroMemory(&in, sizeof(in));
        in.type = INPUT_MOUSE;
        in.mi.dwFlags = MOUSEEVENTF_LEFTUP;
        SendInput(1, &in, sizeof(in));
        printf("sendclick client(%d,%d) screen(%ld,%ld)\n", atoi(argv[2]), atoi(argv[3]),
               (long)p.x, (long)p.y);
        return 0;
    }

    fprintf(stderr, "unknown command\n");
    return 2;
}
