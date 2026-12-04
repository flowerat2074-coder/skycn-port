/*
 * SkyPort P1：网易启动器本机 IPC 发送缓冲修复
 *
 * 现象：点击下载后启动器无反应，下载器与启动器之间的 ZeroMQ 本机连接握手失败。
 * 机理：macOS 默认 SO_SNDBUF 偏小，经 Wine socket 转发后握手帧被截断。
 * 做法：interpose connect()，仅当目标为 127.0.0.1 且环境变量 SKYPORT_LOOPBACK_BUF
 *       存在时，把发送缓冲提升到指定字节数（默认 1048576）。
 *
 * 作用域：只注入 SkyPort 自己的 Wine 进程；不修改系统设置、不影响其它连接。
 * 关闭方式：启动时 unset SKYPORT_LOOPBACK_BUF。
 */
#include <arpa/inet.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

static int desired_buf(void)
{
    const char *v = getenv("SKYPORT_LOOPBACK_BUF");
    if (!v || !*v)
        return 0;
    int n = atoi(v);
    return n > 0 ? n : 1048576;
}

static int debug_on(void)
{
    const char *v = getenv("SKYPORT_SOCKETBUF_DEBUG");
    return v && *v && strcmp(v, "0") != 0;
}

__attribute__((constructor)) static void skyport_loaded(void)
{
    if (debug_on())
        fprintf(stderr, "[skyport-socketbuf] loaded pid=%d program=%s target=%d\n",
                getpid(), getprogname(), desired_buf());
}

static int skyport_connect(int fd, const struct sockaddr *addr, socklen_t len)
{
    int want = desired_buf();
    if (want && addr && len >= (socklen_t)sizeof(struct sockaddr_in) &&
        addr->sa_family == AF_INET) {
        const struct sockaddr_in *in = (const struct sockaddr_in *)addr;
        if (in->sin_addr.s_addr == htonl(INADDR_LOOPBACK)) {
            int cur = 0;
            socklen_t n = sizeof(cur);
            if (getsockopt(fd, SOL_SOCKET, SO_SNDBUF, &cur, &n) == 0 && cur < want) {
                int rc = setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &want, sizeof(want));
                if (debug_on()) {
                    int now = 0;
                    n = sizeof(now);
                    getsockopt(fd, SOL_SOCKET, SO_SNDBUF, &now, &n);
                    fprintf(stderr, "[skyport-socketbuf] fd=%d port=%d old=%d new=%d rc=%d\n",
                            fd, ntohs(in->sin_port), cur, now, rc);
                }
            }
        }
    }
    return connect(fd, addr, len);
}

__attribute__((used)) static struct {
    const void *replacement;
    const void *replacee;
} skyport_interpose __attribute__((section("__DATA,__interpose"))) = {
    (const void *)skyport_connect,
    (const void *)connect,
};
