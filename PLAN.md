# SkyPort：在 Apple Silicon Mac 上运行「网易发烧」与《光·遇》国服

**实施计划 v1** · 2026-12-04 · 状态：待你确认

---

## 0. 结论先行

要做的东西：一个开源、一键安装的 macOS App（工作名 **SkyPort**）。装好后从启动台点「光·遇」，它启动**网易官方发烧启动器（FeverGames）**；你自己登录、下载、更新，启动器再拉起 `Sky.exe`。SkyPort 负责把这个 Wine 环境里的图形、输入、进程守护、诊断全部调到可用。

技术路线（已按你的选择定稿）：

> **自建 Wineskin 结构 wrapper + Gcenx Wine 11（x86_64 / Rosetta 2）+ MoltenVK + 4 个自研注入式补丁**
> 零修改游戏文件；不打包游戏本体、不打包网易启动器、不打包 Sikarugir 闭源组件。

节奏：6 个里程碑，12 个工作日 + 2 天缓冲，符合你选的「1–2 周做成可维护工程」。

优先解决的三个硬伤（你上次实际遇到的）：

1. 下载按钮点了没反应 / 卡住
2. 启动器窗口卡死、进程被系统杀掉
3. 掉帧、发热、风扇狂转

---

## 1. 目标与完成定义

### 1.1 必须做到（Definition of Done）

| # | 验收项 | 判定方式 |
|---|---|---|
| D1 | 干净 Apple Silicon Mac 上双击 `SkyPort.pkg` 安装成功 | `pkgutil --check-signature`；安装日志无错 |
| D2 | 启动台点「光·遇」→ 网易启动器窗口出现且可交互 | 连续操作 10 分钟无「无响应」 |
| D3 | 在启动器内登录、下载、更新《光·遇》全程可用 | 下载完成 ≥ 8 GB 且按钮/进度正常 |
| D4 | 从启动器进入游戏，进入主界面 | 分辨率 ≥ 1600×900，帧率 ≥ 30，无黄紫画面 |
| D5 | 键鼠可操作，中文可输入并上屏 | 游戏内聊天输入「你好」正常 |
| D6 | 声音输出正常，无爆音/无声 | 实测 |
| D7 | 任一步失败都能一键导出诊断包 | `~/Library/Logs/SkyPort/*.zip` 生成 |
| D8 | 构建可复现：一条命令出新 pkg | CI 与本地 sha256 一致（允许时间戳差异） |

### 1.2 明确不做

- 不绕过登录、更新、完整性校验，不修改 `Sky.exe` 与网易文件
- 不打包游戏本体、不提供游戏账号、不代登录
- 不支持 Intel Mac、不支持 Windows、不支持 iOS 版
- 不承诺「绝对不会被反作弊识别」（见 §8 风险 R2）

---

## 2. 调研结论（事实基础）

| 事实 | 结论 | 来源 |
|---|---|---|
| 国服 PC 端分发链路 | 只能经「网易发烧游戏平台」获取，启动器负责登录/下载/更新，无独立安装包 | [光遇 WIKI](https://wiki.biligame.com/sky/Pc%E7%AB%AF#ps) |
| 图形 API | 游戏要求 **Vulkan 1.2 + ≥2048 MB 显存**；D3D 只在启动器 UI 层 | [配置要求](https://www.9game.cn/skygy/10690556.html) |
| SkyCN-Mac 现状 | 仓库**只有 README，无源码**；产物是 1.09 GB 闭源 pkg，仅 M1/16GB/macOS 27.2 验证过 | [qingyu308/SkyCN-Mac](https://github.com/qingyu308/SkyCN-Mac) |
| Sikarugir 现状 | Wineskin 继任者，仓库同样**只有 README**；`Creator`/`Launcher` 闭源，`Configure.app` 为 LGPL；要求 macOS 14.6+、Rosetta 2 | [Sikarugir-App/Sikarugir](https://github.com/Sikarugir-App/Sikarugir) |
| Wine 引擎可得性 | [Gcenx/macOS_Wine_builds](https://github.com/Gcenx/macOS_Wine_builds) 最新 11.21（x64，225 MB），可自由下载 | GitHub Releases |
| 反作弊 | 网易易盾会检测「虚拟空间 / 模拟器 / 调试器 / ROOT」等环境 | [易盾官方文章](https://dun.163.com/news/p/49b45e1835d549e6b9d07a0bca2bd6ee) |

### 2.1 本机现状（实测）

| 项 | 值 |
|---|---|
| 机型 | MacBook Pro M5 / 16 GB / `Mac17,2` |
| 系统 | macOS **27.3**，SIP 已启用 |
| Rosetta 2 | 已安装（`arch -x86_64` 可用） |
| 磁盘 | 603 GB 可用 |
| 签名证书 | 无 Apple Developer 身份（符合你选的 ad-hoc 路线） |
| `~/Games/SkyCN` | 残留：`Patches/`（socket 补丁 C 源码 + 2 个 dylib）、`Diagnostics/`（Wine 11.0 引擎，736 MB）、`Logs/InputMethod/`（**今天 10:47 仍有 sky_pid 焦点日志**），`Wrapper/` 已空 |
| CrossOver | `Steam` 瓶内有 `FeverGamesLauncher.exe`，`C:\FeverApps\sky` 只有空 `Sky.log` —— CrossOver 路线试过但没跑起来 |

这说明：**环境骨架能跑、游戏也确实被拉起过**，失败点集中在「下载链路」「进程存活」「性能」三处，而不是「根本跑不起来」。计划围绕这三点组织。

---

## 3. 方案选型

| 路线 | 可行性 | 可控性 | 工作量 | 结论 |
|---|---|---|---|---|
| A. 自建 Wineskin 结构 + Gcenx Wine | 高（同类方案已验证） | 高（可注入、可打补丁、可复现构建） | 中 | **采用** |
| B. 复用本机 CrossOver 瓶 | 中 | 低（引擎闭源、无法改 wine 行为、付费且升级不可控） | 低 | 备用对照 |
| C. PlayCover / MuMu 安卓 / 云游戏 | 低 | 低 | 高 | 不采用 |

采用 A 的五条关键决策：

| # | 决策 | 理由 |
|---|---|---|
| D1 | **不用** Sikarugir 的打包成品，改用 Gcenx wine-staging 11.21 原始引擎 | 可复现、可打补丁、LGPL 合规；避免闭源组件的分发限制 |
| D2 | wrapper 结构自建（Wineskin 布局），launcher 自己写 | 不依赖 Wineskin/Sikarugir 的 Launcher，开源无版权负担 |
| D3 | 所有兼容修复都走 **dylib / Vulkan layer 注入** | 零修改游戏文件，用户可审计，升级游戏不易失效 |
| D4 | 原生外壳用 SwiftUI，承载向导/进度/诊断 | 顺带解决「进程被系统杀掉」与权限引导（TCC）问题 |
| D5 | 分发 ad-hoc 签名 + 首次手动放行，文档化 | 与你的条件一致，不引入 $99/年成本 |

---

## 4. 架构

### 4.1 进程与文件布局

```
/Applications/光·遇.app                     ← 用户可见的唯一入口（Launchpad）
└─ Contents/
   ├─ MacOS/SkyPort                          ← 原生外壳（SwiftUI）
   ├─ Frameworks/
   │  ├─ wine/                               ← Gcenx Wine 11.21 (x86_64)
   │  ├─ libMoltenVK.dylib                   ← MoltenVK (Apache-2.0)
   │  └─ patches/
   │     ├─ libsky_socketbuf.dylib           ← P1 下载链路
   │     ├─ libsky_ime.dylib                 ← P3 输入法桥
   │     └─ vulkan/libsky_gpu.so + .json     ← P2 GPU 身份层
   └─ SharedSupport/
      ├─ prefix/                             ← WINEPREFIX (Win10 64-bit)
      └─ manifest.json                       ← 组件版本与校验和

~/Games/SkyPort/                             ← 大文件（可整目录备份/迁移）
├─ Wrapper/                                  ← 实际 wrapper（符号链接到 .app 内部）
├─ Downloads/                                ← 启动器下载缓存
├─ Logs/                                     ← wine / 补丁 / 外壳日志
├─ Diagnostics/                              ← 诊断包输出
└─ Backup/                                   ← 升级前自动备份
```

进程树（运行态）：

```
SkyPort (原生外壳, NSApplication)
└─ wineserver
   └─ wine64 → FeverGamesLauncher.exe
        └─ Sky.exe (Vulkan → winevulkan → MoltenVK → Metal)
```

### 4.2 四个补丁

#### P1 · 下载链路（`libsky_socketbuf.dylib`）

- **现象**：点「下载」无反应、卡住。
- **机理（待 A/B 验证）**：网易启动器用 ZeroMQ 在 `127.0.0.1` 做下载器 IPC；macOS 默认 `SO_SNDBUF` 偏小，经 Wine socket 转发后握手帧被截断，下载器永远等不到开工指令。
- **做法**：interpose `connect()`，**只在**目标为 loopback、且进程环境变量 `SKYPORT_LOOPBACK_BUF` 存在时，把 `SO_SNDBUF` 提到 1 MB。
- **作用域**：只注入 SkyPort 自己的 Wine 进程，不改系统、不改全局。

```c
/* patches/socketbuf/libsky_socketbuf.c —— 独立实现 */
static int sky_connect(int fd, const struct sockaddr *addr, socklen_t len)
{
    if (getenv("SKYPORT_LOOPBACK_BUF") && addr && len >= sizeof(struct sockaddr_in)
        && addr->sa_family == AF_INET
        && ((const struct sockaddr_in *)addr)->sin_addr.s_addr == htonl(INADDR_LOOPBACK)) {
        int want = atoi(getenv("SKYPORT_LOOPBACK_BUF")), cur = 0; socklen_t n = sizeof cur;
        if (getsockopt(fd, SOL_SOCKET, SO_SNDBUF, &cur, &n) == 0 && cur < want)
            setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &want, sizeof want);
    }
    return connect(fd, addr, len);
}
__attribute__((used)) static struct { const void *r, *e; }
    sky_interpose __attribute__((section("__DATA,__interpose")))
        = { (const void *)sky_connect, (const void *)connect };
```

> 说明：`~/Games/SkyCN/Patches/skycn_loopback_buffer.c` 证明了这条路方向正确；我们按 clean-room 原则重写，并增加「仅 loopback、仅本项目进程、可配置、可关闭」四个约束，同时保留 A/B 对照开关用于验证。

#### P2 · GPU 身份层（Vulkan layer）

- **现象**：引入 Vulkan 后初始化失败 / 画面异常 / 画质档位错乱。
- **机理**：游戏按「独显 + ≥2 GB 显存」判断；MoltenVK 上报的是 Apple 系统一内存设备（`deviceType=INTEGRATED_GPU`），会被判定不合规。
- **做法**：Vulkan 隐式层，仅在进程名为 `Sky.exe` 时改写：

```c
VKAPI_ATTR VkResult VKAPI_CALL sky_GetPhysicalDeviceProperties2(
        VkPhysicalDevice gpu, VkPhysicalDeviceProperties2 *p)
{
    VkResult r = real_GetPhysicalDeviceProperties2(gpu, p);
    if (r != VK_SUCCESS || !sky_is_sky_process()) return r;
    p->properties.vendorID   = 0x10DE;                    /* NVIDIA     */
    p->properties.deviceID   = 0x1D01;                    /* GT 1030    */
    p->properties.deviceType = VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU;
    p->properties.apiVersion = VK_API_VERSION_1_2;
    strncpy(p->properties.deviceName, "NVIDIA GeForce GT 1030", sizeof p->properties.deviceName - 1);
    /* 同步 pNext 链（Vulkan12/13Properties），避免下游读到不一致值 */
    return VK_SUCCESS;
}
```

- **边界**：只改「报告值」，不伪造功能位、不改渲染路径、不碰游戏内存。显存堆同样报告 2 GB device-local。
- **注入方式**：prefix 注册表 `HKLM\Software\Khronos\Vulkan\ImplicitLayers` 写本层 JSON（只对本 wrapper 生效），不依赖全局环境变量。

#### P3 · 输入法桥（`libsky_ime.dylib` + Windows 侧焦点观察）

分两期，避免一次性啃硬骨头：

- **一期（进 DoD）**：让 Wine 的 IME 通路把中文**提交**进游戏聊天框；进入聊天切 Apple 拼音、离开切回 ABC（`TISSelectInputSource`）。
- **二期（P1 功能）**：候选框位置与层级。需要给 wine 的 macdrv 打补丁、让它上报正确 caret rect；兜底方案是 macOS 侧浮动输入面板。
- **权限**：Input Monitoring / Accessibility（首启向导引导授权），麦克风见 P4。

#### P4 · 进程守护（launch-guard）

- **现象**：启动器窗口卡死、进程被系统杀掉（你这台今天 11:01 清空前就是这种状态）。
- **机理**：macOS 会终止「声明为后台运行、又从未显示窗口」的 App。
- **做法**：
  - wrapper 声明为前台 App（`NSApplicationActivationPolicyRegular`），启动后 200 ms 内显示 splash 窗口；
  - `NSSupportsAutomaticTermination=false`、`NSSupportsSuddenTermination=false`；
  - 30 s 看门狗检查 `wineserver` 与启动器存活，异常自动恢复并落盘；
  - 崩溃报告写入 `~/Library/Logs/DiagnosticReports` 之外的专用目录并纳入诊断包。

### 4.3 启动状态机

```
[环境检查] → [准备引擎/前缀] → [启动 FeverGames] → [等待登录]
   → [等待下载完成] → [拉起 Sky.exe] → [运行中] → [退出/回收]
```

每一步都有：超时阈值、可重试、可跳过、失败即生成诊断快照。首次运行走向导（Rosetta 检测 → 磁盘检查 → 引擎解包 → 权限授权 → 启动器）。

### 4.4 日志与诊断

诊断包固定包含：系统与机型信息、引擎/MoltenVK 版本、prefix 关键注册表、最近 3 份日志、崩溃报告、Vulkan 设备报告（内置 `vulkaninfo` 精简版）、loopback 连接快照、启动器版本号。默认**无遥测**、不上传。

---

## 5. 里程碑

| 里程碑 | 目标 | 关键工作 | 验收标准 | 需要你 | 工期 |
|---|---|---|---|---|---|
| **M0 基线** | 手工跑起启动器 | 下载并校验 Gcenx 11.21 + MoltenVK；自建 wrapper 与 Win10 x64 prefix；安装官方启动器 | 启动器窗口出现、可交互 10 分钟不卡死；`wine --version` 正确；prefix 内 `C:\Program Files\FeverGames` 存在 | 允许下载 ~250 MB；点一次安装 | D1 |
| **M1 下载链路** | 下载不再卡死 | 实现并注入 P1；A/B 对照实验；写下载器端口/缓冲自检 | 点下载后 60 s 内速度稳定 > 1 MB/s，跑完整个包体；期间 UI 可交互 | **你的网易账号登录 + ~8–10 GB 下载**（我无法代做） | D2–D3 |
| **M2 图形链路** | 进得去、画面正常 | MoltenVK 参数固化；实现 P2 层；分辨率/Retina 初调 | `Sky.exe` 进入主界面；无黄紫；连续 30 分钟无 device lost；1080p 中等画质 ≥ 30 fps | 登录进游戏测试 2–3 次 | D4–D6 |
| **M3 输入与设备** | 能玩能聊 | P3 一期；手柄（XInput→SDL）；麦克风（TCC + CoreAudio）；Retina 注册表 | 聊天输入「你好」上屏；手柄移动/跳跃；语音可被识别 | 手柄/耳机实测 | D7–D8 |
| **M4 产品外壳** | 像正常 Mac App | SwiftUI 向导、状态机、进度、诊断导出、崩溃恢复、P1/P2 功能 | 全新用户从安装到进游戏，人工操作 ≤ 5 分钟（不含下载） | 一次全新安装验收 | D9–D10 |
| **M5 打包发布** | 能给别人 | `build-pkg.sh`、ad-hoc 签名、README/COMPAT/TROUBLESHOOTING、GitHub Actions、SHA256 | 干净 Mac 双击安装成功；CI 产物与本地一致；发布页齐全 | 确认仓库名/许可证 | D11–D12 |
| **缓冲** | 回归 | 兼容矩阵、长时运行、文档补全 | 三项长测通过 | — | D13–D14 |

**M1 是分水岭**：如果 P1 仍不能让下载跑通，路线要重新评估（届时有三个备选：换 Wine 版本、改走启动器直连下载地址、用 Windows 机先下好再拷入 prefix）。

---

## 6. 仓库结构、构建与 CI

```
skycn-port/
├─ app/                 SwiftUI 外壳（向导/进度/诊断）
├─ wrapper/             Info.plist 模板、启动 stub、图标
├─ patches/
│  ├─ socketbuf/        P1（C）
│  ├─ gpu-spoof/        P2（Vulkan layer，C）
│  ├─ ime/              P3（mac 侧 dylib + wine 侧观察器）
│  └─ launch-guard/     P4
├─ scripts/
│  ├─ fetch-engine.sh   下载 Gcenx Wine + MoltenVK，验证 sha256
│  ├─ build-wrapper.sh  组装 .app 结构、初始化 prefix
│  ├─ build-pkg.sh      pkgbuild + productbuild + codesign -s -
│  └─ diagnose.sh       生成诊断包
├─ docs/{PLAN,COMPAT,TROUBLESHOOTING}.md
├─ .github/workflows/build.yml
└─ README.md / LICENSE / NOTICE
```

CI：GitHub Actions `macos-15`（arm64）跑编译、shellcheck、构建 pkg、上传 artifact；不跑游戏（无 GUI 与账号）。

---

## 7. 许可证与合规（开源前提）

| 组件 | 许可证 | 分发方式 |
|---|---|---|
| 本项目代码 | MIT | 仓库内 |
| Wine | LGPL-2.1+ | 动态链接；提供引擎获取脚本与源码指引 |
| MoltenVK | Apache-2.0 | 随包附 LICENSE/NOTICE |
| Gcenx 构建产物 | 按其发布条款 | 由脚本下载，不入库 |
| Sikarugir 闭源组件 | 不可再分发 | **不使用、不打包** |
| 网易启动器 / 游戏本体 | 权利人所有 | **不打包**，安装时由用户从官方渠道获取 |
| Apple D3DMetal | 限制性许可 | 不使用 |

仓库必备：`DISCLAIMER.md`（与网易、thatgamecompany、Sikarugir 均无隶属关系；不绕过登录与安全机制；仅供个人在自有设备上使用）。

---

## 8. 风险登记

| # | 风险 | 概率 | 影响 | 对策 | 预警信号 |
|---|---|---|---|---|---|
| R1 | 网易更新启动器/游戏导致失效 | 高 | 高 | 兼容矩阵 + 版本锁定 + 升级前自动备份 + 快速回滚文档 | 启动器版本号变化后启动失败 |
| R2 | 易盾识别 Wine 环境 | 中 | 高（封号） | 不注入调试器、不 hook 游戏进程、不改游戏文件、最小特征；**不承诺安全** | 社区出现封号反馈 |
| R3 | 掉帧/发热（无风扇 MacBook Air 尤甚） | 中 | 中 | 限帧 30/60、分辨率缩放、MoltenVK 参数、省电预设 | 30 分钟降频 |
| R4 | 进程被系统终止 | 中 | 高 | P4 launch-guard + 看门狗 | 「无响应」/进程消失 |
| R5 | 输入法候选框异常 | 中 | 中 | 二期专项 + 浮动面板兜底 | 候选框飘到屏幕角落 |
| R6 | Rosetta 2 长期可用性 | 低 | 高 | 记录 Apple 政策变化，预留 arm64ec 观察项 | 系统更新提示 |
| R7 | 无公证导致安装受阻 | 必然 | 低 | 向导图文引导 + SHA256 校验 | 用户反馈「已损坏」 |
| R8 | 多开与启动器单实例/反作弊冲突 | 高 | 中 | 标实验性、默认关闭 | 第二实例起不来 |
| R9 | TCC 权限（麦克风/辅助功能）反复弹窗 | 中 | 低 | 固定 bundle id + 稳定签名 + 首启集中授权 | 每次启动都弹 |

---

## 9. 功能分级

**P0（DoD 内）**：一键安装 · 启动器托管 · 下载/更新 · 进游戏 · 键鼠 · 声音 · 中文输入（提交） · 诊断导出

**P1**：Retina/全屏/分辨率预设 · 候选框定位 · 手柄 · 麦克风 · 进度与失败引导 · 崩溃自动恢复 · 游戏更新检测

**P2（你说「再多一些」，建议加这些）**：
多开（实验）· 截图/录屏快捷键 · 省电/性能预设（30/60 限帧）· 游戏目录一键备份/迁移 · 网络自检 · 输入法自动切换 · 启动器版本锁定与回滚 · Metal HUD 开关 · 安装完整性自检 · 无遥测隐私模式 · 兼容矩阵页 · 反馈模板

排序按「对进入游戏的影响」而非「炫技」，P2 全部在 M4 之后按你点的优先级插队。

---

## 10. 两周日程

| 日 | 内容 | 产出 |
|---|---|---|
| D1 | M0 基线 | 能手工拉起启动器 |
| D2–D3 | M1 下载链路 | 下载跑通（需你登录） |
| D4–D6 | M2 图形 | 进入游戏主界面 |
| D7–D8 | M3 输入与设备 | 能玩能聊 |
| D9–D10 | M4 产品外壳 | 向导 + 诊断 + 功能 |
| D11–D12 | M5 打包发布 | pkg + 文档 + CI |
| D13–D14 | 缓冲 | 回归 + 兼容矩阵 |

---

## 11. 已确认的 6 项决策（2026-12-04）

| # | 问题 | 决定 |
|---|---|---|
| 1 | 多开语义 | **不同账号各开一个实例**（独立 prefix / 独立数据目录） |
| 2 | 机型与系统 | **M1 至后续 SoC；macOS 26–27**（最低版本待定，先按 26 验收） |
| 3 | 仓库与许可证 | `skycn-port` + **MIT**，**先私人仓库** |
| 4 | 是否开工 | **已开工**，进入 M0 |
| 5 | 第二台验收机 | **暂无**，单机验证 + 兼容矩阵记录 |
| 6 | 语音 | **游戏内语音与外部语音都需要** |

详见 [docs/DECISIONS.md](docs/DECISIONS.md)。

---

## 12. 下一步（M0 的具体动作）

1. `scripts/fetch-engine.sh`：拉 Gcenx `wine-staging-11.21-macos-x64.tar.xz` + MoltenVK，校验 SHA256，落 `~/Games/SkyPort/Engine/`
2. `scripts/build-wrapper.sh`：生成 `.app` 骨架、`WINEPREFIX`（Win10 x64）、注册表基线（字体/locale/Retina）
3. 从官方页面获取 FeverGames 安装包，装进 prefix
4. 首次启动，采集日志与 `wine --version`，形成 M0 验收报告
5. 若 M0 通过，立刻进 M1，先做 P1 的 A/B 对照实验
