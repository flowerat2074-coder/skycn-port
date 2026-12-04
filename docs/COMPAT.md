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

## 2026-12-04 游戏报「当前设备无法支持《光·遇》运行」的根因与修复

- **现象**：点击「开始游戏」后弹出 Windows 对话框「警告！当前设备无法支持《光·遇》运行。」
- **根因**：运行时 wrapper 的入口脚本强制设置
  `VK_INSTANCE_LAYERS=VK_LAYER_SKYCN_vk_create_trace` 与
  `VK_LAYER_PATH=$SKYPORT_HOME/Diagnostics/gpu-spoof/layers`；
  重建运行时目录时漏掉了 `Diagnostics/gpu-spoof/`，导致 `vkCreateInstance` 因层缺失失败，
  游戏在设备检测阶段判定为不支持。
- **修复**：把 `Diagnostics/gpu-spoof/`（`layers/VK_LAYER_SKYCN_vk_create_trace.json` 与
  `libskycn_vk_create_trace.dylib`）放回运行时；
  并把它纳入打包流程（`scripts/build-app.sh`）与首次运行展开逻辑（`app/main.swift`）。
- **验证**：修复后游戏正常进入场景（任务列表、聊天框可见）。
- **教训**：自定义运行时目录必须整体迁移，不能只挑 `wine-build/` 这类“看起来是引擎”的部分；
  wrapper 脚本里出现的每一个 `$SKYPORT_HOME/...` 路径都要确认存在。

## 2026-12-04 语音（麦克风）与输入法自动切换

### 麦克风

- 权限层面：App 已获得麦克风授权（`microphone granted=true`），TCC 不再拒绝
- Wine 层面：引擎自带的 `winecoreaudio.so` 无法启用采集（
  `warn:coreaudio:get_audiounit Couldn't enable I/O on input element: ffffd581`），
  表现为 `waveInOpen` 返回 1、WASAPI `Initialize` 返回 `0x88890004`（DEVICE_INVALIDATED）
- **修复**：用 CrossOver 的 `winecoreaudio.so` 替换引擎同名模块后，
  `waveInOpen` 返回 0、WASAPI 采集成功（`init=0x0`，可采到样本）
- 注意：CrossOver 组件为专有软件，仅适合本机使用；公开分发需改为自建 Wine（含采集支持）或使用允许再分发的版本

### 输入法自动切换

- SkyCN 的实现链：App 启动 `native_focus_bridge`（arm64）→ 它拉起 `focus_observer.exe`（Wine）
  → 观察游戏焦点写入 `Logs/InputMethod/focus-state.txt` → 桥接切换 macOS 输入源
- 原实现把项目根写死为 `~/Games/SkyCN`，与我们的 `~/Games/SkyPort` 不一致，导致状态文件读写分离
- 修复：把 `~/Games/SkyCN` 建成指向 `~/Games/SkyPort` 的软链，并让 App 只启动 `native_focus_bridge`（观察器由它托管）

## 2026-12-04 输入法自动中英切换（自研实现，0.6.5）

- 背景：SkyCN 的 `native_focus_bridge` 会主动删除 `focus_observer.exe`、且依赖其自身 App 身份（bundle id），
  在我们工程里不可用
- 实测结论：`focus_observer.exe` 是一次性查询工具（无参数跑一次即退出），其输出在
  `Logs/InputMethod/focus-observer.log`：
  - `mode=0` 游戏未聚焦
  - `mode=1` 游戏窗口聚焦
  - `mode=2` 聊天输入框聚焦（日志里 `focus=<聊天窗口句柄>`）
- 自研方案：
  1. 给 `skyport-ctl.exe` 增加常驻命令 `watchfocus <out> <interval_ms>`，在 Wine 内每 250 ms 读取
     前台窗口 + `GetGUIThreadInfo` 的 `hwndFocus`，仅当进程是 `sky.exe` 时写状态文件
     （`0/1/2 pid hwnd`）
  2. App 每 400 ms 读该状态文件，`mode>=2` 时调用 `imeswitch` 切到简体拼音，否则切回 ABC
- 性能：单进程常驻，不再反复创建 Wine 进程（此前每 1.2 秒启动一次查询进程，会导致启动器 CEF 界面闪烁刷新）
- 验证：聊天框聚焦自动切中文、离开自动切回英文

## 2026-12-04 容器管理器（0.7.x）

- 窗口固定 600×400，不可缩放
- 容器目录统一为 `~/Documents/SkyPort/<id>/prefix`；旧位置（`~/Games/SkyPort/...` 单 prefix、
  `~/Games/SkyPort/Containers/<id>`）在启动时自动迁移（同卷 `move`，原地保留游戏与登录态）
- 每个容器独立 prefix / wineserver，可多开不同账号
- 行内操作：打开（启动启动器）、关闭（`wineserver -k` 杀该容器进程）、设置（重命名/打开目录）、删除（二次确认后删除整目录）
- 新建容器从内置 `prefix-template` 复制（含启动器，不含游戏）

## 2026-12-05 UI/容器 0.7.x

- 窗口 600×400 固定；容器统一在 `~/Documents/SkyPort/<id>/prefix`
- 三档渲染分辨率（设置内选择，默认最高）：
  - `native`：原生 Retina（不启用虚拟桌面）
  - `2560x1440` / `1920x1080`：通过 `wine explorer /desktop=SkyPort_<id>,WxH` 启动
- 新建容器默认命名 `光遇N`
- UI：彩色胶囊按钮（打开蓝/关闭灰/设置灰/删除红）、分辨率徽标、渐变占位缩略图
- 运行状态判断：检测 `<prefix>/server-<dev>-<inode>/socket` 是否可连接（Wine 启动脚本会提前退出，不能用进程存活判断）
- 关闭容器：`wineserver -k` 需要补 `DYLD_FALLBACK_LIBRARY_PATH`（否则 libinotify 加载失败，杀不掉）
- 自测结果：容器 #0 / #1 均能打开（running=true）、关闭后（running=false）、无残留 Wine 进程；虚拟桌面分辨率档位同样通过

## 2026-12-05 Sky for Mac UI（0.8.x）

- 窗口 600×240、深色、标题 Sky for Mac；标题栏「＋添加」
- 行布局：缩略图 + 名称（默认 Sky #NNN，可自定义）+ 渲染档位（最高渲染/高等渲染/中等渲染）+ 状态（● 启动中 / ○ 未启动）
- 操作：启动/停止单按钮切换；「更多」菜单：设置 / 访问（打开容器目录）/ 复制（克隆含游戏数据）/ 删除
- 安全策略：
  - 删除改为移动到 `~/Documents/SkyPort/.trash/<id>-<时间戳>`（可恢复），且仅允许处置 `~/Documents/SkyPort` 下的容器
  - 移除了会删除数据的自测路径（克隆自测曾误删默认容器，导致游戏与登录态丢失）
- 自测：两个容器均能启动（running=true）并停止（false），目录不被误删
