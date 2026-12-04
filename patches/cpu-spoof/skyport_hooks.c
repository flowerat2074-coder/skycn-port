/*
 * SkyPort 兼容钩子（Windows 侧 DLL，注入到网易发烧启动器）
 *
 * 1) IsProcessorFeaturePresent：报告支持 AVX/AVX2（备用，主方案是 ROSETTA_ADVERTISE_AVX）
 * 2) ws2_32!connect / bind：对 127.0.0.1 的套接字放大收发缓冲
 *    —— 启动器的本地 IPC 插件在 IPC 初始化阶段会卡住，官方修复方向就是本机 loopback 缓冲
 *
 * 只改“环境参数”，不修改启动器文件，不影响游戏本体。
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <winsock2.h>
#include <ws2tcpip.h>
#include <psapi.h>
#include <stdio.h>
#include <stdarg.h>
#include <string.h>
#include <stdlib.h>

typedef BOOL (WINAPI *PFN_IPFP)(DWORD);
typedef int (WSAAPI *PFN_CONNECT)(SOCKET, const struct sockaddr *, int);
typedef int (WSAAPI *PFN_BIND)(SOCKET, const struct sockaddr *, int);

static PFN_IPFP g_real_ipfp = NULL;
static PFN_CONNECT g_real_connect = NULL;
static PFN_BIND g_real_bind = NULL;
static char g_log[MAX_PATH] = "C:\\skyport_hooks.log";

static void logf_(const char *fmt, ...)
{
    FILE *f = fopen(g_log, "a");
    if (!f) return;
    va_list ap;
    va_start(ap, fmt);
    vfprintf(f, fmt, ap);
    va_end(ap);
    fputc('\n', f);
    fclose(f);
}

static int is_loopback(const struct sockaddr *a)
{
    if (!a) return 0;
    if (a->sa_family == AF_INET)
        return ((const struct sockaddr_in *)a)->sin_addr.s_addr == htonl(INADDR_LOOPBACK);
    return 0;
}

static void bump(int s, int opt, int want)
{
    int cur = 0, len = sizeof(cur);
    if (getsockopt(s, SOL_SOCKET, opt, (char *)&cur, &len) == 0 && cur < want)
        setsockopt(s, SOL_SOCKET, opt, (const char *)&want, sizeof(want));
}

static int WSAAPI fake_connect(SOCKET s, const struct sockaddr *name, int namelen)
{
    if (is_loopback(name)) {
        bump(s, SO_SNDBUF, 1 << 20);
        bump(s, SO_RCVBUF, 1 << 20);
        logf_("connect loopback s=%llu tuned", (unsigned long long)s);
    }
    return g_real_connect(s, name, namelen);
}

static int WSAAPI fake_bind(SOCKET s, const struct sockaddr *name, int namelen)
{
    if (is_loopback(name)) {
        bump(s, SO_RCVBUF, 1 << 20);
        bump(s, SO_SNDBUF, 1 << 20);
        logf_("bind loopback s=%llu tuned", (unsigned long long)s);
    }
    return g_real_bind(s, name, namelen);
}

static BOOL WINAPI fake_ipfp(DWORD feature)
{
    if (feature == 39 || feature == 40 || feature == 41)
        return TRUE;
    return g_real_ipfp ? g_real_ipfp(feature) : FALSE;
}

static void patch_module(HMODULE mod)
{
    if (!mod) return;
    BYTE *base = (BYTE *)mod;
    IMAGE_DOS_HEADER *dos = (IMAGE_DOS_HEADER *)base;
    if (dos->e_magic != IMAGE_DOS_SIGNATURE) return;
    IMAGE_NT_HEADERS *nt = (IMAGE_NT_HEADERS *)(base + dos->e_lfanew);
    if (nt->Signature != IMAGE_NT_SIGNATURE) return;
    DWORD rva = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT].VirtualAddress;
    if (!rva) return;

    IMAGE_IMPORT_DESCRIPTOR *imp = (IMAGE_IMPORT_DESCRIPTOR *)(base + rva);
    for (; imp->Name; imp++) {
        IMAGE_THUNK_DATA *thunk = (IMAGE_THUNK_DATA *)(base + imp->FirstThunk);
        for (; thunk->u1.Function; thunk++) {
            void **slot = (void **)&thunk->u1.Function;
            void *target = *slot;
            void *replacement = NULL;
            if (g_real_connect && target == (void *)g_real_connect) replacement = (void *)fake_connect;
            if (g_real_bind && target == (void *)g_real_bind) replacement = (void *)fake_bind;
            if (g_real_ipfp && target == (void *)g_real_ipfp) replacement = (void *)fake_ipfp;
            if (!replacement) continue;
            DWORD old = 0;
            if (VirtualProtect(slot, sizeof(void *), PAGE_READWRITE, &old)) {
                *slot = replacement;
                VirtualProtect(slot, sizeof(void *), old, &old);
            }
        }
    }
}

static DWORD WINAPI patch_thread(LPVOID unused)
{
    (void)unused;
    HMODULE ws2 = LoadLibraryA("ws2_32.dll");
    if (ws2) {
        g_real_connect = (PFN_CONNECT)GetProcAddress(ws2, "connect");
        g_real_bind = (PFN_BIND)GetProcAddress(ws2, "bind");
    }
    g_real_ipfp = (PFN_IPFP)GetProcAddress(GetModuleHandleA("kernel32.dll"),
                                           "IsProcessorFeaturePresent");

    HMODULE main_mod = GetModuleHandleA(NULL);
    patch_module(main_mod);
    HMODULE mods[512];
    DWORD needed = 0;
    if (EnumProcessModules(GetCurrentProcess(), mods, sizeof(mods), &needed)) {
        for (DWORD i = 0; i < needed / sizeof(HMODULE); i++)
            if (mods[i] != main_mod)
                patch_module(mods[i]);
    }

    char exe[MAX_PATH] = {0};
    GetModuleFileNameA(NULL, exe, sizeof(exe) - 1);
    logf_("hooked %s (pid=%lu)", exe, (unsigned long)GetCurrentProcessId());
    return 0;
}

BOOL WINAPI DllMain(HINSTANCE inst, DWORD reason, LPVOID reserved)
{
    (void)inst; (void)reserved;
    if (reason != DLL_PROCESS_ATTACH)
        return TRUE;
    HANDLE th = CreateThread(NULL, 0, patch_thread, NULL, 0, NULL);
    if (th) CloseHandle(th);
    return TRUE;
}
