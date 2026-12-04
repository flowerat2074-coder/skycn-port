# SkyPort

在 Apple Silicon Mac 上运行 **网易发烧（FeverGames）启动器** 与 **《光·遇》国服** 的兼容层封装。

界面极简：只有「启动」与「关闭」两个按钮。SkyPort 不修改游戏或启动器的任何文件，
全部兼容性工作集中在 Wine 运行时配置与 macOS 原生外壳中。

![主界面](docs/screenshots/app-main.png)

## 特性

- 一键启动网易发烧启动器，完成登录、下载与更新
- 由官方启动器下载《光·遇》国服（约 5.2 GB）并进入游戏
- 自动配置 Retina / 192 DPI
- 聊天框聚焦时自动切换简体拼音，离开自动切回英文
- 游戏内语音可用
- 「关闭」仅结束 Wine 容器，App 保持运行

## 原理

| 层 | 实现 |
|---|---|
| 原生外壳 | Swift / AppKit，内置运行时并在首次运行展开到 `~/Games/SkyPort` |
| Wine | Sikarugir Wine 11.0（CrossOver 风格 wrapper） |
| 图形 | Mesa KosmicKrisp（Vulkan → Metal）+ DXMT / CNC-DDraw |
| 音频 | Wine CoreAudio 采集驱动 |
| 输入法 | 常驻焦点查询进程 + macOS 输入源切换 |

关键环境变量：`CX_ROOT`、`WINEDLLPATH(_DXMT/_CNCD/_PREPEND)`、
`VK_DRIVER_FILES=…/kosmickrisp_mesa_icd.json`、`WINEESYNC`、
`MVK_CONFIG_FAST_MATH_ENABLED=0`、`ROSETTA_ADVERTISE_AVX=1`。

## 系统要求

- Apple Silicon Mac（M1 及以上）
- macOS 14.6 或更高（开发验证环境：macOS 27）
- 约 10 GB 可用磁盘空间（运行时 2.3 GB + 游戏 5.2 GB）

## 从源码构建

仓库只包含代码与构建脚本；Wine 运行时来自第三方发行版，不随仓库分发。

```bash
swiftc -O -o build/app/SkyPort app/main.swift -framework Cocoa -framework AVFoundation
bash scripts/build-app.sh      # BUNDLE_RUNTIME=1 可把本机运行时打进 App
```

脚本说明：

| 脚本 | 用途 |
|---|---|
| `scripts/build-app.sh` | 组装单文件 App（含可选的内置运行时、清理 prefix） |
| `scripts/sanitize-prefix.sh` | 打包前清理账号缓存、设备指纹与用户名痕迹 |
| `scripts/diagnose.sh` | 导出诊断包 |
| `scripts/build-pkg-runtime.sh` | 生成 .pkg 安装包（旧分发方式） |

## 目录结构

```
app/        macOS 原生外壳（Swift / AppKit）
scripts/    构建、清理、诊断与运行脚本
patches/    Wine 兼容补丁源码（CPU 伪装、socket 缓冲、反调试探测规避）
tools/      Windows 侧控制工具、输入法切换与音频探针
wrapper/    App 打包模板与图标
docs/       兼容性记录、决策、安装与故障排查文档
```

## 项目状态

| 模块 | 状态 |
|---|---|
| 启动器运行与登录 | 已验证 |
| 游戏下载（官方启动器） | 已验证 |
| 进入游戏 | 已验证 |
| 游戏内语音 | 已验证 |
| 输入法自动中英切换 | 已验证 |
| Retina / DPI | 已验证 |
| 手柄 | 未验证 |

更多细节见 [docs/COMPAT.md](docs/COMPAT.md)。

## 隐私

- 仓库与发布物不含账号、token、设备指纹或用户文件
- SkyPort 不收集、不上传任何数据

## 许可

本仓库代码以 MIT 许可发布，详见 [LICENSE](LICENSE)。第三方组件遵循其各自许可，
见 [NOTICE.md](NOTICE.md)。

《光·遇》与网易发烧启动器的版权归网易所有；本项目不分发游戏文件。

## 声明

本项目为非官方项目，与网易、thatgamecompany 无任何关联。
仅供在自有设备上运行已合法获取的游戏，详见 [DISCLAIMER.md](DISCLAIMER.md)。
