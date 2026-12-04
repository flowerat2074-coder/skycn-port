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

## 2026-12-04 最终状态（0.6.x）

- **分发形态**：单文件 App（约 2.2 GB），运行时全内置，首次运行自动展开到 `~/Games/SkyPort`
- **已验证**：启动器正常登录、官方启动器下载 5.2 GB 游戏、点「开始游戏」进入《光·遇》登录界面
- **显示**：App 启动前直接改写 prefix 的 `user.reg`，写入 `LogPixels=192` 与 `RetinaMode=Y`（启动器 2x 渲染、元素尺寸正常）
- **输入法**：运行时 `wine` 入口脚本自动注入 `skycn_ime_candidate.dylib` 候选框桥接
- **隐私**：发布物不含账号/token/设备指纹；prefix 用户目录使用中性名并显式清空个人数据
- **已知限制**：游戏内键鼠/输入法/手柄的实机行为仍需登录后验证；性能未做长时间压测

### 运维注意

- 该运行时的 prefix 把 Windows 用户目录映射到 macOS 家目录（部分安装配置下为符号链接），
  **任何清理脚本都必须先判断 `-L`，禁止对 prefix 内的 Desktop/Documents/Downloads 等目录做递归删除**
- 运行时升级走「替换 App」即可；游戏与账号数据始终在 `~/Games/SkyPort/Wrapper/SkyCN.app/Contents/SharedSupport/prefix`
