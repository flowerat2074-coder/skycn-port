/*
 * SkyPort CPU 伪装（Windows 侧 DLL）
 *
 * 背景：Rosetta 2 下 CPUID 报告 Westmere（Family 6 Model 44）且没有 AVX/AVX2，
 *       网易发烧启动器据此拒绝下载（“设备处理器未达到最低配置要求”）。
 *
 * 做法：不修改启动器文件。把本 DLL 通过 AppInit_DLLs 注入进程，
 *       在 DllMain 中改写主模块 IAT 里的 IsProcessorFeaturePresent，
 *       让 AVX / AVX2 / AVX512F 等指令集检测返回 TRUE。
 *
 * 只影响“能力查询”，不改变真实指令执行；若程序真的执行 AVX2 指令，
 * 仍由 Rosetta 负责翻译（Rosetta 会拒绝不支持的指令）。
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>

typedef BOOL (WINAPI *PFN_IPFP)(DWORD);

static PFN_IPFP g_real = NULL;
static char g_log[MAX_PATH];

static void logf_(const char *fmt, ...)
{
    if (!g_log[0]) return;
    FILE *f = fopen(g_log, "a");
    if (!f) return;
    va_list ap;
    va_start(ap, fmt);
    vfprintf(f, fmt, ap);
    va_end(ap);
    fputc('\n', f);
    fclose(f);
}

static BOOL WINAPI fake_IsProcessorFeaturePresent(DWORD feature)
{
    /* PF_AVX_INSTRUCTIONS_AVAILABLE=39, PF_AVX2=40, PF_AVX512F=41 */
    if (feature == 39 || feature == 40 || feature == 41)
        return TRUE;
    return g_real ? g_real(feature) : FALSE;
}

static void patch_iat(HMODULE module)
{
    if (!module) return;
    BYTE *base = (BYTE *)module;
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
            FARPROC *slot = (FARPROC *)&thunk->u1.Function;
            if ((void *)*slot == (void *)IsProcessorFeaturePresent) {
                DWORD old = 0;
                if (VirtualProtect(slot, sizeof(void *), PAGE_READWRITE, &old)) {
                    *slot = (FARPROC)fake_IsProcessorFeaturePresent;
                    VirtualProtect(slot, sizeof(void *), old, &old);
                    logf_("patched IAT at %p", (void *)slot);
                }
            }
        }
    }
}

BOOL WINAPI DllMain(HINSTANCE inst, DWORD reason, LPVOID reserved)
{
    (void)inst; (void)reserved;
    if (reason != DLL_PROCESS_ATTACH)
        return TRUE;

    GetEnvironmentVariableA("SKYPORT_CPUSPOOF_LOG", g_log, sizeof(g_log));
    g_real = (PFN_IPFP)GetProcAddress(GetModuleHandleA("kernel32.dll"),
                                      "IsProcessorFeaturePresent");

    char exe[MAX_PATH] = {0};
    GetModuleFileNameA(NULL, exe, sizeof(exe) - 1);

    HMODULE main_mod = GetModuleHandleA(NULL);
    patch_iat(main_mod);

    /* 同时尝试修补其它已加载模块（如 Qt5Core） */
    HMODULE mods[256];
    DWORD needed = 0;
    if (EnumProcessModules(GetCurrentProcess(), mods, sizeof(mods), &needed)) {
        for (DWORD i = 0; i < needed / sizeof(HMODULE); i++)
            if (mods[i] != main_mod)
                patch_iat(mods[i]);
    }

    logf_("loaded into %s (pid=%lu)", exe, (unsigned long)GetCurrentProcessId());
    return TRUE;
}
