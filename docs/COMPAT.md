# 兼容矩阵

只记录**实际验证过**的组合；未验证的一律标注 `未测`，不要从其它组合推断。

## 当前开发环境

| 项 | 值 |
|---|---|
| 机型 | MacBook Pro 18,2（Apple M5，10 核，16 GB） |
| 系统 | macOS 27.3（build 26C5056a） |
| SIP | 已启用 |
| Rosetta 2 | 已安装 |
| Wine | Gcenx `wine-staging-11.21-macos-x64`（`wine-11.21 (Staging)`） |
| 图形 | 引擎内置 `libMoltenVK.dylib`（Vulkan 1.0.323 实例，Metal 3.1，Apple M5） |
| 网易启动器 | FeverGames `1.18.45.8`（官方配置接口当前 latest） |
| 游戏 | 未下载 |

## 验证记录

| 日期 | 里程碑 | 结论 | 备注 |
|---|---|---|---|
| 2026-12-04 | M0-1 | ✅ 引擎与 prefix | `wineboot --init` 成功；MoltenVK 识别 Apple M5、12 GB 可用显存 |
| 2026-12-04 | M0-2 | ✅ 启动器安装 | Inno Setup 6.4.0，`/VERYSILENT` 静默安装成功，落 `C:\Program Files\FeverGames` |
| 2026-12-04 | M0-3 | ✅ 启动器运行 | CEF 渲染正常（商店/我的游戏/登录页/游戏详情页），CPU 与窗口响应正常 |
| 2026-12-04 | M0-4 | ✅ 账号登录 | 启动器内已登录，进入《光·遇》详情页（立即下载） |
| 2026-12-04 | M1-0 | ⏳ 下载基线 | 待点击「立即下载」观察未注入补丁时是否卡住 |

## 已知不适用

- Intel Mac：不支持（Wine 构建为 x86_64 + Rosetta，且项目只针对 Apple Silicon）
- 32 位 macOS：不支持
- Rosetta 2 未安装：启动器无法运行
