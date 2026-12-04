# SkyPort

在 Apple Silicon Mac 上运行 **网易发烧（FeverGames）启动器** 与 **《光·遇》国服** 的兼容层封装。

SkyPort 不修改游戏或启动器的任何文件，全部兼容性工作集中在 Wine 运行时配置与 macOS 原生外壳中。
界面保持极简：只有「启动」与「关闭」两个按钮。

![SkyPort 主界面](docs/screenshots/app-main.png)

## 功能

- 一键启动网易发烧启动器，支持账号登录、游戏下载与更新
- 由官方启动器下载《光·遇》国服（约 5.2 GB），可进入游戏
- 自动配置 Retina / 192 DPI，界面元素尺寸与文字清晰度正常
- 内置输入法候选框桥接，支持游戏内中文输入（需实机验证）
- 诊断导出：一键收集系统、运行时、prefix 与日志信息

## 工作原理

- **运行时**：Sikarugir Wine 11.0（CrossOver 风格 wrapper）
- **图形**：Mesa KosmicKrisp（Vulkan → Metal）+ DXMT / CNC-DDraw
- **关键环境**：`SikarugirAppWine11`、`CX_ROOT`、`WINEDLLPATH(_DXMT/_CNCD/_PREPEND)`、
  `VK_DRIVER_FILES=…/kosmickrisp_mesa_icd.json`、`WINEESYNC`、`MVK_CONFIG_FAST_MATH_ENABLED=0`、
  `ROSETTA_ADVERTISE_AVX=1`
- **分发**：单文件 App（约 2.2 GB），运行时内置；首次运行展开至 `~/Games/SkyPort`
- **显示**：启动前直接写入 prefix 的 `user.reg`（`LogPixels=192`、`RetinaMode=Y`）
- **输入法**：运行时入口脚本注入 IME 候选框桥接（`Patches/skycn_ime_candidate.dylib`）

## 系统要求

- Apple Silicon Mac（M1 及以上）
- macOS 14.6 或更高（开发验证环境：macOS 27）
- 约 10 GB 可用磁盘空间（运行时 2.2 GB + 游戏 5.2 GB）

## 安装

1. 下载 `SkyPort-<version>.dmg`
2. 挂载后把 `SkyPort.app` 拖入「应用程序」
3. 首次打开会自动展开运行时（约 2 分钟），随后自动启动网易发烧启动器
4. 在启动器中登录并下载游戏，之后即可从主界面启动

游戏与账号数据位置：`~/Games/SkyPort/Wrapper/SkyCN.app/Contents/SharedSupport/prefix`

> 如遇 Gatekeeper 拦截：右键 App →「打开」→ 再次确认「打开」。

## 从源码构建

```bash
swiftc -O -o build/app/SkyPort app/main.swift -framework Cocoa
BUNDLE_RUNTIME=0 bash scripts/build-app.sh   # 仅外壳
BUNDLE_RUNTIME=1 bash scripts/build-app.sh   # 内置运行时（需本机 ~/Games/SkyPort 已有运行时）
bash scripts/build-pkg-runtime.sh            # 可选：生成 .pkg 安装包
```

## 目录结构

```
app/        macOS 原生外壳（Swift / AppKit）
scripts/    构建、启动、诊断与资源获取脚本
patches/    Wine 兼容补丁源码（CPU 伪装、反调试探测规避、socket 缓冲）
tools/      Windows 侧控制工具（窗口/注入/点击）
wrapper/    App 打包模板（Info.plist）
docs/       兼容性记录、决策、安装与故障排查文档
```

## 项目状态

| 模块 | 状态 |
|---|---|
| 启动器运行与登录 | 已验证 |
| 游戏下载（官方启动器） | 已验证 |
| 进入游戏 | 已验证（游戏登录界面） |
| Retina / DPI | 已验证 |
| 中文输入法（游戏内） | 桥接已就位，待实机验证 |
| 手柄 / 麦克风 | 待验证 |

详细兼容性记录见 [docs/COMPAT.md](docs/COMPAT.md)。

## 隐私

- 发布物不包含账号凭据、token、设备指纹或用户文件
- prefix 模板仅包含官方启动器程序及其公开配置
- SkyPort 不收集、不上传任何数据

## 许可

本仓库代码以 MIT 许可发布。内置运行时遵循其各自许可证（Wine LGPL、Mesa、DXMT 等），详见 [NOTICE.md](NOTICE.md)。

《光·遇》与网易发烧启动器的版权归网易所有；本项目不分发游戏文件。

## 免责声明

本项目仅供在自有设备上运行已合法获取的游戏，使用前请阅读 [DISCLAIMER.md](DISCLAIMER.md)。
