# SkyPort

在 Apple Silicon Mac 上运行**网易发烧游戏平台**（FeverGames）与国服《光·遇》的开源兼容环境。

> 非官方项目。与网易、thatgamecompany、Sikarugir 均无隶属关系。
> 本项目不包含游戏本体、不含网易账号、不绕过登录与安全校验。使用前请阅读 [DISCLAIMER.md](DISCLAIMER.md)。

## 它做什么

- 用自建 Wineskin 结构 wrapper + Gcenx Wine 引擎（x86_64 / Rosetta 2）+ MoltenVK 承载 Windows 版官方启动器
- 官方启动器负责登录、下载、更新、校验与拉起 `Sky.exe`；SkyPort 只负责环境
- 通过 4 个注入式补丁修复：下载链路、GPU 身份、输入法、进程守护
- 提供原生 macOS 外壳：向导、进度、诊断导出、多开

## 文档

| 文件 | 内容 |
|---|---|
| [PLAN.md](PLAN.md) | 实施计划：路线、架构、里程碑、验收标准、风险 |
| [docs/DECISIONS.md](docs/DECISIONS.md) | 已确认的产品与技术决策 |
| [docs/COMPAT.md](docs/COMPAT.md) | 已验证的版本矩阵 |
| [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) | 常见故障与排查 |

## 仓库结构

```
app/       SwiftUI 原生外壳
wrapper/   .app 模板与 Info.plist
patches/   注入式补丁（socketbuf / gpu-spoof / ime / launch-guard）
scripts/   引擎与启动器获取、wrapper 组装、打包、诊断
docs/      计划、兼容矩阵、故障排查
```

## 快速开始（开发态）

```bash
# 1. 取引擎与官方启动器安装包
scripts/fetch-engine.sh
scripts/fetch-launcher.sh

# 2. 组装 wrapper 并初始化 prefix
scripts/build-wrapper.sh

# 3. 诊断（任何一步失败时）
scripts/diagnose.sh
```

## 状态

- [x] M0 基线：Wine 11.21 prefix 建立、MoltenVK 识别 Apple M5
- [ ] M1 下载链路（P1 socketbuf）
- [ ] M2 图形（P2 GPU 身份层）
- [ ] M3 输入与设备（P3 输入法）
- [ ] M4 产品外壳
- [ ] M5 打包发布

## 许可证

本仓库代码为 [MIT](LICENSE)。随包分发的 Wine（LGPL-2.1+）与 MoltenVK（Apache-2.0）各自遵循其原始许可证，获取方式见 [NOTICE.md](NOTICE.md)。
