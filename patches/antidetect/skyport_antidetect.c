/*
 * skyport_antidetect.dll
 *
 * 目的：网易《光·遇》PC 端启动后会做环境探测，其中会查询
 *       NtQueryInformationProcess(ProcessWineInfo = 0x1A)，读到 Wine 版本号后
 *       判定为「非 Windows 环境」，弹出 “A debugger has been found running …”
 *       并退出。这里把该类查询改为失败，其它信息类原样放行。
 *
 * 实现：注入到游戏进程后，改写各模块 IAT 中指向 ntdll!NtQueryInformationProcess
 *       的槽位；每 300ms 重新扫描，覆盖后加载的模块。
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <psapi.h>
#include <stdio.h>
#include <stdarg.h>
#include <string.h>

typedef LONG (WINAPI *PFN_NQIP)(HANDLE, ULONG, PVOID, ULONG, PULONG);

static PFN_NQIP g_real = NULL;
static char g_log[MAX_PATH] = "C:\\skyport_antidetect.log";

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

#define STATUS_INVALID_INFO_CLASS ((LONG)0xC0000008)

static LONG WINAPI fake_nqip(HANDLE proc, ULONG cls, PVOID buf, ULONG len, PULONG ret)
{
    if (cls == 0x1A) {                    /* ProcessWineInfo */
        logf_("blocked ProcessWineInfo query");
        return STATUS_INVALID_INFO_CLASS;
    }
    return g_real ? g_real(proc, cls, buf, len, ret) : STATUS_INVALID_INFO_CLASS;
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
            if (*slot != (void *)g_real) continue;
            DWORD old = 0;
            if (VirtualProtect(slot, sizeof(void *), PAGE_READWRITE, &old)) {
                *slot = (void *)fake_nqip;
                VirtualProtect(slot, sizeof(void *), old, &old);
            }
        }
    }
}

static DWORD WINAPI worker(LPVOID unused)
{
    (void)unused;
    g_real = (PFN_NQIP)GetProcAddress(GetModuleHandleA("ntdll.dll"), "NtQueryInformationProcess");
    for (int round = 0; round < 600; round++) {
        patch_module(GetModuleHandleA(NULL));
        HMODULE mods[512];
        DWORD needed = 0;
        if (EnumProcessModules(GetCurrentProcess(), mods, sizeof(mods), &needed)) {
            for (DWORD i = 0; i < needed / sizeof(HMODULE); i++)
                patch_module(mods[i]);
        }
        Sleep(300);
    }
    return 0;
}

BOOL WINAPI DllMain(HINSTANCE inst, DWORD reason, LPVOID reserved)
{
    (void)inst; (void)reserved;
    if (reason != DLL_PROCESS_ATTACH) return TRUE;
    HANDLE th = CreateThread(NULL, 0, worker, NULL, 0, NULL);
    if (th) CloseHandle(th);
    return TRUE;
}
