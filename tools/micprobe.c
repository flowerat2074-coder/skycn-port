// Wine 麦克风采集探针：列出输入设备并尝试用 waveIn 录 1 秒
// 结果同时打印到 stdout 并写入 C:\micprobe-out.txt
#include <windows.h>
#include <mmsystem.h>
#include <stdio.h>
#include <stdarg.h>

static FILE *g_out;
static void logf(const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt); vprintf(fmt, ap); va_end(ap);
    if (g_out) { va_start(ap, fmt); vfprintf(g_out, fmt, ap); va_end(ap); fflush(g_out); }
}

int main(void) {
    g_out = fopen("C:\\micprobe-out.txt", "w");
    UINT n = waveInGetNumDevs();
    logf("waveIn devs=%u\n", n);
    for (UINT i = 0; i < n; i++) {
        WAVEINCAPSA c;
        if (waveInGetDevCapsA(i, &c, sizeof c) == MMSYSERR_NOERROR)
            logf("  [%u] %s ch=%u\n", i, c.szPname, c.wChannels);
    }
    if (!n) { if (g_out) fclose(g_out); return 0; }
    WAVEFORMATEX f = {WAVE_FORMAT_PCM, 1, 16000, 32000, 2, 16, 0};
    HWAVEIN h = NULL;
    MMRESULT r = waveInOpen(&h, WAVE_MAPPER, &f, 0, 0, CALLBACK_NULL);
    logf("open=%u\n", r);
    if (r == MMSYSERR_NOERROR) {
        char buf[6400];
        WAVEHDR hd = {buf, sizeof buf};
        waveInPrepareHeader(h, &hd, sizeof hd);
        waveInAddBuffer(h, &hd, sizeof hd);
        waveInStart(h);
        Sleep(1200);
        waveInStop(h);
        waveInReset(h);
        long sum = 0;
        short *p = (short *)buf;
        int cnt = sizeof buf / sizeof(short);
        for (int i = 0; i < cnt; i++) sum += p[i] < 0 ? -p[i] : p[i];
        logf("rms=%ld flags=0x%lx\n", cnt ? sum / cnt : 0, (unsigned long)hd.dwFlags);
        waveInClose(h);
    }
    if (g_out) fclose(g_out);
    return 0;
}
