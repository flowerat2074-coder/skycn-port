// WASAPI 采集探针：枚举默认录音设备并用共享模式采集 1 秒
#define INITGUID
#include <initguid.h>
#include <windows.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <stdio.h>
#include <stdarg.h>

static FILE *g_out;
static void logf(const char *fmt, ...) {
    va_list ap; va_start(ap, fmt); vprintf(fmt, ap); va_end(ap);
    if (g_out) { va_start(ap, fmt); vfprintf(g_out, fmt, ap); va_end(ap); fflush(g_out); }
}

int main(void) {
    g_out = fopen("C:\\wasapi-out.txt", "w");
    HRESULT hr = CoInitializeEx(NULL, COINIT_MULTITHREADED);
    logf("coinit=0x%lx\n", (unsigned long)hr);
    IMMDeviceEnumerator *en = NULL;
    hr = CoCreateInstance(&CLSID_MMDeviceEnumerator, NULL, CLSCTX_ALL,
                          &IID_IMMDeviceEnumerator, (void **)&en);
    logf("enum=0x%lx\n", (unsigned long)hr);
    if (FAILED(hr)) { if (g_out) fclose(g_out); return 0; }
    IMMDevice *dev = NULL;
    hr = en->lpVtbl->GetDefaultAudioEndpoint(en, eCapture, eConsole, &dev);
    logf("default_capture=0x%lx\n", (unsigned long)hr);
    if (SUCCEEDED(hr)) {
        IAudioClient *ac = NULL;
        hr = dev->lpVtbl->Activate(dev, &IID_IAudioClient, CLSCTX_ALL, NULL, (void **)&ac);
        logf("activate=0x%lx\n", (unsigned long)hr);
        if (SUCCEEDED(hr)) {
            WAVEFORMATEX *pwfx = NULL;
            hr = ac->lpVtbl->GetMixFormat(ac, &pwfx);
            logf("mixformat=0x%lx\n", (unsigned long)hr);
            if (SUCCEEDED(hr)) {
                hr = ac->lpVtbl->Initialize(ac, AUDCLNT_SHAREMODE_SHARED, 0, 10000000, 0, pwfx, NULL);
                logf("init=0x%lx\n", (unsigned long)hr);
                if (SUCCEEDED(hr)) {
                    IAudioCaptureClient *cc = NULL;
                    hr = ac->lpVtbl->GetService(ac, &IID_IAudioCaptureClient, (void **)&cc);
                    logf("capture_service=0x%lx\n", (unsigned long)hr);
                    if (SUCCEEDED(hr)) {
                        ac->lpVtbl->Start(ac);
                        Sleep(1200);
                        UINT32 frames = 0; BYTE *data = NULL; DWORD flags = 0; UINT64 pos = 0;
                        long sum = 0, n = 0;
                        while (cc->lpVtbl->GetBuffer(cc, &data, &frames, &flags, &pos, NULL) == S_OK) {
                            short *p = (short *)data;
                            for (UINT32 i = 0; i < frames * 2; i++) { sum += p[i] < 0 ? -p[i] : p[i]; n++; }
                            cc->lpVtbl->ReleaseBuffer(cc, frames);
                        }
                        ac->lpVtbl->Stop(ac);
                        logf("rms=%ld samples=%ld\n", n ? sum / n : 0, n);
                        cc->lpVtbl->Release(cc);
                    }
                }
                CoTaskMemFree(pwfx);
            }
            ac->lpVtbl->Release(ac);
        }
        dev->lpVtbl->Release(dev);
    }
    en->lpVtbl->Release(en);
    CoUninitialize();
    if (g_out) fclose(g_out);
    return 0;
}
